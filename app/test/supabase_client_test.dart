import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:holdwell/data/supabase_repo.dart';
import 'package:holdwell/data/types.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Answers like Supabase does, on this computer only.
class _Server {
  late final HttpServer _http;
  int signUps = 0;

  /// The function that was called, and whether the caller was signed in.
  final calls = <(String, bool)>[];
  final bodies = <String, Map<String, dynamic>>{};

  /// A status and a body instead of the good answer. Status 0 means no answer at all.
  final broken = <String, (int, String)>{};
  Duration clockAhead = Duration.zero;

  /// The sign-in the shop calls run out, whatever the phone thinks.
  String? over;
  String overCode = 'PGRST303';

  /// Holds back the first answer of this name until it completes.
  final late = <String, Future<void>>{};
  int renewed = 0;
  final joined = Completer<void>();
  WebSocket? _live;
  String? _topic, _joinRef;

  String get url => 'http://127.0.0.1:${_http.port}';

  Future<void> start() async {
    _http = await HttpServer.bind('127.0.0.1', 0);
    _http.listen(_answer);
  }

  Future<void> stop() => _http.close(force: true);

  Future<void> _answer(HttpRequest q) async {
    if (q.uri.path.endsWith('/websocket')) return _liveUpdates(await WebSocketTransformer.upgrade(q));
    final name = q.uri.pathSegments.last;
    final body = await utf8.decoder.bind(q).join();
    calls.add((name, (q.headers.value('authorization') ?? '').contains('.')));
    if (body.isNotEmpty) bodies[name] = jsonDecode(body) as Map<String, dynamic>;
    final r = q.response..headers.date = DateTime.now().add(clockAhead);
    final ranOut = over != null && q.headers.value('authorization') == 'Bearer $over';
    final bad = ranOut && name != 'token' ? (401, '{"code":"$overCode","message":"JWT expired","details":null,"hint":null}') : broken[name];
    if (bad?.$1 == 0) return;
    await late.remove(name);
    r.statusCode = bad?.$1 ?? 200;
    r.headers.contentType = bad == null ? ContentType.json : ContentType.html;
    r.write(bad?.$2 ?? jsonEncode(_good(name)));
    await r.close();
  }

  Object? _good(String name) => switch (name) {
    'signup' => _session(),
    'token' => _session(renew: true),
    'hold_time' || 'confirm_key' || 'hand_back' => _booking,
    'my_keys' => [_booking],
    'busy_times' => <Object>[],
    _ => null,
  };

  static const _booking = {
    'id': 'b1',
    'service_id': 's',
    'person_id': 'p',
    'starts_at': '2027-01-13T13:00:00+00:00',
    'ends_at': '2027-01-13T14:00:00+00:00',
    'status': 'held',
    'deposit_state': 'due',
    'price': 60000,
    'deposit_amount': 15000,
    'hand_back_hours': 24,
    'hold_until': '2027-01-12T13:00:00+00:00',
    'name': '',
    'phone': '',
    'lang': 'en',
    'made_at': '2027-01-12T12:50:00+00:00',
  };

