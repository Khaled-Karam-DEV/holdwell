import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../data/clock.dart';
import '../data/rules.dart';
import '../data/store.dart';
import '../data/types.dart';
import '../keep/reminders.dart';
import 'buttons.dart';
import 'fob.dart';
import 'look.dart';
import 'motion.dart';
import 'words.dart';

/// Confirmation sheet: the cord snaps and the key tag turns over to show the customer's name.
class YoursSheet extends StatefulWidget {
  const YoursSheet({
    super.key,
    required this.store,
    required this.reminders,
    required this.booking,
    required this.slotKey,
  });

  final WallStore store;
  final Reminders reminders;
  final Booking booking;
  final GlobalKey slotKey;

  @override
  State<YoursSheet> createState() => _YoursSheetState();
}

class _YoursSheetState extends State<YoursSheet> with SingleTickerProviderStateMixin {
  late final AnimationController _flip;
  late final bool _question;

  @override
  void initState() {
    super.initState();
    _question = widget.reminders.shouldAsk;
    // Showing it once is the asking: leaving without an answer is an answer too.
    if (_question) scheduleMicrotask(widget.reminders.markAsked);
    _flip = AnimationController(vsync: this, value: 0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (reducedMotion(context)) {
        _flip.value = 1;
      } else {
        Future<void>.delayed(const Duration(milliseconds: 220), () {
          if (mounted) {
            _flip.animateWith(SpringSimulation(flipSpring, 0, 1, 0));
          }
        });
      }
    });
  }

  @override
  void dispose() {
    _flip.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final b = widget.booking;
    final page = store.page!;
    final clock = store.clock!;
    final say = Say.of(store.lang);
    final format = Format(store.lang, clock);
    final text = Theme.of(context).textTheme;
    final person = page.people.firstWhere((p) => p.id == b.personId);
    final timeLabel = stamp(clock.minute(b.start));
    final ruleText = b.depositAmount == 0
        ? say.untilNone
        : inTime(b.start, b.handBackHours, store.shopNow)
            ? say.untilWhen(format.until(lastCall(b.start, b.handBackHours), now: store.shopNow))
            : say.untilPast;

    return Material(
      color: paper,
      elevation: 6,
      shadowColor: ink.withValues(alpha: 0.14),
      borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: SizedBox(
                key: widget.slotKey,
                width: 112,
                height: 112 * (keySize.height / keySize.width),
                child: AnimatedBuilder(
                  animation: _flip,
                  builder: (context, _) {
                    final angle = _flip.value.clamp(0.0, 1.25) * math.pi;
                    final showBack = angle > math.pi / 2;
                    return Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.identity()
                        ..setEntry(3, 2, 0.0014)
                        ..rotateY(angle),
                      child: showBack
                          ? Transform(
                              alignment: Alignment.center,
                              transform: Matrix4.rotationY(math.pi),
                              child: KeyFob(
                                tone: person.tone,
                                width: 112,
                                keyed: true,
                                back: true,
                                backLines: [
                                  page.shop.name[store.lang],
                                  b.name,
                                  '${format.shortWeekday(clock.day(b.start))} ${clock.day(b.start).day}${format.comma}$timeLabel',
                                ],
                              ),
                            )
                          : KeyFob(tone: person.tone, width: 112, label: timeLabel, keyed: true),
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: 16),
            Semantics(
              header: true,
              liveRegion: true,
              child: Text(
                say.yours(timeLabel),
                textAlign: TextAlign.center,
                style: text.headlineSmall,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              say.seeYou(format.day(b.start), person.name[store.lang]),
              textAlign: TextAlign.center,
              style: text.titleMedium,
            ),
            if (b.depositAmount > 0) ...[
              const SizedBox(height: 2),
              Text(
                say.paid(format.money(b.depositAmount)),
                textAlign: TextAlign.center,
                style: text.bodySmall?.copyWith(fontFeatures: tabular),
              ),
            ],
            const SizedBox(height: 12),
            Text(ruleText, textAlign: TextAlign.center, style: text.bodySmall),
            const SizedBox(height: 20),
            if (_question) _RemindQuestion(reminders: widget.reminders, say: say),
            FilledButton(
              onPressed: store.dismissSide,
              style: inkFilled,
              child: Text(say.takeAnother),
            ),
          ],
        ),
      ),
    );
  }
}

/// Asked once, with the reason first. The phone's own question comes only after a yes here.
class _RemindQuestion extends StatefulWidget {
  const _RemindQuestion({required this.reminders, required this.say});
  final Reminders reminders;
  final Say say;

  @override
  State<_RemindQuestion> createState() => _RemindQuestionState();
}

class _RemindQuestionState extends State<_RemindQuestion> {
  bool _asking = false;
  bool? _answer;

  Future<void> _ask() async {
    setState(() => _asking = true);
    final yes = await widget.reminders.ask();
    if (!mounted) return;
    setState(() {
      _asking = false;
      _answer = yes;
    });
  }

  @override
  Widget build(BuildContext context) {
    final say = widget.say, answer = _answer;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        children: [
          const Divider(color: line, height: 1),
          const SizedBox(height: 16),
          Semantics(
            liveRegion: answer != null,
            child: Text(
              answer == null ? say.remindWhy : (answer ? say.remindOn : say.remindOff),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
          if (answer == null) InkTextButton(label: say.remindMe, onTap: _asking ? null : _ask),
        ],
      ),
    );
  }
}
