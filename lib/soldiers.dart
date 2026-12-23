import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'fx.dart';

/// A rendered soldier opponent for SOLO practice. Like the drones it stays
/// in front of the player; it starts close and still, and with every kill
/// the next one stands further away and moves (walks) more.
class Soldier {
  final int id;
  final double baseX, baseY, ampX, freq, phase;
  final double heightF; // fraction of screen height
  int hp;
  final int maxHp;
  final double damage, fireEvery, chargeTime;
  double fireIn;
  double charge = -1;
  double flash = 0, hitFlash = 0, enter = 0, deadT = -1;
  final double enterFrom;
  double x = 0, vx = 0; // current offset (degrees) and its speed
  Soldier({
    required this.id,
    required this.baseX,
    required this.baseY,
    required this.ampX,
    required this.freq,
    required this.phase,
    required this.heightF,
    required this.hp,
    required this.damage,
    required this.fireEvery,
    required this.chargeTime,
    required this.fireIn,
    required this.enterFrom,
  }) : maxHp = hp;
  bool get alive => deadT < 0;
}

class SoldierDrill {
  static const aspect = 0.747; // sprite width / height (from the renders)
  final _rng = math.Random();
  final List<Soldier> soldiers = [];
  int level = 0, killed = 0;
  double hp = 100, banner = 0;
  double _t = 0, _spawnIn = 1.0, _sinceHit = 99;
  int _ids = 0;
  double? _anchorH, _anchorP;

  int get _wanted => killed >= 16 ? 3 : (killed >= 7 ? 2 : 1);

  void tick(double dt, double heading, double pitch, void Function(Soldier s) onShot) {
    _t += dt;
    _sinceHit += dt;
    banner = math.max(0, banner - dt);
    _anchorH ??= heading;
    _anchorP ??= pitch.clamp(-25.0, 25.0);
    var dh = (heading - _anchorH!) % 360;
    if (dh > 180) dh -= 360;
    final k = math.min(1.0, dt * 1.1);
    _anchorH = (_anchorH! + dh * k + 360) % 360;
    _anchorP = _anchorP! + (pitch.clamp(-25.0, 25.0) - _anchorP!) * k;
    if (_sinceHit > 4) hp = math.min(100, hp + dt * 4);

    if (soldiers.where((s) => s.alive).length < _wanted) {
      _spawnIn -= dt;
      if (_spawnIn <= 0) {
        _spawn();
        _spawnIn = 1.4;
      }
    }
    for (final s in soldiers) {
      if (!s.alive) {
        s.deadT += dt;
        continue;
      }
      s.enter = math.min(1, s.enter + dt / 1.3);
      s.hitFlash = math.max(0, s.hitFlash - dt * 4);
      s.flash = math.max(0, s.flash - dt * 5);
      final e = Curves.easeOutCubic.transform(s.enter);
      final nx = s.baseX + s.ampX * math.sin(_t * s.freq + s.phase) + (1 - e) * s.enterFrom * 40;
      s.vx = dt > 0 ? (nx - s.x) / dt : 0;
      s.x = nx;
      if (s.enter < 1) continue;
      if (s.charge >= 0) {
        s.charge += dt / s.chargeTime;
        if (s.charge >= 1) {
          s.charge = -1;
          s.flash = 1;
          s.fireIn = s.fireEvery * (0.8 + _rng.nextDouble() * 0.4);
          _sinceHit = 0;
          onShot(s);
        }
      } else {
        s.fireIn -= dt;
        if (s.fireIn <= 0) s.charge = 0;
      }
    }
    soldiers.removeWhere((s) => !s.alive && s.deadT > 1.0);
  }

  void _spawn() {
    final lvl = killed;
    level = lvl + 1;
    banner = 1.8;
    final side = soldiers.where((s) => s.alive).isEmpty ? 0.0 : (_rng.nextBool() ? 1.0 : -1.0);
    soldiers.add(Soldier(
      id: _ids++,
      baseX: side * 12 + (_rng.nextDouble() - 0.5) * math.min(14, lvl * 1.5),
      baseY: -2,
      ampX: math.min(16.0, lvl * 1.6),
      freq: 0.3 + math.min(0.7, lvl * 0.05),
      phase: _rng.nextDouble() * 6.28,
      heightF: math.max(0.32, 0.9 / (1 + lvl * 0.14)),
      hp: 50 + lvl * 4,
      damage: math.min(9.0, 4 + lvl * 0.35),
      fireEvery: math.max(2.4, 5.5 - lvl * 0.2),
      chargeTime: math.max(0.7, 1.3 - lvl * 0.04),
      fireIn: 2.5 + _rng.nextDouble() * 1.5,
      enterFrom: _rng.nextBool() ? 1 : -1,
    ));
  }

