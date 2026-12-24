import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'drones.dart' show DroneDrill, LookHint, blastDamage, drawEdgeMarker, drawMarker, lookHint, markerRoom;
import 'soldier_data.dart';
import 'light.dart';
import 'orders.dart';
import 'props.dart';
import 'world.dart';

/// What the soldier is doing right now.
enum Act { run, hidden, rise, aim, burst, duck, hit, dead }

/// Something solid standing in the room that soldiers hide behind.
class Cover {
  final int id;
  final String kind; // barrier, bags, crates
  final double x, z; // metres right / ahead of where the player started
  double age = 0;
  int? takenBy;
  Cover(this.id, this.kind, this.x, this.z);

  double get yaw => math.atan2(x, z) * 180 / math.pi;
  double get dist => math.sqrt(x * x + z * z);
}

class Soldier {
  final int id;
  final bool boss;
  int hp;
  final int maxHp;
  final double damage, aimTime, nerve; // nerve: how quickly he comes out again
  final int burst;

  double x, z; // where he stands, metres
  Cover cover;
  Act act = Act.run;
  double t = 0; // seconds in the current act
  double wait = 1.5; // how long to stay hidden
  double side = 0; // where along the cover he pops up, metres
  int peeks = 0; // times he came out of this cover
  bool low = false; // shows only his head and rifle
  int shotsLeft = 0;
  double sinceShot = 9, flash = 0, hitFlash = 0, stride = 0, age = 0;
  double vx = 0, vz = 0;

  Soldier({
    required this.id,
    required this.boss,
    required this.hp,
    required this.damage,
    required this.aimTime,
    required this.nerve,
    required this.burst,
    required this.x,
    required this.z,
    required this.cover,
  }) : maxHp = hp;

  bool get alive => act != Act.dead;
  double get yaw => math.atan2(x, z) * 180 / math.pi;
  double get dist => math.sqrt(x * x + z * z);

  /// 0..1 while he takes aim: the time to shoot first or brace.
  double get charge => act == Act.aim ? (t / aimTime).clamp(0.0, 1.0) : 0;
}

/// SOLO against soldiers: endless waves. They run in, take cover, rise to aim
/// at the player, fire a short burst and duck. Every wave they stand further
/// away and stay up longer, but show less of themselves: smaller targets.
class SoldierDrill {
  static const eye = 1.45; // the phone's height above the floor, metres
  static const maxHp = DroneDrill.maxHp;
  static const riseTime = .42, duckTime = .30, hitTime = .34, dieTime = .85, runSpeed = 3.7;

  /// Cover spots around the starting direction: degrees and metres. New ones
  /// join as the waves go on, wider and closer.
  static const spots = [(-8.0, 7.8), (26.0, 8.6), (-40.0, 8.8), (9.0, 5.2), (-24.0, 5.4), (40.0, 6.4)];
  static const _kinds = ['barrier', 'crates', 'blocks'];

  /// The same for a small room: everything within reach of the real floor.
  static const nearSpots = [(-13.0, 4.2), (16.0, 3.8), (-34.0, 3.9), (37.0, 3.7), (1.5, 4.7)];

  /// Small room: closer and narrower covers, shorter runs.
  final bool small;
  List<(double, double)> get _spots => small ? nearSpots : spots;

  /// The next enemy shows up within this many degrees of where the player
  /// looks, so nobody has to whip from one side to the other.
  static const nextWithin = 36.0;
  double get coverWide => small ? .54 : .74;

  /// Covers stand this much lower than their pictures, and a crouching soldier
  /// goes down with them, so more of him shows when he stands up.
  static const coverHigh = .8, _deeper = 1.2 * (1 - coverHigh);
  double get _gap => small ? .42 : .55;
  double get _speed => small ? 2.6 : runSpeed;

  final math.Random _rng;
  SoldierDrill([int? seed, this.small = false, this.orders, this.mercy = 1]) : _rng = math.Random(seed);

  /// A mission of the campaign; null: endless waves.
  final Orders? orders;
  final double mercy;
  int get level => orders == null ? wave : orders!.level + (wave - 1) ~/ 2;
  bool get over => orders != null && wave >= orders!.waves.length && _toSpawn == 0 && !_bossDue && !soldiers.any((s) => s.alive);
  int get toGo {
    final o = orders;
    if (o == null) return 0;
    final later = [for (var i = wave; i < o.waves.length; i++) o.waves[i]].fold(0, (a, n) => a + n);
    return later + _toSpawn + soldiers.where((s) => s.alive).length + (_bossDue || (o.boss && wave < o.waves.length) ? 1 : 0);
  }

