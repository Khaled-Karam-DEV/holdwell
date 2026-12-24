import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/clock.dart';
import '../data/rules.dart';
import '../data/store.dart';
import '../data/types.dart';
import 'fob.dart';
import 'look.dart';
import 'motion.dart';
import 'words.dart';

/// Paper sheet that rises over the wall while a key is held, keeping its hook and cord visible above.
class HeldSheet extends StatefulWidget {
  const HeldSheet({
    super.key,
    required this.store,
    required this.booking,
    required this.slotKey,
    required this.hideSlotFob,
  });

  final WallStore store;
  final Booking booking;
  final GlobalKey slotKey;
  final bool hideSlotFob;

  @override
  State<HeldSheet> createState() => _HeldSheetState();
}

class _HeldSheetState extends State<HeldSheet> {
  late final TextEditingController _name;
  late final TextEditingController _phone;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.store.savedName);
    _phone = TextEditingController(text: widget.store.savedPhone);
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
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
    final service = page.services.where((s) => s.id == b.serviceId).firstOrNull;
    final left = store.heldSecondsLeft(b);
    final timerText = '${left ~/ 60}:${'${left % 60}'.padLeft(2, '0')}';
    final errorText = say.note(checking: store.checking, unknown: store.unexpectedError, problem: store.problem);
    final minutes = b.end.difference(b.start).inMinutes;
    final ruleText = b.depositAmount == 0
        ? say.untilNone
        : inTime(b.start, b.handBackHours, store.shopNow)
            ? say.untilWhen(format.when(lastCall(b.start, b.handBackHours)))
            : say.untilPast;

    return Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      label: say.heldFor,
      child: Material(
        color: paper,
        elevation: 6,
        shadowColor: ink.withValues(alpha: 0.14),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: SizedBox(
                  key: widget.slotKey,
                  width: 82,
                  height: 82 * (keySize.height / keySize.width),
                  child: Visibility(
                    visible: !widget.hideSlotFob,
                    maintainSize: true,
                    maintainAnimation: true,
                    maintainState: true,
                    child: KeyFob(
                      tone: person.tone,
                      width: 82,
                      label: stamp(clock.minute(b.start)),
                      keyed: true,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Semantics(
                header: true,
                liveRegion: false,
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  children: [
                    Text(say.heldFor, style: text.headlineSmall),
                    Text(
                      timerText,
                      textDirection: TextDirection.ltr,
                      style: text.headlineSmall?.copyWith(fontFeatures: tabular, color: leaf),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Text(
                b.depositAmount > 0 ? say.tied : say.tiedFree,
                textAlign: TextAlign.center,
                style: text.bodySmall,
              ),
              const SizedBox(height: 16),
              Text(
                '${format.day(b.start)}, ${format.time(b.start)}',
                style: text.titleMedium,
              ),
              Text(
                '${service?.name[store.lang] ?? ''}, ${format.length(minutes)}. ${person.name[store.lang]}, ${page.shop.name[store.lang]}',
                style: text.bodyMedium?.copyWith(color: soft),
              ),
              const SizedBox(height: 16),
              _Ends(
                children: [
                  Text(say.yourName, style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w500)),
                  if (_name.text.isNotEmpty || _phone.text.isNotEmpty)
                    TextButton(
                      onPressed: () async {
                        _name.clear();
                        _phone.clear();
                        await store.clearSavedContact();
                        if (mounted) setState(() {});
                      },
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        foregroundColor: soft,
                        textStyle: const TextStyle(fontFamily: 'Rubik', fontSize: 13, letterSpacing: 0),
                      ),
                      child: Text(say.clear),
                    ),
                ],
              ),
              TextField(
                controller: _name,
                maxLength: 80,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.name],
                onChanged: (_) => setState(() {}),
                style: const TextStyle(fontFamily: 'Rubik', letterSpacing: 0, color: ink),
                decoration: InputDecoration(
                  counterText: '',
                  errorText: store.problem == Problem.noName ? say.problems[Problem.noName] : null,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '${say.phone} (${say.optional})',
                style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
              ),
              const SizedBox(height: 6),
              Directionality(
                textDirection: TextDirection.ltr,
                child: TextField(
                  controller: _phone,
                  maxLength: 24,
                  keyboardType: TextInputType.phone,
                  autofillHints: const [AutofillHints.telephoneNumber],
                  onChanged: (_) => setState(() {}),
                  style: const TextStyle(fontFamily: 'Rubik', letterSpacing: 0, color: ink, fontFeatures: tabular),
                  decoration: const InputDecoration(counterText: ''),
                ),
              ),
              if (b.depositAmount > 0) ...[
                const SizedBox(height: 16),
                _Ends(
                  children: [
                    Text(say.payNow, style: text.bodyMedium),
                    Text(format.money(b.depositAmount), style: text.titleMedium?.copyWith(fontFeatures: tabular)),
                  ],
                ),
                const SizedBox(height: 4),
                _Ends(
                  children: [
                    Text(say.payThere, style: text.bodySmall),
                    Text(format.money(b.price - b.depositAmount), style: text.bodySmall?.copyWith(fontFeatures: tabular)),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              Text(ruleText, style: text.bodySmall),
              if (errorText != null && store.problem != Problem.noName) ...[
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    errorText,
                    style: text.bodyMedium?.copyWith(color: bad, fontWeight: FontWeight.w500),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton(
                onPressed: store.working
                    ? null
                    : () async {
                        final ok = await store.confirm(_name.text, _phone.text);
                        if (ok && context.mounted && !reducedMotion(context)) {
                          await HapticFeedback.lightImpact();
                        }
                      },
                style: FilledButton.styleFrom(
                  backgroundColor: ink,
                  foregroundColor: paper,
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  textStyle: const TextStyle(
                    fontFamily: 'Rubik',
                    fontSize: 16,
                    letterSpacing: 0,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                child: Text(b.depositAmount > 0 ? say.leave(format.money(b.depositAmount)) : say.keep),
              ),
              const SizedBox(height: 4),
              TextButton(
                onPressed: store.working ? null : store.putBack,
                style: TextButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  foregroundColor: ink,
                  textStyle: const TextStyle(
                    fontFamily: 'Rubik',
                    fontSize: 15,
                    letterSpacing: 0,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                child: Text(say.putBack),
              ),
              if (b.depositAmount > 0) ...[
                const SizedBox(height: 4),
                Text(
                  say.pretend,
                  textAlign: TextAlign.center,
                  style: text.bodySmall,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A label and its value at the two ends of a line. Large text puts the value on the next line.
class _Ends extends StatelessWidget {
  const _Ends({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 8,
    children: children,
  );
}
