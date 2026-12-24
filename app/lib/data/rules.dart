/// The rules of src/data/rules.ts, in Dart. contract/wall.json holds both to the same answers.
library;

import 'clock.dart';
import 'types.dart';

/// One hook on the wall, and whose keys hang on it. [at] is null when the clocks jump over it.
class Hook {
  const Hook(this.minute, this.at, this.free);
  final int minute;
  final DateTime? at;
  final List<String> free;
}

/// Can this person start this service now? The database asks the same question again.
bool fits(Clock clock, Shop shop, Person person, Service service, DateTime start, List<Busy> busy, DateTime now) {
  if (!start.isAfter(now) || !person.services.contains(service.id)) return false;
  final day = clock.day(start);
  if (day.isAfter(addDays(clock.day(now), shop.daysAhead))) return false;
  final from = clock.minute(start), end = start.add(Duration(minutes: service.minutes));
  return person.hours[weekday(day)].any((h) => from >= h.$1 && from + service.minutes <= h.$2 && (from - h.$1) % shop.step == 0) &&
      !busy.any((b) => b.personId == person.id && b.start.isBefore(end) && start.isBefore(b.end));
}

/// Every hook of a day, from the first opening to the last closing. No hooks means closed.
List<Hook> hooks(Clock clock, ShopPage page, Service service, DateTime day, List<Busy> busy, DateTime now) {
  final open = [for (final p in page.people) ...p.hours[weekday(day)]];
  if (open.isEmpty) return const [];
  final first = open.map((h) => h.$1).reduce((a, b) => a < b ? a : b), last = open.map((h) => h.$2).reduce((a, b) => a > b ? a : b);
  final list = <Hook>[];
  for (var minute = first; minute < last; minute += page.shop.step) {
    final at = clock.instant(day, minute);
    list.add(
      Hook(minute, at, [
        if (at != null)
          for (final p in page.people)
            if (fits(clock, page.shop, p, service, at, busy, now)) p.id,
      ]),
    );
  }
  return list;
}

/// The days a customer can pick from: today, and as many more as the shop opens ahead.
List<DateTime> daysOf(Shop shop, DateTime today) => [for (var i = 0; i <= shop.daysAhead; i++) addDays(today, i)];

/// Handing back up to this moment returns the deposit.
DateTime lastCall(DateTime start, int handBackHours) => start.subtract(Duration(hours: handBackHours));
bool inTime(DateTime start, int handBackHours, DateTime now) => !now.isAfter(lastCall(start, handBackHours));
