import 'dart:async';
import 'dart:convert';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:holdwell/data/demo.dart';
import 'package:holdwell/data/demo_repo.dart';
import 'package:holdwell/data/store.dart';
import 'package:holdwell/data/types.dart';
import 'package:holdwell/keep/prefs.dart';

import 'keys.dart';

/// A phone that is slow to read what it saved.
class _SlowKeep extends MemoryKeepStore {
  final gate = Completer<void>();
  @override
  Future<SavedKeys?> readKeys() async {
    await gate.future;
    return super.readKeys();
  }
}

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 5));

/// The saved keys, and hanging one back.
void main() {
  // Monday noon in Cairo. The key is for Thursday, so its deadline is Wednesday.
  final monday = DateTime.utc(2027, 1, 11, 10);
  final thursday = DateTime.utc(2027, 1, 14, 8);
  final first = key(thursday, made: monday);
  final second = key(thursday.add(const Duration(days: 1)), made: monday, id: 'k2');

  late DateTime now;
  late ScriptedShop shop;
  late MemoryKeepStore keep;

  Future<WallStore> open() async {
    final s = WallStore(repo: shop, keep: keep, initialLang: Lang.en, now: () => now);
    addTearDown(s.dispose);
    await s.start();
    await _settle();
    return s;
  }

  List<String> ids(List<Booking>? list) => [for (final b in list ?? const <Booking>[]) b.id];

  setUp(() {
    now = monday;
    shop = ScriptedShop(rows: [first, second]);
    keep = MemoryKeepStore();
  });

  group('the saved copy', () {
    test('comes back whole', () {
      final copy = SavedKeys(page: demoPage, keys: [first, second], lost: [second], customer: 'mona', checkedAt: monday);
      final read = SavedKeys.read(copy.write())!;
      expect(read.write(), copy.write());
      expect([ids(read.keys), ids(read.lost), read.customer, read.checkedAt], [['k1', 'k2'], ['k2'], 'mona', monday]);
      expect(read.page.people.first.hours, demoPage.people.first.hours);
    });

    test('that is broken, old, too long or from nowhere is thrown away', () async {
      final good = jsonDecode(SavedKeys(page: demoPage, keys: [first], lost: const [], customer: 'mona', checkedAt: monday).write()) as Map<String, dynamic>;
      String changed(void Function(Map<String, dynamic> j) f) {
        final j = jsonDecode(jsonEncode(good)) as Map<String, dynamic>;
        f(j);
        return jsonEncode(j);
      }

      final whole = jsonEncode(good);
      expect(SavedKeys.read(whole), isNotNull);
      for (final (why, raw) in [
        ('empty', ''),
        ('cut off', whole.substring(0, whole.length - 20)),
        ('not a map', '[]'),
        ('null', 'null'),
        ('another version', changed((j) => j['version'] = 0)),
        ('no version', changed((j) => j.remove('version'))),
        ('no keys', changed((j) => j.remove('keys'))),
        ('a status nobody knows', changed((j) => ((j['keys'] as List).first as Map)['status'] = 'lent')),
        ('a time that is no time', changed((j) => ((j['keys'] as List).first as Map)['starts_at'] = 'soon')),
        ('a zone nobody knows', changed((j) => ((j['page'] as Map)['shop'] as Map)['timezone'] = 'Mars/Base')),
        ('no customer', changed((j) => j['customer'] = null)),
        ('far too long', changed((j) => j['more'] = 'x' * 600000)),
      ]) {
        expect(SavedKeys.read(raw), isNull, reason: why);
        shop.cut();
        keep.savedKeys = raw;
        final s = await open();
        expect([s.mine, s.checkedAt], [null, null], reason: why);
        shop.mend();
        await s.tryAgain();
        expect(ids(s.mine), ['k1', 'k2'], reason: why);
      }
    });

    test('is there at once without a signal, with the time of the last answer, and the wall shows no old times', () async {
      await open();
      now = monday.add(const Duration(hours: 5));
      shop.cut();
      final s = await open();
      expect([ids(s.mine), s.checkedAt, s.upcomingCount], [['k1', 'k2'], monday, 2]);
      expect(s.keysPage?.shop.id, demoPage.shop.id);
      expect([s.page, s.wallOffline, s.week], [null, true, isEmpty]);
    });

    test('holds no key that was only held', () async {
      shop.rows = [Booking.of({...second.toJson(), 'status': 'held', 'deposit_state': 'due', 'hold_until': monday.add(const Duration(minutes: 9)).toIso8601String()})];
      await open();
      expect(SavedKeys.read(keep.savedKeys)!.keys, isEmpty);
    });

    test('of another shop is thrown away when this one answers', () async {
      await open();
      final other = demoPage.toJson();
      (other['shop'] as Map)['id'] = 'another';
      shop
        ..page = ShopPage.of(other)
        ..who = null;
      final s = await open();
      expect([s.mine, s.lostKeys, s.checkedAt, keep.savedKeys], [isEmpty, isEmpty, null, null]);
    });
  });

  group('only a good answer replaces the list', () {
    for (final (name, error) in <(String, Object)>[
      ('no signal', const Refused(Problem.offline)),
      ('no way out', const Refused(Problem.offline, sent: false)),
      ('no right', const Refused(Problem.notAllowed)),
      ('time out', TimeoutException('slow')),
      ('an answer nobody can read', const FormatException('html')),
      ('a word nobody knows', ArgumentError('status')),
    ]) {
      test(name, () async {
        final s = await open();
        final saved = keep.savedKeys;
        now = now.add(const Duration(hours: 1));
        shop
          ..rows = const []
          ..mineError = error;
        await s.refreshMine();
        expect([ids(s.mine), s.checkedAt, s.mineError], [['k1', 'k2'], monday, error]);
        expect(keep.savedKeys, saved);
        // After a restart too.
        expect(ids((await open()).mine), ['k1', 'k2']);
      });
    }

    test('and an empty good answer does', () async {
      final s = await open();
      now = now.add(const Duration(hours: 1));
      shop.rows = const [];
      await s.refreshMine();
      expect([s.mine, s.checkedAt, s.mineError], [isEmpty, now, null]);
      expect(SavedKeys.read(keep.savedKeys)!.keys, isEmpty);
    });

    test('a lost sign-in keeps the keys, and a new one adds its own', () async {
      final s = await open();
      now = now.add(const Duration(hours: 1));
      shop.who = null;
      await s.refreshMine();
      await s.refreshMine();
      expect([s.mine, ids(s.lostKeys), s.checkedAt, s.upcomingCount], [isEmpty, ['k1', 'k2'], monday, 2]);

      shop
        ..who = 'mona again'
        ..rows = [key(thursday.add(const Duration(days: 2)), made: now, id: 'k3')];
      await s.refreshMine();
      expect([ids(s.mine), ids(s.lostKeys), s.checkedAt], [['k3'], ['k1', 'k2'], now]);
      final again = await open();
      expect([ids(again.mine), ids(again.lostKeys)], [['k3'], ['k1', 'k2']]);

      shop
        ..who = 'mona'
        ..rows = [first, second];
      await again.refreshMine();
      expect(ids(again.mine), ['k1', 'k2'], reason: 'the old sign-in is back: each key once');
      expect(ids(again.lostKeys), ['k3']);
    });

    test('nothing was checked where nobody could be asked', () async {
      shop.who = null;
      final s = await open();
      expect([s.mine, s.checkedAt, s.mineError, keep.savedKeys], [isEmpty, null, null, null]);
    });
  });

  group('when the signal is back', () {
    test('the wall and the keys come by themselves, and nothing moves while it stays away', () async {
      await open();
      shop.cut();
      final s = await open();
      s.setTab(1);
      await _settle();
      expect(shop.visible.last, isTrue, reason: 'My keys keeps asking while it has no answer');
      var told = 0;
      s.addListener(() => told++);
      shop.changed!();
      await _settle();
      expect([s.loadingWall, s.wallOffline], [false, true]);
      expect(told, lessThanOrEqualTo(2));

      shop.mend();
      shop.changed!();
      await _settle();
      expect([s.page != null, s.wallOffline, s.mineError], [true, false, null]);
      expect(shop.visible.last, isFalse);
    });
  });

  group('hanging back', () {
    test('shows what the shop decided, saves it, and later reads agree', () async {
      final s = await open();
      expect(s.upcomingCount, 2);
      shop.decide = (b) => as(b, Status.handedBack, Deposit.kept);
      await s.handBack('k1');
      final row = s.mine!.first;
      expect([row.status, row.deposit, s.hand?.done, s.upcomingCount], [Status.handedBack, Deposit.kept, true, 1]);
      expect(SavedKeys.read(keep.savedKeys)!.keys.first.status, Status.handedBack);
    });

    test('pressed twice asks once', () async {
      final s = await open();
      shop.holdBack = Completer();
      final gate = shop.holdBack!;
      final one = s.handBack('k1'), two = s.handBack('k1'), other = s.handBack('k2');
      expect(s.hand?.busy, isTrue);
      gate.complete();
      await Future.wait([one, two, other]);
      expect(shop.handed, ['k1']);
    });

    test('without a way out changes nothing and says so', () async {
      final s = await open();
      shop
        ..refuse = const Refused(Problem.offline, sent: false)
        ..cut();
      await s.handBack('k1');
      final h = s.hand!;
      expect([h.problem, h.checking, h.done, h.busy], [Problem.offline, false, false, false]);
      expect(s.mine!.first.status, Status.booked);
    });

    test('is over once the shop cancelled the key, with no old "try again" beside it', () async {
      final s = await open();
      shop.refuse = const Refused(Problem.offline, sent: false);
      await s.handBack('k1');
      expect([s.hand!.done, s.hand!.problem], [false, Problem.offline]);
      shop.rows = [as(shop.rows.first, Status.cancelled, Deposit.returned), ...shop.rows.skip(1)];
      await s.refreshMine();
      expect([s.hand!.done, s.hand!.problem, s.hand!.checking], [true, null, false]);
    });
    test('without an answer never says that nothing changed before the shop does', () async {
      for (final error in <Object>[const Refused(Problem.offline), const FormatException('half an answer')]) {
        shop = ScriptedShop(rows: [first, second]);
        final s = await open();
        s.setTab(1);
        await _settle();
        shop
          ..loseAnswer = error
          ..mineError = const Refused(Problem.offline);
        await s.handBack('k1');
        expect([s.hand!.checking, s.hand!.done], [true, false]);
        expect(shop.visible.last, isTrue, reason: 'and asks again by itself');
        s
          ..setTab(0)
          ..setTab(1);
        expect(s.hand!.checking, isTrue, reason: 'leaving the screen is no answer');
        shop.mend();
        await s.refreshMine();
        expect([s.hand?.done, s.mine!.first.status], [true, Status.handedBack]);
        expect(shop.visible.last, isFalse);
      }
    });

    test('one "still booked" is not a no: it may be on its way, for a minute', () async {
      for (final (error, problem, unknown) in <(Object, Problem?, bool)>[
        (const Refused(Problem.offline), Problem.offline, false),
        (const FormatException(), null, true),
      ]) {
        now = monday;
        shop = ScriptedShop(rows: [first, second]);
        final s = await open();
        s.setTab(1);
        shop.refuse = error;
        await s.handBack('k1');
        expect([s.hand!.checking, s.hand!.done], [true, false]);
        now = monday.add(const Duration(seconds: 59));
        await s.refreshMine();
        expect(s.hand!.checking, isTrue);
        expect(shop.visible.last, isTrue, reason: 'still open, so it keeps asking');
        now = monday.add(const Duration(seconds: 60));
        await s.refreshMine();
        expect([s.hand!.checking, s.hand!.problem, s.hand!.unknown], [false, problem, unknown]);
      }
    });

    test('is not checked for hours when the phone sets its clock back meanwhile', () async {
      now = monday.add(const Duration(hours: 1));
      final s = await open();
      shop.refuse = const Refused(Problem.offline);
      await s.handBack('k1');
      expect(s.hand!.checking, isTrue);
      now = monday;
      await s.refreshMine();
      expect((s.hand!.checking, s.hand!.problem), (false, Problem.offline));
    });

    test('says that there is no answer before it asks again', () async {
      final s = await open();
      shop.loseAnswer = const Refused(Problem.offline);
      final gate = shop.holdMine = Completer();
      final seen = <bool>[];
      s.addListener(() => seen.add(s.hand?.checking ?? false));
      final asking = s.handBack('k1');
      await _settle();
      expect(seen.last, isTrue);
      gate.complete();
      await asking;
      expect(s.hand!.done, isTrue);
    });

    test('says nothing any more once the sign-in is lost, because nobody can know', () async {
      final s = await open();
      shop.loseAnswer = const Refused(Problem.offline);
      shop.mineError = const Refused(Problem.offline);
      await s.handBack('k1');
      shop
        ..mend()
        ..who = null;
      now = now.add(const Duration(minutes: 2));
      await s.refreshMine();
      expect([s.hand, ids(s.lostKeys)], [null, ['k1', 'k2']]);
    });

    test('of another key waits until the first one is known', () async {
      final s = await open();
      shop.refuse = const Refused(Problem.offline);
      await s.handBack('k1');
      await s.handBack('k2');
      expect([shop.handed, s.hand!.id, s.hand!.checking], [['k1'], 'k1', true]);
      now = now.add(const Duration(minutes: 1));
      await s.refreshMine();
      await s.handBack('k2');
      expect([shop.handed, s.hand!.id, s.hand!.done], [['k1', 'k2'], 'k2', true]);
    });

    test('goes on while the screen is left, and a read in between settles nothing', () async {
      final s = await open();
      s.setTab(1);
      await _settle();
      final gate = shop.holdBack = Completer();
      final asking = s.handBack('k1');
      s
        ..setTab(0)
        ..setTab(1);
      await _settle();
      // The shop did it, and its answer is still on the way.
      final booked = shop.rows;
      shop.rows = [as(first, Status.handedBack, Deposit.returned), second];
      await s.refreshMine();
      expect([s.hand?.id, s.hand?.busy, s.hand?.done], ['k1', true, false]);
      shop.rows = booked;
      shop.loseAnswer = const Refused(Problem.offline);
      gate.complete();
      await asking;
      expect([s.hand!.done, s.mine!.first.status], [true, Status.handedBack]);
    });

    test('that never arrived says so once the shop answered, and may still arrive later', () async {
      for (final (error, problem, unknown) in <(Object, Problem?, bool)>[
        (const Refused(Problem.offline), Problem.offline, false),
        (const FormatException(), null, true),
      ]) {
        shop = ScriptedShop(rows: [first, second]);
        final s = await open();
        shop.refuse = error;
        await s.handBack('k1');
        now = now.add(const Duration(minutes: 1));
        await s.refreshMine();
        expect([s.hand!.checking, s.hand!.problem, s.hand!.unknown], [false, problem, unknown]);
        shop.rows = [as(first, Status.handedBack, Deposit.returned), second];
        await s.refreshMine();
        expect(s.hand!.done, isTrue);
      }
    });

    test('too late reads the list again and says it beside the key', () async {
      final s = await open();
      shop
        ..rows = [as(first, Status.cancelled, Deposit.returned), second]
        ..refuse = const Refused(Problem.tooLate);
      await s.handBack('k1');
      expect([s.hand!.problem, s.hand!.checking], [Problem.tooLate, false]);
      expect(s.mine!.first.status, Status.cancelled);
      s.setTab(1);
      expect(s.hand, isNull, reason: 'read once');
    });

    test('is not undone by a read that began before', () async {
      final s = await open();
      final gate = shop.holdMine = Completer();
      final old = s.refreshMine();
      await s.handBack('k1');
      gate.complete();
      await old;
      expect(s.mine!.first.status, Status.handedBack);
    });
  });

  test('a first start without a signal is no connection, not something unknown', () async {
    // Nobody signed in yet, so my keys answers without asking anyone.
    shop
      ..who = null
      ..cut();
    final s = await open();
    expect([s.wallOffline, s.unexpectedError, s.mineError], [true, false, null]);
  });

  test('the keys are read also when the shop page fails', () async {
    await open();
    shop
      ..rows = [second]
      ..pageError = const Refused(Problem.offline);
    final s = await open();
    expect([ids(s.mine), s.mineError, s.unexpectedError, s.wallOffline], [['k2'], null, false, true]);
  });

  test('a held key waits for the shop page, there is no sheet without it', () async {
    shop
      ..rows = [Booking.of({...second.toJson(), 'status': 'held', 'deposit_state': 'due', 'hold_until': monday.add(const Duration(minutes: 9)).toIso8601String()})]
      ..pageError = const Refused(Problem.offline);
    final s = await open();
    expect(s.side, isA<SidePick>());
    shop.mend();
    await s.tryAgain();
    await _settle();
    expect(s.side, isA<SideHeld>());
  });

  test('opening My keys, or a tapped reminder, reads them again', () async {
    final s = await open();
    var before = shop.reads;
    s.setTab(1);
    await _settle();
    expect(shop.reads, before + 1);
    before = shop.reads;
    s.openMine();
    await _settle();
    expect(shop.reads, before + 1, reason: 'also when it is open already');
  });

  test('a tapped reminder closes Yours, and leaves a key in hand on top', () async {
    final s = WallStore(repo: DemoRepo(now: () => now), keep: keep, initialLang: Lang.en, now: () => now);
    addTearDown(s.dispose);
    await s.start();
    Future<void> take() async {
      final hook = s.currentDay!.hooks.firstWhere((h) => h.free.isNotEmpty);
      await s.take(hook.at!, demoPage.people.firstWhere((p) => p.id == hook.free.first));
    }

    await take();
    await s.confirm('Mona', '');
    expect(s.side, isA<SideYours>());
    s.openMine();
    expect([s.side is SidePick, s.tab], [true, 1]);
    s.setTab(0);
    await take();
    s.openMine();
    expect([s.side is SideHeld, s.tab], [true, 1]);
  });

  test('an answer that comes before the saved copy was read is not asked for', () async {
    final slow = _SlowKeep()..savedKeys = SavedKeys(page: demoPage, keys: [first], lost: const [], customer: 'mona', checkedAt: monday).write();
    final s = WallStore(repo: shop, keep: slow, initialLang: Lang.en, now: () => now);
    addTearDown(s.dispose);
    final starting = s.start();
    await _settle();
    await s.refreshMine();
    expect([shop.reads, s.mine], [0, null]);
    slow.gate.complete();
    await starting;
    expect(ids(s.mine), ['k1', 'k2']);
  });

  test("the time of the last answer is the shop's, from three seconds of difference", () async {
    for (final (off, seen) in [(1, 0), (3, 3), (660, 660)]) {
      shop = ScriptedShop(rows: [first])..clock = monday.add(Duration(seconds: off));
      keep = MemoryKeepStore();
      expect((await open()).checkedAt, monday.add(Duration(seconds: seen)), reason: '$off s');
    }
  });

  test('coming back to the app reads the keys', () async {
    final s = await open();
    final before = shop.reads;
    s
      ..onLifecycleChanged(AppLifecycleState.paused)
      ..onLifecycleChanged(AppLifecycleState.resumed);
    await _settle();
    expect(shop.reads, before + 1);
  });
}
