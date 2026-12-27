import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'drone_data.dart';
import 'light.dart';
import 'orders.dart';
import 'props.dart';
import 'world.dart';

enum DroneKind { quad, heavy, boss }

/// An enemy drone with a place in the room: a direction and a distance. The
/// phone turns, the drone stays.
class Drone {
  final int id;
  final DroneKind kind;
  int hp;
  final int maxHp;
  final double damage, fireEvery, chargeTime, agility, minDist;
  final int burst;

  double yaw, elev, dist; // where it is
  double toYaw, toElev, toDist; // where it is heading
  double vYaw = 0, vElev = 0, vDist = 0;
  double moveIn = 0;
  double fireIn;
  double charge = -1; // 0..1 while the shot builds up
  int burstLeft = 0;
  double flash = 0, hitFlash = 0, stagger = 0, age = 0, deadT = -1;
  bool warned = false; // its charge-up sound has started
  bool coming = false; // flying round to where the player turned
  double nose = 0; // which way it faces, degrees off the player

  Drone({
    required this.id,
    required this.kind,
    required this.hp,
    required this.damage,
    required this.fireEvery,
    required this.chargeTime,
    required this.agility,
    required this.minDist,
    required this.burst,
    required this.yaw,
    required this.elev,
    required this.dist,
    required this.fireIn,
  })  : maxHp = hp,
        toYaw = yaw,
        toElev = elev,
        toDist = dist;

  bool get alive => deadT < 0;
  DroneSprite get sprite => droneSprites[kind == DroneKind.quad ? 'quad' : 'heavy']!;

  /// Real size of the whole sprite frame, metres.
  double get metres => switch (kind) { DroneKind.quad => 1.25, DroneKind.heavy => 1.75, DroneKind.boss => 3.6 };
}

/// What a grenade does [metres] from where it went off.
int blastDamage(double metres) => metres >= 4.5 ? 0 : (260 * math.pow(1 - metres / 4.5, .7)).round().clamp(40, 260);

enum LookHint { left, right, up, down }

/// SOLO: endless waves. Drones appear far away, around the player, and work
/// their way closer. Every wave brings more of them, tougher and faster ones,
/// and every fifth wave a boss.
class DroneDrill {
  static const maxHp = 444.0;

  final math.Random _rng;
  DroneDrill([int? seed, this.small = false, this.orders, this.mercy = 1]) : _rng = math.Random(seed);

  /// A mission of the campaign; null: endless waves.
  final Orders? orders;
  final double mercy;
  int get level => orders == null ? wave : orders!.level + (wave - 1) ~/ 2;
  bool get over => orders != null && wave >= orders!.waves.length && _toSpawn == 0 && !_bossDue && !drones.any((d) => d.alive);
  int get toGo {
    final o = orders;
    if (o == null) return 0;
    final later = [for (var i = wave; i < o.waves.length; i++) o.waves[i]].fold(0, (a, n) => a + n);
    return later + _toSpawn + drones.where((d) => d.alive).length + (_bossDue || (o.boss && wave < o.waves.length) ? 1 : 0);
  }
  Drone? get boss => drones.where((d) => d.kind == DroneKind.boss && d.alive).firstOrNull;

  /// Small room: they appear and stay closer, in front of the real walls.
  final bool small;

  /// Degrees to each side of the fight's middle they ever go: the player has
  /// to move the phone, not spin around. The middle follows the player's turns.
  static const reach = 34.0;
  final _middle = Front();
  double? get _front => _middle.yaw;
  double? get front => _front;

  final List<Drone> drones = [];
  int wave = 0, killed = 0;
  double hp = maxHp;
  double waveBanner = 0;
  int _toSpawn = 0;
  bool _bossDue = false, _called = false;
  double _spawnIn = 0, _nextWaveIn = 1.5, _t = 0;
  int _ids = 0;

  bool get bossWave => orders == null ? wave > 0 && wave % 5 == 0 : orders!.boss && wave == orders!.waves.length;
  static int countFor(int w) => math.min(18, 2 + (w * .8).floor());

  /// Survival: many small fast ones at once.
  bool get swarm => orders == null && wave % 5 == 3;

  /// Survival: every enemy aims this much longer (an upgrade of the player).
  double calm = 1;

