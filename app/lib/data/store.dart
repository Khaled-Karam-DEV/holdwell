import 'dart:async';
import 'dart:math';
import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../keep/prefs.dart';
import 'clock.dart';
import 'repo.dart';
import 'rules.dart';
import 'types.dart';

sealed class Side {
  const Side();
}

final class SidePick extends Side {
  const SidePick();
}

final class SideHeld extends Side {
  const SideHeld(this.booking);
  final Booking booking;
}

final class SideYours extends Side {
  const SideYours(this.booking);
  final Booking booking;
}

class DayKeys {
  const DayKeys({required this.day, required this.hooks, required this.left});
  final DateTime day;
  final List<Hook> hooks;
  final int left;
}

/// Central state for the wall, held key, yours, and my keys.
/// Keeps one key in hand, saves request IDs before sending, ignores late replies,
/// and tracks the shop clock offset from server answers.
class WallStore extends ChangeNotifier {
  WallStore({
    required this.repo,
    required this.keep,
    required Lang initialLang,
    DateTime Function()? now,
  }) : _lang = initialLang,
       _now = now ?? (() => DateTime.now().toUtc());

  final Repo repo;
  final KeepStore keep;
  final DateTime Function() _now;

  Lang _lang;
  ShopPage? _page;
  Clock? _clock;
  List<Busy>? _busy;
  List<Booking>? _mine;
  String? _serviceId;
  String? _personId;
  DateTime? _selectedDay;
  int _tab = 0;
  Side _side = const SidePick();
  Problem? _problem;
  bool _unexpectedError = false;
  bool _loadingWall = true;
  bool _noShop = false;
  bool _wallOffline = false;
  bool _working = false;
  bool _disposed = false;
  String _savedName = '';
  String _savedPhone = '';
  Duration _clockOffset = Duration.zero;
  ({DateTime at, String who})? _away;
  bool _cordCut = false;
  int _busySeq = 0;
  int _mineSeq = 0;
  Timer? _tickTimer;
  void Function()? _unwatch;

  Lang get lang => _lang;
  ShopPage? get page => _page;
  Clock? get clock => _clock;
  List<Busy>? get busy => _busy;
  List<Booking>? get mine => _mine;
  String? get serviceId => _serviceId;
  String? get personId => _personId;
  DateTime? get selectedDay => _selectedDay;
  int get tab => _tab;
  Side get side => _side;
  Problem? get problem => _problem;
  bool get unexpectedError => _unexpectedError;
  bool get loadingWall => _loadingWall;
  bool get noShop => _noShop;
  bool get wallOffline => _wallOffline;
  bool get working => _working;
  String get savedName => _savedName;
  String get savedPhone => _savedPhone;
  ({DateTime at, String who})? get away => _away;
  bool get cordCut => _cordCut;
  DemoControls? get demo => repo is DemoControls ? repo as DemoControls : null;

  /// Shop clock estimate using the persisted difference from server `made_at`.
  DateTime get shopNow => _now().add(_clockOffset);

  int get upcomingCount {
    final now = shopNow;
    return (_mine ?? const []).where((b) => b.status == Status.booked && b.start.isAfter(now)).length;
  }

  Service? get selectedService {
    final p = _page;
    if (p == null || p.services.isEmpty) return null;
    return p.services.where((s) => s.id == _serviceId).firstOrNull ?? p.services.first;
  }

  List<Person> get filteredPeople {
    final p = _page;
    final s = selectedService;
    if (p == null || s == null) return const [];
    return [
      for (final person in p.people)
        if (person.services.contains(s.id) && (_personId == null || person.id == _personId)) person,
    ];
  }

  List<DayKeys> get week {
    final p = _page;
    final c = _clock;
    final s = selectedService;
    if (p == null || c == null || s == null) return const [];
    final now = shopNow;
    final flooredNow = DateTime.utc(now.year, now.month, now.day, now.hour, now.minute);
    final today = c.day(flooredNow);
    final filtered = ShopPage(shop: p.shop, services: p.services, people: filteredPeople);
    final busyList = _busy ?? const <Busy>[];
    return [
      for (final day in daysOf(p.shop, today))
        _buildDay(c, filtered, s, day, busyList, flooredNow),
    ];
  }

  DayKeys _buildDay(Clock c, ShopPage filtered, Service s, DateTime day, List<Busy> busyList, DateTime flooredNow) {
    final every = hooks(c, filtered, s, day, busyList, flooredNow);
    final ahead = every.indexWhere((h) => h.at != null && h.at!.isAfter(flooredNow));
    final visible = ahead < 0 ? every : every.sublist(ahead - (ahead % 4));
    final left = visible.where((h) => h.free.isNotEmpty).length;
    return DayKeys(day: day, hooks: visible, left: left);
  }

