import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The game's own coin: a gold hexagon with rank chevrons.
void paintToken(Canvas canvas, Offset c, double r) {
  Path hex(double k) {
    final p = Path();
    for (var i = 0; i < 6; i++) {
      final a = math.pi / 3 * i - math.pi / 2, q = c + Offset(math.cos(a), math.sin(a)) * r * k;
      i == 0 ? p.moveTo(q.dx, q.dy) : p.lineTo(q.dx, q.dy);
    }
    return p..close();
  }

  final box = Rect.fromCircle(center: c, radius: r);
  canvas.drawPath(hex(1), Paint()
    ..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFFF0B8), Color(0xFFE9A92B), Color(0xFF8A5510)], stops: [0, .45, 1]).createShader(box));
  canvas.drawPath(hex(.8), Paint()
    ..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF3A2A10), Color(0xFF17100A)]).createShader(box));
  final line = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = r * .19
    ..strokeJoin = StrokeJoin.miter
    ..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFE9A0), Color(0xFFF0A62A)]).createShader(box);
  for (final y in [-.2, .16]) {
    canvas.drawPath(
      Path()
        ..moveTo(c.dx - r * .42, c.dy + r * (y + .24))
        ..lineTo(c.dx, c.dy + r * (y - .1))
        ..lineTo(c.dx + r * .42, c.dy + r * (y + .24)),
      line,
    );
  }
}

class TokenPainter extends CustomPainter {
  const TokenPainter();

  @override
  void paint(Canvas canvas, Size size) => paintToken(canvas, size.center(Offset.zero), size.shortestSide / 2);

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// A bonus is rare: only for precise hits in a row, and a couple per run.
class PrecisionStreak {
  static const need = 3, maxPerRun = 2, coins = 25;
  int streak = 0, given = 0;

  /// Reports one trigger pull; true when it earned the bonus.
  bool shot({required bool precise}) {
    streak = precise ? streak + 1 : 0;
    if (streak < need || given >= maxPerRun) return false;
    streak = 0;
    given++;
    return true;
  }

  int get total => given * coins;
}

/// The bonus coin rising from the enemy, then flying to the player.
class BonusPainter extends CustomPainter {
  final Offset from;
  final double t; // seconds
  static const life = 1.6;
  const BonusPainter(this.from, this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final go = ((t - 1.0) / .6).clamp(0.0, 1.0), e = go * go;
    final up = from - Offset(0, 34 * Curves.easeOut.transform((t * 2).clamp(0.0, 1.0)));
    final p = Offset.lerp(up, Offset(size.width / 2, size.height * 1.1), e)!;
    final r = 21 * Curves.easeOutBack.transform((t * 4).clamp(0.0, 1.0));
    canvas.drawCircle(p, r * 2, Paint()
      ..blendMode = BlendMode.plus
      ..shader = const RadialGradient(colors: [Color(0x66FFC04A), Color(0x00FFC04A)]).createShader(Rect.fromCircle(center: p, radius: r * 2 + .1)));
    canvas.save();
    canvas.translate(p.dx, p.dy);
    canvas.scale(math.cos(t * 4).abs().clamp(.15, 1.0), 1);
    paintToken(canvas, Offset.zero, r);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant BonusPainter old) => true;
}
