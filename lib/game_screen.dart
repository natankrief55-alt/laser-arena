import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'hud.dart';
import 'geo.dart';
import 'match.dart';
import 'motion.dart';
import 'sfx.dart';
import 'weapon_view.dart';
import 'weapons.dart';

/// One detected person in camera-image coordinates, built from the pose
/// skeleton so a hit only counts on the actual body, not a loose box.
class _Limb {
  final Offset a, b;
  final double r;
  final HitZone zone;
  const _Limb(this.a, this.b, this.r, this.zone);
}

class Target {
  final Rect body; // bounding box (for sizes / colour sampling)
  final Rect head; // kept for compatibility
  final Rect torso;
  final Rect legs;
  final Offset headC;
  final double headR;
  final List<Offset> torsoPoly;
  final List<_Limb> limbs;
  List<double>? shirt; // average torso RGB, filled from the camera frame
  Target(this.body, this.head, this.torso, this.legs, this.headC, this.headR, this.torsoPoly, this.limbs);

  static double _segDist(Offset p, Offset a, Offset b) {
    final ab = b - a;
    final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
    if (len2 == 0) return (p - a).distance;
    final t = (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / len2).clamp(0.0, 1.0);
    return (p - (a + ab * t)).distance;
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
  HitZone? zoneAt(Offset p) {
    if ((p - headC).distance <= headR) return HitZone.head;
    if (torsoPoly.length >= 3 && _inPoly(p, torsoPoly)) return HitZone.body;
    HitZone? best;
    for (final l in limbs) {
      if (_segDist(p, l.a, l.b) <= l.r) {
        if (l.zone == HitZone.legs || best == null) best = l.zone;
      }
    }
    return best;
  }
}

class GameScreen extends StatefulWidget {
  final String playerName;
  final int shirt;
  final MatchSession? session;
  final int startWeapon;
  const GameScreen({super.key, required this.playerName, required this.shirt, this.session, this.startWeapon = 0});

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  // camera + detection
  CameraController? _cam;
  String? _error;
  bool _busy = false;
  DateTime _lastFrame = DateTime.fromMillisecondsSinceEpoch(0);
  final _detector = PoseDetector(
    options: PoseDetectorOptions(mode: PoseDetectionMode.stream, model: PoseDetectionModel.base),
  );
  List<Target> _targets = [];
  Size _imgSize = Size.zero;
  double _maxZoom = 1;

  // sensors + weapon animation
  final _motion = Motion();
  final _wc = WeaponController();
  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;
  final _rng = math.Random();

  // weapon state
  late int _wep = widget.startWeapon.clamp(0, weapons.length - 1);
  late final Map<String, int> _ammo = {for (final w in weapons) w.id: w.mag};
  late final Map<String, int> _reserve = {for (final w in weapons) w.id: w.reserve};
  bool _reloading = false;
  bool _firing = false;
  bool _ads = false;
  DateTime _lastShot = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _autoTimer;

  // feedback
  double _spread = 0; // crosshair bloom px
  Offset _shake = Offset.zero;
  double _shakeAmt = 0;
  double _hitT = 1; // hit marker progress 0..1
  bool _hitKill = false;
  String _banner = '';
  Timer? _bannerTimer;

  // training stats
  int _shots = 0, _hits = 0, _heads = 0;

  // multiplayer
  MatchSession? get _s => widget.session;
  StreamSubscription<MatchEvent>? _evSub;
  double _hurtT = 1; // damage flash progress
  double _hurtAmt = 0.3;
  final List<({String text, DateTime at})> _feed = [];
  double _respawnPoll = 0;
  GeoTracker? _geo;
  double? _hitDir; // relative bearing of the last shooter, degrees
  double _hitDirT = 1;
  final Map<String, DateTime> _pings = {}; // enemies shown on radar after they fire
  final DateTime _openedAt = DateTime.now();
  bool get _countingDown => _s != null && DateTime.now().difference(_openedAt).inMilliseconds < 3200;

  Weapon get weapon => weapons[_wep];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WakelockPlus.enable();
    Sfx.instance.init();
    _motion.start();
    _ticker = createTicker(_tick)..start();
    _startCamera();
    _s?.addListener(_onSession);
    _evSub = _s?.events.listen(_onEvent);
    if (_s != null) {
      _geo = GeoTracker(_s!.meRef)..start();
      for (final d in const [0, 1000, 2000]) {
        Future.delayed(Duration(milliseconds: d), () => mounted ? Sfx.instance.play('empty', volume: .9) : null);
      }
      Future.delayed(const Duration(milliseconds: 3000), () => mounted ? Sfx.instance.play('kill') : null);
    }
  }

