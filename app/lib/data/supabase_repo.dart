import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'repo.dart';
import 'types.dart';

const _pollEvery = Duration(seconds: 30);

/// Long enough for our own action and its live notice to share one read.
const _tellAfter = Duration(milliseconds: 300);

/// A build for a real shop has both. With only one of them it must fail, not show invented times.
bool isDemoBuild({required String url, required String key}) => url.isEmpty && key.isEmpty;

/// Three digits are an HTTP status: the answer came from a gateway, not from the database.
/// PGRST000 to PGRST003 say the API can't reach the database.
int? _statusIn(String? code) {
  if (code == null) return null;
  if (RegExp(r'^PGRST00[0-3]$').hasMatch(code)) return 503;
  return code.length == 3 ? int.tryParse(code) : null;
}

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

/// No address or no way to it. Once connected, a broken line may still have delivered the question.
bool _neverConnected(SocketException e) =>
    e.message.startsWith('Failed host lookup') ||
    e.message.startsWith('Connection failed') ||
    e.message.startsWith('Connection refused') ||
    // ENETDOWN, ENETUNREACH, ECONNREFUSED and EHOSTUNREACH on Android, and refused on Windows, where tests run too.
    const {100, 101, 111, 113, 1225}.contains(e.osError?.errorCode);

/// Converts a database, auth, or network error into [Refused] only when it is known.
/// Unknown database errors stay plain exceptions so the UI shows "Something went wrong here."
Object mapSupabaseError(Object error) {
  if (error is Refused) return error;
  if (error is PostgrestException) {
    final p = Problem.of(error.message, code: error.code, status: _statusIn(error.code));
    if (p != null) return Refused(p);
    return error;
  }
  // Signing in again comes before the call itself.
  if (error is AuthRetryableFetchException) return const Refused(Problem.offline, sent: false);
  if (error is AuthException) {
    final status = int.tryParse(error.statusCode ?? '');
    if (status == 0 || (status ?? 0) >= 500) return const Refused(Problem.offline);
    if (status == 401 || status == 403) return const Refused(Problem.notAllowed);
    return error;
  }
  if (error is SocketException) return Refused(Problem.offline, sent: !_neverConnected(error));
  if (error is HandshakeException) return const Refused(Problem.offline, sent: false);
  if (error is TimeoutException || error is HttpException) return const Refused(Problem.offline);
  // ClientException from package:http (e.g. failed host lookup).
  if (error.runtimeType.toString().contains('ClientException')) {
    return const Refused(Problem.offline);
  }
  return error;
}

/// Reads the server's clock from the Date of every answer, so a wrong phone clock doesn't matter.
class _ServerClock extends http.BaseClient {
  final _inner = http.Client();
  Duration? _ahead;

  DateTime? get now => _ahead == null ? null : DateTime.now().toUtc().add(_ahead!);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final answer = await _inner.send(request);
    final date = answer.headers['date'];
    if (date != null) {
      try {
        _ahead = HttpDate.parse(date).difference(DateTime.now());
      } on HttpException {
        // An unreadable date leaves the last good one.
      }
    }
    return answer;
  }

  @override
  void close() => _inner.close();
}

/// The real database behind the same [Repo] door as [DemoRepo].
/// Keeps one [SupabaseClient], signs in anonymously once on first hold,
/// refreshes every 30s only while visible, and re-reads on Realtime notices.
class SupabaseRepo implements Repo {
  SupabaseRepo._(this._client, this._serverClock, this.slug, this._timeout);

  final SupabaseClient _client;
  final _ServerClock _serverClock;
  final Duration _timeout;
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
    Duration timeout = const Duration(seconds: 10),
  }) async {
    validateSupabaseUrl(url, isRelease: kReleaseMode);
    if (publishableKey.trim().isEmpty) {
      throw ArgumentError('Missing HOLDWELL_KEY');
    }
    final serverClock = _ServerClock();
    await Supabase.initialize(
      url: url.trim(),
      publishableKey: publishableKey.trim(),
      httpClient: serverClock,
      authOptions: const FlutterAuthClientOptions(detectSessionInUri: false),
    );
    return SupabaseRepo._(Supabase.instance.client, serverClock, slug.trim().isEmpty ? 'naseem' : slug.trim(), timeout);
  }

  /// Single-flight anonymous sign-in: concurrent first taps share one session.
  Future<void> _beSomeone() async {
    if (_client.auth.currentSession != null) return;
    try {
      await (_signingIn ??= _client.auth.signInAnonymously().timeout(_timeout).whenComplete(() => _signingIn = null));
    } catch (e) {
      throw _notSent(e);
    }
  }

  /// Signing in comes before the call itself, so whatever went wrong here, the call never left.
  static Object _notSent(Object error) {
    final e = mapSupabaseError(error);
    return e is Refused ? Refused(e.problem, sent: false) : e;
  }

  Future<dynamic> _rpc(String fn, Map<String, dynamic> args) async {
    final signIn = _client.auth.currentSession?.accessToken;
    Future<dynamic> call() => _client.rpc<dynamic>(fn, params: args).timeout(_timeout);
    try {
      try {
        return await call();
      } on PostgrestException catch (e) {
        if (signIn == null || !_signInIsOver(e)) rethrow;
      }
      await _renew(signIn);
      return await call();
    } catch (e) {
      throw mapSupabaseError(e);
    }
  }

  /// The client judges its sign-in by the phone's clock, and that one can be behind. The API refuses
  /// such a call before it reaches the database, so it is safe to send it again.
  static bool _signInIsOver(PostgrestException e) => e.code == 'PGRST301' || e.code == 'PGRST303';

  Future<void> _renew(String old) async {
    // Another call may have renewed it meanwhile.
    if (_client.auth.currentSession?.accessToken != old) return;
    try {
      await _client.auth.refreshSession().timeout(_timeout);
    } catch (e) {
      throw _notSent(e);
    }
  }

  void _tell() {
    if (_disposed || _debounce != null) return;
    _debounce = Timer(_tellAfter, () {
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
      _pollTimer = Timer.periodic(_pollEvery, (_) => _tell());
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
    }, onError: (Object _) {
      // A sign-in that couldn't be renewed. The next call says what is wrong.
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
    final data = await _rpc('hold_time', {
      'p_slug': slug,
      'p_service': ask.serviceId,
      'p_person': ask.personId,
      'p_start': ask.start.toUtc().toIso8601String(),
      'p_lang': ask.lang.name,
      'p_request_id': ask.requestId,
    });
    _tell();
    return Booking.of(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<Booking> confirm(String id, String name, String phone) async {
    final data = await _rpc('confirm_key', {
      'p_id': id,
      'p_name': name,
      'p_phone': phone,
    });
    _tell();
    return Booking.of(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<void> letGo(String id) async {
    await _rpc('let_go', {'p_id': id});
    _tell();
  }

  @override
  Future<Booking> handBack(String id) async {
    final data = await _rpc('hand_back', {'p_id': id});
    _tell();
    return Booking.of(Map<String, dynamic>.from(data as Map));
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
  String? get customer => _client.auth.currentSession?.user.id;

  @override
  DateTime? get serverNow => _serverClock.now;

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
