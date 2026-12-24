import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laser_arena/fx.dart';
import 'package:laser_arena/grenade.dart';
import 'package:laser_arena/soldier_data.dart';
import 'package:laser_arena/soldiers.dart';
import 'package:laser_arena/world.dart';

const size = Size(832, 384);

/// Looking [down] degrees below level.
WorldView look([double down = 0]) {
  final a = down * math.pi / 180;
  return (Attitude()..gravity(V3(math.cos(a) * 9.81, 0, math.sin(a) * 9.81))).view(size, delayMs: 0);
}

void main() {
  test('it lands on the floor in the middle of the screen', () {
    final v = look(25), l = aimGrenade(v, troop: SoldierDrill(1, true));
    expect(v.elev, closeTo(-25, .1));
    expect(l.dist, closeTo(1.45 / math.tan(25 * math.pi / 180), .05));
    expect((v.point(landingPoint(l))! - size.center(Offset.zero)).distance, lessThan(2));
    expect(l.hot, isFalse);
    expect(aimGrenade(look(40), troop: SoldierDrill(1)).dist, lessThan(l.dist));
  });

  test('tilting the phone takes it from the feet to 25 metres, smoothly', () {
    final d = SoldierDrill(1, true)..covers.add(Cover(0, 'crates', 0, 3.5)..age = 9);
    double at(double down) => aimGrenade(look(down), troop: d).dist;
    expect(at(45), lessThan(1.6));
    expect(at(20), closeTo(4, .1)); // a cover in the way does not hold it back
    expect(at(0), inInclusiveRange(12, 15));
    expect(at(-15), 25);
    for (var e = 45.0; e > -12; e--) {
      expect(at(e - 1), greaterThan(at(e)));
      expect(at(e - 1) / at(e), lessThan(1.12));
      expect(size.contains(look(e).point(landingPoint(aimGrenade(look(e), troop: d)))!), isTrue, reason: '$e');
    }
  });

  test('the ring turns red when an enemy behind cover would be hit', () {
    final d = SoldierDrill(1, true);
    final c = Cover(0, 'crates', 0, 3.5)..age = 9;
    d.covers.add(c);
    d.soldiers.add(Soldier(id: 0, boss: false, hp: 100, damage: 5, aimTime: 1, nerve: 1, burst: 2, x: 0, z: 3.9, cover: c));
    expect(aimGrenade(look(18), troop: d).hot, isTrue);
    expect(aimGrenade(look(0), troop: d).hot, isFalse);
  });

  test('the throw follows the line shown and ends at the ring', () {
    final v = look(15), l = aimGrenade(v, troop: SoldierDrill(1, true)), w = Throw.fromHand(v, landingPoint(l));
    expect((w.at(1) - landingPoint(l)).length, lessThan(1e-9));
    final start = v.point(w.at(0))!;
    expect(start.dy, greaterThan(size.height));
    expect(start.dx, greaterThan(size.width / 2));
    expect(w.at(.5).y, greaterThan(w.at(1).y));
  });

  test('it goes off 2 to 3 seconds after letting go', () {
    for (final air in [true, false]) {
      final g = Grenade(bearing: 0, elev: 0, dist: 4, seed: 1, air: air);
      expect(Grenade.pinMs + g.flightMs + g.fuseMs, inInclusiveRange(2000, 3000));
    }
  });

  group('button', () {
    late List<String> log;
    Future<void> show(WidgetTester tester, {bool locked = false}) async {
      log = [];
      var aiming = false;
      await tester.pumpWidget(MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: StatefulBuilder(
            builder: (_, set) => GrenadeButton(
              count: 3,
              locked: locked,
              ready: true,
              aiming: aiming,
              icon: const SizedBox(),
              onHold: () {
                log.add('hold');
                set(() => aiming = true);
                return true;
              },
              onThrow: () => log.add('throw'),
              onCancel: () => log.add('cancel'),
              onTap: () => log.add('tap'),
            ),
          ),
        ),
      ));
    }

    const long = Duration(milliseconds: 600);
    testWidgets('hold and let go throws', (tester) async {
      await show(tester);
      final g = await tester.startGesture(const Offset(30, 30));
      await tester.pump(long);
      expect(log, ['hold']);
      await g.up(timeStamp: long);
      expect(log, ['hold', 'throw']);
    });
    testWidgets('sliding onto the X cancels', (tester) async {
      await show(tester);
      final g = await tester.startGesture(const Offset(30, 30));
      await tester.pump(long);
      await g.moveTo(GrenadeButton.x, timeStamp: long);
      await g.up(timeStamp: long);
      expect(log, ['hold', 'cancel']);
    });
    testWidgets('sliding back off the X still throws', (tester) async {
      await show(tester);
      final g = await tester.startGesture(const Offset(30, 30));
      await tester.pump(long);
      await g.moveTo(GrenadeButton.x, timeStamp: long);
      await g.moveTo(const Offset(30, 30), timeStamp: long);
      await g.up(timeStamp: long);
      expect(log, ['hold', 'throw']);
    });
    testWidgets('the other thumb can tap the X', (tester) async {
      await show(tester);
      final g = await tester.startGesture(const Offset(30, 30), pointer: 1);
      await tester.pump(long);
      final h = await tester.startGesture(GrenadeButton.x, pointer: 2);
      await h.up();
      await g.up(timeStamp: long);
      expect(log, ['hold', 'cancel']);
    });
    testWidgets('a short tap or a locked button never throws', (tester) async {
      await show(tester);
      await tester.tapAt(const Offset(30, 30));
      expect(log, ['hold', 'cancel', 'tap']);
      await show(tester, locked: true);
      await tester.tapAt(const Offset(30, 30));
      expect(log, ['tap']);
    });
  });

  testWidgets('picture of the throw line', skip: !Platform.environment.containsKey('RECOIL_SHOTS'), (tester) async {
    await tester.runAsync(() async {
      Future<ui.Image> load(String f) async => (await (await ui.instantiateImageCodec(File(f).readAsBytesSync())).getNextFrame()).image;
      final a = await load('assets/soldier/soldier.webp'), b = await load('assets/soldier/covers.webp');
      final rec = ui.PictureRecorder(), c = Canvas(rec)..scale(1.4);
      for (var i = 0; i < 4; i++) {
        final v = look([0.0, 28.0, 17.0, -10.0][i]), d = SoldierDrill(3, true)..wave = 1;
        for (var k = 0; k < 2; k++) {
          final (y, dist) = [(-1.0, 3.8), (24.0, 3.6)][k];
          final cov = Cover(k, coverOrder[k + 1], math.sin(y * math.pi / 180) * dist, math.cos(y * math.pi / 180) * dist)..age = 9;
          d.covers.add(cov);
          if (i != 1) {
            d.soldiers.add(Soldier(id: k, boss: false, hp: 100, damage: 5, aimTime: 1, nerve: 1, burst: 2, x: cov.x * 1.11, z: cov.z * 1.11, cover: cov)
              ..age = 5
              ..act = Act.aim
              ..t = .8);
          }
        }
        c.save();
        c.translate(i % 2 * size.width, i ~/ 2 * size.height);
        c.clipRect(Offset.zero & size);
        c.drawRect(Offset.zero & size, Paint()..color = const Color(0xFFB9BCBB));
        c.drawRect(Rect.fromLTRB(0, v.project(0, -8)!.dy, size.width, size.height), Paint()..color = const Color(0xFF9A948B));
        SoldierPainter(d, v, a, b, .3).paint(c, size);
        final l = aimGrenade(v, troop: d), w = Throw.fromHand(v, landingPoint(l));
        if (i < 4) ThrowPainter.room(v, w, air: false, hot: l.hot, clock: .3).paint(c, size);
        if (i == 0) {
          final g = Grenade(bearing: l.yaw, elev: l.elev, dist: l.dist, seed: 1, path: w);
          await Future<void>.delayed(const Duration(milliseconds: 550));
          GrenadePainter(g, 0, 0, view: v).paint(c, size);
        }
        c.restore();
      }
      final img = await rec.endRecording().toImage((size.width * 2.8).round(), (size.height * 2.8).round());
      File('${Platform.environment['RECOIL_SHOTS']}/grenade.png').writeAsBytesSync((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
    });
  });
}
