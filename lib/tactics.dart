import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'drone_data.dart';
import 'gear.dart';
import 'hud.dart';
import 'signature.dart';

/// Something that works for a while: how long, and how much of it has passed.
class Spell {
  double _t = 0, _len = 0;
  bool get on => _t < _len;
  double get age => _t;
  double get left => math.max(0, _len - _t);
  void start(double secs) {
    // another one on top makes it last, it doesn't blink from the start
    if (on) {
      _len = math.max(_len, _t + secs);
    } else {
      _t = 0;
      _len = secs;
    }
  }

  void stop() => _len = 0;
  void tick(double dt) => _t = on ? _t + dt : _t;

  /// Strength 0..1 with soft edges.
  double level({double rise = .5, double fall = 1.2}) => on ? math.min(1, math.min((_t + .03) / rise, left / fall)).toDouble() : 0;
}

/// Everything thrown at this player or switched on by them right now.
class Tactics {
  // on me
  final smoke = Spell(), flash = Spell(), emp = Spell();
  // mine
  final drone = Spell(), radar = Spell();
  // SOLO: the enemies can't see or can't move
  final blind = Spell(), stun = Spell();
  double shield = 0; // SOLO only; in a match it lives in the room
  int used = 0; // bought items used in this life
  double _shotIn = 0;

  List<Spell> get _all => [smoke, flash, emp, drone, radar, blind, stun];

  void tick(double dt) {
    for (final s in _all) {
      s.tick(dt);
    }
  }

  /// The drone fires now and then: true at those moments.
  bool droneFires(double dt) {
    if (!drone.on || drone.age < 1.2) return false;
    _shotIn -= dt;
    if (_shotIn > 0) return false;
    _shotIn = 1.4;
    return true;
  }

  bool get canUse => GearRule.perLife == 0 || used < GearRule.perLife;

  /// SOLO has one life for the whole run, so every wave allows new items.
  void newWave() => used = 0;

  /// Down: whatever was on me is over, and the next life starts fresh.
  void newLife() {
    used = 0;
    for (final s in [smoke, flash, emp, drone, radar]) {
      s.stop();
    }
  }

  void clear() {
    newLife();
    shield = 0;
    blind.stop();
    stun.stop();
  }
}

/// Thick smoke in front of the camera: two sheets of a real cloud texture
/// drifting over each other.
class SmokePainter extends CustomPainter {
  final ui.Image? cloud;
  final double level, clock;
  const SmokePainter(this.cloud, this.level, this.clock);

  @override
  void paint(Canvas canvas, Size size) {
    if (level <= 0) return;
    final all = Offset.zero & size;
    canvas.drawRect(all, Paint()..color = Color.fromRGBO(150, 153, 156, .82 * level));
    final img = cloud;
    if (img == null) return;
    void sheet(double wide, double dx, double dy, double alpha, Color tint) {
      final k = size.width * wide / img.width;
      final m = Matrix4.identity()
        ..translate(dx * size.width, dy * size.height)
        ..scale(k, k);
      canvas.drawRect(
          all,
          Paint()
            ..filterQuality = FilterQuality.low
            ..colorFilter = ColorFilter.mode(tint.withValues(alpha: alpha * level), BlendMode.modulate)
            ..shader = ImageShader(img, TileMode.repeated, TileMode.repeated, m.storage));
    }

    sheet(1.25, clock * .020, clock * -.030, 1, const Color(0xFFFFFFFF));
    sheet(.9, .3 - clock * .034, clock * -.014, .7, const Color(0xFFD2D5D8));
  }

  @override
  bool shouldRepaint(covariant SmokePainter old) => true;
}

/// Blinded: white, then the picture comes back slowly from the middle.
class FlashPainter extends CustomPainter {
  final double age, left;
  const FlashPainter(this.age, this.left);

  static double strength(double age, double left) => age < .7 ? 1 : math.pow((left / (left + age - .7)).clamp(0.0, 1.0), .8).toDouble();

  @override
  void paint(Canvas canvas, Size size) {
    final a = strength(age, left), r = Offset.zero & size;
    canvas.drawRect(r, Paint()..shader = ui.Gradient.radial(size.center(Offset.zero), size.width * .6, [Color.fromRGBO(255, 255, 250, a * a), Color.fromRGBO(255, 253, 244, a)]));
  }

  @override
  bool shouldRepaint(covariant FlashPainter old) => true;
}