  final List<Soldier> soldiers = [];
  final List<Cover> covers = [];
  int wave = 0, killed = 0;
  double hp = maxHp, waveBanner = 0;
  int _toSpawn = 0, _ids = 0;
  bool _bossDue = false, _called = false;
  Soldier? get boss => soldiers.where((s) => s.boss && s.alive).firstOrNull;
  double _spawnIn = 0, _nextWaveIn = 1.2;
  final _middle = Front(); // follows the player's turns
  double? get _front => _middle.yaw;
  double? get front => _front;
  int _coverIds = 0;

  bool get bossWave => orders == null ? wave > 0 && wave % 5 == 0 : orders!.boss && wave == orders!.waves.length;
  int get _together => orders?.together ?? togetherFor(wave);
  static int countFor(int w) => math.min(12, 2 + (w * .7).floor());
  static int togetherFor(int w) => math.min(4, 1 + (w + 1) ~/ 3);

  /// How much further back wave [w] stands than the first one.
  static double reachFor(int w, bool small) => math.min(small ? 1.7 : 1.9, 1 + (w - 1) * .1);

  /// Chance that a soldier shows only his head.
  static double lowFor(int w) => ((w - 2) * .16).clamp(0.0, .85);

  /// Seconds he stays up after shooting, looking for the player.
  static double lingerFor(int w) => math.min(2.2, .55 + (w - 1) * .15);
  static int coversFor(int w) => math.min(spots.length, 2 + w);

  void tick(double dt, WorldView view, void Function(Soldier s, bool hit) onShot, {void Function(Soldier s)? onStep}) {
    if (_middle.follow(view, dt)) _come(view);
    if (_middle.alone(view, dt, [for (final s in soldiers) if (s.alive) s.cover.yaw])) _gather(view);
    waveBanner = math.max(0, waveBanner - dt);
    for (final c in covers) {
      c.age += dt;
    }
    final alive = soldiers.where((s) => s.alive).length;
    if (_toSpawn == 0 && !_bossDue && alive == 0) {
      if (!over) _nextWaveIn -= dt;
      if (_nextWaveIn <= 0) _startWave();
    } else if ((_toSpawn > 0 || _bossDue) && alive < _together) {
      _spawnIn -= dt;
      if (_spawnIn <= 0 && _spawn(view.yaw)) _spawnIn = math.max(.8, 2.2 - level * .08);
    }
    for (final s in soldiers) {
      s.t += dt;
      s.age += dt;
      s.sinceShot += dt;
      s.flash = math.max(0, s.flash - dt * 14);
      s.hitFlash = math.max(0, s.hitFlash - dt * 6);
      _act(s, dt, onShot, onStep);
    }
    soldiers.removeWhere((s) => !s.alive && s.t > dieTime + 1.6);
  }

  void _startWave() {
    if (wave > 0) hp = math.min(maxHp, hp + 45);
    wave++;
    waveBanner = 2.6;
    _toSpawn = orders == null ? countFor(wave) : orders!.waves[wave - 1];
    _bossDue = bossWave;
    _spawnIn = 1.0;
    _nextWaveIn = 2.4;
    // the line moves back with every wave
    covers.clear();
    _setCovers();
  }

  /// Fills up the covers around the middle, clear of those already there.
  void _setCovers() {
    final want = math.min(_spots.length, coversFor(level));
    for (final (a, near) in _spots) {
      if (covers.length >= want) return;
      if (covers.any((c) => angleDiff(c.yaw, a + _front!).abs() < 9)) continue;
      final r = (a + _front!) * math.pi / 180, d = near * reachFor(level, small) * (orders?.far ?? 1);
      covers.add(Cover(_coverIds, _kinds[_coverIds % 3], math.sin(r) * d, math.cos(r) * d));
      _coverIds++;
    }
  }