  void _onSession() {
    if (!mounted) return;
    if (_s!.closed) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  String _nameOf(String id) => _s?.players[id]?.name ?? '?';

  void _onEvent(MatchEvent e) {
    final s = _s!;
    if (e.from != s.myId) _pings[e.from] = DateTime.now();
    if (e.to == s.myId) {
      _hurtT = 0;
      _hurtAmt = (0.12 + e.dmg / 160).clamp(0.12, 0.45);
      final shooter = s.players[e.from], mine = _geo?.last;
      if (shooter != null && shooter.hasLoc && mine != null) {
        final b = Geo.bearing(mine.latitude, mine.longitude, shooter.lat!, shooter.lng!);
        _hitDir = Geo.angleDiff(b, _motion.heading);
        _hitDirT = 0;
      }
      Sfx.instance.play('hurt', volume: .8);
      HapticFeedback.heavyImpact();
      _say(e.kill ? 'חוסלת ע"י ${_nameOf(e.from)}' : 'נפגעת ע"י ${_nameOf(e.from)}', kHudRed);
    }
    if (e.kill) {
      _feed.insert(0, (text: '${_nameOf(e.from)}  ▸  ${_nameOf(e.to)}', at: DateTime.now()));
      if (_feed.length > 4) _feed.removeLast();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    _autoTimer?.cancel();
    _bannerTimer?.cancel();
    _evSub?.cancel();
    _geo?.stop();
    _s?.removeListener(_onSession);
    _motion.dispose();
    _stopCamera();
    _detector.close();
    WakelockPlus.disable();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // the permission prompt makes the app "inactive" for a moment: ignore that,
    // only release the camera when the app really goes to the background
    if (state == AppLifecycleState.paused) {
      if (!_starting) _stopCamera();
    } else if (state == AppLifecycleState.resumed && _cam == null && !_starting) {
      _startCamera();
    }
  }

  bool _starting = false;

  void _tick(Duration now) {
    final dt = math.min(0.05, (now - _lastTick).inMicroseconds / 1e6);
    _lastTick = now;
    _spread = math.max(0, _spread - dt * 60);
    _shakeAmt = math.max(0, _shakeAmt - dt * 40);
    _shake = _shakeAmt > 0.1
        ? Offset((_rng.nextDouble() - 0.5) * _shakeAmt, (_rng.nextDouble() - 0.5) * _shakeAmt)
        : Offset.zero;
    if (_hitT < 1) _hitT = math.min(1, _hitT + dt / 0.3);
    if (_hurtT < 1) _hurtT = math.min(1, _hurtT + dt / 0.6);
    if (_hitDirT < 1) _hitDirT = math.min(1, _hitDirT + dt / 1.6);
    _feed.removeWhere((f) => DateTime.now().difference(f.at).inSeconds > 5);
    _respawnPoll += dt;
    if (_respawnPoll > 0.5) {
      _respawnPoll = 0;
      _s?.respawnIfDue();
    }
    if (mounted) setState(() {});
  }

  Future<void> _startCamera() async {
    if (_starting) return;
    _starting = true;
    try {
      final cams = await availableCameras();
      final back = cams.firstWhere((c) => c.lensDirection == CameraLensDirection.back, orElse: () => cams.first);
      CameraController? ctrl;
      Object? lastError;
      // some phones refuse the higher stream size together with analysis: fall back
      for (final preset in const [ResolutionPreset.high, ResolutionPreset.medium, ResolutionPreset.low]) {
        ctrl = CameraController(
          back,
          preset,
          enableAudio: false,
          imageFormatGroup: Platform.isAndroid ? ImageFormatGroup.nv21 : ImageFormatGroup.bgra8888,
        );
        try {
          await ctrl.initialize();
          lastError = null;
          break;
        } catch (e) {
          lastError = e;
          await ctrl.dispose();
          ctrl = null;
          await Future.delayed(const Duration(milliseconds: 300));
        }
      }
      if (ctrl == null) throw lastError ?? 'camera';
      try {
        await ctrl.lockCaptureOrientation(DeviceOrientation.landscapeLeft);
      } catch (_) {}
      try {
        _maxZoom = await ctrl.getMaxZoomLevel();
      } catch (_) {}
      await ctrl.startImageStream(_onFrame);
      if (!mounted) {
        await ctrl.dispose();
        return;
      }
      setState(() {
        _cam = ctrl;
        _error = null;
      });
    } on CameraException catch (e) {
      if (mounted) {
        setState(() => _error = e.code == 'CameraAccessDenied'
            ? 'אין הרשאה למצלמה. הגדרות ← אפליקציות ← זירת לייזר ← הרשאות ← מצלמה.'
            : 'שגיאת מצלמה: ${e.description ?? e.code}');
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'שגיאת מצלמה: $e');
    } finally {
      _starting = false;
    }
  }

  Future<void> _stopCamera() async {
    final c = _cam;
    _cam = null;
    if (c == null) return;
    try {
      if (c.value.isStreamingImages) await c.stopImageStream();
    } catch (_) {}
    await c.dispose();
  }

  // ---------------- detection ----------------

  Future<void> _onFrame(CameraImage img) async {
    final now = DateTime.now();
    if (_busy || now.difference(_lastFrame).inMilliseconds < 70) return;
    _busy = true;
    _lastFrame = now;
    try {
      final input = _toInputImage(img);
      if (input == null) return;
      final poses = await _detector.processImage(input);
      final rot = input.metadata!.rotation;
      final upright = (rot == InputImageRotation.rotation90deg || rot == InputImageRotation.rotation270deg)
          ? Size(img.height.toDouble(), img.width.toDouble())
          : Size(img.width.toDouble(), img.height.toDouble());
      final targets = <Target>[];
      for (final pose in poses) {
        final t = _targetFromPose(pose);
        if (t != null) {
          if (_s != null) t.shirt = _sampleColor(img, t.torso, rot);
          targets.add(t);
        }
      }
      _targets = targets;
      _imgSize = upright;
    } catch (_) {
      // a dropped frame is fine
    } finally {
      _busy = false;
    }
  }

  /// Average colour of a torso rect (upright image coords) from the raw frame.
  List<double>? _sampleColor(CameraImage img, Rect r, InputImageRotation rot) {
    if (r.isEmpty) return null;
    final w = img.width, h = img.height;
    final bytes = img.planes.first.bytes;
    final row = img.planes.first.bytesPerRow;
    double sr = 0, sg = 0, sb = 0;
    var n = 0;
    for (var iy = 0; iy < 6; iy++) {
      for (var ix = 0; ix < 6; ix++) {
        final ux = r.left + r.width * (0.25 + 0.5 * ix / 5);
        final uy = r.top + r.height * (0.15 + 0.5 * iy / 5);
        int x, y;
        switch (rot) {
          case InputImageRotation.rotation90deg:
            x = uy.toInt();
            y = (h - 1 - ux).toInt();
          case InputImageRotation.rotation180deg:
            x = (w - 1 - ux).toInt();
            y = (h - 1 - uy).toInt();
          case InputImageRotation.rotation270deg:
            x = (w - 1 - uy).toInt();
            y = ux.toInt();
          default:
            x = ux.toInt();
            y = uy.toInt();
        }
        if (x < 0 || y < 0 || x >= w || y >= h) continue;
        double R, G, B;
        if (Platform.isAndroid) {
          // NV21: Y plane, then interleaved V/U at half resolution
          final yy = bytes[y * row + x].toDouble();
          final uvIndex = h * row + (y >> 1) * row + (x & ~1);
          if (uvIndex + 1 >= bytes.length) continue;
          final v = bytes[uvIndex] - 128.0, u = bytes[uvIndex + 1] - 128.0;
          R = yy + 1.402 * v;
          G = yy - 0.344 * u - 0.714 * v;
          B = yy + 1.772 * u;
        } else {
          final i = y * row + x * 4;
          if (i + 2 >= bytes.length) continue;
          B = bytes[i].toDouble();
          G = bytes[i + 1].toDouble();
          R = bytes[i + 2].toDouble();
        }
        sr += R.clamp(0, 255);
        sg += G.clamp(0, 255);
        sb += B.clamp(0, 255);
        n++;
      }
    }
    if (n == 0) return null;
    return [sr / n, sg / n, sb / n];
  }

  static double _colorDist(List<double> a, Color c) {
    final b = [c.r * 255, c.g * 255, c.b * 255];
    final sa = a[0] + a[1] + a[2] + 1, sb = b[0] + b[1] + b[2] + 1;
    final chroma = math.sqrt(math.pow(a[0] / sa - b[0] / sb, 2) + math.pow(a[1] / sa - b[1] / sb, 2) + math.pow(a[2] / sa - b[2] / sb, 2)) * 600;
    return chroma + (sa - sb).abs() / 6;
  }

  /// Which enemy was hit. Uses where the phones are (GPS + compass) when
  /// available, then shirt colour to break ties. Returns null with a reason
  /// when nobody plausible is in the aim direction.
  ({String? id, String? reason}) _pickVictim(Target t) {
    final s = _s!;
    final me = s.me;
    final now = DateTime.now().millisecondsSinceEpoch;
    var enemies = s.players.values.where((p) => p.id != s.myId && p.alive && !(s.teams && me != null && p.team == me.team)).toList();
    if (enemies.isEmpty) return (id: null, reason: 'אין יריבים חיים');

    final mine = _geo?.last;
    final located = enemies.where((p) => p.hasLoc && (now - p.locTs).abs() < 8000).toList();
    final Map<String, double> angleScore = {};
    if (mine != null && located.isNotEmpty && _motion.hasCompass) {
      final inSight = <PlayerState>[];
      for (final p in located) {
        final d = Geo.distance(mine.latitude, mine.longitude, p.lat!, p.lng!);
        final err = mine.accuracy + (p.acc ?? 10) + 2;
        final diff = Geo.angleDiff(Geo.bearing(mine.latitude, mine.longitude, p.lat!, p.lng!), _motion.heading).abs();
        // allowed cone: GPS uncertainty seen from this distance + compass error
        final cone = d <= err ? 180.0 : (math.atan(err / d) * 180 / math.pi + 25).clamp(25.0, 90.0);
        if (diff <= cone) {
          inSight.add(p);
          angleScore[p.id] = diff / cone;
        }
      }
      // enemies without a fresh location can't be ruled out
      final unknown = enemies.where((p) => !located.contains(p)).toList();
      if (inSight.isEmpty && unknown.isEmpty) return (id: null, reason: 'אין יריב בכיוון הזה');
      enemies = [...inSight, ...unknown];
    }
    if (enemies.length == 1) return (id: enemies.first.id, reason: null);
    double score(PlayerState p) {
      final a = angleScore[p.id] ?? 0.5;
      final c = t.shirt == null ? 0.5 : (_colorDist(t.shirt!, shirtColors[p.color].color) / 400).clamp(0.0, 1.0);
      return a * 0.6 + c * 0.4;
    }
    enemies.sort((x, y) => score(x).compareTo(score(y)));
    return (id: enemies.first.id, reason: null);
  }

  InputImage? _toInputImage(CameraImage img) {
    final cam = _cam?.description;
    if (cam == null) return null;
    InputImageRotation? rotation;
    if (Platform.isIOS) {
      rotation = InputImageRotationValue.fromRawValue(cam.sensorOrientation);
    } else {
      const deviceDeg = 90; // locked to landscapeLeft
      final comp = (cam.sensorOrientation - deviceDeg + 360) % 360;
      rotation = InputImageRotationValue.fromRawValue(comp);
    }
    if (rotation == null) return null;
    final format = InputImageFormatValue.fromRawValue(img.format.raw);
    if (format == null) return null;
    if (Platform.isAndroid && format != InputImageFormat.nv21) return null;
    if (Platform.isIOS && format != InputImageFormat.bgra8888) return null;
    if (img.planes.length != 1) return null;
    final plane = img.planes.first;
    return InputImage.fromBytes(
      bytes: plane.bytes,
      metadata: InputImageMetadata(
        size: Size(img.width.toDouble(), img.height.toDouble()),
        rotation: rotation,
        format: format,
        bytesPerRow: plane.bytesPerRow,
      ),
    );
  }

  Target? _targetFromPose(Pose pose) {
    PoseLandmark? lm(PoseLandmarkType t) {
      final l = pose.landmarks[t];
      return (l != null && l.likelihood > 0.5) ? l : null;
    }

    Offset? pt(PoseLandmarkType t) {
      final l = lm(t);
      return l == null ? null : Offset(l.x, l.y);
    }

    final ls = pt(PoseLandmarkType.leftShoulder), rs = pt(PoseLandmarkType.rightShoulder);
    if (ls == null || rs == null) return null; // need at least the shoulders
    final shoulderW = math.max((ls - rs).distance, 10.0);
    final lh = pt(PoseLandmarkType.leftHip), rh = pt(PoseLandmarkType.rightHip);

    // head: centre of the face landmarks, radius from shoulder width
    final face = [
      PoseLandmarkType.nose, PoseLandmarkType.leftEye, PoseLandmarkType.rightEye,
      PoseLandmarkType.leftEar, PoseLandmarkType.rightEar,
    ].map(pt).whereType<Offset>().toList();
    final mid = (ls + rs) / 2;
    final headC = face.isNotEmpty
        ? face.reduce((a, b) => a + b) / face.length.toDouble() - Offset(0, shoulderW * 0.06)
        : mid - Offset(0, shoulderW * 0.75);
    final headR = shoulderW * 0.36;

    // torso quad, slightly inflated
    final hipL = lh ?? ls + Offset(0, shoulderW * 1.4), hipR = rh ?? rs + Offset(0, shoulderW * 1.4);
    final center = (ls + rs + hipL + hipR) / 4;
    final torsoPoly = [ls, rs, hipR, hipL].map((p) => center + (p - center) * 1.12).toList();

    final limbs = <_Limb>[];
    void limb(PoseLandmarkType a, PoseLandmarkType b, double r, HitZone z) {
      final pa = pt(a), pb = pt(b);
      if (pa != null && pb != null) limbs.add(_Limb(pa, pb, r, z));
    }

    final armR = shoulderW * 0.13, legR = shoulderW * 0.17;
    limb(PoseLandmarkType.leftShoulder, PoseLandmarkType.leftElbow, armR, HitZone.arms);
    limb(PoseLandmarkType.leftElbow, PoseLandmarkType.leftWrist, armR * 0.85, HitZone.arms);
    limb(PoseLandmarkType.rightShoulder, PoseLandmarkType.rightElbow, armR, HitZone.arms);
    limb(PoseLandmarkType.rightElbow, PoseLandmarkType.rightWrist, armR * 0.85, HitZone.arms);
    limb(PoseLandmarkType.leftHip, PoseLandmarkType.leftKnee, legR, HitZone.legs);
    limb(PoseLandmarkType.leftKnee, PoseLandmarkType.leftAnkle, legR * 0.8, HitZone.legs);
    limb(PoseLandmarkType.rightHip, PoseLandmarkType.rightKnee, legR, HitZone.legs);
    limb(PoseLandmarkType.rightKnee, PoseLandmarkType.rightAnkle, legR * 0.8, HitZone.legs);

    // bounding boxes
    final all = [headC - Offset(headR, headR), headC + Offset(headR, headR), ...torsoPoly, for (final l in limbs) ...[l.a, l.b]];
    var x0 = all.first.dx, x1 = x0, y0 = all.first.dy, y1 = y0;
    for (final p in all) {
      x0 = math.min(x0, p.dx);
      x1 = math.max(x1, p.dx);
      y0 = math.min(y0, p.dy);
      y1 = math.max(y1, p.dy);
    }
    final body = Rect.fromLTRB(x0, y0, x1, y1);
    var tx0 = torsoPoly.first.dx, tx1 = tx0, ty0 = torsoPoly.first.dy, ty1 = ty0;
    for (final p in torsoPoly) {
      tx0 = math.min(tx0, p.dx);
      tx1 = math.max(tx1, p.dx);
      ty0 = math.min(ty0, p.dy);
      ty1 = math.max(ty1, p.dy);
    }
    final torso = Rect.fromLTRB(tx0, ty0, tx1, ty1);
    final legs = Rect.fromLTRB(x0, ty1, x1, math.max(y1, ty1 + 1));
    return Target(body, Rect.fromCircle(center: headC, radius: headR), torso, legs, headC, headR, torsoPoly, limbs);
  }

  /// The person under the crosshair (screen centre = image centre).
  ({Target t, HitZone zone})? _aimed([Offset screenOffset = Offset.zero]) {
    if (_imgSize.isEmpty) return null;
    final sz = MediaQuery.of(context).size;
    final scale = math.max(sz.width / _imgSize.width, sz.height / _imgSize.height);
    final c = Offset(_imgSize.width / 2, _imgSize.height / 2) + screenOffset / scale;
    ({Target t, HitZone zone})? best;
    for (final t in _targets) {
      final z = t.zoneAt(c);
      if (z == null) continue;
      if (z == HitZone.head) return (t: t, zone: z);
      if (best == null || t.body.width * t.body.height < best.t.body.width * best.t.body.height) best = (t: t, zone: z);
    }
    return best;
  }

  // ---------------- weapons ----------------

  void _startFire() {
    _firing = true;
    _shoot();
    _autoTimer?.cancel();
    if (weapon.auto) {
      _autoTimer = Timer.periodic(const Duration(milliseconds: 20), (_) {
        if (_firing) _shoot();
      });
    }
  }

  void _stopFire() {
    _firing = false;
    _autoTimer?.cancel();
  }

  void _shoot() {
    final w = weapon;
    final now = DateTime.now();
    if (_reloading || now.difference(_lastShot).inMilliseconds < w.fireMs) return;
    if (_s != null && (_s!.state != 'playing' || _s!.me?.alive == false || _countingDown)) return;
    if ((_ammo[w.id] ?? 0) <= 0) {
      Sfx.instance.play('empty', volume: .7);
      _reload();
      return;
    }
    _lastShot = now;
    _ammo[w.id] = _ammo[w.id]! - 1;
    _shots++;
    Sfx.instance.play(w.id);
    if (w.damage >= 50) {
      HapticFeedback.heavyImpact();
    } else {
      HapticFeedback.mediumImpact();
    }
    _wc.fire();
    if (w.boltAction) {
      Future.delayed(const Duration(milliseconds: 450), () => Sfx.instance.play('bolt'));
    }
    // accuracy: weapon base spread (hip / aimed) plus bloom from firing
    final radius = (_ads ? w.adsSpread : w.hipSpread) + _spread * 0.6;
    Offset rnd(double r) {
      final ang = _rng.nextDouble() * math.pi * 2;
      final d = math.sqrt(_rng.nextDouble()) * r;
      return Offset(math.cos(ang) * d, math.sin(ang) * d);
    }

    _spread = math.min(28, _spread + (_ads ? 3 : 7) * (w.damage >= 50 ? 2 : 1));
    _shakeAmt = math.min(12, _shakeAmt + w.recoilKick * 80);

    // trace the shot (or each shotgun pellet)
    final Map<Target, List<HitZone>> hitsOn = {};
    for (var i = 0; i < w.pellets; i++) {
      final a = _aimed(rnd(w.pellets > 1 ? (_ads ? w.adsSpread : w.hipSpread) : radius));
      if (a != null) hitsOn.putIfAbsent(a.t, () => []).add(a.zone);
    }
    if (hitsOn.isNotEmpty) {
      // the target that took the most pellets
      final t = hitsOn.keys.reduce((x, y) => hitsOn[x]!.length >= hitsOn[y]!.length ? x : y);
      final zones = hitsOn[t]!;
      final dmg = zones.fold<int>(0, (sum, z) => sum + w.damageFor(z));
      final head = zones.contains(HitZone.head);
      final zone = head ? HitZone.head : (zones.contains(HitZone.body) ? HitZone.body : zones.first);
      _hits++;
      if (head) _heads++;
      if (_s != null) {
        final pick = _pickVictim(t);
        final victim = pick.id;
        if (victim == null) {
          _say(pick.reason ?? '', kHudDim);
        } else {
          _hitMarker(false, head);
          _say('${zone.label}  $dmg', head ? kHudRed : kHudWhite);
          _s!.hit(to: victim, zone: zone, damage: dmg, weapon: w.code).then((kill) {
            if (kill && mounted) {
              _hitMarker(true, head);
              _say('ELIMINATED  ${_nameOf(victim)}', kHudRed);
            }
          }).catchError((_) {});
        }
      } else {
        final kill = dmg >= 100;
        _hitMarker(kill, head);
        _say('${zone.label}  $dmg', head || kill ? kHudRed : kHudWhite);
      }
    }
    if (_ammo[w.id] == 0) {
      Future.delayed(const Duration(milliseconds: 250), _reload);
    }
  }

  void _reload() {
    final w = weapon;
    if (_reloading || _ammo[w.id] == w.mag || (_reserve[w.id] ?? 0) <= 0) return;
    _stopFire();
    _setAds(false);
    _reloading = true;
    _wc.setReloading(true);
    Sfx.instance.play('reload');
    Future.delayed(Duration(milliseconds: w.reloadMs), () {
      if (!mounted) return;
      final need = w.mag - _ammo[w.id]!;
      final take = math.min(need, _reserve[w.id]!);
      _ammo[w.id] = _ammo[w.id]! + take;
      _reserve[w.id] = _reserve[w.id]! - take;
      _reloading = false;
      _wc.setReloading(false);
    });
  }

  void _setWeapon(int i) {
    if (_reloading || i == _wep) return;
    _stopFire();
    _setAds(false);
    HapticFeedback.selectionClick();
    Sfx.instance.play('reload', volume: .4);
    setState(() => _wep = i);
  }

  Future<void> _setAds(bool on) async {
    if (on == _ads) return;
    _ads = on;
    _wc.setAds(on);
    try {
      await _cam?.setZoomLevel(on ? math.min(_maxZoom, weapon.adsZoom) : 1.0);
    } catch (_) {}
  }

  void _hitMarker(bool kill, [bool head = false]) {
    Sfx.instance.play(head ? 'hit_head' : 'hit_body');
    if (kill) Future.delayed(const Duration(milliseconds: 120), () => Sfx.instance.play('kill', volume: .8));
    if (kill) HapticFeedback.heavyImpact();
    _hitT = 0;
    _hitKill = kill;
  }

  void _say(String s, Color c) {
    _bannerTimer?.cancel();
    _banner = s;
    _bannerColor = c;
    _bannerTimer = Timer(const Duration(milliseconds: 1100), () => _banner = '');
  }

  Color _bannerColor = kHudWhite;

  // ---------------- UI ----------------

  void _nextWeapon() => _setWeapon((_wep + 1) % weapons.length);

  @override
  Widget build(BuildContext context) {
    final cam = _cam;
    final aim = _aimed();
    final size = MediaQuery.of(context).size;
    final pad = MediaQuery.of(context).padding;
    final sniperScope = _ads && weapon.id == 'sniper';

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // camera with recoil shake
          Transform.translate(
            offset: _shake,
            child: Stack(fit: StackFit.expand, children: [
              if (cam != null && cam.value.isInitialized)
                ClipRect(
                  child: FittedBox(
                    fit: BoxFit.cover,
                    child: SizedBox(
                      width: math.max(cam.value.previewSize!.width, cam.value.previewSize!.height),
                      height: math.min(cam.value.previewSize!.width, cam.value.previewSize!.height),
                      child: CameraPreview(cam),
                    ),
                  ),
                ),

            ]),
          ),

          // soft vignette
          const IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  radius: 1.15,
                  colors: [Color(0x00000000), Color(0x00000000), Color(0x66000000)],
                  stops: [0, 0.65, 1],
                ),
              ),
            ),
          ),

          if (!sniperScope) IgnorePointer(child: WeaponView(weapon: weapon, controller: _wc, motion: _motion)),
          if (sniperScope) const IgnorePointer(child: _SniperScope()),

          // level line: only shows up when the phone is noticeably tilted
          IgnorePointer(
            child: ListenableBuilder(
              listenable: _motion,
              builder: (_, __) => (_motion.roll * 180 / math.pi).abs() > 4
                  ? CustomPaint(size: size, painter: LevelPainter(_motion.roll))
                  : const SizedBox.shrink(),
            ),
          ),
          if (!sniperScope)
            Center(
              child: IgnorePointer(
                child: CustomPaint(
                  size: const Size(120, 120),
                  painter: CrosshairPainter(spread: _spread, locked: aim != null, ads: _ads),
                ),
              ),
            ),
          if (_hitT < 1)
            Center(child: IgnorePointer(child: CustomPaint(size: const Size(60, 60), painter: HitMarkerPainter(_hitKill ? kHudRed : kHudWhite, _hitT)))),
          if (_banner.isNotEmpty)
            Align(alignment: const Alignment(0, 0.2), child: IgnorePointer(child: Text(_banner, style: teko(28, color: _bannerColor)))),

          // ---------- HUD (PUBG-style layout) ----------
          // top centre: compass
          Positioned(
            top: 6 + pad.top,
            left: size.width * 0.34,
            right: size.width * 0.34,
            height: 32,
            child: IgnorePointer(
              child: ListenableBuilder(
                listenable: _motion,
                builder: (_, __) => _motion.hasCompass ? CustomPaint(painter: CompassPainter(_motion.heading)) : const SizedBox.shrink(),
              ),
            ),
          ),
          // top left: menu
          Positioned(
            top: 8 + pad.top,
            left: 12 + pad.left,
            child: GestureDetector(
              onTap: () => Navigator.of(context).pop(),
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: const Color(0x55000000), borderRadius: BorderRadius.circular(6)),
                child: const Icon(Icons.menu, color: kHudWhite, size: 20),
              ),
            ),
          ),
          // top right: minimap + score
          Positioned(
            top: 8 + pad.top,
            right: 12 + pad.right,
            child: IgnorePointer(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (_s != null)
                    CustomPaint(
                      size: const Size(104, 104),
                      painter: _RadarPainter(session: _s!, me: _geo?.last, heading: _motion.heading, pings: _pings, gpsStatus: _geo?.status ?? ''),
                    ),
                  const SizedBox(height: 4),
                  _s == null
                      ? Text.rich(
                          TextSpan(children: [
                            TextSpan(text: 'HITS ', style: teko(16, color: kHudDim, w: FontWeight.w500)),
                            TextSpan(text: '$_hits/$_shots  ', style: teko(20)),
                            TextSpan(text: 'HS ', style: teko(16, color: kHudDim, w: FontWeight.w500)),
                            TextSpan(text: '$_heads', style: teko(20, color: kHudRed)),
                          ]),
                          textDirection: TextDirection.ltr,
                        )
                      : _ScoreBoard(session: _s!),
                  for (final f in _feed) Text(f.text, style: rubik(12)),
                ],
              ),
            ),
          ),
          // bottom centre: health bar + weapon slot (tap = switch weapon)
          Positioned(
            bottom: 8,
            left: size.width * 0.33,
            right: size.width * 0.33,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    GestureDetector(
                      onTap: _nextWeapon,
                      child: Container(
                        height: 44,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: const Color(0x66000000),
                          border: Border.all(color: const Color(0x55FFFFFF)),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, textDirection: TextDirection.ltr, children: [
                          SizedBox(width: 62, child: Image.asset(weapon.thumb, fit: BoxFit.contain)),
                          const SizedBox(width: 8),
                          Text('${_ammo[weapon.id]}', style: teko(26, color: _ammo[weapon.id]! <= weapon.mag ~/ 4 ? kHudRed : kHudWhite)),
                          Text(' | ${_reserve[weapon.id]}', style: teko(18, color: kHudDim, w: FontWeight.w500)),
                          const SizedBox(width: 6),
                          const Icon(Icons.swap_vert, size: 16, color: kHudDim),
                        ]),
                      ),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: _reload,
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: _reloading ? const Color(0x55F2A900) : const Color(0x66000000),
                          border: Border.all(color: const Color(0x55FFFFFF)),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Icon(Icons.autorenew, color: kHudWhite, size: 22),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                IgnorePointer(child: _HealthBar(hp: _s != null && _s!.mode == GameMode.hp ? (_s!.me?.hp ?? 100) : 100)),
              ],
            ),
          ),
          // right: fire + scope
          Positioned(
            right: 28 + pad.right,
            bottom: size.height * 0.2,
            child: HudButton(size: 86, ring: const Color(0x66FFFFFF), onDown: _startFire, onUp: _stopFire, child: const BulletIcon(size: 34)),
          ),
          Positioned(
            right: 126 + pad.right,
            bottom: size.height * 0.2 + 70,
            child: HudButton(size: 52, active: _ads, onTap: () => _setAds(!_ads), child: const Icon(Icons.center_focus_strong, color: kHudWhite, size: 24)),
          ),
          // left: second fire button
          Positioned(
            left: 36 + pad.left,
            bottom: size.height * 0.34,
            child: HudButton(size: 66, ring: const Color(0x44FFFFFF), onDown: _startFire, onUp: _stopFire, child: const BulletIcon(size: 26)),
          ),

          if (_s != null && _s!.mode == GameMode.hp && (_s!.me?.hp ?? 100) < 30 && _s!.me?.alive != false)
            IgnorePointer(
              child: Opacity(
                opacity: 0.25 + 0.2 * math.sin(DateTime.now().millisecondsSinceEpoch / 180),
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(radius: 1.05, colors: [Color(0x00FF0000), Color(0x88A00000)], stops: [0.6, 1]),
                  ),
                ),
              ),
            ),
          if (_hitDirT < 1 && _hitDir != null)
            IgnorePointer(child: CustomPaint(size: size, painter: _HitDirPainter(_hitDir!, 1 - _hitDirT))),
          if (_countingDown)
            IgnorePointer(
              child: Container(
                color: const Color(0x66000000),
                alignment: Alignment.center,
                child: Text(
                  '${math.max(1, 3 - DateTime.now().difference(_openedAt).inMilliseconds ~/ 1000)}',
                  style: teko(140, color: kHudGold),
                ),
              ),
            ),
          if (_hurtT < 1)
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    radius: 1.0,
                    colors: [const Color(0x00FF0000), Color.fromRGBO(200, 0, 0, _hurtAmt * (1 - _hurtT))],
                    stops: const [0.7, 1],
                  ),
                ),
              ),
            ),
          if (_s != null && _s!.state == 'playing' && _s!.me?.alive == false)
            Container(
              color: const Color(0x99300000),
              alignment: Alignment.center,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('ELIMINATED', style: teko(64, color: kHudRed)),
                Text('חוזר למשחק בעוד ${math.max(0, ((_s!.me!.respawnAt - DateTime.now().millisecondsSinceEpoch) / 1000).ceil())}', style: rubik(18)),
              ]),
            ),
          if (_s != null && _s!.state == 'ended') _EndOverlay(session: _s!),
          if (_error != null || cam == null)
            Container(
              color: Colors.black87,
              alignment: Alignment.center,
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_error ?? 'פותח מצלמה…', textAlign: TextAlign.center, style: rubik(18)),
                  const SizedBox(height: 16),
                  if (_error != null)
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      FilledButton(
                        onPressed: () {
                          setState(() => _error = null);
                          _startCamera();
                        },
                        child: const Text('נסה שוב'),
                      ),
                      const SizedBox(width: 10),
                      OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: const Text('חזרה')),
                    ]),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _SniperScope extends StatelessWidget {
  const _SniperScope();

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _ScopePainter(), size: Size.infinite);
}