/// Hit by a pulse: the display breaks up.
class StaticPainter extends CustomPainter {
  final double level, clock;
  const StaticPainter(this.level, this.clock);

  @override
  void paint(Canvas canvas, Size size) {
    final r = math.Random((clock * 14).floor());
    canvas.drawRect(Offset.zero & size, Paint()..color = Color.fromRGBO(10, 60, 130, .16 * level));
    for (var i = 0; i < 16; i++) {
      final y = r.nextDouble() * size.height, w = size.width * (.1 + r.nextDouble() * .6);
      canvas.drawRect(Rect.fromLTWH(r.nextDouble() * size.width - w / 3, y, w, 1 + r.nextDouble() * 7),
          Paint()..color = (r.nextBool() ? const Color(0xFF7CC8FF) : Colors.white).withValues(alpha: (.08 + r.nextDouble() * .30) * level));
    }
    for (var i = 0; i < 3; i++) {
      final a = Offset(r.nextDouble() * size.width, r.nextBool() ? 0 : size.height);
      bolt(canvas, a, Offset(a.dx + (r.nextDouble() - .5) * size.width * .4, size.height / 2), r, const Color(0xFF66BEFF), .7 * level, 2);
    }
  }

  @override
  bool shouldRepaint(covariant StaticPainter old) => true;
}

/// A jagged line of electricity.
void bolt(Canvas canvas, Offset a, Offset b, math.Random r, Color color, double alpha, double width, {double rough = .09}) {
  final d = b - a, len = d.distance;
  if (len < 2 || alpha <= 0) return;
  final n = Offset(-d.dy, d.dx) / len, path = Path()..moveTo(a.dx, a.dy);
  const parts = 11;
  for (var i = 1; i < parts; i++) {
    final p = a + d * ((i + (r.nextDouble() - .5) * .6) / parts) + n * ((r.nextDouble() - .5) * 2 * math.min(len * rough, 34));
    path.lineTo(p.dx, p.dy);
  }
  path.lineTo(b.dx, b.dy);
  final p = Paint()
    ..style = PaintingStyle.stroke
    ..strokeJoin = StrokeJoin.round;
  canvas.drawPath(path, p
    ..strokeWidth = width * 4
    ..color = color.withValues(alpha: alpha * .28));
  canvas.drawPath(path, p
    ..strokeWidth = width * 1.8
    ..color = color.withValues(alpha: alpha * .8));
  canvas.drawPath(path, p
    ..strokeWidth = width * .7
    ..color = Colors.white.withValues(alpha: alpha));
}

/// An enemy the drone or the scanner has found: which way, how far.
typedef Blip = ({double rel, double? dist});

