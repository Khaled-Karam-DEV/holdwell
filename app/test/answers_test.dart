import 'package:flutter_test/flutter_test.dart';
import 'package:holdwell/data/types.dart';

import 'contract.dart';

void main() {
  final file = contract('answers');
  final answers = file['answers'] as Map<String, dynamic>;
  Booking booking(String k) => Booking.of(answers[k] as Map<String, dynamic>);

  test('the shop page', () {
    final p = ShopPage.of(answers['shop_page'] as Map<String, dynamic>);
    expect([p.shop.slug, p.shop.name.ar, p.shop.timezone, p.shop.daysAhead], ['naseem', 'نسيم', 'Africa/Cairo', 14]);
    expect([p.services.length, p.services[1].price, p.services[1].deposit], [4, 65000, 15000]);
    expect(
      [p.people.length, p.people[1].hours[0], p.people[1].hours[2], p.people[1].services.length],
      [
        3,
        isEmpty,
        [(600, 1080)],
        3,
      ],
    );
    expect(answers['shop_page, no such shop'], isNull);
  });

  test('a key from being held to being hung back', () {
    final held = booking('hold_time');
    expect([held.status, held.deposit, held.price, held.depositAmount, held.handBackHours], [Status.held, Deposit.due, 65000, 15000, 24]);
    expect([held.start, held.end], [DateTime.utc(2027, 1, 13, 8), DateTime.utc(2027, 1, 13, 9)]);
    expect(held.holdUntil!.difference(held.madeAt), const Duration(minutes: 10));
    expect(held.madeAt.microsecond, 456, reason: 'parts of a second are read too');

    final mine = booking('confirm_key');
    expect([mine.id, mine.status, mine.deposit, mine.holdUntil, mine.name, mine.phone], [held.id, Status.booked, Deposit.paid, null, 'Mona Adel', '010 0555 0101']);
    final free = booking('confirm_key, no deposit');
    expect([free.deposit, free.lang, free.name], [Deposit.none, Lang.ar, 'منى']);
    expect(booking('hand_back, in time').deposit, Deposit.returned);
    expect(booking('hand_back, too late for the deposit').deposit, Deposit.kept);
    expect(booking('hold_time, the same request after it was let go').status, Status.expired);
  });

  test('lists', () {
    expect([for (final b in answers['my_keys'] as List) Booking.of(b as Map<String, dynamic>).status], [Status.booked, Status.booked]);
    expect(answers['my_keys, none'], isEmpty);
    final busy = [for (final b in answers['busy_times'] as List) Busy.of(b as Map<String, dynamic>)];
    expect(busy.first.end.difference(busy.first.start), const Duration(hours: 1));
  });

  test('the app knows every word the database uses, and no others', () {
    expect([for (final s in Status.values) s.code], file['statuses']);
    expect([for (final d in Deposit.values) d.name], file['deposits']);
    final odd = {...answers['hold_time'] as Map<String, dynamic>, 'status': 'melted'};
    expect(() => Booking.of(odd), throwsArgumentError);
  });

  test('every refusal has a name in the app', () {
    for (final r in (file['refused'] as List).cast<Map<String, dynamic>>()) {
      final p = Problem.of(r['message'] as String, code: r['code'] as String, status: 400);
      expect(p, isNotNull, reason: '$r');
      if (r['code'] == '42501') expect(p, Problem.notAllowed);
    }
  });

  test('no connection is only said when there was none', () {
    expect(Problem.of('Failed host lookup', status: 0), Problem.offline);
    expect(Problem.of('upstream', status: 503), Problem.offline);
    expect(Problem.of('JWT expired', status: 401), Problem.notAllowed);
    expect(Problem.of('column "x" does not exist', code: '42703', status: 400), isNull);
  });

  test('the database is asked with the arguments the app is written for', () {
    final f = file['functions'] as Map<String, dynamic>;
    List<String> names(String fn) => [for (final a in ((f[fn] as Map)['takes'] as String).split(', ')) a.split(' ').first];
    expect(
      {for (final k in f.keys) k: names(k)},
      {
        'shop_page': ['p_slug'],
        'busy_times': ['p_slug', 'p_from', 'p_to'],
        'hold_time': ['p_slug', 'p_service', 'p_person', 'p_start', 'p_lang', 'p_request_id'],
        'confirm_key': ['p_id', 'p_name', 'p_phone'],
        'let_go': ['p_id'],
        'hand_back': ['p_id'],
        'my_keys': ['p_slug'],
      },
    );
    expect(file['limits'], {'heldAtOnce': 3, 'toCome': 5, 'name': 80, 'phone': 40});
  });
}
