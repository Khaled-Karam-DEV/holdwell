import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'look.dart';

/// Builds the moulded key tag path straight from [keyOutline] so both apps share the exact shape.
Path buildKeyTagPath() => _parsePath(keyOutline);

Path _parsePath(String d) {
  final tokens = RegExp(r'[MLCZ]|-?\d+(?:\.\d+)?').allMatches(d).map((m) => m.group(0)!).toList();
  final path = Path();
  var i = 0;
  var cmd = '';
  double next() => double.parse(tokens[i++]);
  while (i < tokens.length) {
    final tok = tokens[i];
    if (tok == 'M' || tok == 'L' || tok == 'C' || tok == 'Z') {
      cmd = tok;
      i++;
      if (cmd == 'Z') {
        path.close();
        continue;
      }
    }
    switch (cmd) {
      case 'M':
        path.moveTo(next(), next());
        cmd = 'L';
      case 'L':
        path.lineTo(next(), next());
      case 'C':
        path.cubicTo(next(), next(), next(), next(), next(), next());
      default:
        break;
    }
  }
  return path;
}

final Path _cachedTagPath = buildKeyTagPath();

Path _buildKeyBladePath() {
  // Matches the SVG key blade in src/parts/Fob.tsx (fillRule: evenodd).
  final exact = Path()..fillType = PathFillType.evenOdd;
  exact.moveTo(0, -9);
  exact.cubicTo(13, -9, 21, 0, 21, 11);
  exact.cubicTo(21, 20, 16, 27, 8, 30);
  exact.lineTo(8, 116);
  exact.lineTo(1, 125);
  exact.lineTo(-8, 118);
  exact.lineTo(-2, 112);
  exact.lineTo(-8, 106);
  exact.lineTo(-2, 100);
  exact.lineTo(-8, 93);
  exact.lineTo(-2, 87);
  exact.lineTo(-6, 81);
  exact.lineTo(-6, 30);
  exact.cubicTo(-14, 27, -20, 20, -20, 11);
  exact.cubicTo(-20, 0, -12, -9, 0, -9);
  exact.close();
  exact.addOval(Rect.fromCircle(center: const Offset(0, 3), radius: 7));
  return exact;
}

final Path _cachedBladePath = _buildKeyBladePath();

Color toneColor(int tone) => tones[tone.clamp(0, tones.length - 1)];

/// A moulded plastic key tag with one colour per person. Drawn in the 150x212 coordinate space.
class KeyFob extends StatelessWidget {
  const KeyFob({
    super.key,
    required this.tone,
    this.width = 76,
    this.label,
    this.name,
    this.keyed = false,
    this.back = false,
    this.backLines,
  });

  final int tone;
  final double width;
  final String? label;
  final String? name;
  final bool keyed;
  final bool back;
  final List<String>? backLines;

  double get height => width * (keySize.height / keySize.width);

  @override
  Widget build(BuildContext context) {
    final scale = width / keySize.width;
    return MediaQuery.withNoTextScaling(
      child: SizedBox(
        width: width,
        height: height,
        child: CustomPaint(
        painter: _FobPainter(
          color: toneColor(tone),
          holeColor: back ? Colors.white : wall,
          keyed: keyed,
          back: back,
        ),
        child: back && backLines != null && backLines!.isNotEmpty
            ? Padding(
                padding: EdgeInsets.only(top: 84 * scale, left: 26 * scale, right: 26 * scale),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final (i, line) in backLines!.indexed)
                      Text(
                        line,
                        maxLines: i == 0 ? 1 : 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        textDirection: TextDirection.ltr,
                        style: TextStyle(
                          fontFamily: 'Rubik',
                          fontSize: (i == 0 ? 14 : 11.5) * scale,
                          fontWeight: i == 0 ? FontWeight.w600 : FontWeight.w500,
                          color: Colors.white,
                          height: 1.25,
                          letterSpacing: 0,
                        ),
                      ),
                  ],
                ),
              )
            : (label != null || name != null)
                ? Stack(
                    children: [
                      if (label != null)
                        Positioned(
                          left: 16 * scale,
                          right: 16 * scale,
                          top: (name != null ? 105 : 110) * scale,
                          child: Text(
                            label!,
                            maxLines: 1,
                            textAlign: TextAlign.center,
                            textDirection: TextDirection.ltr,
                            style: TextStyle(
                              fontFamily: 'Rubik',
                              fontSize: 24 * scale,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                              height: 1,
                              letterSpacing: 0,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      if (name != null)
                        Positioned(
                          left: 20 * scale,
                          right: 20 * scale,
                          top: 134 * scale,
                          child: Text(
                            name!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: 'Rubik',
                              fontSize: 16 * scale,
                              fontWeight: FontWeight.w500,
                              color: Colors.white.withValues(alpha: 0.94),
                              height: 1.15,
                              letterSpacing: 0,
                            ),
                          ),
                        ),
                    ],
                  )
                : null,
      ),
      ),
    );
  }
}