  /// Survival: between two waves.
  bool get resting => orders == null && wave > 0 && _toSpawn == 0 && !_bossDue && !drones.any((d) => d.alive);
  static int togetherFor(int w) => math.min(4, 1 + w ~/ 3);
  static double damageFor(int w) => math.min(25.0, 6 + (w - 1) * .95);

  void tick(double dt, WorldView view, void Function(Drone d) onShot) {
    _t += dt;
    if (_middle.follow(view, dt)) _come();
    if (_middle.alone(view, dt, [for (final d in drones) if (d.alive) d.coming ? d.toYaw : d.yaw])) _gather(view);
    waveBanner = math.max(0, waveBanner - dt);
    final alive = drones.where((d) => d.alive).length;

    if (_toSpawn == 0 && !_bossDue && alive == 0) {
      if (!over) _nextWaveIn -= dt;
      if (_nextWaveIn <= 0) {
        if (wave > 0) hp = math.min(maxHp, hp + (orders == null ? 70 : 45)); // a breather between waves
        wave++;
        waveBanner = 2.6;
        _toSpawn = orders == null ? (countFor(wave) * (swarm ? 1.6 : 1)).round() : orders!.waves[wave - 1];
        _called = false;
        _bossDue = bossWave;
        _spawnIn = 1.2;
        _nextWaveIn = 2.2;
      }
    } else if ((_toSpawn > 0 || _bossDue) && alive < (orders?.together ?? togetherFor(wave) + (swarm ? 2 : 0) + (wave >= 20 ? 1 : 0))) {
      _spawnIn -= dt;
      if (_spawnIn <= 0) {
        _spawn(view);
        _spawnIn = math.max(.7, 1.8 - level * .06);
      }
    }

    final look = _front! + angleDiff(view.yaw, _front!);
    for (final d in drones) {
      d.age += dt;
      if (!d.alive) {
        d.deadT += dt;
        continue;
      }
      _move(d, dt, look);
      // nobody shoots the player in the back
      if (!d.coming && angleDiff(d.yaw, view.yaw).abs() < 60) _attack(d, dt, onShot);
    }
    drones.removeWhere((d) => !d.alive && d.deadT > 1.3);
  }

  /// Drones near a grenade that went off [dist] metres away in a direction.
  List<(Drone, int)> blast(double yaw, double elev, double dist) {
    V3 at(double y, double e, double d) {
      const k = math.pi / 180;
      return V3(math.sin(y * k) * math.cos(e * k), math.sin(e * k), math.cos(y * k) * math.cos(e * k)) * d;
    }

    final c = at(yaw, elev, dist);
    return [
      for (final d in drones)
        if (d.alive)
          if (blastDamage((at(d.yaw, d.elev, d.dist) - c).length) case final v when v > 0) (d, v),
    ];
  }

  /// Whether a shot at [p] lands on the drone's eye.
  bool onEye(Drone d, Offset p, WorldView view) {
    final pl = placeOf(d, view);
    return pl != null && pl.toLocal(p).distance <= math.max(9.0, pl.width * .075);
  }

  void _spawn(WorldView view) {
    final boss = _bossDue;
    if (boss) {
      _bossDue = false;
    } else {
      _toSpawn--;
    }
    final w = level;
    final heavy = !boss && !swarm && w >= 3 && _rng.nextDouble() < math.min(.6, .2 + w * .035);
    // the first one is in front of you; later ones a little to the side of
    // where you look, never past [reach]
    var side = (_rng.nextDouble() * 2 - 1) * (_ids == 0 && wave == 1 ? 8 : 28);
    if (boss) side = 0;
    final off = (angleDiff(view.yaw, _front!) + side).clamp(-reach, reach);
    final hpBase = (26 + (orders == null ? math.min(w, 12) * 5.0 + math.max(0, w - 12) * 3.0 : w * 5.0)) * (swarm ? .5 : 1);
    drones.add(Drone(
      id: _ids++,
      kind: boss ? DroneKind.boss : (heavy ? DroneKind.heavy : DroneKind.quad),
      hp: (hpBase * (boss ? 9 : (heavy ? 2.1 : 1))).round(),
      damage: (damageFor(w) + (orders == null && w > 21 ? math.min(15.0, (w - 21) * .5) : 0)) * (heavy ? 1.25 : swarm ? .6 : 1) * (orders?.hurt ?? 1) * mercy,
      fireEvery: math.max(1.5, 4.2 - w * .14) * (heavy ? 1.2 : 1),
      chargeTime: math.max(.55, 1.25 - w * .03) * (boss ? 1.2 : 1) * calm,
      agility: math.min(2.4, .8 + w * .09) * (boss ? .5 : (heavy ? .75 : 1)),
      minDist: small ? (boss ? 3.6 : math.max(2.1, 3.2 - w * .08)) : (boss ? 6 : math.max(2.6, 5.5 - w * .15)),
      burst: boss ? 3 : 1,
      yaw: _front! + off,
      elev: 5 + _rng.nextDouble() * 16,
      dist: small ? (boss ? 8 : 5.5 + _rng.nextDouble() * 1.5) : (boss ? 20 : 13 + _rng.nextDouble() * 5),
      fireIn: 2.4 + _rng.nextDouble() * 1.6,
    ));
  }

