import 'package:flutter_test/flutter_test.dart';
import 'package:holdwell/data/clock.dart';
import 'package:holdwell/data/demo.dart';
import 'package:holdwell/data/demo_repo.dart';
import 'package:holdwell/data/rules.dart';
import 'package:holdwell/data/types.dart';

void main() {
  final cairo = Clock(demoPage.shop.timezone);
  final noon = DateTime.utc(2027, 1, 12, 9, 19);

  Ask ask(DateTime start, String req, {String serviceId = 'cut', String personId = 'nadia', Lang lang = Lang.en}) =>
      Ask(serviceId: serviceId, personId: personId, start: start, lang: lang, requestId: req);

  DateTime slot(int addDay, int minute) => cairo.instant(addDays(cairo.day(noon), addDay), minute)!;

  test('hold, confirm, replay, letGo, handBack follow database rules', () async {
    var now = noon;
    final repo = DemoRepo(now: () => now);
    final at = slot(1, 15 * 60); // Wed 13 Jan 3:00 PM

    final held = await repo.hold(ask(at, 'req-1'));
    expect(held.status, Status.held);
    expect(held.deposit, Deposit.due);
    expect(held.price, 65000);
    expect(held.depositAmount, 15000);
    expect(held.holdUntil!.difference(held.madeAt), const Duration(minutes: 10));

    // Same requestId replays the same row.
    final replay = await repo.hold(ask(at, 'req-1'));
    expect(replay.id, held.id);

    // Different customer/requestId for same slot gets `taken`.
    await expectLater(repo.hold(ask(at, 'req-2')), throwsA(isA<Refused>().having((e) => e.problem, 'problem', Problem.taken)));

    // Blank name gets `no_name`.
    await expectLater(repo.confirm(held.id, '   ', ''), throwsA(isA<Refused>().having((e) => e.problem, 'problem', Problem.noName)));

    // Confirm books it and marks deposit paid.
    final booked = await repo.confirm(held.id, 'Mona Adel', '010 0555 0101');
    expect(booked.status, Status.booked);
    expect(booked.deposit, Deposit.paid);
    expect(booked.holdUntil, isNull);

    // Confirm is idempotent.
    final bookedAgain = await repo.confirm(held.id, 'Other', '');
    expect(bookedAgain.name, 'Mona Adel');

    // Hand back before deadline returns deposit.
    final back = await repo.handBack(held.id);
    expect(back.status, Status.handedBack);
    expect(back.deposit, Deposit.returned);
  });

  test('enforces closed, too_soon, hold_over, too_many and expired replay', () async {
    var now = noon;
    final repo = DemoRepo(now: () => now);

    // Past time -> too_soon.
    await expectLater(
      repo.hold(ask(slot(0, 10 * 60), 'past-1')),
      throwsA(isA<Refused>().having((e) => e.problem, 'problem', Problem.tooSoon)),
    );

    // Closed day (Monday 18 Jan 2027) -> closed.
    await expectLater(
      repo.hold(ask(slot(6, 12 * 60), 'closed-1')),
      throwsA(isA<Refused>().having((e) => e.problem, 'problem', Problem.closed)),
    );

    // Hold expires after 10 minutes; replay returns expired row; confirm gets hold_over.
    final initialBusy = await repo.busy(now, now.add(const Duration(days: 10)));
    final fringe = demoPage.services.first;
    final nadia = demoPage.people.first;
    final freeSlots = <DateTime>[];
    for (var d = 2; d <= 5 && freeSlots.length < 5; d++) {
      for (var m = 10 * 60; m < 18 * 60 && freeSlots.length < 5; m += 30) {
        final candidate = slot(d, m);
        if (fits(cairo, demoPage.shop, nadia, fringe, candidate, initialBusy, now)) {
          freeSlots.add(candidate);
        }
      }
    }
    final at1 = freeSlots[0];
    final h1 = await repo.hold(ask(at1, 'exp-1', serviceId: 'fringe'));
    now = now.add(const Duration(minutes: 11));
    final replayed = await repo.hold(ask(at1, 'exp-1', serviceId: 'fringe'));
    expect(replayed.status, Status.expired);
    await expectLater(
      repo.confirm(h1.id, 'Mona', ''),
      throwsA(isA<Refused>().having((e) => e.problem, 'problem', Problem.holdOver)),
    );

    // At most 3 active holds at once: pick free slots from the actual wall.
    await repo.hold(ask(freeSlots[1], 'lim-1', serviceId: 'fringe'));
    await repo.hold(ask(freeSlots[2], 'lim-2', serviceId: 'fringe'));
    await repo.hold(ask(freeSlots[3], 'lim-3', serviceId: 'fringe'));
    await expectLater(
      repo.hold(ask(freeSlots[4], 'lim-4', serviceId: 'fringe')),
      throwsA(isA<Refused>().having((e) => e.problem, 'problem', Problem.tooMany)),
    );

    // Unknown ID returns not_allowed.
    await expectLater(
      repo.confirm('99999', 'Mona', ''),
      throwsA(isA<Refused>().having((e) => e.problem, 'problem', Problem.notAllowed)),
    );
  });

  test('never re-seeds silently while a key is held', () async {
    var now = noon;
    String? saved;
    final repo = DemoRepo(now: () => now, loadJson: () async => saved, saveJson: (j) async => saved = j);
    final busyList = await repo.busy(now, now.add(const Duration(days: 15)));
    final fringe = demoPage.services.first;
    final nadia = demoPage.people.first;
    DateTime? free;
    for (var m = 10 * 60; m < 18 * 60; m += 30) {
      final candidate = slot(14, m);
      if (fits(cairo, demoPage.shop, nadia, fringe, candidate, busyList, now)) {
        free = candidate;
        break;
      }
    }
    final held = await repo.hold(ask(free!, 'keep-1', serviceId: 'fringe'));
    // Advance clock to just before hold expiry (past seeded future bookings wouldn't drop the hold).
    now = held.holdUntil!.subtract(const Duration(seconds: 5));
    final repo2 = DemoRepo(now: () => now, loadJson: () async => saved, saveJson: (j) async => saved = j);
    final mine = await repo2.mine();
    expect(mine.map((b) => b.id), contains(held.id));
  });
}
