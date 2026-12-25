import 'dart:async';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:holdwell/data/clock.dart';
import 'package:holdwell/data/demo.dart';
import 'package:holdwell/data/demo_repo.dart';
import 'package:holdwell/data/repo.dart';
import 'package:holdwell/data/store.dart';
import 'package:holdwell/data/types.dart';
import 'package:holdwell/keep/prefs.dart';

const _offline = Refused(Problem.offline);

/// The demo shop behind a bad line: an answer can get lost after the shop saved it, or come late.
class _BadLine implements Repo {
  _BadLine(this.shopSide);
  final DemoRepo shopSide;

  /// Thrown once, after the shop did its work.
  Object? loseHold, loseConfirm;

  /// Thrown once, before anything reaches the shop.
  Object? failConfirm;

  /// Thrown until cleared.
  Object? shopError, busyError, mineError;
  Completer<void>? holdMine;
  Booking? answerHoldWith;
  ShopPage page = demoPage;
  Future<void> Function(Ask ask)? beforeHold;

  final asked = <String>[], confirmed = <String>[], letGone = <String>[];
  final visible = <bool>[];
  int busyReads = 0, mineReads = 0;

  void cut() => shopError = busyError = mineError = _offline;
  void mend() => shopError = busyError = mineError = null;

  @override
  Future<ShopPage?> shop() async => shopError == null ? page : throw shopError!;
  @override
  Future<List<Busy>> busy(DateTime from, DateTime to) async {
    busyReads++;
    return busyError == null ? shopSide.busy(from, to) : throw busyError!;
  }

  @override
  Future<Booking> hold(Ask ask) async {
    asked.add(ask.requestId);
    await beforeHold?.call(ask);
    final made = answerHoldWith ?? await shopSide.hold(ask);
    final e = loseHold;
    loseHold = null;
    return e == null ? made : throw e;
  }

  @override
  Future<Booking> confirm(String id, String name, String phone) async {
    confirmed.add(id);
    final before = failConfirm;
    failConfirm = null;
    if (before != null) throw before;
    final booked = await shopSide.confirm(id, name, phone);
    final e = loseConfirm;
    loseConfirm = null;
    return e == null ? booked : throw e;
  }

  @override
  Future<void> letGo(String id) {
    letGone.add(id);
    return shopSide.letGo(id);
  }

  @override
  Future<Booking> handBack(String id) => shopSide.handBack(id);
  @override
  Future<List<Booking>> mine() async {
    mineReads++;
    if (mineError != null) throw mineError!;
    final rows = await shopSide.mine();
    final gate = holdMine;
    holdMine = null;
    await gate?.future;
    return rows;
  }

  @override
  String? get customer => shopSide.customer;
  @override
  DateTime? get serverNow => shopSide.serverNow;
  @override
  void Function() watch(void Function() changed) => shopSide.watch(changed);
  @override
  void setVisible(bool v) => visible.add(v);
  @override
  void dispose() => shopSide.dispose();
}

class _FullPhone extends MemoryKeepStore {
  @override
  Future<void> savePendingHold(PendingHold hold) async => throw Exception('disk full');
}

