import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'repo.dart';
import 'types.dart';

const _pollEvery = Duration(seconds: 30);

/// Checks that a configured Supabase URL is safe for the current build mode.
/// Release builds allow HTTPS only; debug/profile allow HTTP for local Docker/emulator (`10.0.2.2`).
void validateSupabaseUrl(String url, {required bool isRelease}) {
  final uri = Uri.tryParse(url.trim());
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
    throw ArgumentError('Invalid HOLDWELL_URL');
  }
  if (isRelease && uri.scheme != 'https') {
    throw ArgumentError('HOLDWELL_URL must use https in release builds');
  }
  if (!isRelease && uri.scheme != 'https' && uri.scheme != 'http') {
    throw ArgumentError('HOLDWELL_URL must use http or https');
  }
}

/// Converts a database, auth, or network error into [Refused] only when it is known.
/// Unknown database errors stay plain exceptions so the UI shows "Something went wrong here."
Object mapSupabaseError(Object error) {
  if (error is Refused) return error;
  if (error is PostgrestException) {
    final p = Problem.of(error.message, code: error.code);
    if (p != null) return Refused(p);
    return error;
  }
  if (error is AuthException) {
    final status = int.tryParse(error.statusCode ?? '');
    if (status == 0 || (status ?? 0) >= 500) return const Refused(Problem.offline);
    if (status == 401 || status == 403) return const Refused(Problem.notAllowed);
    return error;
  }
  if (error is SocketException || error is TimeoutException || error is HandshakeException || error is HttpException) {
    return const Refused(Problem.offline);
  }
  // ClientException from package:http (e.g. failed host lookup).
  if (error.runtimeType.toString().contains('ClientException')) {
    return const Refused(Problem.offline);
  }
  return error;
}

/// The real database behind the same [Repo] door as [DemoRepo].
/// Keeps one [SupabaseClient], signs in anonymously once on first hold,
/// refreshes every 30s only while visible, and re-reads on Realtime notices.
class SupabaseRepo implements Repo {
  SupabaseRepo._(this._client, this.slug);

  final SupabaseClient _client;
  final String slug;

  final _listeners = <void Function()>{};
  Future<void>? _signingIn;
  StreamSubscription<AuthState>? _authSub;
  RealtimeChannel? _channel;
  String? _channelUserId;
  int _channelSeq = 0;
  Timer? _pollTimer;
  Timer? _debounce;
  bool _visible = true;
  bool _disposed = false;

  static Future<SupabaseRepo> open({
    required String url,
    required String publishableKey,
    required String slug,
  }) async {
    validateSupabaseUrl(url, isRelease: kReleaseMode);
    if (publishableKey.trim().isEmpty) {
      throw ArgumentError('Missing HOLDWELL_KEY');
    }
    await Supabase.initialize(
      url: url.trim(),
      publishableKey: publishableKey.trim(),
      authOptions: const FlutterAuthClientOptions(detectSessionInUri: false),
    );
    return SupabaseRepo._(Supabase.instance.client, slug.trim().isEmpty ? 'naseem' : slug.trim());
  }

  /// Single-flight anonymous sign-in: concurrent first taps share one session.
  Future<void> _beSomeone() {
    return _signingIn ??= () async {
      try {
        if (_client.auth.currentSession != null) return;
        await _client.auth.signInAnonymously();
      } catch (e) {
        throw mapSupabaseError(e);
      } finally {
        _signingIn = null;
      }
    }();
  }

  Future<dynamic> _rpc(String fn, Map<String, dynamic> args) async {
    try {
      return await _client.rpc<dynamic>(fn, params: args);
    } catch (e) {
      throw mapSupabaseError(e);
    }
  }

  void _tell() {
    if (_disposed || _debounce != null) return;
    _debounce = Timer(const Duration(milliseconds: 50), () {
      _debounce = null;
      if (_disposed) return;
      for (final f in _listeners.toList()) {
        f();
      }
    });
  }

