import 'package:flutter_test/flutter_test.dart';
import 'package:holdwell/data/clock.dart';
import 'package:holdwell/data/demo.dart';
import 'package:holdwell/data/rules.dart';
import 'package:holdwell/data/types.dart';

import 'contract.dart';

void main() {
  final wall = contract('wall');
  final pages = {for (final e in (wall['pages'] as Map<String, dynamic>).entries) e.key: ShopPage.of(e.value as Map<String, dynamic>)};

  group('the same hooks as the web page', () {
    for (final c in (wall['hooks'] as List).cast<Map<String, dynamic>>()) {
      test(c['why'] as String, () {
        final page = pages[c['page']]!;
        final busy = [for (final b in (c['busy'] as List).cast<Map<String, dynamic>>()) Busy(b['personId'] as String, ms(b['start']), ms(b['end']))];
        final got = hooks(Clock(page.shop.timezone), page, page.services.firstWhere((s) => s.id == c['service']), day(c['day']), busy, ms(c['now']));
        expect([
          for (final h in got) [h.minute, h.at?.millisecondsSinceEpoch, h.free],
        ], c['hooks']);
      });
    }
  });

  test('the clock is the shop\'s, also when the clocks change', () {
    for (final c in (wall['clock'] as List).cast<Map<String, dynamic>>()) {
      final clock = Clock(c['tz'] as String), at = ms(c['at']);
      expect([clock.day(at), clock.minute(at), weekday(clock.day(at))], [day(c['day']), c['minute'], c['weekday']], reason: '$c');
    }
  });

  test('the days on offer', () {
    for (final c in (wall['days'] as List).cast<Map<String, dynamic>>()) {
      expect(daysOf(pages[c['page']]!.shop, day(c['today'])), [for (final d in c['days'] as List) day(d)]);
    }
  });

  test('handing back in time, to the millisecond', () {
    for (final c in (wall['handBack'] as List).cast<Map<String, dynamic>>()) {
      final start = ms(c['start']), hours = c['handBackHours'] as int;
      expect(lastCall(start, hours), ms(c['lastCall']));
      expect(inTime(start, hours, ms(c['now'])), c['inTime'], reason: '$c');
    }
  });

  test('what is stamped on a key', () {
    for (final c in (wall['stamps'] as List).cast<List<dynamic>>()) {
      expect(stamp(c[0] as int), c[1]);
    }
  });

  test('the demo is the same shop as on the web', () {
    expect(_plain(demoPage), _plain(pages['naseem']!));
  });
}

List<Object> _plain(ShopPage p) {
  final s = p.shop;
  return [
    [s.id, s.slug, s.name.en, s.name.ar, s.about.en, s.about.ar, s.timezone, s.handBackHours, s.step, s.holdMinutes, s.daysAhead],
    for (final v in p.services) [v.id, v.name.en, v.name.ar, v.minutes, v.price, v.deposit],
    for (final x in p.people)
      [
        x.id,
        x.name.en,
        x.name.ar,
        x.tone,
        [...x.services],
        x.hours,
      ],
  ];
}
