import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:camera_android_camerax/camera_android_camerax.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart' show CameraPlatform;
import 'package:flutter/services.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

import 'target.dart';

/// What the camera saw: the people in one picture, and how old the picture is.
class Sighting {
  final List<Target> people;
  final Size size;
  final int ageMs;
  final Outline? outline;
  const Sighting(this.people, this.size, this.ageMs, [this.outline]);

  /// From the points the phone's own side found (ci/android/Eye.kt).
  factory Sighting.of(Map m) {
    final size = Size((m['w'] as num).toDouble(), (m['h'] as num).toDouble());
    final people = <Target>[], shirts = m['shirts'] as List, legs = m['legs'] as List?, shoes = m['shoes'] as List?;
    for (final (i, p) in (m['people'] as List).indexed) {
      final t = Target.fromPose(poseOf(p as List), size);
      if (t == null) continue;
      if (t.torso != null) t.shirt = (shirts[i] as List?)?.cast<double>().toList();
      t.legs = (legs?[i] as List?)?.cast<double>().toList();
      t.shoes = (shoes?[i] as List?)?.cast<double>().toList();
      // the whole picture and the closer look may both have found him
      final same = people.where((o) => (o.anchor - t.anchor).distance < math.max(o.shoulders, t.shoulders) * .7 || (o.headC != null && t.headC != null && (o.headC! - t.headC!).distance < o.shoulders * .5)).firstOrNull;
      if (same == null) {
        people.add(t);
      } else {
        same.closer = t;
        same.shirt ??= t.shirt;
        same.legs ??= t.legs;
        same.shoes ??= t.shoes;
      }
    }
    final mask = m['outline'], at = m['at'] as List?;
    final outline = mask is Uint8List && at != null ? Outline(mask, Rect.fromLTWH((at[0] as num).toDouble(), (at[1] as num).toDouble(), (at[2] as num).toDouble(), (at[3] as num).toDouble())) : null;
    return Sighting(people, size, (m['age'] as num).toInt(), outline);
  }

  static Pose poseOf(List p) => Pose(landmarks: {
        for (final t in PoseLandmarkType.values)
          t: PoseLandmark(type: t, x: (p[t.index * 3] as num).toDouble(), y: (p[t.index * 3 + 1] as num).toDouble(), z: 0, likelihood: (p[t.index * 3 + 2] as num).toDouble()),
      });
}

/// Looks for players on the phone's own side, so that camera pictures never
/// pass through the thread that draws the game.
class Eye {
  static const _ch = MethodChannel('laser_arena/eye');
  static const _people = EventChannel('laser_arena/eye/people');
  static StreamSubscription? _sub;

  /// For the speed display: pictures searched so far, and how old the last was.
  static int looks = 0, age = 0;

  /// False where it cannot work: the pictures then go through the game.
  static Future<bool> start(void Function(Sighting) seen) async {
    if (!Platform.isAndroid) return false;
    try {
      // the camera kit holds two outputs this game never reads, and a phone
      // has room for only so many
      final kit = CameraPlatform.instance;
      if (kit is AndroidCameraCameraX) {
        // ignore: invalid_use_of_visible_for_testing_member
        await kit.processCameraProvider?.unbind([if (kit.imageAnalysis != null) kit.imageAnalysis!, if (kit.imageCapture != null) kit.imageCapture!]);
      }
      await _sub?.cancel();
      _sub = _people.receiveBroadcastStream().listen((m) {
        final s = Sighting.of(m as Map);
        looks++;
        age = s.ageMs;
        seen(s);
      }, onError: (_) {});
      if (await _ch.invokeMethod<bool>('start') == true) return true;
    } catch (_) {}
    await stop();
    return false;
  }

  static Future<void> stop() async {
    if (!Platform.isAndroid) return;
    await _sub?.cancel();
    _sub = null;
    try {
      await _ch.invokeMethod('stop');
    } catch (_) {}
  }
}
