import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:laser_arena/drones.dart';
import 'package:laser_arena/soldiers.dart';
import 'package:laser_arena/turn.dart';
import 'package:laser_arena/world.dart';

const deg = math.pi / 180, fov = 65.0, iw = 640, ih = 360;
const size = Size(800, 360);

/// A room of random boxes, photographed with noise from any direction.
class Room {
  final rnd = math.Random(5);
  late final boxes = [
    for (var i = 0; i < 260; i++) (rnd.nextDouble() * 200 - 100, rnd.nextDouble() * 80 - 40, 2 + rnd.nextDouble() * 12, 2 + rnd.nextDouble() * 12, 30 + rnd.nextInt(190)),
  ];
  late final Uint8List wall = () {
    final p = Uint8List(2000 * 800)..fillRange(0, 1600000, 120);
    for (final (x, y, bw, bh, v) in boxes) {
      for (var j = math.max(0, ((y + 40) * 10).toInt()); j < math.min(800, (y + bh + 40) * 10); j++) {
        for (var i = math.max(0, ((x + 100) * 10).toInt()); i < math.min(2000, (x + bw + 100) * 10); i++) {
          p[j * 2000 + i] = v;
        }
      }
    }
    return p;
  }();

  Uint8List shot(double yaw, double pitch, {double light = 1, bool flipped = false, double zoom = 1}) {
    final out = Uint8List(iw * ih), f = zoom * iw / 2 / math.tan(fov / 2 * deg);
    for (var y = 0; y < ih; y++) {
      final e = math.atan((y - ih / 2) / f) / deg - pitch;
      for (var x = 0; x < iw; x++) {
        final a = math.atan((x - iw / 2) / f) / deg + yaw;
        final v = wall[((e + 40) * 10).clamp(0, 799).toInt() * 2000 + ((a + 100) * 10).clamp(0, 1999).toInt()];
        out[flipped ? iw * ih - 1 - (y * iw + x) : y * iw + x] = (v * light + rnd.nextInt(9) - 4).clamp(0, 255).toInt();
      }
    }
    return out;
  }
}

void main() {
  final room = Room();
  for (final flipped in [false, true]) {
    test('sees turning both ways and comes back to the start (flipped: $flipped)', () {
      final t = PictureTurn();
      var worst = 0.0;
      for (var i = 0; i <= 180; i++) {
        final yaw = 34 * math.sin(i / 90 * math.pi), pitch = 5 * math.sin(i / 25);
        t.frame(room.shot(yaw, pitch, flipped: flipped), iw, ih, iw, fov: fov, flipped: flipped);
        worst = math.max(worst, (t.yaw - yaw).abs());
      }
      expect(worst, lessThan(4));
      expect(t.yaw.abs(), lessThan(2.5));
    });
  }

  test('holds still in a still hand, and in the dark says it is blind', () {
    final t = PictureTurn();
    for (var i = 0; i < 60; i++) {
      t.frame(room.shot(0, 0), iw, ih, iw, fov: fov);
    }
    expect(t.yaw.abs(), lessThan(.1));
    expect(t.blind, isFalse);
    t.frame(room.shot(20, 0, light: 0), iw, ih, iw, fov: fov);
    expect(t.blind, isTrue);
    expect(t.yaw.abs(), lessThan(.1));
  });

  test('a fast turn and zooming in are followed', () {
    final t = PictureTurn();
    for (var i = 0; i <= 8; i++) {
      t.frame(room.shot(i * 5.0, 0), iw, ih, iw, fov: fov); // 150 degrees a second
    }
    expect(t.yaw, closeTo(40, 3));
    for (var i = 0; i <= 10; i++) {
      t.frame(room.shot(40.0 - i, 0, zoom: 2), iw, ih, iw, fov: fov, zoom: 2);
    }
    expect(t.yaw, closeTo(30, 3.5));
  });

  test('the view follows tilt from gravity and turning from the camera', () {
    final a = Attitude()..tilt = true;
    for (var i = 0; i < 60; i++) {
      a.gravity(V3(math.cos(12 * deg) * 9.81, 0, math.sin(12 * deg) * 9.81));
    }
    a.turned = 25;
    final v = a.view(size);
    expect(v.yaw, closeTo(25, .01));
    expect(v.elev, closeTo(-12, .1));
    expect((v.project(25, -12)! - size.center(Offset.zero)).distance, lessThan(2));
    expect(v.project(15, -12)!.dx, lessThan(size.width / 2));
  });

  for (final small in [true, false]) {
    test('nobody makes the player spin around (small room: $small)', () {
      final a = Attitude()..tilt = true;
      a.gravity(const V3(9.81, 0, 0));
      final s = SoldierDrill(4, small), d = DroneDrill(4, small), seen = <int>{};
      for (var i = 0; i < 60 * 300; i++) {
        final v = a.view(size);
        s.tick(1 / 60, v, (_, __) {});
        d.tick(1 / 60, v, (_) {});
        for (final c in s.covers) {
          expect(c.yaw.abs(), lessThan(41));
        }
        for (final x in [...s.soldiers]) {
          // from where the player looks to the next enemy
          if (seen.add(x.id)) expect(angleDiff(x.cover.yaw, v.yaw).abs(), lessThan(SoldierDrill.nextWithin + 1));
          if (x.act == Act.aim && x.t > .5) {
            a.turned = x.cover.yaw; // turns to him and shoots
            s.hurt(x, 9999);
          }
        }
        for (final x in [...d.drones]) {
          if (x.alive) expect(x.yaw.abs(), lessThan(38));
          if (x.alive && x.age > 4) d.hurt(x, 9999);
        }
      }
      expect(s.wave, greaterThan(5));
      expect(d.wave, greaterThan(5));
    });
  }

  test('one picture is compared quickly', () {
    final t = PictureTurn(), p = [room.shot(0, 0), room.shot(3, 1)], w = Stopwatch()..start();
    for (var i = 0; i < 60; i++) {
      t.frame(p[i % 2], iw, ih, iw, fov: fov);
    }
    // ignore: avoid_print
    print('per frame: ${w.elapsedMicroseconds / 60000} ms');
  });
}
