import 'dart:math' as math;
import 'dart:ui';

import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

import 'weapons.dart';

class Limb {
  final Offset a, b;
  final double r;
  final HitZone zone;
  const Limb(this.a, this.b, this.r, this.zone);
}

double _segDist(Offset p, Offset a, Offset b) {
  final ab = b - a, l = ab.distanceSquared;
  final t = l == 0 ? 0.0 : (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / l).clamp(0.0, 1.0);
  return (p - a - ab * t).distance;
}

/// A person seen by the camera, in picture coordinates. Built from the body
/// skeleton so a hit only counts on the actual body, not a loose box. Any part
/// may be missing: behind a bench there may be only legs.
class Target {
  final Rect body; // bounding box (for sizes)
  final Rect? torso; // where the shirt is, when it is in view
  final Offset? headC;
  final double headR;
  final List<Offset> torsoPoly;
  final List<Limb> limbs;

  /// Shoulder width in picture pixels, measured or worked out from the legs.
  final double shoulders;
  List<double>? shirt; // average torso RGB, filled from the camera frame
  Target({required this.body, this.torso, this.headC, required this.headR, required this.torsoPoly, required this.limbs, required this.shoulders});

  bool get legsOnly => headC == null && torsoPoly.isEmpty;

  static bool _inPoly(Offset p, List<Offset> poly) {
    var inside = false;
    for (var i = 0, j = poly.length - 1; i < poly.length; j = i++) {
      final pi = poly[i], pj = poly[j];
      if ((pi.dy > p.dy) != (pj.dy > p.dy) && p.dx < (pj.dx - pi.dx) * (p.dy - pi.dy) / (pj.dy - pi.dy) + pi.dx) inside = !inside;
    }
    return inside;
  }

  /// Which part of the player a point falls on, or null if it misses.
  HitZone? zoneAt(Offset p) {
    final h = headC;
    if (h != null && (p - h).distance <= headR) return HitZone.head;
    if (torsoPoly.length >= 3 && _inPoly(p, torsoPoly)) return HitZone.body;
    HitZone? best;
    for (final l in limbs) {
      if (_segDist(p, l.a, l.b) <= l.r && (l.zone == HitZone.legs || best == null)) best = l.zone;
    }
    return best;
  }

