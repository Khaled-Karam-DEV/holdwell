import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../data/clock.dart';
import '../data/store.dart';
import '../data/types.dart';
import 'cord.dart';
import 'fob.dart';
import 'held_sheet.dart';
import 'look.dart';
import 'mine_screen.dart';
import 'motion.dart';
import 'pull_key.dart';
import 'wall_screen.dart';
import 'words.dart';
import 'yours_sheet.dart';

/// Root shell: keeps the wall, the cord overlay, the Held/Yours paper sheet,
/// the flying key, and the quiet two-word bottom bar in one Stack.
class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.store});
  final WallStore store;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  final _overlayKey = GlobalKey();
  final _sheetSlotKey = GlobalKey();
  final _sheetHookKey = GlobalKey();
  final _rattle = RattleSignal();
  final _hookKeys = <DateTime, GlobalKey>{};

  late final AnimationController _flight;
  bool _flying = false;
  Offset _flyFrom = Offset.zero;
  int _flyTone = 0;
  String _flyLabel = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _flight = AnimationController(vsync: this, value: 0)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          setState(() => _flying = false);
        }
      });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    widget.store.onLifecycleChanged(state);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _flight.dispose();
    _rattle.dispose();
    super.dispose();
  }

  Offset? _localInOverlay(GlobalKey key, {double yFactor = 0.08}) {
    final overlay = _overlayKey.currentContext?.findRenderObject() as RenderBox?;
    final target = key.currentContext?.findRenderObject() as RenderBox?;
    if (overlay == null || !overlay.attached || target == null || !target.attached) return null;
    final global = target.localToGlobal(Offset(target.size.width / 2, target.size.height * yFactor));
    return overlay.globalToLocal(global);
  }

  Offset? _hookRing() {
    final away = widget.store.away;
    if (away == null) return null;
    if (widget.store.side is SideHeld || widget.store.side is SideYours) {
      return _localInOverlay(_sheetHookKey, yFactor: 0.7);
    }
    final key = _hookKeys[away.at];
    if (key == null) return null;
    return _localInOverlay(key, yFactor: 0.5);
  }

  Offset? _flightRing() {
    if (!_flying) return _localInOverlay(_sheetSlotKey, yFactor: 0.08);
    final to = _localInOverlay(_sheetSlotKey, yFactor: 0.08) ?? _flyFrom;
    final t = _flight.value.clamp(0.0, 1.0);
    final arc = math.min(72.0, 20 + (to - _flyFrom).distance * 0.12);
    return Offset(
      _flyFrom.dx + (to.dx - _flyFrom.dx) * t,
      _flyFrom.dy + (to.dy - _flyFrom.dy) * t - math.sin(t * math.pi) * arc,
    );
  }

  Future<void> _onTake(DateTime at, Person person, Offset ringGlobal) async {
    final overlay = _overlayKey.currentContext?.findRenderObject() as RenderBox?;
    final startLocal = (overlay != null && overlay.attached) ? overlay.globalToLocal(ringGlobal) : Offset.zero;
    final clock = widget.store.clock;
    final label = clock != null ? stamp(clock.minute(at)) : '';

    if (!reducedMotion(context)) {
      setState(() {
        _flying = true;
        _flyFrom = startLocal;
        _flyTone = person.tone;
        _flyLabel = label;
      });
      _flight.value = 0;
    }

    final ok = await widget.store.take(at, person);
    if (!mounted) return;
    if (!ok || reducedMotion(context)) {
      setState(() => _flying = false);
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_flying) return;
      _flight.animateWith(SpringSimulation(carrySpring, 0, 1, 0, tolerance: carryTolerance));
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final say = Say.of(store.lang);
    final side = store.side;
    final showSheet = side is SideHeld || side is SideYours;
    final showCord = showSheet && store.away != null;
    final upcoming = store.upcomingCount;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        systemNavigationBarColor: wall,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Stack(
                key: _overlayKey,
                children: [
                  Column(
                    children: [
                      Expanded(
                        child: store.tab == 0
                            ? WallScreen(
                                store: store,
                                rattle: _rattle,
                                hookKeys: _hookKeys,
                                onTake: _onTake,
                              )
                            : MineScreen(store: store),
                      ),
                      if (!showSheet)
                        _BottomWords(
                          tab: store.tab,
                          wallLabel: say.wallTab,
                          mineLabel: upcoming > 0 ? '${say.myKeys} $upcoming' : say.myKeys,
                          onSelect: store.setTab,
                        ),
                    ],
                  ),
                  if (showSheet)
                    Positioned.fill(
                      child: ColoredBox(
                        color: wall,
                        child: Column(
                          children: [
                            // Keep a quiet strip of green wall above the sheet showing the rail and hook.
                            SizedBox(
                              height: 100,
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  Positioned(
                                    left: 20,
                                    right: 20,
                                    top: 34,
                                    child: Container(
                                      height: 6,
                                      decoration: BoxDecoration(color: rail, borderRadius: BorderRadius.circular(3)),
                                    ),
                                  ),
                                  Positioned(
                                    top: 28,
                                    child: HookMark(key: _sheetHookKey, width: 16),
                                  ),
                                  if (store.away != null && store.clock != null)
                                    Positioned(
                                      top: 56,
                                      child: Text(
                                        stamp(store.clock!.minute(store.away!.at)),
                                        textDirection: TextDirection.ltr,
                                        style: const TextStyle(
                                          fontFamily: 'Rubik',
                                          fontSize: 13,
                                          fontWeight: FontWeight.w500,
                                          color: leaf,
                                          letterSpacing: 0,
                                          fontFeatures: tabular,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: Align(
                                alignment: Alignment.bottomCenter,
                                child: SizedBox.expand(
                                  child: side is SideHeld
                                      ? HeldSheet(
                                          key: ValueKey('held-${side.booking.id}'),
                                          store: store,
                                          booking: side.booking,
                                          slotKey: _sheetSlotKey,
                                          hideSlotFob: _flying,
                                        )
                                      : YoursSheet(
                                          key: ValueKey('yours-${(side as SideYours).booking.id}'),
                                          store: store,
                                          booking: side.booking,
                                          slotKey: _sheetSlotKey,
                                        ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (showCord)
                    Positioned.fill(
                      child: CordOverlay(
                        hookRing: _hookRing,
                        keyRing: _flightRing,
                        cut: store.cordCut,
                        repaintListenable: _flight,
                        maxSag: 26,
                      ),
                    ),
                  if (_flying)
                    AnimatedBuilder(
                      animation: _flight,
                      builder: (context, _) {
                        final p = _flightRing() ?? _flyFrom;
                        const w = 78.0;
                        final scale = w / keySize.width;
                        final tilt = math.sin(_flight.value.clamp(0.0, 1.0) * math.pi) * -0.18;
                        return Positioned(
                          left: p.dx - w / 2,
                          top: p.dy - keyRing * scale,
                          child: IgnorePointer(
                            child: Transform.rotate(
                              angle: tilt,
                              alignment: Alignment(0, -1 + (2 * keyRing / keySize.height)),
                              child: KeyFob(tone: _flyTone, width: w, label: _flyLabel, keyed: true),
                            ),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Two plain words at the bottom of the screen. No icons, no pill indicators.
class _BottomWords extends StatelessWidget {
  const _BottomWords({
    required this.tab,
    required this.wallLabel,
    required this.mineLabel,
    required this.onSelect,
  });

  final int tab;
  final String wallLabel;
  final String mineLabel;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: wall,
        border: Border(top: BorderSide(color: rail)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _TabWord(label: wallLabel, selected: tab == 0, onTap: () => onSelect(0)),
          _TabWord(label: mineLabel, selected: tab == 1, onTap: () => onSelect(1)),
        ],
      ),
    );
  }
}

class _TabWord extends StatelessWidget {
  const _TabWord({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: selected ? ink : Colors.transparent, width: 2),
            ),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'Rubik',
              fontSize: 16,
              letterSpacing: 0,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected ? ink : leaf,
              fontFeatures: tabular,
            ),
          ),
        ),
      ),
    ),
  );
}
