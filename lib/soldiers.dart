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
enum Act { run, hidden, rise, aim, burst, duck, hit, dead, walk, toss }

/// What kind of fighter he is. All but the first come only in survival.
/// assault: walks at the player in the open, shooting.
/// grenadier: throws grenades that can be shot in the air.
/// marksman: one long, heavy, exact shot.
/// heavy: armoured, takes twice as much.
enum Kind { rifle, assault, grenadier, marksman, heavy }

/// An enemy grenade on its way to the player. Metres from the phone, y up.
class Nade {
  static const flight = 2.1;
  final Soldier by;
  final V3 from, to;
  final double damage;
  double t = 0;
  Nade(this.by, this.from, this.to, this.damage);

  V3 get at {
    final k = (t / flight).clamp(0.0, 1.0);
    return from + (to - from) * k + V3(0, 4 * (.5 + (to - from).length * .12) * k * (1 - k), 0);
  }

  double get dist => at.length;
  Offset? on(WorldView v) {
    final p = at, d = p.length;
    return v.project(math.atan2(p.x, p.z) * 180 / math.pi, math.asin((p.y / d).clamp(-1.0, 1.0)) * 180 / math.pi);
  }

  /// Radius on the screen; the flight brings it closer and bigger.
  double size(WorldView v) => v.pixels(.11, dist);
}

/// Something solid standing in the room that soldiers hide behind.
class Cover {
  final int id;
  final String kind; // barrier, bags, crates, or open: a spot without cover
  bool get open => kind == 'open';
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
  final Kind kind;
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
  double up = 0; // 0 down behind the cover, 1 all the way up
  bool tossed = false; // has thrown since he last came out

  // the run: where from and to, and how long to speed up, run and stop
  double fx = 0, fz = 0, tx = 0, tz = 0, go = 0, cruise = 1, top = 1;
  int cycles = 1;
  String way = 'left';

  // the last picture, fading out when the movement changes
  String clip = '', fell = 'die';
  int shown = -1, before = -1;
  double fade = 0;

  bool get elite => boss || kind == Kind.heavy;
  bool get walks => kind == Kind.assault && cover.open;

