import 'dart:io' as io;
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart' hide Act;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laser_arena/i18n.dart';
import 'package:laser_arena/perks.dart';
import 'package:laser_arena/soldier_data.dart';
import 'package:laser_arena/soldiers.dart';
import 'package:laser_arena/world.dart';

const size = Size(832, 384), dt = 1 / 60;
WorldView ahead() => (Attitude()..gravity(const V3(9.81, 0, 0))).view(size);

/// A pretend player with the rifle: how fast he finds a target, how often he
/// hits, how many of the hits are heads.
class Bot {
  final double react, aim, head;
  const Bot(this.react, this.aim, this.head);
}

const novice = Bot(.95, .32, .05), usual = Bot(.62, .48, .13), pro = Bot(.30, .80, .45);

const _best = [Perk.power, Perk.heads, Perk.armor, Perk.leech, Perk.plate, Perk.medic, Perk.calm];

/// Plays survival until he falls; the wave he got to.
int play(Bot b, int seed, {bool small = false, int stop = 60}) {
  final d = SoldierDrill(seed, small), v = ahead(), rng = math.Random(seed * 7 + 1), have = Perks();
  Soldier? target;
  var on = 0.0, next = 0.0, mag = 30, plate = 0.0, wave = 0, rested = 0, nadeSeen = 0.0;
  void hurt(double x) {
    x *= have.taken;
    final s = math.min(plate, x);
    plate -= s;
    d.hp -= x - s;
  }

  d.onBoom = (n, shot) {
    if (!shot) hurt(n.damage);
  };
  for (var i = 0; i < 60 * 3600; i++) {
    // his own head stays down now and then: a part of the fire misses him
    d.tick(dt, v, (s, hit) => hit ? hurt(s.damage) : null);
    if (d.hp <= 0) return d.wave;
    if (d.wave >= stop) return stop;
    if (d.wave != wave) {
      wave = d.wave;
      if (wave > 1) d.hp = math.min(SoldierDrill.maxHp, d.hp + have.perWave);
      plate = math.max(plate, SoldierDrill.maxHp * have.plate);
    }
    if (d.resting && rested != wave) {
      rested = wave;
      if (Perks.after(wave)) {
        // the better the player, the better he chooses
        final o = have.offer(rng);
        if (b.react < .5) o.sort((x, y) => _best.indexOf(x).compareTo(_best.indexOf(y)));
        final p = o.first;
        have.take(p);
        if (p == Perk.medic) d.hp = math.min(SoldierDrill.maxHp, d.hp + SoldierDrill.maxHp * .4);
        d.calm = have.calm;
      }
    }
    if (d.nades.isNotEmpty) {
      nadeSeen += dt;
      if (nadeSeen > b.react * 1.6 && rng.nextDouble() < b.aim * dt * 4) d.pop(d.nades.first);
      continue;
    }
    nadeSeen = 0;
    bool open(Soldier s) => s.alive && s.act != Act.hidden && (s.up > .5 || s.act == Act.run || s.cover.open);
    if (target == null || !open(target)) {
      target = (d.soldiers.where(open).toList()..sort((x, y) => y.charge.compareTo(x.charge))).firstOrNull;
      on = 0;
    }
    if (target == null) continue;
    on += dt;
    next -= dt;
    if (on < b.react * (target.low ? 1.25 : 1) || next > 0) continue;
    next = .115;
    if (--mag == 0) {
      mag = 30;
      next = 2.6;
    }
    final far = (6 / target.dist).clamp(.55, 1.0) * (target.low ? .6 : 1);
    if (rng.nextDouble() > b.aim * far) continue;
    final head = target.low || rng.nextDouble() < b.head;
    if (d.hurt(target, (18 * (head ? 2 : 1) * have.damage(head)).round()) && have.perKill > 0) d.hp = math.min(SoldierDrill.maxHp, d.hp + have.perKill);
  }
  return d.wave;
}

