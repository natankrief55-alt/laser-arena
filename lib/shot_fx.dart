import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// One laser shot travelling from the muzzle to where it was aimed.
class Beam {
  final Offset from, to;
  final Color color;
  final double width;
  final DateTime born = DateTime.now();
  Beam(this.from, this.to, {required this.color, this.width = 1});
  double get t => DateTime.now().difference(born).inMilliseconds / 200;
}

/// Burst where a shot lands: a ring and sparks on a hit, a small flash otherwise.
class Impact {
  final Offset at;
  final bool hit, ring; // ring: a small lock-on mark instead of the big burst
  final Color color;
  final DateTime born = DateTime.now();
  final int seed = math.Random().nextInt(1 << 20);
  Impact(this.at, {required this.hit, required this.color, this.ring = false});
  double get t => DateTime.now().difference(born).inMilliseconds / (hit ? 420 : 260);
}

class ShotPainter extends CustomPainter {
  final List<Beam> beams;
  final List<Impact> impacts;
  ShotPainter(this.beams, this.impacts);

  void _taper(Canvas c, Offset a, Offset b, double wa, double wb, Paint p) {
    final d = b - a;
    final len = d.distance;
    if (len < 1) return;
    final n = Offset(-d.dy / len, d.dx / len);
    final path = Path()
      ..moveTo((a + n * wa / 2).dx, (a + n * wa / 2).dy)
      ..lineTo((b + n * wb / 2).dx, (b + n * wb / 2).dy)
      ..lineTo((b - n * wb / 2).dx, (b - n * wb / 2).dy)
      ..lineTo((a - n * wa / 2).dx, (a - n * wa / 2).dy)
      ..close();
    c.drawPath(path, p);
    c.drawCircle(b, wb / 2, p);
  }

  @override
  void paint(Canvas canvas, Size size) {
    for (final b in beams) {
      final t = b.t;
      if (t >= 1) continue;
      // the bolt shoots out fast; its tail catches up while it fades
      final head = math.min(1.0, t / 0.25);
      final tail = t < 0.25 ? 0.0 : math.min(1.0, (t - 0.25) / 0.6);
      final a = Offset.lerp(b.from, b.to, tail)!;
      final e = Offset.lerp(b.from, b.to, head)!;
      final fade = t < 0.3 ? 1.0 : (1 - (t - 0.3) / 0.7).clamp(0.0, 1.0);
      final w0 = 16 * b.width * (1 - tail * 0.7), w1 = 3.2 * b.width;
      _taper(canvas, a, e, w0 * 2.2, w1 * 2.6,
          Paint()
            ..color = b.color.withValues(alpha: 0.28 * fade)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8));
      _taper(canvas, a, e, w0, w1, Paint()..color = b.color.withValues(alpha: 0.85 * fade));
      _taper(canvas, a, e, w0 * 0.35, w1 * 0.4, Paint()..color = Colors.white.withValues(alpha: fade));
      // hot spot at the bolt head
      canvas.drawCircle(e, w1 * 2.2,
          Paint()
            ..color = Colors.white.withValues(alpha: 0.9 * fade)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
    }
    for (final im in impacts) {
      final t = im.t;
      if (t >= 1 || t < 0) continue;
      final rng = math.Random(im.seed);
      final p = im.at;
      if (im.ring) {
        final c = im.color.withValues(alpha: 1 - t), r = 7 + 9 * (t * 3).clamp(0.0, 1.0);
        canvas.drawCircle(p, r, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..color = c);
        canvas.drawCircle(p, 2.2, Paint()..color = c);
      } else if (im.hit) {
        const orange = Color(0xFFFF9A3C);
        // flash
        canvas.drawCircle(p, 26 * (1 - t) + 6,
            Paint()
              ..shader = ui.Gradient.radial(p, 30, [Colors.white.withValues(alpha: 1 - t), orange.withValues(alpha: 0.6 * (1 - t)), const Color(0x00FF9A3C)], [0, 0.4, 1]));
        // expanding ring
        canvas.drawCircle(p, 10 + 46 * t,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 5 * (1 - t) + 1
              ..color = orange.withValues(alpha: 0.85 * (1 - t))
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5));
        canvas.drawCircle(p, 6 + 30 * t,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2
              ..color = Colors.white.withValues(alpha: 0.7 * (1 - t)));
        // sparks
        for (var i = 0; i < 12; i++) {
          final a = rng.nextDouble() * math.pi * 2;
          final v = 40 + rng.nextDouble() * 70;
          final q = p + Offset(math.cos(a), math.sin(a)) * v * t + Offset(0, 40 * t * t);
          final q2 = q - Offset(math.cos(a), math.sin(a)) * 9;
          canvas.drawLine(q, q2,
              Paint()
                ..strokeWidth = 2
                ..strokeCap = StrokeCap.round
                ..color = const Color(0xFFFFD27A).withValues(alpha: 1 - t));
        }
      } else {
        canvas.drawCircle(p, 4 + 14 * t,
            Paint()
              ..color = im.color.withValues(alpha: 0.5 * (1 - t))
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
        for (var i = 0; i < 5; i++) {
          final a = rng.nextDouble() * math.pi * 2;
          final q = p + Offset(math.cos(a), math.sin(a)) * (6 + 22 * t);
          canvas.drawCircle(q, 1.6, Paint()..color = Colors.white.withValues(alpha: 1 - t));
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
