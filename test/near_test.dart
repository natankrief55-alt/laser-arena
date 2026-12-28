import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/material.dart' hide Gradient;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:laser_arena/geo.dart';
import 'package:laser_arena/i18n.dart';
import 'package:laser_arena/match.dart';
import 'package:laser_arena/near.dart';
import 'package:laser_arena/room_screen.dart';
import 'package:laser_arena/target.dart';

import 'target_test.dart' show person, pose, legs, size, T;

const now = 1000000000;
Map place(double lat, double lng, {double acc = 8, int ago = 1000}) => {'lat': lat, 'lng': lng, 'acc': acc, 'ts': now - ago};
PlayerState player(String id, {Map? loc, int ver = 47, bool online = true}) => PlayerState.fromMap(id, {'name': id, 'ver': ver, 'online': online, if (loc != null) 'loc': loc});

/// Jerusalem and Ra'anana, as in the match that went wrong.
final jerusalem = place(31.778, 35.235), raanana = place(32.184, 34.871);

Outline outline(int v) => Outline(Uint8List(Outline.wide * Outline.high)..fillRange(0, Outline.wide * Outline.high, v), const Rect.fromLTWH(320, 120, 640, 480));

/// What can be hit after [n] pictures of [p], ten a second.
List<Target> after(Pose p, int n, {Outline? o}) {
  final k = TargetTrack();
  for (var i = 0; i < n; i++) {
    k.update([Target.fromPose(p, size)!], 10000 + i * 100, outline: o);
  }
  return k.real(10000 + (n - 1) * 100 + 40);
}

Pose sized(double f, {double likely = .95}) => Pose(landmarks: {
      for (final e in person.entries) e.key: PoseLandmark(type: e.key, x: 600 + (e.value.dx - 600) * f, y: 340 + (e.value.dy - 340) * f, z: 0, likelihood: likely),
    });

void main() {
  group('distance', () {
    test('fifty-five kilometres is not the same place', () {
      final r = Reach.between(player('a', loc: jerusalem).spot, player('b', loc: raanana).spot, now);
      expect(r.near, Near.far);
      expect(r.metres, closeTo(56000, 2500));
    });
    test('people in one park are, also with a poor position', () {
      Near n(double dLat, double acc) => Reach.between(player('a', loc: place(31.778, 35.235, acc: acc)).spot, player('b', loc: place(31.778 + dLat, 35.235, acc: acc)).spot, now).near;
      expect(n(.0003, 5), Near.close);
      expect(n(.0008, 5), Near.close, reason: '89 m');
      expect(n(.0013, 40), Near.close, reason: '145 m apart, each up to 40 m wrong');
      expect(n(.0013, 5), Near.far, reason: '145 m, both sure');
      expect(n(.01, 190), Near.far, reason: 'a bad position does not allow a kilometre');
    });
    test('no place, an old one, or only the neighbourhood: unknown', () {
      Near n(Map? l) => Reach.between(player('a', loc: jerusalem).spot, player('b', loc: l).spot, now).near;
      expect(n(null), Near.unknown);
      expect(n(place(31.778, 35.235, ago: 6 * 60 * 1000)), Near.unknown);
      expect(n(place(31.778, 35.235, acc: 2000)), Near.unknown);
    });
  });

  group('the room', () {
    Gate g(List<PlayerState> l) => MatchSession.gateOf({for (final p in l) p.id: p}, 'a', 'a', now).gate;
    final a = player('a', loc: jerusalem), near = place(31.7782, 35.2352);
    test('opens only for people in the same place', () {
      expect(g([a]), Gate.open);
      expect(g([a, player('b', loc: near)]), Gate.open);
      expect(g([a, player('b', loc: raanana)]), Gate.far);
      expect(g([a, player('b')]), Gate.noPlace);
      expect(g([player('a'), player('b', loc: near)]), Gate.noPlace);
      expect(g([a, player('b', loc: near), player('c', loc: raanana)]), Gate.far);
      expect(g([a, player('b', loc: near), player('c', loc: raanana, online: false)]), Gate.open);
    });
    test('an old version, that still hits the air, is asked to update', () {
      expect(g([a, player('b', loc: near, ver: 0)]), Gate.oldVersion);
    });
  });

  group('a person', () {
    test('imagined on a wall: never hit, however sure and long', () {
      expect(after(pose(person), 40, o: outline(0)), isEmpty);
      expect(after(pose(person), 40, o: outline(60)), isEmpty);
    });
    test('real: hit from the second picture', () {
      expect(after(pose(person), 1, o: outline(230)), isEmpty);
      expect(after(pose(person), 2, o: outline(230)), hasLength(1));
      expect(after(pose(person, faint: person.keys.toSet().difference(legs)), 2, o: outline(230)), hasLength(1), reason: 'only the legs under a bench');
    });
    test('far away, where the outline does not reach: whole, clear and steady', () {
      expect(after(sized(.4), 6, o: outline(0)), hasLength(1));
      expect(after(sized(.4), 3, o: outline(0)), isEmpty);
      expect(after(sized(.4, likely: .7), 20, o: outline(0)), isEmpty);
    });
    test('a phone without outlines: whole, clear and steady', () {
      expect(after(pose(person), 6), hasLength(1));
      expect(after(pose(person, faint: legs), 20), isEmpty);
    });
    test('gone: not hit a second later', () {
      final k = TargetTrack();
      for (var i = 0; i < 5; i++) {
        k.update([Target.fromPose(pose(person), size)!], 10000 + i * 100, outline: outline(230));
      }
      for (var i = 0; i < 12; i++) {
        k.update([Target.fromPose(pose(person), size)!], 10500 + i * 100, outline: outline(0));
      }
      expect(k.real(11620), isEmpty);
    });
  });

  test('the log counts the same line instead of filling up with it', () {
    ShotLog.lines.clear();
    for (final s in ['x', 'x', 'x', 'y']) {
      ShotLog.add(s);
    }
    expect(ShotLog.lines, ['x  ×3', 'y']);
  });

  testWidgets('the note fits a small phone in every language', (t) async {
    t.view.physicalSize = const Size(640, 340);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    for (var i = 0; i < Lang.codes.length; i++) {
      Lang.index.value = i;
      for (final g in [Gate.far, Gate.noPlace, Gate.oldVersion]) {
        for (final tr in GeoTrouble.values) {
          await t.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: GateNote(gate: (gate: g, who: 'מיכל', metres: 55668), trouble: tr, onTap: () {})))));
          expect(t.takeException(), isNull);
        }
      }
    }
    Lang.index.value = 0;
    expect(far(55668), '56 ק״מ');
  });
}