  /// The player turned away: everyone alive flies round to the new middle, the
  /// short way, and holds fire until it is there.
  void _come() {
    for (final d in drones) {
      if (!d.alive) continue;
      final off = angleDiff(d.yaw, _front!);
      d.yaw = _front! + off;
      if (off.abs() <= reach) {
        d.toYaw = d.yaw;
        continue;
      }
      d.coming = true;
      d.toYaw = _front! + off.sign * (6 + _rng.nextDouble() * 20);
      d.toDist = math.max(d.dist, d.minDist);
      d.moveIn = 6;
      d.charge = -1;
      d.fireIn = 1.2 + _rng.nextDouble();
    }
  }

  /// Nobody is near where the player looks: they fly over, within [reach].
  void _gather(WorldView view) {
    final look = _front! + angleDiff(view.yaw, _front!);
    for (final d in drones) {
      if (!d.alive) continue;
      d.toYaw = (look + (_rng.nextDouble() * 2 - 1) * 20).clamp(_front! - reach, _front! + reach);
      d.moveIn = 3;
    }
  }

  void _move(Drone d, double dt, double look) {
    d.moveIn -= dt;
    if (d.moveIn <= 0) {
      d.moveIn = (1.4 + _rng.nextDouble() * 2) / d.agility;
      // sideways steps are metres, so close drones cross the view faster
      final step = (_rng.nextDouble() * 2 - 1) * 3.2 * d.agility;
      d.toYaw = d.yaw + step / d.dist * 57.3;
      // stays around where the player looks, as far as the fight reaches
      d.toYaw = d.toYaw.clamp(look - 26, look + 26).clamp(_front! - reach, _front! + reach);
      d.toElev = (d.elev + (_rng.nextDouble() * 2 - 1) * 9).clamp(-4.0, 27.0);
      d.toDist = math.max(d.minDist, d.dist * (.74 + _rng.nextDouble() * .2));
    }
    final k = 3.2 * d.agility, c = 2 * .8 * math.sqrt(k);
    d.vYaw += ((d.toYaw - d.yaw) * k - d.vYaw * c) * dt;
    d.vElev += ((d.toElev - d.elev) * k - d.vElev * c) * dt;
    d.vDist += ((d.toDist - d.dist) * k * .4 - d.vDist * c) * dt;
    if (d.coming) {
      d.vYaw = d.vYaw.clamp(-80.0, 80.0);
      if ((d.toYaw - d.yaw).abs() < 6) {
        d.coming = false;
        d.moveIn = .6;
      }
    }
    d.yaw += d.vYaw * dt;
    d.elev += d.vElev * dt;
    d.dist = math.max(2.0, d.dist + d.vDist * dt);
    // looks where it flies, and at you when it is about to shoot
    final aiming = d.charge >= 0 || d.fireIn < .7;
    final want = aiming ? 0.0 : (d.vYaw * d.dist * .5).clamp(-48.0, 48.0);
    d.nose += (want - d.nose) * math.min(1, dt * (aiming ? 6 : 2.5));
    d.hitFlash = math.max(0, d.hitFlash - dt * 3.2);
    d.stagger = math.max(0, d.stagger - dt * 2.6);
    d.flash = math.max(0, d.flash - dt * 6);
  }