  Soldier({
    required this.id,
    required this.boss,
    this.kind = Kind.rifle,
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
  double get charge => switch (act) {
        Act.aim => (t / aimTime).clamp(0.0, 1.0),
        Act.walk => ((t - SoldierDrill.walkTime) / aimTime).clamp(0.0, 1.0),
        _ => 0,
      };
}

/// SOLO against soldiers: endless waves. They run in, take cover, rise to aim
/// at the player, fire a short burst and duck. Every wave they stand further
/// away and show less of themselves: smaller targets. Later ones aim faster,
/// and new kinds of fighters join. Everything an enemy does is seen before it
/// hurts, at any wave, so practice always gets the player further.
class SoldierDrill {
  static const eye = 1.45; // the phone's height above the floor, metres
  static const maxHp = DroneDrill.maxHp;
  static const riseTime = .42, duckTime = .32, hitTime = .40, dieTime = .95, runSpeed = 3.7;
  static const startTime = .30, stopTime = .36, strideTime = .66; // of a run
  static const walkTime = .7, walkSpeed = .95, tossTime = 1.0, letGo = .56;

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
  static int countFor(int w) => math.min(18, 2 + (w * .7).floor());

  /// Survival: how much a soldier takes, and how long he aims. At first they
  /// give more time because they stand further away; then less and less, down
  /// to what a trained player can still beat.
  static double hpFor(int w) => 58 + math.min(w, 10) * 7.0 + math.max(0, w - 10) * 2.0;
  static double aimFor(int w) => w <= 8 ? 1.15 + w * .06 : math.max(.85, 1.63 - (w - 8) * .035);
  static double damageFor(int w) => DroneDrill.damageFor(w) + (w <= 21 ? 0 : math.min(15.0, (w - 21) * .3));

  /// The kind that leads a wave of survival; null: all sorts.
  static Kind? themeFor(int w) => w < 3 || w % 5 == 0
      ? null
      : switch (w % 10) { 3 => Kind.assault, 4 => Kind.grenadier, 6 => Kind.marksman, 7 => Kind.assault, 8 => Kind.grenadier, 9 => Kind.heavy, 2 => Kind.marksman, _ => null };
  static const _from = {Kind.assault: 3, Kind.grenadier: 4, Kind.marksman: 6, Kind.heavy: 8};
  Kind? get theme => orders == null ? themeFor(wave) : null;

  /// Survival: health back after every wave.
  static const breather = 70.0;

  /// Survival: every enemy aims this much longer (an upgrade of the player).
  double calm = 1;
  final List<Nade> nades = [];

  /// A grenade went off: beside the player, or in the air because it was shot.
  void Function(Nade n, bool shot)? onBoom;

  /// Survival: between two waves.
  bool get resting => orders == null && wave > 0 && _toSpawn == 0 && !_bossDue && !soldiers.any((s) => s.alive) && nades.isEmpty;

  Kind _kind() {
    if (orders != null) return Kind.rifle;
    int now(Kind k) => soldiers.where((s) => s.alive && s.kind == k).length;
    bool can(Kind k) => wave >= _from[k]! && now(k) < (k == Kind.assault ? 2 : wave < 12 ? 1 : 2);
    final lead = theme;
    if (lead != null && can(lead) && _rng.nextDouble() < .6) return lead;
    if (_rng.nextDouble() > math.min(.6, .06 + wave * .03)) return Kind.rifle;
    final all = _from.keys.where(can).toList();
    return all.isEmpty ? Kind.rifle : all[_rng.nextInt(all.length)];
  }

  /// A free spot between the covers.
  Cover _open(double looking) {
    final all = [for (final a in const [-17.0, 18.0, -31.0, 32.0, -4.0, 6.0]) _front! + a]
      ..removeWhere((y) => covers.any((c) => c.open && angleDiff(c.yaw, y).abs() < 9));
    double score(double y) => covers.fold(20.0, (a, c) => math.min(a, angleDiff(c.yaw, y).abs())) - angleDiff(y, looking).abs() * .25;
    all.sort((a, b) => score(b).compareTo(score(a)));
    final r = all.first * math.pi / 180, d = (small ? 3.9 : 7.0) * math.min(1.35, reachFor(level, small));
    final c = Cover(_coverIds++, 'open', math.sin(r) * d, math.cos(r) * d);
    covers.add(c);
    return c;
  }
  static int togetherFor(int w) => w >= 20 ? 5 : math.min(4, 1 + (w + 1) ~/ 3);

  /// How much further back wave [w] stands than the first one.
  static double reachFor(int w, bool small) => math.min(small ? 1.7 : 1.9, 1 + (w - 1) * .1);

  /// Chance that a soldier shows only his head.
  static double lowFor(int w) => ((w - 2) * .16).clamp(0.0, .85);

  /// Seconds he stays up after shooting, looking for the player.
  static double lingerFor(int w) => math.max(.8, math.min(2.2, .55 + (w - 1) * .15) - math.max(0, w - 12) * .06);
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
      s.fade = math.max(0, s.fade - dt / .09);
      final clip = _pose(s).$1, f = frameOf(s).$1;
      if (clip != s.clip && s.shown >= 0) {
        s.before = s.shown;
        s.fade = 1;
      }
      s.clip = clip;
      s.shown = f;
    }
    for (final n in [...nades]) {
      n.t += dt;
      if (n.t < Nade.flight) continue;
      nades.remove(n);
      onBoom?.call(n, false);
    }
    soldiers.removeWhere((s) => !s.alive && s.t > dieTime + 1.6);
  }

  void _startWave() {
    _called = false;
    if (wave > 0) hp = math.min(maxHp, hp + (orders == null ? breather : 45));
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
    final want = math.min(_spots.length, coversFor(level)) + covers.where((c) => c.open).length;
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
      final free = covers.where((c) => c.takenBy == null && !c.open).toList();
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
    final free = covers.where((c) => c.takenBy == null && !c.open && off(c) <= nextWithin).toList()..sort((a, b) => off(a).compareTo(off(b)));
    if (free.isEmpty) return;
    final s = soldiers.firstWhere((s) => s.alive);
    _leave(s);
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
    _run(s, false);
  }

  void _leave(Soldier s) {
    s.cover.takenBy = null;
    if (s.cover.open) covers.remove(s.cover);
  }

