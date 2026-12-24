import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'gear.dart';
import 'hud.dart';
import 'tactics.dart';
import 'world.dart';

/// Rough camera field of view in landscape, used to pin world directions
/// (compass bearing + elevation) to screen points.
const double kHFov = 66, kVFov = 40;

Offset worldToScreen(Size size, double bearing, double elev, double heading, double pitch) {
  var d = (bearing - heading) % 360;
  if (d > 180) d -= 360;
  if (d < -180) d += 360;
  return Offset(size.width / 2 + d * size.width / kHFov, size.height / 2 - (elev - pitch) * size.height / kVFov);
}

// ---------------------------------------------------------------- grenade

enum GrenadePhase { pin, flight, fuse, boom, done }

class Grenade {
  final double bearing; // compass bearing it was thrown along
  final double elev; // elevation of the landing point as seen from the thrower
  final double dist; // metres
  final DateTime thrownAt;
  final int seed;
  final Throw? path; // SOLO: its way through the room
  final bool air; // bursts on arrival, up in the air
  final Gear kind;
  bool exploded = false;
  Grenade({required this.bearing, required this.elev, required this.dist, required this.seed, this.path, this.air = false, this.kind = Gear.frag}) : thrownAt = DateTime.now();

  // the pin is out while aiming; it goes off about 2.4 s after letting go
  static const pinMs = 0;
  int get boomMs => kind == Gear.smoke ? 3800 : (kind == Gear.frag ? 1700 : 1000);
  int get flightMs => air ? 2000 : 1000;
  int get fuseMs => air ? 1 : 1400;

  double get ms => DateTime.now().difference(thrownAt).inMilliseconds.toDouble();

  GrenadePhase get phase {
    final t = ms;
    if (t < pinMs) return GrenadePhase.pin;
    if (t < pinMs + flightMs) return GrenadePhase.flight;
    if (t < pinMs + flightMs + fuseMs) return GrenadePhase.fuse;
    if (t < pinMs + flightMs + fuseMs + boomMs) return GrenadePhase.boom;
    return GrenadePhase.done;
  }

  double get flightT => ((ms - pinMs) / flightMs).clamp(0.0, 1.0);
  double get fuseT => ((ms - pinMs - flightMs) / fuseMs).clamp(0.0, 1.0);
  double get boomT => ((ms - pinMs - flightMs - fuseMs) / boomMs).clamp(0.0, 1.0);
}

/// Draws a thrown grenade: the arc out of the bottom-right, the blinking
/// fuse light where it landed, then the explosion.
class GrenadePainter extends CustomPainter {
  final Grenade g;
  final double heading, pitch;
  final WorldView? view; // SOLO: the bearing is a direction in the room
  GrenadePainter(this.g, this.heading, this.pitch, {this.view});

  /// Multiplayer: the way across the screen to [land].
  static Offset arc(Size size, Offset land, double t) => Offset.lerp(Offset(size.width * 0.78, size.height * 1.02), land, t)! - Offset(0, math.sin(t * math.pi) * size.height * 0.45);

  @override
  void paint(Canvas canvas, Size size) {
    final v = view;
    final land = v == null ? worldToScreen(size, g.bearing, g.elev, heading, pitch) : v.project(g.bearing, g.elev) ?? size.center(Offset.zero) + v.toward(g.bearing, g.elev) * size.width;
    final scale = (10 / g.dist).clamp(0.45, 1.6);
    switch (g.phase) {
      case GrenadePhase.pin:
      case GrenadePhase.done:
        return;
      case GrenadePhase.flight:
        final t = g.flightT;
        if (g.path case final way? when v != null) {
          final at = way.at(t), q = v.point(at);
          if (q != null) _drawGrenade(canvas, q, math.min(size.height * .09, v.pixels(.065, at.length)), t * 14);
          return;
        }
        final p = arc(size, land, t);
        final r = size.height * (0.05 * (1 - t) + 0.012 * scale * t);
        _drawGrenade(canvas, p, r, t * 14);
        return;
      case GrenadePhase.fuse:
        final blink = (g.fuseT * (6 + 10 * g.fuseT)) % 1 < 0.5;
        final r = size.height * 0.012 * scale;
        _drawGrenade(canvas, land, r, 0.4);
        if (blink) {
          canvas.drawCircle(land - Offset(0, r * 1.1), r * 0.5, Paint()..color = const Color(0xFFFF2A2A));
          canvas.drawCircle(land - Offset(0, r * 1.1), r * 1.6,
              Paint()..shader = RadialGradient(colors: const [Color(0x88FF2A2A), Color(0x00FF2A2A)]).createShader(Rect.fromCircle(center: land - Offset(0, r * 1.1), radius: r * 1.6)));
        }
        return;
      case GrenadePhase.boom:
        if (g.kind != Gear.frag) return paintBurst(canvas, size, g.kind, land, size.height * .30 * scale, g.boomT, g.seed);
        ExplosionPainter(g.boomT, land, size.height * 0.42 * scale, g.seed).paint(canvas, size);
        return;
    }
  }

