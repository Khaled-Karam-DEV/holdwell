import 'package:timezone/data/latest_all.dart' as data;
import 'package:timezone/timezone.dart' as tz;

const _minute = Duration(minutes: 1);

/// The wall clock in the shop. The phone's own time zone is never asked.
/// A day is a [DateTime] at midnight UTC, used only as a date.
class Clock {
  Clock(String zone) : _zone = _find(zone);
  final tz.Location _zone;

  static bool _ready = false;
  static tz.Location _find(String zone) {
    if (!_ready) data.initializeTimeZones();
    _ready = true;
    return tz.getLocation(zone);
  }

  /// What the wall clock shows, written as if it were UTC, so it can be added to.
  DateTime wall(DateTime at) {
    final t = tz.TZDateTime.from(at, _zone);
    return DateTime.utc(t.year, t.month, t.day, t.hour, t.minute, t.second, t.millisecond, t.microsecond);
  }

  DateTime day(DateTime at) {
    final w = wall(at);
    return DateTime.utc(w.year, w.month, w.day);
  }

  /// Minutes since midnight on the wall clock, without the seconds.
  int minute(DateTime at) {
    final w = wall(at);
    return w.hour * 60 + w.minute;
  }

  /// The instant a wall clock shows this. Null when the clocks jump over it; the first one when they repeat it.
  DateTime? instant(DateTime day, int minute) {
    final want = day.add(_minute * minute);
    for (final near in [want.subtract(const Duration(hours: 12)), want.add(const Duration(hours: 12))]) {
      final at = want.subtract(wall(near).difference(near));
      if (wall(at) == want) return at;
    }
    return null;
  }
}

DateTime addDays(DateTime day, int n) => day.add(Duration(days: n));

/// 0 is Sunday, as in the database.
int weekday(DateTime day) => day.weekday % 7;

/// 3:00, as it is stamped on a key.
String stamp(int minute) => '${(minute ~/ 60 + 11) % 12 + 1}:${'${minute % 60}'.padLeft(2, '0')}';
