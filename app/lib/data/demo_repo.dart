import 'dart:async';
import 'dart:convert';

import 'clock.dart';
import 'demo.dart';
import 'repo.dart';
import 'rules.dart';
import 'types.dart';

const _min = Duration(minutes: 1);
const _nameLimit = 80;
const _phoneLimit = 40;
const _heldLimit = 3;
const _upcomingLimit = 5;

// Matches the 4 daily plans in src/data/demo.ts.
const _plans = <List<(String, String, double, String)>>[
  [
    ('nadia', 'cut', 10, 'Laila Samir'),
    ('nadia', 'colour', 12, 'Reem Khalil'),
    ('nadia', 'fringe', 16.5, 'Mona Wagdy'),
    ('omar', 'fringe', 10.5, 'Karim Adly'),
    ('omar', 'cut', 11.5, 'Tarek Zaki'),
    ('omar', 'colour', 15.5, 'Youssef Amin'),
    ('salma', 'keratin', 12, 'Hana Mostafa'),
    ('salma', 'cut', 16, 'Farah Nabil'),
  ],
  [
    ('nadia', 'fringe', 10.5, 'Dina Fathy'),
    ('nadia', 'keratin', 11.5, 'Nour Ashraf'),
    ('nadia', 'cut', 16.5, 'Yara Sameh'),
    ('omar', 'cut', 10, 'Hady Morsi'),
    ('omar', 'fringe', 13.5, 'Ali Shawky'),
    ('omar', 'cut', 16, 'Seif Lotfy'),
    ('salma', 'cut', 13, 'Jana Hatem'),
    ('salma', 'colour', 15, 'Malak Refaat'),
  ],
  [
    ('nadia', 'colour', 10, 'Salwa Anis'),
    ('nadia', 'cut', 14, 'Amira Fouad'),
    ('omar', 'colour', 11, 'Ziad Kamel'),
    ('omar', 'cut', 14.5, 'Adam Ragab'),
    ('salma', 'fringe', 12.5, 'Rana Gaber'),
    ('salma', 'cut', 15.5, 'Hoda Selim'),
  ],
  [
    ('nadia', 'cut', 11, 'Passant Aly'),
    ('nadia', 'fringe', 15, 'Lina Sherif'),
    ('omar', 'cut', 12, 'Marwan Said'),
    ('salma', 'colour', 13.5, 'Engy Tawfik'),
  ],
];

const _strangers = ['Mariam Hassan', 'Tamer Nagy', 'Habiba Emad', 'Sherif Badr', 'Nadine Fikry', 'Omnia Galal'];

class _Book {
  _Book({
    required this.bookings,
    required this.mine,
    required this.asked,
    required this.n,
  });

  List<Booking> bookings;
  List<String> mine;
  Map<String, String> asked;
  int n;

  Map<String, dynamic> toJson() => {
    'bookings': [for (final b in bookings) b.toJson()],
    'mine': mine,
    'asked': asked,
    'n': n,
  };

  static _Book fromJson(Map<String, dynamic> j) => _Book(
    bookings: [for (final b in j['bookings'] as List) Booking.of(b as Map<String, dynamic>)],
    mine: (j['mine'] as List).cast<String>().toList(),
    asked: (j['asked'] as Map<String, dynamic>).map((k, v) => MapEntry(k, v as String)),
    n: j['n'] as int,
  );
}

/// The whole demo shop inside the phone, enforcing the same limits and refusals as Postgres.
class DemoRepo implements Repo, DemoControls {
  DemoRepo({
    DateTime Function()? now,
    this.loadJson,
    this.saveJson,
  }) : _now = now ?? (() => DateTime.now().toUtc()),
       _clock = Clock(demoPage.shop.timezone);

  final DateTime Function() _now;
  final Future<String?> Function()? loadJson;
  final Future<void> Function(String json)? saveJson;
  final Clock _clock;
  final _listeners = <void Function()>{};
  _Book? _book;
  bool _loaded = false;

