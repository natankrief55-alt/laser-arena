import 'dart:math' as math;
import 'dart:typed_data';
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

/// Which points of the middle of the picture belong to a person, by their
/// outline: 0 surely not .. 255 surely. On its own it takes a coat on a chair
/// for somebody, so it only says how far a body that was found reaches.
class Outline {
  static const wide = 128, high = 96;
  final Uint8List at;
  final Rect where;
  const Outline(this.at, this.where);

  /// Null outside the part that was looked at.
  int? of(Offset p) {
    if (at.length != wide * high || !where.contains(p)) return null;
    final x = (p.dx - where.left) * wide ~/ where.width, y = (p.dy - where.top) * high ~/ where.height;
    return at[y.clamp(0, high - 1) * wide + x.clamp(0, wide - 1)];
  }
}

/// A person seen by the camera, in picture coordinates. Built from the body
/// skeleton so a hit only counts on the actual body, not a loose box. Any part
/// may be missing: behind a bench there may be only legs.
class Target {
  final Rect body; // bounding box (for sizes)
  final Rect? torso; // where the shirt is, when it is in view
  final Offset? headC;
  final double headR;

  /// The same person as found by the closer look around the crosshair.
  Target? closer;
  final List<Offset> torsoPoly;
  final List<Limb> limbs;

  /// Shoulder width in picture pixels, measured or worked out from the legs.
  final double shoulders;
  List<double>? shirt, legs, shoes; // average RGB of torso, thighs and feet, filled from the camera frame
  final Rect? thigh; // where the trousers are, when they are in view

  /// How fast he moves across the picture by himself, in pixels a second.
  Offset speed = Offset.zero;

  /// How certain the detector is of the points he is made of, 0..1.
  final double sure;

  /// Shoulders, hips and a knee, all clear and in the order of a person.
  final bool whole;

  int looks = 1; // pictures in a row with him
  int backedAt = 0; // when his outline was last found as well
  Target({this.sure = 1, this.whole = false, required this.body, this.torso, this.thigh, this.headC, required this.headR, required this.torsoPoly, required this.limbs, required this.shoulders});

  bool get legsOnly => headC == null && torsoPoly.isEmpty;

  /// The steadiest point of him.
  Offset get anchor => torso?.center ?? headC ?? body.center;

  /// How much of him the outline agrees is a person, 0..1. The skeleton is
  /// sometimes imagined on a bare wall or in the sky; the outline is looked for
  /// by another way, and finds nothing there. Null when he is outside of it.
  double? backing(Outline o) {
    final h = headC;
    final all = [
      if (h != null) for (final (x, y) in const [(0.0, 0.0), (-.4, 0.0), (.4, 0.0), (0.0, -.4), (0.0, .4)]) h + Offset(x, y) * headR,
      if (torsoPoly.isNotEmpty) ...[
        for (final p in torsoPoly) Offset.lerp(p, torsoPoly.reduce((a, b) => a + b) / torsoPoly.length.toDouble(), .5)!,
        torsoPoly.reduce((a, b) => a + b) / torsoPoly.length.toDouble(),
      ],
      for (final l in limbs) Offset.lerp(l.a, l.b, .5)!,
    ].map(o.of).whereType<int>().toList();
    return all.length < 2 ? null : all.reduce((a, b) => a + b) / all.length / 255;
  }

  static bool _inPoly(Offset p, List<Offset> poly) {
    var inside = false;
    for (var i = 0, j = poly.length - 1; i < poly.length; j = i++) {
      final pi = poly[i], pj = poly[j];
      if ((pi.dy > p.dy) != (pj.dy > p.dy) && p.dx < (pj.dx - pi.dx) * (p.dy - pi.dy) / (pj.dy - pi.dy) + pi.dx) inside = !inside;
    }
    return inside;
  }

  /// Which part of the player a point falls on, or null if it misses.
  HitZone? zoneAt(Offset p, [Outline? outline]) {
    final o = outline?.of(p), z = closer?._zone(p) ?? _zone(p);
    if (z != null) return o == null || o >= 26 ? z : null;
    if (o == null || o < 179) return null;
    // clothes, a raised knee, a turned back: his outline goes on past the bones
    final a = _nearest(p), b = closer?._nearest(p), n = b != null && b.off < a.off ? b : a;
    return n.off <= shoulders * .35 ? n.zone : null;
  }

  ({double off, HitZone zone}) _nearest(Offset p) {
    var off = double.infinity, zone = HitZone.body;
    void near(double d, HitZone z) {
      if (d < off) {
        off = d;
        zone = z;
      }
    }

    for (var i = 0; i < torsoPoly.length; i++) {
      near(_segDist(p, torsoPoly[i], torsoPoly[(i + 1) % torsoPoly.length]), HitZone.body);
    }
    if (headC != null) near(math.max(0, (p - headC!).distance - headR), HitZone.head);
    for (final l in limbs) {
      near(math.max(0, _segDist(p, l.a, l.b) - l.r), l.zone);
    }
    return (off: off, zone: zone);
  }