class _FullAfterHold extends MemoryKeepStore {
  @override
  Future<void> clearPendingHold() async => throw Exception('disk full');
  @override
  Future<void> saveContact(String name, String phone) async => throw Exception('disk full');
}

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  final cairo = Clock(demoPage.shop.timezone);
  final base = DateTime.utc(2027, 1, 12, 9, 19);
  DateTime slot(int day) => cairo.instant(addDays(cairo.day(base), day), 15 * 60)!;
  final at = slot(1);
  final nadia = demoPage.people.first;

  late DateTime server;

  /// How far the phone's clock is ahead of the shop's.
  late Duration skew;
  late _BadLine line;
  late MemoryKeepStore keep;

  WallStore open() {
    final s = WallStore(repo: line, keep: keep, initialLang: Lang.en, now: () => server.add(skew));
    addTearDown(s.dispose);
    return s;
  }

  Future<WallStore> started() async {
    final s = open();
    await s.start();
    return s;
  }

  Ask ask(String id, [DateTime? when]) => Ask(
    serviceId: demoPage.services[1].id,
    personId: nadia.id,
    start: when ?? at,
    lang: Lang.en,
    requestId: id,
  );
  Booking inHand(WallStore s) => (s.side as SideHeld).booking;
  Future<List<Booking>> saved() => line.shopSide.mine();

  setUp(() {
    server = base;
    skew = Duration.zero;
    line = _BadLine(DemoRepo(now: () => server));
    keep = MemoryKeepStore();
  });

  group('a hold without an answer', () {
    test('is found in my keys, whatever the error was', () async {
      for (final e in [_offline, Exception('odd answer')]) {
        line = _BadLine(DemoRepo(now: () => server))..loseHold = e;
        final s = await started();
        expect(await s.take(at, nadia), isTrue);
        expect((s.side is SideHeld, s.problem, s.unexpectedError, s.checking), (true, null, false, false));
        expect(await saved(), hasLength(1));
      }
    });

    test('never says that nothing changed before my keys said so, and shows the key when the line is back', () async {
      final s = await started();
      line
        ..loseHold = _offline
        ..cut();
      expect(await s.take(at, nadia), isFalse);
      expect((s.checking, s.problem, s.working), (true, null, false));

      line.mend();
      await s.tryAgain();
      expect(inHand(s).id, (await saved()).single.id);
      expect((s.checking, s.problem), (false, null));
    });

    test('says nothing was changed once my keys says so', () async {
      final s = await started();
      line
        ..beforeHold = ((_) async => throw _offline)
        ..cut();
      await s.take(at, nadia);
      line.mend();
      await s.refreshMine();
      expect((s.checking, s.problem), (true, null), reason: 'it may still be on its way');
      server = server.add(const Duration(minutes: 1));
      await s.refreshMine();
      expect((s.side is SidePick, s.checking, s.problem), (true, false, Problem.offline));
    });

    test('that never left the phone changed nothing, and says so at once', () async {
      final s = await started();
      line
        ..beforeHold = ((_) async => throw const Refused(Problem.offline, sent: false))
        ..cut();
      expect(await s.take(at, nadia), isFalse);
      expect((s.checking, s.problem, s.working, s.away), (false, Problem.offline, false, null));
      expect(await keep.readPendingHold(), isNull);
    });

    test('waits a minute from the last try that was sent, not from one that never left', () async {
      final s = await started();
      line
        ..beforeHold = ((_) async => throw _offline)
        ..cut();
      await s.take(at, nadia);
      server = server.add(const Duration(seconds: 50));
      line.beforeHold = (_) async => throw const Refused(Problem.offline, sent: false);
      await s.take(at, nadia);
      expect(s.checking, isTrue);
      server = server.add(const Duration(seconds: 10));
      line.mend();
      await s.refreshMine();
      expect((s.checking, s.problem), (false, Problem.offline));
    });

    test('keeps its request ID when the second try never left the phone', () async {
      final s = await started();
      line
        ..loseHold = _offline
        ..cut();
      await s.take(at, nadia);
      line.beforeHold = (_) async => throw const Refused(Problem.offline, sent: false);
      await s.take(at, nadia);
      expect((s.checking, s.problem), (true, null), reason: 'the first one may have arrived');
      line
        ..beforeHold = null
        ..mend();
      expect(await s.take(at, nadia), isTrue);
      expect(line.asked.toSet(), hasLength(1));
      expect(await saved(), hasLength(1));
    });

    test('that reaches the shop after my keys was read still shows up', () async {
      final s = await started();
      late Ask arriving;
      line.beforeHold = (a) async {
        arriving = a;
        throw _offline;
      };
      await s.take(at, nadia);
      expect((s.checking, s.problem), (true, null));
      await line.shopSide.hold(arriving);
      await s.refreshMine();
      expect(s.side, isA<SideHeld>());
    });

    test('asks again with the same request ID, saved before it was sent, and another key gets a new one', () async {
      final s = await started();
      final before = <String?>[];
      line
        ..beforeHold = ((_) async => before.add((await keep.readPendingHold())?.requestId))
        ..loseHold = _offline
        ..cut();
      await s.take(at, nadia);
      server = server.add(const Duration(minutes: 4));
      line.mend();
      expect(await s.take(at, nadia), isTrue);
      expect(line.asked[1], line.asked[0]);
      expect(before, line.asked);
      expect(await saved(), hasLength(1));
      expect(s.heldSecondsLeft(inHand(s)), 360, reason: 'the time left, not a new ten minutes');

      expect(await s.take(slot(2), nadia), isTrue);
      expect(line.asked[2], isNot(line.asked[0]));
    });

    test('that ran out before the second try is not shown as held', () async {
      final s = await started();
      line
        ..loseHold = _offline
        ..cut();
      await s.take(at, nadia);
      server = server.add(const Duration(minutes: 11));
      line.mend();
      expect(await s.take(at, nadia), isFalse);
      expect((s.side is SidePick, s.problem), (true, Problem.holdOver));
      expect(await s.take(at, nadia), isTrue, reason: 'then it is a new request');
    });

    test('an answer whose time is already over is not shown as held', () async {
      final s = await started();
      line.answerHoldWith = await line.shopSide.hold(ask('old'));
      server = server.add(const Duration(minutes: 11));
      expect(await s.take(at, nadia), isFalse);
      expect((s.side is SidePick, s.problem), (true, Problem.holdOver));
    });

    test('put back after it was restored, the same key can be taken at once', () async {
      final s = await started();
      line
        ..loseHold = _offline
        ..cut();
      await s.take(at, nadia);
      line.mend();
      await s.refreshMine();
      final first = inHand(s).id;
      await s.putBack();
      expect(line.letGone, [first]);
      expect((s.side is SidePick, s.away), (true, null));
      expect(await saved(), isEmpty);
      expect(await s.take(at, nadia), isTrue);
      expect(s.problem, isNull);
    });
  });

  group('a payment without an answer', () {
    test('two taps on Pay send one', () async {
      final s = await started();
      await s.take(at, nadia);
      expect(await Future.wait([s.confirm('Mona', '010'), s.confirm('Mona', '010')]), [true, false]);
      expect(line.confirmed, hasLength(1));
      expect(await keep.readContact(), ('Mona', '010'));
    });

    test('is found in my keys, whatever the error was', () async {
      for (final e in [_offline, Exception('odd answer')]) {
        line = _BadLine(DemoRepo(now: () => server))..loseConfirm = e;
        final s = await started();
        await s.take(at, nadia);
        expect(await s.confirm('Mona', ''), isTrue);
        expect((s.side is SideYours, s.unexpectedError), (true, false));
      }
    });

    test('is shown by the next read that works', () async {
      final s = await started();
      await s.take(at, nadia);
      line
        ..loseConfirm = _offline
        ..cut();
      expect(await s.confirm('Mona', ''), isFalse);
      expect((s.side is SideHeld, s.checking, s.problem), (true, true, null));
      line.mend();
      await s.refreshMine();
      expect((s.side is SideYours, s.checking), (true, false));
    });

    test('is never called run out before my keys was asked', () async {
      final s = await started();
      await s.take(at, nadia);
      line
        ..loseConfirm = _offline
        ..cut();
      await s.confirm('Mona', '');
      server = server.add(const Duration(minutes: 11));
      s.onLifecycleChanged(AppLifecycleState.resumed);
      await _settle();
      expect((s.side is SideHeld, s.checking, s.problem), (true, true, null));
      line.mend();
      s.onLifecycleChanged(AppLifecycleState.resumed);
      await _settle();
      expect((s.side is SideYours, s.problem), (true, null));
    });

    test('that never arrived does run out', () async {
      final s = await started();
      await s.take(at, nadia);
      line
        ..failConfirm = _offline
        ..cut();
      await s.confirm('Mona', '');
      server = server.add(const Duration(minutes: 11));
      line.mend();
      s.onLifecycleChanged(AppLifecycleState.resumed);
      await _settle();
      expect((s.side is SidePick, s.problem, s.checking), (true, Problem.holdOver, false));
    });

    test('that did arrive is not hidden by putting the key back', () async {
      final s = await started();
      await s.take(at, nadia);
      line
        ..loseConfirm = _offline
        ..cut();
      await s.confirm('Mona', '');
      await s.putBack();
      expect((s.side is SideHeld, s.checking, s.problem, s.working), (true, true, null, false));
      line.mend();
      await s.putBack();
      expect((s.side is SideYours, s.checking, s.working), (true, false, false));
    });

    test('that never arrived lets the key go back', () async {
      final s = await started();
      await s.take(at, nadia);
      line.failConfirm = _offline;
      await s.confirm('Mona', '');
      await s.putBack();
      expect((s.side is SidePick, s.problem), (true, null));
      expect(await saved(), isEmpty);
    });

    test('that failed for an unknown reason says so and keeps the key', () async {
      final s = await started();
      await s.take(at, nadia);
      line.failConfirm = Exception('odd answer');
      expect(await s.confirm('Mona', ''), isFalse);
      expect((s.side is SideHeld, s.checking, s.unexpectedError), (true, true, false));
      server = server.add(const Duration(minutes: 1));
      await s.refreshMine();
      expect((s.side is SideHeld, s.checking, s.unexpectedError, s.problem), (true, false, true, null));
    });

    testWidgets('is asked for every ten seconds, and found when it arrives late', (t) async {
      final s = open();
      await s.start();
      await s.take(at, nadia);
      final id = inHand(s).id;
      line.failConfirm = _offline;
      expect(await s.confirm('Mona', ''), isFalse);
      expect((s.checking, s.problem, s.working), (true, null, false));

      Future<void> tenSeconds() async {
        server = server.add(const Duration(seconds: 10));
        await t.pump(const Duration(seconds: 10));
      }

      await tenSeconds();
      expect((s.checking, s.problem), (true, null));
      await line.shopSide.confirm(id, 'Mona', '');
      await tenSeconds();
      expect((s.side is SideYours, s.checking), (true, false));
    });

    testWidgets('that never arrived says so after a minute, by itself and on the other screen too', (t) async {
      final s = open();
      await s.start();
      await s.take(at, nadia);
      line.failConfirm = _offline;
      await s.confirm('Mona', '');
      line.visible.clear();
      s.setTab(1);
      expect(line.visible, isEmpty, reason: 'the regular check goes on');
      for (var i = 0; i < 6; i++) {
        expect((s.checking, s.problem), (true, null));
        server = server.add(const Duration(seconds: 10));
        await t.pump(const Duration(seconds: 10));
      }
      expect((s.side is SideHeld, s.checking, s.problem), (true, false, Problem.offline));
      final reads = line.mineReads;
      await t.pump(const Duration(minutes: 2));
      expect(line.mineReads, reads);
      await s.putBack();
      expect(s.side, isA<SidePick>());
    });

    testWidgets('is asked for every ten seconds for one minute only, when the shop stays silent', (t) async {
      final s = open();
      await s.start();
      await s.take(at, nadia);
      line
        ..loseConfirm = _offline
        ..cut();
      await s.confirm('Mona', '');
      line.mineReads = 0;
      await t.pump(const Duration(minutes: 1));
      expect((line.mineReads, s.checking), (6, true));
      await t.pump(const Duration(minutes: 5));
      expect((line.mineReads, s.checking), (6, true));
      line.mend();
      await s.refreshMine();
      expect((s.side is SideYours, s.checking), (true, false));
    });

    test('that never left the phone changed nothing, unless one before it may have', () async {
      final s = await started();
      await s.take(at, nadia);
      line.failConfirm = const Refused(Problem.offline, sent: false);
      await s.confirm('Mona', '');
      expect((s.side is SideHeld, s.checking, s.problem), (true, false, Problem.offline));

      line
        ..loseConfirm = _offline
        ..cut();
      await s.confirm('Mona', '');
      line.failConfirm = const Refused(Problem.offline, sent: false);
      await s.confirm('Mona', '');
      expect((s.checking, s.problem), (true, null));
      line.mend();
      await s.refreshMine();
      expect(s.side, isA<SideYours>());
    });

    test('refused because the hold is over, the key goes home', () async {
      final s = await started();
      await s.take(at, nadia);
      line.failConfirm = const Refused(Problem.holdOver);
      expect(await s.confirm('Mona', ''), isFalse);
      expect((s.side is SidePick, s.away, s.problem), (true, null, Problem.holdOver));
    });
  });

  group('a phone clock that is wrong', () {
    for (final minutes in [11, -11]) {
      test('by $minutes minutes: a lost answer and a closed app still bring the key back', () async {
        skew = Duration(minutes: minutes);
        line.loseHold = _offline;
        final s = await started();
        expect(await s.take(at, nadia), isTrue);
        expect(s.heldSecondsLeft(inHand(s)), 600);

        server = server.add(const Duration(minutes: 3));
        keep = MemoryKeepStore(); // nothing saved on this phone yet
        final again = await started();
        expect(again.heldSecondsLeft(inHand(again)), 420);
      });
    }

    test('corrected later, with the app closed or open, the countdown stays right', () async {
      skew = const Duration(minutes: 10);
      final s = await started();
      await s.take(at, nadia);
      server = server.add(const Duration(minutes: 5));
      skew = Duration.zero;
      final again = await started();
      expect(again.heldSecondsLeft(inHand(again)), 300);

      skew = const Duration(minutes: 10);
      again.onLifecycleChanged(AppLifecycleState.resumed);
      await _settle();
      expect(again.heldSecondsLeft(inHand(again)), 300);
      expect(again.problem, isNull);
    });

    test('uses the saved difference until the server answers', () async {
      await keep.saveClockOffsetMs(-600000);
      line.cut();
      final s = await started();
      expect(s.shopNow, base.subtract(const Duration(minutes: 10)));
    });
  });

  group('bringing a hold back', () {
    test('a plain read that overtakes it does not cancel it', () async {
      await line.shopSide.hold(ask('r'));
      final gate = Completer<void>();
      line.holdMine = gate;
      final s = open();
      final starting = s.start();
      await _settle();
      s.setTab(1);
      await _settle();
      gate.complete();
      await starting;
      expect((s.side is SideHeld, s.tab), (true, 0));
    });

    test('of two live holds the newest one comes back', () async {
      await line.shopSide.hold(ask('old'));
      server = server.add(const Duration(minutes: 1));
      final newest = await line.shopSide.hold(ask('new', slot(2)));
      final s = await started();
      expect(inHand(s).id, newest.id);
    });

    test('also when the app comes back to the front', () async {
      final s = await started();
      await line.shopSide.hold(ask('r'));
      s.onLifecycleChanged(AppLifecycleState.paused);
      expect(s.side, isA<SidePick>());
      s.onLifecycleChanged(AppLifecycleState.resumed);
      await _settle();
      expect(s.side, isA<SideHeld>());
    });

    test('a late answer of my keys never replaces a newer one', () async {
      final s = await started();
      final gate = Completer<void>();
      line.holdMine = gate;
      final slow = s.refreshMine();
      await _settle();
      await line.shopSide.hold(ask('r'));
      await s.refreshMine();
      gate.complete();
      await slow;
      expect(s.mine, hasLength(1));
    });
  });

  testWidgets('the countdown sends the key home by itself', (t) async {
    final s = open();
    await s.start();
    await s.take(at, nadia);
    server = server.add(const Duration(minutes: 11));
    await t.pump(const Duration(seconds: 1));
    expect((s.side is SidePick, s.problem), (true, Problem.holdOver));
  });

  group('a phone that cannot save', () {
    test('does not lock the wall, and sends nothing it could not ask again', () async {
      keep = _FullPhone();
      final s = await started();
      expect(await s.take(at, nadia), isFalse);
      expect((s.working, s.unexpectedError, s.away), (false, true, null));
      expect(line.asked, isEmpty);
    });

    test('still shows the key and the booking', () async {
      keep = _FullAfterHold();
      final s = await started();
      expect(await s.take(at, nadia), isTrue);
      expect(await s.confirm('Mona', ''), isTrue);
      expect(s.side, isA<SideYours>());
    });
  });

  group('reading in the background', () {
    test('an old error goes away with the next good read', () async {
      final s = await started();
      line.busyError = line.mineError = Exception('odd answer');
      await s.tryAgain();
      expect(s.unexpectedError, isTrue);
      line.mend();
      await s.tryAgain();
      expect(s.unexpectedError, isFalse);

      line.mineError = const Refused(Problem.notAllowed);
      await s.refreshMine();
      expect(s.problem, Problem.notAllowed);
      line.mend();
      await s.refreshMine();
      expect(s.problem, isNull);
    });

    test('a good read does not hide why the last tap failed', () async {
      final s = await started();
      line.beforeHold = (_) async => throw const Refused(Problem.taken);
      await s.take(at, nadia);
      await s.tryAgain();
      expect(s.problem, Problem.taken);
    });

    test('coming back shows new prices, and loads a wall that failed', () async {
      line.cut();
      final s = await started();
      expect(s.page, isNull);
      line.mend();
      s.onLifecycleChanged(AppLifecycleState.resumed);
      await _settle();
      expect(s.page, isNotNull);

      final service = s.selectedService!;
      line.page = ShopPage(
        shop: demoPage.shop,
        people: demoPage.people,
        services: [
          for (final x in demoPage.services)
            x.id == service.id ? Service(id: x.id, name: x.name, minutes: x.minutes, price: 90000, deposit: 30000) : x,
        ],
      );
      s.onLifecycleChanged(AppLifecycleState.resumed);
      await _settle();
      expect((s.selectedService!.price, s.selectedService!.deposit), (90000, 30000));
    });

    test('one action reads the wall and my keys once', () async {
      final s = await started();
      Future<void> once(Future<Object?> Function() act) async {
        line.busyReads = line.mineReads = 0;
        await act();
        await _settle();
        expect((line.busyReads, line.mineReads), (1, 1));
      }

      await once(() => s.take(at, nadia));
      await once(s.putBack);
      await s.take(at, nadia);
      await _settle();
      await once(() => s.confirm('Mona', ''));
    });

    test('pauses on the other tab and in the background', () async {
      final s = await started();
      line.visible.clear();
      s
        ..setTab(1)
        ..setTab(0)
        ..onLifecycleChanged(AppLifecycleState.paused)
        ..onLifecycleChanged(AppLifecycleState.resumed);
      expect(line.visible, [false, true, false, true]);
    });
  });
}
