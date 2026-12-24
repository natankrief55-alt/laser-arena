import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/material.dart' show EdgeInsets;
import 'package:flutter_test/flutter_test.dart';
import 'package:laser_arena/drones.dart';
import 'package:laser_arena/light.dart';
import 'package:laser_arena/soldiers.dart';
import 'package:laser_arena/world.dart';

Uint8List frame(int y, {int u = 128, int v = 128}) {
  const w = 320, h = 240;
  final b = Uint8List(w * h * 3 ~/ 2)..fillRange(0, w * h, y);
  for (var i = w * h; i < b.length; i += 2) {
    b[i] = v;
    b[i + 1] = u;
  }
  return b;
}

RoomLight lit(int y, {int u = 128, int v = 128}) => RoomLight()..nv21(frame(y, u: u, v: v), 320, 240, 320);

void main() {
  test('a dark place darkens the picture, a normal room leaves it alone', () {
    expect(lit(110).gain, inInclusiveRange(.95, 1.06));
    expect(lit(30).gain, lessThan(.45));
    expect(lit(250).gain, lessThanOrEqualTo(1.06));
    expect(lit(0).filter(.42), isNot(lit(110).filter(.42)));
  });

  test('warm light warms, iPhone and Android agree', () {
    final warm = lit(100, u: 100, v: 150), plain = lit(100);
    expect(warm.filter(.2), isNot(plain.filter(.2)));
    final p = Uint8List(320 * 240 * 4)..fillRange(0, 320 * 240 * 4, 60);
    final i = RoomLight()..bgra(p, 320, 240, 320 * 4);
    expect(i.gain, closeTo(lit(60).gain, .01));
  });

  test('the light changes softly', () {
    final l = lit(110), before = l.gain;
    l.nv21(frame(20), 320, 240, 320);
    expect(l.gain, before);
    l.tick(.016);
    expect(before - l.gain, inInclusiveRange(.001, .1));
    for (var i = 0; i < 200; i++) {
      l.tick(.016);
    }
    expect(l.gain, closeTo(lit(20).gain, .01));
  });

  test('a cut picture does not crash', () => RoomLight()..nv21(Uint8List(500), 320, 240, 320)..nv21(Uint8List(0), 320, 240, 320));

  test('a marker at the edge stays clear of the buttons', () {
    const size = Size(832, 384), keep = EdgeInsets.fromLTRB(152, 40, 128, 40);
    final v = (Attitude()..gravity(const V3(9.81, 0, 0))).view(size, delayMs: 0);
    for (var y = -180.0; y < 180; y += 7) {
      final spy = _Spy();
      drawEdgeMarker(spy, size, v, v.yaw + y, -4, keep);
      expect(spy.at!.dx, inInclusiveRange(151.9, 832 - 127.9));
      expect(spy.at!.dy, inInclusiveRange(39.9, 384 - 39.9));
    }
  });

  test('covers are lower than they were', () => expect(1.2 * SoldierDrill.coverHigh, lessThan(1)));
}

class _Spy implements Canvas {
  Offset? at;
  @override
  void translate(double dx, double dy) => at ??= Offset(dx, dy);
  @override
  dynamic noSuchMethod(Invocation i) => null;
}
