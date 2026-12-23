import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'fx.dart';

/// A training drone hovering somewhere around the player, pinned to a
/// compass bearing + elevation so it stays put while the phone moves.
class Drone {
  final int id;
  double bearing, elev, dist;
  double vb, ve;
  int hp;
  final int maxHp;
  double fireIn; // seconds until it starts charging a shot
  double charge = -1; // 0..1 while charging, -1 otherwise
  double hitFlash = 0;
  double deadT = -1; // >= 0 once destroyed
  final double phase;
  Drone({required this.id, required this.bearing, required this.elev, required this.dist, required this.vb, required this.ve, required this.hp, required this.fireIn, required this.phase}) : maxHp = hp;
  bool get alive => deadT < 0;
}

/// Waves of drones for SOLO practice.
class DroneDrill {
  final _rng = math.Random();
  final List<Drone> drones = [];
  int wave = 0;
  int killed = 0;
  double hp = 100;
  double _t = 0;
  double waveBanner = 0; // seconds left to show "WAVE n"
  double _nextWaveIn = 1.5;
  int _ids = 0;

  /// Called every frame. [onShot] fires when a drone shoots the player.
  void tick(double dt, double heading, void Function(Drone d) onShot) {
    _t += dt;
    waveBanner = math.max(0, waveBanner - dt);
    if (drones.where((d) => d.alive).isEmpty) {
      _nextWaveIn -= dt;
      if (_nextWaveIn <= 0) _spawnWave(heading);
    }
    for (final d in drones) {
      if (!d.alive) {
        d.deadT += dt;
        continue;
      }
      d.hitFlash = math.max(0, d.hitFlash - dt * 4);
      d.bearing = (d.bearing + d.vb * dt) % 360;
      d.elev += d.ve * dt;
      if (d.elev > 22 || d.elev < -4) d.ve = -d.ve;
      if (_rng.nextDouble() < dt * 0.25) d.vb = -d.vb;
      if (d.charge >= 0) {
        d.charge += dt / 0.9;
        if (d.charge >= 1) {
          d.charge = -1;
          d.fireIn = 2.5 + _rng.nextDouble() * 3.5 - math.min(1.5, wave * 0.15);
          onShot(d);
        }
      } else {
        d.fireIn -= dt;
        if (d.fireIn <= 0) d.charge = 0;
      }
    }
    drones.removeWhere((d) => !d.alive && d.deadT > 1.2);
  }

  void _spawnWave(double heading) {
    wave++;
    waveBanner = 2.2;
    _nextWaveIn = 2.5;
    final n = math.min(7, 1 + wave);
    for (var i = 0; i < n; i++) {
      drones.add(Drone(
        id: _ids++,
        bearing: (heading + (_rng.nextDouble() - 0.5) * (wave < 2 ? 60 : 160) + 360) % 360,
        elev: 2 + _rng.nextDouble() * 14,
        dist: 4 + _rng.nextDouble() * 5,
        vb: (_rng.nextBool() ? 1 : -1) * (4 + _rng.nextDouble() * (4 + wave * 1.5)),
        ve: (_rng.nextDouble() - 0.5) * 4,
        hp: 30 + wave * 6,
        fireIn: 3 + _rng.nextDouble() * 4,
        phase: _rng.nextDouble() * 10,
      ));
    }
  }

  /// Screen rect of a drone (null if behind the player).
  Rect? rectOf(Drone d, Size size, double heading, double pitch) {
    var diff = (d.bearing - heading) % 360;
    if (diff > 180) diff -= 360;
    if (diff.abs() > 100) return null;
    final c = worldToScreen(size, d.bearing, d.elev + math.sin(_t * 2 + d.phase) * 0.6, heading, pitch);
    final w = size.width * 0.2 * (5 / d.dist);
    return Rect.fromCenter(center: c, width: w, height: w * 0.33);
  }