  void _drawGrenade(Canvas canvas, Offset c, double r, double rot) {
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(rot);
    if (g.kind != Gear.frag) {
      // a canister: smoke is green with a pale band, flash black, pulse glows blue
      final can = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: r * 1.15, height: r * 2.3), Radius.circular(r * .16));
      final (dark, mid) = switch (g.kind) {
        Gear.smoke => (const Color(0xFF23280F), const Color(0xFF7D8A5A)),
        Gear.flash => (const Color(0xFF08090B), const Color(0xFF50555C)),
        _ => (const Color(0xFF0B3C74), const Color(0xFFA8DCFF)),
      };
      canvas.drawRRect(can, Paint()..shader = LinearGradient(colors: [dark, mid, dark]).createShader(can.outerRect));
      if (g.kind == Gear.smoke) canvas.drawRect(Rect.fromLTWH(-r * .575, -r * .7, r * 1.15, r * .4), Paint()..color = const Color(0xCCD5DADB));
      canvas.drawRect(Rect.fromCenter(center: Offset(0, -r * 1.35), width: r * .6, height: r * .4), Paint()..color = const Color(0xFF9A9A93));
      canvas.restore();
      return;
    }
    final body = Rect.fromCenter(center: Offset.zero, width: r * 1.6, height: r * 2.0);
    canvas.drawOval(body.shift(Offset(r * 0.15, r * 0.2)), Paint()..color = const Color(0x55000000));
    canvas.drawOval(
      body,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.4, -0.5),
          colors: [Color(0xFF7D8A5A), Color(0xFF3B4426), Color(0xFF1B2010)],
          stops: [0, 0.55, 1],
        ).createShader(body),
    );
    // segmented body lines
    final line = Paint()
      ..color = const Color(0x55000000)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.8, r * 0.08);
    canvas.drawLine(Offset(-r * 0.8, 0), Offset(r * 0.8, 0), line);
    canvas.drawLine(Offset(0, -r), Offset(0, r), line);
    // fuse head + lever
    final head = Rect.fromCenter(center: Offset(0, -r * 1.1), width: r * 0.7, height: r * 0.45);
    canvas.drawRRect(RRect.fromRectAndRadius(head, Radius.circular(r * 0.1)), Paint()..color = const Color(0xFF8E8E86));
    canvas.drawLine(Offset(r * 0.3, -r * 1.2), Offset(r * 0.75, r * 0.2),
        Paint()
          ..color = const Color(0xFFA5A59C)
          ..strokeWidth = math.max(1.0, r * 0.16)
          ..strokeCap = StrokeCap.round);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}

/// Fireball, shockwave, smoke and sparks. [t] runs 0..1.
class ExplosionPainter extends CustomPainter {
  final double t;
  final Offset c;
  final double radius;
  final int seed;
  ExplosionPainter(this.t, this.c, this.radius, this.seed);

  static double _out(double x) => 1 - math.pow(1 - x.clamp(0.0, 1.0), 3).toDouble();

