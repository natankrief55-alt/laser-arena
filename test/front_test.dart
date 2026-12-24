import 'dart:math' as math;
import 'package:flutter/widgets.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:laser_arena/drones.dart';
import 'package:laser_arena/fx.dart';
import 'package:laser_arena/soldiers.dart';
import 'package:laser_arena/tactics.dart';
import 'package:laser_arena/world.dart';

const size = Size(800, 360);
const dt = 1 / 60;

void main() {
  late Attitude a;
  setUp(() => a = Attitude()
    ..tilt = true
    ..gravity(const V3(9.81, 0, 0)));

  // turns at a hand's pace, then keeps facing that way
  void face(double to, double seconds, void Function(WorldView v) tick) {
    for (var t = 0.0; t < seconds; t += dt) {
      a.turned += (to - a.turned).clamp(-150 * dt, 150 * dt);
      tick(a.view(size));
    }
  }

  for (final small in [true, false]) {
    for (final turn in [90.0, 180.0, -130.0, 460.0]) {
      test('drones come round after a turn of $turn (small: $small)', () {
        final d = DroneDrill(3, small)..wave = 9;
        var early = 0;
        void tick(WorldView v) => d.tick(dt, v, (x) {
              if (angleDiff(x.yaw, v.yaw).abs() > 60) early++;
            });
        face(0, 8, tick);
        expect(d.drones.where((x) => x.alive).length, greaterThan(1));
        final ids = {for (final x in d.drones) if (x.alive) x.id};
        face(turn, turn.abs() / 150 + .1, tick);
        early = 0;
        face(turn, 5, tick);
        final alive = d.drones.where((x) => x.alive);
        expect(alive.map((x) => x.id).toSet().containsAll(ids), isTrue);
        for (final x in alive) {
          expect(angleDiff(x.yaw, turn).abs(), lessThan(39));
          expect(x.coming, isFalse);
        }
        expect(early, 0);
      });

      test('soldiers come round after a turn of $turn (small: $small)', () {
        final s = SoldierDrill(3, small)..wave = 9;
        void tick(WorldView v) => s.tick(dt, v, (_, __) {});
        face(0, 12, tick);
        final before = s.soldiers.where((x) => x.alive).length;
        expect(before, greaterThan(1));
        face(turn, turn.abs() / 150 + 7, tick);
        expect(s.soldiers.where((x) => x.alive).length, greaterThanOrEqualTo(math.min(before, 2)));
        for (final c in s.covers) {
          expect(angleDiff(c.yaw, turn).abs(), lessThan(42));
        }
        for (final x in s.soldiers.where((x) => x.alive)) {
          expect(s.covers.contains(x.cover), isTrue);
          expect(angleDiff(x.yaw, turn).abs(), lessThan(60));
        }
        final taken = [for (final x in s.soldiers) if (x.alive) x.cover];
        expect(taken.toSet().length, taken.length);
      });
    }
  }

  test('drones left on the other side come after a small turn too', () {
    final d = DroneDrill(3);
    a.turned = 0;
    d.tick(dt, a.view(size), (_) {});
    d.wave = 9;
    void tick(WorldView v) => d.tick(dt, v, (_) {});
    face(0, 6, tick);
    for (final x in d.drones) {
      x.yaw = x.toYaw = -34;
      x.vYaw = 0;
      x.moveIn = 9;
    }
    expect(d.drones.where((x) => x.alive), isNotEmpty);
    face(40, 6, tick);
    expect(d.drones.where((x) => x.alive && angleDiff(x.yaw, 40).abs() < 36), isNotEmpty);
  });

  test('looking around the enemies does not move the fight', () {
    final f = Front();
    for (var t = 0.0; t < 40; t += dt) {
      a.turned = 40 * math.sin(t);
      expect(f.follow(a.view(size), dt), isFalse);
    }
    // a quick look over the shoulder does not either
    for (var t = 0.0; t < .5; t += dt) {
      a.turned = 120 * math.sin(t / .5 * math.pi);
      expect(f.follow(a.view(size), dt), isFalse);
    }
    expect(f.yaw, closeTo(0, .5));
  });

  testWidgets('the plate bar fits beside the health', (w) async {
    await w.pumpWidget(const Directionality(textDirection: TextDirection.rtl, child: Center(child: PlateBar(value: .6, label: '134', height: 120))));
    expect(find.text('134'), findsOneWidget);
    expect(w.getSize(find.byType(PlateBar)).width, lessThan(60));
  });

  test('every wave of the training allows new items', () {
    final t = Tactics()..used = 99;
    expect(t.canUse, isFalse);
    t.newWave();
    expect(t.canUse, isTrue);
  });
}
