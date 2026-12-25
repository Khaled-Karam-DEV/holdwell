/// The words of src/data/types.ts, in Dart. contract/answers.json says whether they still fit the database.
library;

enum Lang { en, ar }

/// Anything a shop types can be in both languages.
class Words {
  const Words(this.en, this.ar);
  factory Words.of(Map<String, dynamic> j) => Words(j['en'] as String, j['ar'] as String);
  Map<String, dynamic> toJson() => {'en': en, 'ar': ar};
  final String en, ar;
  String operator [](Lang l) => l == Lang.ar ? ar : en;
}

class Shop {
  const Shop({
    required this.id,
    required this.slug,
    required this.name,
    required this.about,
    required this.timezone,
    required this.handBackHours,
    required this.step,
    required this.holdMinutes,
    required this.daysAhead,
  });
  factory Shop.of(Map<String, dynamic> j) => Shop(
    id: j['id'] as String,
    slug: j['slug'] as String,
    name: Words.of(j['name'] as Map<String, dynamic>),
    about: Words.of(j['about'] as Map<String, dynamic>),
    timezone: j['timezone'] as String,
    handBackHours: j['handBackHours'] as int,
    step: j['step'] as int,
    holdMinutes: j['holdMinutes'] as int,
    daysAhead: j['daysAhead'] as int,
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'slug': slug,
    'name': name.toJson(),
    'about': about.toJson(),
    'timezone': timezone,
    'handBackHours': handBackHours,
    'step': step,
    'holdMinutes': holdMinutes,
    'daysAhead': daysAhead,
  };
  final String id, slug, timezone;
  final Words name, about;

  /// Hours before the start when a key can still go back with its deposit.
  final int handBackHours;

  /// Minutes between two hooks.
  final int step;
  final int holdMinutes, daysAhead;
}

class Service {
  const Service({required this.id, required this.name, required this.minutes, required this.price, required this.deposit});
  factory Service.of(Map<String, dynamic> j) =>
      Service(id: j['id'] as String, name: Words.of(j['name'] as Map<String, dynamic>), minutes: j['minutes'] as int, price: j['price'] as int, deposit: j['deposit'] as int);
  Map<String, dynamic> toJson() => {'id': id, 'name': name.toJson(), 'minutes': minutes, 'price': price, 'deposit': deposit};
  final String id;
  final Words name;
  final int minutes;

  /// Money is whole piastres, never a fraction.
  final int price, deposit;
}

class Person {
  const Person({required this.id, required this.name, required this.tone, required this.services, required this.hours});
  factory Person.of(Map<String, dynamic> j) => Person(
    id: j['id'] as String,
    name: Words.of(j['name'] as Map<String, dynamic>),
    tone: j['tone'] as int,
    services: {...(j['services'] as List).cast<String>()},
    hours: [
      for (final day in j['hours'] as List) [for (final h in day as List) ((h as List)[0] as int, h[1] as int)],
    ],
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name.toJson(),
    'tone': tone,
    'services': [...services],
    'hours': [
      for (final day in hours) [for (final (from, to) in day) [from, to]],
    ],
  };
  final String id;
  final Words name;

  /// Which of the key colours is theirs.
  final int tone;
  final Set<String> services;

  /// Minutes from midnight, by weekday, Sunday first. Empty means a day off.
  final List<List<(int, int)>> hours;
}

/// Everything the wall is built from.
class ShopPage {
  const ShopPage({required this.shop, required this.services, required this.people});
  factory ShopPage.of(Map<String, dynamic> j) => ShopPage(
    shop: Shop.of(j['shop'] as Map<String, dynamic>),
    services: [for (final s in j['services'] as List) Service.of(s as Map<String, dynamic>)],
    people: [for (final p in j['people'] as List) Person.of(p as Map<String, dynamic>)],
  );
  Map<String, dynamic> toJson() => {
    'shop': shop.toJson(),
    'services': [for (final s in services) s.toJson()],
    'people': [for (final p in people) p.toJson()],
  };
  final Shop shop;
  final List<Service> services;
  final List<Person> people;
}

/// The value is the word the database uses.
enum Status {
  held('held'),
  booked('booked'),
  came('came'),
  missed('missed'),
  handedBack('handed_back'),
  cancelled('cancelled'),
  expired('expired'),
  blocked('blocked');