  void _attack(Drone d, double dt, void Function(Drone d) onShot) {
    if (d.charge < 0) {
      d.fireIn -= dt;
      if (d.fireIn <= 0) {
        d.charge = 0;
        d.burstLeft = d.burst;
      }
      return;
    }
    d.charge += dt / d.chargeTime;
    if (d.charge < 1) return;
    d.flash = 1;
    onShot(d);
    d.burstLeft--;
    if (d.burstLeft > 0) {
      d.charge = .72; // the next round of a burst follows quickly
    } else {
      d.charge = -1;
      d.fireIn = d.fireEvery * (.75 + _rng.nextDouble() * .5);
    }
  }

  /// Applies a hit; true when it was the last one.
  bool hurt(Drone d, int damage) {
    d.hp -= damage;
    d.hitFlash = 1;
    d.stagger = 1;
    if (d.kind == DroneKind.boss && !_called && d.hp < d.maxHp / 2) {
      _called = true; // half beaten, it calls for help
      _toSpawn += 2;
    }
    d.vYaw += (_rng.nextDouble() * 2 - 1) * 18 / d.dist * 3;
    d.vElev += _rng.nextDouble() * 10 / d.dist * 3;
    // a good hit can knock a small drone out of its shot
    if (d.kind == DroneKind.quad && d.charge >= 0 && _rng.nextDouble() < .35) {
      d.charge = -1;
      d.fireIn = 1.2;
    }
    if (d.hp > 0 || !d.alive) return false;
    d.deadT = 0;
    killed++;

    return true;
  }

  /// Where to look when nothing alive is on the screen.
  LookHint? hint(WorldView view) {
    Drone? best;
    var bestA = double.infinity;
    for (final d in drones) {
      if (!d.alive) continue;
      final c = placeOf(d, view)?.center;
      if (c != null && (Offset.zero & view.size).inflate(-10).contains(c)) return null;
      final a = angleDiff(d.yaw, view.yaw).abs() + (d.elev - view.elev).abs();
      if (a < bestA) {
        bestA = a;
        best = d;
      }
    }
    if (best == null) return null;
    return lookHint(view, best.yaw, best.elev);
  }

  /// Where a drone is on the screen, or null when it is out of view.
  DronePlace? placeOf(Drone d, WorldView view) {
    final hover = math.sin(_t * 2.1 + d.id) * .06 / d.dist * 57.3;
    final shake = d.stagger * math.sin(_t * 70 + d.id) * .05 / d.dist * 57.3;
    final c = view.project(d.yaw + shake, d.elev + hover);
    if (c == null) return null;
    final w = view.pixels(d.metres, d.dist);
    if (c.dx < -w || c.dx > view.size.width + w || c.dy < -w || c.dy > view.size.height + w) return null;
    final bank = (d.vYaw * d.dist * .012).clamp(-.4, .4) + d.stagger * math.sin(_t * 38) * .12;
    return DronePlace(c, w, view.roll + bank, d.sprite.cell(d.nose, -d.elev));
  }

  Offset? muzzleOf(Drone d, WorldView view) {
    final p = placeOf(d, view);
    return p?.toScreen(d.sprite.muzzle[p.cell]);
  }

  /// The closest living drone under a screen point.
  Drone? at(Offset p, WorldView view) {
    Drone? best;
    for (final d in drones) {
      if (!d.alive || (best != null && best.dist < d.dist)) continue;
      final pl = placeOf(d, view);
      if (pl == null) continue;
      final o = pl.toLocal(p);
      // an ellipse over the body and rotors, never smaller than a fingertip
      final rx = math.max(16.0, pl.width * .44), ry = math.max(13.0, pl.width * .17);
      if (o.dx * o.dx / (rx * rx) + o.dy * o.dy / (ry * ry) <= 1) best = d;
    }
    return best;
  }
}

LookHint lookHint(WorldView view, double yaw, double elev) {
  final o = view.toward(yaw, elev);
  if (o.dx.abs() >= o.dy.abs()) return o.dx > 0 ? LookHint.right : LookHint.left;
  return o.dy > 0 ? LookHint.down : LookHint.up;
}

/// The red triangle over an enemy.
void drawMarker(Canvas canvas, Offset c, double a, [double alpha = 1, Color color = const Color(0xFFF02D2D)]) {
  canvas.save();
  canvas.translate(c.dx, c.dy);
  canvas.rotate(a);
  final tri = Path()
    ..moveTo(-8, -7)
    ..lineTo(8, -7)
    ..lineTo(0, 6)
    ..close();
  canvas.drawPath(tri.shift(const Offset(0, 1.5)), Paint()..color = Color.fromRGBO(0, 0, 0, .33 * alpha));
  canvas.drawPath(tri, Paint()..color = color.withValues(alpha: alpha));
  canvas.restore();
}

