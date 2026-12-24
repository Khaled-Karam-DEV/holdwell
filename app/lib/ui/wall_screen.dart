import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/clock.dart';
import '../data/rules.dart';
import '../data/store.dart';
import '../data/types.dart';
import 'fob.dart';
import 'look.dart';
import 'pull_key.dart';
import 'words.dart';

/// The main key wall: shop header, service picker, RTL day strip, people filter, and hook rails.
class WallScreen extends StatelessWidget {
  const WallScreen({
    super.key,
    required this.store,
    required this.rattle,
    required this.hookKeys,
    required this.onTake,
  });

  final WallStore store;
  final RattleSignal rattle;
  final Map<DateTime, GlobalKey> hookKeys;
  final void Function(DateTime at, Person person, Offset ringGlobal) onTake;

  int _columns(double width, double scale) {
    if (scale >= 1.8 || (width <= 340 && scale > 1.3)) return 2;
    if (scale > 1.3) return 3;
    return 4;
  }

  @override
  Widget build(BuildContext context) {
    final say = Say.of(store.lang);
    final other = Lang.values.firstWhere((l) => l != store.lang);
    final text = Theme.of(context).textTheme;
    final page = store.page;
    final clock = store.clock;

    if (store.loadingWall && page == null) {
      return _ShellPadding(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _TopRow(say: say, other: other, onLang: store.setLang),
            const SizedBox(height: 24),
            Text(say.loading, style: text.bodyLarge),
            const SizedBox(height: 28),
            // Hooks without keys while loading — no spinner.
            const Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [HookMark(), HookMark(), HookMark(), HookMark()],
            ),
          ],
        ),
      );
    }

    if (store.noShop) {
      return _ShellPadding(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _TopRow(say: say, other: other, onLang: store.setLang),
            const SizedBox(height: 40),
            Text(say.noShop, style: text.headlineSmall),
          ],
        ),
      );
    }

    if (page == null || clock == null) {
      return _ShellPadding(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _TopRow(say: say, other: other, onLang: store.setLang),
            const SizedBox(height: 40),
            Text(
              store.unexpectedError ? say.somethingWrong : say.oops,
              style: text.headlineSmall,
            ),
            const SizedBox(height: 12),
            _InkTextButton(label: say.again, onTap: store.load),
          ],
        ),
      );
    }

    if (page.services.isEmpty) {
      return _ShellPadding(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          children: [
            _TopRow(say: say, other: other, onLang: store.setLang),
            const SizedBox(height: 20),
            Semantics(header: true, child: Text(page.shop.name[store.lang], style: text.headlineLarge)),
            const SizedBox(height: 4),
            Text(page.shop.about[store.lang], style: text.bodyLarge),
            const SizedBox(height: 32),
            Text(say.noServices, style: text.titleMedium),
          ],
        ),
      );
    }

    final format = Format(store.lang, clock);
    final service = store.selectedService!;
    final week = store.week;
    final day = store.currentDay;
    final openDay = store.openDay;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    // An offline wall says it once, beside its button.
    final noteText = store.side is! SidePick || (store.wallOffline && store.problem == Problem.offline)
        ? null
        : say.note(checking: store.checking, unknown: store.unexpectedError, problem: store.problem);

    return LayoutBuilder(
      builder: (context, constraints) {
        final contentWidth = math.min(constraints.maxWidth, 560.0) - 40;
        final cols = _columns(constraints.maxWidth, textScale);
        final slotGap = 8.0;
        final fobWidth = ((contentWidth - (cols - 1) * slotGap) / cols).clamp(56.0, 96.0);

        return RefreshIndicator(
          color: ink,
          backgroundColor: paper,
          onRefresh: () async {
            await Future.wait([store.refreshPage(), store.refreshBusy(), store.refreshMine()]);
          },
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              _TopRow(say: say, other: other, onLang: store.setLang),
              const SizedBox(height: 12),
              Semantics(header: true, child: Text(page.shop.name[store.lang], style: text.headlineLarge)),
              const SizedBox(height: 4),
              Text(page.shop.about[store.lang], style: text.bodyLarge),
              const SizedBox(height: 20),
              // Service selector (native accessible dropdown, quiet border).
              _ServicePicker(
                services: page.services,
                selected: service,
                lang: store.lang,
                format: format,
                say: say,
                onChanged: store.setService,
              ),
              const SizedBox(height: 8),
              Text(
                service.deposit > 0
                    ? '${say.howPaid(format.money(service.deposit))} ${say.howBack(format.hours(page.shop.handBackHours))}'
                    : say.howFree,
                style: text.bodySmall?.copyWith(color: leaf),
              ),
              const SizedBox(height: 20),
              // Day strip: scrolls sideways, starts from the right in Arabic automatically.
              Semantics(
                label: say.whichDay,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final (i, d) in week.indexed) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Builder(
                          builder: (_) {
                            final selected = day != null && d.day == day.day;
                            final noon = clock.instant(d.day, 720)!;
                            return _DayButton(
                              weekday: format.shortWeekday(noon),
                              dayNum: '${d.day.day}',
                              selected: selected,
                              empty: d.left == 0,
                              semanticLabel:
                                  '${format.day(noon)}, ${d.hooks.isNotEmpty ? say.keysLeft(d.left) : say.closedDay}',
                              onTap: () => store.setDay(d.day),
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              // People filter row.
              Semantics(
                label: say.withWhom,
                child: Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    _PersonButton(
                      label: say.anyone,
                      selected: store.personId == null,
                      tone: null,
                      onTap: () => store.setPerson(null),
                    ),
                    for (final p in page.people.where((p) => p.services.contains(service.id)))
                      _PersonButton(
                        label: p.name[store.lang],
                        selected: store.personId == p.id,
                        tone: p.tone,
                        onTap: () => store.setPerson(p.id),
                      ),
                  ],
                ),
              ),
              if (noteText != null) ...[
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    noteText,
                    style: text.bodyMedium?.copyWith(color: bad, fontWeight: FontWeight.w500),
                  ),
                ),
              ],
              if (store.wallOffline) ...[
                const SizedBox(height: 16),
                // "Nothing was changed" would be a guess while a hold is being checked.
                if (!store.checking) ...[
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      say.problems[Problem.offline]!,
                      style: text.bodyMedium?.copyWith(color: ink),
                    ),
                  ),
                  const SizedBox(height: 4),
                ],
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: _InkTextButton(label: say.again, onTap: store.tryAgain),
                ),
              ] else if (store.busy == null) ...[
                const SizedBox(height: 24),
                Text(say.loading, style: text.bodyLarge),
              ] else if (day != null) ...[
                const SizedBox(height: 16),
                if (day.hooks.isNotEmpty)
                  _WallRails(
                    day: day,
                    cols: cols,
                    fobWidth: fobWidth,
                    people: store.filteredPeople,
                    allPeopleCount: page.people.length,
                    lang: store.lang,
                    say: say,
                    away: store.away,
                    rattle: rattle,
                    hookKeys: hookKeys,
                    onTake: onTake,
                  ),
                if (day.left == 0) ...[
                  const SizedBox(height: 20),
                  Text(
                    day.hooks.isNotEmpty ? say.allGone : say.closedDay,
                    style: text.titleMedium,
                  ),
                  if (openDay != null && openDay.left > 0 && openDay.day != day.day)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: _InkTextButton(
                        label: say.nextFree(format.day(clock.instant(openDay.day, 720)!)),
                        onTap: () => store.setDay(openDay.day),
                      ),
                    ),
                ],
              ],
              if (store.demo != null) ...[
                const SizedBox(height: 28),
                const Divider(color: rail, height: 1),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 16,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(say.demoTag, style: text.bodySmall?.copyWith(color: leaf, fontWeight: FontWeight.w500)),
                    _InkTextButton(label: say.demoSomeoneElse, onTap: store.demoSomeoneElse),
                    _InkTextButton(label: say.demoStartOver, onTap: store.demoReset),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _WallRails extends StatelessWidget {
  const _WallRails({
    required this.day,
    required this.cols,
    required this.fobWidth,
    required this.people,
    required this.allPeopleCount,
    required this.lang,
    required this.say,
    required this.away,
    required this.rattle,
    required this.hookKeys,
    required this.onTake,
  });

  final DayKeys day;
  final int cols;
  final double fobWidth;
  final List<Person> people;
  final int allPeopleCount;
  final Lang lang;
  final Say say;
  final ({DateTime at, String who})? away;
  final RattleSignal rattle;
  final Map<DateTime, GlobalKey> hookKeys;
  final void Function(DateTime at, Person person, Offset ringGlobal) onTake;

  @override
  Widget build(BuildContext context) {
    final rows = <List<Hook>>[];
    for (var i = 0; i < day.hooks.length; i += cols) {
      rows.add(day.hooks.sublist(i, math.min(i + cols, day.hooks.length)));
    }
    return Column(
      children: [
        for (final (rowIndex, row) in rows.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child: Stack(
              children: [
                Positioned(
                  left: 0,
                  right: 0,
                  top: 6,
                  child: Container(
                    height: 6,
                    decoration: BoxDecoration(color: rail, borderRadius: BorderRadius.circular(3)),
                  ),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (colIndex, h) in row.indexed)
                      Expanded(
                        child: Center(
                          child: _seatFor(rowIndex * cols + colIndex, h),
                        ),
                      ),
                    for (var pad = row.length; pad < cols; pad++) const Expanded(child: SizedBox.shrink()),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _seatFor(int index, Hook h) {
    final rotated = people.isEmpty
        ? const <Person>[]
        : [
            for (var n = 0; n < people.length; n++) people[(n + index) % people.length],
          ];
    final onHook = [
      for (final p in rotated)
        if (h.free.contains(p.id) || (h.at != null && h.at == away?.at && p.id == away?.who)) p,
    ];
    final awayId = (h.at != null && h.at == away?.at) ? away?.who : null;
    final primary = onHook.where((p) => p.id != awayId).firstOrNull;
    final label = stamp(h.minute);
    final hookKey = h.at != null ? (hookKeys[h.at!] ??= GlobalKey()) : GlobalKey();

    return PullKeySeat(
      key: ValueKey('${day.day.toIso8601String()}-${h.minute}'),
      index: index,
      columns: cols,
      label: label,
      fobWidth: fobWidth,
      showPersonName: allPeopleCount > 1 && people.length > 1,
      keys: [for (final p in onHook) (id: p.id, tone: p.tone, name: p.name[lang])],
      primaryKey: primary == null ? null : (id: primary.id, tone: primary.tone, name: primary.name[lang]),
      awayPersonId: awayId,
      semanticLabel: primary == null ? null : say.takeKey(label, primary.name[lang]),
      noKeySemanticLabel: say.noKey(label),
      hookKey: hookKey,
      rattle: rattle,
      onTake: (item, ringGlobal) {
        if (h.at == null) return;
        final person = people.firstWhere((p) => p.id == item.id);
        onTake(h.at!, person, ringGlobal);
      },
    );
  }
}

class _TopRow extends StatelessWidget {
  const _TopRow({required this.say, required this.other, required this.onLang});
  final Say say;
  final Lang other;
  final ValueChanged<Lang> onLang;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        TextButton(
          onPressed: () => onLang(other),
          style: TextButton.styleFrom(
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            foregroundColor: ink,
            textStyle: Theme.of(context).textTheme.titleMedium,
          ),
          child: Text(say.other, locale: Locale(other.name)),
        ),
      ],
    );
  }
}

class _ServicePicker extends StatelessWidget {
  const _ServicePicker({
    required this.services,
    required this.selected,
    required this.lang,
    required this.format,
    required this.say,
    required this.onChanged,
  });

  final List<Service> services;
  final Service selected;
  final Lang lang;
  final Format format;
  final Say say;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: say.pickWhat,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: paper,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: rail),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            value: selected.id,
            isExpanded: true,
            borderRadius: BorderRadius.circular(10),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            dropdownColor: paper,
            iconEnabledColor: ink,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
            items: [
              for (final s in services)
                DropdownMenuItem<String>(
                  value: s.id,
                  child: Text(
                    '${s.name[lang]}, ${format.length(s.minutes)}, ${format.money(s.price)}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontFamily: 'Rubik', letterSpacing: 0, color: ink),
                  ),
                ),
            ],
            onChanged: (id) {
              if (id != null) onChanged(id);
            },
          ),
        ),
      ),
    );
  }
}

