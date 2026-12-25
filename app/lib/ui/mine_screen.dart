import 'dart:async';

import 'package:flutter/material.dart';

import '../data/clock.dart';
import '../data/rules.dart';
import '../data/store.dart';
import '../data/types.dart';
import '../keep/reminders.dart';
import 'buttons.dart';
import 'fob.dart';
import 'look.dart';
import 'words.dart';

/// The customer's keys: the next visit large, the later ones, then what is over.
/// It opens on the saved copy, and says when the shop last answered.
class MineScreen extends StatefulWidget {
  const MineScreen({super.key, required this.store, required this.reminders});
  final WallStore store;
  final Reminders reminders;

  @override
  State<MineScreen> createState() => _MineScreenState();
}

class _MineScreenState extends State<MineScreen> {
  /// The key whose question is open.
  String? _sure;
  Timer? _turn;

  @override
  void dispose() {
    _turn?.cancel();
    super.dispose();
  }

  /// What a key says changes at its deadline and at its start, also while nobody touches the screen.
  void _waitForTurn(Iterable<Booking> live, DateTime now) {
    _turn?.cancel();
    final turns = [
      for (final b in live) ...[lastCall(b.start, b.handBackHours), b.start],
    ].where((t) => !t.isBefore(now)).toList()..sort();
    if (turns.isEmpty) return;
    _turn = Timer(turns.first.difference(now) + const Duration(milliseconds: 50), () {
      if (mounted) setState(() {});
    });
  }

  String _checked(Format format, DateTime at, DateTime now) =>
      // A weekday alone is clear for six days.
      now.difference(at) < const Duration(days: 6) ? format.when(at) : '${format.day(at)}${format.comma}${format.time(at)}';

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final say = Say.of(store.lang);
    final text = Theme.of(context).textTheme;
    final page = store.keysPage, clock = store.keysClock;
    final mine = store.mine;
    final now = store.shopNow;
    final checkedAt = store.checkedAt;
    final error = store.mineError;
    final trouble = switch (error) {
      null => null,
      Refused(problem: Problem.offline) => say.noConnection,
      Refused(:final problem) => say.problems[problem],
      _ => say.somethingWrong,
    };

    final hand = store.hand;
    final all = [...?mine, ...store.lostKeys].where((b) => b.status != Status.held);
    bool live(Booking b) => b.status == Status.booked && b.start.isAfter(now);
    // A key just hung back keeps its place, so what happened to the deposit is read where the finger was.
    final ahead = [for (final b in all) if (live(b) || b.id == hand?.id) b]..sort((a, b) => a.start.compareTo(b.start));
    final over = [for (final b in all) if (!ahead.contains(b)) b]..sort((a, b) => b.start.compareTo(a.start));
    final lost = {for (final b in store.lostKeys) b.id};
    final next = ahead.where(live).firstOrNull;
    _waitForTurn(ahead.where(live), now);

    Widget row(Booking b, Format format, ShopPage page) => _KeyRow(
      key: ValueKey(b.id),
      booking: b,
      size: identical(b, next) ? _Size.next : (ahead.contains(b) ? _Size.later : _Size.over),
      live: live(b),
      lost: lost.contains(b.id),
      page: page,
      format: format,
      say: say,
      now: now,
      hand: hand?.id == b.id ? hand : null,
      waits: hand?.open ?? false,
      sure: _sure == b.id,
      onSure: (open) => setState(() => _sure = open ? b.id : null),
      onHandBack: () => store.handBack(b.id),
    );

