import 'dart:math' as math;
import 'dart:ui';

/// Horizontal angle the camera picture covers, degrees. The phone tells us its
/// real value at start-up; without it drawn things would drift against the room.
double cameraFov = 70;

/// A small 3D vector.
class V3 {
  final double x, y, z;
  const V3(this.x, this.y, this.z);
  V3 operator +(V3 o) => V3(x + o.x, y + o.y, z + o.z);
  V3 operator -(V3 o) => V3(x - o.x, y - o.y, z - o.z);
  V3 operator *(double k) => V3(x * k, y * k, z * k);
  double dot(V3 o) => x * o.x + y * o.y + z * o.z;
  V3 cross(V3 o) => V3(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x);
  double get length => math.sqrt(dot(this));
  V3 get unit => length < 1e-9 ? this : this * (1 / length);

  /// Rotated about [axis] (unit) by [a] radians.
  V3 rotated(V3 axis, double a) {
    final c = math.cos(a), s = math.sin(a);
    return this * c + axis.cross(this) * s + axis * (axis.dot(this) * (1 - c));
  }
}

/// Which way the phone points in the room, from the gyroscope, with gravity
/// keeping it level. Unlike the compass it is smooth and immediate, so things
/// drawn with it stay put on the wall while the phone turns, tilts and rolls.
class Attitude {
  // the room's "up" and "ahead", seen from the phone's own axes
  V3? _up;
  V3 _north = const V3(0, 0, -1);
  final List<({int us, V3 up, V3 north})> _past = [];

  bool get ready => _up != null;

  /// For phones without a gyroscope: gravity gives the tilt, and [turned]
  /// (degrees to the right, seen by the camera) the turning.
  bool tilt = false;
  double turned = 0;
  V3? _lean; // gravity, smoothed for [tilt]

  /// Gyroscope sample: rad/s about the phone's axes.
  void gyro(V3 w, double dt, int us) {
    final up = _up;
    if (up == null) return;
    final rate = w.length;
    if (rate > 1e-6 && dt > 0) {
      final axis = w * (1 / rate), a = -rate * dt;
      _up = up.rotated(axis, a);
      _north = _north.rotated(axis, a);
    }
    _past.add((us: us, up: _up!, north: _north));
    while (_past.length > 2 && us - _past.first.us > 250000) {
      _past.removeAt(0);
    }
  }

  /// Accelerometer sample: at rest it points up.
  void gravity(V3 g) {
    final n = g.length;
    if (n < 4) return;
    final m = g * (1 / n);
    if (tilt) {
      // steady in a still hand, quick in a moving one
      final l = _lean ?? m, d = m - l;
      _lean = l + d * (.08 + d.length * 1.6).clamp(.08, .45);
    }
    final up = _up;
    if (up == null) {
      _up = m;
      // straight ahead is where the camera looks when the game opens
      const f = V3(0, 0, -1);
      var h = f - m * f.dot(m);
      if (h.length < .2) h = const V3(1, 0, 0) - m * m.x;
      _north = h.unit;
      return;
    }
    // trust gravity only when the hand is calm
    final k = (n - 9.81).abs() < 1.2 ? .02 : .002;
    final u = (up + (m - up) * k).unit;
    _up = u;
    _north = (_north - u * _north.dot(u)).unit;
  }

  /// The view [delayMs] ago: the camera picture is a little behind the
  /// sensors, and drawing with the matching pose keeps both glued together.
  WorldView view(Size size, {int? nowUs, int delayMs = 50, double zoom = 1}) {
    if (tilt && _up != null) return _turnedView(size, (_lean ?? _up!).unit, zoom);
    var up = _up ?? const V3(1, 0, 0), north = _north;
    if (_past.isNotEmpty) {
      final want = (nowUs ?? _past.last.us) - delayMs * 1000;
      for (var i = _past.length - 1; i >= 0; i--) {
        final p = _past[i];
        up = p.up;
        north = p.north;
        if (p.us > want) continue;
        if (i + 1 < _past.length) {
          final n = _past[i + 1], k = (want - p.us) / math.max(1, n.us - p.us);
          up = (up + (n.up - up) * k).unit;
          north = (north + (n.north - north) * k).unit;
        }
        break;
      }
    }
    return WorldView(size, up, north, zoom: zoom);
  }

  WorldView _turnedView(Size size, V3 up, double zoom) {
    const f = V3(0, 0, -1);
    var ahead = f - up * f.dot(up);
    if (ahead.length < .05) ahead = const V3(1, 0, 0) - up * up.x;
    ahead = ahead.unit;
    final y = turned * math.pi / 180, right = ahead.cross(up);
    return WorldView(size, up, ahead * math.cos(y) - right * math.sin(y), zoom: zoom);
  }
}

/// Turns directions in the room into points on the screen. Yaw is degrees to
/// the right of where the game started, elevation is degrees above level.
class WorldView {
  final Size size;
  final V3 up, north, east;
  final double focal;
  WorldView(this.size, this.up, V3 n, {double zoom = 1})
      : north = n,
        east = n.cross(up),
        focal = zoom * size.width / 2 / math.tan(cameraFov / 2 * math.pi / 180);