class _ScopePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.height * 0.46;
    final outer = Path()..addRect(Offset.zero & size);
    final hole = Path()..addOval(Rect.fromCircle(center: c, radius: r));
    canvas.drawPath(Path.combine(PathOperation.difference, outer, hole), Paint()..color = Colors.black);
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(colors: const [Color(0x00000000), Color(0x00000000), Color(0xCC000000)], stops: const [0, 0.85, 1])
            .createShader(Rect.fromCircle(center: c, radius: r)),
    );
    final p = Paint()
      ..color = Colors.black
      ..strokeWidth = 1.6;
    canvas.drawLine(Offset(c.dx - r, c.dy), Offset(c.dx + r, c.dy), p);
    canvas.drawLine(Offset(c.dx, c.dy - r), Offset(c.dx, c.dy + r), p);
    final thick = Paint()
      ..color = Colors.black
      ..strokeWidth = 6;
    canvas.drawLine(Offset(c.dx - r, c.dy), Offset(c.dx - r * 0.35, c.dy), thick);
    canvas.drawLine(Offset(c.dx + r * 0.35, c.dy), Offset(c.dx + r, c.dy), thick);
    canvas.drawLine(Offset(c.dx, c.dy + r * 0.35), Offset(c.dx, c.dy + r), thick);
    for (var i = 1; i <= 4; i++) {
      final d = r * 0.07 * i;
      canvas.drawLine(Offset(c.dx - 5, c.dy + d), Offset(c.dx + 5, c.dy + d), p);
      canvas.drawLine(Offset(c.dx + d, c.dy - 5), Offset(c.dx + d, c.dy + 5), p);
      canvas.drawLine(Offset(c.dx - d, c.dy - 5), Offset(c.dx - d, c.dy + 5), p);
    }
    canvas.drawCircle(c, 2.5, Paint()..color = const Color(0xFFFF3B47));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}


