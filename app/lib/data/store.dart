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

/// A question without an answer may still be on its way to the shop. For this long, "still the same"
/// is not a no.
const _mayStillArrive = Duration(minutes: 1);
const _askAgain = Duration(seconds: 10);

/// How hanging one key back is going. Shown beside that key.
class HandBack {
  const HandBack(this.id, {this.busy = false, this.checking = false, this.done = false, this.problem, this.unknown = false, this.lostAt});
  final String id;

  /// Sent, and no answer yet.
  final bool busy;

  /// The answer was lost, so my keys has to say what happened. [problem] is what to say if nothing did.
  final bool checking;
  final bool done;
  final Problem? problem;
  final bool unknown;

  /// When the answer was given up, on the phone's clock.
  final DateTime? lostAt;

  /// Nothing else can be hung back until this one is known.
  bool get open => busy || checking;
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

  /// Keys of a sign-in this phone lost. They stay, but the shop can't be asked about them.
  List<Booking> _lost = const [];
  String? _customer;
  DateTime? _checkedAt;
  ShopPage? _savedPage;
  Clock? _savedClock;
  HandBack? _hand;
  bool? _toldVisible;
  bool _savedRead = false;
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

  /// Why the last background read of the wall or of my keys failed. A good read clears it.
  Object? _busyError;
  Object? _mineError;

  /// A hold or a payment was sent and nobody knows yet if it arrived. [_whyChecking] is what to
  /// say if it turns out it didn't: a [Problem], or null for something unknown.
  bool _checking = false;
  Problem? _whyChecking;

  /// When that answer was given up, on the phone's clock.
  DateTime? _lostAt;

  /// The hold that got no answer. It can still turn up in my keys.
  PendingHold? _lostHold;

  /// The key in hand was sent to be confirmed, so it may be booked when its time runs out.
  bool _confirmSent = false;

  /// Bring back the newest live hold with the next good read of my keys.
  bool _restoreDue = false;
  bool _visible = true;
  int _busySeq = 0;
  int _mineSeq = 0;
  Timer? _tickTimer, _askTimer;
  void Function()? _unwatch;

  Lang get lang => _lang;
  ShopPage? get page => _page;
  Clock? get clock => _clock;
  List<Busy>? get busy => _busy;

  /// Null until a saved copy or a good answer was read.
  List<Booking>? get mine => _mine;
  List<Booking> get lostKeys => _lost;

  /// When the shop last answered about my keys, on its own clock.
  DateTime? get checkedAt => _checkedAt;
  Object? get mineError => _mineError;
  HandBack? get hand => _hand;

  /// The page to read my keys with. Only the wall insists on a fresh one.
  ShopPage? get keysPage => _page ?? _savedPage;
  Clock? get keysClock => _clock ?? _savedClock;
  String? get serviceId => _serviceId;
  String? get personId => _personId;
  DateTime? get selectedDay => _selectedDay;
  int get tab => _tab;
  Side get side => _side;
  Problem? get problem => _problem ?? _refusal(_busyError) ?? _refusal(_mineError);
  bool get unexpectedError => _unexpectedError || _isUnknown(_busyError) || _isUnknown(_mineError);

  /// True while the app doesn't know if the last hold or payment arrived.
  bool get checking => _checking;
  bool get loadingWall => _loadingWall;
  bool get noShop => _noShop;
  bool get wallOffline => _wallOffline;
  bool get working => _working;
  String get savedName => _savedName;
  String get savedPhone => _savedPhone;
  ({DateTime at, String who})? get away => _away;
  bool get cordCut => _cordCut;
  DemoControls? get demo => repo is DemoControls ? repo as DemoControls : null;

  static Problem? _refusal(Object? e) => e is Refused && e.problem != Problem.offline ? e.problem : null;
  static bool _isUnknown(Object? e) => e != null && e is! Refused;

  /// The shop's clock: the phone's, moved by its difference from the server's last answer.
  DateTime get shopNow => _now().add(_clockOffset);

  /// What the phone's own clock will show at that moment. Alarms go by it.
  DateTime onPhone(DateTime at) => at.subtract(_clockOffset);

  int get upcomingCount {
    final now = shopNow;
    return [...?_mine, ..._lost].where((b) => b.status == Status.booked && b.start.isAfter(now)).length;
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

    final saved = await keep.readKeys();
    if (_disposed) return;
    _savedRead = true;
    if (saved != null) {
      _mine = saved.keys;
      _lost = saved.lost;
      _customer = saved.customer;
      _checkedAt = saved.checkedAt;
      _savedPage = saved.page;
      _savedClock = Clock(saved.page.shop.timezone);
      _notify();
    }

    _unwatch = repo.watch(() {
      if (_page == null) unawaited(load(quiet: true));
      unawaited(refreshBusy());
      unawaited(refreshMine());
    });
    _tellVisible();
    await load();
  }