  Future<_Book> _ensure() async {
    if (!_loaded) {
      _loaded = true;
      final raw = await loadJson?.call();
      if (raw != null && raw.isNotEmpty) {
        try {
          _book = _Book.fromJson(jsonDecode(raw) as Map<String, dynamic>);
        } catch (_) {
          _book = null;
        }
      }
    }
    final now = _now();
    final existing = _book;
    if (existing != null) {
      final hasActiveHold = existing.bookings.any(
        (b) => b.status == Status.held && b.holdUntil != null && b.holdUntil!.isAfter(now),
      );
      final hasFuture = existing.bookings.any((b) => b.start.isAfter(now));
      // Never re-seed silently while a key is held.
      if (hasActiveHold || hasFuture) return existing;
    }
    final fresh = _seed(now);
    _book = fresh;
    await _persist();
    return fresh;
  }

  _Book _seed(DateTime now) {
    final shop = demoPage.shop;
    final bookings = <Booking>[];
    var n = 1000;
    final today = _clock.day(now);
    var open = 0;
    for (var d = -5; d <= shop.daysAhead; d++) {
      final day = addDays(today, d);
      if (weekday(day) == 1) continue;
      final base = d > 4 ? 2 : 0;
      final span = d > 4 ? 2 : _plans.length;
      final plan = _plans[base + (open++ % span)];
      final limit = d > 8 ? 3 : plan.length;
      for (final (who, what, hour, name) in plan.take(limit)) {
        final person = demoPage.people.firstWhere((p) => p.id == who);
        final service = demoPage.services.firstWhere((s) => s.id == what);
        final start = _clock.instant(day, (hour * 60).round());
        if (start == null || person.hours[weekday(day)].isEmpty) continue;
        final end = start.add(_min * service.minutes);
        final missed = d < 0 && ((d + (hour * 2).round()) % 9 == 0);
        n++;
        final past = end.isBefore(now);
        final madeBase = start.isBefore(now) ? start : now;
        bookings.add(
          Booking(
            id: '$n',
            serviceId: what,
            personId: who,
            start: start,
            end: end,
            status: past ? (missed ? Status.missed : Status.came) : Status.booked,
            deposit: service.deposit == 0 ? Deposit.none : (missed ? Deposit.kept : Deposit.paid),
            price: service.price,
            depositAmount: service.deposit,
            handBackHours: shop.handBackHours,
            holdUntil: null,
            name: name,
            phone: '010 0555 ${1000 + (n * 373) % 9000}',
            lang: Lang.en,
            madeAt: madeBase.subtract(Duration(days: 1 + (n % 5))),
          ),
        );
      }
    }
    return _Book(bookings: bookings, mine: [], asked: {}, n: n);
  }

  void _expireHolds(_Book b, DateTime now) {
    b.bookings = [
      for (final x in b.bookings)
        if (x.status == Status.held && x.holdUntil != null && !x.holdUntil!.isAfter(now))
          Booking(
            id: x.id,
            serviceId: x.serviceId,
            personId: x.personId,
            start: x.start,
            end: x.end,
            status: Status.expired,
            deposit: x.deposit,
            price: x.price,
            depositAmount: x.depositAmount,
            handBackHours: x.handBackHours,
            holdUntil: null,
            name: x.name,
            phone: x.phone,
            lang: x.lang,
            madeAt: x.madeAt,
          )
        else
          x,
    ];
  }

  Future<void> _persist() async {
    final b = _book;
    final save = saveJson;
    if (b == null || save == null) return;
    await save(jsonEncode(b.toJson()));
  }

  void _tell() {
    for (final l in _listeners.toList()) {
      l();
    }
  }

  bool _holds(Booking x, DateTime now) =>
      x.status == Status.booked ||
      x.status == Status.blocked ||
      (x.status == Status.held && x.holdUntil != null && x.holdUntil!.isAfter(now));

  Booking _find(_Book b, String id) {
    for (final x in b.bookings) {
      if (x.id == id) return x;
    }
    throw const Refused(Problem.notAllowed);
  }

