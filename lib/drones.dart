import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'fx.dart';

/// Where the barrel's muzzle is inside the drone sprite (fractions).
const _muzzle = Offset(0.4044, 0.9044);
const _spriteAspect = 204 / 658;

/// A training drone with a gun. It lives in front of the player: it is
/// pinned to the world for small phone movements, but follows the view
/// slowly so it never ends up behind you.
class Drone {
  final int id;
  final double baseX, baseY; // degrees from the view anchor
  final double ampX, ampY, freq, phase;
  final double sizeF; // screen-width fraction
  int hp;
  final int maxHp;
  final double damage;
  final double fireEvery, chargeTime;
  double fireIn;
  double charge = -1; // 0..1 while the barrel heats up
  double flash = 0; // muzzle flash after a shot
  double hitFlash = 0;
  double enter = 0; // 0..1 flying in
  double deadT = -1;
  final double enterFrom;
  Drone({
    required this.id,
    required this.baseX,
    required this.baseY,
    required this.ampX,
    required this.ampY,
    required this.freq,
    required this.phase,
    required this.sizeF,
    required this.hp,
    required this.damage,
    required this.fireEvery,
    required this.chargeTime,
    required this.fireIn,
    required this.enterFrom,
  }) : maxHp = hp;
  bool get alive => deadT < 0;
}

/// SOLO practice: one big, almost still drone to start; every kill makes the
/// next one a bit smaller, faster and livelier, always staying on screen.
class DroneDrill {
  final _rng = math.Random();
  final List<Drone> drones = [];
  int wave = 0; // current level (1-based once started)
  int killed = 0;
  double hp = 100;
  double _t = 0;
  double waveBanner = 0;
  double _spawnIn = 1.2;
  double _sinceHit = 99;
  int _ids = 0;
  double? _anchorH, _anchorP;

  int get _wanted => killed >= 14 ? 3 : (killed >= 6 ? 2 : 1);

  void tick(double dt, double heading, double pitch, void Function(Drone d) onShot) {
    _t += dt;
    _sinceHit += dt;
    waveBanner = math.max(0, waveBanner - dt);
    // the drones' frame of reference trails the camera
    _anchorH ??= heading;
    _anchorP ??= pitch.clamp(-20.0, 30.0);
    var dh = (heading - _anchorH!) % 360;
    if (dh > 180) dh -= 360;
    final k = math.min(1.0, dt * 1.1);
    _anchorH = (_anchorH! + dh * k + 360) % 360;
    _anchorP = _anchorP! + (pitch.clamp(-20.0, 30.0) - _anchorP!) * k;

    // slow regeneration when not under fire
    if (_sinceHit > 4) hp = math.min(100, hp + dt * 4);

    final alive = drones.where((d) => d.alive).length;
    if (alive < _wanted) {
      _spawnIn -= dt;
      if (_spawnIn <= 0) {
        _spawn();
        _spawnIn = 1.4;
      }
    }
    for (final d in drones) {
      if (!d.alive) {
        d.deadT += dt;
        continue;
      }
      d.enter = math.min(1, d.enter + dt / 1.1);
      d.hitFlash = math.max(0, d.hitFlash - dt * 4);
      d.flash = math.max(0, d.flash - dt * 5);
      if (d.enter < 1) continue;
      if (d.charge >= 0) {
        d.charge += dt / d.chargeTime;
        if (d.charge >= 1) {
          d.charge = -1;
          d.flash = 1;
          d.fireIn = d.fireEvery * (0.8 + _rng.nextDouble() * 0.4);
          _sinceHit = 0;
          onShot(d);
        }
      } else {
        d.fireIn -= dt;
        if (d.fireIn <= 0) d.charge = 0;
      }
    }
    drones.removeWhere((d) => !d.alive && d.deadT > 1.2);
  }

  void _spawn() {
    final lvl = killed; // 0 = first drone
    wave = lvl + 1;
    waveBanner = 1.8;
    final side = drones.where((d) => d.alive).isEmpty ? 0.0 : (_rng.nextBool() ? 1.0 : -1.0);
    drones.add(Drone(
      id: _ids++,
      baseX: side * 10 + (_rng.nextDouble() - 0.5) * math.min(16, lvl * 1.6),
      baseY: 3 + _rng.nextDouble() * math.min(6, 1 + lvl * 0.5),
      ampX: math.min(14.0, lvl * 1.4),
      ampY: math.min(5.0, lvl * 0.5),
      freq: 0.35 + math.min(0.9, lvl * 0.06),
      phase: _rng.nextDouble() * 6.28,
      sizeF: math.max(0.13, 0.46 / (1 + lvl * 0.16)),
      hp: 40 + lvl * 4,
      damage: math.min(9.0, 4 + lvl * 0.35),
      fireEvery: math.max(2.4, 5.5 - lvl * 0.2),
      chargeTime: math.max(0.7, 1.3 - lvl * 0.04),
      fireIn: 2.5 + _rng.nextDouble() * 1.5,
      enterFrom: _rng.nextBool() ? 1 : -1,
    ));
  }