const markerRoom = EdgeInsets.fromLTRB(95, 40, 95, 40);

/// The same triangle at the screen's edge, pointing at an enemy out of view.
/// [keep] is the room the buttons take at the sides: the triangle stays out of it.
void drawEdgeMarker(Canvas canvas, Size size, WorldView view, double yaw, double elev, [EdgeInsets keep = markerRoom, Color color = const Color(0xFFF02D2D)]) {
  final o = view.toward(yaw, elev);
  final hw = size.width / 2 - (o.dx < 0 ? keep.left : keep.right), hh = size.height / 2 - (o.dy < 0 ? keep.top : keep.bottom);
  final k = math.min(hw / math.max(1e-6, o.dx.abs()), hh / math.max(1e-6, o.dy.abs()));
  drawMarker(canvas, Offset(size.width / 2, size.height / 2) + o * k, math.atan2(o.dy, o.dx) - math.pi / 2, 1, color);
}

class DronePlace {
  final Offset center;
  final double width, angle;
  final int cell;
  const DronePlace(this.center, this.width, this.angle, this.cell);
  double get height => width * DroneSprite.aspect;

  Offset toLocal(Offset p) {
    final v = p - center, c = math.cos(-angle), s = math.sin(-angle);
    return Offset(v.dx * c - v.dy * s, v.dx * s + v.dy * c);
  }

  /// From a fraction of the sprite frame to the screen.
  Offset toScreen(Offset f) {
    final v = Offset((f.dx - .5) * width, (f.dy - .5) * height), c = math.cos(angle), s = math.sin(angle);
    return center + Offset(v.dx * c - v.dy * s, v.dx * s + v.dy * c);
  }
}

class DronePainter extends CustomPainter {
  final DroneDrill drill;
  final WorldView view;
  final Map<String, ui.Image> atlas;
  final double t;
  final Offset smear; // how fast the picture slides, px per frame of exposure
  final RoomLight? light;
  final EdgeInsets keep;
  final List<Prop> props;
  final Map<String, ui.Image> pics;
  DronePainter(this.drill, this.view, this.atlas, this.t, {this.smear = Offset.zero, this.light, this.keep = markerRoom, this.props = const [], this.pics = const {}});

  @override
  void paint(Canvas canvas, Size size) {
    final far = [...drill.drones]..sort((a, b) => b.dist.compareTo(a.dist));
    final there = <(Drone, DronePlace, ui.Image)>[];
    Rect? area;
    void cover(Rect r) => area = area?.expandToInclude(r) ?? r;
    // blurring something that fills the screen costs frames and is hardly seen
    var near = false;
    for (final p in props) {
      final a = p.place(view)?.area;
      if (a != null) cover(a);
    }
    for (final d in far) {
      final p = drill.placeOf(d, view), img = atlas[d.kind == DroneKind.quad ? 'quad' : 'heavy'];
      if (p == null) {
        if (d.alive) drawEdgeMarker(canvas, size, view, d.yaw, d.elev, keep);
        continue;
      }
      if (img == null) continue;
      there.add((d, p, img));
      if (d.alive && p.width >= size.width * .24) near = true;
      cover(Rect.fromCircle(center: p.center, radius: p.width * (d.alive ? .75 : 1.4)));
    }
    smeared(canvas, size, near ? Offset.zero : smear, area, () {
      // ours stand on the floor, below the drones
      for (final p in props) {
        p.paint(canvas, pics, view, (a, least) => roomBrush(a, least, light));
      }
      for (final (d, p, img) in there) {
        d.alive ? _body(canvas, d, p, img) : _wreck(canvas, d, p, img);
      }
    });
    for (final p in props) {
      p.mark(canvas, size, view, keep);
    }
    for (final (d, p, _) in there) {
      if (d.alive) _marker(canvas, d, p);
    }
  }

