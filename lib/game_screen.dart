import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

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
import 'fx.dart';
import 'store.dart';
import 'shot_fx.dart';
import 'drones.dart';
import 'settings.dart';
import 'wallet.dart';
import 'ui.dart';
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
  late final int _wep = (widget.session?.weaponIndex ?? widget.startWeapon).clamp(0, weapons.length - 1);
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

  // grenades (free while in beta, planned as a paid extra)
  int _grenades = Store.grenadesPerLife;
  Grenade? _grenade;
  bool _wasAlive = true;

  // laser shots + impacts
  final List<Beam> _beams = [];
  final List<Impact> _impacts = [];
  bool _paused = false;
  bool _showResults = false;
  bool _recorded = false;

  // SOLO: waves of drones
  final _drill = DroneDrill();
  ui.Image? _drone0, _drone1;
  double _clockT = 0;

  // floating damage numbers
  final List<DamageNumber> _dmgNums = [];

  // out of ammo: point the phone at the floor to "pick up" a resupply
  double _scan = 0;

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
    _loadDrone();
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
      Buzz.hurt();
      _hurtAmt = (0.12 + e.dmg / 160).clamp(0.12, 0.45);
      final shooter = s.players[e.from], mine = _geo?.last;
      if (shooter != null && shooter.hasLoc && mine != null) {
        final b = Geo.bearing(mine.latitude, mine.longitude, shooter.lat!, shooter.lng!);
        _hitDir = Geo.angleDiff(b, _motion.heading);
        _hitDirT = 0;
      }
      Sfx.instance.play('hurt', volume: .8);
      HapticFeedback.heavyImpact();
      final how = e.weapon == 'GRENADE' ? 'מרימון של' : 'ע"י';
      if (e.weapon == 'GRENADE') Sfx.instance.play('explosion', volume: .6);
      _say(e.kill ? 'חוסלת $how ${_nameOf(e.from)}' : 'נפגעת $how ${_nameOf(e.from)}', kHudRed);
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

  Future<void> _loadDrone() async {
    Future<ui.Image> load(String a) async {
      final data = await rootBundle.load(a);
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      return (await codec.getNextFrame()).image;
    }

    try {
      _drone0 = await load('assets/fx/drone0.png');
      _drone1 = await load('assets/fx/drone1.png');
    } catch (_) {}
  }

  void _droneShot(Drone d) {
    if (!mounted) return;
    final size = MediaQuery.of(context).size;
    final r = _drill.rectOf(d, size, _motion.heading, _motion.pitch);
    final from = r?.center ?? Offset(d.bearing < 180 ? size.width + 40 : -40, size.height * 0.3);
    _beams.add(Beam(from, Offset(size.width * (0.45 + _rng.nextDouble() * 0.1), size.height * 1.05), color: const Color(0xFFFF2E2E), width: 1.3));
    Sfx.instance.play('pistol', volume: .35);
    final dmg = 6.0 + _drill.wave * 1.5;
    _drill.hp = math.max(0, _drill.hp - dmg);
    _hurtAmt = 0.45;
    _hurtT = 0;
    Buzz.hurt();
    Sfx.instance.play('hurt', volume: .8);
    if (_drill.hp <= 0) {
      _stopFire();
      _showResults = true;
      Wallet.addCoins(_soloCoins);
    }
  }

  int get _soloCoins => (_drill.killed * 5 + _drill.wave * 10 + _heads * 2).clamp(0, 400);

  void _tick(Duration now) {
    final dt = math.min(0.05, (now - _lastTick).inMicroseconds / 1e6);
    _lastTick = now;
    _clockT += dt;
    if (_s == null && !_paused && !_showResults && _drill.hp > 0 && _cam != null) {
      _drill.tick(dt, _motion.heading, _droneShot);
    }
    _spread = math.max(0, _spread - dt * 60);
    _shakeAmt = math.max(0, _shakeAmt - dt * 40);
    _shake = _shakeAmt > 0.1
        ? Offset((_rng.nextDouble() - 0.5) * _shakeAmt, (_rng.nextDouble() - 0.5) * _shakeAmt)
        : Offset.zero;
    if (_hitT < 1) _hitT = math.min(1, _hitT + dt / 0.3);
    if (_hurtT < 1) _hurtT = math.min(1, _hurtT + dt / 0.6);
    if (_hitDirT < 1) _hitDirT = math.min(1, _hitDirT + dt / 1.6);
    _feed.removeWhere((f) => DateTime.now().difference(f.at).inSeconds > 5);
    _dmgNums.removeWhere((d) => d.t >= 1);
    _beams.removeWhere((b) => b.t >= 1);
    _impacts.removeWhere((b) => b.t >= 1);
    // ammo resupply: hold the camera on the floor for 2 s
    if (_outOfAmmo && _motion.pitch < -50) {
      _scan += dt / 2;
      if (_scan >= 1) {
        _scan = 0;
        _reserve[weapon.id] = weapon.reserve;
        Sfx.instance.play('mag_in');
        HapticFeedback.mediumImpact();
        _say('AMMO +${weapon.reserve}', kHudGreen);
        _reload();
      }
    } else {
      _scan = math.max(0, _scan - dt);
    }
    final g = _grenade;
    if (g != null) {
      if (g.phase.index >= GrenadePhase.boom.index && !g.exploded) _explode(g);
      if (g.phase == GrenadePhase.done) _grenade = null;
    }
    if (_s != null && _s!.state == 'ended' && !_recorded) {
      _recorded = true;
      final me = _s!.me;
      if (me != null) {
        final won = _s!.winner == _s!.myId || (_s!.teams && _s!.winner == me.team);
        Standings.record(name: me.name, kills: me.kills, hits: me.hits, won: won);
        Wallet.addCoins(me.kills * 10 + me.hits * 2 + (won ? 60 : 15));
      }
    }
    if (_s != null && _s!.state == 'playing') _recorded = false;
    final alive = _s?.me?.alive ?? true;
    if (alive && !_wasAlive) _grenades = Store.grenadesPerLife;
    _wasAlive = alive;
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
    Buzz.shot(heavy: w.damage >= 50 || w.pellets > 1);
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

    // trace the shot (or each shotgun pellet) and draw a laser for each
    final Map<Target, List<HitZone>> hitsOn = {};
    final center = MediaQuery.of(context).size.center(Offset.zero);
    final Map<Drone, int> droneDmg = {};
    final scr = MediaQuery.of(context).size;
    for (var i = 0; i < w.pellets; i++) {
      final off = rnd(w.pellets > 1 ? (_ads ? w.adsSpread : w.hipSpread) : radius);
      final dr = _s == null ? _drill.at(center + off, scr, _motion.heading, _motion.pitch) : null;
      final a = dr == null ? _aimed(off) : null;
      if (dr != null) droneDmg[dr] = (droneDmg[dr] ?? 0) + w.damage * (w.pellets > 1 ? 1 : 2);
      if (a != null) hitsOn.putIfAbsent(a.t, () => []).add(a.zone);
      if (i < 4) {
        _beams.add(Beam(_wc.muzzle, center + off, color: Settings.laserColor, width: w.pellets > 1 ? 0.6 : (w.damage >= 50 ? 1.6 : 1.0)));
        _impacts.add(Impact(center + off, hit: a != null || dr != null, color: Settings.laserColor));
      }
    }
    if (droneDmg.isNotEmpty) {
      _hits++;
      for (final e in droneDmg.entries) {
        final d = e.key;
        d.hp -= e.value;
        d.hitFlash = 1;
        final r = _drill.rectOf(d, scr, _motion.heading, _motion.pitch);
        final killed = d.hp <= 0;
        _addDmg(e.value, kill: killed, at: (r?.center ?? center) - const Offset(0, 30));
        if (killed && d.alive) {
          d.deadT = 0;
          _drill.killed++;
          Sfx.instance.play('explosion', volume: .55);
          Buzz.shot(heavy: true);
        }
        _hitMarker(killed);
      }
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
          _addDmg(dmg, head: head);
          _say(zone.label, head ? kHudRed : kHudWhite);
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
        _addDmg(dmg, head: head, kill: kill);
        _say(kill ? 'ELIMINATED' : zone.label, head || kill ? kHudRed : kHudWhite);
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
    final ms = w.reloadMs;
    if (w.id != 'shotgun') _wc.startReload(ms);
    final id = w.id;
    void at(double f, String snd, {double vol = 1, bool buzz = false}) {
      Future.delayed(Duration(milliseconds: (ms * f).round()), () {
        if (!mounted || !_reloading || weapon.id != id) return;
        Sfx.instance.play(snd, volume: vol);
        if (buzz) HapticFeedback.lightImpact();
      });
    }

    Sfx.instance.play('reload', volume: .25); // cloth / handling
    if (w.id == 'shotgun') {
      final shells = math.max(1, math.min(4, math.min(w.mag - _ammo[w.id]!, _reserve[w.id]!)));
      _wc.startReload(ms, cycles: shells);
      for (var i = 0; i < shells; i++) {
        at(0.14 + (i + 0.52) * 0.7 / shells, 'mag_in', vol: .8, buzz: true);
      }
      at(0.87, 'rack', buzz: true);
    } else if (w.boltAction) {
      at(0.08, 'bolt', vol: .7);
      at(0.2, 'mag_out');
      at(0.6, 'mag_in', buzz: true);
      at(0.81, 'bolt', buzz: true);
    } else {
      at(0.2, 'mag_out');
      at(0.6, 'mag_in', buzz: true);
      if (w.id == 'pistol') {
        at(0.81, 'mag_out', vol: .6); // slide release
      } else {
        at(0.81, 'rack', buzz: true);
      }
    }
    Future.delayed(Duration(milliseconds: ms), () {
      if (!mounted) return;
      final need = w.mag - _ammo[w.id]!;
      final take = math.min(need, _reserve[w.id]!);
      _ammo[w.id] = _ammo[w.id]! + take;
      _reserve[w.id] = _reserve[w.id]! - take;
      _reloading = false;
      _wc.setReloading(false);
    });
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

  double get _healthFrac {
    final s = _s, me = s?.me;
    if (s == null) return (_drill.hp / 100).clamp(0.0, 1.0);
    if (me == null) return 1;
    if (s.mode == GameMode.hp) return (me.hp / 100).clamp(0.0, 1.0);
    return (1 - me.hitsTaken / math.max(1, s.target)).clamp(0.0, 1.0);
  }

  String get _healthLabel {
    final s = _s, me = s?.me;
    if (s == null) return '${_drill.hp.round()}';
    if (me == null) return '100';
    if (s.mode == GameMode.hp) return '${me.hp.round()}';
    return '${math.max(0, s.target - me.hitsTaken)}';
  }

  String get _clock {
    final ms = DateTime.now().difference(_openedAt).inMilliseconds - (_s != null ? 3200 : 0);
    final sec = math.max(0, ms ~/ 1000);
    return '${(sec ~/ 60).toString().padLeft(2, '0')}:${(sec % 60).toString().padLeft(2, '0')}';
  }

  bool get _outOfAmmo => (_ammo[weapon.id] ?? 0) == 0 && (_reserve[weapon.id] ?? 0) == 0;

  void _addDmg(int v, {bool head = false, bool kill = false, Offset? at}) {
    final sz = MediaQuery.of(context).size;
    final c = at ?? sz.center(Offset((_rng.nextDouble() - 0.5) * 50, -30 - _rng.nextDouble() * 20));
    _dmgNums.add(DamageNumber(c, v, head: head, kill: kill));
    if (_dmgNums.length > 8) _dmgNums.removeAt(0);
  }

  // ---------------- grenades ----------------

  bool get _canAct => _s == null || (_s!.state == 'playing' && _s!.me?.alive != false && !_countingDown);

  void _throwGrenade() {
    if (!Store.grenadesUnlocked || _grenade != null || _grenades <= 0 || !_canAct) return;
    _grenades--;
    _setAds(false);
    // aiming higher throws further; landing point is on the ground ~1.4 m below the phone
    final dist = (10 + _motion.pitch * 0.4).clamp(3.0, 22.0).toDouble();
    final elev = -math.atan(1.4 / dist) * 180 / math.pi;
    _grenade = Grenade(bearing: _motion.heading, elev: elev, dist: dist, seed: _rng.nextInt(1 << 30));
    Sfx.instance.play('pin');
    HapticFeedback.selectionClick();
    Future.delayed(const Duration(milliseconds: Grenade.pinMs), () {
      if (mounted) Sfx.instance.play('throw', volume: .8);
    });
  }

  void _explode(Grenade g) {
    g.exploded = true;
    Sfx.instance.play('explosion');
    HapticFeedback.heavyImpact();
    Future.delayed(const Duration(milliseconds: 120), HapticFeedback.heavyImpact);
    final near = (10 / g.dist).clamp(0.4, 1.5);
    _shakeAmt = math.min(40, 18 + 20 * near);
    final sz = MediaQuery.of(context).size;
    final land = worldToScreen(sz, g.bearing, g.elev, _motion.heading, _motion.pitch);
    const radiusM = 9.0;

    if (_s != null) {
      final s = _s!, mine = _geo?.last, me = s.me;
      final victims = <String, int>{};
      if (mine != null) {
        final (lat, lng) = Geo.destination(mine.latitude, mine.longitude, g.bearing, g.dist);
        final now = DateTime.now().millisecondsSinceEpoch;
        for (final p in s.players.values) {
          if (p.id == s.myId || !p.alive || !p.hasLoc || (now - p.locTs).abs() > 10000) continue;
          if (s.teams && me != null && p.team == me.team) continue;
          final d = Geo.distance(lat, lng, p.lat!, p.lng!);
          final reach = radiusM + math.min(6.0, (p.acc ?? 8) * 0.5);
          if (d <= reach) victims[p.id] = (100 * math.pow(1 - d / (reach + 0.01), 0.7)).round().clamp(15, 100);
        }
      }
      // someone in view near the blast also counts, even without GPS
      if (victims.isEmpty) {
        final t = _targetNear(land, sz.width * 0.22);
        if (t != null) {
          final pick = _pickVictim(t);
          if (pick.id != null) victims[pick.id!] = 60;
        }
      }
      if (victims.isEmpty) {
        _say('אף אחד לא נפגע', kHudDim);
        return;
      }
      for (final e in victims.entries) {
        _hitMarker(false);
        _addDmg(e.value, at: land - const Offset(0, 40));
        s.hit(to: e.key, zone: HitZone.body, damage: e.value, weapon: 'GRENADE').then((kill) {
          if (kill && mounted) {
            _hitMarker(true);
            _say('ELIMINATED  ${_nameOf(e.key)}', kHudRed);
          }
        }).catchError((_) {});
      }
    } else {
      final t = _targetNear(land, sz.width * 0.22);
      if (t != null) {
        _hitMarker(true);
        _addDmg(100, kill: true, at: land - const Offset(0, 40));
        _say('ELIMINATED', kHudRed);
      }
    }
  }

  /// A detected person whose body is within [r] screen px of [p].
  Target? _targetNear(Offset p, double r) {
    if (_imgSize.isEmpty) return null;
    final sz = MediaQuery.of(context).size;
    final scale = math.max(sz.width / _imgSize.width, sz.height / _imgSize.height);
    Offset toScreen(Offset q) => (q - Offset(_imgSize.width / 2, _imgSize.height / 2)) * scale + sz.center(Offset.zero);
    Target? best;
    var bestD = double.infinity;
    for (final t in _targets) {
      final b = Rect.fromPoints(toScreen(t.body.topLeft), toScreen(t.body.bottomRight));
      final dx = math.max(0.0, math.max(b.left - p.dx, p.dx - b.right));
      final dy = math.max(0.0, math.max(b.top - p.dy, p.dy - b.bottom));
      final d = math.sqrt(dx * dx + dy * dy);
      if (d <= r && d < bestD) {
        bestD = d;
        best = t;
      }
    }
    return best;
  }

  void _say(String s, Color c) {
    _bannerTimer?.cancel();
    _banner = s;
    _bannerColor = c;
    _bannerTimer = Timer(const Duration(milliseconds: 1100), () => _banner = '');
  }

  Color _bannerColor = kHudWhite;

  // ---------------- UI ----------------

  void _exitGame() {
    if (_s == null && _shots > 0 && !_showResults) {
      setState(() => _showResults = true);
      Wallet.addCoins(_soloCoins);
      return;
    }
    Navigator.of(context).pop();
  }

  Widget _pauseMenu() {
    return Container(
      color: const Color(0x99000000),
      alignment: Alignment.center,
      child: Container(
        width: 420,
        padding: const EdgeInsets.fromLTRB(28, 26, 28, 24),
        decoration: BoxDecoration(
          color: const Color(0xFF16263A),
          border: const Border(top: BorderSide(color: kHudGreen, width: 3)),
          boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 30)],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(_s == null ? 'END THE DRILL?' : 'LEAVE THE MATCH?', style: teko(34).copyWith(fontStyle: FontStyle.italic)),
          const SizedBox(height: 4),
          Text(_s == null ? 'תראו איך הלך לכם' : 'אפשר לחזור עם אותו קוד', style: rubik(13, color: kHudDim, w: FontWeight.w400)),
          const SizedBox(height: 22),
          Row(children: [
            Expanded(child: SlantButton(label: 'STAY', color: const Color(0xFF1E9B4B), onTap: () => setState(() => _paused = false))),
            const SizedBox(width: 12),
            Expanded(child: SlantButton(label: 'LEAVE', color: const Color(0xFF223449), textColor: const Color(0xFFFF8A80), onTap: _exitGame)),
          ]),
        ]),
      ),
    );
  }

  Widget _resultsScreen() {
    final acc = _shots == 0 ? 0 : (_hits * 100 / _shots).round();
    final secs = DateTime.now().difference(_openedAt).inSeconds;
    return Container(
      decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xFF0E2A5C), Color(0xFF173B7A)], begin: Alignment.topLeft, end: Alignment.bottomRight)),
      padding: const EdgeInsets.fromLTRB(40, 30, 40, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('DRILL DONE', style: teko(46).copyWith(fontStyle: FontStyle.italic)),
        const SizedBox(height: 10),
        Expanded(
          child: Row(children: [
            Expanded(
              flex: 3,
              child: Container(
                decoration: BoxDecoration(color: const Color(0x33000000), border: Border.all(color: const Color(0x33FFFFFF))),
                child: Image.asset(weapon.thumb, fit: BoxFit.contain),
              ),
            ),
            const SizedBox(width: 28),
            Expanded(
              flex: 2,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                _stat(Icons.gps_fixed, '$_hits', 'פגיעות'),
                _stat(Icons.percent, '$acc%', 'דיוק'),
                _stat(Icons.whatshot, '$_heads', 'פגיעות ראש'),
                _stat(Icons.timer_outlined, '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}', 'זמן'),
                _stat(Icons.flight, '${_drill.killed}', 'רחפנים הופלו · גל ${_drill.wave}'),
                _stat(Icons.toll, '+$_soloCoins', 'מטבעות'),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 14),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          SizedBox(width: 200, child: SlantButton(label: 'CONTINUE', color: const Color(0xFF1E9B4B), onTap: () => Navigator.of(context).pop())),
        ]),
      ]),
    );
  }

  Widget _stat(IconData i, String v, String l) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(textDirection: TextDirection.ltr, children: [
          Icon(i, color: kHudDim, size: 18),
          const SizedBox(width: 10),
          Text(v, style: teko(30).copyWith(fontStyle: FontStyle.italic, height: 1)),
          const SizedBox(width: 10),
          Text(l, style: rubik(12, color: kHudDim, w: FontWeight.w400)),
        ]),
      );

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

          if (_s == null)
            IgnorePointer(child: CustomPaint(size: size, painter: DronePainter(_drill, _motion.heading, _motion.pitch, _drone0, _drone1, _clockT))),
          if (_s == null && _drill.waveBanner > 0)
            Align(
              alignment: const Alignment(0, -0.45),
              child: IgnorePointer(
                child: Opacity(
                  opacity: (_drill.waveBanner / 0.4).clamp(0.0, 1.0),
                  child: Text('WAVE ${_drill.wave}', style: teko(54).copyWith(fontStyle: FontStyle.italic, shadows: const [Shadow(color: Color(0xAA000000), blurRadius: 8)])),
                ),
              ),
            ),
          if (!sniperScope) IgnorePointer(child: WeaponView(weapon: weapon, controller: _wc, motion: _motion)),
          if (sniperScope) const IgnorePointer(child: _SniperScope()),
          IgnorePointer(child: CustomPaint(size: size, painter: ShotPainter(_beams, _impacts))),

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
          if (_grenade != null)
            IgnorePointer(child: CustomPaint(size: size, painter: GrenadePainter(_grenade!, _motion.heading, _motion.pitch))),
          IgnorePointer(child: DamageNumbers(items: _dmgNums)),
          if (_banner.isNotEmpty)
            Align(alignment: const Alignment(0, 0.2), child: IgnorePointer(child: Text(_banner, style: teko(28, color: _bannerColor)))),

          // ---------- HUD: as little as possible ----------
          // top left: pause + clock
          Positioned(
            top: 10 + pad.top,
            left: 14 + pad.left,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              GestureDetector(
                onTap: () => setState(() {
                  _paused = true;
                  _stopFire();
                }),
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xCCFFFFFF), width: 1.6)),
                  child: const Icon(Icons.pause, color: kHudWhite, size: 18),
                ),
              ),
              const SizedBox(width: 10),
              IgnorePointer(child: Text(_clock, style: teko(20).copyWith(fontStyle: FontStyle.italic, shadows: const [Shadow(color: Color(0x99000000), blurRadius: 4)]))),
            ]),
          ),
          // top centre: score pill / mode
          Positioned(
            top: 10 + pad.top,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: Column(children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(10, 2, 12, 2),
                  decoration: BoxDecoration(
                    color: const Color(0xCC1C2733),
                    borderRadius: BorderRadius.circular(3),
                    border: const Border(left: BorderSide(color: kHudGreen, width: 3)),
                  ),
                  child: _s == null
                      ? Text('WAVE ${_drill.wave}   ·   ${_drill.killed} DOWN', textDirection: TextDirection.ltr, style: teko(16).copyWith(fontStyle: FontStyle.italic))
                      : _ScoreBoard(session: _s!),
                ),
                for (final f in _feed.take(2))
                  Padding(padding: const EdgeInsets.only(top: 3), child: Text(f.text, style: rubik(11, color: kHudWhite).copyWith(shadows: const [Shadow(color: Color(0xAA000000), blurRadius: 3)]))),
              ]),
            ),
          ),
          // left edge: health
          Positioned(
            left: 16 + pad.left,
            top: size.height * 0.14,
            child: IgnorePointer(
              child: VBar(
                value: _healthFrac,
                label: _healthLabel,
                color: _healthFrac < 0.3 ? kHudRed : kHudWhite,
                height: size.height * 0.32,
              ),
            ),
          ),
          // right edge: ammo cells
          Positioned(
            right: 16 + pad.right,
            top: size.height * 0.14,
            child: IgnorePointer(
              child: VBar(
                value: _ammo[weapon.id]! / weapon.mag,
                label: '${_ammo[weapon.id]}',
                sub: '/${weapon.mag}',
                color: _ammo[weapon.id]! <= weapon.mag ~/ 4 ? kHudRed : kHudWhite,
                alignRight: true,
                segments: math.min(weapon.mag, 20),
                height: size.height * 0.32,
              ),
            ),
          ),
          // bottom right: FIRE (+ reload above it when the magazine isn't full)
          Positioned(
            right: 34 + pad.right,
            bottom: size.height * 0.1,
            child: HudButton(size: 78, ring: const Color(0xDDFFFFFF), onDown: _startFire, onUp: _stopFire, child: Text('FIRE', style: teko(17).copyWith(fontStyle: FontStyle.italic))),
          ),
          if (!_reloading && _ammo[weapon.id]! < weapon.mag && _reserve[weapon.id]! > 0)
            Positioned(
              right: 50 + pad.right,
              bottom: size.height * 0.1 + 96,
              child: HudButton(size: 46, ring: const Color(0xDDFFFFFF), onTap: _reload, child: const Icon(Icons.refresh, color: kHudWhite, size: 22)),
            ),
          // bottom left: AIM
          Positioned(
            left: 34 + pad.left,
            bottom: size.height * 0.1,
            child: HudButton(size: 66, ring: const Color(0xDDFFFFFF), active: _ads, onTap: () => _setAds(!_ads), child: Text('AIM', style: teko(16).copyWith(fontStyle: FontStyle.italic))),
          ),
          if (Store.grenadesUnlocked && (_s?.grenades ?? false))
            Positioned(
              left: 40 + pad.left,
              bottom: size.height * 0.1 + 84,
              child: Stack(clipBehavior: Clip.none, children: [
                Opacity(
                  opacity: _grenades > 0 && _grenade == null ? 1 : 0.4,
                  child: HudButton(size: 50, ring: const Color(0xDDFFFFFF), onTap: _throwGrenade, child: CustomPaint(size: const Size(22, 26), painter: _GrenadeIcon())),
                ),
                Positioned(
                  right: -4,
                  top: -4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    decoration: BoxDecoration(color: kHudGold, borderRadius: BorderRadius.circular(8)),
                    child: Text('$_grenades', style: teko(13, color: Colors.black)),
                  ),
                ),
              ]),
            ),
          // centre prompts
          if (_outOfAmmo)
            Align(
              alignment: const Alignment(0, -0.35),
              child: IgnorePointer(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Row(mainAxisSize: MainAxisSize.min, textDirection: TextDirection.ltr, children: [
                    CustomPaint(size: const Size(22, 22), painter: RingProgress(_scan, kHudGreen)),
                    const SizedBox(width: 8),
                    Text('SCAN THE FLOOR FOR AMMO', style: teko(20, color: kHudWhite).copyWith(fontStyle: FontStyle.italic)),
                  ]),
                  Text('כוונו את הטלפון לרצפה', style: rubik(12, color: kHudWhite)),
                ]),
              ),
            )
          else if (!_reloading && _ammo[weapon.id]! <= weapon.mag ~/ 4)
            Align(
              alignment: const Alignment(-0.12, 0.12),
              child: IgnorePointer(
                child: Opacity(
                  opacity: 0.55 + 0.45 * math.sin(DateTime.now().millisecondsSinceEpoch / 140).abs(),
                  child: Text('LOW CHARGE', style: teko(16, color: kHudRed).copyWith(fontStyle: FontStyle.italic)),
                ),
              ),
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
          if (_paused && !_showResults) _pauseMenu(),
          if (_showResults) _resultsScreen(),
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
          TextSpan(text: '${sum('A')}', style: teko(20, color: kHudRed)),
          TextSpan(text: ' : ', style: teko(18, color: kHudDim)),
          TextSpan(text: '${sum('B')}', style: teko(20, color: const Color(0xFF3D8BFF))),
          TextSpan(text: '  / ${s.target}', style: teko(14, color: kHudDim, w: FontWeight.w500)),
        ]),
        textDirection: TextDirection.ltr,
      );
    }
    final list = s.players.values.toList()..sort((a, b) => b.score(s.mode).compareTo(a.score(s.mode)));
    final rank = list.indexWhere((p) => p.id == s.myId) + 1;
    final mine = s.me?.score(s.mode) ?? 0;
    final lead = list.isEmpty ? null : list.first;
    return Text.rich(
      TextSpan(children: [
        TextSpan(text: '#$rank ', style: teko(18, color: kHudGold).copyWith(fontStyle: FontStyle.italic)),
        TextSpan(text: '$mine/${s.target}', style: teko(18).copyWith(fontStyle: FontStyle.italic)),
        if (lead != null && lead.id != s.myId) TextSpan(text: '   ${lead.name} ${lead.score(s.mode)}', style: teko(14, color: kHudDim, w: FontWeight.w500)),
      ]),
      textDirection: TextDirection.ltr,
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


class _GrenadeIcon extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final body = Rect.fromLTWH(w * 0.12, h * 0.28, w * 0.76, h * 0.7);
    canvas.drawOval(body, Paint()..color = const Color(0xFFE8E8E0));
    final line = Paint()
      ..color = const Color(0x66000000)
      ..strokeWidth = 1.2;
    canvas.drawLine(Offset(body.left + 2, body.center.dy), Offset(body.right - 2, body.center.dy), line);
    canvas.drawLine(Offset(body.center.dx, body.top + 2), Offset(body.center.dx, body.bottom - 2), line);
    canvas.drawRect(Rect.fromLTWH(w * 0.34, h * 0.12, w * 0.32, h * 0.18), Paint()..color = const Color(0xFFE8E8E0));
    canvas.drawLine(Offset(w * 0.62, h * 0.16), Offset(w * 0.95, h * 0.55),
        Paint()
          ..color = const Color(0xFFE8E8E0)
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round);
    canvas.drawCircle(Offset(w * 0.2, h * 0.14), w * 0.12,
        Paint()
          ..color = const Color(0xFFE8E8E0)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
