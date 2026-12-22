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
import 'motion.dart';
import 'painters.dart';
import 'sfx.dart';
import 'weapon_view.dart';
import 'weapons.dart';

/// One detected person in camera-image coordinates.
class Target {
  final Rect body;
  final Rect head;
  Target(this.body, this.head);
}

class GameScreen extends StatefulWidget {
  final String playerName;
  final int shirt;
  const GameScreen({super.key, required this.playerName, required this.shirt});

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
  int _wep = 0;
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
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    _autoTimer?.cancel();
    _bannerTimer?.cancel();
    _motion.dispose();
    _stopCamera();
    _detector.close();
    WakelockPlus.disable();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      _stopCamera();
    } else if (state == AppLifecycleState.resumed && _cam == null) {
      _startCamera();
    }
  }

  void _tick(Duration now) {
    final dt = math.min(0.05, (now - _lastTick).inMicroseconds / 1e6);
    _lastTick = now;
    _spread = math.max(0, _spread - dt * 60);
    _shakeAmt = math.max(0, _shakeAmt - dt * 40);
    _shake = _shakeAmt > 0.1
        ? Offset((_rng.nextDouble() - 0.5) * _shakeAmt, (_rng.nextDouble() - 0.5) * _shakeAmt)
        : Offset.zero;
    if (_hitT < 1) _hitT = math.min(1, _hitT + dt / 0.3);
    if (mounted) setState(() {});
  }

  Future<void> _startCamera() async {
    try {
      final cams = await availableCameras();
      final back = cams.firstWhere((c) => c.lensDirection == CameraLensDirection.back, orElse: () => cams.first);
      final ctrl = CameraController(
        back,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: Platform.isAndroid ? ImageFormatGroup.nv21 : ImageFormatGroup.bgra8888,
      );
      await ctrl.initialize();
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
      setState(() => _error = e.code == 'CameraAccessDenied'
          ? 'אין הרשאה למצלמה. הגדרות ← אפליקציות ← זירת לייזר ← הרשאות ← מצלמה.'
          : 'שגיאת מצלמה: ${e.description ?? e.code}');
    } catch (e) {
      setState(() => _error = 'שגיאת מצלמה: $e');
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
        if (t != null) targets.add(t);
      }
      _targets = targets;
      _imgSize = upright;
    } catch (_) {
      // a dropped frame is fine
    } finally {
      _busy = false;
    }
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
    return Target(body, headRect);
  }

  /// The person under the crosshair (screen centre = image centre).
  ({Target t, bool head})? _aimed() {
    if (_imgSize.isEmpty) return null;
    final c = Offset(_imgSize.width / 2, _imgSize.height / 2);
    Target? best;
    for (final t in _targets) {
      if (t.head.contains(c)) return (t: t, head: true);
      if (t.body.contains(c) && (best == null || t.body.width * t.body.height < best.body.width * best.body.height)) best = t;
    }
    return best == null ? null : (t: best, head: false);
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
    _spread = math.min(28, _spread + (_ads ? 4 : 9) * (w.damage >= 50 ? 2 : 1));
    _shakeAmt = math.min(14, _shakeAmt + w.recoilKick * 90);

    final aim = _aimed();
    if (aim != null) {
      final size = aim.t.body.height / _imgSize.height;
      if (w.closeRange && size < 0.35) {
        _say('OUT OF RANGE', kHudDim);
      } else {
        _hits++;
        if (aim.head) _heads++;
        final dmg = w.damage * (aim.head ? 2 : 1);
        final kill = dmg >= 100;
        _hitMarker(kill);
        if (aim.head) {
          _say('HEADSHOT  $dmg', kHudRed);
        } else if (kill) {
          _say('ELIMINATED', kHudRed);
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
    _wc.setReloading(true, w.reloadMs);
    Sfx.instance.play('reload');
    Future.delayed(Duration(milliseconds: w.reloadMs), () {
      if (!mounted) return;
      final need = w.mag - _ammo[w.id]!;
      final take = math.min(need, _reserve[w.id]!);
      _ammo[w.id] = _ammo[w.id]! + take;
      _reserve[w.id] = _reserve[w.id]! - take;
      _reloading = false;
      _wc.setReloading(false, w.reloadMs);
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

  @override
  Widget build(BuildContext context) {
    final cam = _cam;
    final aim = _aimed();
    final size = MediaQuery.of(context).size;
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

          // cinematic vignette
          const IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  radius: 1.1,
                  colors: [Color(0x00000000), Color(0x00000000), Color(0x88000000)],
                  stops: [0, 0.6, 1],
                ),
              ),
            ),
          ),

          // weapon
          if (!sniperScope)
            IgnorePointer(child: WeaponView(weapon: weapon, controller: _wc, motion: _motion)),
          if (sniperScope) const IgnorePointer(child: _SniperScope()),

          // level line + crosshair
          IgnorePointer(
            child: ListenableBuilder(
              listenable: _motion,
              builder: (_, __) => CustomPaint(size: size, painter: LevelPainter(_motion.roll)),
            ),
          ),
          if (!sniperScope)
            Center(
              child: CustomPaint(
                size: const Size(120, 120),
                painter: CrosshairPainter(spread: _spread, locked: aim != null, ads: _ads),
              ),
            ),
          if (_hitT < 1)
            Center(child: CustomPaint(size: const Size(60, 60), painter: HitMarkerPainter(_hitKill ? kHudRed : kHudWhite, _hitT))),
          if (_banner.isNotEmpty)
            Align(alignment: const Alignment(0, 0.28), child: Text(_banner, style: teko(34, color: _bannerColor))),

          // ---------- HUD ----------
          // compass
          Positioned(
            top: 10,
            left: size.width * 0.3,
            right: size.width * 0.3,
            height: 40,
            child: IgnorePointer(
              child: ListenableBuilder(
                listenable: _motion,
                builder: (_, __) => _motion.hasCompass
                    ? CustomPaint(painter: CompassPainter(_motion.heading))
                    : const SizedBox.shrink(),
              ),
            ),
          ),
          // training score
          Positioned(
            top: 12,
            right: 20,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(color: const Color(0x66000000), borderRadius: BorderRadius.circular(6)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                textDirection: TextDirection.ltr,
                children: [
                  Text('HITS ', style: teko(20, color: kHudDim, w: FontWeight.w500)),
                  Text('$_hits/$_shots', style: teko(24)),
                  Text('   HS ', style: teko(20, color: kHudDim, w: FontWeight.w500)),
                  Text('$_heads', style: teko(24, color: kHudRed)),
                ],
              ),
            ),
          ),
          // exit
          Positioned(
            top: 12,
            left: 20,
            child: HudButton(
              size: 44,
              onTap: () => Navigator.of(context).pop(),
              child: const Icon(Icons.close, color: kHudWhite, size: 22),
            ),
          ),
          // health
          Positioned(left: 24, bottom: 18, child: IgnorePointer(child: HealthPanel(hp: 100, name: widget.playerName))),
          // ammo
          Positioned(
            right: 26,
            top: size.height * 0.2,
            child: IgnorePointer(
              child: AmmoPanel(
                weapon: weapon,
                ammo: _ammo[weapon.id]!,
                reserve: _reserve[weapon.id]!,
                reloading: _reloading,
              ),
            ),
          ),

          // ---------- controls ----------
          Positioned(
            right: 30,
            bottom: size.height * 0.2,
            child: HudButton(
              size: 104,
              ring: const Color(0xAAFF3B47),
              onDown: _startFire,
              onUp: _stopFire,
              child: const BulletIcon(size: 46),
            ),
          ),
          Positioned(
            left: 30,
            bottom: size.height * 0.3,
            child: HudButton(
              size: 84,
              ring: const Color(0xAAFF3B47),
              onDown: _startFire,
              onUp: _stopFire,
              child: const BulletIcon(size: 36),
            ),
          ),
          Positioned(
            right: 150,
            bottom: size.height * 0.12,
            child: HudButton(
              size: 64,
              active: _ads,
              onTap: () => _setAds(!_ads),
              child: Text('ADS', style: teko(24)),
            ),
          ),
          Positioned(
            right: 150,
            bottom: size.height * 0.12 + 78,
            child: HudButton(
              size: 58,
              active: _reloading,
              onTap: _reload,
              child: const Icon(Icons.autorenew, color: kHudWhite, size: 26),
            ),
          ),

          // weapon selector
          Positioned(
            bottom: 12,
            left: 0,
            right: 0,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              textDirection: TextDirection.ltr,
              children: [
                for (var i = 0; i < weapons.length; i++)
                  GestureDetector(
                    onTap: () => _setWeapon(i),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      width: 96,
                      height: 52,
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      padding: const EdgeInsets.fromLTRB(6, 4, 6, 2),
                      decoration: BoxDecoration(
                        color: i == _wep ? const Color(0x55FFFFFF) : const Color(0x55000000),
                        border: Border(
                          bottom: BorderSide(color: i == _wep ? kHudGold : const Color(0x33FFFFFF), width: 3),
                        ),
                      ),
                      child: Column(
                        children: [
                          Expanded(
                            child: Transform.flip(
                              flipX: false,
                              child: Image.asset(weapons[i].sprite, fit: BoxFit.contain, filterQuality: FilterQuality.medium),
                            ),
                          ),
                          Text(weapons[i].code, style: teko(16, color: i == _wep ? kHudGold : kHudDim)),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),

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
                    FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('חזרה')),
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
