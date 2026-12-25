import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/store.dart';
import '../data/types.dart';
import '../ui/words.dart';
import 'notices.dart';
import 'prefs.dart';
import 'reminder_rule.dart';

/// Keeps the reminders in the phone equal to my keys. It follows the store and never the other way
/// round: when reminders fail, booking goes on.
class Reminders extends ChangeNotifier {
  Reminders({required this.store, required this.keep, this.notices});

  final WallStore store;
  final KeepStore keep;

  /// Null where reminders don't exist at all, as in most tests.
  final Notices? notices;

  /// The demo's own reminder. The rule's numbers start at 100.
  static const _sampleId = 1;

  RemindChoice _choice = const RemindChoice();
  bool _ready = false, _allowed = false, _broken = false, _disposed = false;
  bool _running = false, _again = false;
  String? _sampleKey;
  List<Booking>? _seenMine;
  Lang? _seenLang;

  bool get exist => notices != null && _ready;
  bool get broken => _broken;
  bool get allowed => _allowed;
  bool get wanted => _choice.on;
  bool get choiceAsked => _choice.asked;
  bool get on => _choice.on && _allowed && !_broken;

  /// Once in the life of the app, after the first key.
  bool get shouldAsk => exist && !_broken && _choice.on && !_allowed && !_choice.asked;

  Future<void> start() async {
    final n = notices;
    if (n == null) return;
    _choice = await keep.readRemind();
    final opened = await _try(() => n.start(store.openMine)) ?? false;
    if (_disposed) return;
    _ready = true;
    if (opened) store.openMine();
    await check();
    if (_disposed) return;
    store.addListener(_look);
    _look();
  }

  /// Permission can change in the phone's settings while the app is away.
  Future<void> check() async {
    final n = notices;
    if (n == null || !_ready) return;
    final allowed = await _try(n.allowed);
    if (_disposed) return;
    if (allowed != null) _allowed = allowed;
    notifyListeners();
  }

  Future<void> markAsked() => _choose(RemindChoice(on: _choice.on, asked: true));

  /// Asks the phone. True when reminders can come.
  Future<bool> ask() async {
    final n = notices;
    if (n == null) return false;
    await markAsked();
    final yes = await _try(n.ask) ?? false;
    if (_disposed) return yes;
    _allowed = yes;
    notifyListeners();
    return yes;
  }

  Future<void> turn({required bool on}) async {
    await _choose(RemindChoice(on: on, asked: _choice.asked));
    _remake();
    if (on && !_allowed) await ask();
  }

  Future<void> openSettings() async => _try(() async => notices?.openSettings());

  /// The demo's button: the next key's own reminder, in five seconds. False when nothing will come.
  Future<bool> showSample() async {
    final n = notices, clock = store.keysClock, page = store.keysPage;
    final now = store.shopNow;
    final next = ([...?store.mine]..sort((a, b) => a.start.compareTo(b.start)))
        .where((b) => b.status == Status.booked && b.start.isAfter(now))
        .firstOrNull;
    if (n == null || clock == null || page == null || next == null) return false;
    if (!_allowed && !await ask()) return false;
    _sampleKey = next.id;
    final put = await _try(() async {
      await n.put(
        _sampleId,
        store.onPhone(store.shopNow.add(const Duration(seconds: 5))),
        title: page.shop.name[store.lang],
        body: reminderText(next, Due(now, visit: true), clock: clock, lang: store.lang),
        channel: Say.of(store.lang).remindTitle,
      );
      return true;
    });
    return put ?? false;
  }

  Future<void> _choose(RemindChoice next) async {
    _choice = next;
    if (!_disposed) notifyListeners();
    try {
      await keep.saveRemind(next);
    } catch (_) {
      // A full phone: the choice holds until the app closes.
    }
  }

  /// Every good answer brings a new list, so the same list means nothing to do.
  void _look() {
    if (identical(store.mine, _seenMine) && store.lang == _seenLang) return;
    _seenMine = store.mine;
    _seenLang = store.lang;
    _remake();
  }

  /// One run at a time. A wish that comes during a run waits, and only the newest one counts.
  void _remake() {
    _again = true;
    if (_running || !_ready) return;
    unawaited(_run());
  }

  Future<void> _run() async {
    _running = true;
    while (_again && !_disposed) {
      _again = false;
      if (await _try(_make) ?? false) _setBroken(false);
    }
    _running = false;
  }

  /// True when the phone took everything.
  Future<bool> _make() async {
    final n = notices, mine = store.mine, page = store.keysPage, clock = store.keysClock;
    if (n == null) return false;
    // Off is off, whatever is known about the keys.
    if (!_choice.on) {
      await _removeAllBut(const {}, n);
      return true;
    }
    // Not knowing the keys is no reason to take their reminders away.
    if (mine == null || page == null || clock == null) return false;
    final now = store.shopNow, lang = store.lang;
    final all = remindersOf([...mine, ...store.lostKeys], shop: page.shop, clock: clock, lang: lang, now: now);

    // New ones first: if the app is closed in the middle, there is one too many and never none.
    // The phone refuses a moment that passes while this runs.
    final soon = now.add(const Duration(seconds: 5));
    for (final r in all.where((r) => r.at.isAfter(soon)).take(mostReminders)) {
      await n.put(r.id, store.onPhone(r.at), title: r.title, body: r.body, channel: Say.of(lang).remindTitle);
    }
    // One whose moment passed may still be on its way or on the screen. It stays while its key is good.
    await _removeAllBut({
      for (final r in all) r.id,
      if (mine.any((b) => b.id == _sampleKey && b.status == Status.booked && b.start.isAfter(now))) _sampleId,
    }, n);
    return true;
  }

  /// Those that wait and those on the screen.
  Future<void> _removeAllBut(Set<int> good, Notices n) async {
    for (final id in {...await n.waiting(), ...await n.shown()}) {
      if (!good.contains(id)) await n.remove(id);
    }
  }

  /// The phone's own part can fail in ways that have nothing to do with keys.
  Future<T?> _try<T>(Future<T> Function() act) async {
    try {
      return await act();
    } catch (_) {
      _setBroken(true);
      return null;
    }
  }

  void _setBroken(bool now) {
    if (_broken == now || _disposed) return;
    _broken = now;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    store.removeListener(_look);
    super.dispose();
  }
}