  /// The player turned away: new covers stand there, and the soldiers left
  /// behind run in from the edge of the view, on the side they were on.
  void _come(WorldView view) {
    if (wave == 0) return;
    covers.removeWhere((c) => angleDiff(c.yaw, _front!).abs() > 41);
    _setCovers();
    final left = soldiers.where((s) => s.alive && !covers.contains(s.cover)).toList()..sort((a, b) => (b.boss ? 1 : 0) - (a.boss ? 1 : 0));
    for (final s in left) {
      final free = covers.where((c) => c.takenBy == null).toList();
      if (free.isEmpty) {
        // no room for him now: he joins again later in the wave
        soldiers.remove(s);
        _toSpawn++;
        continue;
      }
      final way = angleDiff(s.yaw, _front!) >= 0 ? 1.0 : -1.0;
      double off(Cover c) => angleDiff(c.yaw, _front!) * way;
      free.sort((a, b) => off(b).compareTo(off(a)));
      _runIn(s, free.first, view, way);
    }
  }

  /// Nobody is near where the player looks: one of them changes sides.
  void _gather(WorldView view) {
    double off(Cover c) => angleDiff(c.yaw, view.yaw).abs();
    final free = covers.where((c) => c.takenBy == null && off(c) <= nextWithin).toList()..sort((a, b) => off(a).compareTo(off(b)));
    if (free.isEmpty) return;
    final s = soldiers.firstWhere((s) => s.alive);
    s.cover.takenBy = null;
    _runIn(s, free.first, view, angleDiff(s.yaw, view.yaw) >= 0 ? 1.0 : -1.0);
  }

  /// Runs to [c] from just outside the view, on side [way] of it.
  void _runIn(Soldier s, Cover c, WorldView view, double way) {
    final edge = math.atan(view.size.width / 2 / view.focal) * 180 / math.pi + 5;
    final r = (view.yaw + way * math.max(edge, angleDiff(c.yaw, view.yaw) * way + 10)) * math.pi / 180, far = c.dist + (small ? .5 : 2.5);
    c.takenBy = s.id;
    s.cover = c;
    s.side = 0;
    s.x = math.sin(r) * far;
    s.z = math.cos(r) * far;
    _go(s, Act.run);
  }

  bool _spawn(double looking) {
    double off(Cover c) => angleDiff(c.yaw, looking).abs();
    var free = covers.where((c) => c.takenBy == null).toList()..sort((a, b) => off(a).compareTo(off(b)));
    if (free.isEmpty) return false;
    final near = free.where((c) => off(c) <= nextWithin).toList();
    // no room nearby: wait for one while there is somebody to fight
    if (near.isEmpty && soldiers.any((s) => s.alive)) return false;
    free = near.isEmpty ? [free.first] : near;
    final boss = _bossDue;
    if (boss) {
      _bossDue = false;
    } else {
      _toSpawn--;
    }
    final c = free[_rng.nextInt(free.length)];
    // runs in from the side, a little further back
    final way = angleDiff(c.yaw, _front!) >= 0 ? 1.0 : -1.0;
    final r = (c.yaw + way * 16) * math.pi / 180, far = c.dist + (small ? .5 : 2.5);
    final w = level;
    final burst = math.min(4, 1 + (w + 1) ~/ 3) + (boss ? 2 : 0);
    final s = Soldier(
      id: _ids++,
      boss: boss,
      hp: ((58 + w * 7.0) * (boss ? 6 : 1)).round(),
      // a whole burst that lands costs about what one drone shot does
      damage: DroneDrill.damageFor(w) * (boss ? 1.5 : 1.15) / burst * (orders?.hurt ?? 1) * mercy + 1,
      aimTime: math.min(1.9, 1.15 + w * .06),
      nerve: math.min(2.2, 1 + w * .07),
      burst: burst,
      x: math.sin(r) * far,
      z: math.cos(r) * far,
      cover: c,
    );
    c.takenBy = s.id;
    soldiers.add(s);
    return true;
  }

  /// The place behind [c] where a soldier stands, seen from the player.
  (double, double) _behind(Cover c, double side) {
    final d = c.dist, ux = c.x / d, uz = c.z / d;
    return (c.x + ux * _gap + uz * side, c.z + uz * _gap - ux * side);
  }

  void _go(Soldier s, Act a) {
    s.act = a;
    s.t = 0;
  }

  void _hide(Soldier s) {
    _go(s, Act.hidden);
    s.wait = (.9 + _rng.nextDouble() * 1.7) / s.nerve;
  }