  Booking _take(_Book b, DateTime now, Ask ask, {String name = '', String phone = '', Status status = Status.held, Deposit? deposit, int? depositAmount, DateTime? holdUntil}) {
    final service = demoPage.services.where((s) => s.id == ask.serviceId).firstOrNull;
    final person = demoPage.people.where((p) => p.id == ask.personId).firstOrNull;
    if (service == null || person == null) throw const Refused(Problem.notAllowed);
    final busy = [
      for (final x in b.bookings)
        if (_holds(x, now)) Busy(x.personId, x.start, x.end),
    ];
    if (!fits(_clock, demoPage.shop, person, service, ask.start, busy, now)) {
      if (!ask.start.isAfter(now)) throw const Refused(Problem.tooSoon);
      if (fits(_clock, demoPage.shop, person, service, ask.start, const [], now)) {
        throw const Refused(Problem.taken);
      }
      throw const Refused(Problem.closed);
    }
    b.n++;
    final made = Booking(
      id: '${b.n}',
      serviceId: service.id,
      personId: person.id,
      start: ask.start,
      end: ask.start.add(_min * service.minutes),
      status: status,
      deposit: deposit ?? (service.deposit > 0 ? Deposit.due : Deposit.none),
      price: service.price,
      depositAmount: depositAmount ?? service.deposit,
      handBackHours: demoPage.shop.handBackHours,
      holdUntil: holdUntil ?? now.add(_min * demoPage.shop.holdMinutes),
      name: name,
      phone: phone,
      lang: ask.lang,
      madeAt: now,
    );
    b.bookings.add(made);
    return made;
  }

  @override
  Future<ShopPage?> shop() async {
    await _ensure();
    return demoPage;
  }

  @override
  Future<List<Busy>> busy(DateTime from, DateTime to) async {
    final b = await _ensure();
    final now = _now();
    _expireHolds(b, now);
    return [
      for (final x in b.bookings)
        if (_holds(x, now) && x.start.isBefore(to) && from.isBefore(x.end)) Busy(x.personId, x.start, x.end),
    ];
  }

  @override
  Future<Booking> hold(Ask ask) async {
    if (ask.requestId.trim().isEmpty) throw const Refused(Problem.notAllowed);
    final b = await _ensure();
    final now = _now();
    _expireHolds(b, now);

    // Same request ID replays the original row (even if expired).
    final beforeId = b.asked[ask.requestId];
    if (beforeId != null) {
      return _find(b, beforeId);
    }

    final heldMine = b.bookings.where((x) => x.status == Status.held && b.mine.contains(x.id)).length;
    if (heldMine >= _heldLimit) throw const Refused(Problem.tooMany);

    final upcomingMine = b.bookings
        .where((x) => (x.status == Status.held || x.status == Status.booked) && x.start.isAfter(now) && b.mine.contains(x.id))
        .length;
    if (upcomingMine >= _upcomingLimit) throw const Refused(Problem.tooMany);

    final made = _take(b, now, ask);
    b.mine.add(made.id);
    b.asked[ask.requestId] = made.id;
    await _persist();
    _tell();
    return made;
  }

  @override
  Future<Booking> confirm(String id, String name, String phone) async {
    final b = await _ensure();
    final now = _now();
    _expireHolds(b, now);
    if (!b.mine.contains(id)) throw const Refused(Problem.notAllowed);
    final x = _find(b, id);
    if (x.status == Status.booked) return x;
    if (x.status != Status.held) throw const Refused(Problem.holdOver);
    final cleanName = name.trim();
    if (cleanName.isEmpty) throw const Refused(Problem.noName);
    if (cleanName.length > _nameLimit) throw const Refused(Problem.notAllowed);
    final cleanPhone = phone.trim();
    if (cleanPhone.length > _phoneLimit) throw const Refused(Problem.notAllowed);

    final updated = Booking(
      id: x.id,
      serviceId: x.serviceId,
      personId: x.personId,
      start: x.start,
      end: x.end,
      status: Status.booked,
      deposit: x.depositAmount > 0 ? Deposit.paid : Deposit.none,
      price: x.price,
      depositAmount: x.depositAmount,
      handBackHours: x.handBackHours,
      holdUntil: null,
      name: cleanName,
      phone: cleanPhone,
      lang: x.lang,
      madeAt: x.madeAt,
    );
    b.bookings = [for (final row in b.bookings) row.id == x.id ? updated : row];
    await _persist();
    _tell();
    return updated;
  }

