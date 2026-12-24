import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:laser_arena/drones.dart';
import 'package:laser_arena/gear.dart';
import 'package:laser_arena/i18n.dart';
import 'package:laser_arena/op_run.dart';
import 'package:laser_arena/operations.dart';
import 'package:laser_arena/props.dart';
import 'package:laser_arena/season.dart';
import 'package:laser_arena/settings.dart';
import 'package:laser_arena/soldiers.dart';
import 'package:laser_arena/wallet.dart';
import 'package:laser_arena/world.dart';
import 'package:shared_preferences/shared_preferences.dart';

const size = Size(915, 412), dt = 1 / 30;
final monday = DateTime(2026, 12, 21);

/// A phone held upright and level in the room, turned to [yaw] and [elev].
WorldView look(double yaw, [double elev = 0, double zoom = 1]) {
  const k = math.pi / 180;
  final e = elev * k, y = yaw * k;
  // the room's axes seen from the phone (landscape, camera along -z)
  final up = V3(math.cos(e), 0, -math.sin(e));
  final ahead = V3(math.sin(e), 0, -math.cos(e)) * math.cos(y) - const V3(0, -1, 0) * math.sin(y);
  return WorldView(size, up, ahead, zoom: zoom);
}

/// Plays a mission like an average player: half a second to notice an enemy,
/// turns 45 degrees a second, and misses more than half of the shots.
({OpRun run, OpResult r}) play(Op op, {double skill = .4, double react = .5, int seed = 1, bool small = false, double mercy = 1}) {
  final troop = op.soldiers ? SoldierDrill(seed, small, op.orders, mercy) : null, drill = op.soldiers ? null : DroneDrill(seed, small, op.orders, mercy);
  final run = OpRun(op, small: small, troop: troop, drill: drill, seed: seed), rng = math.Random(seed);
  var yaw = 0.0, elev = 0.0, cool = 0.0, hp = DroneDrill.maxHp, t = 0.0, mag = 30;
  var shots = 0, hits = 0, heads = 0;
  Object? was;
  var seen = 0.0; // seconds since a new one was noticed
  final sniper = op.job == Job.sniper, every = sniper ? 1.5 : .28, dmg = sniper ? 180 : 44;
  void struck(double damage, bool lands) {
    if (!lands || run.covered) return;
    final p = run.pick();
    if (p != null) return run.struck(p, damage);
    if (rng.nextDouble() < .85) hp -= damage;
  }

  while (!run.over && t < 400) {
    t += dt;
    final v = look(yaw, elev);
    if (troop != null) {
      troop.tick(dt, v, (s, hit) => struck(s.damage, hit));
    } else {
      drill!.tick(dt, v, (d) => struck(d.damage, true));
    }
    run.tick(dt, v);
    if (hp <= 0) run.lost = Loss.down;
    cool -= dt;
    // the one that can be hit now and is nearest to the sight
    double? toYaw, toElev;
    Object? foe;
    if (troop != null) {
      final up = [for (final s in troop.soldiers) if (s.alive && s.act != Act.hidden && s.act != Act.duck) s]..sort((a, b) => angleDiff(a.yaw, yaw).abs().compareTo(angleDiff(b.yaw, yaw).abs()));
      if (up.isNotEmpty) {
        foe = up.first;
        toYaw = up.first.yaw;
        toElev = -math.atan2(.3, up.first.dist) * 57.3;
      }
    } else {
      final up = [for (final d in drill!.drones) if (d.alive) d]..sort((a, b) => angleDiff(a.yaw, yaw).abs().compareTo(angleDiff(b.yaw, yaw).abs()));
      if (up.isNotEmpty) {
        foe = up.first;
        toYaw = up.first.yaw;
        toElev = up.first.elev;
      }
    }
    final duck = op.job == Job.stealth && troop!.soldiers.any((s) => (s.act == Act.aim && s.charge > .55) || (s.act == Act.burst && s.shotsLeft > 0));
    if (duck) toElev = -40;
    if (toYaw == null && !duck) continue;
    if (!identical(foe, was)) {
      was = foe;
      seen = 0;
    }
    if ((seen += dt) < react && !duck) continue;
    final dy = toYaw == null ? 0.0 : angleDiff(toYaw, yaw), de = (toElev ?? 0) - elev, step = 45 * dt, far = math.sqrt(dy * dy + de * de), k = far <= step ? 1.0 : step / far;
    yaw += dy * k;
    elev += de * (duck ? math.min(1, 130 * dt / math.max(.01, de.abs())) : k);
    if (duck || far > 3 || cool > 0) continue;
    cool = every;
    if (--mag == 0) {
      mag = 30;
      cool = 2;
    }
    shots++;
    if (rng.nextDouble() > skill) continue;
    hits++;
    final head = rng.nextDouble() < .25;
    if (foe is Soldier) {
      if (head) heads++;
      troop!.hurt(foe, dmg * (head ? 3 : 1));
    } else if (foe is Drone) {
      drill!.hurt(foe, dmg);
    }
  }
  return (run: run, r: OpResult(hp: math.max(0, hp / DroneDrill.maxHp), guarded: run.guarded?.hp ?? 1, secs: run.time, heads: heads, hits: hits, shots: shots, hostagesHit: run.hostagesHit, killed: troop?.killed ?? drill!.killed));
}

