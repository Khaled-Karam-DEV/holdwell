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

class _FaultyRepo implements Repo {
  _FaultyRepo(this.inner);
  final DemoRepo inner;

  bool dropNextHoldAnswer = false;
  bool dropNextConfirmAnswer = false;
  bool failNextBusyOffline = false;
  Object? nextShopError;
  Object? nextHoldError;
  Completer<List<Busy>>? pendingFirstBusy;
  int busyCalls = 0;
  final List<String> holdRequestIds = [];

  @override
  Future<ShopPage?> shop() async {
    if (nextShopError != null) {
      final err = nextShopError!;
      nextShopError = null;
      throw err;
    }
    return inner.shop();
  }

  @override
  Future<List<Busy>> busy(DateTime from, DateTime to) {
    busyCalls++;
    if (failNextBusyOffline) {
      failNextBusyOffline = false;
      return Future.error(const Refused(Problem.offline));
    }
    if (pendingFirstBusy != null) {
      final c = pendingFirstBusy!;
      pendingFirstBusy = null;
      return c.future;
    }
    return inner.busy(from, to);
  }

  @override
  Future<Booking> hold(Ask ask) async {
    holdRequestIds.add(ask.requestId);
    if (nextHoldError != null) {
      final err = nextHoldError!;
      nextHoldError = null;
      throw err;
    }
    final made = await inner.hold(ask);
    if (dropNextHoldAnswer) {
      dropNextHoldAnswer = false;
      throw const Refused(Problem.offline);
    }
    return made;
  }

  @override
  Future<Booking> confirm(String id, String name, String phone) async {
    final booked = await inner.confirm(id, name, phone);
    if (dropNextConfirmAnswer) {
      dropNextConfirmAnswer = false;
      throw const Refused(Problem.offline);
    }
    return booked;
  }

  @override
  Future<void> letGo(String id) => inner.letGo(id);

  @override
  Future<Booking> handBack(String id) => inner.handBack(id);

  @override
  Future<List<Booking>> mine() => inner.mine();

  @override
  String? get customer => inner.customer;
  @override
  DateTime? get serverNow => inner.serverNow;
  @override
  void Function() watch(void Function() changed) => inner.watch(changed);

  @override
  void setVisible(bool visible) => inner.setVisible(visible);

  @override
  void dispose() => inner.dispose();
}