  @override
  void paint(Canvas canvas, Size size) {
    final rng = math.Random(seed);
    // whole-screen flash
    if (t < 0.12) {
      canvas.drawRect(Offset.zero & size, Paint()..color = Color.fromRGBO(255, 236, 200, 0.55 * (1 - t / 0.12)));
    }
    // smoke (behind the fire), rising and spreading
    for (var i = 0; i < 16; i++) {
      final a = rng.nextDouble() * math.pi * 2;
      final sp = 0.3 + rng.nextDouble() * 0.7;
      final st = (t - 0.05).clamp(0.0, 1.0);
      final p = c + Offset(math.cos(a) * radius * 0.9 * sp * _out(st), -radius * (0.15 + 0.6 * sp) * st + math.sin(a) * radius * 0.25 * _out(st));
      final r = radius * (0.25 + 0.45 * _out(st) + rng.nextDouble() * 0.15);
      final alpha = (0.55 * (1 - st) * math.min(1, st * 8)).clamp(0.0, 1.0);
      if (alpha <= 0.01) continue;
      final g = 40 + rng.nextInt(30);
      canvas.drawCircle(
        p,
        r,
        Paint()
          ..shader = RadialGradient(colors: [Color.fromRGBO(g, g - 4, g - 8, alpha), Color.fromRGBO(g, g - 4, g - 8, 0)]).createShader(Rect.fromCircle(center: p, radius: r)),
      );
    }
    // fireball
    final ft = (t / 0.32).clamp(0.0, 1.0);
    if (t < 0.55) {
      final fr = radius * (0.25 + 0.75 * _out(ft));
      final fade = t < 0.2 ? 1.0 : (1 - (t - 0.2) / 0.35).clamp(0.0, 1.0);
      final rect = Rect.fromCircle(center: c - Offset(0, fr * 0.2 * ft), radius: fr);
      canvas.drawCircle(
        rect.center,
        fr,
        Paint()
          ..shader = RadialGradient(
            colors: [
              Color.fromRGBO(255, 255, 235, fade),
              Color.fromRGBO(255, 214, 90, fade),
              Color.fromRGBO(255, 120, 20, 0.9 * fade),
              Color.fromRGBO(150, 30, 5, 0.6 * fade),
              const Color(0x00000000),
            ],
            stops: const [0, 0.22, 0.5, 0.78, 1],
          ).createShader(rect),
      );
      // licks of flame
      for (var i = 0; i < 9; i++) {
        final a = rng.nextDouble() * math.pi * 2;
        final d = fr * (0.5 + rng.nextDouble() * 0.5);
        final p = rect.center + Offset(math.cos(a) * d, math.sin(a) * d * 0.8);
        final r = fr * (0.25 + rng.nextDouble() * 0.2);
        canvas.drawCircle(
          p,
          r,
          Paint()
            ..shader = RadialGradient(colors: [Color.fromRGBO(255, 170, 50, 0.8 * fade), const Color(0x00FF6A00)]).createShader(Rect.fromCircle(center: p, radius: r)),
        );
      }
    }
    // shockwave ring
    if (t < 0.5) {
      final st = t / 0.5;
      canvas.drawOval(
        Rect.fromCenter(center: c, width: radius * 4.2 * _out(st), height: radius * 1.6 * _out(st)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = radius * 0.08 * (1 - st)
          ..color = Color.fromRGBO(255, 240, 220, 0.5 * (1 - st)),
      );
    }
    // sparks / debris
    for (var i = 0; i < 26; i++) {
      final a = -math.pi * rng.nextDouble();
      final v = radius * (1.2 + rng.nextDouble() * 2.2);
      final life = 0.35 + rng.nextDouble() * 0.4;
      final st = t / life;
      if (st >= 1) continue;
      final p = c + Offset(math.cos(a) * v * st, math.sin(a) * v * st + radius * 1.8 * st * st);
      final q = p - Offset(math.cos(a), math.sin(a) + 1.2 * st) * radius * 0.06;
      canvas.drawLine(
        p,
        q,
        Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = math.max(1.2, radius * 0.012)
          ..color = Color.fromRGBO(255, 200, 110, 1 - st),
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}

// ---------------------------------------------------------------- damage numbers

class DamageNumber {
  final Offset at;
  final int value;
  final bool head, kill;
  final DateTime born = DateTime.now();
  DamageNumber(this.at, this.value, {this.head = false, this.kill = false});
  double get t => DateTime.now().difference(born).inMilliseconds / 900;
}

/// Numbers that pop at the hit point and float upward, like the reference.
class DamageNumbers extends StatelessWidget {
  final List<DamageNumber> items;
  const DamageNumbers({super.key, required this.items});

  @override
  Widget build(BuildContext context) {
    return Stack(clipBehavior: Clip.none, children: [
      for (final d in items)
        if (d.t < 1)
          Positioned(
            left: d.at.dx - 60,
            top: d.at.dy - 30 - 46 * Curves.easeOut.transform(d.t.clamp(0.0, 1.0)),
            width: 120,
            child: Opacity(
              opacity: d.t < 0.6 ? 1 : (1 - (d.t - 0.6) / 0.4).clamp(0.0, 1.0),
              child: Transform.scale(
                scale: d.t < 0.12 ? 0.6 + d.t / 0.12 * 0.7 : 1.3 - math.min(0.3, (d.t - 0.12) * 1.5),
                child: Text(
                  '${d.value}',
                  textAlign: TextAlign.center,
                  style: teko(d.head ? 34 : 28, color: d.kill || d.head ? const Color(0xFFFF3B30) : (d.value >= 50 ? kHudGold : kHudWhite)).copyWith(
                    shadows: const [Shadow(color: Color(0xCC000000), blurRadius: 4, offset: Offset(1, 1))],
                  ),
                ),
              ),
            ),
          ),
    ]);
  }
}

// ---------------------------------------------------------------- vertical bars

/// The armour plate beside the health bar: what is left of it, and in numbers.
class PlateBar extends StatelessWidget {
  final double value, height; // value: 0..1 of a new plate
  final String label;
  const PlateBar({super.key, required this.value, required this.label, required this.height});

  static const _blue = Color(0xFF45C8FF);

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.ltr,
        child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
          Container(
            width: 11,
            height: height,
            padding: const EdgeInsets.all(1.5),
            alignment: Alignment.bottomCenter,
            decoration: BoxDecoration(color: const Color(0x8806131F), borderRadius: BorderRadius.circular(3), border: Border.all(color: _blue, width: 1.2)),
            child: FractionallySizedBox(heightFactor: value.clamp(0.0, 1.0), child: Container(decoration: BoxDecoration(color: _blue, borderRadius: BorderRadius.circular(1.5)))),
          ),
          const SizedBox(width: 5),
          Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.shield, size: 20, color: _blue, shadows: [Shadow(color: Color(0xAA000000), blurRadius: 4)]),
            Text(label, style: teko(20, color: _blue).copyWith(height: 1, shadows: const [Shadow(color: Color(0xAA000000), blurRadius: 4)])),
          ]),
        ]),
      );
}