/// Top-right live score in a match.
class _ScoreBoard extends StatelessWidget {
  final MatchSession session;
  const _ScoreBoard({required this.session});

  @override
  Widget build(BuildContext context) {
    final s = session;
    if (s.teams) {
      int sum(String t) => s.players.values.where((p) => p.team == t).fold(0, (a, p) => a + p.score(s.mode));
      return Text.rich(
        TextSpan(children: [
          TextSpan(text: '${sum('A')}', style: teko(30, color: kHudRed)),
          TextSpan(text: '  :  ', style: teko(24, color: kHudDim)),
          TextSpan(text: '${sum('B')}', style: teko(30, color: const Color(0xFF3D8BFF))),
          TextSpan(text: '   / ${s.target}', style: teko(18, color: kHudDim, w: FontWeight.w500)),
        ]),
        textDirection: TextDirection.ltr,
      );
    }
    final list = s.players.values.toList()..sort((a, b) => b.score(s.mode).compareTo(a.score(s.mode)));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final p in list.take(4))
          Text.rich(
            TextSpan(children: [
              TextSpan(text: p.name, style: rubik(14, color: p.id == s.myId ? kHudGold : kHudWhite)),
              TextSpan(text: '  ${p.score(s.mode)}', style: teko(22, color: p.id == s.myId ? kHudGold : kHudWhite)),
            ]),
          ),
        Text('יעד: ${s.target}', style: rubik(12, color: kHudDim, w: FontWeight.w400)),
      ],
    );
  }
}