void main() {
  test('practice pays: each step up in skill gets clearly further, without an end', () {
    double mean(Bot b, {bool small = false}) => [for (var s = 1; s <= 12; s++) play(b, s, small: small)].reduce((a, c) => a + c) / 12;
    final n = mean(novice), u = mean(usual), p = mean(pro), ps = mean(pro, small: true);
    // ignore: avoid_print
    print('SURVIVAL novice $n usual $u pro $p pro in a small room $ps');
    expect(n, inInclusiveRange(3, 9));
    expect(u, greaterThan(n + 2));
    expect(p, greaterThan(u * 1.8));
    expect(p, greaterThan(25), reason: 'a professional goes on and on');
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('every kind joins in time, and the warning before a shot never disappears', () {
    final d = SoldierDrill(5), v = ahead(), first = <Kind, int>{};
    var shortest = 9.0, toss = 0, booms = 0, walked = 0.0;
    d.onBoom = (_, __) => booms++;
    for (var i = 0; i < 60 * 1500; i++) {
      d.tick(dt, v, (s, _) {});
      if (d.nades.length > toss) toss = d.nades.length;
      for (final s in [...d.soldiers]) {
        first.putIfAbsent(s.kind, () => d.wave);
        shortest = math.min(shortest, s.aimTime);
        if (s.act == Act.walk) walked += dt;
        if ((s.act == Act.burst && s.shotsLeft == 0) || (s.act == Act.duck && s.kind == Kind.grenadier)) d.hurt(s, 9999);
      }
      if (d.wave > 45) break;
    }
    expect(d.wave, greaterThan(20));
    expect(first.keys, containsAll(Kind.values));
    expect(first[Kind.assault], greaterThanOrEqualTo(3));
    expect(first[Kind.heavy], greaterThanOrEqualTo(8));
    expect(shortest, greaterThanOrEqualTo(.85));
    expect(toss, greaterThan(0));
    expect(booms, greaterThan(0));
    expect(walked, greaterThan(5));
  });

  test('he never jumps: position, height and picture change little by little', () {
    final v = ahead();
    // pictures that follow each other within one movement
    int step(int a, int b, int n) => math.min((a - b).abs(), n - (a - b).abs());
    for (final small in [false, true]) {
      final d = SoldierDrill(9, small), was = <int, (double, double, String, int)>{};
      var worst = 0.0, skip = 0;
      for (var i = 0; i < 60 * 240; i++) {
        d.tick(dt, v, (_, __) {});
        for (final s in d.soldiers) {
          final o = was[s.id];
          if (o != null && s.t > dt) {
            worst = math.max(worst, math.sqrt(math.pow(s.x - o.$1, 2) + math.pow(s.z - o.$2, 2)).toDouble());
            if (o.$3 == s.clip) skip = math.max(skip, step(s.shown, o.$4, soldierClips[s.clip]!.$2));
          }
          was[s.id] = (s.x, s.z, s.clip, s.shown);
        }
      }
      expect(worst, lessThan(.11), reason: 'metres in one picture of the screen');
      expect(skip, lessThanOrEqualTo(2));
    }
  });

  test('a grenade can be shot in the air, and it hurts those near it', () {
    final d = SoldierDrill(4), v = ahead();
    final by = Soldier(id: 1, boss: false, kind: Kind.grenadier, hp: 100, damage: 1, aimTime: 1, nerve: 1, burst: 1, x: 0, z: 6, cover: Cover(0, 'barrier', 0, 5.5));
    final n = Nade(by, const V3(0, .5, 6), const V3(0, -.35, 1.2), 50);
    d.nades.add(n);
    var shot = 0, hit = 0;
    d.onBoom = (_, s) => s ? shot++ : hit++;
    d.tick(.4, v, (_, __) {});
    final p = n.on(v)!;
    expect(d.at(p, v).nade, n);
    d.pop(n);
    d.pop(n);
    expect((shot, hit, d.nades.length), (1, 0, 0));
    d.nades.add(Nade(by, const V3(0, .5, 6), const V3(0, -.35, 1.2), 50));
    for (var i = 0; i < 200; i++) {
      d.tick(dt, v, (_, __) {});
    }
    expect(hit, 1);
  });

  test('upgrades add up and are never offered twice at once', () {
    final p = Perks(), rng = math.Random(1);
    for (var i = 0; i < 60; i++) {
      final o = p.offer(rng);
      expect(o.toSet().length, 3);
      p.take(o.first);
    }
    expect(p.of(Perk.calm), lessThanOrEqualTo(4));
    expect(p.damage(true), greaterThan(p.damage(false)));
    expect(p.taken, inExclusiveRange(0, 1));
    expect([for (var w = 1; w <= 12; w++) if (Perks.after(w)) w], [2, 4, 5, 7, 9, 10, 12]);
  });

  testWidgets('picture of the cards', skip: !io.Platform.environment.containsKey('RECOIL_SHOTS'), (t) async {
    t.view.physicalSize = const Size(2340, 1080);
    t.view.devicePixelRatio = 2.8;
    addTearDown(t.view.reset);
    for (final (f, files) in [('Rubik', ['Rubik-400', 'Rubik-700']), ('Teko', ['Teko-700'])]) {
      final l = FontLoader(f);
      for (final x in files) {
        l.addFont(rootBundle.load('assets/fonts/$x.ttf'));
      }
      await l.load();
    }
    Lang.index.value = 0;
    await t.pumpWidget(RepaintBoundary(key: const ValueKey('shot'), child: MaterialApp(debugShowCheckedModeBanner: false, home: Scaffold(body: PerkPicker(wave: 5, offer: const [Perk.power, Perk.medic, Perk.calm], have: Perks()..take(Perk.power), note: tr('pk_crate'), onPick: (_) {})))));
    for (final e in find.byType(Image).evaluate()) {
      await t.runAsync(() => precacheImage((e.widget as Image).image, e));
    }
    await t.pump();
    final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
    await t.runAsync(() async {
      final img = await b.toImage(pixelRatio: 2);
      io.File('${io.Platform.environment['RECOIL_SHOTS']}/perks.png').writeAsBytesSync((await img.toByteData(format: ImageByteFormat.png))!.buffer.asUint8List());
    });
  });

  testWidgets('the upgrade cards fit in every language', (t) async {
    addTearDown(t.view.reset);
    for (final (s, r) in const [(Size(1600, 720), 2.0), (Size(2340, 1080), 2.8)]) {
      t.view.physicalSize = s;
      t.view.devicePixelRatio = r;
      for (var l = 0; l < Lang.codes.length; l++) {
        Lang.index.value = l;
        for (var k = 0; k + 3 <= Perk.values.length; k += 2) {
          final have = Perks()..take(Perk.values[k]);
          Perk? got;
          await t.pumpWidget(MaterialApp(home: Scaffold(body: PerkPicker(key: UniqueKey(), wave: 25, offer: Perk.values.sublist(k, k + 3), have: have, note: tr('pk_crate'), onPick: (p) => got = p))));
          await t.pump(const Duration(milliseconds: 100));
          expect(t.takeException(), isNull, reason: Lang.code);
          await t.tap(find.text(tr('pk_${Perk.values[k + 1].name}')));
          await t.pump(const Duration(milliseconds: 300));
          expect(got, Perk.values[k + 1]);
        }
      }
    }
    Lang.index.value = 0;
  });
}