  /// Sets out for his cover. [still]: from a crouch, not already running.
  /// The steps are fitted to the way, so that he always stops on the same foot.
  void _run(Soldier s, bool still) {
    final (tx, tz) = _behind(s.cover, s.side);
    s
      ..fx = s.x
      ..fz = s.z
      ..tx = tx
      ..tz = tz
      ..go = still ? startTime : 0
      ..up = 0
      ..stride = 0;
    final dx = tx - s.x, dz = tz - s.z, left = math.sqrt(dx * dx + dz * dz), ramps = (s.go + stopTime) / 2;
    s.cruise = math.max(.5, left / _speed - ramps);
    s.top = left / (s.cruise + ramps);
    s.cycles = math.max(1, (s.cruise / (small ? .74 : strideTime)).round());
    // which way it looks from here, halfway
    final mx = s.x + dx / 2, mz = s.z + dz / 2, d = math.max(.1, math.sqrt(mx * mx + mz * mz));
    final toward = -(dx * mx + dz * mz) / d, across = (dx * mz - dz * mx) / d;
    s.way = '${toward > across.abs() * 1.1 ? 'near' : ''}${across > 0 ? 'right' : 'left'}';
    _go(s, Act.run);
  }

  bool _spawn(double looking) {
    double off(Cover c) => angleDiff(c.yaw, looking).abs();
    var free = covers.where((c) => c.takenBy == null && !c.open).toList()..sort((a, b) => off(a).compareTo(off(b)));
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
    final kind = boss ? Kind.rifle : _kind();
    final c = kind == Kind.assault ? _open(looking) : free[_rng.nextInt(free.length)];
    // runs in from the side, a little further back
    final way = angleDiff(c.yaw, _front!) >= 0 ? 1.0 : -1.0;
    final r = (c.yaw + way * 16) * math.pi / 180, far = c.dist + (small ? .5 : 2.5);
    final w = level;
    final sniper = kind == Kind.marksman, free4all = orders == null;
    final burst = sniper ? 1 : math.min(4, 1 + (w + 1) ~/ 3) + (boss ? 2 : 0);
    final s = Soldier(
      id: _ids++,
      boss: boss,
      kind: kind,
      hp: ((free4all ? hpFor(w) : 58 + w * 7.0) * (boss ? 6 : const {Kind.heavy: 2.2, Kind.assault: 1.25}[kind] ?? 1)).round(),
      // a whole burst that lands costs about what one drone shot does
      damage: (free4all ? damageFor(w) : DroneDrill.damageFor(w)) * (boss ? 1.5 : sniper ? 2.6 : 1.15) / burst * (orders?.hurt ?? 1) * mercy + 1,
      aimTime: free4all ? aimFor(w) * calm * (sniper ? 1.45 : 1) : math.min(1.9, 1.15 + w * .06),
      nerve: math.min(2.2, 1 + w * .07),
      burst: burst,
      x: math.sin(r) * far,
      z: math.cos(r) * far,
      cover: c,
    );
    c.takenBy = s.id;
    soldiers.add(s);
    _run(s, false);
    return true;
  }

  /// The place behind [c] where a soldier stands, seen from the player.
  (double, double) _behind(Cover c, double side) {
    if (c.open) return (c.x, c.z);
    final d = c.dist, ux = c.x / d, uz = c.z / d;
    return (c.x + ux * _gap + uz * side, c.z + uz * _gap - ux * side);
  }

  void _go(Soldier s, Act a) {
    s.act = a;
    s.t = 0;
  }

  void _hide(Soldier s) {
    _go(s, Act.hidden);
    s.wait = (s.cover.open ? .5 : 1) * (.9 + _rng.nextDouble() * 1.7) / s.nerve;
    s.up = 0;
    s.tossed = false;
  }