  Rect? rectOf(Soldier s, Size size, double heading, double pitch) {
    if (_anchorH == null) return null;
    final y = s.baseY + math.sin(_t * 1.3 + s.phase) * 0.15;
    var c = worldToScreen(size, _anchorH! + s.x, _anchorP! + y, heading, pitch);
    final h = size.height * s.heightF;
    final w = h * aspect;
    if (s.enter >= 1) {
      c = Offset(c.dx.clamp(w * 0.6, size.width - w * 0.6), c.dy.clamp(size.height * 0.35, size.height * 0.6));
    }
    return Rect.fromCenter(center: c, width: w, height: h);
  }

  /// Chest of the soldier: where its laser comes from.
  Offset? chestOf(Soldier s, Size size, double heading, double pitch) {
    final r = rectOf(s, size, heading, pitch);
    return r == null ? null : Offset(r.center.dx, r.top + r.height * 0.32);
  }

  /// The soldier under a point, and whether it's a headshot.
  ({Soldier s, bool head})? at(Offset p, Size size, double heading, double pitch) {
    for (final s in soldiers.reversed) {
      if (!s.alive || s.enter < 0.6) continue;
      final r = rectOf(s, size, heading, pitch);
      if (r == null) continue;
      final head = Rect.fromCenter(center: Offset(r.center.dx, r.top + r.height * 0.1), width: r.width * 0.32, height: r.height * 0.14);
      if (head.contains(p)) return (s: s, head: true);
      final body = Rect.fromLTWH(r.left + r.width * 0.22, r.top + r.height * 0.17, r.width * 0.56, r.height * 0.8);
      if (body.contains(p)) return (s: s, head: false);
    }
    return null;
  }
}

class SoldierPainter extends CustomPainter {
  final SoldierDrill drill;
  final double heading, pitch, t;
  final List<ui.Image> idle, walk;
  SoldierPainter(this.drill, this.heading, this.pitch, this.idle, this.walk, this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final ordered = [...drill.soldiers]..sort((a, b) => a.heightF.compareTo(b.heightF));
    for (final s in ordered) {
      final r = drill.rectOf(s, size, heading, pitch);
      if (r == null) continue;
      final moving = s.vx.abs() > 2.5 && walk.isNotEmpty;
      final frames = moving ? walk : idle;
      if (frames.isEmpty) continue;
      final fps = moving ? 14.0 : 10.0;
      final img = frames[((t * fps).floor() + s.id * 3) % frames.length];
      final src = Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble());
      final alpha = s.alive ? 1.0 : (1 - s.deadT).clamp(0.0, 1.0);
      // contact shadow
      canvas.drawOval(
        Rect.fromCenter(center: Offset(r.center.dx, r.bottom - r.height * 0.02), width: r.width * 0.8, height: r.height * 0.05),
        Paint()
          ..color = Color.fromRGBO(0, 0, 0, 0.35 * alpha)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
      );
      canvas.save();
      if (!s.alive) {
        // falls back and fades
        canvas.translate(r.center.dx, r.bottom);
        canvas.rotate(-0.9 * Curves.easeIn.transform(s.deadT.clamp(0.0, 1.0)) * (s.id.isEven ? 1 : -1));
        canvas.translate(-r.center.dx, -r.bottom);
      }
      // walking right uses the render as is; left is mirrored
      if (moving && s.vx < 0) {
        canvas.translate(r.center.dx, 0);
        canvas.scale(-1, 1);
        canvas.translate(-r.center.dx, 0);
      }
      canvas.drawImageRect(img, src, r, Paint()
        ..filterQuality = FilterQuality.high
        ..color = Color.fromRGBO(255, 255, 255, alpha));
      if (s.hitFlash > 0) {
        canvas.drawImageRect(img, src, r, Paint()..colorFilter = ColorFilter.mode(Color.fromRGBO(255, 60, 60, s.hitFlash * 0.6), BlendMode.srcATop));
      }
      canvas.restore();
      if (!s.alive) continue;
      // laser vest light on the chest: charges red before firing
      final chest = Offset(r.center.dx, r.top + r.height * 0.32);
      final c = s.charge >= 0 ? s.charge : 0.0;
      canvas.drawCircle(chest, r.width * (0.035 + 0.05 * c), Paint()
        ..color = Color.fromRGBO(255, 40, 30, 0.35 + 0.6 * c)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 4 + 10 * c));
      if (s.flash > 0) {
        canvas.drawCircle(chest, r.width * 0.12 * (0.6 + s.flash), Paint()
          ..color = Color.fromRGBO(255, 200, 150, s.flash)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10));
      }
      final top = r.top - 8;
      final bw = r.width * 0.5;
      final br = Rect.fromLTWH(r.center.dx - bw / 2, top - 6, bw, 4);
      canvas.drawRRect(RRect.fromRectAndRadius(br, const Radius.circular(2)), Paint()..color = const Color(0x88000000));
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(br.left, br.top, bw * (s.hp / s.maxHp).clamp(0.0, 1.0), 4), const Radius.circular(2)),
          Paint()..color = s.hp / s.maxHp > 0.35 ? const Color(0xFF3CF2A3) : const Color(0xFFFF4A4A));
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
