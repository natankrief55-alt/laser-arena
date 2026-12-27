import 'dart:math' as math;

import 'drones.dart';
import 'operations.dart';
import 'props.dart';
import 'soldiers.dart';
import 'world.dart';

/// Why a mission was lost.
enum Loss { down, post, medic, hostages, time }

/// A mission while it is played: whom we guard, the clock, and how it ends.
class OpRun {
  static const allowed = 2; // hostage hits; one more and the mission is lost
  static const coverBelow = -28.0; // the phone pointed this low: in cover

  final Op op;
  final bool small;
  final SoldierDrill? troop;
  final DroneDrill? drill;
  final math.Random _rng;
  final List<Prop> props = [];

  double time = 0;
  int hostagesHit = 0;
  bool covered = false;
  bool won = false;
  Loss? lost;
  double _after = 0, _frontWas = double.nan;

  OpRun(this.op, {this.small = false, this.troop, this.drill, int? seed}) : _rng = math.Random(seed) {
    switch (op.job) {
      case Job.defend:
        props.add(Prop(PropKind.post, 'post', -15, small ? 3.8 : 5.3));
      case Job.escort:
        props.add(Prop(PropKind.medic, 'medic', -_way, small ? 3.3 : 4.6));
      case Job.rescue:
        final spots = small ? const [(-22.0, 3.5), (8.5, 3.3), (27.0, 3.6)] : const [(-16.0, 5.0), (18.0, 5.4), (0.0, 6.3)];
        for (var i = 0; i < op.hostages; i++) {
          final s = spots[i];
          props.add(Prop(PropKind.hostage, (op.index + i).isEven ? 'man' : 'woman', s.$1, s.$2)..t = i * .7);
        }
      default:
    }
  }

  static const _way = 24.0; // the medic goes from one side of the fight to the other

  bool get over => won || lost != null;
  bool get _clear => troop?.over ?? drill!.over;
  int get wave => troop?.wave ?? drill!.wave;
  int get left => troop?.toGo ?? drill!.toGo;
  int? get secondsLeft => op.limit == null ? null : math.max(0, (op.limit! - time).ceil());
  Prop? get guarded => props.where((p) => p.kind != PropKind.hostage).firstOrNull;

  void tick(double dt, WorldView view) {
    if (over) return;
    final front = troop != null ? troop!.front : drill!.front;
    covered = op.job == Job.stealth && view.elev < coverBelow;
    for (final p in props) {
      p.age += dt;
      p.t += dt;
      p.hitFlash = math.max(0, p.hitFlash - dt * 3);
      if (front != null) p.yaw = front + p.off;
    }
    // the fight moved with the player: ours are there too
    if (front != null && !_frontWas.isNaN && angleDiff(front, _frontWas).abs() > 5) {
      for (final p in props) {
        p.age = 0;
      }
    }
    if (front != null) _frontWas = front;
    if (wave == 0) return; // the clock starts with the first enemies
    if (!_clear) time += dt;
    if (op.limit != null && time >= op.limit! && !_clear) {
      lost = Loss.time;
      return;
    }
    if (op.job == Job.escort) _walk(dt);
    if (!_clear) return;
    _after += dt;
    switch (op.job) {
      case Job.rescue:
        // free: they get up and run to the player
        for (final (i, p) in props.indexed) {
          final t = _after - i * .25;
          if (t < 0) continue;
          p.play(t < .55 ? 'up' : 'front');
          if (t < .55) continue;
          p.dist = math.max(1.6, p.dist - dt * 2.7);
          if (p.dist < 2.4) p.gone = math.min(1, p.gone + dt * 2.4);
        }
        if (props.every((p) => p.gone >= 1) || _after > 4) won = true;
      case Job.escort:
        if (guarded!.gone >= 1) won = true;
      default:
        if (_after > 1.1) won = true;
    }
  }

  /// From cover to cover: a step forward for every wave that is beaten.
  void _walk(double dt) {
    final p = guarded!, all = op.orders.waves.length, done = _clear ? all : wave - 1;
    final to = -_way + 2 * _way * done / all, step = 2.3 * dt / p.dist * 57.3;
    if (p.off < to - .01) {
      p.off = math.min(to, p.off + step);
      p.flip = true; // the pictures run to the left
      p.play('side');
    } else if (_clear) {
      p.gone = math.min(1, p.gone + dt * 1.8);
    } else {
      p.play('fear');
      p.flip = false;
    }
  }

  /// Whom an enemy fires at when not at the player.
  Prop? pick() {
    final p = guarded;
    return p != null && p.gone == 0 && _rng.nextDouble() < .5 ? p : null;
  }

  /// An enemy round of [damage] landed on [p].
  void struck(Prop p, double damage) {
    if (over || _clear) return;
    p.hitFlash = 1;
    p.hp -= damage / DroneDrill.damageFor(op.level) * (op.job == Job.defend ? .036 : .042) * Ops.mercy(op);
    if (p.hp <= 0) {
      p.hp = 0;
      lost = p.kind == PropKind.post ? Loss.post : Loss.medic;
    }
  }

  /// A second chance: whom we guard is patched up, and the mission goes on.
  void save(double part) {
    lost = null;
    final p = guarded;
    if (p != null) p.hp = math.max(p.hp, part);
  }

  /// The player hit one of ours. True when it cost something.
  bool friendly(Prop p) {
    if (over || _clear || p.hitFlash > .3) return false;
    p.hitFlash = 1;
    if (p.kind == PropKind.medic) {
      p.hp = math.max(.02, p.hp - .15);
      return true;
    }
    hostagesHit++;
    if (hostagesHit > allowed) lost = Loss.hostages;
    return true;
  }
}
