import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show DeviceOrientation;
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

import 'hud.dart';
import 'i18n.dart';
import 'shirt_photo.dart';
import 'ui.dart';

/// One picture of the whole player, from as far back as the camera can zoom
/// out. The body is found in it, and with it the shirt, trousers and shoes.
class BodyPhoto extends StatefulWidget {
  const BodyPhoto({super.key});

  /// The picture turned by quarter turns: a phone held upright takes it sideways.
  static ({Uint8List rgba, int w, int h}) turned(Uint8List a, int w, int h, int quarters) {
    if (quarters % 4 == 0) return (rgba: a, w: w, h: h);
    final src = Uint32List.view(a.buffer, a.offsetInBytes, w * h), out = Uint32List(w * h);
    final side = quarters.isOdd, nw = side ? h : w, nh = side ? w : h;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final at = switch (quarters % 4) { 1 => x * nw + (h - 1 - y), 2 => (h - 1 - y) * nw + (w - 1 - x), _ => (w - 1 - x) * nw + y };
        out[at] = src[y * w + x];
      }
    }
    return (rgba: Uint8List.view(out.buffer), w: nw, h: nh);
  }

  static Offset? _at(Pose p, PoseLandmarkType t, int w, int h) {
    final l = p.landmarks[t];
    if (l == null || l.likelihood < .5 || l.x < 0 || l.y < 0 || l.x >= w || l.y >= h) return null;
    return Offset(l.x, l.y);
  }

  /// Standing head up, both shoulders and hips in the picture.
  static bool upright(Pose p, int w, int h) {
    final a = _at(p, PoseLandmarkType.leftShoulder, w, h), b = _at(p, PoseLandmarkType.rightShoulder, w, h);
    final c = _at(p, PoseLandmarkType.leftHip, w, h), d = _at(p, PoseLandmarkType.rightHip, w, h);
    if (a == null || b == null || c == null || d == null) return false;
    final down = (c + d) / 2 - (a + b) / 2;
    return down.dy > down.dx.abs();
  }

  /// The middle colour around each of the places looked at.
  static Color? _pick(Uint8List rgba, int w, int h, List<Offset> spots, int r) {
    final ch = [<int>[], <int>[], <int>[]];
    for (final s in spots) {
      for (var y = s.dy.round() - r; y <= s.dy.round() + r; y++) {
        for (var x = s.dx.round() - r; x <= s.dx.round() + r; x++) {
          if (x < 0 || y < 0 || x >= w || y >= h) continue;
          for (var c = 0; c < 3; c++) {
            ch[c].add(rgba[(y * w + x) * 4 + c]);
          }
        }
      }
    }
    if (ch[0].length < 12) return null;
    for (final l in ch) {
      l.sort();
    }
    return Color.fromARGB(255, ch[0][ch[0].length ~/ 2], ch[1][ch[1].length ~/ 2], ch[2][ch[2].length ~/ 2]);
  }

  /// The same places on the body that the game looks at (ci/android/Eye.kt).
  static Clothes? read(Uint8List rgba, int w, int h, Pose p) {
    Offset? at(PoseLandmarkType t) => _at(p, t, w, h);
    final a = at(PoseLandmarkType.leftShoulder), b = at(PoseLandmarkType.rightShoulder), c = at(PoseLandmarkType.rightHip), d = at(PoseLandmarkType.leftHip);
    if (a == null || b == null || c == null || d == null) return null;
    final r = math.max(1, ((a - b).distance / 40).round());
    final shirt = _pick(rgba, w, h, [
      for (var i = 0; i < 6; i++)
        for (var j = 0; j < 6; j++) Offset.lerp(Offset.lerp(a, b, .25 + .1 * i), Offset.lerp(d, c, .25 + .1 * i), .15 + .1 * j)!,
    ], r);
    if (shirt == null) return null;
    final legs = <Offset>[], shoes = <Offset>[];
    for (final (hip, knee, ankle, heel, toe) in [
      (PoseLandmarkType.leftHip, PoseLandmarkType.leftKnee, PoseLandmarkType.leftAnkle, PoseLandmarkType.leftHeel, PoseLandmarkType.leftFootIndex),
      (PoseLandmarkType.rightHip, PoseLandmarkType.rightKnee, PoseLandmarkType.rightAnkle, PoseLandmarkType.rightHeel, PoseLandmarkType.rightFootIndex),
    ]) {
      final k = at(knee), x = at(ankle), e = at(heel), f = at(toe), o = at(hip);
      if (o != null && k != null) {
        for (var j = 0; j < 6; j++) {
          legs.add(Offset.lerp(o, k, .2 + .08 * j)!);
        }
      }
      if (x != null && e != null && f != null) {
        for (var j = 0; j < 5; j++) {
          shoes.add(Offset.lerp(Offset.lerp(e, f, .25 + .12 * j), x, .2)!); // above the sole
        }
      }
    }
    return (shirt: shirt, legs: _pick(rgba, w, h, legs, r), shoes: _pick(rgba, w, h, shoes, math.max(1, r ~/ 2)));
  }

  @override
  State<BodyPhoto> createState() => _BodyPhotoState();
}

