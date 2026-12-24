import 'dart:math' as math;
import 'dart:typed_data';

/// Feels the phone turning from the camera picture, for phones without a
/// gyroscope. Each frame is matched against an earlier one; how far the
/// picture slid sideways tells how far the phone turned.
class PictureTurn {
  static const w = 96, h = 54, _cw = w ~/ 2, _ch = h ~/ 2;

  double yaw = 0; // degrees to the right since the start
  bool blind = false; // too dark or plain to see any movement

  Float32List? _key, _keyHalf; // the picture compared against
  double _keyYaw = 0, _zoom = 1;
  int _lastX = 0, _lastY = 0;

  /// Forget the picture compared against, for example after a jump.
  void reset() => _key = null;

  /// [luma]: brightness rows of an upright picture, or upside down when
  /// [flipped]. [fov]: degrees it covers sideways without zoom.
  void frame(Uint8List luma, int width, int height, int stride, {required double fov, bool flipped = false, double zoom = 1}) {
    if ((zoom - _zoom).abs() > .01) {
      _zoom = zoom;
      reset();
    }
    final now = _shrink(luma, width, height, stride, flipped);
    var sum = 0.0;
    for (final v in now) {
      sum += v;
    }
    final mean = sum / now.length;
    var detail = 0.0;
    for (var i = 0; i < now.length; i++) {
      now[i] -= mean;
      if (i % w > 0) detail += (now[i] - now[i - 1]).abs();
    }
    detail /= now.length;
    blind = detail < .7;
    if (blind) {
      reset();
      return;
    }
    final half = _halve(now), key = _key;
    if (key == null) {
      _hold(now, half);
      return;
    }
    // coarse search around the last place (a turn of 300 degrees a second
    // still fits), then a fine one around the best
    var best = double.infinity, bx = 0, by = 0;
    for (var dy = _lastY - 3; dy <= _lastY + 3; dy++) {
      for (var dx = _lastX - 8; dx <= _lastX + 8; dx++) {
        // when several places look alike, the one nearest to the last wins
        final far = (dx - _lastX).abs() + (dy - _lastY).abs();
        final s = _diff(_keyHalf!, half, _cw, _ch, dx, dy, 1) + far * .012 * detail;
        if (s < best) {
          best = s;
          bx = dx;
          by = dy;
        }
      }
    }
    var fine = double.infinity, fx = 0, fy = 0;
    for (var dy = by * 2 - 1; dy <= by * 2 + 1; dy++) {
      for (var dx = bx * 2 - 2; dx <= bx * 2 + 2; dx++) {
        final s = _diff(key, now, w, h, dx, dy, 2);
        if (s < fine) {
          fine = s;
          fx = dx;
          fy = dy;
        }
      }
    }
    // the picture changed altogether: carry on from here
    if (fine > detail * 2.6 + 3) {
      _hold(now, half);
      return;
    }
    final l = _diff(key, now, w, h, fx - 1, fy, 2), r = _diff(key, now, w, h, fx + 1, fy, 2);
    final bend = l + r - 2 * fine, sub = bend > 1e-6 ? ((l - r) / 2 / bend).clamp(-.5, .5) : 0.0;
    final focal = _zoom * w / 2 / math.tan(fov / 2 * math.pi / 180);
    // turning right slides the picture left
    yaw = _keyYaw - math.atan((fx + sub) / focal) * 180 / math.pi;
    _lastX = bx;
    _lastY = by;
    if (fx.abs() > w * .16 || fy.abs() > h * .12) _hold(now, half);
  }

  void _hold(Float32List now, Float32List half) {
    _key = now;
    _keyHalf = half;
    _keyYaw = yaw;
    _lastX = _lastY = 0;
  }

  static Float32List _shrink(Uint8List p, int width, int height, int stride, bool flipped) {
    final out = Float32List(w * h);
    final sx = width / w, sy = height / h;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        // nine samples spread over the cell calm the noise
        var s = 0;
        for (var j = 0; j < 3; j++) {
          final row = ((y + (j + .5) / 3) * sy).toInt() * stride;
          for (var i = 0; i < 3; i++) {
            s += p[row + ((x + (i + .5) / 3) * sx).toInt()];
          }
        }
        out[flipped ? w * h - 1 - (y * w + x) : y * w + x] = s / 9;
      }
    }
    return out;
  }

  static Float32List _halve(Float32List a) {
    final out = Float32List(_cw * _ch);
    for (var y = 0; y < _ch; y++) {
      for (var x = 0; x < _cw; x++) {
        final i = y * 2 * w + x * 2;
        out[y * _cw + x] = (a[i] + a[i + 1] + a[i + w] + a[i + w + 1]) / 4;
      }
    }
    return out;
  }

  /// Average difference when [b] is [a] slid by ([dx], [dy]).
  static double _diff(Float32List a, Float32List b, int w, int h, int dx, int dy, int step) {
    final x0 = math.max(0, -dx), x1 = math.min(w, w - dx), y0 = math.max(0, -dy), y1 = math.min(h, h - dy);
    var s = 0.0, n = 0;
    for (var y = y0; y < y1; y += step) {
      final ra = y * w, rb = (y + dy) * w + dx;
      for (var x = x0; x < x1; x += step) {
        final d = a[ra + x] - b[rb + x];
        s += d < 0 ? -d : d;
        n++;
      }
    }
    return n == 0 ? double.infinity : s / n;
  }
}