class _FobPainter extends CustomPainter {
  const _FobPainter({
    required this.color,
    required this.holeColor,
    required this.keyed,
    required this.back,
  });

  final Color color;
  final Color holeColor;
  final bool keyed;
  final bool back;

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / keySize.width;
    final sy = size.height / keySize.height;
    canvas.save();
    canvas.scale(sx, sy);

    // Subtle offset shadow matching src/parts/Fob.tsx.
    canvas.save();
    canvas.translate(9, 9);
    canvas.drawPath(_cachedTagPath, Paint()..color = ink.withValues(alpha: 0.1));
    canvas.restore();

    // Metal key blade when hanging in front.
    if (keyed) {
      canvas.save();
      canvas.translate(75, keyRing);
      canvas.rotate((back ? 46 : -46) * math.pi / 180);
      canvas.drawPath(_cachedBladePath, Paint()..color = const Color(0xff8d968b));
      canvas.drawLine(
        const Offset(1, 32),
        const Offset(1, 110),
        Paint()
          ..color = const Color(0xff6b7469)
          ..strokeWidth = 2.5
          ..style = PaintingStyle.stroke,
      );
      canvas.restore();
    }

    // Ring at top.
    canvas.drawCircle(
      const Offset(75, keyRing + 6),
      13,
      Paint()
        ..color = const Color(0xff6f786d)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4,
    );

    // Plastic fob body.
    canvas.drawPath(_cachedTagPath, Paint()..color = color);

    // Hanging hole.
    canvas.drawCircle(const Offset(75, 47), 7, Paint()..color = holeColor);

    // Quiet plastic edge highlight.
    final highlight = Paint()
      ..color = Colors.white.withValues(alpha: 0.28)
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas.save();
    canvas.translate(0, -9);
    canvas.drawLine(const Offset(18, 113), const Offset(63, 54), highlight);
    canvas.drawLine(const Offset(87, 54), const Offset(132, 113), highlight);
    canvas.restore();

    // Inner white diamond outline on the front face.
    if (!back) {
      final diamond = Path()
        ..moveTo(75, 65)
        ..lineTo(126, 119)
        ..lineTo(75, 185)
        ..lineTo(24, 119)
        ..close();
      canvas.drawPath(
        diamond,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.62)
          ..strokeWidth = 2.5
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke,
      );
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(_FobPainter old) =>
      old.color != color || old.holeColor != holeColor || old.keyed != keyed || old.back != back;
}

/// The wall hook drawn above each key seat.
class HookMark extends StatelessWidget {
  const HookMark({super.key, this.width = 16});
  final double width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: width * 1.5,
      child: CustomPaint(painter: _HookPainter()),
    );
  }
}

class _HookPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 20, size.height / 30);
    final p = Path()
      ..moveTo(10, 6)
      ..lineTo(10, 21)
      ..quadraticBezierTo(10, 28, 17, 25);
    canvas.drawPath(
      p,
      Paint()
        ..color = ink
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke,
    );
    canvas.drawCircle(const Offset(10, 6), 6, Paint()..color = ink);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Small diamond marker next to each person's name.
class PersonLozenge extends StatelessWidget {
  const PersonLozenge({super.key, required this.tone, this.hollow = false, this.size = 14});
  final int tone;
  final bool hollow;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size * (18 / 14),
    child: CustomPaint(painter: _LozengePainter(toneColor(tone), hollow)),
  );
}

class _LozengePainter extends CustomPainter {
  const _LozengePainter(this.color, this.hollow);
  final Color color;
  final bool hollow;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 14, size.height / 18);
    final path = Path()
      ..moveTo(7, 1.5)
      ..lineTo(12.5, 9)
      ..lineTo(7, 16.5)
      ..lineTo(1.5, 9)
      ..close();
    if (!hollow) {
      canvas.drawPath(path, Paint()..color = color);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LozengePainter old) => old.color != color || old.hollow != hollow;
}
