import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holdwell/data/demo.dart';
import 'package:holdwell/data/demo_repo.dart';
import 'package:holdwell/data/types.dart';
import 'package:holdwell/keep/prefs.dart';
import 'package:holdwell/main.dart';
import 'package:holdwell/ui/fob.dart';
import 'package:holdwell/ui/pull_key.dart';
import 'package:holdwell/ui/shell.dart';
import 'package:holdwell/ui/words.dart';

import 'keys.dart';

/// My keys and the question about reminders, as the customer sees them.
void main() {
  final monday = DateTime.utc(2027, 1, 11, 10);
  final thursday = DateTime.utc(2027, 1, 14, 8);
  final first = key(thursday, made: monday);
  final free = key(thursday.add(const Duration(days: 1)), made: monday, id: 'k2', deposit: Deposit.none);
  final been = as(key(monday.subtract(const Duration(days: 9)), made: monday, id: 'old'), Status.came, Deposit.paid);
  final before = as(key(monday.subtract(const Duration(days: 4)), made: monday, id: 'older'), Status.cancelled, Deposit.returned);

  late DateTime now;
  late ScriptedShop shop;
  late MemoryKeepStore keep;
  late FakeNotices phone;

  setUpAll(() async => (FontLoader('Rubik')..addFont(rootBundle.load('assets/Rubik.ttf'))).load());

  setUp(() {
    now = monday;
    shop = ScriptedShop(rows: [been, before, first, free]);
    keep = MemoryKeepStore();
    phone = FakeNotices();
  });

  Future<Say> open(WidgetTester t, {Lang lang = Lang.en, double width = 412, double height = 900, double scale = 1, bool mine = true}) async {
    t.view
      ..physicalSize = Size(width, height)
      ..devicePixelRatio = 1;
    t.platformDispatcher
      ..localesTestValue = [Locale(lang.name)]
      ..textScaleFactorTestValue = scale
      ..accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAllTestValues);
    await t.pumpWidget(Holdwell(key: UniqueKey(), repo: shop, keep: keep, now: () => now, notices: phone));
    await t.pumpAndSettle();
    final say = Say.of(lang);
    if (mine) {
      await t.tap(find.textContaining(say.myKeys).last);
      await t.pumpAndSettle();
    }
    return say;
  }

  Finder inRow(String id, Finder what) => find.descendant(of: find.byKey(ValueKey(id)), matching: what);
  Future<void> press(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  /// Scrolls through everything, so that every part is laid out and painted once.
  Future<void> readAll(WidgetTester t) async {
    for (var i = 0; i < 14; i++) {
      await t.drag(find.byType(Scrollable).first, const Offset(0, -260), warnIfMissed: false);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }
  }

  void noSpreadLetters(WidgetTester t) {
    for (final x in t.widgetList<RichText>(find.byType(RichText))) {
      expect(x.text.style?.letterSpacing ?? 0, 0, reason: x.text.toPlainText());
    }
  }

  for (final lang in Lang.values) {
    for (final (width, scale) in [(320.0, 1.0), (412.0, 1.0), (320.0, 2.0), (412.0, 2.0)]) {
      testWidgets('every part fits, ${lang.name}, $width wide, text at $scale', (t) async {
        phone
          ..allow = false
          ..say = false;
        final say = await open(t, lang: lang, width: width, height: 640, scale: scale);
        expect(Directionality.of(t.element(find.byKey(const ValueKey('k1')))), lang == Lang.ar ? TextDirection.rtl : TextDirection.ltr);
        noSpreadLetters(t);
        // The question is open, the shop is silent, and reminders are refused: the longest screen there is.
        await press(t, inRow('k1', find.text(say.hangBack)));
        shop
          ..loseAnswer = const Refused(Problem.offline)
          ..mineError = const Refused(Problem.offline);
        await press(t, inRow('k1', find.widgetWithText(FilledButton, say.hangBack)));
        expect(inRow('k1', find.text(say.checking)), findsOneWidget);
        await t.scrollUntilVisible(find.byType(Switch), 200, scrollable: find.byType(Scrollable).first);
        await press(t, find.byType(Switch));
        expect(find.text(say.remindOff, skipOffstage: false), findsOneWidget);
        await t.drag(find.byType(Scrollable).first, const Offset(0, 5000));
        await t.pumpAndSettle();
        await readAll(t);
        noSpreadLetters(t);
        for (final b in find.byType(TextButton).hitTestable().evaluate()) {
          expect(b.size!.shortestSide, greaterThanOrEqualTo(48));
        }
      });

      testWidgets('the question on Yours fits, ${lang.name}, $width wide, text at $scale', (t) async {
        phone
          ..allow = false
          ..say = false;
        final repo = DemoRepo(now: () => now);
        t.view
          ..physicalSize = Size(width, 640)
          ..devicePixelRatio = 1;
        t.platformDispatcher
          ..localesTestValue = [Locale(lang.name)]
          ..textScaleFactorTestValue = scale
          ..accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(t.view.reset);
        addTearDown(t.platformDispatcher.clearAllTestValues);
        await t.pumpWidget(Holdwell(repo: repo, keep: keep, now: () => now, notices: phone));
        await t.pumpAndSettle();
        final store = t.widget<AppShell>(find.byType(AppShell)).store;
        final hook = store.currentDay!.hooks.firstWhere((h) => h.free.isNotEmpty);
        await store.take(hook.at!, demoPage.people.firstWhere((p) => p.id == hook.free.first));
        await store.confirm('Mona', '');
        await t.pumpAndSettle();
        final say = Say.of(lang);
        expect(find.text(say.remindWhy, skipOffstage: false), findsOneWidget);
        await press(t, find.text(say.remindMe));
        expect((phone.asks, find.text(say.remindOff, skipOffstage: false).evaluate().length), (1, 1));
        await readAll(t);
        noSpreadLetters(t);
      });
    }
  }

  testWidgets('next visit first and large, later ones, then what is over, newest first', (t) async {
    await open(t, height: 1600);
    final tops = [for (final id in ['k1', 'k2', 'older', 'old']) t.getTopLeft(find.byKey(ValueKey(id))).dy];
    expect(tops, [...tops]..sort());
    double fob(String id) => t.widget<KeyFob>(inRow(id, find.byType(KeyFob))).width;
    expect(fob('k1'), greaterThan(fob('k2') * 1.5));
    expect(inRow('old', find.byType(KeyFob)), findsNothing);
    expect(inRow('older', find.text('Cancelled by the shop, EGP 150 returned')), findsOneWidget);
    expect(inRow('old', find.text('Been')), findsOneWidget);
    // Only a key that is still to come can go back.
    expect(find.text('Hang it back'), findsNWidgets(2));
  });

  testWidgets('says what happens to the deposit before the tap, from the rule of that key', (t) async {
    // The shop's rule today is 24 hours. This key was taken under one of 72.
    shop.rows = [first, free, key(thursday.add(const Duration(days: 2)), made: monday, id: 'k3', handBackHours: 720)];
    await open(t, height: 1600);
    for (final (id, promise) in [('k1', 'EGP 150 comes back to you'), ('k2', 'The time goes back on the wall'), ('k3', 'The shop keeps EGP 150')]) {
      await press(t, inRow(id, find.text('Hang it back')));
      expect(inRow(id, find.text(promise)), findsOneWidget);
      expect(shop.handed, isEmpty);
      await press(t, inRow(id, find.text('Keep the key')));
      expect(find.text(promise), findsNothing);
    }
  });

  testWidgets('the sentence changes at the deadline, and the button leaves at the start, with nobody touching it', (t) async {
    now = thursday.subtract(const Duration(hours: 24, seconds: 1));
    final began = now;
    shop.rows = [first];
    await open(t);
    now = began;
    await press(t, find.text('Hang it back'));
    expect(find.text('EGP 150 comes back to you'), findsOneWidget);
    now = began.add(const Duration(milliseconds: 1060));
    await t.pump(const Duration(milliseconds: 1060));
    expect(find.text('The shop keeps EGP 150'), findsOneWidget);

    now = thursday.add(const Duration(milliseconds: 60));
    await t.pump(const Duration(hours: 25));
    expect(find.widgetWithText(FilledButton, 'Hang it back'), findsNothing);
    expect(find.text('Been'), findsOneWidget);
  });

  testWidgets('after the tap it shows what the shop decided, where the key was', (t) async {
    await open(t);
    shop.decide = (b) => as(b, Status.handedBack, Deposit.kept);
    await press(t, inRow('k1', find.text('Hang it back')));
    expect(inRow('k1', find.text('EGP 150 comes back to you')), findsOneWidget);
    await press(t, inRow('k1', find.widgetWithText(FilledButton, 'Hang it back')));
    expect(inRow('k1', find.text('Hung back, EGP 150 kept by the shop')), findsOneWidget);
    expect(find.textContaining('comes back to you'), findsNothing);
    expect(t.getTopLeft(find.byKey(const ValueKey('k1'))).dy, lessThan(t.getTopLeft(find.byKey(const ValueKey('k2'))).dy));
  });

  testWidgets('while the shop is asked the button waits', (t) async {
    await open(t);
    await press(t, inRow('k1', find.text('Hang it back')));
    final gate = shop.holdBack = Completer();
    await press(t, inRow('k1', find.widgetWithText(FilledButton, 'Hang it back')));
    expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    gate.complete();
    await t.pumpAndSettle();
    expect(find.byType(FilledButton), findsNothing);
  });

  testWidgets('hanging back that reaches the shop late is found by itself, and never called unchanged', (t) async {
    await open(t);
    shop.refuse = const Refused(Problem.offline);
    await press(t, inRow('k1', find.text('Hang it back')));
    await press(t, inRow('k1', find.widgetWithText(FilledButton, 'Hang it back')));
    final checking = inRow('k1', find.text(Say.of(Lang.en).checking));
    expect(checking, findsOneWidget);
    expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull, reason: 'one question at a time');
    await t.tap(inRow('k2', find.text('Hang it back')));
    await t.pump();
    expect(inRow('k2', find.byType(FilledButton)), findsNothing, reason: 'the other key waits too');

    now = monday.add(const Duration(seconds: 25));
    shop.rows = [as(first, Status.handedBack, Deposit.returned), free];
    await t.pump(const Duration(seconds: 11));
    await t.pumpAndSettle();
    expect(inRow('k1', find.text('Hung back, EGP 150 returned')), findsOneWidget);
    final reads = shop.reads;
    await t.pump(const Duration(minutes: 5));
    expect(shop.reads, reads, reason: 'known, so nobody asks any more');
  });

  testWidgets('hanging back that never arrived says so after a minute, by itself', (t) async {
    await open(t);
    shop.refuse = const Refused(Problem.offline);
    await press(t, inRow('k1', find.text('Hang it back')));
    await press(t, inRow('k1', find.widgetWithText(FilledButton, 'Hang it back')));
    const no = 'No connection. Nothing was changed, so you can try again.';
    for (var s = 10; s <= 70; s += 10) {
      expect(find.text(no), findsNothing, reason: '$s s');
      now = monday.add(Duration(seconds: s));
      await t.pump(const Duration(seconds: 10));
      await t.pump();
      if (s >= 60) break;
    }
    expect(inRow('k1', find.text(no)), findsOneWidget);
    expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNotNull);
  });

  testWidgets('a deadline next week has its date, on every screen that names it', (t) async {
    final far = DateTime.utc(2027, 1, 22, 8);
    shop.rows = [key(far, made: monday)];
    await open(t);
    expect(find.textContaining('Hang it back by Thursday 21 January at 10:00'), findsOneWidget);

    final repo = DemoRepo(now: () => now);
    await t.pumpWidget(Holdwell(key: UniqueKey(), repo: repo, keep: MemoryKeepStore(), now: () => now));
    await t.pumpAndSettle();
    final store = t.widget<AppShell>(find.byType(AppShell)).store;
    store.setDay(DateTime.utc(2027, 1, 22));
    final hook = store.currentDay!.hooks.firstWhere((h) => h.free.isNotEmpty);
    await store.take(hook.at!, demoPage.people.firstWhere((p) => p.id == hook.free.first));
    await t.pumpAndSettle();
    expect(find.textContaining('Hang it back by Thursday 21 January at '), findsOneWidget);
    await store.confirm('Mona', '');
    await t.pumpAndSettle();
    expect(find.textContaining('Hang it back by Thursday 21 January at ', skipOffstage: false), findsOneWidget);
  });

  testWidgets('Arabic lines have Arabic commas', (t) async {
    await open(t, lang: Lang.ar, height: 1600);
    now = now.add(const Duration(days: 7));
    shop.cut();
    await open(t, lang: Lang.ar, height: 1600);
    final lines = [for (final x in t.widgetList<RichText>(find.byType(RichText))) x.text.toPlainText()];
    expect(lines.where((l) => l.contains('،')).length, greaterThan(6));
    expect(lines.where((l) => l.contains(',')), isEmpty);
  });

  testWidgets('without a signal: the keys, when they were checked, and hanging back changes nothing', (t) async {
    await open(t);
    expect(find.text('Last checked: Monday 12:00\u00a0PM'), findsOneWidget);
    now = now.add(const Duration(hours: 3));
    shop.cut();
    await open(t);
    expect(find.text('Last checked: Monday 12:00\u00a0PM'), findsOneWidget);
    expect(find.text('No connection.'), findsOneWidget);
    expect(find.byKey(const ValueKey('k1')), findsOneWidget);
    shop.refuse = const Refused(Problem.offline, sent: false);
    await press(t, inRow('k1', find.text('Hang it back')));
    await press(t, inRow('k1', find.widgetWithText(FilledButton, 'Hang it back')));
    expect(inRow('k1', find.text('No connection. Nothing was changed, so you can try again.')), findsOneWidget);

    now = now.add(const Duration(days: 7));
    await open(t);
    expect(find.text('Last checked: Monday 11 January, 12:00\u00a0PM'), findsOneWidget, reason: 'a weekday alone could be this week');
    shop.mend();
    await press(t, find.text('Try again'));
    expect(find.text('No connection.'), findsNothing);
  });

  testWidgets('never checked is not the same as no keys', (t) async {
    shop.cut();
    await open(t);
    expect(find.text('No keys yet'), findsNothing);
    expect(find.text('No connection.'), findsOneWidget);
    shop
      ..mend()
      ..rows = const [];
    await press(t, find.text('Try again'));
    expect(find.text('No keys yet'), findsOneWidget);
    expect(find.textContaining('this phone only'), findsOneWidget);
  });

  testWidgets('an error that is not the signal is not called no connection', (t) async {
    await open(t);
    shop.mineError = Exception('odd');
    await t.fling(find.byType(ListView), const Offset(0, 400), 1000);
    await t.pumpAndSettle();
    expect(find.text('Something went wrong here.'), findsOneWidget);
    expect(find.text('No connection.'), findsNothing);
    expect(find.byKey(const ValueKey('k1')), findsOneWidget);
  });

  testWidgets('keys of a lost sign-in stay, say so, and have no button', (t) async {
    await open(t);
    shop.who = null;
    await open(t);
    expect(inRow('k1', find.textContaining("can't check this key")), findsOneWidget);
    expect(find.text('Hang it back'), findsNothing);
  });

  testWidgets('the switch, a refusal, and the way to the settings', (t) async {
    phone
      ..allow = false
      ..say = false;
    await open(t, height: 1600);
    expect(t.widget<Switch>(find.byType(Switch)).value, isFalse);
    expect(find.text('Open settings'), findsNothing, reason: 'nobody said no yet');
    await press(t, find.byType(Switch));
    expect(t.widget<Switch>(find.byType(Switch)).value, isFalse);
    await press(t, find.text('Open settings'));
    expect((phone.asks, phone.settings), (1, 1));

    phone.allow = true;
    t.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(t.widget<Switch>(find.byType(Switch)).value, isTrue);
    expect(find.text('Open settings'), findsNothing);
    await press(t, find.byType(Switch));
    expect((t.widget<Switch>(find.byType(Switch)).value, phone.waits.length), (false, 0));
  });

  testWidgets('a phone that can not remind says so and keeps the keys', (t) async {
    phone.fail = Exception('no');
    await open(t, height: 1600);
    expect(find.textContaining("don't work on this phone"), findsOneWidget);
    expect(find.byKey(const ValueKey('k1')), findsOneWidget);
  });

  testWidgets('only the demo shows a reminder now, and the question comes once', (t) async {
    await open(t, height: 1600);
    expect(find.text('See a reminder now'), findsNothing);

    phone.allow = false;
    final repo = DemoRepo(now: () => now);
    keep = MemoryKeepStore();
    await t.pumpWidget(Holdwell(key: UniqueKey(), repo: repo, keep: keep, now: () => now, notices: phone));
    await t.pumpAndSettle();
    Future<void> takeOne() async {
      await t.tap(find.byWidgetPredicate((w) => w is PullKeySeat && w.primaryKey != null).hitTestable().last);
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, 'Mona');
      await press(t, find.byType(FilledButton));
    }

    await takeOne();
    expect(find.text('Remind me'), findsOneWidget);
    await press(t, find.text('Back to the wall'));
    await takeOne();
    expect(find.text('Remind me'), findsNothing);
    await press(t, find.text('Back to the wall'));
    expect(phone.asks, 0);

    await t.tap(find.text('My keys 2'));
    await t.pumpAndSettle();
    await press(t, find.text('See a reminder now'));
    expect((phone.asks, phone.waits.containsKey(1)), (1, true));
    expect(find.textContaining('5 seconds'), findsOneWidget);
    await t.pump(const Duration(seconds: 9));
    expect(find.textContaining('5 seconds'), findsNothing);
  });
}