void main() {
  final cairo = Clock(demoPage.shop.timezone);
  final baseNow = DateTime.utc(2027, 1, 12, 9, 19);
  DateTime slot(int addDay, int minute) => cairo.instant(addDays(cairo.day(baseNow), addDay), minute)!;
  final nadia = demoPage.people.first;

  test('double tap sends one hold, and taking a second key lets go of the first', () async {
    final repo = _FaultyRepo(DemoRepo(now: () => baseNow));
    final keep = MemoryKeepStore();
    final store = WallStore(repo: repo, keep: keep, initialLang: Lang.en, now: () => baseNow);
    await store.start();

    final at1 = slot(1, 15 * 60);
    final results = await Future.wait([store.take(at1, nadia), store.take(at1, nadia)]);
    expect(results, [true, false]);
    expect(repo.holdRequestIds.length, 1);
    expect(store.side, isA<SideHeld>());
    final first = (store.side as SideHeld).booking;

    final at2 = slot(2, 15 * 60);
    final ok2 = await store.take(at2, nadia);
    expect(ok2, isTrue);
    final second = (store.side as SideHeld).booking;
    expect(second.id, isNot(first.id));
    await Future<void>.delayed(Duration.zero);
    final mine = await repo.mine();
    expect(mine.where((b) => b.status == Status.held).map((b) => b.id).toList(), [second.id]);
    store.dispose();
  });

  test('cut hold_time answer recovers the one saved booking instead of duplicating', () async {
    final repo = _FaultyRepo(DemoRepo(now: () => baseNow));
    final keep = MemoryKeepStore();
    final store = WallStore(repo: repo, keep: keep, initialLang: Lang.en, now: () => baseNow);
    await store.start();

    repo.dropNextHoldAnswer = true;
    final at = slot(1, 15 * 60);
    final ok = await store.take(at, nadia);
    expect(ok, isTrue);
    expect(store.side, isA<SideHeld>());
    expect((await repo.mine()).length, 1);
    store.dispose();
  });

  test('cut confirm_key answer recovers to Yours with one booking', () async {
    final repo = _FaultyRepo(DemoRepo(now: () => baseNow));
    final keep = MemoryKeepStore();
    final store = WallStore(repo: repo, keep: keep, initialLang: Lang.en, now: () => baseNow);
    await store.start();

    final at = slot(1, 15 * 60);
    await store.take(at, nadia);
    repo.dropNextConfirmAnswer = true;
    final ok = await store.confirm('Mariam Hassan', '01001234567');
    expect(ok, isTrue);
    expect(store.side, isA<SideYours>());
    expect((store.side as SideYours).booking.status, Status.booked);
    expect((await repo.mine()).length, 1);
    store.dispose();
  });

  test('reopening the app mid-hold restores the same key and remaining time', () async {
    String? savedDemo;
    final keep = MemoryKeepStore();
    final now = baseNow;

    final repo1 = DemoRepo(now: () => now, loadJson: () async => savedDemo, saveJson: (j) async => savedDemo = j);
    final store1 = WallStore(repo: repo1, keep: keep, initialLang: Lang.en, now: () => now);
    await store1.start();
    await store1.take(slot(1, 15 * 60), nadia);
    final heldId = (store1.side as SideHeld).booking.id;
    store1.dispose();

    // Two minutes later, reopen the app.
    final later = now.add(const Duration(minutes: 2));
    final repo2 = DemoRepo(now: () => later, loadJson: () async => savedDemo, saveJson: (j) async => savedDemo = j);
    final store2 = WallStore(repo: repo2, keep: keep, initialLang: Lang.en, now: () => later);
    await store2.start();
    expect(store2.side, isA<SideHeld>());
    final restored = (store2.side as SideHeld).booking;
    expect(restored.id, heldId);
    expect(store2.heldSecondsLeft(restored), 480);
    store2.dispose();
  });

  test('phone clock 10 minutes wrong still shows the accurate countdown', () async {
    final serverNow = baseNow;
    final wrongPhoneNow = baseNow.add(const Duration(minutes: 10));
    final repo = DemoRepo(now: () => serverNow);
    final keep = MemoryKeepStore();
    final store = WallStore(repo: repo, keep: keep, initialLang: Lang.en, now: () => wrongPhoneNow);
    await store.start();

    await store.take(slot(1, 15 * 60), nadia);
    final held = (store.side as SideHeld).booking;
    expect(store.heldSecondsLeft(held), 600);
    store.dispose();
  });

  test('hold expiring in background returns the key home on resume', () async {
    var now = baseNow;
    final repo = DemoRepo(now: () => now);
    final keep = MemoryKeepStore();
    final store = WallStore(repo: repo, keep: keep, initialLang: Lang.en, now: () => now);
    await store.start();

    await store.take(slot(1, 15 * 60), nadia);
    expect(store.side, isA<SideHeld>());

    store.onLifecycleChanged(AppLifecycleState.paused);
    now = now.add(const Duration(minutes: 11));
    store.onLifecycleChanged(AppLifecycleState.resumed);

    expect(store.side, isA<SidePick>());
    expect(store.problem, Problem.holdOver);
    expect(store.away, isNull);
    store.dispose();
  });

  test('late busy reply never overwrites a newer reply', () async {
    final inner = DemoRepo(now: () => baseNow);
    final repo = _FaultyRepo(inner);
    final keep = MemoryKeepStore();
    final store = WallStore(repo: repo, keep: keep, initialLang: Lang.en, now: () => baseNow);
    await store.start();

    final slow = Completer<List<Busy>>();
    repo.pendingFirstBusy = slow;
    final firstRefresh = store.refreshBusy();
    final secondRefresh = store.refreshBusy();
    await secondRefresh;
    final countAfterSecond = store.busy!.length;

    // Resolve older slow call with fake empty list; must be ignored.
    slow.complete(const []);
    await firstRefresh;
    expect(store.busy!.length, countAfterSecond);
    store.dispose();
  });

  test('unknown error sets unexpectedError and never offline', () async {
    var now = baseNow;
    final repo = _FaultyRepo(DemoRepo(now: () => now));
    final keep = MemoryKeepStore();
    final store = WallStore(repo: repo, keep: keep, initialLang: Lang.en, now: () => now);
    await store.start();

    repo.nextHoldError = ArgumentError.value('melted', 'status');
    final ok = await store.take(slot(1, 15 * 60), nadia);
    expect(ok, isFalse);
    expect((store.checking, store.unexpectedError, store.problem), (true, false, null));
    now = now.add(const Duration(minutes: 1));
    await store.refreshMine();
    expect(store.unexpectedError, isTrue);
    expect(store.problem, isNull);
    expect(store.wallOffline, isFalse);
    store.dispose();
  });

  test('offline wall shows wallOffline flag', () async {
    final repo = _FaultyRepo(DemoRepo(now: () => baseNow));
    final keep = MemoryKeepStore();
    final store = WallStore(repo: repo, keep: keep, initialLang: Lang.en, now: () => baseNow);
    await store.start();

    repo.failNextBusyOffline = true;
    await store.refreshBusy();
    expect(store.wallOffline, isTrue);
    expect(store.unexpectedError, isFalse);
    store.dispose();
  });
}