  DayKeys? get openDay {
    final w = week;
    if (w.isEmpty) return null;
    return w.where((d) => d.left > 3).firstOrNull ?? w.first;
  }

  DayKeys? get currentDay {
    final w = week;
    if (w.isEmpty) return null;
    if (_selectedDay != null) {
      final hit = w.where((d) => d.day == _selectedDay).firstOrNull;
      if (hit != null) return hit;
    }
    return openDay;
  }

  /// Remaining whole seconds for the currently held key, using the shop clock.
  int heldSecondsLeft(Booking b) {
    final until = b.holdUntil;
    if (until == null) return 0;
    final now = shopNow;
    final base = now.isAfter(b.madeAt) ? now : b.madeAt;
    final ms = until.difference(base).inMilliseconds;
    if (ms <= 0) return 0;
    return (ms / 1000).ceil();
  }

  Future<void> start() async {
    final savedLang = await keep.readLang();
    if (savedLang != null) _lang = savedLang;
    final (n, ph) = await keep.readContact();
    _savedName = n;
    _savedPhone = ph;
    final offsetMs = await keep.readClockOffsetMs();
    if (offsetMs != null) _clockOffset = Duration(milliseconds: offsetMs);

    _unwatch = repo.watch(() {
      unawaited(refreshBusy());
      unawaited(refreshMine());
    });
    repo.setVisible(_tab == 0);
    await load();
  }

  Future<void> load() async {
    _loadingWall = true;
    _wallOffline = false;
    _noShop = false;
    _unexpectedError = false;
    _problem = null;
    _notify();

    try {
      final page = await repo.shop();
      if (_disposed) return;
      if (page == null) {
        _page = null;
        _noShop = true;
        _loadingWall = false;
        _notify();
        return;
      }
      _page = page;
      _clock = Clock(page.shop.timezone);
      if (page.services.isNotEmpty) {
        _serviceId = _serviceId != null && page.services.any((s) => s.id == _serviceId)
            ? _serviceId
            : (page.services.length > 1 ? page.services[1].id : page.services.first.id);
      }
      _loadingWall = false;
      _notify();

      await Future.wait([refreshBusy(), refreshMine(restoreHold: true)]);
    } catch (e) {
      if (_disposed) return;
      _loadingWall = false;
      if (e is Refused && e.problem == Problem.offline) {
        _wallOffline = true;
      } else if (e is Refused) {
        _problem = e.problem;
      } else {
        _unexpectedError = true;
      }
      _notify();
    }
  }

  Future<void> refreshBusy() async {
    final p = _page;
    if (p == null || _disposed) return;
    final seq = ++_busySeq;
    final now = shopNow;
    final from = now.subtract(const Duration(days: 1));
    final to = now.add(Duration(days: p.shop.daysAhead + 2));
    try {
      final rows = await repo.busy(from, to);
      if (_disposed || seq != _busySeq) return;
      _busy = rows;
      _wallOffline = false;
      _notify();
    } catch (e) {
      if (_disposed || seq != _busySeq) return;
      if (e is Refused && e.problem == Problem.offline) {
        _wallOffline = true;
      } else if (e is Refused) {
        _problem = e.problem;
      } else {
        _unexpectedError = true;
      }
      _notify();
    }
  }

  Future<void> refreshMine({bool restoreHold = false}) async {
    if (_disposed) return;
    final seq = ++_mineSeq;
    try {
      final rows = await repo.mine();
      if (_disposed || seq != _mineSeq) return;
      _mine = rows;
      if (restoreHold && _side is SidePick && !_working) {
        final now = shopNow;
        final active = rows
            .where((b) => b.status == Status.held && b.holdUntil != null && b.holdUntil!.isAfter(now))
            .firstOrNull;
        if (active != null) {
          _serviceId = active.serviceId ?? _serviceId;
          _selectedDay = _clock?.day(active.start);
          _away = (at: active.start, who: active.personId);
          _cordCut = false;
          _side = SideHeld(active);
          _startTick();
        }
      }
      _notify();
    } catch (e) {
      if (_disposed || seq != _mineSeq) return;
      if (e is Refused) {
        if (e.problem != Problem.offline) _problem = e.problem;
      } else {
        _unexpectedError = true;
      }
      _notify();
    }
  }

  void _syncClock(DateTime serverMadeAt) {
    _clockOffset = serverMadeAt.difference(_now());
    unawaited(keep.saveClockOffsetMs(_clockOffset.inMilliseconds));
  }

