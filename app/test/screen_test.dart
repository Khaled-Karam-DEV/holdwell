import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holdwell/data/demo_repo.dart';
import 'package:holdwell/data/repo.dart';
import 'package:holdwell/data/types.dart';
import 'package:holdwell/keep/prefs.dart';
import 'package:holdwell/main.dart';
import 'package:holdwell/ui/held_sheet.dart';
import 'package:holdwell/ui/pull_key.dart';
import 'package:holdwell/ui/words.dart';

class _ErrorRepo implements Repo {
  _ErrorRepo(this.inner);
  final DemoRepo inner;
  Object? nextHoldError;

  @override
  Future<ShopPage?> shop() => inner.shop();
  @override
  Future<List<Busy>> busy(DateTime from, DateTime to) => inner.busy(from, to);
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
  Future<List<Booking>> mine() => inner.mine();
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

      final repo = _ErrorRepo(DemoRepo(now: () => baseNow));
      repo.nextHoldError = ArgumentError.value('melted', 'status');
      await t.pumpWidget(Holdwell(repo: repo, keep: MemoryKeepStore(), now: () => baseNow));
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

      expect(find.text(wrongText), findsOneWidget);
      expect(find.text(offlineText), findsNothing);
    });
  }
}
