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
import 'painters.dart';
import 'sfx.dart';
import 'weapon_view.dart';
import 'weapons.dart';

/// One detected person in camera-image coordinates.
class Target {
  final Rect body;
  final Rect head;
  final Rect torso;
  final Rect legs;
  List<double>? shirt; // average torso RGB, filled from the camera frame
  Target(this.body, this.head, this.torso, this.legs);

  /// Which part of the player a point falls on, or null if it misses.
  HitZone? zoneAt(Offset p) {
    if (head.contains(p)) return HitZone.head;
    if (torso.contains(p)) return HitZone.body;
    if (legs.contains(p)) return HitZone.legs;
    if (body.contains(p)) return HitZone.arms;
    return null;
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
    final pts = pose.landmarks.values.where((l) => l.likelihood > 0.5).toList();
    if (pts.length < 5) return null;
    var minX = double.infinity, minY = double.infinity, maxX = -double.infinity, maxY = -double.infinity;
    for (final l in pts) {
      minX = math.min(minX, l.x);
      maxX = math.max(maxX, l.x);
      minY = math.min(minY, l.y);
      maxY = math.max(maxY, l.y);
    }
    final w = maxX - minX, h = maxY - minY;
    final body = Rect.fromLTRB(minX - w * 0.15, minY - h * 0.12, maxX + w * 0.15, maxY + h * 0.05);

    final headTypes = [
      PoseLandmarkType.nose, PoseLandmarkType.leftEye, PoseLandmarkType.rightEye,
      PoseLandmarkType.leftEar, PoseLandmarkType.rightEar,
    ];
    final head = headTypes.map((t) => pose.landmarks[t]).whereType<PoseLandmark>().where((l) => l.likelihood > 0.5).toList();
    Rect headRect;
    if (head.isNotEmpty) {
      final cx = head.map((l) => l.x).reduce((a, b) => a + b) / head.length;
      final cy = head.map((l) => l.y).reduce((a, b) => a + b) / head.length;
      final ls = pose.landmarks[PoseLandmarkType.leftShoulder], rs = pose.landmarks[PoseLandmarkType.rightShoulder];
      final shoulderW = (ls != null && rs != null) ? (ls.x - rs.x).abs() : w * 0.4;
      final r = math.max(shoulderW * 0.42, 12.0);
      headRect = Rect.fromCircle(center: Offset(cx, cy - r * 0.15), radius: r);
    } else {
      headRect = Rect.fromLTWH(body.left + body.width * 0.3, body.top, body.width * 0.4, body.height * 0.18);
    }
    Rect span(List<PoseLandmarkType> types, double pad) {
      final ps = types.map((t) => pose.landmarks[t]).whereType<PoseLandmark>().where((l) => l.likelihood > 0.4).toList();
      if (ps.length < 2) return Rect.zero;
      var x0 = ps.first.x, x1 = x0, y0 = ps.first.y, y1 = y0;
      for (final l in ps) {
        x0 = math.min(x0, l.x);
        x1 = math.max(x1, l.x);
        y0 = math.min(y0, l.y);
        y1 = math.max(y1, l.y);
      }
      final pw = (x1 - x0) * pad + 8, ph = (y1 - y0) * pad * 0.3;
      return Rect.fromLTRB(x0 - pw, y0 - ph, x1 + pw, y1 + ph);
    }

    final torso = span([
      PoseLandmarkType.leftShoulder, PoseLandmarkType.rightShoulder,
      PoseLandmarkType.leftHip, PoseLandmarkType.rightHip,
    ], 0.12);
    final legsRaw = span([
      PoseLandmarkType.leftHip, PoseLandmarkType.rightHip,
      PoseLandmarkType.leftKnee, PoseLandmarkType.rightKnee,
      PoseLandmarkType.leftAnkle, PoseLandmarkType.rightAnkle,
    ], 0.25);
    // legs start where the torso ends
    final legs = legsRaw == Rect.zero || torso == Rect.zero
        ? legsRaw
        : Rect.fromLTRB(legsRaw.left, torso.bottom, legsRaw.right, math.max(legsRaw.bottom, torso.bottom + 1));
    return Target(body, headRect, torso, legs);
  }