  HitZone? _zone(Offset p) {
    final h = headC;
    if (h != null && Offset(p.dx - h.dx, (p.dy - h.dy) / 1.2).distance <= headR) return HitZone.head; // taller than wide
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
      if (l == null || l.likelihood <= .4) return null;
      final o = Offset(l.x, l.y);
      return size.isEmpty || frame.contains(o) ? o : null;
    }

    var ls = pt(PoseLandmarkType.leftShoulder), rs = pt(PoseLandmarkType.rightShoulder);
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
    final le = pt(PoseLandmarkType.leftElbow), re = pt(PoseLandmarkType.rightElbow);
    final lw = pt(PoseLandmarkType.leftWrist), rw = pt(PoseLandmarkType.rightWrist);
    final lEar = pt(PoseLandmarkType.leftEar), rEar = pt(PoseLandmarkType.rightEar);
    measure(ls, le, 1.05);
    measure(rs, re, 1.05);
    measure(lEar, rEar, .45);
    final face = [pt(PoseLandmarkType.nose), pt(PoseLandmarkType.leftEye), pt(PoseLandmarkType.rightEye), lEar, rEar].whereType<Offset>().toList();
    final faceC = face.isEmpty ? null : face.reduce((a, b) => a + b) / face.length.toDouble();
    // half of him behind a wall: one shoulder is enough when what joins it shows
    var upper = ls != null && rs != null;
    if (!upper && (ls != null || rs != null)) {
      final one = (ls ?? rs)!;
      if (faceC != null) w = math.max(w, (faceC.dy - one.dy).abs() / .75);
      upper = w > 0 && (faceC != null || (ls != null ? lh ?? le : rh ?? re) != null);
      if (upper) {
        final side = ls == null ? 1.0 : -1.0; // the left shoulder is seen on the right, unless his back is turned
        var over = lh != null && rh != null ? (lh.dx - rh.dx) * side : (faceC != null ? 2 * (faceC.dx - one.dx) : w * .5 * side);
        over = over.clamp(-w, w);
        ls ??= one + Offset(over, 0);
        rs ??= one + Offset(over, 0);
      }
    }
    // without shoulders a real leg must be there: a knee and what joins it
    final leg = (lk != null && (lh != null || la != null)) || (rk != null && (rh != null || ra != null));
    // only a face over a wall
    final peek = !upper && face.length >= 3;
    if (!upper && !leg && !peek) return null;
    if (peek) {
      measure(pt(PoseLandmarkType.leftEye), pt(PoseLandmarkType.rightEye), .17);
    }
    w = math.max(w, 10);

    Offset? headC;
    var poly = const <Offset>[];
    if (peek) headC = faceC! - Offset(0, w * .06);
    if (upper) {
      headC = faceC != null ? faceC - Offset(0, w * .06) : (ls! + rs!) / 2 - Offset(0, w * .75);
      // sideways the shoulders fall on one line: keep the chest its real depth
      final across = ls! - rs!;
      var a = ls, b = rs;
      var c = rh ?? (lh != null ? lh - Offset(across.dx, 0) : rs + Offset(0, w * 1.4)), d = lh ?? (rh != null ? rh + Offset(across.dx, 0) : ls + Offset(0, w * 1.4));
      final flip = a.dx > b.dx ? -1.0 : 1.0, thin = w * .55 - (a.dx - b.dx).abs();
      if (thin > 0) {
        a -= Offset(thin / 2 * flip, 0);
        b += Offset(thin / 2 * flip, 0);
        c += Offset(thin / 2 * flip, 0);
        d -= Offset(thin / 2 * flip, 0);
      }
      final mid = (a + b + c + d) / 4;
      poly = [for (final p in [a, b, c, d]) mid + (p - mid) * 1.16];
    }
    final headR = w * .36;

    final limbs = <Limb>[];
    void limb(Offset? a, Offset? b, double r, HitZone z) {
      if (a != null && b != null) limbs.add(Limb(a, b, r, z));
    }

    final armR = w * .17, legR = w * .235;
    limb(ls, le, armR, HitZone.arms);
    limb(le, lw, armR * .85, HitZone.arms);
    limb(lw, pt(PoseLandmarkType.leftIndex) ?? pt(PoseLandmarkType.leftPinky), armR * .8, HitZone.arms);
    limb(rs, re, armR, HitZone.arms);
    limb(re, rw, armR * .85, HitZone.arms);
    limb(rw, pt(PoseLandmarkType.rightIndex) ?? pt(PoseLandmarkType.rightPinky), armR * .8, HitZone.arms);
    if (headC != null && upper) limb(headC, (ls! + rs!) / 2, w * .2, HitZone.body); // the neck
    limb(lh, rh, legR * 1.05, HitZone.legs);
    limb(lh, lk, legR, HitZone.legs);
    limb(lk, la, legR * .8, HitZone.legs);
    limb(rh, rk, legR, HitZone.legs);
    limb(rk, ra, legR * .8, HitZone.legs);
    limb(la, pt(PoseLandmarkType.leftFootIndex), legR * .6, HitZone.legs);
    limb(ra, pt(PoseLandmarkType.rightFootIndex), legR * .6, HitZone.legs);