  /// Screen rect of a drone's sprite.
  Rect? rectOf(Drone d, Size size, double heading, double pitch) {
    if (_anchorH == null) return null;
    final e = Curves.easeOutCubic.transform(d.enter);
    final x = d.baseX + d.ampX * math.sin(_t * d.freq + d.phase) + (1 - e) * d.enterFrom * 45;
    final y = d.baseY + d.ampY * math.sin(_t * d.freq * 1.3 + d.phase * 2) + math.sin(_t * 2.1 + d.phase) * 0.4;
    var c = worldToScreen(size, _anchorH! + x, _anchorP! + y, heading, pitch);
    final w = size.width * d.sizeF;
    // always keep it on screen
    if (e >= 1) {
      c = Offset(
        c.dx.clamp(w * 0.55, size.width - w * 0.55),
        c.dy.clamp(size.height * 0.18, size.height * 0.62),
      );
    }
    return Rect.fromCenter(center: c, width: w, height: w * _spriteAspect);
  }

  Offset? muzzleOf(Drone d, Size size, double heading, double pitch) {
    final r = rectOf(d, size, heading, pitch);
    if (r == null) return null;
    return Offset(r.left + r.width * _muzzle.dx, r.top + r.height * _muzzle.dy);
  }

  Drone? at(Offset p, Size size, double heading, double pitch) {
    Drone? best;
    var bestD = double.infinity;
    for (final d in drones) {
      if (!d.alive || d.enter < 0.6) continue;
      final r = rectOf(d, size, heading, pitch);
      if (r == null) continue;
      // body + rotors: a bit taller than the sprite's thin strip
      final hit = Rect.fromCenter(center: r.center, width: r.width * 0.92, height: r.height * 1.35);
      if (!hit.contains(p)) continue;
      final dd = (r.center - p).distance;
      if (dd < bestD) {
        bestD = dd;
        best = d;
      }
    }
    return best;
  }
}

class DronePainter extends CustomPainter {
  final DroneDrill drill;
  final double heading, pitch;
  final ui.Image? img0, img1;
  final double t;
  DronePainter(this.drill, this.heading, this.pitch, this.img0, this.img1, this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final ordered = [...drill.drones]..sort((a, b) => a.sizeF.compareTo(b.sizeF));
    for (final d in ordered) {
      final r = drill.rectOf(d, size, heading, pitch);
      if (r == null) continue;
      if (!d.alive) {
        ExplosionPainter((d.deadT / 1.2).clamp(0.0, 1.0), r.center, r.width * 0.4, d.id * 7919 + 3).paint(canvas, size);
        continue;
      }
      final img = ((t * 30).floor() + d.id) % 2 == 0 ? img0 : img1;
      // shadow so it separates from bright walls
      canvas.drawOval(
        Rect.fromCenter(center: r.center.translate(0, r.height * 1.4), width: r.width * 0.6, height: r.height * 0.35),
        Paint()
          ..color = const Color(0x30000000)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
      );
      canvas.save();
      canvas.translate(r.center.dx, r.center.dy);
      canvas.rotate(math.sin(t * 1.7 + d.phase) * 0.04);
      canvas.translate(-r.center.dx, -r.center.dy);
      if (img != null) {
        final src = Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble());
        canvas.drawImageRect(img, src, r, Paint()..filterQuality = FilterQuality.high);
        if (d.hitFlash > 0) {
          canvas.drawImageRect(img, src, r, Paint()..colorFilter = ColorFilter.mode(Color.fromRGBO(255, 255, 255, d.hitFlash * 0.75), BlendMode.srcATop));
        }
      }
      final m = Offset(r.left + r.width * _muzzle.dx, r.top + r.height * _muzzle.dy);
      // barrel heating up before a shot: the player has time to move
      if (d.charge >= 0) {
        final c = d.charge;
        canvas.drawCircle(m, r.width * (0.02 + 0.05 * c),
            Paint()
              ..color = Color.fromRGBO(255, 40, 30, 0.35 + 0.6 * c)
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, 4 + 10 * c));
        canvas.drawCircle(m, r.width * 0.1 * (1 - c) + 4,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2
              ..color = Color.fromRGBO(255, 80, 60, 0.8 * c));
      }
      if (d.flash > 0) {
        canvas.drawCircle(m, r.width * 0.08 * (0.6 + d.flash),
            Paint()
              ..color = Color.fromRGBO(255, 200, 150, d.flash)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8));
      }
      canvas.restore();
      // health bar + red marker above
      final top = r.top - 10;
      final bw = r.width * 0.36;
      final br = Rect.fromLTWH(r.center.dx - bw / 2, top - 6, bw, 4);
      canvas.drawRRect(RRect.fromRectAndRadius(br, const Radius.circular(2)), Paint()..color = const Color(0x88000000));
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(br.left, br.top, bw * (d.hp / d.maxHp).clamp(0.0, 1.0), 4), const Radius.circular(2)),
          Paint()..color = d.hp / d.maxHp > 0.35 ? const Color(0xFF3CF2A3) : const Color(0xFFFF4A4A));
      final tri = Path()
        ..moveTo(r.center.dx - 6, top - 20)
        ..lineTo(r.center.dx + 6, top - 20)
        ..lineTo(r.center.dx, top - 11)
        ..close();
      canvas.drawPath(tri, Paint()..color = const Color(0xFFFF2E3A));
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