  void _syncPoll() {
    final shouldPoll = !_disposed && _visible && _listeners.isNotEmpty;
    if (shouldPoll && _pollTimer == null) {
      _pollTimer = Timer.periodic(_pollEvery, (_) {
        if (_visible && !_disposed) _tell();
      });
    } else if (!shouldPoll && _pollTimer != null) {
      _pollTimer!.cancel();
      _pollTimer = null;
    }
  }

  void _startRealtime() {
    if (_authSub != null) return;
    _attachChannel(_client.auth.currentSession?.user.id);
    _authSub = _client.auth.onAuthStateChange.listen((data) {
      final userId = data.session?.user.id;
      if (userId == _channelUserId) return;
      // Deferred so we don't collide with auth's internal lock.
      Future<void>.delayed(Duration.zero, () {
        if (!_disposed) _attachChannel(userId);
      });
    });
  }

  void _attachChannel(String? userId) {
    _channelUserId = userId;
    final prev = _channel;
    if (prev != null) {
      unawaited(_client.removeChannel(prev));
      _channel = null;
    }
    if (userId == null || _disposed) return;
    _channel = _client
        .channel('bookings-${++_channelSeq}')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'bookings',
          callback: (_) => _tell(),
        )
        .subscribe();
  }

  @override
  Future<ShopPage?> shop() async {
    final data = await _rpc('shop_page', {'p_slug': slug});
    if (data == null) return null;
    return ShopPage.of(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<List<Busy>> busy(DateTime from, DateTime to) async {
    final data = await _rpc('busy_times', {
      'p_slug': slug,
      'p_from': from.toUtc().toIso8601String(),
      'p_to': to.toUtc().toIso8601String(),
    });
    return [
      for (final row in data as List) Busy.of(Map<String, dynamic>.from(row as Map)),
    ];
  }

  @override
  Future<Booking> hold(Ask ask) async {
    await _beSomeone();
    try {
      final data = await _rpc('hold_time', {
        'p_slug': slug,
        'p_service': ask.serviceId,
        'p_person': ask.personId,
        'p_start': ask.start.toUtc().toIso8601String(),
        'p_lang': ask.lang.name,
        'p_request_id': ask.requestId,
      });
      return Booking.of(Map<String, dynamic>.from(data as Map));
    } finally {
      _tell();
    }
  }

  @override
  Future<Booking> confirm(String id, String name, String phone) async {
    try {
      final data = await _rpc('confirm_key', {
        'p_id': id,
        'p_name': name,
        'p_phone': phone,
      });
      return Booking.of(Map<String, dynamic>.from(data as Map));
    } finally {
      _tell();
    }
  }

  @override
  Future<void> letGo(String id) async {
    try {
      await _rpc('let_go', {'p_id': id});
    } finally {
      _tell();
    }
  }

  @override
  Future<Booking> handBack(String id) async {
    try {
      final data = await _rpc('hand_back', {'p_id': id});
      return Booking.of(Map<String, dynamic>.from(data as Map));
    } finally {
      _tell();
    }
  }

  @override
  Future<List<Booking>> mine() async {
    // Only looking never creates an anonymous user.
    if (_client.auth.currentSession == null) return const [];
    final data = await _rpc('my_keys', {'p_slug': slug});
    return [
      for (final row in data as List) Booking.of(Map<String, dynamic>.from(row as Map)),
    ];
  }

  @override
  void Function() watch(void Function() changed) {
    _listeners.add(changed);
    _startRealtime();
    _syncPoll();
    return () {
      _listeners.remove(changed);
      _syncPoll();
    };
  }

  @override
  void setVisible(bool visible) {
    if (_visible == visible) return;
    _visible = visible;
    _syncPoll();
  }

  @override
  void dispose() {
    _disposed = true;
    _pollTimer?.cancel();
    _pollTimer = null;
    _debounce?.cancel();
    _debounce = null;
    unawaited(_authSub?.cancel());
    _authSub = null;
    final ch = _channel;
    _channel = null;
    if (ch != null) unawaited(_client.removeChannel(ch));
    _listeners.clear();
  }
}