  void _act(Soldier s, double dt, void Function(Soldier s, bool hit) onShot, void Function(Soldier s)? onStep) {
    switch (s.act) {
      case Act.run:
        final a = s.go, dx = s.tx - s.fx, dz = s.tz - s.fz, all = math.max(.01, math.sqrt(dx * dx + dz * dz));
        final u = s.t - a - s.cruise; // since he began to stop
        if (u >= stopTime) {
          s.x = s.tx;
          s.z = s.tz;
          s.vx = s.vz = 0;
          s.peeks = 0;
          _hide(s);
          return;
        }
        final gone = s.t < a ? s.top * s.t * s.t / (2 * a) : s.top * (a / 2 + math.min(s.t - a, s.cruise) + (u <= 0 ? 0 : u - u * u / (2 * stopTime)));
        final v = s.top * (s.t < a ? s.t / a : (u <= 0 ? 1 : 1 - u / stopTime));
        s.vx = dx / all * v;
        s.vz = dz / all * v;
        s.x = s.fx + dx / all * gone;
        s.z = s.fz + dz / all * gone;
        final before = (s.stride * 2).floor();
        s.stride = ((s.t - a) / s.cruise).clamp(0.0, 1.0) * s.cycles; // two footfalls each
        if ((s.stride * 2).floor() != before) onStep?.call(s);
      case Act.hidden:
        // shuffles along to pop up somewhere else
        if (!s.cover.open) {
          final (tx, tz) = _behind(s.cover, s.side);
          final k = math.min(1.0, dt * 4);
          s.x += (tx - s.x) * k;
          s.z += (tz - s.z) * k;
        }
        if (s.t < s.wait) return;
        if (!s.cover.open && s.peeks >= 2 && _move(s)) return;
        s.peeks++;
        s.low = s.walks ? s.dist < _nearest + .1 && _rng.nextDouble() < .6 : _rng.nextDouble() < lowFor(level);
        if (s.kind == Kind.grenadier && s.peeks.isOdd && nades.isEmpty) s.low = false;
        _go(s, Act.rise);
      case Act.rise:
        s.up = math.min(1, s.up + dt / riseTime);
        if (s.up < 1) return;
        if (s.walks && !s.low && s.dist > _nearest) return _go(s, Act.walk);
        _go(s, s.kind == Kind.grenadier && s.peeks.isOdd && !s.low && nades.isEmpty ? Act.toss : Act.aim);
      case Act.walk:
        // at the player with the rifle up; stops to shoot
        final d = s.dist, step = walkSpeed * dt;
        if (d > _nearest) {
          s.x -= s.x / d * step;
          s.z -= s.z / d * step;
          final before = (s.stride * 2).floor();
          s.stride += step / .667; // metres a cycle, so the feet hold the floor
          if ((s.stride * 2).floor() != before) onStep?.call(s);
        }
        if (s.t >= walkTime + s.aimTime) _shoot(s);
      case Act.toss:
        if (!s.tossed && s.t >= tossTime * letGo) {
          s.tossed = true;
          final d = s.dist, k = small ? .9 : 1.2;
          nades.add(Nade(s, V3(s.x - .15 * s.z / d, 1.95 - eye, s.z + .15 * s.x / d), V3(s.x / d * k, -.35, s.z / d * k), (orders == null ? damageFor(level) : DroneDrill.damageFor(level)) * 2.6 + 12));
        }
        if (s.t >= tossTime) _duck(s);
      case Act.aim:
        if (s.t >= s.aimTime) _shoot(s);
      case Act.burst:
        if (s.shotsLeft > 0) {
          if (s.sinceShot < .15) return;
          s.shotsLeft--;
          s.sinceShot = 0;
          s.flash = 1;
          // the first round is aimed, the rest wander, more so from afar
          final first = s.shotsLeft == s.burst - 1;
          onShot(s, first || _rng.nextDouble() < (1.15 - s.dist * .055).clamp(.45, .9));
        } else if (s.walks && !s.low && s.dist > _nearest) {
          if (s.sinceShot > .3) _go(s, Act.walk);
        } else if (s.sinceShot > lingerFor(level)) {
          _duck(s);
        }
      case Act.duck:
        s.up = math.max(0, s.up - dt / duckTime);
        if (s.up <= 0) {
          s.side = (_rng.nextDouble() * 2 - 1) * .55 * (small ? .5 : 1);
          _hide(s);
        }
      case Act.hit:
        if (s.t < hitTime) return;
        s.up = 1;
        s.walks && s.dist > _nearest ? _go(s, Act.walk) : _duck(s);
      case Act.dead:
        // shot while running: he goes down in his own direction
        final k = math.max(0.0, 1 - s.t / .45);
        s.x += s.vx * k * dt;
        s.z += s.vz * k * dt;
    }
  }

