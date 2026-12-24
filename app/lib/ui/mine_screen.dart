import 'package:flutter/material.dart';

import '../data/clock.dart';
import '../data/rules.dart';
import '../data/store.dart';
import '../data/types.dart';
import 'fob.dart';
import 'look.dart';
import 'words.dart';

/// Phase 1 list of the customer's keys from the database/demo.
/// Offline reading, hanging back and reminders arrive in Phase 2.
class MineScreen extends StatelessWidget {
  const MineScreen({super.key, required this.store});
  final WallStore store;

  @override
  Widget build(BuildContext context) {
    final say = Say.of(store.lang);
    final text = Theme.of(context).textTheme;
    final page = store.page;
    final clock = store.clock;

    if (page == null || clock == null) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Text(store.unexpectedError ? say.somethingWrong : say.loading, style: text.bodyLarge),
      );
    }

    final format = Format(store.lang, clock);
    final now = store.shopNow;
    final all = (store.mine ?? const <Booking>[]).where((b) => b.status != Status.held).toList();
    bool isLive(Booking b) => b.status == Status.booked && b.start.isAfter(now);
    all.sort((a, b) {
      final byLive = (isLive(b) ? 1 : 0) - (isLive(a) ? 1 : 0);
      return byLive != 0 ? byLive : a.start.compareTo(b.start);
    });

    return RefreshIndicator(
      color: ink,
      backgroundColor: paper,
      onRefresh: store.refreshMine,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        children: [
          Semantics(header: true, child: Text(say.myKeys, style: text.headlineLarge)),
          const SizedBox(height: 16),
          if (all.isEmpty) ...[
            const SizedBox(height: 24),
            Text(say.noMine, style: text.titleMedium),
            const SizedBox(height: 6),
            Text(say.noMinePhone, style: text.bodyLarge),
          ] else
            for (final b in all) ...[
              _KeyRow(
                booking: b,
                live: isLive(b),
                page: page,
                clock: clock,
                lang: store.lang,
                say: say,
                format: format,
                now: now,
              ),
              const Divider(color: rail, height: 24),
            ],
        ],
      ),
    );
  }
}

class _KeyRow extends StatelessWidget {
  const _KeyRow({
    required this.booking,
    required this.live,
    required this.page,
    required this.clock,
    required this.lang,
    required this.say,
    required this.format,
    required this.now,
  });

  final Booking booking;
  final bool live;
  final ShopPage page;
  final Clock clock;
  final Lang lang;
  final Say say;
  final Format format;
  final DateTime now;

  String _stateText() {
    if (booking.status == Status.handedBack) {
      final extra = booking.deposit == Deposit.returned
          ? ', ${say.depositBack(format.money(booking.depositAmount))}'
          : booking.deposit == Deposit.kept
              ? ', ${say.depositKept(format.money(booking.depositAmount))}'
              : '';
      return '${say.handedBack}$extra';
    }
    if (booking.status == Status.cancelled) {
      final extra = booking.deposit == Deposit.returned
          ? ', ${say.depositBack(format.money(booking.depositAmount))}'
          : '';
      return '${say.byShop}$extra';
    }
    return say.past;
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final person = page.people.where((p) => p.id == booking.personId).firstOrNull;
    final service = page.services.where((s) => s.id == booking.serviceId).firstOrNull;
    final tone = person?.tone ?? 0;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: live ? 52 : 28,
          child: Center(
            child: live
                ? KeyFob(tone: tone, width: 46, label: stamp(clock.minute(booking.start)))
                : Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: PersonLozenge(tone: tone, hollow: true),
                  ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${format.day(booking.start)}, ${format.time(booking.start)}', style: text.titleMedium),
              Text(
                '${service?.name[lang] ?? ''}${person != null ? ', ${person.name[lang]}' : ''}',
                style: text.bodyMedium?.copyWith(color: soft),
              ),
              const SizedBox(height: 2),
              Text(
                live
                    ? (booking.depositAmount == 0
                          ? say.untilNone
                          : inTime(booking.start, booking.handBackHours, now)
                              ? say.untilWhen(format.when(lastCall(booking.start, booking.handBackHours)))
                              : say.untilPast)
                    : _stateText(),
                style: text.bodySmall?.copyWith(color: leaf),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