  void _body(Canvas canvas, Drone d, DronePlace p, ui.Image img) {
    final dst = Rect.fromCenter(center: Offset.zero, width: p.width, height: p.height);
    final src = d.sprite.source(p.cell);
    canvas.save();
    canvas.translate(p.center.dx, p.center.dy);
    canvas.rotate(p.angle);
    // far things lose a little contrast to the air, and the entry fades in
    final fade = (d.age / .6).clamp(0.0, 1.0);
    final paint = Paint()
      ..filterQuality = FilterQuality.medium
      ..colorFilter = light?.filter(.5)
      ..color = Color.fromRGBO(255, 255, 255, fade);
    canvas.drawImageRect(img, src, dst, paint);
    // one tint at a time: the boss fills much of the screen
    if (d.kind == DroneKind.boss && d.hitFlash <= .55) {
      canvas.drawImageRect(img, src, dst, Paint()
        ..filterQuality = FilterQuality.medium
        ..colorFilter = const ColorFilter.mode(Color(0x40B01010), BlendMode.srcATop));
    }
    if (d.hitFlash > .55) {
      canvas.drawImageRect(img, src, dst, Paint()..colorFilter = ColorFilter.mode(Color.fromRGBO(190, 235, 255, (d.hitFlash - .55) * 1.6), BlendMode.srcATop));
    }
    canvas.restore();

    final m = p.toScreen(d.sprite.muzzle[p.cell]);
    if (d.charge >= 0) {
      // the shot builds up in cyan light: time to move or shoot first
      final c = d.charge.clamp(0.0, 1.0), r = p.width * (.03 + .10 * c) * (1 + .08 * math.sin(t * 60));
      canvas.drawCircle(m, r * 2.2, Paint()
        ..blendMode = BlendMode.plus
        ..shader = RadialGradient(colors: [Color.fromRGBO(60, 220, 255, .75 * c), const Color(0x0030C8FF)]).createShader(Rect.fromCircle(center: m, radius: r * 2.2)));
      canvas.drawCircle(m, r * .45, Paint()..color = Color.fromRGBO(225, 252, 255, .35 + .65 * c));
    }
    if (d.flash > 0) {
      final r = p.width * .28 * (.5 + d.flash);
      canvas.drawCircle(m, r, Paint()
        ..blendMode = BlendMode.plus
        ..shader = RadialGradient(colors: [Color.fromRGBO(255, 235, 215, d.flash), Color.fromRGBO(255, 70, 40, d.flash * .6), const Color(0x00FF3010)], stops: const [0, .3, 1]).createShader(Rect.fromCircle(center: m, radius: r)));
    }
    if (d.hitFlash > 0) _arcs(canvas, p, d.hitFlash, d.id);
  }

  /// Electric discharge crawling over the hull.
  void _arcs(Canvas canvas, DronePlace p, double a, int seed) {
    final rng = math.Random(seed * 131 + (t * 24).floor());
    final path = Path();
    final near = p.width > 260; // close up fewer, simpler arcs look the same
    for (var i = 0; i < (near ? 4 : 6); i++) {
      var q = p.toScreen(Offset(.5 + (rng.nextDouble() - .5) * .3, .5 + (rng.nextDouble() - .5) * .2));
      final dir = rng.nextDouble() * math.pi * 2;
      path.moveTo(q.dx, q.dy);
      for (var j = 0; j < 6; j++) {
        final b = dir + (rng.nextDouble() - .5) * 2;
        q += Offset(math.cos(b), math.sin(b)) * p.width * .07;
        path.lineTo(q.dx, q.dy);
      }
    }
    final w = math.max(1.0, p.width * .006);
    if (!near) canvas.drawPath(path, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 6
      ..strokeJoin = StrokeJoin.round
      ..blendMode = BlendMode.plus
      ..color = Color.fromRGBO(60, 160, 255, a * .16));
    canvas.drawPath(path, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 3
      ..strokeJoin = StrokeJoin.round
      ..blendMode = BlendMode.plus
      ..color = Color.fromRGBO(60, 160, 255, a * .4));
    canvas.drawPath(path, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..color = Color.fromRGBO(225, 242, 255, a));
  }

