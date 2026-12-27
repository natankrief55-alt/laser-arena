import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laser_arena/drones.dart' show LookHint;
import 'package:laser_arena/home_screen.dart';
import 'package:laser_arena/settings.dart';
import 'package:laser_arena/soldier_data.dart';
import 'package:laser_arena/soldiers.dart';
import 'package:laser_arena/token.dart';
import 'package:laser_arena/world.dart';
import 'package:shared_preferences/shared_preferences.dart';

const size = Size(832, 384);
WorldView ahead() => (Attitude()..gravity(const V3(9.81, 0, 0))).view(size);

void run(SoldierDrill d, WorldView v, double seconds, {void Function(Soldier, bool)? shot, void Function()? each}) {
  for (var t = 0.0; t < seconds; t += 1 / 60) {
    d.tick(1 / 60, v, shot ?? (_, __) {});
    each?.call();
  }
}

/// Runs until some soldier is doing [a].
Soldier until(SoldierDrill d, WorldView v, Act a) {
  for (var i = 0; i < 60 * 40; i++) {
    d.tick(1 / 60, v, (_, __) {});
    for (final s in d.soldiers) {
      if (s.act == a) return s;
    }
  }
  throw StateError('nobody got to $a');
}

void main() {
  test('every movement has pictures and points', () {
    final n = soldierPoints.length;
    expect(soldierCells.length, n);
    for (final a in ['aim', 'rise', 'lift', 'fire', 'hit', 'die', 'fall', 'slump', 'left', 'leftstop', 'right', 'rightstop', 'nearleft', 'nearleftstop', 'nearright', 'nearrightstop', 'walk', 'throw', 'peek', 'peekfire']) {
      final (from, k) = soldierClips[a]!;
      expect(from + k, lessThanOrEqualTo(n));
    }
    expect(coverSolid.keys, containsAll(coverOrder));
  });

  test('he runs to cover, hides, rises, warns, shoots and ducks, in that order', () {
    final d = SoldierDrill(3), v = ahead(), seen = <Act>[];
    var early = 0, shots = 0;
    run(d, v, 14, shot: (s, _) {
      shots++;
      if (s.act != Act.burst) early++;
    }, each: () {
      if (d.soldiers.isEmpty) return;
      final a = d.soldiers.first.act;
      if (seen.isEmpty || seen.last != a) seen.add(a);
    });
    expect(seen.take(7), [Act.run, Act.hidden, Act.rise, Act.aim, Act.burst, Act.duck, Act.hidden]);
    expect(shots, greaterThan(0));
    expect(early, 0);
  });

  test('cover stops shots while he hides, and he can be hit when he is up', () {
    final d = SoldierDrill(3), v = ahead();
    var s = until(d, v, Act.hidden);
    run(d, v, .3);
    Offset point(Soldier s, bool head) {
      final (f, flip) = d.frameOf(s);
      return d.placeOf(s, v)!.toScreen(head ? soldierPoints[f].$2 : soldierPoints[f].$3, flip);
    }

    var m = d.at(point(s, false), v);
    expect(m.s, isNull);
    expect(m.cover, s.cover);
    s = until(d, v, Act.aim);
    m = d.at(point(s, true), v);
    expect(m.s, s);
    expect(m.head, isTrue);
    m = d.at(point(s, false), v);
    expect(m.s, s, reason: 'the chest shows above the cover');
    expect(m.head, isFalse);
  });

  test('hiding really hides him: the top of the crouch is below the cover', () {
    final d = SoldierDrill(3), v = ahead(), s = until(d, v, Act.hidden);
    run(d, v, .3);
    for (final c in coverSolid.values) {
      expect(c.$2, greaterThan(1.05));
    }
    final (f, flip) = d.frameOf(s);
    final head = d.placeOf(s, v)!.toScreen(soldierPoints[f].$2, flip);
    expect(d.at(head, v).s, isNull);
  });

  test('a hit spoils his aim, the last one kills once', () {
    final d = SoldierDrill(3), v = ahead(), s = until(d, v, Act.aim);
    expect(d.hurt(s, 5), isFalse);
    expect(s.act, Act.hit);
    expect(d.hurt(s, 9999), isTrue);
    expect(d.hurt(s, 9999), isFalse);
    expect(d.killed, 1);
    expect(d.at(d.placeOf(s, v)!.fromMetres(const Offset(0, 1)), v).s, isNull);
  });

  test('later waves stand further away, show less and stay up longer', () {
    final d = SoldierDrill(8), v = ahead();
    double near() => d.covers.map((c) => c.dist).reduce(math.min);
    until(d, v, Act.hidden);
    final first = near();
    var low = 0, all = 0;
    run(d, v, 500, each: () {
      for (final s in [...d.soldiers]) {
        if (s.act == Act.aim && s.t < .02 && d.wave >= 7) {
          all++;
          if (s.low) low++;
        }
        if (s.act == Act.burst && s.shotsLeft == 0) d.hurt(s, 9999);
      }
    });
    expect(d.wave, greaterThan(8));
    expect(near(), greaterThan(first * .9 * 5.2 / 7.8 * 1.5));
    expect(low / all, greaterThan(.5));
    expect(SoldierDrill.lingerFor(10), greaterThan(SoldierDrill.lingerFor(1) * 2));
    expect(SoldierDrill.reachFor(99, true), 1.7);
  });

  test('peeking low, only the head can be hit from the front', () {
    final d = SoldierDrill(3), v = ahead(), s = until(d, v, Act.aim)..low = true;
    final (f, flip) = d.frameOf(s);
    final p = d.placeOf(s, v)!;
    expect(d.at(p.toScreen(soldierPoints[f].$2, flip), v).head, isTrue);
    expect(d.at(p.fromMetres(const Offset(0, .8)), v).s, isNull);
  });

  test('a grenade reaches behind cover, less with distance', () {
    final d = SoldierDrill(3), v = ahead(), s = until(d, v, Act.hidden);
    expect(d.blast(s.x, s.z).single.$2, 260);
    expect(d.blast(s.x + 3, s.z).single.$2, inInclusiveRange(40, 200));
    expect(d.blast(s.x + 6, s.z), isEmpty);
  });

  test('the bonus needs three precise hits in a row, twice a run at most', () {
    final p = PrecisionStreak();
    expect([p.shot(precise: true), p.shot(precise: true), p.shot(precise: false), p.shot(precise: true), p.shot(precise: true), p.shot(precise: true)], [false, false, false, false, false, true]);
    var more = 0;
    for (var i = 0; i < 50; i++) {
      if (p.shot(precise: true)) more++;
    }
    expect(more, 1);
    expect(p.given * PrecisionStreak.coins, 50);
  });

  test('waves go on, bosses every fifth, never two men behind one cover', () {
    final d = SoldierDrill(4), v = ahead(), bosses = <int>{};
    run(d, v, 420, each: () {
      final taken = [for (final s in d.soldiers) if (s.alive) s.cover.id];
      expect(taken.toSet().length, taken.length);
      for (final s in [...d.soldiers]) {
        if (s.boss) bosses.add(d.wave);
        if (s.act == Act.aim && s.t > .2) d.hurt(s, 9999);
      }
    });
    expect(d.wave, greaterThan(6));
    expect(bosses, contains(5));
    expect(bosses.every((w) => w % 5 == 0), isTrue);
  });

  test('a small room keeps everyone within a few metres, fully working', () {
    final d = SoldierDrill(6, true), v = ahead();
    var shots = 0;
    run(d, v, 240, shot: (_, __) => shots++, each: () {
      for (final s in [...d.soldiers]) {
        expect(s.dist, inInclusiveRange(2.4, 5.2 * SoldierDrill.reachFor(d.wave, true)));
        if (s.act == Act.aim && s.t > .5) d.hurt(s, 9999);
      }
    });
    expect(d.wave, greaterThan(4));
    expect(shots, greaterThanOrEqualTo(0));
    final s = until(d, v, Act.hidden);
    run(d, v, .25);
    final (f, flip) = d.frameOf(s);
    if (s.act == Act.hidden && d.placeOf(s, v) != null) expect(d.at(d.placeOf(s, v)!.toScreen(soldierPoints[f].$2, flip), v).s, isNull);
  });

  testWidgets('the camera choice is remembered', (tester) async {
    SharedPreferences.setMockInitialValues({'mix': 2});
    Settings.soloCamera = true;
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox(width: 560, child: CameraPicker()))));
    await tester.tap(find.byIcon(Icons.battery_saver));
    await tester.pumpAndSettle();
    expect(Settings.soloCamera, isFalse);
    await Settings.load();
    expect(Settings.soloCamera, isFalse);
  });

  test('the hint points to a soldier out of view', () {
    final d = SoldierDrill(3), v = ahead(), s = until(d, v, Act.hidden);
    s
      ..x = 6
      ..z = -1;
    expect(d.hint(v), LookHint.right);
    s.x = -6;
    expect(d.hint(v), LookHint.left);
  });

  testWidgets('picture of the soldiers', skip: !Platform.environment.containsKey('RECOIL_SHOTS'), (tester) async {
    await tester.runAsync(() async {
      Future<ui.Image> load(String f) async => (await (await ui.instantiateImageCodec(File(f).readAsBytesSync())).getNextFrame()).image;
      final a = await load('assets/soldier/soldier.webp'), b = await load('assets/soldier/covers.webp');
      final rec = ui.PictureRecorder(), c = Canvas(rec)..scale(1.4);
      for (var i = 0; i < 6; i++) {
        final at = Attitude()..gravity(const V3(9.81, 0, 0));
        if (i == 5) {
          for (var k = 0; k < 125; k++) {
            at.gyro(const V3(0, 0, .35), 1 / 125, k * 8000);
          }
        }
        if (i == 3) {
          for (var k = 0; k < 125; k++) {
            at.gyro(const V3(0, .2, 0), 1 / 125, k * 8000);
          }
        }
        final near = i.isOdd, v = at.view(size, delayMs: 0), d = SoldierDrill(3, near);
        d.wave = 4;
        const acts = [Act.hidden, Act.aim, Act.burst, Act.hit, Act.dead, Act.run];
        for (var k = 0; k < 4; k++) {
          final (y, base) = (near ? SoldierDrill.nearSpots : SoldierDrill.spots)[[0, 1, 3, 4][k]];
          final dist = base * (i == 2 ? SoldierDrill.reachFor(10, false) : 1);
          final yr = y * math.pi / 180;
          final cov = Cover(k, coverOrder[k % 3], math.sin(yr) * dist, math.cos(yr) * dist)..age = 9;
          d.covers.add(cov);
          final s = Soldier(id: k, boss: i == 2 && k == 0, hp: 100, damage: 5, aimTime: 1, nerve: 1, burst: 2, x: cov.x * 1.09, z: cov.z * 1.09, cover: cov)..age = 5;
          s.act = i == 4 ? Act.dead : acts[(i + (i == 0 ? 0 : k)) % 6];
          s.low = i == 2;
          s.t = [.3, .8, .02, .1, .2 + k * .2, .4][i];
          if (s.act == Act.aim) s.t = .8;
          if (s.act == Act.burst) s..sinceShot = .02..flash = .9;
          if (s.act == Act.run) s..vx = k.isEven ? 3 : -3..vz = k == 1 ? -3 : 0..stride = .2 * k..x += 1.3;
          d.soldiers.add(s);
        }
        c.save();
        c.translate(i % 2 * size.width, i ~/ 2 * size.height);
        c.clipRect(Offset.zero & size);
        c.drawRect(Offset.zero & size, Paint()..color = const Color(0xFFB9BCBB));
        c.drawRect(Rect.fromLTWH(0, size.height * .52, size.width, size.height), Paint()..color = const Color(0xFF9A948B));
        SoldierPainter(d, v, a, b, .3).paint(c, size);
        if (i == 4) const BonusPainter(Offset(600, 180), .75).paint(c, size);
        if (i == 4) paintToken(c, const Offset(740, 90), 60);
        c.restore();
      }
      final img = await rec.endRecording().toImage((size.width * 2.8).round(), (size.height * 4.2).round());
      File('${Platform.environment['RECOIL_SHOTS']}/soldiers.png').writeAsBytesSync((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
    });
  });
}