  /// The person under the crosshair (screen centre = image centre).
  ({Target t, HitZone zone})? _aimed() {
    if (_imgSize.isEmpty) return null;
    final c = Offset(_imgSize.width / 2, _imgSize.height / 2);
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
    _spread = math.min(28, _spread + (_ads ? 4 : 9) * (w.damage >= 50 ? 2 : 1));
    _shakeAmt = math.min(14, _shakeAmt + w.recoilKick * 90);

    final aim = _aimed();
    if (aim != null) {
      final size = aim.t.body.height / _imgSize.height;
      if (w.closeRange && size < 0.35) {
        _say('OUT OF RANGE', kHudDim);
      } else {
        _hits++;
        final head = aim.zone == HitZone.head;
        if (head) _heads++;
        final dmg = w.damageFor(aim.zone);
        if (_s != null) {
          final pick = _pickVictim(aim.t);
          final victim = pick.id;
          if (victim == null) {
            _say(pick.reason ?? '', kHudDim);
          } else {
            _hitMarker(false);
            _say('${aim.zone.label}  $dmg  ${_nameOf(victim)}', head ? kHudRed : kHudWhite);
            _s!.hit(to: victim, zone: aim.zone, damage: dmg, weapon: w.code).then((kill) {
              if (kill && mounted) {
                _hitMarker(true);
                _say('ELIMINATED  ${_nameOf(victim)}', kHudRed);
              }
            }).catchError((_) {});
          }
        } else {
          final kill = dmg >= 100;
          _hitMarker(kill);
          _say('${aim.zone.label}  $dmg', head || kill ? kHudRed : kHudWhite);
        }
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

  void _hitMarker(bool kill) {
    Sfx.instance.play(kill ? 'kill' : 'hit');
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
              if (cam != null)
                CustomPaint(
                  painter: TargetsPainter(
                    people: _targets.map((t) => t.body).toList(),
                    locked: aim?.t.body,
                    imageSize: _imgSize,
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

          IgnorePointer(
            child: ListenableBuilder(
              listenable: _motion,
              builder: (_, __) => CustomPaint(size: size, painter: LevelPainter(_motion.roll)),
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
            Align(alignment: const Alignment(0, 0.22), child: IgnorePointer(child: Text(_banner, style: teko(30, color: _bannerColor)))),

          // ---------- minimal HUD ----------
          Positioned(
            top: 8 + pad.top,
            left: size.width * 0.33,
            right: size.width * 0.33,
            height: 34,
            child: IgnorePointer(
              child: ListenableBuilder(
                listenable: _motion,
                builder: (_, __) => _motion.hasCompass ? CustomPaint(painter: CompassPainter(_motion.heading)) : const SizedBox.shrink(),
              ),
            ),
          ),
          Positioned(
            top: 10 + pad.top,
            right: 16 + pad.right,
            child: IgnorePointer(
              child: _s == null
                  ? Text.rich(
                      TextSpan(children: [
                        TextSpan(text: 'HITS ', style: teko(18, color: kHudDim, w: FontWeight.w500)),
                        TextSpan(text: '$_hits/$_shots  ', style: teko(22)),
                        TextSpan(text: 'HS ', style: teko(18, color: kHudDim, w: FontWeight.w500)),
                        TextSpan(text: '$_heads', style: teko(22, color: kHudRed)),
                      ]),
                      textDirection: TextDirection.ltr,
                    )
                  : _ScoreBoard(session: _s!),
            ),
          ),
          if (_feed.isNotEmpty)
            Positioned(
              top: 50 + pad.top,
              right: 16 + pad.right,
              child: IgnorePointer(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [for (final f in _feed) Text(f.text, style: rubik(14))],
                ),
              ),
            ),
          Positioned(
            top: 8 + pad.top,
            left: 12 + pad.left,
            child: HudButton(size: 38, onTap: () => Navigator.of(context).pop(), child: const Icon(Icons.close, color: kHudWhite, size: 18)),
          ),
          Positioned(left: 18 + pad.left, bottom: 12, child: IgnorePointer(child: HealthPanel(
                hp: _s != null && _s!.mode == GameMode.hp ? (_s!.me?.hp ?? 100) : 100,
                name: _s != null && _s!.mode == GameMode.hits ? '${widget.playerName} · ${_s!.me?.hits ?? 0}/${_s!.target}' : widget.playerName,
              ))),
          Positioned(
            left: 18 + pad.left,
            bottom: 60,
            child: IgnorePointer(
              child: AmmoPanel(weapon: weapon, ammo: _ammo[weapon.id]!, reserve: _reserve[weapon.id]!, reloading: _reloading),
            ),
          ),

          // ---------- controls (right thumb) ----------
          Positioned(
            right: 24 + pad.right,
            bottom: size.height * 0.24,
            child: HudButton(size: 92, ring: const Color(0x88FF3B47), onDown: _startFire, onUp: _stopFire, child: const BulletIcon(size: 38)),
          ),
          Positioned(
            right: 132 + pad.right,
            bottom: size.height * 0.24 + 54,
            child: HudButton(size: 54, active: _ads, onTap: () => _setAds(!_ads), child: Text('ADS', style: teko(20))),
          ),
          Positioned(
            right: 124 + pad.right,
            bottom: size.height * 0.24 - 26,
            child: HudButton(size: 46, active: _reloading, onTap: _reload, child: const Icon(Icons.autorenew, color: kHudWhite, size: 22)),
          ),
          Positioned(
            right: 30 + pad.right,
            bottom: size.height * 0.24 + 112,
            child: HudButton(size: 46, onTap: _nextWeapon, child: const Icon(Icons.swap_horiz, color: kHudWhite, size: 22)),
          ),

          if (_s != null && _s!.mode == GameMode.hp && (_s!.me?.hp ?? 100) < 35 && _s!.me?.alive != false)
            IgnorePointer(
              child: Opacity(
                opacity: 0.35 + 0.25 * math.sin(DateTime.now().millisecondsSinceEpoch / 180),
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(radius: 1.0, colors: [Color(0x00FF0000), Color(0x99B00000)], stops: [0.55, 1]),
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
          if (_s != null)
            Positioned(
              top: 54 + pad.top,
              left: 12 + pad.left,
              child: IgnorePointer(
                child: CustomPaint(
                  size: const Size(112, 112),
                  painter: _RadarPainter(session: _s!, me: _geo?.last, heading: _motion.heading, pings: _pings, gpsStatus: _geo?.status ?? ''),
                ),
              ),
            ),
          if (_hurtT < 1)
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    radius: 1.0,
                    colors: [const Color(0x00FF0000), Color.fromRGBO(200, 0, 0, 0.55 * (1 - _hurtT))],
                    stops: const [0.45, 1],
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