  static const _deg = math.pi / 180;

  /// Held in landscape: screen right is the phone's -y, screen up is +x, and
  /// the camera looks along -z.
  ({double right, double up, double ahead}) _cam(double yaw, double elev) {
    final e = elev * _deg, y = yaw * _deg;
    final v = (north * math.cos(y) + east * math.sin(y)) * math.cos(e) + up * math.sin(e);
    return (right: -v.y, up: v.x, ahead: -v.z);
  }

  /// Null when the direction is beside or behind the player.
  Offset? project(double yaw, double elev) {
    final c = _cam(yaw, elev);
    if (c.ahead < .15) return null;
    return Offset(size.width / 2 + focal * c.right / c.ahead, size.height / 2 - focal * c.up / c.ahead);
  }

  /// Screen direction (unit) from the centre toward something out of view.
  Offset toward(double yaw, double elev) {
    final c = _cam(yaw, elev);
    final o = Offset(c.right, -c.up);
    return o.distance < 1e-6 ? const Offset(1, 0) : o / o.distance;
  }

  /// How far the room's "up" leans clockwise on the screen, radians.
  double get roll => math.atan2(-up.y, up.x);

  double get yaw => math.atan2(-east.z, -north.z) / _deg;
  double get elev => math.asin((-up.z).clamp(-1.0, 1.0)) / _deg;

  /// Pixels for something [metres] wide, [distance] metres away.
  double pixels(double metres, double distance) => focal * metres / distance;
}

/// The middle of a SOLO fight. It stays put while the player looks around the
/// enemies, and moves only after a turn well past all of them: they come to
/// where the player faces, and never make anybody turn.
class Front {
  /// Further from the middle than any enemy stands, so following one with the
  /// phone never moves the fight.
  static const beyond = 44.0;
  static const settle = .45; // seconds of facing the new way

  /// Everyone alive further than this from where the player looks, for
  /// [patience] seconds: they come nearer to that, but the middle stays, so
  /// the fight never creeps around the player by itself.
  static const lost = 32.0, patience = 2.0;

  double? yaw;
  double? _last;
  double _speed = 0, _away = 0, _alone = 0;

  /// True when the player faced away from all [enemies] (their directions)
  /// for a while. Call after [follow].
  bool alone(WorldView view, double dt, Iterable<double> enemies) {
    final far = enemies.isNotEmpty && view.elev.abs() < 55 && enemies.every((e) => angleDiff(e, view.yaw).abs() > lost);
    _alone = far ? _alone + dt : 0;
    if (_alone < patience) return false;
    _alone = 0;
    return true;
  }

  /// True at the moment the fight moves.
  bool follow(WorldView view, double dt) {
    final look = view.yaw, y = yaw ??= look;
    if (dt <= 0) return false;
    final now = angleDiff(look, _last ?? look).abs() / dt;
    _last = look;
    _speed += (now - _speed) * math.min(1, dt * 8);
    final off = angleDiff(look, y);
    // straight up or down there is no telling which way the player faces
    if (off.abs() < beyond || view.elev.abs() > 55) {
      _away = 0;
      return false;
    }
    if (_speed < 45) _away += dt;
    if (_away < settle) return false;
    _away = 0;
    yaw = y + off;
    return true;
  }
}

double angleDiff(double a, double b) {
  final d = (a - b) % 360;
  return d > 180 ? d - 360 : d;
}

/// A lobbed object's way through the room: metres, x right, y up from the
/// phone, z ahead of where the game started.
class Throw {
  final V3 from, to;
  final double lift;
  Throw(this.from, this.to) : lift = ((to - from).length * .2).clamp(.5, 2.2);

  static const _deg = math.pi / 180;

  /// Out of the right hand of whoever looks along [view].
  factory Throw.fromHand(WorldView view, V3 to) {
    final y = view.yaw * _deg, e = view.elev * _deg;
    final ahead = V3(math.sin(y) * math.cos(e), math.sin(e), math.cos(y) * math.cos(e));
    final over = V3(-math.sin(y) * math.sin(e), math.cos(e), -math.cos(y) * math.sin(e));
    final right = V3(math.cos(y), 0, -math.sin(y));
    return Throw(ahead * .5 + right * .3 - over * .3, to);
  }

  V3 at(double t) => from + (to - from) * t + V3(0, lift * 4 * t * (1 - t), 0);

  double get yaw => yawOf(to);
  double get elev => elevOf(to);
  static double yawOf(V3 p) => math.atan2(p.x, p.z) / _deg;
  static double elevOf(V3 p) => math.atan2(p.y, math.sqrt(p.x * p.x + p.z * p.z)) / _deg;
}

extension RoomPoint on WorldView {
  Offset? point(V3 p) => project(Throw.yawOf(p), Throw.elevOf(p));
}
