import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holdwell/data/demo_repo.dart';
import 'package:holdwell/data/repo.dart';
import 'package:holdwell/data/store.dart';
import 'package:holdwell/data/types.dart';
import 'package:holdwell/keep/prefs.dart';
import 'package:holdwell/main.dart';
import 'package:holdwell/ui/cord.dart';
import 'package:holdwell/ui/held_sheet.dart';
import 'package:holdwell/ui/pull_key.dart';
import 'package:holdwell/ui/shell.dart';
import 'package:holdwell/ui/words.dart';

class _ErrorRepo implements Repo {
  _ErrorRepo(this.inner);
  final DemoRepo inner;
  Object? nextHoldError;
  Object? readError;

  @override
  Future<ShopPage?> shop() => inner.shop();
  @override
  Future<List<Busy>> busy(DateTime from, DateTime to) async => readError == null ? inner.busy(from, to) : throw readError!;
  @override
  Future<Booking> hold(Ask ask) async {
    if (nextHoldError != null) throw nextHoldError!;
    return inner.hold(ask);
  }
  @override
  Future<Booking> confirm(String id, String name, String phone) => inner.confirm(id, name, phone);
  @override
  Future<void> letGo(String id) => inner.letGo(id);
  @override
  Future<Booking> handBack(String id) => inner.handBack(id);
  @override
  Future<List<Booking>> mine() async => readError == null ? inner.mine() : throw readError!;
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

/// The first key that can be reached, scrolling down to it when large text pushed it away.
Future<Finder> _firstKey(WidgetTester t) async {
  final keys = find.byWidgetPredicate((w) => w is PullKeySeat && w.primaryKey != null).hitTestable();
  for (var i = 0; i < 12 && keys.evaluate().isEmpty; i++) {
    await t.drag(find.byType(ListView).first, const Offset(0, -200));
    await t.pumpAndSettle();
  }
  return keys.first;
}

void main() {
  final baseNow = DateTime.utc(2027, 1, 12, 9, 19);

  // The test font is square, so text would look wider than it is on a phone.
  setUpAll(() async => (FontLoader('Rubik')..addFont(rootBundle.load('assets/Rubik.ttf'))).load());

  for (final (locale, name) in [('en', 'Naseem'), ('ar', 'نسيم')]) {
    for (final (width, scale) in [(320.0, 1.0), (412.0, 1.0), (320.0, 2.0), (412.0, 2.0)]) {
      testWidgets('$locale, $width wide, text at $scale', (t) async {
        t.view
          ..physicalSize = Size(width, 780)
          ..devicePixelRatio = 1;
        t.platformDispatcher
          ..localesTestValue = [const Locale('fr'), Locale(locale)]
          ..textScaleFactorTestValue = scale;
        addTearDown(t.view.reset);
        addTearDown(t.platformDispatcher.clearAllTestValues);

        await t.pumpWidget(
          Holdwell(
            repo: DemoRepo(now: () => baseNow),
            keep: MemoryKeepStore(),
            now: () => baseNow,
          ),
        );
        await t.pumpAndSettle();

        expect(find.text(name), findsOneWidget);
        expect(
          Directionality.of(t.element(find.text(name))),
          locale == 'ar' ? TextDirection.rtl : TextDirection.ltr,
        );
        expect(t.takeException(), isNull);
        // Material spreads its letters, which breaks Arabic words apart.
        for (final x in t.widgetList<RichText>(find.byType(RichText))) {
          final ls = x.text.style?.letterSpacing ?? 0;
          expect(ls, 0, reason: x.text.toPlainText());
        }
      });
    }
  }

  testWidgets('language switch meets touch target size and updates copy', (t) async {
    await t.pumpWidget(
      Holdwell(
        repo: DemoRepo(now: () => baseNow),
        keep: MemoryKeepStore(),
        now: () => baseNow,
      ),
    );
    await t.pumpAndSettle();

    final button = find.widgetWithText(TextButton, 'العربية');
    expect(t.getSize(button).shortestSide, greaterThanOrEqualTo(48));
    await t.tap(button);
    await t.pumpAndSettle();
    expect(find.text('نسيم'), findsOneWidget);
    expect(find.textContaining('150 ج.م'), findsOneWidget);

    await t.tap(find.text('English'));
    await t.pumpAndSettle();
    expect(find.text('Naseem'), findsOneWidget);
    expect(find.textContaining('EGP 150'), findsOneWidget);
  });

  testWidgets('tap to hold, enter name, confirm to Yours, and see it in My keys', (t) async {
    t.view
      ..physicalSize = const Size(412, 860)
      ..devicePixelRatio = 1;
    t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAllTestValues);

    await t.pumpWidget(
      Holdwell(
        repo: DemoRepo(now: () => baseNow),
        keep: MemoryKeepStore(),
        now: () => baseNow,
      ),
    );
    await t.pumpAndSettle();

    // Find the first enabled key seat and verify it has a TalkBack label.
    final seats = find.byType(PullKeySeat);
    expect(seats, findsWidgets);
    Finder? enabledSeat;
    String? chosenPerson;
    for (final el in seats.evaluate()) {
      final w = el.widget as PullKeySeat;
      if (w.primaryKey != null) {
        expect(w.semanticLabel, startsWith('Take the '));
        chosenPerson = w.primaryKey!.name;
        enabledSeat = find.byWidget(w);
        break;
      }
    }
    expect(enabledSeat, isNotNull);

    await t.tap(enabledSeat!);
    await t.pumpAndSettle();
    expect(find.text('Held for you'), findsOneWidget);
    expect(find.descendant(of: find.byType(HeldSheet), matching: find.text('10:00')), findsOneWidget);

    // Fill name and confirm.
    await t.enterText(find.byType(TextField).first, 'Mariam Hassan');
    await t.pump();
    await t.tap(find.byType(FilledButton));
    await t.pumpAndSettle();
    expect(find.textContaining('is yours'), findsOneWidget);

    // Back to wall, then open My keys.
    await t.tap(find.text('Back to the wall'));
    await t.pumpAndSettle();
    await t.tap(find.textContaining('My keys'));
    await t.pumpAndSettle();
    expect(find.textContaining(chosenPerson!), findsWidgets);
  });