  void _act(Soldier s, double dt, void Function(Soldier s, bool hit) onShot, void Function(Soldier s)? onStep) {
    switch (s.act) {
      case Act.run:
        final (tx, tz) = _behind(s.cover, s.side);
        final dx = tx - s.x, dz = tz - s.z, left = math.sqrt(dx * dx + dz * dz), step = _speed * dt;
        if (left <= step) {
          s.x = tx;
          s.z = tz;
          s.vx = s.vz = 0;
          s.peeks = 0;
          _hide(s);
          return;
        }
        s.vx = dx / left * _speed;
        s.vz = dz / left * _speed;
        s.x += s.vx * dt;
        s.z += s.vz * dt;
        final before = (s.stride * 2).floor();
        s.stride += dt / (small ? .74 : .66); // two footfalls per stride
        if ((s.stride * 2).floor() != before) onStep?.call(s);
      case Act.hidden:
        // shuffles along to pop up somewhere else
        final (tx, tz) = _behind(s.cover, s.side);
        final k = math.min(1.0, dt * 4);
        s.x += (tx - s.x) * k;
        s.z += (tz - s.z) * k;
        if (s.t < s.wait) return;
        if (s.peeks >= 2 && _move(s)) return;
        s.peeks++;
        s.low = _rng.nextDouble() < lowFor(level);
        _go(s, Act.rise);
      case Act.rise:
        if (s.t >= riseTime) _go(s, Act.aim);
      case Act.aim:
        if (s.t < s.aimTime) return;
        _go(s, Act.burst);
        s.shotsLeft = s.burst;
        s.sinceShot = 9;
      case Act.burst:
        if (s.shotsLeft > 0) {
          if (s.sinceShot < .15) return;
          s.shotsLeft--;
          s.sinceShot = 0;
          s.flash = 1;
          // the first round is aimed, the rest wander, more so from afar
          final first = s.shotsLeft == s.burst - 1;
          onShot(s, first || _rng.nextDouble() < (1.15 - s.dist * .055).clamp(.45, .9));
        } else if (s.sinceShot > lingerFor(level)) {
          _duck(s);
        }
      case Act.duck:
        if (s.t >= duckTime) {
          s.side = (_rng.nextDouble() * 2 - 1) * .55 * (small ? .5 : 1);
          _hide(s);
        }
      case Act.hit:
        if (s.t >= hitTime) _duck(s);
      case Act.dead:
        break;
    }
  }

  void _duck(Soldier s) => _go(s, Act.duck);

  /// Sprints to another free cover.
  bool _move(Soldier s) {
    final free = covers.where((c) => c.takenBy == null && angleDiff(c.yaw, s.cover.yaw).abs() <= nextWithin).toList();
    if (free.isEmpty) {
      s.peeks = 0;
      return false;
    }
    s.cover.takenBy = null;
    s.cover = free[_rng.nextInt(free.length)]..takenBy = s.id;
    s.side = 0;
    _go(s, Act.run);
    return true;
  }

  /// Applies a hit; true when it was the last one.
  bool hurt(Soldier s, int damage) {
    if (!s.alive) return false;
    s.hp -= damage;
    s.hitFlash = 1;
    if (s.boss && orders != null && !_called && s.hp < s.maxHp / 2) {
      _called = true; // half beaten, he calls for help
      _toSpawn += 2;
    }
    if (s.hp <= 0) {
      _go(s, Act.dead);
      s.cover.takenBy = null;
      killed++;
      return true;
    }
    // it throws his aim off; the boss shrugs most hits off
    final out = s.act == Act.rise || s.act == Act.aim || s.act == Act.burst;
    if (out && (!s.boss || _rng.nextDouble() < .12)) s.low ? _duck(s) : _go(s, Act.hit);
    return false;
  }

  /// A grenade went off at ([x], [z]): everyone near it, cover or not, with
  /// the damage he takes.
  List<(Soldier, int)> blast(double x, double z) => [
        for (final s in soldiers)
          if (s.alive)
            if (blastDamage(math.sqrt(math.pow(s.x - x, 2) + math.pow(s.z - z, 2))) case final d when d > 0) (s, d),
      ];