  /// [size]: the picture. Points guessed outside it are not real sightings.
  static Target? fromPose(Pose pose, Size size) {
    final frame = (Offset.zero & size).inflate(size.shortestSide * .02);
    Offset? pt(PoseLandmarkType t) {
      final l = pose.landmarks[t];
      if (l == null || l.likelihood <= .5) return null;
      final o = Offset(l.x, l.y);
      return size.isEmpty || frame.contains(o) ? o : null;
    }

    final ls = pt(PoseLandmarkType.leftShoulder), rs = pt(PoseLandmarkType.rightShoulder);
    final lh = pt(PoseLandmarkType.leftHip), rh = pt(PoseLandmarkType.rightHip);
    final lk = pt(PoseLandmarkType.leftKnee), rk = pt(PoseLandmarkType.rightKnee);
    final la = pt(PoseLandmarkType.leftAnkle), ra = pt(PoseLandmarkType.rightAnkle);

    // a body turned sideways has narrow shoulders: its other lengths keep the
    // true size. Shares of the shoulder width in an average adult.
    var w = 0.0;
    void measure(Offset? a, Offset? b, double share) {
      if (a != null && b != null) w = math.max(w, (a - b).distance / share);
    }

    measure(ls, rs, 1);
    measure(ls, lh, 1.75);
    measure(rs, rh, 1.75);
    measure(lh, lk, 1.55);
    measure(rh, rk, 1.55);
    measure(lk, la, 1.5);
    measure(rk, ra, 1.5);
    final upper = ls != null && rs != null;
    // without shoulders a real leg must be there: a knee and what joins it
    final leg = (lk != null && (lh != null || la != null)) || (rk != null && (rh != null || ra != null));
    if (!upper && !leg) return null;
    w = math.max(w, 10);

    Offset? headC;
    var poly = const <Offset>[];
    if (upper) {
      final face = [
        PoseLandmarkType.nose, PoseLandmarkType.leftEye, PoseLandmarkType.rightEye,
        PoseLandmarkType.leftEar, PoseLandmarkType.rightEar,
      ].map(pt).whereType<Offset>().toList();
      headC = face.isNotEmpty ? face.reduce((a, b) => a + b) / face.length.toDouble() - Offset(0, w * .06) : (ls + rs) / 2 - Offset(0, w * .75);
      // sideways the shoulders fall on one line: keep the chest its real depth
      var a = ls, b = rs, c = rh ?? rs + Offset(0, w * 1.4), d = lh ?? ls + Offset(0, w * 1.4);
      final flip = a.dx > b.dx ? -1.0 : 1.0, thin = w * .55 - (a.dx - b.dx).abs();
      if (thin > 0) {
        a -= Offset(thin / 2 * flip, 0);
        b += Offset(thin / 2 * flip, 0);
        c += Offset(thin / 2 * flip, 0);
        d -= Offset(thin / 2 * flip, 0);
      }
      final mid = (a + b + c + d) / 4;
      poly = [for (final p in [a, b, c, d]) mid + (p - mid) * 1.12];
    }
    final headR = w * .36;

    final limbs = <Limb>[];
    void limb(Offset? a, Offset? b, double r, HitZone z) {
      if (a != null && b != null) limbs.add(Limb(a, b, r, z));
    }

    final armR = w * .13, legR = w * .19;
    final le = pt(PoseLandmarkType.leftElbow), re = pt(PoseLandmarkType.rightElbow);
    limb(ls, le, armR, HitZone.arms);
    limb(le, pt(PoseLandmarkType.leftWrist), armR * .85, HitZone.arms);
    limb(rs, re, armR, HitZone.arms);
    limb(re, pt(PoseLandmarkType.rightWrist), armR * .85, HitZone.arms);
    limb(lh, lk, legR, HitZone.legs);
    limb(lk, la, legR * .8, HitZone.legs);
    limb(rh, rk, legR, HitZone.legs);
    limb(rk, ra, legR * .8, HitZone.legs);
    limb(la, pt(PoseLandmarkType.leftFootIndex), legR * .6, HitZone.legs);
    limb(ra, pt(PoseLandmarkType.rightFootIndex), legR * .6, HitZone.legs);

    Rect box(Iterable<Offset> all) => all.map((p) => p & Size.zero).reduce((a, b) => a.expandToInclude(b));
    return Target(
      body: box([
        if (headC != null) ...[headC - Offset(headR, headR), headC + Offset(headR, headR)],
        ...poly,
        for (final l in limbs) ...[l.a, l.b],
      ]),
      torso: poly.isEmpty ? null : box(poly),
      headC: headC,
      headR: headR,
      torsoPoly: poly,
      limbs: limbs,
      shoulders: w,
    );
  }
}

/// The people in view. When the detector loses someone for a frame or two he
/// is kept a moment longer, so shots don't fall into the gap.
class TargetTrack {
  static const holdMs = 260;
  List<Target> _now = const [];
  int _seen = 0;

  void update(List<Target> t, int now) {
    if (t.isEmpty && now - _seen < holdMs) return;
    // the shirt is remembered: one bad picture, or a moment when only the legs
    // show, must not turn somebody into somebody else
    if (now - _seen < holdMs + 250) {
      for (final n in t) {
        final c = n.body.center;
        Target? was;
        for (final o in _now) {
          if ((o.body.center - c).distance < n.shoulders * 1.2 && (was == null || (o.body.center - c).distance < (was.body.center - c).distance)) was = o;
        }
        final a = was?.shirt, b = n.shirt;
        if (a != null) n.shirt = b == null ? a : [for (var i = 0; i < 3; i++) a[i] * .7 + b[i] * .3];
      }
    }
    _now = t;
    if (t.isNotEmpty) _seen = now;
  }

  List<Target> at(int now) => now - _seen < holdMs + 250 ? _now : const [];
}