  /// [quiet] is a try nobody asked for: the screen only changes if it works.
  Future<void> load({bool quiet = false}) async {
    if (_loadingWall && quiet) return;
    if (!quiet) {
      _loadingWall = true;
      _wallOffline = false;
      _noShop = false;
      _clearNotes();
      _notify();
    }

    try {
      final page = await repo.shop();
      if (_disposed) return;
      _loadingWall = _wallOffline = _noShop = false;
      if (quiet) _clearNotes();
      if (page == null) {
        _page = null;
        _noShop = true;
        _notify();
        return;
      }
      _usePage(page);
      _notify();

      await Future.wait([refreshBusy(), refreshMine(restoreHold: true)]);
    } catch (e) {
      if (_disposed || quiet) return;
      _loadingWall = false;
      // The keys may still answer, and else My keys knows why not.
      unawaited(refreshMine(restoreHold: true));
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

  void _usePage(ShopPage page) {
    _syncClock();
    final before = _savedPage;
    if (before != null && before.shop.id != page.shop.id) {
      // Saved by this app for another shop, such as the demo.
      _mine = null;
      _lost = const [];
      _customer = _checkedAt = null;
      _save(keep.clearKeys());
    }
    _page = _savedPage = page;
    _clock = _savedClock = Clock(page.shop.timezone);
    if (page.services.isNotEmpty && !page.services.any((s) => s.id == _serviceId)) {
      _serviceId = (page.services.length > 1 ? page.services[1] : page.services.first).id;
    }
  }

  /// Prices, people and hours can change while the app is open. A failure keeps the page we have.
  Future<void> refreshPage() async {
    try {
      final page = await repo.shop();
      // An open sheet keeps the page it was opened with.
      if (_disposed || page == null || _side is! SidePick || _working) return;
      _usePage(page);
      _notify();
    } catch (_) {}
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
      _syncClock();
      _busy = rows;
      _busyError = null;
      _wallOffline = false;
      _notify();
    } catch (e) {
      if (_disposed || seq != _busySeq) return;
      _busyError = e;
      if (e is Refused && e.problem == Problem.offline) _wallOffline = true;
      _notify();
    }
  }

  Future<void> refreshMine({bool restoreHold = false}) async {
    // An answer that came before the saved copy would be replaced by it. [start] reads right after.
    if (_disposed || !_savedRead) return;
    if (restoreHold) _restoreDue = true;
    final seq = ++_mineSeq;
    final who = repo.customer;
    try {
      final rows = await repo.mine();
      if (_disposed || seq != _mineSeq) return;
      _useMine(rows, who);
    } catch (e) {
      if (_disposed || seq != _mineSeq) return;
      _mineError = e;
    }
    _tellVisible();
    _notify();
  }

  /// The only place where an answer replaces my keys. An error never comes here.
  void _useMine(List<Booking> rows, String? who) {
    _syncClock();
    if (who != _customer && _customer != null) {
      // Nobody, or somebody new: this says nothing about the keys from before.
      _lost = [..._lost, ...?_mine?.where((b) => b.status != Status.held)];
      _mine = const [];
    }
    if (who == null) {
      _mine ??= const [];
    } else {
      _customer = who;
      _mine = rows;
      _lost = [
        for (final b in _lost)
          if (!rows.any((r) => r.id == b.id)) b,
      ];
      _checkedAt = shopNow;
      _saveKeys();
    }
    _mineError = null;
    _settleHand(rows);
    if (!_working) _settle(rows);
  }

  void _saveKeys() {
    final page = _savedPage, who = _customer, at = _checkedAt;
    if (page == null || who == null || at == null) return;
    final keys = [...?_mine?.where((b) => b.status != Status.held)];
    _save(keep.saveKeys(SavedKeys(page: page, keys: keys, lost: _lost, customer: who, checkedAt: at)));
  }

  /// What my keys says about a key whose hanging back got no answer.
  void _settleHand(List<Booking> rows) {
    final hand = _hand;
    if (hand == null || hand.busy || hand.done) return;
    final row = rows.where((b) => b.id == hand.id).firstOrNull;
    final tryAgain = hand.unknown || hand.problem == Problem.offline;
    if (row?.status == Status.handedBack || (row != null && row.status != Status.booked && tryAgain)) {
      // What became of it is the answer: hung back after all, or cancelled by the shop meanwhile.
      _hand = HandBack(hand.id, done: true);
    } else if (hand.checking) {
      if (row != null && _onItsWay(hand.lostAt)) return;
      _hand = row == null ? null : HandBack(hand.id, problem: hand.problem, unknown: hand.unknown);
    }
  }

  /// Below zero the phone's clock was set back, and waiting for it could take hours.
  bool _onItsWay(DateTime? lostAt) {
    if (lostAt == null) return false;
    final since = _now().difference(lostAt);
    return !since.isNegative && since < _mayStillArrive;
  }

  /// Hangs a paid or promised key back. The database decides about the deposit, and its answer is what
  /// the list shows.
  Future<void> handBack(String id) async {
    if (_hand?.open ?? false) return;
    _hand = HandBack(id, busy: true);
    _notify();
    try {
      final after = await repo.handBack(id);
      if (_disposed) return;
      _syncClock();
      // A read that began before this answer may still know the old key.
      _mineSeq++;
      _mine = [for (final b in _mine ?? const <Booking>[]) b.id == id ? after : b];
      _hand = HandBack(id, done: true);
      _saveKeys();
    } catch (e) {
      if (_disposed) return;
      final problem = e is Refused ? e.problem : null;
      final surelyNot = _saidNo(e) || _neverSent(e);
      _hand = HandBack(id, checking: !surelyNot, problem: problem, unknown: problem == null, lostAt: _now());
      if (!surelyNot) _keepAsking();
      _tellVisible();
      _notify();
      // It may have been saved, or the shop said no because the key has changed.
      await refreshMine();
    }
    _tellVisible();
    _notify();
  }

  /// The regular check is too slow for somebody who waits. It goes on alone when the shop stays silent.
  void _keepAsking() {
    _askTimer?.cancel();
    var left = _mayStillArrive.inSeconds ~/ _askAgain.inSeconds;
    _askTimer = Timer.periodic(_askAgain, (t) {
      if (!(_checking || (_hand?.checking ?? false)) || left-- == 0) return t.cancel();
      if (_visible) unawaited(refreshMine());
    });
  }

  /// What my keys says about a key to bring back, or about an answer that never came.
  void _settle(List<Booking> rows) {
    final wasChecking = _checking;
    final restore = _restoreDue;
    _checking = false;
    // Without the shop page there is no sheet to show a held key on.
    if (_page != null) _restoreDue = false;

    final side = _side;
    if (side is SideHeld) {
      final booked = rows.where((b) => b.id == side.booking.id && b.status == Status.booked).firstOrNull;
      if (booked != null) return _showYours(booked);
      if (_confirmSent && heldSecondsLeft(side.booking) <= 0) return _expireLocalHold();
    } else if (side is SidePick) {
      final lost = _lostHold;
      final live = [
        for (final b in rows)
          if (_page != null && b.status == Status.held && _isLive(b) && (restore || (lost != null && lost.isFor(b.serviceId, b.personId, b.start)))) b,
      ]..sort((a, b) => b.madeAt.compareTo(a.madeAt));
      if (live.isNotEmpty) {
        _clearNotes();
        return _showHeld(live.first);
      }
    }
    if (wasChecking) {
      if (_onItsWay(_lostAt)) {
        _checking = true;
        return;
      }
      _problem = _whyChecking;
      _unexpectedError = _whyChecking == null;
    }
  }

  bool _isLive(Booking b) => b.holdUntil != null && b.holdUntil!.isAfter(shopNow);

  /// The answer of a hold or a payment was lost, so ask my keys, for as long as it may still arrive.
  /// Without an answer there either, the next good read settles it.
  Future<void> _findOut(Object error) async {
    _checking = true;
    _whyChecking = error is Refused ? error.problem : null;
    if (_lostAt == null || !_neverSent(error)) _lostAt = _now();
    _keepAsking();
    _tellVisible();
    _notify();
    final seq = ++_mineSeq;
    final who = repo.customer;
    List<Booking>? rows;
    try {
      rows = await repo.mine();
    } catch (_) {}
    if (_disposed) return;
    _working = false;
    if (rows != null) {
      // A newer read may have started, but this one also began after the lost answer.
      if (seq == _mineSeq) {
        _useMine(rows, who);
      } else {
        _settle(rows);
      }
    }
    unawaited(refreshBusy());
    _tellVisible();
    _notify();
  }

  /// The database said no, so nothing was saved. After any other error it may have been.
  static bool _saidNo(Object e) => e is Refused && e.problem != Problem.offline;
  static bool _neverSent(Object e) => e is Refused && !e.sent;

  void _showHeld(Booking b) {
    final before = _side;
    // One key in hand: the new one is taken first, then the old one goes.
    if (before is SideHeld && before.booking.id != b.id) {
      unawaited(repo.letGo(before.booking.id).catchError((_) {}));
    }
    _forgetPending();
    _confirmSent = false;
    _serviceId = b.serviceId ?? _serviceId;
    _selectedDay = _clock?.day(b.start) ?? _selectedDay;
    _side = SideHeld(b);
    _away = (at: b.start, who: b.personId);
    _cordCut = false;
    if (_tab != 0) {
      _tab = 0;
      _tellVisible();
    }
    _startTick();
  }

  void _showYours(Booking b) {
    _clearNotes();
    _confirmSent = false;
    _savedName = b.name;
    _savedPhone = b.phone;
    _save(keep.saveContact(b.name, b.phone));
    _stopTick();
    _cordCut = true;
    _side = SideYours(b);
  }

  /// Back to the wall with nothing in hand.
  void _showWall() {
    _confirmSent = false;
    _checking = false;
    _stopTick();
    _side = const SidePick();
    _away = null;
    _cordCut = false;
  }

  void _forgetPending() {
    _lostHold = null;
    _save(keep.clearPendingHold());
  }

  /// Nothing waits for these, and a full phone must not stop a booking.
  void _save(Future<void> saving) => unawaited(saving.catchError((_) {}));

  void _clearNotes() {
    _problem = null;
    _unexpectedError = false;
    _busyError = null;
    _mineError = null;
  }

  /// The regular check runs for the wall, and on My keys only while something is still open.
  void _tellVisible() {
    final open = _mineError != null || _page == null || _checking || (_hand?.checking ?? false);
    final visible = _visible && (_tab == 0 || open);
    if (visible == _toldVisible) return;
    _toldVisible = visible;
    repo.setVisible(visible);
  }

  /// The server's clock comes in whole seconds and a little late, so a small difference is no news.
  void _syncClock() {
    final server = repo.serverNow;
    if (server == null) return;
    final offset = server.difference(_now());
    if ((offset - _clockOffset).abs() < const Duration(seconds: 2)) return;
    _clockOffset = offset;
    _save(keep.saveClockOffsetMs(offset.inMilliseconds));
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
        _timeIsUp();
      } else {
        _notify();
      }
    });
  }

  void _stopTick() {
    _tickTimer?.cancel();
    _tickTimer = null;
  }

  /// A payment without an answer may have arrived, so my keys has the last word about that key.
  void _timeIsUp() {
    if (!_confirmSent) return _expireLocalHold();
    _stopTick();
    _checking = true;
    _whyChecking = Problem.holdOver;
    unawaited(refreshMine());
    _notify();
  }

  void _expireLocalHold() {
    _showWall();
    _problem = Problem.holdOver;
    unawaited(refreshBusy());
    // If only the phone's clock jumped, the key is still held and comes back.
    unawaited(refreshMine(restoreHold: true));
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
    _clearNotes();
    _notify();
  }

  void setPerson(String? id) {
    if (_personId == id) return;
    _personId = id;
    _clearNotes();
    _notify();
  }

  void setDay(DateTime day) {
    _selectedDay = day;
    _clearNotes();
    _notify();
  }

  void setTab(int index) {
    if (_tab == index) return;
    _tab = index;
    if (!(_hand?.open ?? false)) _hand = null;
    _tellVisible();
    if (index == 0) unawaited(refreshBusy());
    if (index == 1 || _checking) unawaited(refreshMine());
    _notify();
  }

  /// A tap on a reminder. A key in hand stays on top: its time is running.
  void openMine() {
    if (_side is SideYours) dismissSide();
    if (_tab == 1) unawaited(refreshMine());
    setTab(1);
  }

  void dismissSide() {
    if (_side is SideHeld) return;
    _showWall();
    _clearNotes();
    _notify();
  }

  /// The button under "No connection".
  Future<void> tryAgain() => _page == null ? load() : Future.wait([refreshBusy(), refreshMine()]);

  Future<void> clearSavedContact() async {
    _savedName = '';
    _savedPhone = '';
    await keep.clearContact();
    _notify();
  }

  /// Pulls or taps a key. The request ID is saved before it is sent, so asking again can't take two.
  Future<bool> take(DateTime start, Person person) async {
    final svcId = _serviceId;
    if (_working || svcId == null) return false;
    _working = true;
    _checking = false;
    _clearNotes();
    final previousAway = _away;
    _away = (at: start, who: person.id);
    _cordCut = false;
    _notify();

    PendingHold? sent;
    var again = false;
    try {
      // Reuse the saved request ID only if retrying the exact same slot.
      final saved = await keep.readPendingHold();
      again = saved != null && saved.isFor(svcId, person.id, start);
      final pending = PendingHold(
        requestId: again ? saved.requestId : _uuidV4(),
        serviceId: svcId,
        personId: person.id,
        start: start,
        lang: _lang,
      );
      await keep.savePendingHold(pending);
      sent = pending;
      final held = await repo.hold(
        Ask(serviceId: svcId, personId: person.id, start: start, lang: _lang, requestId: pending.requestId),
      );
      if (_disposed) return false;
      _working = false;
      _syncClock();
      // An old request ID answers with its old row, which may have moved on since.
      if (held.status == Status.booked) {
        _showYours(held);
        _notify();
        return true;
      }
      if (held.status != Status.held || !_isLive(held)) {
        _forgetPending();
        _away = previousAway;
        _problem = Problem.holdOver;
        unawaited(refreshBusy());
        _notify();
        return false;
      }
      _showHeld(held);
      _notify();
      return true;
    } catch (e) {
      if (_disposed) return false;
      _away = previousAway;
      // The try before this one may have arrived, also when this one never left.
      if (sent != null && !_saidNo(e) && (again || !_neverSent(e))) {
        _lostHold = sent;
        await _findOut(e);
        final side = _side;
        return side is SideHeld && sent.isFor(side.booking.serviceId, side.booking.personId, side.booking.start);
      }
      _working = false;
      if (sent != null) _forgetPending();
      _problem = e is Refused ? e.problem : null;
      _unexpectedError = e is! Refused;
      unawaited(refreshBusy());
      _notify();
      return false;
    }
  }

  Future<bool> confirm(String name, String phone) async {
    final current = _side;
    if (_working || current is! SideHeld) return false;
    _working = true;
    _checking = false;
    _clearNotes();
    _notify();

    try {
      final booked = await repo.confirm(current.booking.id, name, phone);
      if (_disposed) return false;
      _working = false;
      _syncClock();
      _showYours(booked);
      _notify();
      return true;
    } catch (e) {
      if (_disposed) return false;
      if (!_saidNo(e) && (_confirmSent || !_neverSent(e))) {
        _confirmSent = true;
        await _findOut(e);
        return _side is SideYours;
      }
      _working = false;
      final problem = (e as Refused).problem;
      if (problem == Problem.holdOver) _showWall();
      _problem = problem;
      unawaited(refreshBusy());
      _notify();
      return false;
    }
  }

  Future<void> putBack() async {
    final current = _side;
    if (_working || current is! SideHeld) return;
    _working = true;
    _clearNotes();
    _notify();
    try {
      await repo.letGo(current.booking.id);
      // The database keeps a paid key, so after a payment without an answer my keys knows which it was.
      final booked = _confirmSent
          ? (await repo.mine()).where((b) => b.id == current.booking.id && b.status == Status.booked).firstOrNull
          : null;
      if (_disposed) return;
      booked == null ? _showWall() : _showYours(booked);
      _checking = false;
    } catch (e) {
      if (_disposed) return;
      _whyChecking = e is Refused ? e.problem : null;
      _checking = _confirmSent && !_saidNo(e);
      _problem = _checking ? null : _whyChecking;
      _unexpectedError = !_checking && _whyChecking == null;
    }
    _working = false;
    _notify();
  }

  Future<void> demoSomeoneElse() async {
    final d = demo;
    if (d == null || _working) return;
    _clearNotes();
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
    _showWall();
    _forgetPending();
    _clearNotes();
    await d.reset();
    await refreshBusy();
    await refreshMine();
  }

  void onLifecycleChanged(AppLifecycleState state) {
    _visible = state == AppLifecycleState.resumed;
    _tellVisible();
    if (!_visible || _loadingWall) return;
    if (_page == null) {
      unawaited(load());
      return;
    }
    final current = _side;
    if (current is SideHeld && heldSecondsLeft(current.booking) <= 0 && !_working) {
      _timeIsUp();
      return;
    }
    unawaited(refreshPage());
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
    _askTimer?.cancel();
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
