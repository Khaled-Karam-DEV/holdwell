import 'package:flutter_test/flutter_test.dart';
import 'package:holdwell/data/clock.dart';
import 'package:holdwell/data/demo.dart';
import 'package:holdwell/data/rules.dart';
import 'package:holdwell/data/types.dart';
import 'package:holdwell/keep/reminder_rule.dart';

import 'keys.dart';

/// The table in APP_SPEC 7, and every rule under it.
void main() {
  final cairo = Clock('Africa/Cairo');
  final toPay = Duration(minutes: demoPage.shop.holdMinutes);
  // Monday 11 January 2027. Thursday is the 14th.
  DateTime at(int day, int hour, [int minute = 0]) => cairo.instant(DateTime.utc(2027, 1, day), hour * 60 + minute)!;
  List<(DateTime, bool, bool)> dues(Booking b) => [for (final d in duesOf(b, cairo, toPay: toPay)) (d.at, d.deadline, d.visit)];

  group('the examples in the spec', () {
    test('Thursday 10:00 gets Tuesday 20:00 and Wednesday 10:00', () {
      expect(dues(key(at(14, 10), made: at(11, 10))), [(at(12, 20), true, false), (at(13, 10), false, true)]);
    });
    test('Thursday 16:00 gets one on Wednesday 13:00, saying both', () {
      expect(dues(key(at(14, 16), made: at(11, 16))), [(at(13, 13), true, true)]);
    });
    test('Thursday 10:00, booked on Wednesday at 20:00, gets none', () {
      expect(dues(key(at(14, 10), made: at(13, 20))), isEmpty);
    });
  });

  test('booked less than a day before, it comes two hours before', () {
    expect(dues(key(at(14, 16), made: at(14, 11))), [(at(14, 14), false, true)]);
    expect(dues(key(at(14, 16), made: at(13, 16))), [(at(14, 14), false, true)], reason: 'exactly a day before');
  });

  test('held just before the day-before line and paid just after it, it still comes, once', () {
    // The shop gives ten minutes to pay, and only the moment of the hold is known.
    for (final (made, due) in [
      (at(13, 15, 49), at(13, 16)),
      (at(13, 15, 50), at(14, 14)),
      (at(13, 15, 59), at(14, 14)),
      (at(13, 16), at(14, 14)),
    ]) {
      final list = remindersOf([key(at(14, 16), made: made)], shop: demoPage.shop, clock: cairo, lang: Lang.en, now: made);
      expect([for (final r in list) r.at], [due], reason: '$made');
    }
  });

  test('one that comes minutes after the hold is still made', () {
    expect(dues(key(at(14, 23), made: at(13, 19, 55), deposit: Deposit.none)), [(at(13, 20), false, true)]);
  });

  test('the edges of the night and of six hours', () {
    // The deadline is 100 hours before the visit and its reminder 3 hours earlier, so the visit's own is days away.
    Booking deadlineAt(int hour, [int minute = 0]) =>
        key(at(16, hour, minute).add(const Duration(hours: 103)), made: at(11, 10), handBackHours: 100);
    expect(dues(deadlineAt(9)).first.$1, at(16, 9));
    expect(dues(deadlineAt(8, 59)).first.$1, at(15, 20));
    expect(dues(deadlineAt(20, 59)).first.$1, at(16, 20, 59));
    expect(dues(deadlineAt(21)).first.$1, at(16, 20));
    // 24 hours and a hand-back of 27 or 28 hours: the two are six and seven hours apart.
    expect(dues(key(at(14, 18), made: at(11, 10), handBackHours: 27)), [(at(13, 12), true, true)]);
    expect(dues(key(at(14, 18), made: at(11, 10), handBackHours: 28)), [(at(13, 11), true, false), (at(13, 18), false, true)]);
  });

  test('only a paid deposit has a deadline, and only a booked key to come has reminders', () {
    expect(dues(key(at(14, 10), made: at(11, 10), deposit: Deposit.none)), [(at(13, 10), false, true)]);
    for (final s in Status.values.where((s) => s != Status.booked)) {
      expect(dues(key(at(14, 10), made: at(11, 10), status: s)), isEmpty, reason: s.name);
    }
    final b = key(at(14, 10), made: at(11, 10));
    List<Reminder> seen(DateTime now) => remindersOf([b], shop: demoPage.shop, clock: cairo, lang: Lang.en, now: now);
    expect(seen(at(14, 9)), hasLength(2), reason: 'also those that passed, so nobody makes a new one');
    expect(seen(at(14, 10)), isEmpty);
  });

  test('7,776 cases: never at night, never in the past, never after its deadline, never two close together', () {
    var cases = 0;
    // A plain week, and one where the clocks change on Friday 30 April.
    for (final day in [DateTime.utc(2027, 1, 14), DateTime.utc(2027, 4, 30)]) {
      for (final hour in [0, 8, 9, 10, 13, 16, 19, 21, 23]) {
        final start = cairo.instant(day, hour * 60) ?? cairo.instant(day, hour * 60 + 60)!;
        for (final rule in [0, 2, 12, 24, 48, 720]) {
          for (var i = 0; i < 72; i++) {
            cases++;
            // Close together near the visit, days apart further away.
            final made = start.subtract(Duration(minutes: 7 + i * 20 + i * i * 9));
            final why = '$start, $rule h, booked $made';
            final list = duesOf(key(start, made: made, handBackHours: rule), cairo, toPay: toPay);
            final deadline = lastCall(start, rule);
            expect(list.length, lessThanOrEqualTo(2), reason: why);
            for (final d in list) {
              expect(cairo.minute(d.at), inInclusiveRange(9 * 60, 21 * 60 - 1), reason: why);
              expect(d.at.isAfter(made) && d.at.isBefore(start), isTrue, reason: why);
              if (d.deadline) expect(d.at.isAfter(deadline.subtract(const Duration(hours: 3))), isFalse, reason: why);
            }
            if (list.length == 2) expect(list[1].at.difference(list[0].at), greaterThan(const Duration(hours: 6)), reason: why);
            // Not only silence: with enough time both are said.
            final dayAndNight = start.subtract(const Duration(hours: 24 + 13));
            if (made.isBefore(dayAndNight)) expect(list.any((d) => d.visit), isTrue, reason: why);
            if (made.isBefore(deadline.subtract(const Duration(hours: 3 + 13)))) expect(list.any((d) => d.deadline), isTrue, reason: why);
          }
        }
      }
    }
    expect(cases, 7776);
  });

  test('the text names the shop, the day and the hour, and never the service or a person', () {
    final early = key(at(14, 10), made: at(11, 10)), late = key(at(14, 16), made: at(11, 16), id: 'k2');
    for (final (lang, texts) in [
      (
        Lang.en,
        [
          'Hang it back by Wednesday 13 January at 10:00 AM and your deposit comes back. Open the app to check.',
          'Your key is for Thursday 14 January at 10:00 AM. Open the app to check.',
          'Your key is for Thursday 14 January at 4:00 PM. Hang it back by Wednesday 13 January at 4:00 PM and your deposit comes back. Open the app to check.',
        ],
      ),
      (
        Lang.ar,
        [
          'رجّعه قبل يوم الأربعاء 13 يناير الساعة 10:00 ص والعربون يرجعلك. افتح التطبيق واتأكد.',
          'مفتاحك معاده يوم الخميس 14 يناير الساعة 10:00 ص. افتح التطبيق واتأكد.',
          'مفتاحك معاده يوم الخميس 14 يناير الساعة 4:00 م. رجّعه قبل يوم الأربعاء 13 يناير الساعة 4:00 م والعربون يرجعلك. افتح التطبيق واتأكد.',
        ],
      ),
    ]) {
      final list = remindersOf([late, early], shop: demoPage.shop, clock: cairo, lang: lang, now: at(11, 17));
      expect([for (final r in list) r.body.replaceAll('\u00a0', ' ')], texts);
      expect({for (final r in list) r.title}, {demoPage.shop.name[lang]});
      expect({for (final r in list) r.id}, hasLength(3));
      final secret = [
        early.name, early.phone,
        for (final p in demoPage.people) ...[p.name.en, p.name.ar],
        for (final s in demoPage.services) ...[s.name.en, s.name.ar],
      ];
      for (final r in list) {
        for (final word in secret) {
          expect('${r.title} ${r.body}', isNot(contains(word)));
        }
      }
    }
  });
}