  /// How close the ones in the open come.
  double get _nearest => small ? 2.7 : 3.6;

  void _shoot(Soldier s) {
    _go(s, Act.burst);
    s.shotsLeft = s.burst;
    s.sinceShot = 9;
  }

  /// The player shot it in the air.
  void pop(Nade n) {
    if (nades.remove(n)) onBoom?.call(n, true);
  }

  void _duck(Soldier s) => _go(s, Act.duck);

  /// Sprints to another free cover.
  bool _move(Soldier s) {
    final free = covers.where((c) => c.takenBy == null && !c.open && angleDiff(c.yaw, s.cover.yaw).abs() <= nextWithin).toList();
    if (free.isEmpty) {
      s.peeks = 0;
      return false;
    }
    s.cover.takenBy = null;
    s.cover = free[_rng.nextInt(free.length)]..takenBy = s.id;
    s.side = 0;
    _run(s, true);
    return true;
  }

  /// Applies a hit; true when it was the last one.
  bool hurt(Soldier s, int damage) {
    if (!s.alive) return false;
    s.hp -= damage;
    s.hitFlash = 1;
    if (s.boss && !_called && s.hp < s.maxHp / 2) {
      _called = true; // half beaten, he calls for help
      _toSpawn += 2;
    }
    if (s.hp <= 0) {
      if (s.act != Act.run) s.vx = s.vz = 0;
      final down = s.low || s.act == Act.hidden || ((s.act == Act.rise || s.act == Act.duck) && s.up < .55);
      s.fell = down && s.act != Act.run ? 'slump' : (_rng.nextBool() ? 'die' : 'fall');
      _go(s, Act.dead);
      _leave(s);
      killed++;
      return true;
    }
    // it throws his aim off; the boss shrugs most hits off
    final out = const {Act.rise, Act.aim, Act.burst, Act.walk, Act.toss}.contains(s.act);
    if (out && (!s.elite || _rng.nextDouble() < .12)) s.low || s.up < .7 ? _duck(s) : _go(s, Act.hit);
    return false;
  }

  /// A grenade went off at ([x], [z]): everyone near it, cover or not, with
  /// the damage he takes.
  List<(Soldier, int)> blast(double x, double z) => [
        for (final s in soldiers)
          if (s.alive)
            if (blastDamage(math.sqrt(math.pow(s.x - x, 2) + math.pow(s.z - z, 2))) case final d when d > 0) (s, d),
      ];

  /// Which movement he is in and how far through it, 0..1.
  (String, double) _pose(Soldier s) {
    switch (s.act) {
      case Act.run:
        final u = s.t - s.go - s.cruise;
        if (s.t < s.go) return ('${s.way}stop', 1 - s.t / s.go); // stopping, backwards
        return u > 0 ? ('${s.way}stop', u / stopTime) : (s.way, s.stride % 1);
      case Act.hidden:
        return ('rise', 0);
      case Act.rise || Act.duck:
        return (s.low ? 'lift' : 'rise', s.up);
      case Act.aim:
        return (s.low ? 'peek' : 'aim', 0);
      case Act.burst:
        return s.sinceShot < .14 ? (s.low ? 'peekfire' : 'fire', s.sinceShot / .14) : (s.low ? 'peek' : 'aim', 0);
      case Act.walk:
        return ('walk', s.stride % 1);
      case Act.toss:
        return ('throw', s.t / tossTime);
      case Act.hit:
        return ('hit', s.t / hitTime);
      case Act.dead:
        return (s.fell, s.t / (s.fell == 'slump' ? .6 : dieTime));
    }
  }

  /// Which picture shows him now, and whether it is mirrored (it never is:
  /// the rifle stays in the same hands).
  (int, bool) frameOf(Soldier s) {
    final (clip, k) = _pose(s);
    final (from, n) = soldierClips[clip]!;
    return (from + (k * n).floor().clamp(0, n - 1), false);
  }