class _EndOverlay extends StatelessWidget {
  final MatchSession session;
  const _EndOverlay({required this.session});

  @override
  Widget build(BuildContext context) {
    final s = session;
    final w = s.winner;
    final me = s.me;
    final won = w != null && (w == s.myId || (s.teams && me != null && w == me.team));
    final title = won ? 'VICTORY' : 'DEFEAT';
    final who = w == null
        ? ''
        : s.teams
            ? (w == 'A' ? 'האדומים ניצחו' : 'הכחולים ניצחו')
            : '${s.players[w]?.name ?? ''} ניצח';
    final list = s.players.values.toList()..sort((a, b) => b.score(s.mode).compareTo(a.score(s.mode)));
    return Container(
      color: const Color(0xDD000000),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(title, style: teko(80, color: won ? kHudGold : kHudRed)),
          Text(who, style: rubik(20)),
          const SizedBox(height: 12),
          for (final p in list.take(6))
            Text('${p.name}   פגיעות ${p.hits}   חיסולים ${p.kills}   מוות ${p.deaths}', style: rubik(15, color: p.id == s.myId ? kHudGold : kHudWhite, w: FontWeight.w400)),
          const SizedBox(height: 16),
          Row(mainAxisSize: MainAxisSize.min, children: [
            if (s.isHost)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: FilledButton(onPressed: s.start, child: const Text('משחק חוזר')),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: OutlinedButton(
                onPressed: () {
                  if (s.isHost) s.backToLobby();
                  Navigator.of(context).pop();
                },
                child: const Text('חזרה לחדר'),
              ),
            ),
          ]),
        ],
      ),
    );
  }
}