  /// The live drone under a screen point, if any.
  Drone? at(Offset p, Size size, double heading, double pitch) {
    Drone? best;
    var bestD = double.infinity;
    for (final d in drones) {
      if (!d.alive) continue;
      final r = rectOf(d, size, heading, pitch);
      if (r == null) continue;
      final hit = r.inflate(r.width * 0.05);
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

/// Draws the drones, their charge-up warning, health bars and red markers
/// pointing at drones that are off screen.
class DronePainter extends CustomPainter {
  final DroneDrill drill;
  final double heading, pitch;
  final ui.Image? img0, img1;
  final double t;
  DronePainter(this.drill, this.heading, this.pitch, this.img0, this.img1, this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final ordered = [...drill.drones]..sort((a, b) => b.dist.compareTo(a.dist));
    for (final d in ordered) {
      final r = drill.rectOf(d, size, heading, pitch);
      if (r == null || r.right < 0 || r.left > size.width || r.bottom < 0 || r.top > size.height) {
        if (d.alive) _edgeMarker(canvas, size, d);
        continue;
      }
      if (!d.alive) {
        ExplosionPainter((d.deadT / 1.2).clamp(0.0, 1.0), r.center, r.width * 0.45, d.id * 7919).paint(canvas, size);
        continue;
      }
      final img = ((t * 30).floor() + d.id) % 2 == 0 ? img0 : img1;
      // soft shadow glow under it so it reads against bright walls
      canvas.drawOval(r.inflate(r.width * 0.06).shift(Offset(0, r.height * 0.9)), Paint()
        ..color = const Color(0x33000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10));
      if (img != null) {
        final src = Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble());
        final dst = Rect.fromCenter(center: r.center, width: r.width, height: r.width * img.height / img.width);
        canvas.save();
        canvas.translate(dst.center.dx, dst.center.dy);
        canvas.rotate(math.sin(t * 1.7 + d.phase) * 0.06 + d.vb * 0.004);
        canvas.translate(-dst.center.dx, -dst.center.dy);
        canvas.drawImageRect(img, src, dst, Paint()..filterQuality = FilterQuality.medium);
        if (d.hitFlash > 0) {
          canvas.drawImageRect(img, src, dst, Paint()..colorFilter = ColorFilter.mode(Color.fromRGBO(255, 255, 255, d.hitFlash * 0.7), BlendMode.srcATop));
        }
        canvas.restore();
      }
      // red marker above, like the reference
      final top = r.center.dy - r.width * 0.25;
      final tri = Path()
        ..moveTo(r.center.dx - 7, top - 14)
        ..lineTo(r.center.dx + 7, top - 14)
        ..lineTo(r.center.dx, top - 4)
        ..close();
      canvas.drawPath(tri, Paint()..color = const Color(0xFFFF2E3A));
      // health
      if (d.hp < d.maxHp) {
        final bw = r.width * 0.4;
        final br = Rect.fromLTWH(r.center.dx - bw / 2, top - 22, bw, 4);
        canvas.drawRect(br, Paint()..color = const Color(0x88000000));
        canvas.drawRect(Rect.fromLTWH(br.left, br.top, bw * d.hp / d.maxHp, 4), Paint()..color = const Color(0xFF3CF2A3));
      }
      // charging a shot: growing red ring on the eye
      if (d.charge >= 0) {
        final eye = r.center.translate(0, r.height * 0.05);
        canvas.drawCircle(eye, r.width * 0.06 + r.width * 0.12 * (1 - d.charge), Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = Color.fromRGBO(255, 40, 40, 0.4 + 0.6 * d.charge));
        canvas.drawCircle(eye, r.width * 0.05 * d.charge + 3, Paint()
          ..color = const Color(0xFFFF2E2E)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
      }
    }
  }

  void _edgeMarker(Canvas canvas, Size size, Drone d) {
    var diff = (d.bearing - heading) % 360;
    if (diff > 180) diff -= 360;
    final left = diff < 0;
    final y = (size.height / 2 - (d.elev - pitch) * size.height / kVFov).clamp(60.0, size.height - 60);
    final x = left ? 26.0 : size.width - 26;
    final p = Path();
    if (left) {
      p
        ..moveTo(x - 10, y)
        ..lineTo(x + 6, y - 11)
        ..lineTo(x + 6, y + 11);
    } else {
      p
        ..moveTo(x + 10, y)
        ..lineTo(x - 6, y - 11)
        ..lineTo(x - 6, y + 11);
    }
    p.close();
    canvas.drawPath(p, Paint()..color = d.charge >= 0 ? const Color(0xFFFF2E3A) : const Color(0xCCFF2E3A));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