  /// Metres he is lower than his picture shows.
  double _sink(Soldier s) {
    if (s.cover.open) return 0;
    return _deeper *
        switch (s.act) {
          Act.hidden => 1,
          Act.rise || Act.duck => s.low ? 1 : 1 - s.up,
          Act.aim || Act.burst => s.low ? 1 : 0,
          Act.run => math.max(s.t < s.go ? 1 - s.t / s.go : 0.0, ((s.t - s.go - s.cruise) / stopTime * 2 - 1).clamp(0.0, 1.0)),
          Act.dead => s.fell == 'slump' ? 1 : 0,
          _ => 0,
        };
  }

  Standing? placeOf(Soldier s, WorldView view) => standAt(view, s.yaw, s.dist, soldierCellW / soldierCellH * soldierTall, soldierTall, s.boss ? 1.1 : 1, _sink(s));
  Standing? coverPlace(Cover c, WorldView view) => standAt(view, c.yaw, c.dist, coverCellW / coverCellH * soldierTall, soldierTall, 1);

  Offset? muzzleOf(Soldier s, WorldView view) {
    final (f, flip) = frameOf(s);
    return placeOf(s, view)?.toScreen(soldierPoints[f].$1, flip);
  }

  /// What a shot at [p] meets first: a soldier, a cover, or nothing.
  ({Soldier? s, Cover? cover, bool head, Nade? nade}) at(Offset p, WorldView view) {
    for (final n in nades) {
      final c = n.on(view);
      if (c != null && (c - p).distance < math.max(26, n.size(view) * 2.2)) return (s: null, cover: null, head: false, nade: n);
    }
    final things = <(double, Object)>[
      for (final s in soldiers)
        if (s.alive) (s.dist, s),
      for (final c in covers) if (!c.open) (c.dist, c),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    for (final (_, o) in things) {
      if (o is Cover) {
        final m = coverPlace(o, view)?.toMetres(p);
        if (m == null) continue;
        final (w, h) = coverSolid[o.kind]!;
        if (m.dx.abs() < w * coverWide / 2 && m.dy > -.05 && m.dy < h * coverHigh) return (s: null, cover: o, head: false, nade: null);
        continue;
      }
      final s = o as Soldier, pl = placeOf(s, view);
      if (pl == null) continue;
      final (f, flip) = frameOf(s);
      final (_, headF, chestF) = soldierPoints[f];
      final q = pl.toMetres(p), head = pl.metresOf(headF, flip), chest = pl.metresOf(chestF, flip);
      // a hair of forgiveness, however far he stands
      final pad = 3 / pl.metre;
      if ((q - head).distance < .15 + pad) return (s: s, cover: null, head: true, nade: null);
      final hips = Offset(chest.dx, math.max(.15, chest.dy - .5));
      if (_near(q, chest, hips) < .25 + pad || _near(q, hips, Offset(hips.dx, .1)) < .22 + pad) return (s: s, cover: null, head: false, nade: null);
    }
    return (s: null, cover: null, head: false, nade: null);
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

  /// Where on the screen the picture can be, however it leans.
  Rect get area {
    final r = rect;
    final far = Offset(math.max(r.left.abs(), r.right.abs()), math.max(r.top.abs(), r.bottom.abs())).distance;
    final c = math.cos(angle).abs(), s = math.sin(angle).abs();
    // upright, only the picture itself; tilted, its box
    final mid = foot + Offset(-r.center.dy * math.sin(angle), r.center.dy * math.cos(angle));
    final box = Rect.fromCenter(center: mid, width: r.width * c + r.height * s, height: r.width * s + r.height * c).inflate(metre * .12);
    return box.intersect(Rect.fromCircle(center: foot, radius: far + metre * .2));
  }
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
      for (final c in drill.covers) if (!c.open) (c.dist, c),
      for (final p in props) (p.dist, p),
    ]..sort((a, b) => b.$1.compareTo(a.$1));
    // what is beside the screen is not drawn at all
    final screen = (Offset.zero & size).inflate(30);
    final seen = <Object>[];
    Rect? area;
    for (final (_, o) in things) {
      final p = o is Cover ? drill.coverPlace(o, view) : (o is Prop ? o.place(view) : drill.placeOf(o as Soldier, view));
      final a = p?.area;
      if (a == null || !a.overlaps(screen)) continue;
      seen.add(o);
      area = area?.expandToInclude(a) ?? a;
    }
    smeared(canvas, size, smear, area, () {
      for (final o in seen) {
        if (o is Cover) {
          _cover(canvas, o);
        } else if (o is Prop) {
          o.paint(canvas, pics, view, _paint);
        } else {
          _body(canvas, o as Soldier);
        }
      }
    });
    // light and markers stay readable over everything
    for (final p in props) {
      p.mark(canvas, size, view, keep);
    }
    for (final n in drill.nades) {
      _nade(canvas, n);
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

  /// An enemy grenade: it tumbles in, with a ring that closes until it goes off.
  void _nade(Canvas canvas, Nade n) {
    final c = n.on(view);
    if (c == null) return;
    final r = math.max(9.0, n.size(view)), left = 1 - n.t / Nade.flight, img = pics['frag'];
    if (img != null) {
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(n.t * 9);
      final h = r * 2.6;
      canvas.drawImageRect(img, Offset.zero & Size(img.width.toDouble(), img.height.toDouble()), Rect.fromCenter(center: Offset.zero, width: h * img.width / img.height, height: h), _paint(1, .5));
      canvas.restore();
    }
    canvas.drawCircle(c, r * 1.5 + 34 * left, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = Color.fromRGBO(255, 64, 44, .55 + .45 * (1 - left)));
  }

  Paint _paint(double alpha, double least) => roomBrush(alpha, least, light);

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
    final elite = s.elite ? pics['elite'] : null, img = elite ?? soldier, p = drill.placeOf(s, view);
    if (img == null || p == null) return;
    final (f, _) = drill.frameOf(s);
    final gone = s.alive ? 1.0 : (1 - (s.t - SoldierDrill.dieTime - .9) / .7).clamp(0.0, 1.0);
    final fade = math.min((s.age / .5).clamp(0.0, 1.0), gone);
    canvas.save();
    canvas.translate(p.foot.dx, p.foot.dy);
    canvas.rotate(p.angle);
    footShadow(canvas, p.metre, .42 * fade);
    if (p.sink > 0) canvas.clipRect(Rect.fromLTRB(p.rect.left, p.rect.top, p.rect.right, p.metre * .05));
    // the chest moves as he breathes
    if (s.alive && s.act != Act.run) canvas.scale(1, 1 + .0035 * math.sin(s.age * 2.4 + s.id));
    final k = img.width / soldierSheetW;
    void draw(int f, Paint paint) {
      final (x, y, w, h, ox, oy) = soldierCells[f];
      final r = p.rect, m = r.width / soldierCellW;
      canvas.drawImageRect(img, Rect.fromLTWH(x * k, y * k, w * k, h * k), Rect.fromLTWH(r.left + ox * m, r.top + oy * m, w * m, h * m), paint);
    }

    draw(f, _paint(fade, .42));
    if (s.fade > 0 && s.before >= 0) draw(s.before, _paint(fade * s.fade, .42));
    if (s.elite && elite == null) draw(f, Paint()..colorFilter = const ColorFilter.mode(Color(0x38A01010), BlendMode.srcATop));
    if (s.hitFlash > .4) draw(f, Paint()..colorFilter = ColorFilter.mode(Color.fromRGBO(255, 225, 190, (s.hitFlash - .4) * .7), BlendMode.srcATop));
    canvas.restore();
  }

  /// The sight glint that warns of a shot, and the flash of the shot itself.
  void _light(Canvas canvas, Soldier s, Standing p) {
    if (s.charge <= 0 && s.flash <= 0) return;
    final (f, flip) = drill.frameOf(s);
    final m = p.toScreen(soldierPoints[f].$1, flip);
    if (s.charge > 0) {
      if (s.kind == Kind.marksman) {
        // his laser finds the player: thin at first, then steady
        final to = Offset(view.size.width / 2 + math.sin(t * 3 + s.id) * 60 * (1 - s.charge), view.size.height * 1.05);
        canvas.drawLine(m, to, Paint()
          ..strokeWidth = 1 + 1.4 * s.charge
          ..color = Color.fromRGBO(255, 40, 30, .18 + .5 * s.charge));
      }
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