/// Thin vertical bar with a value label, used for health (left edge) and
/// ammo cells (right edge), as in the reference HUD.
class VBar extends StatelessWidget {
  final double value; // 0..1
  final String label;
  final String? sub;
  final Color color;
  final bool alignRight;
  final double height;
  final int segments; // 0 = continuous
  const VBar({super.key, required this.value, required this.label, this.sub, required this.color, this.alignRight = false, this.height = 150, this.segments = 0});

  @override
  Widget build(BuildContext context) {
    const shadow = [Shadow(color: Color(0xAA000000), blurRadius: 4)];
    final v = value.clamp(0.0, 1.0);
    Widget bar;
    if (segments > 0) {
      final on = (v * segments).ceil();
      bar = SizedBox(
        width: 9,
        height: height,
        child: Column(children: [
          for (var i = segments - 1; i >= 0; i--)
            Expanded(
              child: Container(
                margin: const EdgeInsets.symmetric(vertical: 1.2),
                decoration: BoxDecoration(
                  color: i < on ? color : const Color(0x40FFFFFF),
                  borderRadius: BorderRadius.circular(1),
                  boxShadow: i < on ? const [BoxShadow(color: Color(0x55000000), blurRadius: 2)] : null,
                ),
              ),
            ),
        ]),
      );
    } else {
      bar = Container(
        width: 5,
        height: height,
        decoration: BoxDecoration(color: const Color(0x40FFFFFF), borderRadius: BorderRadius.circular(3)),
        alignment: Alignment.bottomCenter,
        child: FractionallySizedBox(
          heightFactor: v,
          child: Container(
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(3),
              boxShadow: [BoxShadow(color: color.withValues(alpha: 0.5), blurRadius: 6)],
            ),
          ),
        ),
      );
    }
    final text = Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, textDirection: TextDirection.ltr, children: [
      Text(label, style: teko(20, color: color == kHudWhite ? kHudWhite : color).copyWith(height: 1, fontStyle: FontStyle.italic, shadows: shadow)),
      if (sub != null) Text(sub!, textDirection: TextDirection.ltr, style: teko(12, color: kHudDim, w: FontWeight.w500).copyWith(height: 1.3, shadows: shadow)),
    ]);
    return Column(
      crossAxisAlignment: alignRight ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [text, const SizedBox(height: 4), bar],
    );
  }
}

/// Circular progress used for reload and ammo scanning.
class RingProgress extends CustomPainter {
  final double v;
  final Color color;
  RingProgress(this.v, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2 - 2;
    final c = size.center(Offset.zero);
    canvas.drawCircle(c, r, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = const Color(0x44FFFFFF));
    canvas.drawArc(Rect.fromCircle(center: c, radius: r), -math.pi / 2, math.pi * 2 * v.clamp(0.0, 1.0), false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round
          ..color = color);
  }

  @override
  bool shouldRepaint(covariant RingProgress old) => old.v != v || old.color != color;
}