class _BodyPhotoState extends State<BodyPhoto> {
  CameraController? _cam;
  final _finder = PoseDetector(options: PoseDetectorOptions(mode: PoseDetectionMode.single));
  bool _busy = false, _failed = false, _selfie = false, _canTurn = false, _wait = false, _nobody = false;
  int _count = 0;
  Timer? _clock;
  Clothes? _got;

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void dispose() {
    _clock?.cancel();
    _cam?.dispose();
    _finder.close();
    super.dispose();
  }

  Future<void> _open() async {
    try {
      final cams = await availableCameras();
      _canTurn = {for (final c in cams) c.lensDirection}.containsAll([CameraLensDirection.back, CameraLensDirection.front]);
      final want = _selfie ? CameraLensDirection.front : CameraLensDirection.back;
      final c = CameraController(cams.firstWhere((c) => c.lensDirection == want, orElse: () => cams.first), ResolutionPreset.high, enableAudio: false);
      try {
        await c.initialize();
      } catch (_) {
        await c.dispose();
        rethrow;
      }
      if (!mounted) return await c.dispose();
      try {
        await c.lockCaptureOrientation(DeviceOrientation.landscapeLeft);
        await c.setFlashMode(FlashMode.off);
      } catch (_) {}
      try {
        await c.setZoomLevel(await c.getMinZoomLevel()); // the wide lens, where there is one
      } catch (_) {}
      if (!mounted) return await c.dispose();
      setState(() => _cam = c);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _turn() async {
    if (_busy || _count > 0 || _cam == null) return;
    final old = _cam;
    setState(() {
      _cam = null;
      _selfie = !_selfie;
      _wait = _selfie; // alone: time to step back
      _nobody = false;
    });
    await old?.dispose();
    if (mounted) await _open();
  }

  void _press() {
    if (_busy || _cam == null) return;
    if (_count > 0) {
      _clock?.cancel();
      return setState(() => _count = 0);
    }
    if (!_wait) {
      _shoot();
      return;
    }
    setState(() => _count = 7);
    _clock = Timer.periodic(const Duration(seconds: 1), (c) {
      if (!mounted) return c.cancel();
      setState(() => _count--);
      if (_count > 0) {
        Tap.click();
      } else {
        c.cancel();
        _shoot();
      }
    });
  }

  Future<void> _shoot() async {
    setState(() {
      _busy = true;
      _nobody = false;
    });
    File? file;
    try {
      file = File((await _cam!.takePicture()).path);
      final codec = await ui.instantiateImageCodec(await file.readAsBytes(), targetWidth: 1120);
      final img = (await codec.getNextFrame()).image;
      final data = (await img.toByteData())!.buffer.asUint8List(), w = img.width, h = img.height;
      img.dispose();
      codec.dispose();
      Clothes? got;
      for (final q in const [0, 1, 3, 2]) {
        final t = BodyPhoto.turned(data, w, h, q);
        final found = await _finder.processImage(InputImage.fromBitmap(bitmap: t.rgba, width: t.w, height: t.h));
        final p = found.where((p) => BodyPhoto.upright(p, t.w, t.h)).firstOrNull;
        if (p == null) continue;
        got = BodyPhoto.read(t.rgba, t.w, t.h, p);
        if (got != null) break;
      }
      if (mounted) {
        setState(() {
          _got = got;
          _nobody = got == null;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _nobody = true);
    } finally {
      try {
        await file?.delete();
      } catch (_) {}
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _near() async {
    if (_busy || _count > 0) return;
    final old = _cam;
    setState(() => _cam = null);
    await old?.dispose(); // one screen at a time holds the camera
    if (!mounted) return;
    final c = await Navigator.of(context).push<Clothes>(MaterialPageRoute(builder: (_) => const ShirtPhoto()));
    if (!mounted) return;
    if (c != null) return Navigator.of(context).pop(c);
    _failed = false;
    await _open();
  }

  @override
  Widget build(BuildContext context) {
    final cam = _cam, got = _got;
    final missing = got != null && (got.legs == null || got.shoes == null);
    final say = _failed ? 'shirt_fail' : got != null ? (missing ? 'body_part' : 'body_got') : _nobody ? 'body_none' : 'body_aim';
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(fit: StackFit.expand, children: [
        // all of the picture, so that head and feet are seen to be in it
        if (cam != null && got == null) Center(child: CameraPreview(cam)),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(children: [
              Row(children: [
                BarIcon(icon: Icons.close, color: Colors.white, onTap: () => Navigator.of(context).pop()),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(t(say),
                      textAlign: TextAlign.center,
                      style: rubik(16, color: _nobody || missing ? const Color(0xFFFFD34D) : Colors.white).copyWith(shadows: const [Shadow(blurRadius: 6, color: Colors.black), Shadow(blurRadius: 2, color: Colors.black)])),
                ),
                const SizedBox(width: 12),
                if (got == null && !_failed && _canTurn) BarIcon(icon: Icons.cameraswitch, color: Colors.white, onTap: _turn) else const SizedBox(width: 32),
              ]),
              Expanded(
                child: Center(
                  child: got != null
                      ? Row(mainAxisSize: MainAxisSize.min, children: [
                          for (final (k, c) in [('w_shirt', got.shirt), ('w_legs', got.legs), ('w_shoes', got.shoes)])
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 16),
                              child: Column(mainAxisSize: MainAxisSize.min, children: [
                                Container(
                                  width: 92,
                                  height: 92,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(color: c ?? Colors.transparent, shape: BoxShape.circle, border: Border.all(color: c == null ? Colors.white24 : Colors.white70, width: 3)),
                                  child: c == null ? Text('?', style: title(40, color: Colors.white38)) : null,
                                ),
                                const SizedBox(height: 8),
                                Text(t(k), style: rubik(15)),
                              ]),
                            ),
                        ])
                      : _count > 0
                          ? Text('$_count', style: title(150).copyWith(shadows: const [Shadow(blurRadius: 18, color: Colors.black)]))
                          : null,
                ),
              ),
              if (got != null)
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  SizedBox(width: 200, child: SlantButton(label: t('shirt_again'), color: kBlue, height: 48, fontSize: 20, onTap: () => setState(() => _got = null))),
                  const SizedBox(width: 14),
                  SizedBox(width: 200, child: SlantButton(label: t('save'), color: kGo, height: 48, fontSize: 20, onTap: () => Navigator.of(context).pop(got))),
                ])
              else if (!_failed)
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  SizedBox(width: 150, child: SlantButton(label: t('body_near'), color: const Color(0xFF22303F), height: 40, fontSize: 16, onTap: _near)),
                  const SizedBox(width: 24),
                  Tap(
                    onTap: _press,
                    child: Container(
                      width: 66,
                      height: 66,
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 4)),
                      child: _busy || cam == null
                          ? const CircularProgressIndicator(strokeWidth: 3, color: Colors.white)
                          : DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, color: _count > 0 ? kRed : Colors.white)),
                    ),
                  ),
                  const SizedBox(width: 24),
                  SizedBox(
                    width: 150,
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Tap(
                        onTap: () => setState(() => _wait = !_wait),
                        child: Container(
                          height: 40,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(color: const Color(0x99000000), borderRadius: BorderRadius.circular(4), border: Border.all(color: _wait ? kMint : Colors.white24)),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(_wait ? Icons.timer : Icons.timer_off, size: 20, color: _wait ? kMint : Colors.white60),
                            const SizedBox(width: 6),
                            Text(_wait ? '7' : '0', style: teko(20, color: _wait ? kMint : Colors.white60)),
                          ]),
                        ),
                      ),
                    ),
                  ),
                ]),
            ]),
          ),
        ),
      ]),
    );
  }
}
