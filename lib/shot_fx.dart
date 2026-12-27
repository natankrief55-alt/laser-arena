import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'signature.dart';
import 'tactics.dart';

/// One laser shot travelling from the muzzle to where it was aimed.
class Beam {
  final Offset from, to;
  final Color color;
  final double width;
  final bool incoming; // shot at the player: thin far away, wider as it nears
  final BeamStyle style;
  final int seed = math.Random().nextInt(1 << 20);
  final DateTime born = DateTime.now();
  Beam(this.from, this.to, {required this.color, this.width = 1, this.incoming = false, this.style = BeamStyle.laser});
  double get t => DateTime.now().difference(born).inMilliseconds / (style == BeamStyle.laser ? 200 : 340);
}

/// Burst where a shot lands: a ring and sparks on a hit, a small flash otherwise.
class Impact {
  final Offset at;
  final bool hit, ring; // ring: a small lock-on mark instead of the big burst
  final Color color;
  final DateTime born = DateTime.now();
  final BeamStyle style;
  final int seed = math.Random().nextInt(1 << 20);
  Impact(this.at, {required this.hit, required this.color, this.ring = false, this.style = BeamStyle.laser});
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
  }

  /// A band of light with soft edges, as if blurred by [s], but made of a few
  /// triangles: a real blur for every shot is far too much for the phone.
  static final _rows = [for (var i = 0; i <= 14; i++) i / 7 - 1.0];

  static double _erf(double x) {
    final t = 1 / (1 + .47047 * x.abs()), y = 1 - (.3480242 * t - .0958798 * t * t + .7478556 * t * t * t) * math.exp(-x * x);
    return x < 0 ? -y : y;
  }

  void _soft(Canvas canvas, Offset a, Offset b, double wa, double wb, double s, Color c, BlendMode mode) {
    final d = b - a, len = d.distance;
    if (len < 1) return;
    final n = Offset(-d.dy / len, d.dx / len), rows = _rows.length;
    final at = <Offset>[], colours = <Color>[], order = <int>[];
    for (final (k, bright) in const [(0.0, 0.0), (.12, .34), (.35, 1.0), (1.0, 1.0)]) {
      final w = wa + (wb - wa) * k, half = w / 2 + 2.4 * s, mid = a + d * k, q = 1 / (1.41421 * s);
      for (final r in _rows) {
        final x = r * half, v = .5 * (_erf((x + w / 2) * q) - _erf((x - w / 2) * q));
        at.add(mid + n * x);
        colours.add(c.withValues(alpha: r.abs() == 1 ? 0 : (c.a * v * bright).clamp(0.0, 1.0)));
      }
    }
    for (var j = 0; j < 3; j++) {
      for (var i = 0; i < rows - 1; i++) {
        final p = j * rows + i;
        order.addAll([p, p + 1, p + rows, p + 1, p + rows + 1, p + rows]);
      }
    }
    final mesh = ui.Vertices(ui.VertexMode.triangles, at, colors: colours, indices: order);
    canvas.drawVertices(mesh, BlendMode.dst, Paint()..blendMode = mode);
    mesh.dispose();
  }

  /// What a rare gun adds to the beam: embers that rise from it, lightning
  /// that wraps it, or a dark core that swallows its light.
  void _rare(Canvas canvas, Beam b, double t, double fade) {
    final d = b.to - b.from, reach = math.min(1.0, t / .2), wide = b.incoming ? 1.6 : 1.0;
    switch (b.style) {
      case BeamStyle.laser:
        return;
      case BeamStyle.fire:
        final r = math.Random(b.seed);
        for (var i = 0; i < 22; i++) {
          final k = r.nextDouble(), side = r.nextDouble() - .5, up = r.nextDouble(), s = (5 + r.nextDouble() * 8) * wide * (1.15 - k * .55);
          if (k > reach) continue;
          final p = b.from + d * k + Offset(side * 26 * t, -up * 46 * t * t - 4 * t), a = fade * (1 - up * .4);
          canvas.drawCircle(p, s, Paint()
            ..blendMode = BlendMode.plus
            ..shader = ui.Gradient.radial(p, s, [Color.fromRGBO(255, 214, 120, .8 * a), Color.fromRGBO(255, 96, 12, .55 * a), const Color(0x00FF2800)], [0, .4, 1]));
        }
      case BeamStyle.storm:
        final r = math.Random(b.seed + (t * 9).floor());
        bolt(canvas, b.from, b.from + d * reach, r, b.color, fade, 2.4 * wide, rough: .05);
        bolt(canvas, b.from + d * (.2 * reach), b.from + d * reach, r, b.color, fade * .7, 1.3 * wide, rough: .10);
      case BeamStyle.acid: // two sloshing strands that drip
        final r = math.Random(b.seed), len = d.distance, n = len < 1 ? Offset.zero : Offset(-d.dy, d.dx) / len;
        for (final (side, w) in const [(1.0, 3.4), (-1.0, 1.8)]) {
          final path = Path(), ph = r.nextDouble() * 6;
          for (var i = 0; i <= 18; i++) {
            final k = i / 18 * reach, p = b.from + d * k + n * (math.sin(k * 15 + ph - t * 9) * side * 5 * wide * (1 - k * .4)) + Offset(0, 16 * t * t * k);
            i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
          }
          canvas.drawPath(path, Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = w * wide
            ..strokeCap = StrokeCap.round
            ..blendMode = BlendMode.plus
            ..color = b.color.withValues(alpha: .7 * fade));
        }
        for (var i = 0; i < 7; i++) {
          final k = r.nextDouble(), s = (1.4 + r.nextDouble() * 2.4) * wide, fall = 70 * t * t * (.5 + r.nextDouble());
          if (k > reach) continue;
          final p = b.from + d * k + n * ((r.nextDouble() - .5) * 12);
          canvas.drawOval(Rect.fromCenter(center: p + Offset(0, fall), width: s * 1.6, height: s * (1.8 + 2.4 * t)), Paint()..color = Color.fromRGBO(196, 255, 90, .95 * fade));
        }
      case BeamStyle.dark:
        final e = b.from + d * reach;
        _taper(canvas, b.from + d * (.05 + .3 * t), e, 5 * wide, 2.4 * wide, Paint()..color = Color.fromRGBO(6, 0, 14, .95 * fade));
        final len = d.distance, n = len < 1 ? Offset.zero : Offset(-d.dy, d.dx) / len;
        for (final side in const [1.0, -1.0]) {
          final path = Path();
          for (var i = 0; i <= 26; i++) {
            final k = i / 26 * reach, p = b.from + d * k + n * (math.sin(k * 26 + t * 16) * side * 7 * wide * (1 - k * .5));
            i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
          }
          canvas.drawPath(path, Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6 * wide
            ..blendMode = BlendMode.plus
            ..color = b.color.withValues(alpha: .9 * fade));
        }
    }
  }

  /// A thin thread of light: white-hot inside, its colour glowing around it,
  /// with the tail melting away instead of ending in a cut.
  void _light(Canvas canvas, Offset a, Offset e, Beam b, double fade) {
    if ((e - a).distance < 2) return;
    final near = 4.2 * b.width, far = 1.5 * b.width;
    final wa = b.incoming ? far : near, we = b.incoming ? near : far;
    void layer(double wide, double blur, Color colour, double alpha, BlendMode mode) {
      _soft(canvas, a, e, wa * wide, we * wide, blur, colour.withValues(alpha: alpha * fade), mode);
    }

    layer(4.5, 9, b.color, .55, BlendMode.plus); // the air around it
    layer(2.0, 2.5, b.color, .85, BlendMode.srcOver); // seen in daylight too
    layer(1.5, 1.6, b.color, .8, BlendMode.plus);
    layer(.7, .7, Color.lerp(b.color, Colors.white, .88)!, 1, BlendMode.srcOver);
    final r = 7 + we * 2.2;
    canvas.drawCircle(e, r, Paint()
      ..blendMode = BlendMode.plus
      ..shader = ui.Gradient.radial(e, r, [Colors.white.withValues(alpha: .95 * fade), b.color.withValues(alpha: .6 * fade), b.color.withValues(alpha: 0)], [0, .3, 1]));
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
      if (b.style != BeamStyle.storm) _light(canvas, a, e, b, fade);
      _rare(canvas, b, t, fade);
    }
    for (final im in impacts) {
      final t = im.t;
      if (t >= 1 || t < 0) continue;
      final rng = math.Random(im.seed);
      final p = im.at;
      if (im.style != BeamStyle.laser) KillFxPainter.one(canvas, im.style, p, im.hit ? 30 : 17, t, im.seed);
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
              ..color = orange.withValues(alpha: 0.7 * (1 - t)));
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
        final r = 10 + 15 * t, c = im.color.withValues(alpha: .5 * (1 - t));
        canvas.drawCircle(p, r, Paint()..shader = ui.Gradient.radial(p, r, [c, c, im.color.withValues(alpha: 0)], [0, .35, 1]));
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

/// The red blink of being hit: only along the edges, so the fight stays in view.
class HurtPainter extends CustomPainter {
  final double strength;
  const HurtPainter(this.strength);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(size.width / 2, size.height / 2);
    final red = Color.fromRGBO(210, 0, 0, strength.clamp(0.0, 1.0));
    canvas.drawRect(const Rect.fromLTRB(-1, -1, 1, 1),
        Paint()..shader = ui.Gradient.radial(Offset.zero, 1.42, [red.withValues(alpha: 0), red.withValues(alpha: red.a * .45), red], [.58, .74, 1]));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant HurtPainter old) => old.strength != strength;
}