    const bones = [PoseLandmarkType.leftShoulder, PoseLandmarkType.rightShoulder, PoseLandmarkType.leftHip, PoseLandmarkType.rightHip, PoseLandmarkType.leftKnee, PoseLandmarkType.rightKnee, PoseLandmarkType.leftAnkle, PoseLandmarkType.rightAnkle, PoseLandmarkType.leftElbow, PoseLandmarkType.rightElbow, PoseLandmarkType.nose, PoseLandmarkType.leftEye, PoseLandmarkType.rightEye];
    final seen = [for (final b in bones) if (pt(b) != null) pose.landmarks[b]!.likelihood];
    final sl = pt(PoseLandmarkType.leftShoulder), sr = pt(PoseLandmarkType.rightShoulder), knee = lk ?? rk;
    final whole = sl != null && sr != null && lh != null && rh != null && knee != null && math.max(sl.dy, sr.dy) < math.min(lh.dy, rh.dy) && (lh.dy + rh.dy) / 2 < knee.dy;

    Rect box(Iterable<Offset> all) => all.map((p) => p & Size.zero).reduce((a, b) => a.expandToInclude(b));
    return Target(
      sure: seen.isEmpty ? 0 : seen.reduce((a, b) => a + b) / seen.length,
      whole: whole,
      body: box([
        if (headC != null) ...[headC - Offset(headR, headR), headC + Offset(headR, headR)],
        ...poly,
        for (final l in limbs) ...[l.a, l.b],
      ]),
      torso: poly.isEmpty ? null : box(poly),
      thigh: lh != null && lk != null
          ? Rect.fromCircle(center: Offset.lerp(lh, lk, .4)!, radius: w * .14)
          : rh != null && rk != null
              ? Rect.fromCircle(center: Offset.lerp(rh, rk, .4)!, radius: w * .14)
              : null,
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
  int _seen = 0, _taken = 0;
  Offset _owed = Offset.zero; // turned while nobody was seen

  /// [taken]: when the picture was taken. [slid]: how far the whole view moved
  /// in the picture since the one before, because the phone turned.
  void update(List<Target> t, int now, {int? taken, Offset slid = Offset.zero, Outline? outline, double high = 720}) {
    _high = high;
    if (outline != null) _outlined = now;
    for (final n in t) {
      if (outline != null && (n.backing(outline) ?? 0) >= .5) n.backedAt = now;
    }
    final at = taken ?? now, gap = (at - _taken) / 1000;
    if (t.isEmpty && now - _seen < holdMs) {
      _owed += slid;
      return;
    }
    slid += _owed;
    _owed = Offset.zero;
    // the shirt is remembered: one bad picture, or a moment when only the legs
    // show, must not turn somebody into somebody else
    if (now - _seen < holdMs + 250) {
      for (final n in t) {
        final c = n.body.center - slid;
        Target? was;
        for (final o in _now) {
          if ((o.body.center - c).distance < n.shoulders * 1.2 && (was == null || (o.body.center - c).distance < (was.body.center - c).distance)) was = o;
        }
        if (was != null) {
          n.looks = was.looks + 1;
          n.backedAt = math.max(n.backedAt, was.backedAt);
        }
        if (was != null && gap > .02 && gap < .5) {
          // from what both pictures show: an arm coming into view is not a step
          final step = (n.anchor - slid - was.anchor) / gap;
          final fresh = n.legsOnly == was.legsOnly && step.distance < n.shoulders * 14 ? step : Offset.zero;
          n.speed = was.speed * .5 + fresh * .5;
        }
        List<double>? keep(List<double>? a, List<double>? b) => a == null ? b : b == null ? a : [for (var i = 0; i < 3; i++) a[i] * .7 + b[i] * .3];
        n.shirt = keep(was?.shirt, n.shirt);
        n.legs = keep(was?.legs, n.legs);
        n.shoes = keep(was?.shoes, n.shoes);
      }
    }
    _now = t;
    _taken = at;
    if (t.isNotEmpty) _seen = now;
  }

  List<Target> at(int now) => now - _seen < holdMs + 250 ? _now : const [];

  int _outlined = -9999;
  double _high = 720;

  /// Only those who are surely people: the only ones who can be hit.
  List<Target> real(int now) => at(now).where((t) => _isReal(t, now)).toList();

  bool _isReal(Target t, int now) {
    if (t.looks < 2 || t.sure < .5) return false;
    if (t.backedAt > 0 && now - t.backedAt < 800) return true;
    // the outline does not reach people some ten metres away, and some phones
    // have none: then the whole body must be clear, and stay so
    final small = t.shoulders < _high * .066, blind = now - _outlined > 1500;
    return (small || blind) && t.whole && t.sure >= .8 && t.looks >= 5;
  }
}
