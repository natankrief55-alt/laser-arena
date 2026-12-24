import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

/// The light of the real place, read from the camera picture, so that things
/// drawn into it are as dark and as warm as what stands around them.
class RoomLight {
  double _gain = 1, _r = 1, _g = 1, _b = 1, _haze = 0; // shown now
  double _gainTo = 1, _rTo = 1, _gTo = 1, _bTo = 1, _hazeTo = 0; // measured
  bool _seen = false;

  /// Brightness of the place: 1 is a well lit room, near 0 the dark.
  double get gain => _gain;

  /// Android's NV21 picture: brightness rows, then V and U at half size.
  void nv21(Uint8List b, int width, int height, int stride) {
    final acc = _Sum();
    for (var y = 0; y < height; y += 24) {
      final row = y * stride, cRow = (height + (y >> 1)) * stride;
      for (var x = 0; x < width; x += 24) {
        final c = cRow + x;
        if (row + x >= b.length) continue;
        final colour = c + 1 < b.length;
        acc.add(b[row + x].toDouble(), colour ? b[c + 1] - 128.0 : 0, colour ? b[c] - 128.0 : 0);
      }
    }
    _measured(acc);
  }

  /// iPhone's BGRA picture.
  void bgra(Uint8List p, int width, int height, int stride) {
    final acc = _Sum();
    for (var y = 0; y < height; y += 24) {
      for (var x = 0; x < width; x += 24) {
        final i = y * stride + x * 4;
        if (i + 2 >= p.length) continue;
        final b = p[i], r = p[i + 2], l = .299 * r + .587 * p[i + 1] + .114 * b;
        acc.add(l, (b - l) / 1.772, (r - l) / 1.402);
      }
    }
    _measured(acc);
  }

  void _measured(_Sum s) {
    if (s.n == 0) return;
    final l = math.max(6.0, s.luma / s.n), u = s.u / s.n, v = s.v / s.n;
    _gainTo = math.pow(l / 105, .95).toDouble().clamp(.12, 1.06);
    // half of the place's colour cast: the eye expects some, not all of it
    double cast(double d) => (1 + d / math.max(30.0, l) * .5).clamp(.78, 1.25);
    _rTo = cast(1.402 * v);
    _gTo = cast(-.344 * u - .714 * v);
    _bTo = cast(1.772 * u);
    // the darkest part of a real picture is seldom fully black
    _hazeTo = (s.dark() * .4).clamp(0.0, 16.0);
    if (!_seen) {
      _seen = true;
      tick(99);
    }
  }

  /// Follow the light softly, like an eye.
  void tick(double dt) {
    final k = 1 - math.exp(-dt * 4);
    _gain += (_gainTo - _gain) * k;
    _r += (_rTo - _r) * k;
    _g += (_gTo - _g) * k;
    _b += (_bTo - _b) * k;
    _haze += (_hazeTo - _haze) * k;
  }

  /// Colours a picture by this light. Never darker than [least], so that an
  /// enemy can still be found at night.
  ColorFilter filter(double least) {
    final k = math.max(least, _gain);
    return ColorFilter.matrix([k * _r, 0, 0, 0, _haze, 0, k * _g, 0, 0, _haze, 0, 0, k * _b, 0, _haze, 0, 0, 0, 1, 0]);
  }
}

class _Sum {
  double luma = 0, u = 0, v = 0;
  int n = 0;
  final _hist = List.filled(32, 0);

  void add(double y, double cu, double cv) {
    // a lamp or a screen in the picture does not light the place by itself
    luma += math.min(y, 170);
    u += cu;
    v += cv;
    n++;
    _hist[y.toInt().clamp(0, 255) >> 3]++;
  }

  /// The brightness that a twentieth of the picture is below.
  double dark() {
    var c = 0;
    for (var i = 0; i < 32; i++) {
      c += _hist[i];
      if (c * 20 >= n) return i * 8.0;
    }
    return 0;
  }
}
