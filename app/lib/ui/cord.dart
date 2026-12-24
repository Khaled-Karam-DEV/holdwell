import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'look.dart';
import 'motion.dart';

/// Draws the cord tying a held key back to its hook.
/// Uses a [Ticker] only while moving or snapping back, and stops once settled.
class CordOverlay extends StatefulWidget {
  const CordOverlay({
    super.key,
    required this.hookRing,
    required this.keyRing,
    required this.cut,
    this.repaintListenable,
    this.maxSag = 120,
  });

  /// Current global-to-overlay ring coordinates of the hook on the wall.
  final Offset? Function() hookRing;

  /// Current global-to-overlay ring coordinates of the held/flying key.
  final Offset? Function() keyRing;

  /// When true, the cord snaps back to the hook with a quick wave.
  final bool cut;

  /// Optional signal (e.g. flight animation controller) that wakes the ticker.
  final Listenable? repaintListenable;

  /// Maximum slack sag in logical pixels so the cord stays above the form content.
  final double maxSag;

  @override
  State<CordOverlay> createState() => _CordOverlayState();
}

class _CordOverlayState extends State<CordOverlay> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  Duration? _lastElapsed;
  double _end = 1; // 1 = tied, 0 = retracted
  double _sagAt = 120;
  double _sagVel = 0;
  double _cutElapsed = 0;
  Offset? _lastA;
  Offset? _lastB;
  final _painterNotifier = _CordRevision();

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    widget.repaintListenable?.addListener(_wake);
    WidgetsBinding.instance.addPostFrameCallback((_) => _wake());
  }

  @override
  void didUpdateWidget(CordOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repaintListenable != widget.repaintListenable) {
      oldWidget.repaintListenable?.removeListener(_wake);
      widget.repaintListenable?.addListener(_wake);
    }
    if (widget.cut && !oldWidget.cut) {
      if (reducedMotion(context)) {
        _end = 0;
        _painterNotifier.bump();
      } else {
        _cutElapsed = 0;
        _wake();
      }
    } else if (!widget.cut && oldWidget.cut) {
      _end = 1;
      _sagAt = 120;
      _sagVel = 0;
      _wake();
    } else {
      _wake();
    }
  }

  void _wake() {
    if (!mounted) return;
    if (!_ticker.isActive) {
      _lastElapsed = null;
      _ticker.start();
    }
  }

  void _onTick(Duration elapsed) {
    final dt = _lastElapsed == null
        ? 0.016
        : ((elapsed - _lastElapsed!).inMicroseconds / 1e6).clamp(0.0, 0.032);
    _lastElapsed = elapsed;

    final a = widget.hookRing();
    final b = widget.keyRing();
    final moved = a != _lastA || b != _lastB;
    _lastA = a;
    _lastB = b;

    if (widget.cut) {
      if (reducedMotion(context)) {
        _end = 0;
      } else {
        _cutElapsed += dt;
        const duration = 0.42;
        final t = (_cutElapsed / duration).clamp(0.0, 1.0);
        // Accelerate back to the hook.
        _end = 1 - t * t;
      }
    }

    final targetSag = (a != null && b != null)
        ? math.min(widget.maxSag, math.max(18.0, (b - a).distance * 0.22))
        : math.min(widget.maxSag, 40.0);
    // Damped spring matching src/parts/Flight.tsx.
    _sagVel += ((targetSag - _sagAt) * 70 - _sagVel * 6) * dt;
    _sagAt += _sagVel * dt;

    _painterNotifier.bump();

    final sagSettled = (_sagAt - targetSag).abs() < 0.35 && _sagVel.abs() < 0.35;
    final cutDone = !widget.cut || _end <= 0.01;
    if (sagSettled && !moved && !widget.cut) {
      _ticker.stop();
    } else if (widget.cut && cutDone) {
      _end = 0;
      _ticker.stop();
    }
  }

  @override
  void dispose() {
    widget.repaintListenable?.removeListener(_wake);
    _ticker.dispose();
    _painterNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _CordPainter(
            revision: _painterNotifier,
            hookRing: widget.hookRing,
            keyRing: widget.keyRing,
            getEnd: () => _end,
            getSag: () => _sagAt,
            getCut: () => widget.cut,
          ),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _CordRevision extends ChangeNotifier {
  void bump() => notifyListeners();
}

class _CordPainter extends CustomPainter {
  _CordPainter({
    required _CordRevision revision,
    required this.hookRing,
    required this.keyRing,
    required this.getEnd,
    required this.getSag,
    required this.getCut,
  }) : super(repaint: revision);

  final Offset? Function() hookRing;
  final Offset? Function() keyRing;
  final double Function() getEnd;
  final double Function() getSag;
  final bool Function() getCut;

  @override
  void paint(Canvas canvas, Size size) {
    final a = hookRing();
    final b = keyRing();
    final k = getEnd();
    if (a == null || b == null || k <= 0.01) return;

    final end = Offset(a.dx + (b.dx - a.dx) * k, a.dy + (b.dy - a.dy) * k);
    final wave = getCut() ? math.sin(k * 16) * 44 * k : 0.0;
    // Slight sideways curve when nearly vertical so the cord reads as hanging slack.
    final dx = (b.dx - a.dx).abs() < 8 ? 22.0 : 0.0;
    final ctrl = Offset((a.dx + end.dx) / 2 + dx + wave, (a.dy + end.dy) / 2 + getSag() * k * 0.4);

    final path = Path()
      ..moveTo(a.dx, a.dy)
      ..quadraticBezierTo(ctrl.dx, ctrl.dy, end.dx, end.dy);

    canvas.drawPath(
      path,
      Paint()
        ..color = ink
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(_CordPainter old) => true;
}
