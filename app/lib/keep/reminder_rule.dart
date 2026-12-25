/// When the phone reminds someone of a key, and what it says. No Android in here.
library;

import '../data/clock.dart';
import '../data/rules.dart';
import '../data/types.dart';
import '../ui/words.dart';

const _nightFrom = 21 * 60, _nightTo = 9 * 60, _evening = 20 * 60;
const _together = Duration(hours: 6);

/// More than the five keys one customer can have would ever need.
const mostReminders = 10;

/// One moment to remind of one key.
class Due {
  const Due(this.at, {this.deadline = false, this.visit = false});
  final DateTime at;

  /// What it speaks of. Both can be true.
  final bool deadline, visit;
}

/// Something at night comes at eight the evening before.
DateTime _awake(Clock clock, DateTime at) {
  final minute = clock.minute(at);
  if (minute >= _nightTo && minute < _nightFrom) return at;
  final evening = minute < _nightTo ? addDays(clock.day(at), -1) : clock.day(at);
  return clock.instant(evening, _evening) ?? at;
}

/// Every moment for this key, seen from when it was booked. Never from now: asked again after the
/// first one came, the answer must not grow a second one.
/// Only the moment of the hold is known. It may have been paid [toPay] later, and a visit that was a day
/// away before that and not after it gets the later reminder.
List<Due> duesOf(Booking b, Clock clock, {required Duration toPay}) {
  if (b.status != Status.booked) return const [];
  DateTime? after(DateTime at) {
    final awake = _awake(clock, at);
    return awake.isAfter(b.madeAt) ? awake : null;
  }

  final dayBefore = b.start.subtract(const Duration(hours: 24));
  final visit = after(b.madeAt.add(toPay).isBefore(dayBefore) ? dayBefore : b.start.subtract(const Duration(hours: 2)));
  final deadline = b.deposit == Deposit.paid
      ? after(lastCall(b.start, b.handBackHours).subtract(const Duration(hours: 3)))
      : null;

  if (visit != null && deadline != null && visit.difference(deadline).abs() <= _together) {
    return [Due(visit.isBefore(deadline) ? visit : deadline, deadline: true, visit: true)];
  }
  return [
    if (deadline != null) Due(deadline, deadline: true),
    if (visit != null) Due(visit, visit: true),
  ]..sort((a, b) => a.at.compareTo(b.at));
}

class Reminder {
  const Reminder({required this.id, required this.keyId, required this.at, required this.title, required this.body});

  /// The same key and place always get the same number, so making it again replaces it.
  final int id;
  final String keyId;
  final DateTime at;

  /// Seen on a locked phone: the shop and the time, never the service or a person.
  final String title, body;
}

/// Every reminder of the keys that are still to come, first one first, also those whose moment passed.
List<Reminder> remindersOf(Iterable<Booking> keys, {required Shop shop, required Clock clock, required Lang lang, required DateTime now}) => [
  for (final b in keys)
    if (b.start.isAfter(now))
      for (final (i, due) in duesOf(b, clock, toPay: Duration(minutes: shop.holdMinutes)).indexed)
        Reminder(
          id: _numberOf('${b.id}/$i'),
          keyId: b.id,
          at: due.at,
          title: shop.name[lang],
          body: reminderText(b, due, clock: clock, lang: lang),
        ),
]..sort((a, b) => a.at.compareTo(b.at));

String reminderText(Booking b, Due due, {required Clock clock, required Lang lang}) {
  final say = Say.of(lang), format = Format(lang, clock);
  final visit = format.dayAt(b.start), back = format.dayAt(lastCall(b.start, b.handBackHours));
  return [
    if (due.visit) say.remindVisit(visit),
    if (due.deadline) say.remindBack(back),
    say.remindCheck,
  ].join(' ');
}

/// FNV-1a, because [String.hashCode] may differ after an update. Small numbers stay free for others.
int _numberOf(String s) {
  var h = 0x811c9dc5;
  for (final c in s.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0xffffffff;
  }
  return 100 + h % 0x7fffff00;
}
