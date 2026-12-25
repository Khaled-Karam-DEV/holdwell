import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import 'fob.dart';
import 'look.dart';
import 'motion.dart';

/// Broadcasts a gentle rattle across neighbouring hooks on the wall.
class RattleSignal extends ChangeNotifier {
  int fromIndex = -1;
  double hard = 1;
  int _seq = 0;
  int get seq => _seq;

  void trigger(int index, {double strength = 1}) {
    fromIndex = index;
    hard = strength;
    _seq++;
    notifyListeners();
  }
}

/// One key seat on the wall: hook mark + hanging key(s) that can be pulled down 40px OR tapped.
class PullKeySeat extends StatefulWidget {
  const PullKeySeat({
    super.key,
    required this.index,
    required this.columns,
    required this.label,
    required this.keys,
    required this.primaryKey,
    required this.awayPersonId,
    required this.semanticLabel,
    required this.noKeySemanticLabel,
    required this.hookKey,
    required this.rattle,
    required this.onTake,
    required this.fobWidth,
    this.showPersonName = true,
  });

  final int index;
  final int columns;
  final String label;
  final List<({String id, int tone, String name})> keys;
  final ({String id, int tone, String name})? primaryKey;
  final String? awayPersonId;
  final String? semanticLabel;
  final String noKeySemanticLabel;
  final GlobalKey hookKey;
  final RattleSignal rattle;
  final void Function(({String id, int tone, String name}) person, Offset ringGlobal) onTake;
  final double fobWidth;
  final bool showPersonName;

  @override
  State<PullKeySeat> createState() => _PullKeySeatState();
}

/// A key only comes down. A finger that goes up is scrolling the page.
class _PullDown extends VerticalDragGestureRecognizer {
  _PullDown({super.debugOwner});

  @override
  bool hasSufficientGlobalDistanceToAccept(PointerDeviceKind pointerDeviceKind, double? deviceTouchSlop) =>
      globalDistanceMoved > 0 && super.hasSufficientGlobalDistanceToAccept(pointerDeviceKind, deviceTouchSlop);
}

const _lean = [-2.5, 1.8, -1.0, 2.6, 1.0, -1.8, 2.0, -0.8];
const _pullThreshold = 40.0;

class _PullKeySeatState extends State<PullKeySeat> with TickerProviderStateMixin {
  late final AnimationController _swing;
  late final AnimationController _enter;
  double _dragY = 0;
  double _dragX = 0;
  bool _pulledPast = false;
  int _lastRattleSeq = 0;

  double get _restDeg => _lean[(widget.index * 5) % _lean.length];