  void _startTick() {
    _tickTimer?.cancel();
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_disposed) return;
      final current = _side;
      if (current is! SideHeld) {
        _tickTimer?.cancel();
        _tickTimer = null;
        return;
      }
      if (heldSecondsLeft(current.booking) <= 0 && !_working) {
        _expireLocalHold();
      } else {
        _notify();
      }
    });
  }

  void _stopTick() {
    _tickTimer?.cancel();
    _tickTimer = null;
  }

  void _expireLocalHold() {
    _stopTick();
    _away = null;
    _cordCut = false;
    _side = const SidePick();
    _problem = Problem.holdOver;
    unawaited(keep.clearPendingHold());
    unawaited(refreshBusy());
    unawaited(refreshMine());
    _notify();
  }

  void setLang(Lang next) {
    if (_lang == next) return;
    _lang = next;
    unawaited(keep.saveLang(next));
    _notify();
  }

  void setService(String id) {
    if (_serviceId == id) return;
    _serviceId = id;
    if (_personId != null && _page != null) {
      final person = _page!.people.where((p) => p.id == _personId).firstOrNull;
      if (person == null || !person.services.contains(id)) _personId = null;
    }
    _problem = null;
    _unexpectedError = false;
    _notify();
  }

  void setPerson(String? id) {
    if (_personId == id) return;
    _personId = id;
    _problem = null;
    _unexpectedError = false;
    _notify();
  }

  void setDay(DateTime day) {
    _selectedDay = day;
    _problem = null;
    _unexpectedError = false;
    _notify();
  }

  void setTab(int index) {
    if (_tab == index) return;
    _tab = index;
    repo.setVisible(index == 0);
    if (index == 1) {
      unawaited(refreshMine());
    } else {
      unawaited(refreshBusy());
    }
    _notify();
  }

  void dismissSide() {
    if (_side is SideHeld) return;
    _side = const SidePick();
    _away = null;
    _cordCut = false;
    _problem = null;
    _unexpectedError = false;
    _notify();
  }

  Future<void> clearSavedContact() async {
    _savedName = '';
    _savedPhone = '';
    await keep.clearContact();
    _notify();
  }

  /// Pulls or taps a key. Saves requestId BEFORE sending, recovers on lost answer.
  Future<bool> take(DateTime start, Person person) async {
    final svcId = _serviceId;
    if (_working || svcId == null) return false;
    _working = true;
    _problem = null;
    _unexpectedError = false;
    final previousSide = _side;
    final previous = previousSide is SideHeld ? previousSide.booking : null;
    final previousAway = _away;
    _away = (at: start, who: person.id);
    _cordCut = false;
    _notify();

    // Reuse the saved request ID only if retrying the exact same slot.
    var pending = await keep.readPendingHold();
    final sameAsk = pending != null &&
        pending.serviceId == svcId &&
        pending.personId == person.id &&
        pending.start.isAtSameMomentAs(start);
    final requestId = sameAsk ? pending.requestId : _uuidV4();
    pending = PendingHold(
      requestId: requestId,
      serviceId: svcId,
      personId: person.id,
      start: start,
      lang: _lang,
    );
    await keep.savePendingHold(pending);

    try {
      final held = await repo.hold(
        Ask(
          serviceId: svcId,
          personId: person.id,
          start: start,
          lang: _lang,
          requestId: requestId,
        ),
      );
      if (_disposed) return false;
      await keep.clearPendingHold();
      _syncClock(held.madeAt);

      if (held.status == Status.expired || (held.holdUntil != null && !held.holdUntil!.isAfter(shopNow))) {
        _away = previousAway;
        _problem = Problem.holdOver;
        _working = false;
        unawaited(refreshBusy());
        _notify();
        return false;
      }

      // One key in hand: take the new one first, then let the old one go.
      if (previous != null && previous.id != held.id) {
        unawaited(repo.letGo(previous.id).catchError((_) {}));
      }
      _selectedDay = _clock?.day(held.start) ?? _selectedDay;
      _side = SideHeld(held);
      _away = (at: held.start, who: held.personId);
      _cordCut = false;
      _startTick();
      _working = false;
      unawaited(refreshBusy());
      unawaited(refreshMine());
      _notify();
      return true;
    } on Refused catch (e) {
      if (_disposed) return false;
      if (e.problem == Problem.offline) {
        // Answer may have been lost after the server saved the hold: check my_keys first.
        final recovered = await _recoverHold(start, person.id, svcId);
        if (recovered != null) {
          await keep.clearPendingHold();
          _syncClock(recovered.madeAt);
          if (previous != null && previous.id != recovered.id) {
            unawaited(repo.letGo(previous.id).catchError((_) {}));
          }
          _side = SideHeld(recovered);
          _away = (at: recovered.start, who: recovered.personId);
          _selectedDay = _clock?.day(recovered.start) ?? _selectedDay;
          _startTick();
          _working = false;
          _notify();
          return true;
        }
      } else {
        await keep.clearPendingHold();
      }
      _away = previousAway;
      _problem = e.problem;
      _working = false;
      unawaited(refreshBusy());
      _notify();
      return false;
    } catch (_) {
      if (_disposed) return false;
      await keep.clearPendingHold();
      _away = previousAway;
      _unexpectedError = true;
      _working = false;
      unawaited(refreshBusy());
      _notify();
      return false;
    }
  }

  Future<Booking?> _recoverHold(DateTime start, String personId, String serviceId) async {
    try {
      final rows = await repo.mine();
      _mine = rows;
      return rows
          .where(
            (b) =>
                b.status == Status.held &&
                b.personId == personId &&
                b.serviceId == serviceId &&
                b.start.isAtSameMomentAs(start) &&
                b.holdUntil != null &&
                b.holdUntil!.isAfter(shopNow),
          )
          .firstOrNull;
    } catch (_) {
      return null;
    }
  }

  Future<bool> confirm(String name, String phone) async {
    final current = _side;
    if (_working || current is! SideHeld) return false;
    final b = current.booking;
    _working = true;
    _problem = null;
    _unexpectedError = false;
    _notify();

    try {
      final booked = await repo.confirm(b.id, name, phone);
      if (_disposed) return false;
      final cleanName = name.trim();
      final cleanPhone = phone.trim();
      _savedName = cleanName;
      _savedPhone = cleanPhone;
      await keep.saveContact(cleanName, cleanPhone);
      _stopTick();
      _cordCut = true;
      _side = SideYours(booked);
      _working = false;
      unawaited(refreshBusy());
      unawaited(refreshMine());
      _notify();
      return true;
    } on Refused catch (e) {
      if (_disposed) return false;
      if (e.problem == Problem.offline) {
        // Answer may have been lost after the server booked it: read my_keys first.
        final recovered = await _recoverBooked(b.id);
        if (recovered != null) {
          _savedName = name.trim();
          _savedPhone = phone.trim();
          await keep.saveContact(_savedName, _savedPhone);
          _stopTick();
          _cordCut = true;
          _side = SideYours(recovered);
          _working = false;
          _notify();
          return true;
        }
      }
      if (e.problem == Problem.holdOver) {
        _stopTick();
        _away = null;
        _cordCut = false;
        _side = const SidePick();
      }
      _problem = e.problem;
      _working = false;
      unawaited(refreshBusy());
      _notify();
      return false;
    } catch (_) {
      if (_disposed) return false;
      _unexpectedError = true;
      _working = false;
      unawaited(refreshBusy());
      _notify();
      return false;
    }
  }

  Future<Booking?> _recoverBooked(String id) async {
    try {
      final rows = await repo.mine();
      _mine = rows;
      return rows.where((x) => x.id == id && x.status == Status.booked).firstOrNull;
    } catch (_) {
      return null;
    }
  }

  Future<void> putBack() async {
    final current = _side;
    if (_working || current is! SideHeld) return;
    _working = true;
    _problem = null;
    _unexpectedError = false;
    _notify();
    try {
      await repo.letGo(current.booking.id);
      if (_disposed) return;
      _stopTick();
      _away = null;
      _cordCut = false;
      _side = const SidePick();
      _working = false;
      unawaited(refreshBusy());
      unawaited(refreshMine());
      _notify();
    } on Refused catch (e) {
      if (_disposed) return;
      _problem = e.problem;
      _working = false;
      _notify();
    } catch (_) {
      if (_disposed) return;
      _unexpectedError = true;
      _working = false;
      _notify();
    }
  }

  Future<void> demoSomeoneElse() async {
    final d = demo;
    if (d == null || _working) return;
    _problem = null;
    _unexpectedError = false;
    try {
      await d.someoneElse();
      await refreshBusy();
    } catch (_) {
      _unexpectedError = true;
      _notify();
    }
  }

  Future<void> demoReset() async {
    final d = demo;
    if (d == null || _working) return;
    _stopTick();
    _side = const SidePick();
    _away = null;
    _cordCut = false;
    _problem = null;
    _unexpectedError = false;
    await keep.clearPendingHold();
    await d.reset();
    await refreshBusy();
    await refreshMine();
  }

  void onLifecycleChanged(AppLifecycleState state) {
    final visible = state == AppLifecycleState.resumed;
    repo.setVisible(visible && _tab == 0);
    if (!visible) return;
    final current = _side;
    if (current is SideHeld && heldSecondsLeft(current.booking) <= 0 && !_working) {
      _expireLocalHold();
      return;
    }
    unawaited(refreshBusy());
    unawaited(refreshMine(restoreHold: _side is SidePick));
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _stopTick();
    _unwatch?.call();
    super.dispose();
  }
}

final _rng = Random.secure();
String _uuidV4() {
  final bytes = List<int>.generate(16, (_) => _rng.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  String hex(int start, int end) =>
      bytes.sublist(start, end).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-${hex(10, 16)}';
}