    return RefreshIndicator(
      color: ink,
      backgroundColor: paper,
      onRefresh: store.tryAgain,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        children: [
          Semantics(header: true, child: Text(say.myKeys, style: text.headlineLarge)),
          if (checkedAt != null && clock != null) ...[
            const SizedBox(height: 4),
            Text(
              say.lastChecked(_checked(Format(store.lang, clock), checkedAt, now)),
              style: text.bodySmall?.copyWith(color: leaf, fontFeatures: tabular),
            ),
          ],
          if (trouble != null) ...[
            const SizedBox(height: 8),
            Semantics(liveRegion: true, child: Text(trouble, style: text.bodyMedium)),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: InkTextButton(label: say.again, onTap: store.tryAgain),
            ),
          ],
          const SizedBox(height: 16),
          if (mine == null && trouble == null)
            Text(say.loading, style: text.bodyLarge)
          else if (all.isEmpty && (trouble == null || checkedAt != null)) ...[
            const SizedBox(height: 24),
            Text(say.noMine, style: text.titleMedium),
            const SizedBox(height: 6),
            Text(say.noMinePhone, style: text.bodyLarge),
          ] else if (page != null && clock != null)
            for (final b in [...ahead, ...over]) ...[
              row(b, Format(store.lang, clock), page),
              const Divider(color: rail, height: 24),
            ],
          ListenableBuilder(
            listenable: widget.reminders,
            builder: (context, _) => widget.reminders.exist
                ? _RemindersPart(reminders: widget.reminders, say: say, sample: store.demo != null && next != null)
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

enum _Size {
  next(84),
  later(46),
  over(14);

  const _Size(this.fob);
  final double fob;
}

class _KeyRow extends StatelessWidget {
  const _KeyRow({
    super.key,
    required this.booking,
    required this.size,
    required this.live,
    required this.lost,
    required this.page,
    required this.format,
    required this.say,
    required this.now,
    required this.hand,
    required this.waits,
    required this.sure,
    required this.onSure,
    required this.onHandBack,
  });

  final Booking booking;
  final _Size size;

  /// Still to come, so it can go back. [lost] means the shop can't be asked about it any more.
  final bool live, lost;
  final ShopPage page;
  final Format format;
  final Say say;
  final DateTime now;
  final HandBack? hand;

  /// One key is being hung back, this one or another.
  final bool waits;
  final bool sure;
  final ValueChanged<bool> onSure;
  final VoidCallback onHandBack;

  String get _money => format.money(booking.depositAmount);
  bool get _comesBack => inTime(booking.start, booking.handBackHours, now);

  String get _rule {
    if (lost) return say.cantCheck;
    if (booking.depositAmount == 0) return say.untilNone;
    return _comesBack ? say.untilWhen(format.until(lastCall(booking.start, booking.handBackHours), now: now)) : say.untilPast;
  }

  /// Said before the tap, from this key's own rule.
  String get _promise => booking.depositAmount == 0 ? say.sureNone : (_comesBack ? say.sure(_money) : say.sureLate(_money));

  /// What the database wrote. Never worked out here.
  String get _state {
    final what = switch (booking.status) {
      Status.handedBack => say.handedBack,
      Status.cancelled => say.byShop,
      _ => null,
    };
    if (what == null) return say.past;
    return switch (booking.deposit) {
      Deposit.returned => '$what${format.comma}${say.depositBack(_money)}',
      Deposit.kept => '$what${format.comma}${say.depositKept(_money)}',
      _ => what,
    };
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final lang = format.lang;
    final person = page.people.where((p) => p.id == booking.personId).firstOrNull;
    final service = page.services.where((s) => s.id == booking.serviceId).firstOrNull;
    final tone = person?.tone ?? 0;
    final big = size == _Size.next;
    final busy = hand?.busy ?? false;
    final note = hand == null || busy || hand!.done
        ? null
        : say.note(checking: hand!.checking, unknown: hand!.unknown, problem: hand!.problem);

    final fob = size == _Size.over
        ? Padding(
            padding: const EdgeInsets.only(top: 4),
            child: PersonLozenge(tone: tone, hollow: true, size: size.fob),
          )
        : KeyFob(tone: tone, width: size.fob, label: stamp(format.clock.minute(booking.start)));

    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${format.day(booking.start)}${format.comma}${format.time(booking.start)}',
          style: big ? text.headlineSmall : (size == _Size.over ? text.bodyMedium : text.titleMedium),
        ),
        Text(
          [service?.name[lang], person?.name[lang]].nonNulls.join(format.comma),
          style: (size == _Size.over ? text.bodySmall : text.bodyMedium)?.copyWith(color: soft),
        ),
        if (!live || !sure) ...[
          const SizedBox(height: 2),
          Semantics(
            liveRegion: hand?.done ?? false,
            child: Text(
              live ? _rule : _state,
              style: hand?.done ?? false
                  ? text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)
                  : text.bodySmall?.copyWith(color: leaf),
            ),
          ),
        ],
        if (note != null) ...[
          const SizedBox(height: 6),
          Semantics(
            liveRegion: true,
            child: Text(note, style: text.bodyMedium?.copyWith(color: bad, fontWeight: FontWeight.w500)),
          ),
        ],
        if (live && !lost)
          if (!sure)
            InkTextButton(label: say.hangBack, onTap: waits ? null : () => onSure(true))
          else ...[
            const SizedBox(height: 8),
            Semantics(
              liveRegion: true,
              child: Text(_promise, style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
            ),
            const SizedBox(height: 8),
            FilledButton(onPressed: waits ? null : onHandBack, style: inkFilled, child: Text(say.hangBack, textAlign: TextAlign.center)),
            InkTextButton(label: say.keepIt, onTap: busy ? null : () => onSure(false)),
          ],
      ],
    );

    // Large text needs the whole width beside a large key.
    if (big && MediaQuery.textScalerOf(context).scale(1) > 1.3) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [fob, const SizedBox(height: 12), words],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: size.fob + 6, child: Center(child: fob)),
        const SizedBox(width: 14),
        Expanded(child: words),
      ],
    );
  }
}

/// The switch, and why nothing comes when nothing can.
class _RemindersPart extends StatefulWidget {
  const _RemindersPart({required this.reminders, required this.say, required this.sample});
  final Reminders reminders;
  final Say say;

  /// The demo can show one now.
  final bool sample;

  @override
  State<_RemindersPart> createState() => _RemindersPartState();
}

class _RemindersPartState extends State<_RemindersPart> {
  Timer? _soon;

  @override
  void dispose() {
    _soon?.cancel();
    super.dispose();
  }

  Future<void> _showSample() async {
    final comes = await widget.reminders.showSample();
    if (!mounted || !comes) return;
    _soon?.cancel();
    setState(() {
      _soon = Timer(const Duration(seconds: 8), () => setState(() => _soon = null));
    });
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.reminders, say = widget.say;
    final text = Theme.of(context).textTheme;
    final refused = r.wanted && !r.allowed && r.choiceAsked;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 8),
        MergeSemantics(
          child: Row(
            children: [
              Expanded(child: Text(say.remindTitle, style: text.titleMedium)),
              Switch(
                value: r.on,
                activeThumbColor: paper,
                activeTrackColor: ink,
                inactiveThumbColor: leaf,
                inactiveTrackColor: wall,
                onChanged: (on) => r.turn(on: on),
              ),
            ],
          ),
        ),
        Text(
          r.broken ? say.remindBroken : (refused ? say.remindOff : say.remindWhy),
          style: text.bodySmall?.copyWith(color: leaf),
        ),
        if (refused && !r.broken) InkTextButton(label: say.phoneSettings, onTap: r.openSettings),
        if (widget.sample && r.wanted && !r.broken) ...[
          InkTextButton(label: say.remindNow, onTap: _soon == null ? _showSample : null),
          if (_soon != null) Semantics(liveRegion: true, child: Text(say.remindSoon, style: text.bodySmall?.copyWith(color: leaf))),
        ],
      ],
    );
  }
}