  Map<String, Object> _session({bool renew = false}) {
    renew ? renewed++ : signUps++;
    String part(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
    final id = 'a0000000-0000-4000-8000-00000000000$signUps';
    final until = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600;
    return {
      'access_token': [
        part({'alg': 'HS256', 'typ': 'JWT'}),
        part({'sub': id, 'exp': until, 'role': 'authenticated'}),
        part('made up $renewed'),
      ].join('.'),
      'token_type': 'bearer',
      'expires_in': 3600,
      'expires_at': until,
      'refresh_token': 'made-up-$signUps-$renewed',
      'user': {
        'id': id,
        'aud': 'authenticated',
        'role': 'authenticated',
        'created_at': '2027-01-01T00:00:00Z',
        'app_metadata': <String, Object>{},
        'user_metadata': <String, Object>{},
        'is_anonymous': true,
      },
    };
  }

  void _liveUpdates(WebSocket socket) {
    _live = socket;
    socket.listen((raw) {
      final [joinRef, ref, topic, event, _] = jsonDecode(raw as String) as List;
      final changes = [
        if (event == 'phx_join') {'id': 1, 'event': '*', 'schema': 'public', 'table': 'bookings'},
      ];
      socket.add(
        jsonEncode([
          joinRef,
          ref,
          topic,
          'phx_reply',
          {
            'status': 'ok',
            'response': {'postgres_changes': changes},
          },
        ]),
      );
      if (event == 'phx_join') {
        _topic = topic as String;
        _joinRef = joinRef as String?;
        if (!joined.isCompleted) joined.complete();
      }
    });
  }

  void bookingChanged() => _live!.add(
    jsonEncode([
      _joinRef,
      null,
      _topic,
      'postgres_changes',
      {
        'ids': [1],
        'data': {
          'type': 'INSERT',
          'schema': 'public',
          'table': 'bookings',
          'commit_timestamp': '2027-01-12T12:50:00Z',
          'columns': <Object>[],
          'record': <String, Object>{},
          'errors': null,
        },
      },
    ]),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Server server;
  late SupabaseRepo repo;
  final start = DateTime.utc(2027, 1, 13, 13);
  Ask ask(String id) => Ask(serviceId: 's', personId: 'p', start: start, lang: Lang.ar, requestId: id);
  Matcher refused(Problem p) => throwsA(isA<Refused>().having((e) => e.problem, 'problem', p));

  Matcher lost({required bool sent}) =>
      throwsA(isA<Refused>().having((e) => (e.problem, e.sent), 'problem and sent', (Problem.offline, sent)));

  Future<void> open({Duration timeout = const Duration(milliseconds: 400)}) async {
    HttpOverrides.global = null; // the test binding blocks even this computer
    SharedPreferences.setMockInitialValues({});
    server = _Server();
    await server.start();
    repo = await SupabaseRepo.open(
      url: server.url,
      publishableKey: 'made-up',
      slug: 'naseem',
      timeout: timeout,
    );
  }

  Future<void> close() async {
    repo.dispose();
    await Supabase.instance.dispose();
    await server.stop();
  }

  group('with a server', () {
    setUp(() => open());
    tearDown(close);

    test('two first taps become one customer, and looking makes none', () async {
      await repo.busy(start, start);
      expect(await repo.mine(), isEmpty);
      expect(server.signUps, 0);
      await Future.wait([repo.hold(ask('1')), repo.hold(ask('2'))]);
      expect(server.signUps, 1);
      expect(server.calls.where((c) => c.$1 == 'hold_time'), everyElement(('hold_time', true)));
      expect(await repo.mine(), hasLength(1));
    });

    test('a lost session signs in again', () async {
      await repo.hold(ask('1'));
      await repo.hold(ask('2'));
      await Supabase.instance.client.auth.signOut(scope: SignOutScope.local);
      await repo.hold(ask('3'));
      expect(server.signUps, 2);
      expect(server.calls.last, ('hold_time', true));
    });

    test('a sign-in that failed can be tried again', () async {
      server.broken['signup'] = (503, '<html>busy</html>');
      await expectLater(repo.hold(ask('1')), refused(Problem.offline));
      server.broken.clear();
      await repo.hold(ask('1'));
      expect(server.signUps, 1);
    });

    test('a hold sends the request ID it was given', () async {
      await repo.hold(ask('the-id'));
      expect(server.bodies['hold_time'], {
        'p_slug': 'naseem',
        'p_service': 's',
        'p_person': 'p',
        'p_start': '2027-01-13T13:00:00.000Z',
        'p_lang': 'ar',
        'p_request_id': 'the-id',
      });
    });

    test('no answer ends as no connection, for a hold and for a sign-in', () async {
      server.broken['signup'] = (0, '');
      await expectLater(repo.hold(ask('1')), refused(Problem.offline));
      server.broken.clear();
      await repo.hold(ask('1'));
      server.broken['hold_time'] = (0, '');
      await expectLater(repo.hold(ask('2')), refused(Problem.offline));
    });

    test('a busy gateway or API is no connection, an unknown error is not', () async {
      for (final bad in [
        (502, '<html>Bad gateway</html>'),
        (503, '<html>Busy</html>'),
        (503, '{"code":"PGRST002","message":"Could not query the database","details":null,"hint":null}'),
      ]) {
        server.broken['busy_times'] = bad;
        await expectLater(repo.busy(start, start), refused(Problem.offline));
      }
      server.broken['busy_times'] = (500, '{"code":"42703","message":"column x does not exist"}');
      await expectLater(repo.busy(start, start), throwsA(isA<PostgrestException>()));
    });

    test('no network at sign-in is no connection', () async {
      await server.stop();
      await expectLater(repo.hold(ask('1')), refused(Problem.offline));
    });

    test('hanging back without an answer may have arrived', () async {
      await repo.hold(ask('1'));
      server.broken['hand_back'] = (0, '');
      await expectLater(repo.handBack('b1'), lost(sent: true));
      server.broken['hand_back'] = (502, '<html>Bad gateway</html>');
      await expectLater(repo.handBack('b1'), lost(sent: true));
      server.broken.clear();
      expect((await repo.handBack('b1')).id, 'b1');
      expect(server.bodies['hand_back'], {'p_id': 'b1'});
    });

    test('a sign-in that ran out before the phone noticed is renewed once', () async {
      await repo.hold(ask('1'));
      server
        ..over = Supabase.instance.client.auth.currentSession!.accessToken
        ..calls.clear();
      final (keys, _) = await (repo.mine(), repo.busy(start, start)).wait;
      expect(keys, hasLength(1));
      expect((server.renewed, server.signUps), (1, 1));
      expect(repo.customer, 'a0000000-0000-4000-8000-000000000001');
      expect(server.calls.where((c) => c.$1 == 'my_keys'), hasLength(2));
      expect((await repo.handBack('b1')).id, 'b1');
      expect(server.renewed, 1);
    });

    test('a call that is refused later uses what was renewed meanwhile, also from an older API', () async {
      await repo.hold(ask('1'));
      final slow = Completer<void>();
      server
        ..overCode = 'PGRST301'
        ..over = Supabase.instance.client.auth.currentSession!.accessToken
        ..late['busy_times'] = slow.future;
      final wall = repo.busy(start, start);
      expect(await repo.mine(), hasLength(1));
      expect(server.renewed, 1);
      slow.complete();
      expect(await wall, isEmpty);
      expect(server.renewed, 1);
    });

    test('a refusal that renewing does not cure is said, not asked for ever', () async {
      await repo.hold(ask('1'));
      server.broken['my_keys'] = (401, '{"code":"PGRST303","message":"JWT issued at future","details":null,"hint":null}');
      server.calls.clear();
      await expectLater(repo.mine(), throwsA(isA<PostgrestException>()));
      expect([for (final c in server.calls) c.$1], ['my_keys', 'token', 'my_keys']);
    });

    test('no way to renew it is no connection, and nothing was sent', () async {
      await repo.hold(ask('1'));
      repo.watch(() {});
      server
        ..over = Supabase.instance.client.auth.currentSession!.accessToken
        ..broken['token'] = (0, '');
      await expectLater(repo.handBack('b1'), lost(sent: false));
      expect(repo.customer, isNotNull);
    });

    test('a renewal that fails in the background is nobody\'s crash', () async {
      await repo.hold(ask('1'));
      repo.watch(() {});
      final loose = <Object>[];
      await runZonedGuarded(() async {
        // What the client does by itself when a sign-in can't be renewed.
        // ignore: invalid_use_of_internal_member
        Supabase.instance.client.auth.notifyException(AuthRetryableFetchException());
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }, (e, _) => loose.add(e));
      expect(loose, isEmpty);
    });

    test('a hold whose sign-in got no answer was never sent', () async {
      server.broken['signup'] = (0, '');
      await expectLater(repo.hold(ask('1')), lost(sent: false));
      expect(server.calls.where((c) => c.$1 == 'hold_time'), isEmpty);
    });

    test('says who my keys are about', () async {
      expect(repo.customer, isNull);
      await repo.hold(ask('1'));
      expect(repo.customer, 'a0000000-0000-4000-8000-000000000001');
      server.broken['my_keys'] = (0, '');
      await expectLater(repo.mine(), refused(Problem.offline));
      expect(repo.customer, isNotNull, reason: 'a lost answer is not a lost sign-in');
      await Supabase.instance.client.auth.signOut(scope: SignOutScope.local);
      expect(repo.customer, isNull);
    });

    test('knows the server\'s clock from its answers', () async {
      expect(repo.serverNow, isNull);
      server.clockAhead = const Duration(minutes: 11);
      await repo.busy(start, start);
      final ahead = repo.serverNow!.difference(DateTime.now());
      expect((ahead - const Duration(minutes: 11)).abs(), lessThan(const Duration(seconds: 2)));
    });

    test('tells once after an action and its live notice, and again for someone else\'s', () async {
      var told = 0;
      await repo.hold(ask('1')); // signed in, so there is somebody to send live updates to
      repo.watch(() => told++);
      await server.joined.future.timeout(const Duration(seconds: 5));
      await Future<void>.delayed(const Duration(milliseconds: 500));
      told = 0;

      await repo.confirm('b1', 'Mona', '');
      await Future<void>.delayed(const Duration(milliseconds: 100));
      server.bookingChanged();
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(told, 1);

      server.bookingChanged();
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(told, 2);
    });
  });

  test('hanging back with no way to the shop never left the phone', () async {
    // Windows needs two seconds to say that nobody listens.
    await open(timeout: const Duration(seconds: 8));
    await repo.hold(ask('1'));
    await server.stop();
    await Future<void>.delayed(const Duration(milliseconds: 100)); // the open line notices
    await expectLater(repo.handBack('b1'), lost(sent: false));
    await close();
  });

  testWidgets('checks every 30 seconds, but not while the wall is hidden', (t) async {
    await t.runAsync(open);
    var told = 0;
    final stop = repo.watch(() => told++);
    await t.pump(const Duration(seconds: 31));
    expect(told, 1);
    repo.setVisible(false);
    await t.pump(const Duration(minutes: 5));
    expect(told, 1);
    repo.setVisible(true);
    await t.pump(const Duration(seconds: 31));
    expect(told, 2);
    stop();
    await t.pump(const Duration(minutes: 5));
    expect(told, 2);
    await t.runAsync(close);
  });
}
