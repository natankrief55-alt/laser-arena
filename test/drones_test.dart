import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laser_arena/drone_data.dart';
import 'package:laser_arena/drones.dart';
import 'package:laser_arena/world.dart';

const size = Size(832, 384);
const g = 9.81;

/// A phone held upright in landscape, looking straight ahead.
Attitude held() => Attitude()..gravity(const V3(g, 0, 0));

void spin(Attitude a, V3 rate, double seconds) {
  for (var i = 0; i < seconds * 125; i++) {
    a.gyro(rate, 1 / 125, i * 8000);
  }
}

void main() {
  group('room anchoring', () {
    test('straight ahead is the middle of the screen', () {
      final p = held().view(size).project(0, 0)!;
      expect((p - size.center(Offset.zero)).distance, lessThan(.01));
    });

    test('turning right slides things left by the same angle', () {
      final a = held();
      // screen up is +x: turning right is clockwise seen from above
      spin(a, const V3(-20 * math.pi / 180, 0, 0), 1);
      final v = a.view(size, delayMs: 0);
      expect(v.yaw, closeTo(20, .3));
      expect(v.project(0, 0)!.dx, lessThan(size.width / 2 - 100));
      expect((v.project(20, 0)! - size.center(Offset.zero)).distance, lessThan(4));
    });

    test('looking up moves things down', () {
      final a = held();
      spin(a, const V3(0, -15 * math.pi / 180, 0), 1);
      final v = a.view(size, delayMs: 0);
      expect(v.elev, closeTo(15, .3));
      expect(v.project(0, 0)!.dy, greaterThan(size.height / 2 + 50));
    });

    test('rolling the phone counter-clockwise leans the room clockwise', () {
      final a = held();
      spin(a, const V3(0, 0, 30 * math.pi / 180), 1);
      final v = a.view(size, delayMs: 0);
      expect(v.roll * 180 / math.pi, closeTo(30, .5));
      // something above the centre now leans to the right
      expect(v.project(0, 10)!.dx, greaterThan(size.width / 2 + 20));
    });

    test('a full turn comes back to the same place', () {
      final a = held();
      spin(a, const V3(-2 * math.pi / 3, 0, 0), 3);
      expect((a.view(size, delayMs: 0).project(0, 0)! - size.center(Offset.zero)).distance, lessThan(3));
    });

    test('gravity levels a tilted start and fixes drift', () {
      final a = held();
      spin(a, const V3(0, 0, .2), 1); // the gyro claims a roll that never was
      for (var i = 0; i < 400; i++) {
        a.gravity(const V3(g, 0, 0));
      }
      a.gyro(const V3(0, 0, 0), 1 / 125, 2000000);
      expect(a.view(size, delayMs: 0).roll.abs(), lessThan(.01));
    });

    test('behind the player is not drawn', () => expect(held().view(size).project(180, 0), isNull));
  });

  group('waves', () {
    /// Plays by killing every drone [life] seconds after it appears.
    DroneDrill play(double seconds, {double life = 3, void Function(DroneDrill, double)? each, List<double>? shots}) {
      final d = DroneDrill(5), v = held().view(size);
      for (var t = 0.0; t < seconds; t += 1 / 60) {
        d.tick(1 / 60, v, (x) => shots?.add(x.damage));
        for (final x in [...d.drones]) {
          if (x.alive && x.age > life) d.hurt(x, 99999);
        }
        each?.call(d, t);
      }
      return d;
    }

    test('it goes on, with a boss every fifth wave', () {
      final bosses = <int>{};
      final d = play(400, each: (d, _) {
        for (final x in d.drones) {
          if (x.kind == DroneKind.boss) bosses.add(d.wave);
        }
      });
      expect(d.wave, greaterThan(12));
      expect(bosses, containsAll([5, 10]));
      expect(bosses.every((w) => w % 5 == 0), isTrue);
    });

    test('damage grows from 6 to 25', () {
      expect(DroneDrill.damageFor(1), 6);
      expect(DroneDrill.damageFor(10), greaterThan(12));
      expect(DroneDrill.damageFor(99), 25);
    });

    test('drones start far away, close in, and shoot after a warning', () {
      final d = DroneDrill(2), v = held().view(size);
      double? start, end;
      var shots = 0;
      for (var t = 0.0; t < 30; t += 1 / 60) {
        d.tick(1 / 60, v, (x) {
          shots++;
          expect(x.charge, greaterThanOrEqualTo(1));
        });
        if (d.drones.isNotEmpty) {
          start ??= d.drones.first.dist;
          end = d.drones.first.dist;
        }
      }
      expect(start, greaterThan(12));
      expect(end, lessThan(7));
      expect(shots, greaterThan(2));
    });

    test('a hit counts on the drone and only there; the hint finds it', () {
      final d = DroneDrill(2), v = held().view(size);
      while (d.drones.isEmpty) {
        d.tick(1 / 60, v, (_) {});
      }
      final x = d.drones.first..yaw = 5..elev = 5;
      final p = d.placeOf(x, v)!;
      expect(d.at(p.center, v), x);
      expect(d.at(p.center + Offset(p.width + 40, 0), v), isNull);
      expect(d.hint(v), isNull);
      x.yaw = 80;
      expect(d.hint(v), LookHint.right);
      x.yaw = -80;
      expect(d.hint(v), LookHint.left);
      expect(d.hurt(x, 9999), isTrue);
      expect(d.hurt(x, 9999), isFalse, reason: 'a dead drone cannot die twice');
      expect(d.killed, 1);
    });

    test('every drone angle has its picture and barrel', () {
      for (final s in droneSprites.values) {
        expect(s.muzzle.length, 85);
        for (var n = -90.0; n <= 90; n += 7) {
          for (var a = -40.0; a <= 40; a += 7) {
            expect(s.cell(n, a), inInclusiveRange(0, 84));
          }
        }
      }
      expect(droneSprites.keys, containsAll(['quad', 'heavy']));
    });
  });

  testWidgets('picture of the drones', skip: !Platform.environment.containsKey('RECOIL_SHOTS'), (tester) async {
    await tester.runAsync(() async {
      final art = <String, ui.Image>{};
      for (final e in droneSprites.entries) {
        art[e.key] = (await (await ui.instantiateImageCodec(File(e.value.asset).readAsBytesSync())).getNextFrame()).image;
      }
      final rec = ui.PictureRecorder(), c = Canvas(rec);
      c.scale(1.5);
      for (var i = 0; i < 6; i++) {
        final a = held();
        if (i == 3) spin(a, const V3(0, 0, .5), 1);
        final v = a.view(size, delayMs: 0), d = DroneDrill(3);
        Drone mk(DroneKind k, double y, double e, double dist) => Drone(id: d.drones.length, kind: k, hp: 100, damage: 1, fireEvery: 3, chargeTime: 1, agility: 1, minDist: 3, burst: 1, yaw: y, elev: e, dist: dist, fireIn: 3)..age = 5;
        d.drones.addAll([mk(DroneKind.quad, -14, 7, 4), mk(DroneKind.heavy, 14, 6, 5)..nose = 20]);
        if (i == 1) d.drones.first.charge = .9;
        if (i == 1) d.drones.last.hitFlash = .8;
        if (i == 2) d.drones.first.deadT = .12;
        if (i == 2) d.drones.last.deadT = .4;
        if (i == 4) d.drones..clear()..add(mk(DroneKind.boss, 0, 6, 6)..flash = .8)..add(mk(DroneKind.quad, 70, 0, 6));
        if (i == 5) d.drones.first.nose = -40;
        c.save();
        c.translate(i % 2 * size.width, i ~/ 2 * size.height);
        c.clipRect(Offset.zero & size);
        c.drawRect(Offset.zero & size, Paint()..color = Color(i.isEven ? 0xFFC9CCCB : 0xFF8B8F90));
        DronePainter(d, v, art, .3, smear: i == 3 ? const Offset(6, 0) : Offset.zero).paint(c, size);
        c.restore();
      }
      final img = await rec.endRecording().toImage((size.width * 3).round(), (size.height * 4.5).round());
      File('${Platform.environment['RECOIL_SHOTS']}/drones.png').writeAsBytesSync((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
    });
  });
}