  const Status(this.code);
  final String code;
}

enum Deposit { none, due, paid, returned, kept }

/// An instant as Postgres writes it, with or without parts of a second. Always UTC in here.
DateTime instantOf(Object? v) => DateTime.parse(v as String).toUtc();

class Booking {
  const Booking({
    required this.id,
    required this.serviceId,
    required this.personId,
    required this.start,
    required this.end,
    required this.status,
    required this.deposit,
    required this.price,
    required this.depositAmount,
    required this.handBackHours,
    required this.holdUntil,
    required this.name,
    required this.phone,
    required this.lang,
    required this.madeAt,
  });

  /// A word this app doesn't know is an [ArgumentError], for the door to turn into "something went wrong".
  factory Booking.of(Map<String, dynamic> j) => Booking(
    id: j['id'] as String,
    serviceId: j['service_id'] as String?,
    personId: j['person_id'] as String,
    start: instantOf(j['starts_at']),
    end: instantOf(j['ends_at']),
    status: Status.values.firstWhere((s) => s.code == j['status'], orElse: () => throw ArgumentError.value(j['status'], 'status')),
    deposit: Deposit.values.byName(j['deposit_state'] as String),
    price: j['price'] as int,
    depositAmount: j['deposit_amount'] as int,
    handBackHours: j['hand_back_hours'] as int,
    holdUntil: j['hold_until'] == null ? null : instantOf(j['hold_until']),
    name: j['name'] as String,
    phone: j['phone'] as String,
    lang: Lang.values.byName(j['lang'] as String),
    madeAt: instantOf(j['made_at']),
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'service_id': serviceId,
    'person_id': personId,
    'starts_at': start.toUtc().toIso8601String(),
    'ends_at': end.toUtc().toIso8601String(),
    'status': status.code,
    'deposit_state': deposit.name,
    'price': price,
    'deposit_amount': depositAmount,
    'hand_back_hours': handBackHours,
    'hold_until': holdUntil?.toUtc().toIso8601String(),
    'name': name,
    'phone': phone,
    'lang': lang.name,
    'made_at': madeAt.toUtc().toIso8601String(),
  };

  final String id;
  final String? serviceId;
  final String personId;
  final DateTime start, end;
  final Status status;
  final Deposit deposit;

  /// Copied when the key was taken, so a later price change can't rewrite it.
  final int price, depositAmount, handBackHours;
  final DateTime? holdUntil;
  final String name, phone;
  final Lang lang;
  final DateTime madeAt;
}

/// What a stranger may know about a taken time: only that it's taken.
class Busy {
  const Busy(this.personId, this.start, this.end);
  factory Busy.of(Map<String, dynamic> j) => Busy(j['person_id'] as String, instantOf(j['starts_at']), instantOf(j['ends_at']));
  final String personId;
  final DateTime start, end;
}

/// What the app sends when it pulls a key off the wall.
class Ask {
  const Ask({
    required this.serviceId,
    required this.personId,
    required this.start,
    required this.lang,
    required this.requestId,
  });
  final String serviceId;
  final String personId;
  final DateTime start;
  final Lang lang;
  final String requestId;
}

/// A known refusal from the database (or offline). Unknown failures stay plain exceptions.
class Refused implements Exception {
  const Refused(this.problem, {this.sent = true});
  final Problem problem;

  /// False only when the question surely never left the phone, so nothing can have changed.
  final bool sent;

  @override
  String toString() => 'Refused(${problem.code})';
}

/// Why the database said no. [offline] is the only one the app says by itself.
enum Problem {
  taken('taken'),
  tooSoon('too_soon'),
  closed('closed'),
  holdOver('hold_over'),
  tooLate('too_late'),
  tooMany('too_many'),
  noName('no_name'),
  notAllowed('not_allowed'),
  changed('changed'),
  badAmount('bad_amount'),
  offline('offline');

  const Problem(this.code);
  final String code;

  /// Null when it isn't a refusal but a bug or a bad setup. That is never shown as "no connection".
  static Problem? of(String message, {String? code, int? status}) {
    for (final p in values) {
      if (p.code == message) return p;
    }
    if (status == 0 || (status ?? 0) >= 500) return offline;
    // No right to run the function, or a session that is no longer good.
    if (code == '42501' || status == 401 || status == 403) return notAllowed;
    return null;
  }
}