  /// Which picture shows him now, and whether it is mirrored.
  (int, bool) frameOf(Soldier s) {
    int pick(String clip, double f) {
      final (from, n) = soldierClips[clip]!;
      return from + (f * n).floor().clamp(0, n - 1);
    }

    switch (s.act) {
      case Act.run:
        // his speed split into toward the player and across the view
        final d = s.dist, toward = -(s.vx * s.x + s.vz * s.z) / d, across = (s.vx * s.z - s.vz * s.x) / d;
        return (pick(toward > across.abs() * 1.1 ? 'front' : 'side', s.stride % 1), across > 0);
      case Act.hidden:
        return (pick('rise', 0), false);
      case Act.rise:
        return (pick('rise', s.t / riseTime * (s.low ? .5 : 1)), false);
      case Act.aim:
        return (pick(s.low ? 'peek' : 'aim', s.age / 2.6 % 1), false);
      case Act.burst:
        return s.sinceShot < .14 ? (pick(s.low ? 'peekfire' : 'fire', s.sinceShot / .14), false) : (pick(s.low ? 'peek' : 'aim', s.age / 2.6 % 1), false);
      case Act.duck:
        return (pick('rise', (1 - s.t / duckTime) * (s.low ? .5 : 1)), false);
      case Act.hit:
        return (pick('hit', s.t / hitTime), false);
      case Act.dead:
        return (pick('die', s.t / dieTime), s.id.isOdd);
    }
  }

  /// Metres he is lower than his picture shows.
  double _sink(Soldier s) => _deeper *
      switch (s.act) {
        Act.hidden => 1,
        Act.rise => s.low ? 1 : 1 - (s.t / riseTime).clamp(0.0, 1.0),
        Act.duck => s.low ? 1 : (s.t / duckTime).clamp(0.0, 1.0),
        Act.aim || Act.burst => s.low ? 1 : 0,
        _ => 0,
      };

  Standing? placeOf(Soldier s, WorldView view) => standAt(view, s.yaw, s.dist, soldierCellW / soldierCellH * soldierTall, soldierTall, s.boss ? 1.1 : 1, _sink(s));
  Standing? coverPlace(Cover c, WorldView view) => standAt(view, c.yaw, c.dist, coverCellW / coverCellH * soldierTall, soldierTall, 1);

  Offset? muzzleOf(Soldier s, WorldView view) {
    final (f, flip) = frameOf(s);
    return placeOf(s, view)?.toScreen(soldierPoints[f].$1, flip);
  }

  /// What a shot at [p] meets first: a soldier, a cover, or nothing.
  ({Soldier? s, Cover? cover, bool head}) at(Offset p, WorldView view) {
    final things = <(double, Object)>[
      for (final s in soldiers)
        if (s.alive) (s.dist, s),
      for (final c in covers) (c.dist, c),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    for (final (_, o) in things) {
      if (o is Cover) {
        final m = coverPlace(o, view)?.toMetres(p);
        if (m == null) continue;
        final (w, h) = coverSolid[o.kind]!;
        if (m.dx.abs() < w * coverWide / 2 && m.dy > -.05 && m.dy < h * coverHigh) return (s: null, cover: o, head: false);
        continue;
      }
      final s = o as Soldier, pl = placeOf(s, view);
      if (pl == null) continue;
      final (f, flip) = frameOf(s);
      final (_, headF, chestF) = soldierPoints[f];
      final q = pl.toMetres(p), head = pl.metresOf(headF, flip), chest = pl.metresOf(chestF, flip);
      // a hair of forgiveness, however far he stands
      final pad = 3 / pl.metre;
      if ((q - head).distance < .15 + pad) return (s: s, cover: null, head: true);
      final hips = Offset(chest.dx, math.max(.15, chest.dy - .5));
      if (_near(q, chest, hips) < .25 + pad || _near(q, hips, Offset(hips.dx, .1)) < .22 + pad) return (s: s, cover: null, head: false);
    }
    return (s: null, cover: null, head: false);
  }

  static double _near(Offset p, Offset a, Offset b) {
    final ab = b - a, l = ab.distanceSquared;
    final k = l == 0 ? 0.0 : (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / l).clamp(0.0, 1.0);
    return (p - a - ab * k).distance;
  }

  /// Where to look when no living soldier is on the screen.
  LookHint? hint(WorldView view) {
    Soldier? best;
    var bestA = double.infinity;
    for (final s in soldiers) {
      if (!s.alive) continue;
      final p = placeOf(s, view)?.fromMetres(const Offset(0, 1.1));
      if (p != null && (Offset.zero & view.size).inflate(-10).contains(p)) return null;
      final a = angleDiff(s.yaw, view.yaw).abs();
      if (a < bestA) {
        bestA = a;
        best = s;
      }
    }
    return best == null ? null : lookHint(view, best.yaw, -4);
  }
}

/// A standing thing on the screen: feet on the floor, upright in the room.
Standing? standAt(WorldView view, double yaw, double dist, double w, double h, double scale, [double sink = 0]) {
  final foot = view.project(yaw, -math.atan2(SoldierDrill.eye, dist) * 180 / math.pi);
  if (foot == null) return null;
  final m = view.pixels(1, dist) * scale; // pixels per metre
  if (foot.dx < -m * 3 || foot.dx > view.size.width + m * 3 || foot.dy < -m * 2 || foot.dy > view.size.height + m * 4) return null;
  return Standing(foot, m, view.roll, w, h, sink);
}

/// Places a floor-standing sprite: metres right of and above its foot point.
class Standing {
  final Offset foot;
  final double metre, angle, w, h; // pixels per metre, lean, frame size in metres
  final double sink; // metres the picture is lowered into the floor
  const Standing(this.foot, this.metre, this.angle, this.w, this.h, [this.sink = 0]);

