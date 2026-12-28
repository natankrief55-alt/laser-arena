import 'dart:math' as math;

import 'weapons.dart';

/// The rules of a live fight. Every number can be changed from the admin
/// dashboard (config/combat) without a new version.
class Combat {
  /// Full health in a "health & damage" match.
  static int hp = 500;

  /// The part of a full health bar that a whole magazine takes when every
  /// single shot hits the head. Below 1: nobody falls to one magazine.
  static double magPower = .9;

  static double head = 1.5, body = 1, arms = .75, legs = .5;

  /// Right next to each other a head is too easy: its bonus shrinks to this.
  static double closeHead = 1.1;

  /// Most damage one player can do to another within a second, as a part of
  /// full health.
  static double perSecond = .35;

  /// Damage a grenade does at its very centre, as a part of full health.
  static double grenade = .6;

  /// Staying out of fire heals: after this many seconds, this much per second,
  /// up to this part of full health. Zero per second switches it off.
  static double healAfter = 8, healPerSecond = .04, healUpTo = .6;

  /// "First to N hits": the same player can be counted once in this time.
  static int hitGapMs = 1000;

  static void apply(Map m) {
    double n(String k, double old, double lo, double hi) => m[k] is num ? (m[k] as num).toDouble().clamp(lo, hi) : old;
    hp = n('hp', hp.toDouble(), 50, 5000).round();
    magPower = n('magPower', magPower, .1, 5);
    head = n('head', head, .1, 10);
    body = n('body', body, .1, 10);
    arms = n('arms', arms, 0, 10);
    legs = n('legs', legs, 0, 10);
    closeHead = n('closeHead', closeHead, .1, 10);
    perSecond = n('perSecond', perSecond, .05, 10);
    grenade = n('grenade', grenade, 0, 2);
    healAfter = n('healAfter', healAfter, 1, 120);
    healPerSecond = n('healPerSecond', healPerSecond, 0, 1);
    healUpTo = n('healUpTo', healUpTo, 0, 1);
    hitGapMs = n('hitGapMs', hitGapMs.toDouble(), 0, 10000).round();
  }

  static double zone(HitZone z, {double near = 0}) => switch (z) {
        HitZone.head => head + (math.min(head, closeHead) - head) * near.clamp(0.0, 1.0),
        HitZone.body => body,
        HitZone.arms => arms,
        HitZone.legs => legs,
      };

  /// Damage of one round (or pellet). [near]: 0 far away .. 1 face to face.
  static double damage(Weapon w, HitZone z, {double near = 0, int? full}) {
    final best = [head, body, arms, legs].reduce(math.max);
    return (full ?? hp) * magPower / ((w.baseMag ?? w.mag) * w.pellets * best) * zone(z, near: near);
  }

  /// How close someone is, from his shoulders' part of the picture's height.
  /// [zoom] is taken out. About 1 within a metre and a half, 0 beyond four.
  static double nearness(double shoulders, double zoom) => ((shoulders / zoom - .13) / (.34 - .13)).clamp(0.0, 1.0);
}

/// Gathers a shooter's hits on each enemy: keeps them under the damage limit
/// and sends them a few times a second instead of once per bullet.
class HitBook {
  final Map<String, List<(int, double)>> _done = {}; // what was dealt in the last second
  final Map<String, int> _counted = {};
  final Map<String, HitBatch> _open = {};

  /// How much of [damage] still gets through to [id].
  double allow(String id, double damage, int full, int now) {
    final l = _done.putIfAbsent(id, () => [])..removeWhere((e) => now - e.$1 >= 1000);
    final left = full * Combat.perSecond - l.fold(0.0, (a, e) => a + e.$2), d = damage.clamp(0.0, math.max(0.0, left)).toDouble();
    if (d > 0) l.add((now, d));
    return d;
  }

  /// "First to N hits": whether this hit counts.
  bool count(String id, int now) {
    final last = _counted[id];
    if (last != null && now - last < Combat.hitGapMs) return false;
    _counted[id] = now;
    return true;
  }

  /// [sure]: how surely the camera saw a person there.
  void add(String id, double damage, HitZone zone, int now, {double sure = 0}) => _open.putIfAbsent(id, () => HitBatch(now)).add(damage, zone, sure);

  /// The batches that are old enough to be sent.
  Map<String, HitBatch> due(int now, {int after = 220}) {
    final out = {
      for (final e in _open.entries)
        if (now - e.value.since >= after) e.key: e.value,
    };
    _open.removeWhere((k, _) => out.containsKey(k));
    return out;
  }

  void clear() {
    _done.clear();
    _counted.clear();
    _open.clear();
  }
}

class HitBatch {
  final int since;
  double damage = 0, sure = 0;
  int hits = 0;
  HitZone zone = HitZone.legs;
  HitBatch(this.since);

  void add(double d, HitZone z, [double s = 0]) {
    damage += d;
    sure = math.max(sure, s);
    hits++;
    if (z.index < zone.index) zone = z; // the best one is announced
  }
}