  @override
  void initState() {
    super.initState();
    _swing = AnimationController.unbounded(vsync: this, value: _restDeg);
    _enter = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
    widget.rattle.addListener(_onRattle);
    _lastRattleSeq = widget.rattle.seq;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (reducedMotion(context)) {
        _enter.value = 1;
      } else {
        final delayMs = math.min(widget.index * 12, 180);
        Future<void>.delayed(Duration(milliseconds: delayMs), () {
          if (!mounted) return;
          _enter.animateWith(SpringSimulation(hangSpring, 0, 1, 0));
          _pushSwing(widget.index.isOdd ? 60 : -60);
        });
      }
    });
  }

  @override
  void didUpdateWidget(PullKeySeat old) {
    super.didUpdateWidget(old);
    // Gone under a finger, so nobody lets go of it. The next one starts on its hook.
    if (widget.primaryKey == null) _dragX = _dragY = 0;
  }

  void _onRattle() {
    if (!mounted || widget.rattle.seq == _lastRattleSeq) return;
    _lastRattleSeq = widget.rattle.seq;
    if (reducedMotion(context)) return;
    final from = widget.rattle.fromIndex;
    if (from == widget.index) return;
    final cols = widget.columns.clamp(1, 6);
    final d = (from % cols - widget.index % cols).abs() +
        ((from ~/ cols - widget.index ~/ cols).abs() * 2.2);
    if (d > 0 && d < 4) {
      final dir = (from % cols) < (widget.index % cols) ? -1.0 : 1.0;
      Future<void>.delayed(Duration(milliseconds: (d * 28).round()), () {
        if (mounted) _pushSwing(dir * 230 * widget.rattle.hard / d);
      });
    }
  }

  void _pushSwing(double velocityDegPerSec) {
    if (reducedMotion(context)) return;
    _swing.animateWith(
      SpringSimulation(swingSpring, _swing.value, _restDeg, velocityDegPerSec, tolerance: swingTolerance),
    );
  }

  Offset _ringGlobal() {
    final box = widget.hookKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached) return Offset.zero;
    final scale = widget.fobWidth / keySize.width;
    return box.localToGlobal(Offset(box.size.width / 2, keyRing * scale + 22));
  }

  void _takeNow() {
    final p = widget.primaryKey;
    if (p == null) return;
    if (!reducedMotion(context)) {
      HapticFeedback.mediumImpact();
    }
    widget.rattle.trigger(widget.index);
    widget.onTake(p, _ringGlobal());
  }

  void _pullStarts(DragStartDetails _) => _pulledPast = false;

  void _pullMoves(DragUpdateDetails moved) {
    setState(() {
      _dragY = (_dragY + moved.delta.dy).clamp(-12.0, 96.0);
      _dragX = (_dragX + moved.delta.dx).clamp(-26.0, 26.0);
    });
    if (!_pulledPast && _dragY >= _pullThreshold) {
      _pulledPast = true;
      _dropBack();
      _takeNow();
    }
  }

  void _pullEnds(DragEndDetails _) {
    if (_pulledPast) return;
    final kick = _dragX.sign * math.min(200, _dragY * 4);
    _dropBack();
    _pushSwing(kick == 0 ? 120 : kick);
  }

  void _dropBack() => setState(() => _dragX = _dragY = 0);

  @override
  void dispose() {
    widget.rattle.removeListener(_onRattle);
    _swing.dispose();
    _enter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scale = widget.fobWidth / keySize.width;
    final fobHeight = widget.fobWidth * (keySize.height / keySize.width);
    final hasAny = widget.keys.isNotEmpty;
    final enabled = widget.primaryKey != null;

    if (!hasAny) {
      return Semantics(
        container: true,
        label: widget.noKeySemanticLabel,
        excludeSemantics: true,
        child: SizedBox(
          width: math.max(widget.fobWidth, 48),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              HookMark(key: widget.hookKey, width: 16),
              const SizedBox(height: 10),
              Text(
                widget.label,
                maxLines: 1,
                textDirection: TextDirection.ltr,
                style: const TextStyle(
                  fontFamily: 'Rubik',
                  fontSize: 13,
                  color: leaf,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 0,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      );
    }

    final pivotY = keyRing * scale;
    return Semantics(
      container: true,
      button: enabled,
      enabled: enabled,
      onTap: enabled ? _takeNow : null,
      label: enabled ? widget.semanticLabel : widget.noKeySemanticLabel,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? _takeNow : null,
        child: RawGestureDetector(
          gestures: {
            if (enabled)
              _PullDown: GestureRecognizerFactoryWithHandlers<_PullDown>(
                () => _PullDown(debugOwner: this),
                (pull) => pull
                  ..onStart = _pullStarts
                  ..onUpdate = _pullMoves
                  ..onEnd = _pullEnds,
              ),
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                HookMark(key: widget.hookKey, width: 16),
                Transform.translate(
                  offset: Offset(_dragX * 0.35, -10 + _dragY),
                  child: SizedBox(
                    width: widget.fobWidth,
                    height: fobHeight,
                    child: AnimatedBuilder(
                      animation: Listenable.merge([_swing, _enter]),
                      builder: (context, child) {
                        final dragTilt = _dragX * 0.45;
                        final angle = (_swing.value + dragTilt) * math.pi / 180;
                        final enterY = (1 - _enter.value) * -14;
                        final opacity = _enter.value.clamp(0.0, 1.0);
                        return Opacity(
                          opacity: opacity,
                          child: Transform.translate(
                            offset: Offset(0, enterY),
                            child: Transform.rotate(
                              angle: angle,
                              alignment: Alignment(0, -1 + (2 * pivotY / fobHeight)),
                              child: child,
                            ),
                          ),
                        );
                      },
                      child: RepaintBoundary(
                        child: Stack(
                          clipBehavior: Clip.none,
                          alignment: Alignment.topCenter,
                          children: [
                            for (final (deep, item) in widget.keys.indexed.toList().reversed)
                              Visibility(
                                visible: item.id != widget.awayPersonId,
                                maintainState: true,
                                maintainAnimation: true,
                                maintainSize: true,
                                child: Transform.rotate(
                                  angle: (deep == 0 ? 0 : (deep == 1 ? 14 : -14)) * math.pi / 180,
                                  alignment: Alignment(0, -1 + (2 * pivotY / fobHeight)),
                                  child: KeyFob(
                                    tone: item.tone,
                                    width: widget.fobWidth,
                                    label: widget.label,
                                    name: widget.showPersonName ? item.name : null,
                                    keyed: deep == 0,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