  Offset toMetres(Offset p) {
    final v = p - foot, c = math.cos(-angle), s = math.sin(-angle);
    return Offset(v.dx * c - v.dy * s, -(v.dx * s + v.dy * c)) / metre;
  }

  Offset fromMetres(Offset m) {
    final v = Offset(m.dx, -m.dy) * metre, c = math.cos(angle), s = math.sin(angle);
    return foot + Offset(v.dx * c - v.dy * s, v.dx * s + v.dy * c);
  }

  /// A point of the picture (fractions of its frame) in metres.
  Offset metresOf(Offset f, bool flip) => Offset((f.dx - .5) * w * (flip ? -1 : 1), (soldierFloor - f.dy) * h - sink);
  Offset toScreen(Offset f, bool flip) => fromMetres(metresOf(f, flip));

  /// The picture's frame around the foot point, before leaning.
  Rect get rect => Rect.fromLTWH(-w / 2 * metre, (sink - soldierFloor * h) * metre, w * metre, h * metre);
}

class SoldierPainter extends CustomPainter {
  final SoldierDrill drill;
  final WorldView view;
  final ui.Image? soldier, cover;
  final double t;
  final Offset smear;
  final RoomLight? light;
  final EdgeInsets keep;
  final List<Prop> props;
  final Map<String, ui.Image> pics; // of the props, and 'elite' for the boss
  SoldierPainter(this.drill, this.view, this.soldier, this.cover, this.t, {this.smear = Offset.zero, this.light, this.keep = markerRoom, this.props = const [], this.pics = const {}});

  @override
  void paint(Canvas canvas, Size size) {
    final things = <(double, Object)>[
      for (final s in drill.soldiers) (s.dist, s),
      for (final c in drill.covers) (c.dist, c),
      for (final p in props) (p.dist, p),
    ]..sort((a, b) => b.$1.compareTo(a.$1));
    for (final (_, o) in things) {
      if (o is Cover) {
        _cover(canvas, o);
      } else if (o is Prop) {
        o.paint(canvas, pics, view, _paint);
      } else {
        _body(canvas, o as Soldier);
      }
    }
    // light and markers stay readable over everything
    for (final p in props) {
      p.mark(canvas, size, view, keep);
    }
    for (final s in drill.soldiers) {
      if (!s.alive) continue;
      final p = drill.placeOf(s, view), seen = (s.age / .5).clamp(0.0, 1.0); // he fades in, so does his marker
      if (p == null) {
        drawEdgeMarker(canvas, size, view, s.yaw, -4, keep);
        continue;
      }
      _light(canvas, s, p);
      final low = s.act == Act.hidden;
      final (f, flip) = drill.frameOf(s);
      final head = p.toScreen(soldierPoints[f].$2, flip);
      final top = Offset(head.dx, head.dy - math.max(16, p.metre * .3));
      // behind the buttons it would be missed: point at him from beside them
      if (top.dx < keep.left || top.dx > size.width - keep.right) {
        drawEdgeMarker(canvas, size, view, s.yaw, -4, keep);
      } else {
        drawMarker(canvas, top, 0, (low ? .45 : 1) * seen * seen);
      }
      if (!s.boss) continue;
      final r = Rect.fromCenter(center: top.translate(0, -16), width: math.max(90, p.metre), height: 4);
      canvas.drawRect(r, Paint()..color = const Color(0x66000000));
      canvas.drawRect(Rect.fromLTWH(r.left, r.top, r.width * (s.hp / s.maxHp).clamp(0.0, 1.0), 4), Paint()..color = const Color(0xFFFF2E3A));
    }
  }