/// Arrows around the middle of the screen toward every enemy found.
class RadarPainter extends CustomPainter {
  final List<Blip> blips;
  final double level, clock;
  const RadarPainter(this.blips, this.level, this.clock);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero), r = size.height * .35, pulse = clock * 1.1 % 1;
    canvas.drawCircle(c, r * (.6 + .4 * pulse), Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = kHudGreen.withValues(alpha: .35 * (1 - pulse) * level));
    for (final b in blips) {
      final a = (b.rel - 90) * math.pi / 180, u = Offset(math.cos(a), math.sin(a)), n = Offset(-u.dy, u.dx), p = c + u * r;
      final path = Path()..addPolygon([p + u * 13, p + n * 9 - u * 4, p - n * 9 - u * 4], true);
      canvas.drawPath(path.shift(const Offset(0, 1)), Paint()..color = Color.fromRGBO(0, 0, 0, .5 * level));
      canvas.drawPath(path, Paint()..color = kHudRed.withValues(alpha: level));
      if (b.dist == null) continue;
      final tp = TextPainter(
        text: TextSpan(text: '${b.dist!.round()} m', style: teko(17, color: kHudWhite.withValues(alpha: level)).copyWith(shadows: const [Shadow(color: Color(0xCC000000), blurRadius: 4)])),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, p - u * 20 - Offset(tp.width / 2, tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(covariant RadarPainter old) => true;
}

/// The attack drone that fights beside the player.
class HelperDrone {
  static Offset at(Size size, Spell s) {
    final a = s.age;
    // comes in from above, leaves the same way
    final inOut = math.min(1.0, math.min(a / .9, s.left / .8));
    final e = 1 - math.pow(1 - inOut.clamp(0.0, 1.0), 3).toDouble();
    return Offset(size.width * (.69 + .035 * math.sin(a * .9)), size.height * (-.2 + (.42 + .025 * math.sin(a * 2.1)) * e));
  }

  static void paint(Canvas canvas, Size size, Spell s, ui.Image img) {
    final sp = droneSprites['quad']!, p = at(size, s), w = size.width * .17;
    canvas.save();
    canvas.translate(p.dx, p.dy);
    canvas.rotate(math.cos(s.age * .9) * .05);
    canvas.drawImageRect(img, sp.source(sp.cell(-30 + 8 * math.sin(s.age * .7), -18)), Rect.fromCenter(center: Offset.zero, width: w, height: w * DroneSprite.aspect), Paint()..filterQuality = FilterQuality.medium);
    canvas.restore();
  }
}

class HelperDronePainter extends CustomPainter {
  final Spell spell;
  final ui.Image img;
  const HelperDronePainter(this.spell, this.img);
  @override
  void paint(Canvas canvas, Size size) => HelperDrone.paint(canvas, size, spell, img);
  @override
  bool shouldRepaint(covariant HelperDronePainter old) => true;
}

/// What a rare gun does to whoever it takes down. Everyone in the match who
/// looks that way sees it. [t] 0..1.
class KillFx {
  final BeamStyle style;
  final Offset at;
  final double size;
  final int seed = math.Random().nextInt(1 << 20);
  final DateTime born = DateTime.now();
  KillFx(this.style, this.at, this.size);
  double get t => DateTime.now().difference(born).inMilliseconds / 1300;
}

class KillFxPainter extends CustomPainter {
  final List<KillFx> list;
  const KillFxPainter(this.list);

  @override
  void paint(Canvas canvas, Size size) {
    for (final k in list) {
      if (k.t < 1) one(canvas, k.style, k.at, k.size, k.t, k.seed);
    }
  }

  static void one(Canvas canvas, BeamStyle style, Offset c, double r, double t, int seed) {
    final rnd = math.Random(seed), out = 1 - math.pow(1 - t, 3).toDouble(), fade = (1 - t).clamp(0.0, 1.0);
    void glow(Offset p, double r, List<Color> colors, [List<double>? stops]) => canvas.drawCircle(p, r, Paint()
      ..blendMode = BlendMode.plus
      ..shader = ui.Gradient.radial(p, r, colors, stops));
    switch (style) {
      case BeamStyle.laser:
        return;
      case BeamStyle.fire: // wings of flame opening upward
        glow(c, r * (.5 + .5 * out), [Color.fromRGBO(255, 236, 190, fade), Color.fromRGBO(255, 120, 20, .7 * fade), const Color(0x00FF3000)], [0, .35, 1]);
        for (var i = 0; i < 84; i++) {
          final side = i.isEven ? 1 : -1, k = (i ~/ 2) / 42, inner = rnd.nextDouble(), tall = rnd.nextDouble(), life = (t * 1.3 - k * .25 - inner * .12).clamp(0.0, 1.0);
          if (life <= 0 || life >= 1) continue;
          final a = -math.pi / 2 + side * (.35 + k * 1.15), d = r * (.25 + 1.25 * k) * (1 - inner * .55) * (1 - math.pow(1 - life, 2)), s = r * (.34 - .18 * k) * (.6 + inner * .6) * (1 - life * .6);
          final p = c + Offset(math.cos(a) * d, math.sin(a) * d - r * (.3 + .7 * tall) * life * life + r * .35 * k * k);
          glow(p, s, [Color.fromRGBO(255, 210, 110, .75 * (1 - life)), Color.fromRGBO(255, 90, 10, .5 * (1 - life)), const Color(0x00FF2000)], [0, .4, 1]);
        }
        for (var i = 0; i < 26; i++) {
          final a = -math.pi * rnd.nextDouble(), d = r * (.4 + rnd.nextDouble() * 1.5) * out;
          canvas.drawCircle(c + Offset(math.cos(a) * d, math.sin(a) * d - r * .3 * t), 1 + rnd.nextDouble() * 2.2, Paint()..color = Color.fromRGBO(255, 190, 90, fade));
        }
      case BeamStyle.storm: // struck from the sky, arcs crawl over the ground
        final flick = math.Random(seed + (t * 22).floor());
        if (t < .55) {
          for (var i = 0; i < 2; i++) {
            bolt(canvas, Offset(c.dx + (flick.nextDouble() - .5) * r, c.dy - r * 5), c, flick, const Color(0xFF4DB8FF), (1 - t / .55), 5 - i * 2.0, rough: .06);
          }
        }
        for (var i = 0; i < 6; i++) {
          final a = flick.nextDouble() * math.pi * 2;
          bolt(canvas, c, c + Offset(math.cos(a), math.sin(a) * .6) * r * (.5 + flick.nextDouble()), flick, const Color(0xFF4DB8FF), .9 * fade, 1.8, rough: .16);
        }
        glow(c, r, [Color.fromRGBO(235, 248, 255, fade), Color.fromRGBO(60, 160, 255, .55 * fade), const Color(0x002080FF)], [0, .3, 1]);
      case BeamStyle.acid: // bursts, eats its way down and boils off
        glow(c, r * (.6 + .7 * out), [Color.fromRGBO(210, 255, 120, .8 * fade), Color.fromRGBO(90, 220, 20, .5 * fade), const Color(0x0030A000)], [0, .4, 1]);
        for (var i = 0; i < 9; i++) {
          // a low green cloud
          final a = rnd.nextDouble() * math.pi * 2, d = r * (.2 + rnd.nextDouble() * .8) * out, s = r * (.35 + .5 * t), p = c + Offset(math.cos(a) * d, math.sin(a) * d * .45 + r * .25 - r * .5 * t);
          canvas.drawCircle(p, s, Paint()..shader = ui.Gradient.radial(p, s, [Color.fromRGBO(120, 200, 40, .34 * fade), const Color(0x0060A010)]));
        }
        for (var i = 0; i < 34; i++) {
          // globs thrown out, then falling and stretching
          final a = rnd.nextDouble() * math.pi * 2, v = .5 + rnd.nextDouble() * 1.3, s = r * (.035 + rnd.nextDouble() * .075) * (1 - t * .5);
          final p = c + Offset(math.cos(a) * r * v * out, math.sin(a) * r * v * .7 * out - r * .35 * out + r * 1.9 * t * t);
          canvas.drawOval(Rect.fromCenter(center: p, width: s * 2, height: s * (2 + 2.6 * t)), Paint()..color = Color.fromRGBO(120, 235, 30, .95 * fade));
          canvas.drawCircle(p - Offset(s * .3, s * .4), s * .38, Paint()..color = Color.fromRGBO(238, 255, 200, .9 * fade));
        }
        for (var i = 0; i < 16; i++) {
          // bubbles rise and pop
          final born = rnd.nextDouble() * .6, life = (t - born) / .35, x = (rnd.nextDouble() - .5) * r * 1.7, s = r * (.04 + rnd.nextDouble() * .08);
          if (life <= 0 || life >= 1) continue;
          canvas.drawCircle(c + Offset(x, r * .5 - r * life * .9), s * (.6 + life), Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.8
            ..color = Color.fromRGBO(200, 255, 120, 1 - life));
        }
      case BeamStyle.dark: // everything is pulled in, then it snaps shut
        final open = t < .7 ? math.sin(t / .7 * math.pi / 2) : math.max(0.0, 1 - (t - .7) / .22), h = r * .52 * open;
        glow(c, r * (.4 + .8 * open), [Color.fromRGBO(170, 90, 255, .85 * open), Color.fromRGBO(90, 20, 200, .4 * open), const Color(0x00400090)], [0, .45, 1]);
        for (var i = 0; i < 70; i++) {
          final life = (rnd.nextDouble() + t * 1.7) % 1, a = rnd.nextDouble() * math.pi * 2 + life * 5, d = r * 1.7 * (1 - life);
          if (d < h * .8) continue;
          final p = c + Offset(math.cos(a) * d, math.sin(a) * d * .8), q = c + Offset(math.cos(a - .16) * d * 1.05, math.sin(a - .16) * d * .84);
          canvas.drawLine(p, q, Paint()
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 2
            ..color = Color.fromRGBO(200, 150, 255, life * open));
        }
        canvas.drawCircle(c, h, Paint()..color = const Color(0xFF04010A));
        canvas.drawCircle(c, h, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = Color.fromRGBO(214, 170, 255, open));
        if (t > .85) {
          final s = (t - .85) / .15;
          canvas.drawCircle(c, r * 2 * s, Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 6 * (1 - s) + 1
            ..color = Color.fromRGBO(190, 130, 255, 1 - s));
        }
    }
  }

  @override
  bool shouldRepaint(covariant KillFxPainter old) => true;
}

/// Smoke, flash or pulse bursting where it landed, seen by the thrower.
void paintBurst(Canvas canvas, Size size, Gear g, Offset c, double r, double t, int seed) {
  final rnd = math.Random(seed), out = 1 - math.pow(1 - t, 3).toDouble();
  switch (g) {
    case Gear.smoke:
      for (var i = 0; i < 26; i++) {
        final a = rnd.nextDouble() * math.pi * 2, d = r * rnd.nextDouble() * 1.1 * out, born = rnd.nextDouble() * .25;
        final life = ((t - born) / (1 - born)).clamp(0.0, 1.0), s = r * (.25 + .55 * life + rnd.nextDouble() * .2), v = 150 + rnd.nextInt(60);
        final p = c + Offset(math.cos(a) * d, math.sin(a) * d * .5 - r * .55 * life);
        canvas.drawCircle(p, s, Paint()..shader = ui.Gradient.radial(p, s, [Color.fromRGBO(v, v, v + 3, .5 * math.min(1, life * 8) * (1 - life * life)), Color.fromRGBO(v, v, v + 3, 0)]));
      }
    case Gear.flash:
      if (t < .5) {
        final f = 1 - t / .5;
        canvas.drawRect(Offset.zero & size, Paint()..color = Color.fromRGBO(255, 255, 250, .55 * f * f));
        canvas.drawCircle(c, r * (1 + t), Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(c, r * (1 + t), [Color.fromRGBO(255, 255, 255, f), Color.fromRGBO(255, 250, 220, .5 * f), const Color(0x00FFFFFF)], [0, .3, 1]));
      }
    default: // pulse
      final f = 1 - t, flick = math.Random(seed + (t * 24).floor());
      canvas.drawOval(Rect.fromCenter(center: c, width: r * 5 * out, height: r * 2.2 * out), Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7 * f + 1
        ..color = Color.fromRGBO(90, 185, 255, f));
      canvas.drawCircle(c, r, Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(c, r, [Color.fromRGBO(200, 235, 255, f), Color.fromRGBO(40, 130, 255, .5 * f), const Color(0x000060FF)], [0, .3, 1]));
      for (var i = 0; i < 7; i++) {
        final a = flick.nextDouble() * math.pi * 2;
        bolt(canvas, c, c + Offset(math.cos(a), math.sin(a) * .6) * r * (1 + flick.nextDouble()), flick, const Color(0xFF5CC0FF), f, 1.8, rough: .15);
      }
  }
}

/// The items carried into the fight, opened with one touch.
class GearTray extends StatelessWidget {
  final bool open, ready;
  final Gear? picked;
  final Map<Gear, int> items;
  final VoidCallback onToggle;
  final ValueChanged<Gear> onPick;
  final bool mirror; // on the right side of the screen it opens to the left
  const GearTray({super.key, this.mirror = false, required this.open, required this.ready, required this.items, required this.onToggle, required this.onPick, this.picked});

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, textDirection: mirror ? TextDirection.rtl : TextDirection.ltr, children: [
        HudButton(
          size: 50,
          ring: const Color(0xDDFFFFFF),
          active: open,
          onTap: onToggle,
          child: Icon(open ? Icons.close : Icons.backpack_outlined, color: ready ? kHudWhite : kHudDim, size: 24),
        ),
        if (open) ...[
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: const Color(0xCC0E1318), borderRadius: BorderRadius.circular(8)),
            child: Row(mainAxisSize: MainAxisSize.min, textDirection: TextDirection.ltr, children: [
              for (final e in items.entries)
                GestureDetector(
                  key: ValueKey(e.key),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onPick(e.key),
                  child: Container(
                    width: 50,
                    height: 54,
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    decoration: BoxDecoration(
                      color: e.key == picked ? const Color(0x66FFC44D) : const Color(0x22FFFFFF),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: e.key == picked ? kHudGold : Colors.transparent, width: 1.5),
                    ),
                    child: Stack(children: [
                      Positioned.fill(child: Padding(padding: const EdgeInsets.fromLTRB(4, 3, 4, 8), child: Image.asset(e.key.image, fit: BoxFit.contain))),
                      Positioned(right: 4, bottom: 0, child: Text('${e.value}', style: teko(17).copyWith(height: 1.1, shadows: const [Shadow(color: Colors.black, blurRadius: 4)]))),
                    ]),
                  ),
                ),
            ]),
          ),
        ],
      ]);
}