/// Red arc around the crosshair pointing to where the last shot came from.
class _HitDirPainter extends CustomPainter {
  final double rel; // degrees, 0 = straight ahead
  final double strength;
  _HitDirPainter(this.rel, this.strength);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.height * 0.28;
    final a = (rel - 90) * math.pi / 180;
    final p = Paint()
      ..color = kHudRed.withValues(alpha: strength.clamp(0.0, 1.0))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(Rect.fromCircle(center: c, radius: r), a - 0.35, 0.7, false, p);
  }

  @override
  bool shouldRepaint(covariant _HitDirPainter old) => true;
}

/// Heading-up radar: teammates always, enemies briefly after they fire.
class _RadarPainter extends CustomPainter {
  final MatchSession session;
  final dynamic me; // Position?
  final double heading;
  final Map<String, DateTime> pings;
  final String gpsStatus;
  static const range = 60.0; // metres to the edge
  _RadarPainter({required this.session, required this.me, required this.heading, required this.pings, required this.gpsStatus});

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    canvas.drawCircle(c, r, Paint()..color = const Color(0x77000000));
    final ring = Paint()
      ..color = const Color(0x33FFFFFF)
      ..style = PaintingStyle.stroke;
    canvas.drawCircle(c, r, ring..strokeWidth = 1.5);
    canvas.drawCircle(c, r / 2, ring..strokeWidth = 1);
    // view cone
    final cone = Path()
      ..moveTo(c.dx, c.dy)
      ..arcTo(Rect.fromCircle(center: c, radius: r), -math.pi / 2 - 0.55, 1.1, false)
      ..close();
    canvas.drawPath(cone, Paint()..color = const Color(0x22FFFFFF));
    canvas.drawCircle(c, 4, Paint()..color = kHudGold);
    if (me == null) {
      final tp = TextPainter(
        text: TextSpan(text: gpsStatus.isEmpty ? 'GPS…' : gpsStatus, style: rubik(10, color: kHudDim, w: FontWeight.w400)),
        textDirection: TextDirection.rtl,
      )..layout(maxWidth: size.width);
      tp.paint(canvas, Offset(c.dx - tp.width / 2, c.dy + 10));
      return;
    }
    final mine = session.me;
    final now = DateTime.now();
    for (final p in session.players.values) {
      if (p.id == session.myId || !p.hasLoc) continue;
      final mate = session.teams && mine != null && p.team == mine.team;
      final ping = pings[p.id];
      final visible = mate || (ping != null && now.difference(ping).inMilliseconds < 3000);
      if (!visible) continue;
      final d = Geo.distance(me.latitude, me.longitude, p.lat!, p.lng!);
      final b = Geo.angleDiff(Geo.bearing(me.latitude, me.longitude, p.lat!, p.lng!), heading) * math.pi / 180;
      final rr = math.min(d / range, 1.0) * (r - 6);
      final pos = c + Offset(math.sin(b) * rr, -math.cos(b) * rr);
      canvas.drawCircle(pos, 5, Paint()..color = mate ? const Color(0xFF3D8BFF) : kHudRed);
    }
  }

  @override
  bool shouldRepaint(covariant _RadarPainter old) => true;
}


/// Thin PUBG-style health bar.
class _HealthBar extends StatelessWidget {
  final double hp;
  const _HealthBar({required this.hp});

  @override
  Widget build(BuildContext context) {
    final col = hp > 50 ? kHudWhite : (hp > 25 ? kHudGold : kHudRed);
    return Container(
      height: 8,
      decoration: BoxDecoration(color: const Color(0x55000000), border: Border.all(color: const Color(0x55FFFFFF))),
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(widthFactor: (hp / 100).clamp(0.0, 1.0), child: Container(color: col)),
    );
  }
}
