import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holdwell/main.dart';

void main() {
  // The test font is square, so text would look wider than it is on a phone.
  setUpAll(() async => (FontLoader('Rubik')..addFont(rootBundle.load('assets/Rubik.ttf'))).load());

  for (final (locale, name) in [('en', 'Naseem'), ('ar', 'نسيم')]) {
    for (final (width, scale) in [(320.0, 1.0), (412.0, 1.0), (320.0, 2.0)]) {
      testWidgets('$locale, $width wide, text at $scale', (t) async {
        t.view
          ..physicalSize = Size(width, 640)
          ..devicePixelRatio = 1;
        t.platformDispatcher
          ..localesTestValue = [const Locale('fr'), Locale(locale)]
          ..textScaleFactorTestValue = scale;
        addTearDown(t.view.reset);
        addTearDown(t.platformDispatcher.clearAllTestValues);
        await t.pumpWidget(const Holdwell());
        expect(find.text(name), findsOneWidget);
        expect(Directionality.of(t.element(find.text(name))), locale == 'ar' ? TextDirection.rtl : TextDirection.ltr);
        expect(t.takeException(), isNull);
        // Material spreads its letters, which breaks Arabic words apart.
        for (final x in t.widgetList<RichText>(find.byType(RichText))) {
          expect(x.text.style!.letterSpacing, 0, reason: x.text.toPlainText());
        }
      });
    }
  }

  testWidgets('the language can be switched and back, with a button big enough to hit', (t) async {
    await t.pumpWidget(const Holdwell());
    final button = find.byType(TextButton);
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
}