  for (final (locale, wrongText, offlineText) in [
    ('en', Say.of(Lang.en).somethingWrong, Say.of(Lang.en).problems[Problem.offline]!),
    ('ar', Say.of(Lang.ar).somethingWrong, Say.of(Lang.ar).problems[Problem.offline]!),
  ]) {
    testWidgets('unknown database error shows something wrong in $locale, never offline', (t) async {
      t.view
        ..physicalSize = const Size(412, 860)
        ..devicePixelRatio = 1;
      t.platformDispatcher
        ..localesTestValue = [Locale(locale)]
        ..accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearAllTestValues);

      var now = baseNow;
      final repo = _ErrorRepo(DemoRepo(now: () => now));
      repo.nextHoldError = ArgumentError.value('melted', 'status');
      await t.pumpWidget(Holdwell(repo: repo, keep: MemoryKeepStore(), now: () => now));
      await t.pumpAndSettle();

      final seats = find.byType(PullKeySeat);
      Finder? enabledSeat;
      for (final el in seats.evaluate()) {
        final w = el.widget as PullKeySeat;
        if (w.primaryKey != null) {
          enabledSeat = find.byWidget(w);
          break;
        }
      }
      await t.tap(enabledSeat!);
      await t.pumpAndSettle();
      expect(find.text(Say.of(Lang.values.byName(locale)).checking), findsOneWidget);
      expect(find.text(offlineText), findsNothing);

      now = now.add(const Duration(minutes: 1));
      await t.pump(const Duration(minutes: 1));
      await t.pumpAndSettle();
      expect(find.text(wrongText), findsOneWidget);
      expect(find.text(offlineText), findsNothing);
    });
  }

  void phone(WidgetTester t, {double width = 412, String locale = 'en', double scale = 1}) {
    t.view
      ..physicalSize = Size(width, 860)
      ..devicePixelRatio = 1;
    t.platformDispatcher
      ..localesTestValue = [Locale(locale)]
      ..textScaleFactorTestValue = scale
      ..accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAllTestValues);
  }

  for (final locale in ['en', 'ar']) {
    for (final (width, scale) in [(320.0, 1.0), (412.0, 1.0), (320.0, 2.0), (412.0, 2.0)]) {
      testWidgets('Held, Yours and My keys fit: $locale, $width wide, text at $scale', (t) async {
        phone(t, width: width, locale: locale, scale: scale);
        await t.pumpWidget(Holdwell(repo: DemoRepo(now: () => baseNow), keep: MemoryKeepStore(), now: () => baseNow));
        await t.pumpAndSettle();
        final say = Say.of(Lang.values.byName(locale));

        await t.tap(await _firstKey(t));
        await t.pumpAndSettle();
        expect(find.text(say.heldFor), findsOneWidget);
        expect(t.takeException(), isNull, reason: 'Held');

        // With a name written, "Clear" joins the row of the label.
        await t.enterText(find.byType(TextField).first, 'Mariam Hassan El Sayed');
        await t.pumpAndSettle();
        expect(t.takeException(), isNull, reason: 'Held with a name');

        await t.ensureVisible(find.byType(FilledButton));
        await t.tap(find.byType(FilledButton));
        await t.pumpAndSettle();
        expect(find.text(say.takeAnother), findsOneWidget);
        expect(t.takeException(), isNull, reason: 'Yours');

        await t.ensureVisible(find.byType(FilledButton));
        await t.tap(find.byType(FilledButton));
        await t.pumpAndSettle();
        await t.tap(find.textContaining(say.myKeys));
        await t.pumpAndSettle();
        expect(find.byType(Divider), findsWidgets);
        expect(t.takeException(), isNull, reason: 'My keys');
      });
    }
  }

  testWidgets('a screen reader reaches the keys on the wall, but not behind a sheet', (t) async {
    phone(t);
    await t.pumpWidget(Holdwell(repo: DemoRepo(now: () => baseNow), keep: MemoryKeepStore(), now: () => baseNow));
    await t.pumpAndSettle();
    final keys = find.semantics.byLabel(RegExp('^Take the '));
    expect(keys, findsWidgets);

    await t.tap(await _firstKey(t));
    await t.pumpAndSettle();
    expect(find.text('Held for you'), findsOneWidget);
    expect(keys, findsNothing);

    await t.enterText(find.byType(TextField).first, 'Mona');
    await t.pump();
    await t.tap(find.byType(FilledButton));
    await t.pumpAndSettle();
    expect(keys, findsNothing);
    await t.tap(find.byType(FilledButton));
    await t.pumpAndSettle();
    expect(keys, findsWidgets);
  });

  testWidgets('a screen reader can press every button on the wall, and take a key', (t) async {
    phone(t);
    final repo = DemoRepo(now: () => baseNow);
    await t.pumpWidget(Holdwell(repo: repo, keep: MemoryKeepStore(), now: () => baseNow));
    await t.pumpAndSettle();
    final buttons = find.semantics.byFlag(ui.SemanticsFlag.isButton);
    expect(buttons.evaluate().length, greaterThan(20));
    expect(
      [for (final n in buttons.evaluate()) if (!n.getSemanticsData().hasAction(ui.SemanticsAction.tap)) n.label],
      isEmpty,
    );

    t.semantics.tap(find.semantics.byLabel(RegExp('^Thursday 14 January, ')));
    await t.pumpAndSettle();
    t.semantics.tap(find.semantics.byLabel(RegExp('^Take the ')).first);
    await t.pumpAndSettle();
    expect(find.byType(HeldSheet), findsOneWidget);
    expect((await repo.mine()).single.start.day, 14);
  });

  testWidgets('a screen reader hears each empty hook alone, and what each field is for', (t) async {
    phone(t);
    await t.pumpWidget(Holdwell(repo: DemoRepo(now: () => baseNow), keep: MemoryKeepStore(), now: () => baseNow));
    await t.pumpAndSettle();
    final gone = [
      for (final w in t.widgetList<PullKeySeat>(find.byType(PullKeySeat)))
        if (w.primaryKey == null) w.noKeySemanticLabel,
    ];
    expect(gone.length, greaterThan(1));
    for (final label in gone) {
      expect(find.semantics.byLabel(label), findsOne);
    }

    await t.tap(await _firstKey(t));
    await t.pumpAndSettle();
    final fields = find.byType(EditableText);
    expect(t.getSemantics(fields.at(0)).label, 'Your name');
    expect(t.getSemantics(fields.at(1)).label, 'Phone (optional)');
    t.semantics.tap(find.semantics.byLabel('Your name').last);
    await t.pump();
    expect(t.widget<EditableText>(fields.at(0)).focusNode.hasFocus, isTrue);
  });

  testWidgets('a finger that goes up on a key moves the page, and takes nothing', (t) async {
    phone(t);
    final repo = DemoRepo(now: () => baseNow);
    await t.pumpWidget(Holdwell(repo: repo, keep: MemoryKeepStore(), now: () => baseNow));
    await t.pumpAndSettle();
    final page = t.state<ScrollableState>(
      find.descendant(of: find.byType(ListView).first, matching: find.byType(Scrollable)).first,
    ).position;

    final hand = await t.startGesture(t.getCenter(await _firstKey(t)));
    for (var i = 0; i < 10; i++) {
      await hand.moveBy(const Offset(0, -15));
    }
    expect(page.pixels, greaterThan(100));
    for (var i = 0; i < 10; i++) {
      await hand.moveBy(const Offset(0, 15));
    }
    await hand.up();
    await t.pumpAndSettle();
    expect(find.byType(HeldSheet), findsNothing);
    expect(await repo.mine(), isEmpty);
  });

  for (final locale in ['en', 'ar']) {
    testWidgets('large text never cuts the price of the chosen service, in $locale', (t) async {
      phone(t, width: 320, locale: locale, scale: 2);
      await t.pumpWidget(Holdwell(repo: DemoRepo(now: () => baseNow), keep: MemoryKeepStore(), now: () => baseNow));
      await t.pumpAndSettle();
      final box = find.byType(DropdownButton<String>);
      final words = t.renderObject<RenderParagraph>(
        find.descendant(of: box, matching: find.textContaining('650')).last,
      );
      final whole = (TextPainter(text: words.text, textDirection: words.textDirection, textScaler: words.textScaler)
            ..layout(maxWidth: words.size.width))
          .height;
      expect(words.size.height, whole);
      expect(t.getSize(box).height, greaterThanOrEqualTo(whole));
    });
  }

  testWidgets('Arabic lines have Arabic commas, also the ones only heard', (t) async {
    phone(t, locale: 'ar');
    await t.pumpWidget(Holdwell(repo: DemoRepo(now: () => baseNow), keep: MemoryKeepStore(), now: () => baseNow));
    await t.pumpAndSettle();
    final say = Say.of(Lang.ar);
    void check(String where) {
      final said = [
        for (final x in t.widgetList<RichText>(find.byType(RichText))) x.text.toPlainText(),
        for (final n in find.semantics.byPredicate((n) => n.label.isNotEmpty).evaluate()) n.label,
      ];
      expect(said.where((x) => x.contains(', ')), isEmpty, reason: where);
    }

    check('wall');
    await t.tap(await _firstKey(t));
    await t.pumpAndSettle();
    check('Held');
    await t.enterText(find.byType(TextField).first, 'منى');
    await t.pump();
    await t.ensureVisible(find.byType(FilledButton));
    await t.tap(find.byType(FilledButton));
    await t.pumpAndSettle();
    expect(find.text(say.takeAnother), findsOneWidget);
    check('Yours');
  });

  testWidgets('Back goes to the wall from My keys and from Yours, and a held key stays', (t) async {
    phone(t);
    final repo = DemoRepo(now: () => baseNow);
    await t.pumpWidget(Holdwell(repo: repo, keep: MemoryKeepStore(), now: () => baseNow));
    await t.pumpAndSettle();
    final store = t.widget<AppShell>(find.byType(AppShell)).store;
    var left = 0;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.pop') left++;
      return null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    Future<void> back() async {
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
    }

    store.setTab(1);
    await t.pumpAndSettle();
    await back();
    expect((store.tab, left), (0, 0));

    await t.tap(await _firstKey(t));
    await t.pumpAndSettle();
    await back();
    expect((left, (await repo.mine()).length), (1, 1), reason: 'the app closes and the key stays held');
    expect(find.byType(HeldSheet), findsOneWidget);

    await store.confirm('Mona', '');
    await t.pumpAndSettle();
    await back();
    expect((store.side is SidePick, store.tab, left), (true, 0, 1));
    await back();
    expect(left, 2);
  });

  testWidgets('pulling a key 40 pixels takes it, less lets it swing back', (t) async {
    phone(t);
    final repo = DemoRepo(now: () => baseNow);
    await t.pumpWidget(Holdwell(repo: repo, keep: MemoryKeepStore(), now: () => baseNow));
    await t.pumpAndSettle();
    final key = await _firstKey(t);

    Future<void> pull(double down) async {
      final hand = await t.startGesture(t.getCenter(key));
      await hand.moveBy(const Offset(0, 20)); // the first pixels only start the drag
      await hand.moveBy(Offset(0, down));
      await hand.up();
      await t.pumpAndSettle();
    }

    await pull(20);
    expect(find.byType(HeldSheet), findsNothing);
    expect(await repo.mine(), isEmpty);
    await pull(60);
    expect(find.byType(HeldSheet), findsOneWidget);
    expect(await repo.mine(), hasLength(1));
  });

  testWidgets('the deposit on the Held sheet and on the button is the one the database holds', (t) async {
    phone(t);
    final repo = DemoRepo(now: () => baseNow);
    await t.pumpWidget(Holdwell(repo: repo, keep: MemoryKeepStore(), now: () => baseNow));
    await t.pumpAndSettle();
    await t.tap(await _firstKey(t));
    await t.pumpAndSettle();
    final b = (await repo.mine()).single;
    String egp(int p) => 'EGP ${p ~/ 100}';
    expect(b.depositAmount, isNot(b.price - b.depositAmount));
    Finder onSheet(String words) => find.descendant(of: find.byType(HeldSheet), matching: find.text(words));
    expect(onSheet(egp(b.depositAmount)), findsOneWidget);
    expect(onSheet(egp(b.price - b.depositAmount)), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Leave ${egp(b.depositAmount)}'), findsOneWidget);
  });

  for (final locale in ['en', 'ar']) {
    final say = Say.of(Lang.values.byName(locale));
    testWidgets('the wall says why a key was refused, and is honest without an answer, in $locale', (t) async {
      phone(t, locale: locale);
      var now = baseNow;
      final repo = _ErrorRepo(DemoRepo(now: () => now))..nextHoldError = const Refused(Problem.taken);
      await t.pumpWidget(Holdwell(repo: repo, keep: MemoryKeepStore(), now: () => now));
      await t.pumpAndSettle();
      await t.tap(await _firstKey(t));
      await t.pumpAndSettle();
      expect(find.text(say.problems[Problem.taken]!), findsOneWidget);

      // No answer, and my keys can't be read either: nobody knows yet.
      final key = await _firstKey(t);
      repo.nextHoldError = repo.readError = const Refused(Problem.offline);
      await t.tap(key);
      await t.pumpAndSettle();
      expect(find.text(say.checking), findsOneWidget);
      expect(find.text(say.problems[Problem.offline]!), findsNothing);

      // A minute later my keys still says that nothing was saved: one sentence, not two.
      repo.readError = null;
      now = now.add(const Duration(minutes: 1));
      await t.tap(find.text(say.again));
      await t.pumpAndSettle();
      expect(find.text(say.checking), findsNothing);
      expect(find.text(say.problems[Problem.offline]!), findsOneWidget);
    });
  }

  for (final locale in ['en', 'ar']) {
    testWidgets('the cord stays between its hook and the sheet while the sheet scrolls, in $locale', (t) async {
      phone(t, width: 320, locale: locale, scale: 2);
      await t.pumpWidget(Holdwell(repo: DemoRepo(now: () => baseNow), keep: MemoryKeepStore(), now: () => baseNow));
      await t.pumpAndSettle();
      await t.tap(await _firstKey(t));
      await t.pumpAndSettle();

      /// The first and last row of the screen with cord on it, as it was last painted.
      Future<(int, int)> cord() async {
        final paper = t.renderObject<RenderRepaintBoundary>(
          find.descendant(of: find.byType(CordOverlay), matching: find.byType(RepaintBoundary)),
        );
        return (await t.runAsync(() async {
          final image = await paper.toImage();
          final dots = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
          final rows = [
            for (var y = 0; y < image.height; y++)
              if ([for (var x = 0; x < image.width; x++) dots.getUint8((y * image.width + x) * 4 + 3)].any((a) => a > 0)) y,
          ];
          image.dispose();
          return (rows.first, rows.last);
        }))!;
      }

      final sheetTop = t.getTopLeft(find.byType(HeldSheet)).dy;
      final (hook, ring) = await cord();
      expect(ring, greaterThan(sheetTop), reason: 'the key hangs over the paper');

      final scroll = t.state<ScrollableState>(
        find.descendant(of: find.byType(HeldSheet), matching: find.byType(Scrollable)).first,
      ).position;
      for (final to in [15.0, scroll.maxScrollExtent]) {
        scroll.jumpTo(to);
        // Two frames, long before the countdown's next second.
        await t.pump(const Duration(milliseconds: 16));
        await t.pump(const Duration(milliseconds: 16));
        final (top, bottom) = await cord();
        expect(top, closeTo(hook, 2), reason: 'scrolled to $to');
        expect(bottom, closeTo(to == 15 ? ring - 15 : sheetTop, 3), reason: 'scrolled to $to');
      }

      scroll.jumpTo(0);
      await t.pumpAndSettle();
      expect((await cord()).$2, closeTo(ring, 2), reason: 'scrolled back');
    });
  }

  testWidgets('an offline wall and an offline tap say it once', (t) async {
    phone(t);
    final repo = _ErrorRepo(DemoRepo(now: () => baseNow));
    await t.pumpWidget(Holdwell(repo: repo, keep: MemoryKeepStore(), now: () => baseNow));
    await t.pumpAndSettle();
    repo.nextHoldError = const Refused(Problem.offline, sent: false);
    await t.tap(await _firstKey(t));
    await t.pumpAndSettle();
    repo.readError = const Refused(Problem.offline);
    await t.widget<AppShell>(find.byType(AppShell)).store.refreshBusy();
    await t.pumpAndSettle();
    expect(find.text(Say.of(Lang.en).problems[Problem.offline]!), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });
}
