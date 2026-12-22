import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'main.dart';
import 'painters.dart';
import 'sfx.dart';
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

class _GameScreenState extends State<GameScreen> with WidgetsBindingObserver {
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

  // weapon state
  int _wep = 0;
  late final Map<String, int> _ammo = {for (final w in weapons) w.id: w.mag};
  bool _reloading = false;
  bool _firing = false;
  bool _zoomed = false;
  DateTime _lastShot = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _autoTimer;

  // feedback
  bool _recoil = false;
  bool _muzzle = false;
  int _hitMarkKey = 0;
  bool _hitMarkOn = false;
  bool _hitMarkKill = false;
  String _status = '';
  Timer? _statusTimer;

  // training stats
  int _shots = 0, _hits = 0, _heads = 0;

  Weapon get weapon => weapons[_wep];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WakelockPlus.enable();
    Sfx.instance.init();
    _startCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _autoTimer?.cancel();
    _statusTimer?.cancel();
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

  Future<void> _startCamera() async {
    try {
      final cams = await availableCameras();
      final back = cams.firstWhere((c) => c.lensDirection == CameraLensDirection.back, orElse: () => cams.first);
      final ctrl = CameraController(
        back,
        ResolutionPreset.medium,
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
      if (mounted) {
        setState(() {
          _targets = targets;
          _imgSize = upright;
        });
      }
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
    // landmarks sit inside the silhouette, so pad the box outward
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

  /// The person under the crosshair. The crosshair is the screen centre, and
  /// the preview is a centred "cover" crop, so it is also the image centre.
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
      _autoTimer = Timer.periodic(const Duration(milliseconds: 25), (_) {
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
    _kick();

    final aim = _aimed();
    if (aim != null) {
      final size = aim.t.body.height / _imgSize.height;
      if (w.closeRange && size < 0.35) {
        _say('רחוק מדי לשוטגן');
      } else {
        _hits++;
        if (aim.head) _heads++;
        final dmg = w.damage * (aim.head ? 2 : 1);
        final kill = dmg >= 100;
        _hitMarker(kill);
        _say(aim.head ? 'ראש! 💥 $dmg' : 'פגיעה $dmg');
      }
    }
    if (_ammo[w.id] == 0) {
      Future.delayed(const Duration(milliseconds: 250), _reload);
    }
    setState(() {});
  }

  void _kick() {
    setState(() {
      _recoil = true;
      _muzzle = true;
    });
    Future.delayed(const Duration(milliseconds: 60), () {
      if (mounted) setState(() => _muzzle = false);
    });
    Future.delayed(const Duration(milliseconds: 80), () {
      if (mounted) setState(() => _recoil = false);
    });
  }

  void _reload() {
    final w = weapon;
    if (_reloading || _ammo[w.id] == w.mag) return;
    _setZoom(false);
    setState(() => _reloading = true);
    Sfx.instance.play('reload');
    _say('טוען…');
    Future.delayed(Duration(milliseconds: w.reloadMs), () {
      if (!mounted) return;
      setState(() {
        _ammo[w.id] = w.mag;
        _reloading = false;
      });
    });
  }

  void _setWeapon(int i) {
    if (_reloading || i == _wep) return;
    _stopFire();
    _setZoom(false);
    HapticFeedback.selectionClick();
    setState(() => _wep = i);
  }

  Future<void> _setZoom(bool on) async {
    final z = on && weapon.scope;
    if (z == _zoomed) return;
    setState(() => _zoomed = z);
    try {
      await _cam?.setZoomLevel(z ? math.min(_maxZoom, 3.0) : 1.0);
    } catch (_) {}
  }

  void _hitMarker(bool kill) {
    Sfx.instance.play(kill ? 'kill' : 'hit');
    if (kill) HapticFeedback.heavyImpact();
    setState(() {
      _hitMarkKey++;
      _hitMarkOn = true;
      _hitMarkKill = kill;
    });
    final k = _hitMarkKey;
    Future.delayed(const Duration(milliseconds: 280), () {
      if (mounted && k == _hitMarkKey) setState(() => _hitMarkOn = false);
    });
  }

  void _say(String s) {
    _statusTimer?.cancel();
    setState(() => _status = s);
    _statusTimer = Timer(const Duration(milliseconds: 1100), () {
      if (mounted) setState(() => _status = '');
    });
  }

  // ---------------- UI ----------------

  @override
  Widget build(BuildContext context) {
    final cam = _cam;
    final aim = _aimed();
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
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
            CustomPaint(painter: TargetsPainter(
              people: _targets.map((t) => t.body).toList(),
              locked: aim?.t.body,
              imageSize: _imgSize,
            )),
          if (_zoomed) const _ScopeOverlay(),

          // crosshair
          Center(
            child: AnimatedScale(
              scale: _recoil ? 1.35 : 1,
              duration: const Duration(milliseconds: 60),
              child: CustomPaint(size: const Size(64, 64), painter: CrosshairPainter(aim != null)),
            ),
          ),
          if (_hitMarkOn)
            Center(child: CustomPaint(size: const Size(54, 54), painter: HitMarkerPainter(_hitMarkKill ? AppColors.hot : Colors.white))),

          // gun
          Positioned(
            right: 24,
            bottom: 0,
            width: math.min(MediaQuery.of(context).size.width * 0.38, 320),
            child: AnimatedSlide(
              offset: _reloading ? const Offset(0, 0.55) : (_recoil ? const Offset(0.03, 0.07) : Offset.zero),
              duration: Duration(milliseconds: _reloading ? 250 : 60),
              child: AnimatedRotation(
                turns: _reloading ? 0.05 : (_recoil ? -0.012 : 0),
                duration: Duration(milliseconds: _reloading ? 250 : 60),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    AspectRatio(aspectRatio: 300 / 260, child: CustomPaint(painter: GunPainter(weapon.id, weapon.glow))),
                    if (_muzzle)
                      Positioned(
                        left: -40,
                        top: 10,
                        child: Container(
                          width: 90,
                          height: 90,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(colors: [Colors.white, weapon.glow, weapon.glow.withValues(alpha: 0)]),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),

          // HUD top
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                textDirection: TextDirection.ltr,
                children: [
                  _healthBar(),
                  const Spacer(),
                  _pill('אימון · פגיעות $_hits/$_shots · ראש $_heads'),
                  const Spacer(),
                  _ammoBox(),
                ],
              ),
            ),
          ),
          if (_status.isNotEmpty)
            Align(alignment: const Alignment(0, 0.3), child: _pill(_status)),

          // controls
          Positioned(left: 24, bottom: 110, child: _fireButton(84)),
          Positioned(right: 24, bottom: 110, child: _fireButton(96)),
          Positioned(right: 140, bottom: 150, child: _roundButton(Icons.refresh, _reload)),
          if (weapon.scope)
            Positioned(right: 36, bottom: 230, child: _roundButton(Icons.center_focus_strong, () => _setZoom(!_zoomed))),
          Positioned(
            top: 8,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.only(top: 44),
                  child: _roundButton(Icons.close, () => Navigator.of(context).pop(), size: 46),
                ),
              ),
            ),
          ),
          Positioned(
            bottom: 12,
            left: 0,
            right: 0,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < weapons.length; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: GestureDetector(
                      onTap: () => _setWeapon(i),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: const Color(0xB30B0F14),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: i == _wep ? AppColors.acc : Colors.white30, width: 2),
                        ),
                        child: Text(weapons[i].name,
                            style: TextStyle(fontWeight: FontWeight.bold, color: i == _wep ? AppColors.acc : Colors.white)),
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
                  Text(_error ?? 'פותח מצלמה…',
                      textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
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

  Widget _healthBar() => SizedBox(
        width: 220,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              height: 14,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: Colors.white38, width: 2),
                gradient: const LinearGradient(colors: [AppColors.ok, Color(0xFFB6FF3C)]),
              ),
            ),
            const SizedBox(height: 2),
            const Text('100 ❤', style: TextStyle(fontWeight: FontWeight.w900, shadows: [Shadow(blurRadius: 6)])),
          ],
        ),
      );

  Widget _ammoBox() => Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text.rich(
            TextSpan(children: [
              TextSpan(text: '${_ammo[weapon.id]}', style: const TextStyle(fontSize: 38, fontWeight: FontWeight.w900, height: 1)),
              TextSpan(text: '/${weapon.mag}', style: const TextStyle(fontSize: 16, color: Colors.white70)),
            ]),
            textDirection: TextDirection.ltr,
            style: const TextStyle(shadows: [Shadow(blurRadius: 6)]),
          ),
          Text(weapon.name, style: const TextStyle(color: AppColors.acc, fontWeight: FontWeight.bold)),
        ],
      );

  Widget _pill(String s) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(12)),
        child: Text(s, style: const TextStyle(fontWeight: FontWeight.w900)),
      );

  Widget _fireButton(double size) => Listener(
        onPointerDown: (_) => _startFire(),
        onPointerUp: (_) => _stopFire(),
        onPointerCancel: (_) => _stopFire(),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.hot.withValues(alpha: _firing ? 0.5 : 0.25),
            border: Border.all(color: AppColors.hot, width: 2.5),
          ),
          child: const Icon(Icons.gps_fixed, color: Colors.white70, size: 34),
        ),
      );

  Widget _roundButton(IconData icon, VoidCallback onTap, {double size = 62}) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xB30B0F14),
            border: Border.all(color: Colors.white38, width: 2),
          ),
          child: Icon(icon, color: Colors.white),
        ),
      );
}

class _ScopeOverlay extends StatelessWidget {
  const _ScopeOverlay();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: LayoutBuilder(builder: (context, c) {
        final r = math.min(c.maxWidth, c.maxHeight) * 0.42;
        return Container(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              radius: r / math.max(c.maxWidth, c.maxHeight) * 2,
              colors: const [Colors.transparent, Colors.transparent, Colors.black],
              stops: const [0, 0.97, 1],
            ),
          ),
        );
      }),
    );
  }
}
