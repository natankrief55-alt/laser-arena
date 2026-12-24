import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:laser_arena/target.dart';
import 'package:laser_arena/weapons.dart';

typedef T = PoseLandmarkType;
const size = Size(1280, 720);

/// A person standing in the picture: 100 px of shoulders.
const person = {
  T.nose: Offset(600, 100), T.leftEar: Offset(620, 100), T.rightEar: Offset(580, 100),
  T.leftShoulder: Offset(650, 180), T.rightShoulder: Offset(550, 180),
  T.leftElbow: Offset(690, 250), T.leftWrist: Offset(700, 320), T.rightElbow: Offset(510, 250), T.rightWrist: Offset(500, 320),
  T.leftHip: Offset(630, 350), T.rightHip: Offset(570, 350),
  T.leftKnee: Offset(635, 500), T.rightKnee: Offset(565, 500), T.leftAnkle: Offset(635, 640), T.rightAnkle: Offset(565, 640),
};

Pose pose(Map<T, Offset> m, {Set<T> faint = const {}}) => Pose(landmarks: {
      for (final e in m.entries) e.key: PoseLandmark(type: e.key, x: e.value.dx, y: e.value.dy, z: 0, likelihood: faint.contains(e.key) ? .2 : .95),
    });

const legs = {T.leftHip, T.rightHip, T.leftKnee, T.rightKnee, T.leftAnkle, T.rightAnkle};

void main() {
  test('every part of a whole person is hit where it is', () {
    final t = Target.fromPose(pose(person), size)!;
    expect(t.zoneAt(const Offset(600, 95)), HitZone.head);
    expect(t.zoneAt(const Offset(600, 260)), HitZone.body);
    expect(t.zoneAt(const Offset(692, 270)), HitZone.arms);
    expect(t.zoneAt(const Offset(565, 560)), HitZone.legs);
    expect(t.zoneAt(const Offset(800, 300)), isNull);
    expect(t.shoulders, closeTo(100, 6));
  });

  test('only the legs under a bench: they can be hit, nothing else can', () {
    final t = Target.fromPose(pose(person, faint: person.keys.toSet().difference(legs)), size)!;
    expect(t.legsOnly, isTrue);
    expect(t.torso, isNull);
    expect(t.zoneAt(const Offset(565, 560)), HitZone.legs);
    expect(t.zoneAt(const Offset(600, 260)), isNull);
    expect(t.zoneAt(const Offset(600, 95)), isNull);
    expect(t.shoulders, closeTo(100, 12));
  });

  test('shins alone are enough, a lone point is not', () {
    expect(Target.fromPose(pose({T.leftKnee: person[T.leftKnee]!, T.leftAnkle: person[T.leftAnkle]!}), size)?.zoneAt(const Offset(635, 570)), HitZone.legs);
    expect(Target.fromPose(pose({T.leftKnee: person[T.leftKnee]!}), size), isNull);
    expect(Target.fromPose(pose({T.leftHip: person[T.leftHip]!, T.rightHip: person[T.rightHip]!}), size), isNull);
  });

  test('a head and shoulders over a wall count without legs', () {
    final t = Target.fromPose(pose(person, faint: legs), size)!;
    expect(t.zoneAt(const Offset(600, 95)), HitZone.head);
    expect(t.zoneAt(const Offset(565, 560)), isNull);
  });

  test('points guessed outside the picture are not used', () {
    final low = {for (final e in person.entries) e.key: e.value + const Offset(0, 350)};
    final t = Target.fromPose(pose(low), size)!;
    expect(t.limbs.where((l) => l.zone == HitZone.legs), isEmpty);
  });

  test('sideways he is narrow, but not a line', () {
    final side = {...person, T.leftShoulder: const Offset(602, 180), T.rightShoulder: const Offset(598, 180), T.leftHip: const Offset(602, 350), T.rightHip: const Offset(598, 350)};
    final t = Target.fromPose(pose(side), size)!;
    expect(t.shoulders, greaterThan(85));
    expect(t.zoneAt(const Offset(618, 260)), HitZone.body);
    expect(t.zoneAt(const Offset(582, 260)), HitZone.body);
    expect(t.zoneAt(const Offset(660, 260)), isNull);
  });

  test('a lost frame does not lose the player, a long gap does', () {
    final t = Target.fromPose(pose(person), size)!, k = TargetTrack();
    k.update([t], 1000);
    k.update([], 1100);
    expect(k.at(1150), hasLength(1));
    k.update([], 1400);
    expect(k.at(1410), isEmpty);
    k.update([t], 2000);
    expect(k.at(3000), isEmpty, reason: 'the camera stopped');
  });
}
