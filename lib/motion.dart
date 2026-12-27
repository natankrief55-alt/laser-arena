import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show Offset, Size;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sensors_plus/sensors_plus.dart';

import 'world.dart';

/// Phone orientation for the HUD: tilt (level line), compass heading and
/// weapon sway. The app is locked to landscapeLeft, so in device axes
/// screen-up is +x and screen-right is -y.
class Motion extends ChangeNotifier {
  double roll = 0; // radians, + = world-up leans to screen right
  double heading = 0; // degrees 0..360, 0 = north
  double pitch = 0; // camera elevation in degrees: + looking up, -90 = straight at the floor
  double swayX = 0, swayY = 0; // smoothed angular velocity for gun sway
  bool hasCompass = false;
  double swayZ = 0; // smoothed roll speed

  /// Precise orientation for things that must stay put in the room.
  final attitude = Attitude();
  final _watch = Stopwatch()..start();
  DateTime? _gyroAt;

  final List<StreamSubscription> _subs = [];
  List<double> _acc = [0, 9.8, 0];
  List<double>? _mag;

  // once known it holds for every game: the sensor will not appear later
  static bool _noGyro = false;

  /// The phone cannot feel turning; the camera has to see it.
  bool get steered => attitude.tilt;

  /// Known which way this phone is aimed, and where it points.
  bool get ready => attitude.ready && (_gyroAt != null || steered);

  void _steer() {
    if (_gyroAt == null) _noGyro = attitude.tilt = true;
  }

  void start() {
    attitude.tilt = _noGyro;
    try {
      _subs.add(accelerometerEventStream(samplingPeriod: SensorInterval.gameInterval).listen((e) {
        // some phones just stay silent instead of reporting a missing sensor
        if (!steered && _gyroAt == null && _watch.elapsedMilliseconds > 2500) _steer();
        attitude.gravity(V3(e.x, e.y, e.z));
        const a = 0.15;
        _acc = [
          _acc[0] + a * (e.x - _acc[0]),
          _acc[1] + a * (e.y - _acc[1]),
          _acc[2] + a * (e.z - _acc[2]),
        ];
        roll = math.atan2(-_acc[1], _acc[0]);
        final gn = math.sqrt(_acc[0] * _acc[0] + _acc[1] * _acc[1] + _acc[2] * _acc[2]);
        if (gn > 1) pitch = math.asin((-_acc[2] / gn).clamp(-1.0, 1.0)) * 180 / math.pi;
        _updateHeading();
        notifyListeners();
      }, onError: (_) {}));
    } catch (_) {}
    try {
      _subs.add(gyroscopeEventStream(samplingPeriod: const Duration(milliseconds: 8)).listen((e) {
        final last = _gyroAt;
        _gyroAt = e.timestamp;
        if (steered) _noGyro = attitude.tilt = false; // it was only late
        final dt = last == null ? 0.0 : e.timestamp.difference(last).inMicroseconds / 1e6;
        if (dt > 0 && dt < .2) attitude.gyro(V3(e.x, e.y, e.z), dt, _watch.elapsedMicroseconds);
        // screen-right turn = rotation about screen-up axis (+x); screen pitch = about screen-right (-y)
        const a = 0.1; // 125 samples a second
        swayZ += a * (e.z - swayZ);
        swayX += a * (e.x - swayX);
        swayY += a * (-e.y - swayY);
      }, onError: (_) => _steer()));
    } catch (_) {}
    try {
      // the iPhone's raw sensor is not corrected for its own magnets (ci/ios/AppDelegate.swift)
      final field = defaultTargetPlatform == TargetPlatform.iOS
          ? const EventChannel('laser_arena/compass').receiveBroadcastStream().map((e) => [for (final v in e as List) (v as num).toDouble()])
          : magnetometerEventStream(samplingPeriod: SensorInterval.uiInterval).map((e) => [e.x, e.y, e.z]);
      _subs.add(field.listen((m) {
        hasCompass = true;
        _mag = m;
      }, onError: (_) {}));
    } catch (_) {}
  }

  /// The room as the camera sees it right now.
  WorldView view(Size size, {double zoom = 1, int agoMs = 50}) => attitude.view(size, nowUs: _watch.elapsedMicroseconds, zoom: zoom, delayMs: agoMs);

  /// How far, in picture pixels, what was in the middle of a picture taken
  /// [fromMs] ago had moved by [toMs] ago, because the phone turned.
  Offset slide(Size picture, int fromMs, int toMs, {double zoom = 1}) {
    if (!attitude.ready || steered || fromMs > 550 || picture.isEmpty) return Offset.zero;
    final was = view(picture, zoom: zoom, agoMs: fromMs), is_ = view(picture, zoom: zoom, agoMs: toMs);
    final at = is_.project(was.yaw, was.elev);
    return at == null ? Offset.zero : at - picture.center(Offset.zero);
  }

  void _updateHeading() {
    final m = _mag;
    if (m == null) return;
    final g = _acc;
    // East = M x G, North = G x East (device coords)
    var ex = m[1] * g[2] - m[2] * g[1];
    var ey = m[2] * g[0] - m[0] * g[2];
    var ez = m[0] * g[1] - m[1] * g[0];
    final en = math.sqrt(ex * ex + ey * ey + ez * ez);
    if (en < 1e-3) return;
    ex /= en;
    ey /= en;
    ez /= en;
    final gn = math.sqrt(g[0] * g[0] + g[1] * g[1] + g[2] * g[2]);
    final nz = (g[0] * ey - g[1] * ex) / gn;
    // camera looks along device -z
    final h = math.atan2(-ez, -nz) * 180 / math.pi;
    final target = (h + 360) % 360;
    // smooth across the 0/360 seam
    var d = target - heading;
    if (d > 180) d -= 360;
    if (d < -180) d += 360;
    heading = (heading + d * 0.15 + 360) % 360;
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}
