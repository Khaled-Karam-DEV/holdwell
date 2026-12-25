import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holdwell/data/demo_repo.dart';
import 'package:holdwell/keep/prefs.dart';
import 'package:holdwell/main.dart';
import 'package:holdwell/ui/held_sheet.dart';
import 'package:holdwell/ui/pull_key.dart';

void main() {
  // The shop can answer before the next picture, so the paper and the flying key arrive together.
  testWidgets('a key flies to paper that has no size yet', (t) async {
    t.view
      ..devicePixelRatio = 3
      ..physicalSize = const Size(393, 1400) * 3;
    addTearDown(t.view.reset);
    DateTime now() => DateTime.utc(2027, 1, 12, 9, 19);
    await t.pumpWidget(Holdwell(repo: DemoRepo(now: now), keep: MemoryKeepStore(), now: now));
    await t.pump(const Duration(seconds: 2));
    await t.pump(const Duration(seconds: 1));
    final key = find.byWidgetPredicate((w) => w is PullKeySeat && w.primaryKey != null).first;
    final finger = await t.startGesture(t.getCenter(key));
    await t.pump(const Duration(milliseconds: 80));
    await t.runAsync(() async {
      await finger.up();
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await t.pump(const Duration(milliseconds: 16));
    expect(t.takeException(), isNull);
    expect(find.byType(HeldSheet), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    expect(t.takeException(), isNull);
  });
}