Future<void> fresh({String? ops}) async {
  SharedPreferences.setMockInitialValues({'coins': 0, if (ops != null) 'ops': ops});
  Season.id = 1;
  Season.on = true;
  Ops.apply({'on': true, 'extra': []});
  await Settings.load();
  await Wallet.load();
  await Ops.load();
  await Season.load(monday);
}

void main() {
  setUp(fresh);

  test('a hundred missions, each chapter ends with a boss', () {
    expect(Ops.chapters.length, 10);
    expect(Ops.all.length, 100);
    expect([for (final o in Ops.all) o.id], List.generate(100, (i) => i + 1));
    for (final c in Ops.chapters) {
      expect(c.ops.last.job, Job.boss);
      expect(c.ops.map((o) => o.job).toSet().length, greaterThanOrEqualTo(6), reason: '${c.n}');
      // never the same thing twice in a row
      for (var i = 1; i < c.ops.length; i++) {
        final a = c.ops[i - 1], b = c.ops[i];
        expect(a.job == b.job && a.soldiers == b.soldiers, isFalse, reason: '${b.id}');
      }
    }
    for (final o in Ops.all) {
      expect(o.goals.length, 2);
      expect(o.enemies, inInclusiveRange(4, 45), reason: '${o.id}');
    }
  });

  test('every mission can be won, gets harder, and ours never stand behind the player', () {
    final out = <String>[], wins = <double>[];
    for (final o in Ops.all) {
      var won = 0;
      var secs = 0.0, hp = 0.0, guarded = 0.0, stars = 0;
      const n = 6;
      for (var s = 0; s < n; s++) {
        final g = play(o, seed: s + 1, small: s.isOdd, skill: .32 + .013 * o.chapter);
        if (g.run.won) {
          won++;
          stars += 1 + o.goals.where((x) => x.met(g.r)).length;
        }
        secs += g.r.secs / n;
        hp += g.r.hp / n;
        guarded += g.r.guarded / n;
        final front = g.run.troop?.front ?? g.run.drill!.front!;
        for (final p in g.run.props) {
          expect(angleDiff(p.yaw, front).abs(), lessThan(32));
        }
      }
      wins.add(won / n);
      out.add('${o.chapter}-${o.index}\t${o.job.name}${o.soldiers ? '' : '*'}\tn=${o.enemies}\twon $won/$n\t${secs.round()}s\thp ${(hp * 100).round()}\tours ${(guarded * 100).round()}\tstars ${(stars / math.max(1, won)).toStringAsFixed(1)}\tlimit ${o.limit ?? '-'}\t${o.goals.map((g) => '${g.kind.name}${g.n}').join(' ')}');
    }
    // ignore: avoid_print
    print(out.join('\n'));
    expect(wins.take(10).reduce((a, b) => a + b) / 10, greaterThan(.85), reason: 'the first chapter is easy');
    for (final (i, w) in wins.indexed) {
      expect(w, greaterThan(0), reason: '${i + 1}');
    }
  });

  test('nobody wins by standing still: the guarded post falls', () {
    for (final o in Ops.all.where((o) => o.job == Job.defend || o.job == Job.escort)) {
      final g = play(o, skill: 0);
      expect(g.run.won, isFalse, reason: '${o.id}');
    }
  });

  test('in cover nothing hits, and shooting waits', () {
    final o = Ops.all.firstWhere((o) => o.job == Job.stealth), troop = SoldierDrill(3, false, o.orders);
    final run = OpRun(o, troop: troop);
    run.tick(dt, look(0, -40));
    expect(run.covered, isTrue);
    run.tick(dt, look(0, -10));
    expect(run.covered, isFalse);
    // looking down does not move the fight
    troop.tick(dt, look(5, -40), (_, __) {});
    final f = troop.front;
    for (var i = 0; i < 300; i++) {
      troop.tick(dt, look(60, -60), (_, __) {});
    }
    expect(troop.front, f);
  });

  test('the fight and ours follow the player when they turn', () {
    final o = Ops.all.firstWhere((o) => o.job == Job.rescue), troop = SoldierDrill(3, false, o.orders), run = OpRun(o, troop: troop);
    for (var i = 0; i < 120; i++) {
      troop.tick(dt, look(0), (_, __) {});
      run.tick(dt, look(0));
    }
    for (var i = 0; i < 90; i++) {
      troop.tick(dt, look(130), (_, __) {});
      run.tick(dt, look(130));
    }
    for (final p in run.props) {
      expect(angleDiff(p.yaw, 130).abs(), lessThan(40));
    }
  });

  test('hostages: a hit costs a star, the third one the mission', () {
    final o = Ops.all.firstWhere((o) => o.job == Job.rescue), run = OpRun(o, troop: SoldierDrill(1, false, o.orders));
    final p = run.props.first;
    expect(run.friendly(p), isTrue);
    expect(run.friendly(p), isFalse, reason: 'one burst is one hit');
    expect(o.goals.first.met(OpResult(hostagesHit: run.hostagesHit)), isFalse);
    for (var i = 0; i < 2; i++) {
      p.hitFlash = 0;
      run.friendly(p);
    }
    expect(run.lost, Loss.hostages);
  });

  test('a shot meets a hostage where it is drawn', () {
    final p = Prop(PropKind.hostage, 'man', 10, 5)..yaw = 10, v = look(0);
    expect(p.at(p.place(v)!.fromMetres(const Offset(0, .8)), v), isTrue);
    expect(p.at(p.place(v)!.fromMetres(const Offset(.6, .8)), v), isFalse);
    expect(p.at(p.place(v)!.fromMetres(const Offset(0, 1.5)), v), isFalse, reason: 'on their knees');
  });

  test('stars, unlocking and pay', () async {
    final ops = Ops.all;
    expect((Ops.open(ops[0]), Ops.open(ops[1])), (true, false));
    final a = Ops.won(ops[0], const OpResult(hp: .2, heads: 0));
    expect((a.stars, a.fresh), (1, 1));
    expect(Ops.open(ops[1]), isTrue);
    // the other stars come later and stay
    final b = Ops.won(ops[0], const OpResult(hp: .9, heads: 0));
    expect((b.stars, b.fresh), (2, 1));
    final c = Ops.won(ops[0], const OpResult(hp: .1, heads: 50, shots: 60, hits: 60));
    expect((c.stars, c.fresh), (3, 1));
    expect(Ops.won(ops[0], const OpResult(hp: 1, heads: 50)).fresh, 0);
    await Ops.load();
    expect(Ops.stars(ops[0]), 3);
    expect(Ops.next.id, 2);
  });

  test('losing again and again makes it lighter, a win ends that', () {
    final o = Ops.all.first;
    for (var i = 0; i < 9; i++) {
      Ops.lost(o);
    }
    expect(Ops.mercy(o), .6);
    expect(Ops.mercy(Ops.all[1]), 1);
    Ops.won(o, const OpResult());
    expect(Ops.mercy(o), 1);
  });

  test('the whole campaign and all achievements stay under the free limit', () async {
    const best = OpResult(hp: 1, guarded: 1, secs: 1, heads: 99, hits: 100, shots: 1);
    for (final o in Ops.all) {
      final p = Ops.won(o, best);
      expect(p.stars, greaterThanOrEqualTo(2), reason: '${o.id}');
      expect(p.prizes.length, o.job == Job.boss ? 2 : 0, reason: '${o.id}');
      // boss chests are handed out once
      expect(Ops.won(o, best).prizes, isEmpty);
    }
    expect(Ops.allStars, 300);
    Ops.did({'solo': 9999, 'head': 9999, 'wave': 99, 'win': 999, 'gear': 999, 'held': 99, 'saved': 999});
    while (Ops.waiting > 0) {
      Ops.claim(Feat.all.firstWhere((f) => f.ready));
    }
    final gear = Gear.values.fold(0, (a, g) => a + Wallet.stock(g) * g.rule.price);
    expect(Wallet.coins.value, lessThanOrEqualTo(Economy.weekly));
    expect(Wallet.coins.value + gear, lessThan(Economy.season));
    // eight more weeks of playing: coins and gifts together stay under the season's limit
    expect(gear, inInclusiveRange(300, 900));
  });

  test('an achievement is taken once per step', () {
    final f = Feat.all.first;
    expect(Ops.claim(f), isNull);
    Ops.did({'solo': 60, 'kill': 45});
    expect(f.ready, isTrue);
    final x = Season.xp;
    expect(Ops.claim(f)!.xp, Feat.xp[0]);
    expect(Season.xp, x + Feat.xp[0]);
    expect(Ops.claim(f), isNull);
    expect((f.tier, f.goal), (1, 1000));
  });

  test('no campaign missions when the admin switched it off', () async {
    for (var d = 0; d < 40; d++) {
      Ops.apply({'on': false});
      await Season.load(monday.add(Duration(days: d)));
      final m = [...Season.daily, ...Season.weekly];
      expect(m.any((x) => x.kind == 'ops'), isFalse);
      expect(Season.daily.map((x) => x.kind).toSet().length, 3);
    }
    Ops.apply({'on': true});
  });

  test('chapters from the admin', () {
    Ops.apply({'extra': {'a': {'name': 'ICE', 'jobs': 'cCdrTspeDb'}, 'b': {'name': 'BAD', 'jobs': 'xyz'}}});
    expect(Ops.chapters.length, 11);
    expect(Ops.chapters.last.name, 'ICE');
    expect(Ops.all.last.id, 110);
    expect(Ops.parse(1, 'cCdrTspeD'), isNull);
    Ops.apply({'extra': []});
  });

  test('every mission has its words in every language', () {
    for (var l = 0; l < Lang.codes.length; l++) {
      Lang.index.value = l;
      for (final o in Ops.all) {
        for (final s in [o.title, o.brief, for (final g in o.goals) g.title]) {
          expect(s.contains('{') || s.contains('goal_') || s.contains('job_'), isFalse, reason: s);
        }
      }
      for (final f in Feat.all) {
        expect(f.title.startsWith('ach_') || f.about.startsWith('ad_'), isFalse);
      }
    }
    Lang.index.value = 0;
  });
}
