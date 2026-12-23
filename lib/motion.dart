import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:sensors_plus/sensors_plus.dart';

/// Phone orientation for the HUD: tilt (level line), compass heading and
/// weapon sway. The app is locked to landscapeLeft, so in device axes
/// screen-up is +x and screen-right is -y.
class Motion extends ChangeNotifier {
  double roll = 0; // radians, + = world-up leans to screen right
  double heading = 0; // degrees 0..360, 0 = north
  double pitch = 0; // camera elevation in degrees: + looking up, -90 = straight at the floor
  double swayX = 0, swayY = 0; // smoothed angular velocity for gun sway
  bool hasCompass = false;

  final List<StreamSubscription> _subs = [];
  List<double> _acc = [0, 9.8, 0];
  List<double>? _mag;

  void start() {
    try {
      _subs.add(accelerometerEventStream(samplingPeriod: SensorInterval.gameInterval).listen((e) {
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
      _subs.add(gyroscopeEventStream(samplingPeriod: SensorInterval.gameInterval).listen((e) {
        // screen-right turn = rotation about screen-up axis (+x); screen pitch = about screen-right (-y)
        const a = 0.2;
        swayX += a * (e.x - swayX);
        swayY += a * (-e.y - swayY);
      }, onError: (_) {}));
    } catch (_) {}
    try {
      _subs.add(magnetometerEventStream(samplingPeriod: SensorInterval.uiInterval).listen((e) {
        hasCompass = true;
        _mag = [e.x, e.y, e.z];
      }, onError: (_) {}));
    } catch (_) {}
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
