import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:holdwell/data/demo.dart';
import 'package:holdwell/data/store.dart';
import 'package:holdwell/data/types.dart';
import 'package:holdwell/keep/prefs.dart';
import 'package:holdwell/keep/reminders.dart';

import 'keys.dart';

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 20));

/// What the phone is asked to do, so that no reminder is there for a key that is gone.
void main() {
  // Monday noon in Cairo, keys for Thursday and Friday at ten.
  final monday = DateTime.utc(2027, 1, 11, 10);
  final thursday = DateTime.utc(2027, 1, 14, 8);
  final first = key(thursday, made: monday);
  final second = key(thursday.add(const Duration(days: 1)), made: monday, id: 'k2');
  final firsts = {DateTime.utc(2027, 1, 12, 18), DateTime.utc(2027, 1, 13, 8)};
  final seconds = {DateTime.utc(2027, 1, 13, 18), DateTime.utc(2027, 1, 14, 8)};

  late DateTime now;
  late ScriptedShop shop;
  late MemoryKeepStore keep;
  late FakeNotices phone;
  late WallStore store;
  late Reminders reminders;

  Future<void> open() async {
    store = WallStore(repo: shop, keep: keep, initialLang: Lang.en, now: () => now);
    reminders = Reminders(store: store, keep: keep, notices: phone);
    final s = store, r = reminders;
    addTearDown(() {
      r.dispose();
      s.dispose();
    });
    await Future.wait([s.start(), r.start()]);
    await _settle();
  }

  Set<DateTime> times() => {for (final w in phone.waits.values) w.at};

  setUp(() {
    now = monday;
    shop = ScriptedShop(rows: [first, second]);
    keep = MemoryKeepStore();
    phone = FakeNotices();
  });

  test('a good answer makes them, the same answer again changes nothing', () async {
    await open();
    expect(times(), {...firsts, ...seconds});
    await store.refreshMine();
    await _settle();
    expect(phone.waits, hasLength(4));
  });

  test('a key that is hung back or cancelled by the shop takes its reminders along, waiting or on the screen', () async {
    await open();
    await store.handBack('k1');
    await _settle();
    expect(times(), seconds);

    // It came: Android shows it, and it waits no more.
    final came = phone.waits.keys.first;
    phone.waits.remove(came);
    phone.seen.add(came);
    shop.rows = [as(second, Status.cancelled, Deposit.returned)];
    store.setLang(Lang.ar);
    await store.refreshMine();
    await _settle();
    expect([phone.waits, phone.seen], [isEmpty, isEmpty]);
  });

  test('an answer that never came leaves them, and so does a lost sign-in', () async {
    await open();
    shop.mineError = const Refused(Problem.offline);
    await store.refreshMine();
    await _settle();
    expect(phone.waits, hasLength(4));
    shop
      ..mend()
      ..who = null;
    await store.refreshMine();
    await _settle();
    expect(phone.waits, hasLength(4));
  });

  test('a broken saved copy without a signal leaves them, a good copy makes them again', () async {
    await open();
    final saved = keep.savedKeys;
    shop.cut();
    keep.savedKeys = '{';
    await open();
    expect(phone.waits, hasLength(4));
    phone.waits.clear();
    keep.savedKeys = saved;
    await open();
    expect(times(), {...firsts, ...seconds});
  });

  test('knowing the shop but not the keys leaves them, also when the language changes', () async {
    await open();
    keep.savedKeys = '{';
    shop.mineError = const Refused(Problem.offline);
    await open();
    expect([store.keysPage != null, store.mine], [true, null]);
    store.setLang(Lang.ar);
    await _settle();
    expect(times(), {...firsts, ...seconds});
  });

  test('one that came does not come again, and stays on the screen while its key is good', () async {
    // Thursday 16:00: one reminder, on Wednesday 13:00, for both.
    shop.rows = [key(DateTime.utc(2027, 1, 14, 14), made: monday)];
    await open();
    final id = phone.waits.keys.single;
    phone.waits.clear();
    phone.seen.add(id);
    now = DateTime.utc(2027, 1, 13, 11, 1);
    await store.refreshMine();
    await _settle();
    expect([phone.waits, phone.seen], [isEmpty, {id}]);
  });

  test('one that is late stays on its way', () async {
    await open();
    now = DateTime.utc(2027, 1, 12, 18, 3);
    await store.refreshMine();
    await _settle();
    expect(phone.waits, hasLength(4));
  });

  test('never more than ten', () async {
    shop.rows = [
      for (var i = 0; i < 8; i++) key(thursday.add(Duration(days: i)), made: monday, id: 'x$i'),
    ];
    await open();
    expect(phone.waits, hasLength(10));
  });

  test('the language makes them again', () async {
    await open();
    store.setLang(Lang.ar);
    await _settle();
    expect(phone.waits, hasLength(4));
    expect({for (final w in phone.waits.values) w.title}, {demoPage.shop.name.ar});
  });

  test('one run at a time, and the newest wish wins', () async {
    await open();
    phone.most = 0;
    final slow = phone.slow = Completer();
    store.setLang(Lang.ar);
    await _settle();
    store.setLang(Lang.en);
    shop.rows = [second];
    await store.refreshMine();
    unawaited(reminders.turn(on: false));
    unawaited(reminders.turn(on: true));
    await _settle();
    phone.slow = null;
    slow.complete();
    await _settle();
    expect(phone.most, 1);
    expect(times(), seconds);
    expect({for (final w in phone.waits.values) w.title}, {demoPage.shop.name.en});
  });

  test('the switch takes them all away, is remembered, and brings them back', () async {
    await open();
    phone.seen.add(phone.waits.keys.first);
    await reminders.turn(on: false);
    await _settle();
    expect([phone.waits, phone.seen, reminders.on], [isEmpty, isEmpty, false]);
    await open();
    expect([phone.waits, reminders.on], [isEmpty, false]);
    await reminders.turn(on: true);
    await _settle();
    expect(times(), {...firsts, ...seconds});
  });

  test('the switch takes them away also when nobody knows the keys', () async {
    await open();
    keep.savedKeys = '{';
    shop.cut();
    await open();
    expect([store.mine, phone.waits.length], [null, 4]);
    final came = phone.waits.keys.first;
    phone.waits.remove(came);
    phone.seen.add(came);
    await reminders.turn(on: false);
    await _settle();
    expect([phone.waits, phone.seen, reminders.broken], [isEmpty, isEmpty, false]);
  });

  test('a phone clock that is wrong still rings at the right moment', () async {
    shop.clock = monday;
    now = monday.add(const Duration(minutes: 11));
    await open();
    expect(times(), {for (final t in {...firsts, ...seconds}) t.add(const Duration(minutes: 11))});
  });

  group('permission', () {
    test('is asked once, and a no is only a no', () async {
      phone
        ..allow = false
        ..say = false;
      await open();
      expect([reminders.shouldAsk, reminders.on], [true, false]);
      expect(await reminders.ask(), isFalse);
      expect([reminders.shouldAsk, reminders.on, reminders.wanted, reminders.broken], [false, false, true, false]);
      await open();
      expect([reminders.shouldAsk, phone.asks], [false, 1]);

      // Allowed later in the phone's settings.
      phone.allow = true;
      await reminders.check();
      expect(reminders.on, isTrue);
      expect(phone.waits, hasLength(4), reason: 'made all along, so nobody has to open the app first');
    });

    test('is never asked where it is not needed', () async {
      await open();
      expect([reminders.shouldAsk, phone.asks], [false, 0]);
    });

    test('is asked by the switch', () async {
      phone.allow = false;
      await open();
      await reminders.turn(on: true);
      expect([phone.asks, reminders.on], [1, true]);
    });
  });

  test('a phone that can not remind breaks nothing', () async {
    phone.fail = Exception('no alarms here');
    await open();
    expect([reminders.exist, reminders.broken, reminders.on, store.mine], [true, true, false, hasLength(2)]);
    await store.handBack('k1');
    expect(store.hand!.done, isTrue);
    phone.fail = null;
    await store.refreshMine();
    await _settle();
    expect([reminders.broken, times()], [false, seconds]);
  });

  group('a tap', () {
    test('opens My keys, also when it opened the app', () async {
      await open();
      expect(store.tab, 0);
      phone.tap!();
      expect(store.tab, 1);
      phone.openedByTap = true;
      await open();
      expect([store.tab, store.mine], [1, hasLength(2)]);
      shop.cut();
      await open();
      expect([store.tab, store.mine], [1, hasLength(2)]);
    });
  });

  group("the demo's reminder", () {
    test('is the one for the next key, in five seconds, and leaves with its key', () async {
      await open();
      expect(await reminders.showSample(), isTrue);
      final w = phone.waits[1]!;
      expect([w.at, w.title], [now.add(const Duration(seconds: 5)), 'Naseem']);
      expect(w.body, startsWith('Your key is for Thursday 14 January at 10:00'));
      await store.refreshMine();
      await _settle();
      expect(phone.waits.keys, contains(1));
      await store.handBack('k1');
      await _settle();
      expect(phone.waits.keys, isNot(contains(1)));
    });

    test('says when it can not come', () async {
      phone
        ..allow = false
        ..say = false;
      await open();
      expect(await reminders.showSample(), isFalse);
      phone.say = true;
      shop.rows = const [];
      await store.refreshMine();
      expect(await reminders.showSample(), isFalse, reason: 'no key, nothing to remind of');
    });
  });
}