  /// The kill: a flash, an orange pressure ring, and the hull in pieces.
  void _wreck(Canvas canvas, Drone d, DronePlace p, ui.Image img) {
    final t = d.deadT / 1.3, out = 1 - math.pow(1 - t, 3).toDouble();
    final rng = math.Random(d.id * 7919 + 3);
    final src = d.sprite.source(p.cell);
    // smoke
    for (var i = 0; i < 9; i++) {
      final a = rng.nextDouble() * math.pi * 2, s = .4 + rng.nextDouble() * .6;
      final c = p.center + Offset(math.cos(a) * p.width * .3 * s * out, math.sin(a) * p.width * .18 * s * out - p.width * .16 * t);
      final r = p.width * (.08 + .17 * out) * s, g = 45 + rng.nextInt(35);
      canvas.drawCircle(c, r, Paint()
        ..shader = RadialGradient(colors: [Color.fromRGBO(g, g, g + 3, .5 * (1 - t)), Color.fromRGBO(g, g, g, 0)]).createShader(Rect.fromCircle(center: c, radius: r)));
    }
    // twelve pieces of the real hull, thrown and falling
    const nx = 4, ny = 3;
    for (var i = 0; i < nx * ny; i++) {
      final fx = (i % nx + .5) / nx - .5, fy = (i ~/ nx + .5) / ny - .5;
      final sp = .5 + rng.nextDouble() * .9;
      final fall = .9 * d.deadT * d.deadT;
      final pos = p.toScreen(Offset(.5 + fx * (1 + out * sp * 1.1), .5 + fy * (1 + out * sp * 1.6))) + Offset((rng.nextDouble() - .5) * p.width * .5 * out, (fall - .25 * out * sp) * p.width * .9);
      canvas.save();
      canvas.translate(pos.dx, pos.dy);
      canvas.rotate(p.angle + (rng.nextDouble() - .5) * 9 * out);
      canvas.drawImageRect(
        img,
        Rect.fromLTWH(src.left + src.width * (i % nx) / nx, src.top + src.height * (i ~/ nx) / ny, src.width / nx, src.height / ny),
        Rect.fromCenter(center: Offset.zero, width: p.width / nx, height: p.height / ny),
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromRGBO(255, 255, 255, (1.5 - t * 1.6).clamp(0.0, 1.0))
          ..colorFilter = ColorFilter.mode(Color.fromRGBO(20, 14, 10, (.25 + t).clamp(0.0, .75)), BlendMode.srcATop),
      );
      canvas.restore();
    }
    if (t < .28) {
      final k = 1 - t / .28, r = p.width * (.25 + .3 * (1 - k));
      canvas.drawCircle(p.center, r, Paint()
        ..blendMode = BlendMode.plus
        ..shader = RadialGradient(colors: [Color.fromRGBO(255, 244, 220, k), Color.fromRGBO(255, 150, 50, .8 * k), const Color(0x00FF6010)], stops: const [0, .35, 1]).createShader(Rect.fromCircle(center: p.center, radius: r)));
    }
    if (t < .5) {
      final k = 1 - t * 2, r = p.width * (.15 + .75 * (1 - k * k));
      canvas.drawCircle(p.center, r, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = p.width * .09 * k + 1
        ..color = Color.fromRGBO(255, 150, 80, .22 * k));
      canvas.drawCircle(p.center, r, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = p.width * .045 * k + 1
        ..color = Color.fromRGBO(255, 150, 80, .38 * k));
      canvas.drawCircle(p.center, r, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Color.fromRGBO(255, 220, 180, .8 * k));
    }
    // sparks
    for (var i = 0; i < 16; i++) {
      final a = rng.nextDouble() * math.pi * 2, s = .5 + rng.nextDouble();
      if (t > .55) break;
      final v = Offset(math.cos(a), math.sin(a)), r = p.width * s * out * .8;
      canvas.drawLine(p.center + v * r + Offset(0, p.width * t * t), p.center + v * (r * .86) + Offset(0, p.width * t * t * .9), Paint()
        ..strokeWidth = 1.4
        ..color = Color.fromRGBO(255, 200, 110, 1 - t / .55));
    }
  }

  void _marker(Canvas canvas, Drone d, DronePlace p) {
    final top = Offset(p.center.dx, p.center.dy - math.max(20, p.width * .24) - 10);
    drawMarker(canvas, top, 0);
    // the boss shows how much is left of it
    if (d.kind != DroneKind.boss) return;
    final r = Rect.fromCenter(center: top.translate(0, -16), width: math.max(90, p.width * .5), height: 4);
    canvas.drawRect(r, Paint()..color = const Color(0x66000000));
    canvas.drawRect(Rect.fromLTWH(r.left, r.top, r.width * (d.hp / d.maxHp).clamp(0.0, 1.0), 4), Paint()..color = const Color(0xFFFF2E3A));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