class _DayButton extends StatelessWidget {
  const _DayButton({
    required this.weekday,
    required this.dayNum,
    required this.selected,
    required this.empty,
    required this.semanticLabel,
    required this.onTap,
  });

  final String weekday;
  final String dayNum;
  final bool selected;
  final bool empty;
  final String semanticLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: semanticLabel,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          constraints: const BoxConstraints(minWidth: 54, minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? ink : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: selected ? ink : rail),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                weekday,
                maxLines: 1,
                style: TextStyle(
                  fontFamily: 'Rubik',
                  fontSize: 12,
                  letterSpacing: 0,
                  color: selected ? paper : (empty ? soft : leaf),
                  fontWeight: FontWeight.w500,
                ),
              ),
              Text(
                dayNum,
                maxLines: 1,
                style: TextStyle(
                  fontFamily: 'Rubik',
                  fontSize: 17,
                  letterSpacing: 0,
                  color: selected ? paper : (empty ? soft : ink),
                  fontWeight: FontWeight.w600,
                  fontFeatures: tabular,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PersonButton extends StatelessWidget {
  const _PersonButton({
    required this.label,
    required this.selected,
    required this.tone,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final int? tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: selected ? ink : Colors.transparent, width: 2),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (tone != null) ...[
                PersonLozenge(tone: tone!),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'Rubik',
                  fontSize: 15,
                  letterSpacing: 0,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  color: selected ? ink : leaf,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InkTextButton extends StatelessWidget {
  const _InkTextButton({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onTap,
    style: TextButton.styleFrom(
      minimumSize: const Size(48, 48),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      foregroundColor: ink,
      textStyle: const TextStyle(
        fontFamily: 'Rubik',
        fontSize: 15,
        letterSpacing: 0,
        fontWeight: FontWeight.w600,
        decoration: TextDecoration.underline,
      ),
    ),
    child: Text(label),
  );
}

class _ShellPadding extends StatelessWidget {
  const _ShellPadding({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
    child: child,
  );
}