  @override
  Future<void> letGo(String id) async {
    final b = await _ensure();
    final now = _now();
    _expireHolds(b, now);
    if (!b.mine.contains(id)) throw const Refused(Problem.notAllowed);
    final x = _find(b, id);
    if (x.status == Status.held) {
      final updated = Booking(
        id: x.id,
        serviceId: x.serviceId,
        personId: x.personId,
        start: x.start,
        end: x.end,
        status: Status.expired,
        deposit: x.deposit,
        price: x.price,
        depositAmount: x.depositAmount,
        handBackHours: x.handBackHours,
        holdUntil: null,
        name: x.name,
        phone: x.phone,
        lang: x.lang,
        madeAt: x.madeAt,
      );
      b.bookings = [for (final row in b.bookings) row.id == x.id ? updated : row];
      await _persist();
      _tell();
    }
  }

  @override
  Future<Booking> handBack(String id) async {
    final b = await _ensure();
    final now = _now();
    _expireHolds(b, now);
    if (!b.mine.contains(id)) throw const Refused(Problem.notAllowed);
    final x = _find(b, id);
    if (x.status == Status.handedBack) return x;
    if (x.status != Status.booked || !x.start.isAfter(now)) throw const Refused(Problem.tooLate);
    final nextDeposit = x.deposit == Deposit.paid
        ? (inTime(x.start, x.handBackHours, now) ? Deposit.returned : Deposit.kept)
        : x.deposit;
    final updated = Booking(
      id: x.id,
      serviceId: x.serviceId,
      personId: x.personId,
      start: x.start,
      end: x.end,
      status: Status.handedBack,
      deposit: nextDeposit,
      price: x.price,
      depositAmount: x.depositAmount,
      handBackHours: x.handBackHours,
      holdUntil: null,
      name: x.name,
      phone: x.phone,
      lang: x.lang,
      madeAt: x.madeAt,
    );
    b.bookings = [for (final row in b.bookings) row.id == x.id ? updated : row];
    await _persist();
    _tell();
    return updated;
  }

  @override
  Future<List<Booking>> mine() async {
    final b = await _ensure();
    final now = _now();
    _expireHolds(b, now);
    final rows = [
      for (final x in b.bookings)
        if (b.mine.contains(x.id) && x.status != Status.expired) x,
    ]..sort((a, c) => a.start.compareTo(c.start));
    return rows;
  }

  @override
  Future<Booking?> someoneElse() async {
    final b = await _ensure();
    final now = _now();
    _expireHolds(b, now);
    final s = demoPage.services[1];
    final busyList = [
      for (final x in b.bookings)
        if (_holds(x, now)) Busy(x.personId, x.start, x.end),
    ];
    final from = _clock.day(now);
    for (var d = 0; d < 4; d++) {
      final open = <(Person, DateTime)>[];
      for (final p in demoPage.people) {
        for (var i = 0; i < 16; i++) {
          final at = _clock.instant(addDays(from, d), 600 + i * 30);
          if (at != null && fits(_clock, demoPage.shop, p, s, at, busyList, now)) {
            open.add((p, at));
          }
        }
      }
      if (open.length < 4) continue;
      final (p, at) = open[(b.n * 7) % open.length];
      final made = _take(
        b,
        now,
        Ask(serviceId: s.id, personId: p.id, start: at, lang: Lang.en, requestId: ''),
        name: _strangers[b.n % _strangers.length],
        phone: '010 0555 0142',
        status: Status.booked,
        deposit: s.deposit > 0 ? Deposit.paid : Deposit.none,
        holdUntil: null,
      );
      await _persist();
      _tell();
      return made;
    }
    return null;
  }

  @override
  Future<void> reset() async {
    _book = _seed(_now());
    _loaded = true;
    await _persist();
    _tell();
  }

  @override
  String get customer => 'demo';

  @override
  DateTime get serverNow => _now();

  @override
  void Function() watch(void Function() changed) {
    _listeners.add(changed);
    return () => _listeners.remove(changed);
  }

  @override
  void setVisible(bool visible) {}

  @override
  void dispose() => _listeners.clear();
}