  Paint _paint(double alpha, double least) => roomBrush(alpha, least, light, smear);

  void _cover(Canvas canvas, Cover c) {
    final img = cover, p = drill.coverPlace(c, view);
    if (img == null || p == null) return;
    final i = coverOrder.indexOf(c.kind);
    canvas.save();
    canvas.translate(p.foot.dx, p.foot.dy);
    canvas.rotate(p.angle);
    canvas.scale(drill.coverWide, SoldierDrill.coverHigh);
    canvas.drawImageRect(img, Rect.fromLTWH(i * coverCellW, 0, coverCellW, coverCellH), p.rect, _paint((c.age / .7).clamp(0.0, 1.0), .24));
    canvas.restore();
  }

  void _body(Canvas canvas, Soldier s) {
    final elite = s.boss ? pics['elite'] : null, img = elite ?? soldier, p = drill.placeOf(s, view);
    if (img == null || p == null) return;
    final (f, flip) = drill.frameOf(s);
    final gone = s.alive ? 1.0 : (1 - (s.t - SoldierDrill.dieTime - .9) / .7).clamp(0.0, 1.0);
    final fade = math.min((s.age / .5).clamp(0.0, 1.0), gone);
    canvas.save();
    canvas.translate(p.foot.dx, p.foot.dy);
    canvas.rotate(p.angle);
    canvas.drawOval(
      Rect.fromCenter(center: Offset(0, -p.metre * .02), width: p.metre * .95, height: p.metre * .16),
      Paint()
        ..color = Color.fromRGBO(0, 0, 0, .42 * fade)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, p.metre * .05),
    );
    if (p.sink > 0) canvas.clipRect(Rect.fromLTRB(p.rect.left, p.rect.top, p.rect.right, p.metre * .05));
    if (flip) canvas.scale(-1, 1);
    final src = Rect.fromLTWH(f % soldierCols * soldierCellW, f ~/ soldierCols * soldierCellH, soldierCellW, soldierCellH);
    canvas.drawImageRect(img, src, p.rect, _paint(fade, .42));
    if (s.boss && elite == null) canvas.drawImageRect(img, src, p.rect, Paint()..colorFilter = const ColorFilter.mode(Color(0x38A01010), BlendMode.srcATop));
    if (s.hitFlash > .4) canvas.drawImageRect(img, src, p.rect, Paint()..colorFilter = ColorFilter.mode(Color.fromRGBO(255, 225, 190, (s.hitFlash - .4) * .7), BlendMode.srcATop));
    canvas.restore();
  }

  /// The sight glint that warns of a shot, and the flash of the shot itself.
  void _light(Canvas canvas, Soldier s, Standing p) {
    if (s.charge <= 0 && s.flash <= 0) return;
    final (f, flip) = drill.frameOf(s);
    final m = p.toScreen(soldierPoints[f].$1, flip);
    if (s.charge > 0) {
      final c = s.charge, r = p.metre * (.05 + .13 * c) * (1 + .1 * math.sin(t * 50));
      canvas.drawCircle(m, r, Paint()
        ..blendMode = BlendMode.plus
        ..shader = RadialGradient(colors: [Color.fromRGBO(255, 60, 40, .9 * c), const Color(0x00FF2010)]).createShader(Rect.fromCircle(center: m, radius: r)));
      canvas.drawCircle(m, math.max(1.5, p.metre * .012), Paint()..color = Color.fromRGBO(255, 215, 205, .4 + .6 * c));
      final star = Paint()
        ..strokeWidth = 1.2
        ..color = Color.fromRGBO(255, 120, 100, .7 * c);
      canvas.drawLine(m - Offset(r * 1.7, 0), m + Offset(r * 1.7, 0), star);
    }
    if (s.flash > 0) {
      final r = p.metre * .30 * (.5 + .5 * s.flash);
      canvas.drawCircle(m, r, Paint()
        ..blendMode = BlendMode.plus
        ..shader = RadialGradient(colors: [Color.fromRGBO(255, 238, 220, s.flash), Color.fromRGBO(255, 80, 45, s.flash * .6), const Color(0x00FF3010)], stops: const [0, .3, 1]).createShader(Rect.fromCircle(center: m, radius: r)));
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
