import 'dart:io';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'body_photo.dart';
import 'hud.dart';
import 'i18n.dart';
import 'settings.dart';
import 'ui.dart';
import 'weapons.dart';
import 'who.dart';

/// What the player wears, as the others' cameras see it.
typedef Clothes = ({Color shirt, Color? legs, Color? shoes});

/// The real colours of the shirt and the trousers, taken from pictures of them,
/// by the back or the selfie camera. The pictures stay on the phone and are
/// deleted at once; only the colours go on.
class ShirtPhoto extends StatefulWidget {
  const ShirtPhoto({super.key});

  /// Keeps them for the next matches. Returns the closest shirt on the list.
  static Future<int> wear(Clothes c) async {
    Settings.shirt = c.shirt;
    Settings.legs = c.legs;
    Settings.shoes = c.shoes;
    await Settings.save();
    return nearest(c.shirt);
  }

  /// Asks first, the first time. Null: nothing was chosen.
  static Future<Clothes?> take(BuildContext context) async {
    final p = await SharedPreferences.getInstance();
    if (!context.mounted) return null;
    if (p.getBool('bodyPhotoOk') != true) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: kPanel,
          shape: const RoundedRectangleBorder(),
          title: Text(t('shirt_scan'), style: rubik(20)),
          content: SizedBox(width: 420, child: Text(t('shirt_ask'), style: rubik(14, w: FontWeight.w400))),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(t('cancel'))),
            FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(t('shirt_allow'))),
          ],
        ),
      );
      if (ok != true || !context.mounted) return null;
      await p.setBool('bodyPhotoOk', true);
      if (!context.mounted) return null;
    }
    return Navigator.of(context).push<Clothes>(MaterialPageRoute(builder: (_) => const BodyPhoto()));
  }

  /// The middle value of each channel over the centre of an RGBA picture, so a
  /// button, a print or a fold does not pull the colour. [mixed]: a patterned shirt.
  static ({Color color, bool mixed}) read(Uint8List rgba, int w, int h) {
    final ch = [<int>[], <int>[], <int>[]];
    for (var y = (h * .32).round(); y < h * .68; y++) {
      for (var x = (w * .36).round(); x < w * .64; x++) {
        final i = (y * w + x) * 4;
        for (var c = 0; c < 3; c++) {
          ch[c].add(rgba[i + c]);
        }
      }
    }
    var far = 0.0;
    final mid = [
      for (final l in ch)
        () {
          l.sort();
          far += (l[l.length * 9 ~/ 10] - l[l.length ~/ 10]) / 3;
          return l[l.length ~/ 2];
        }()
    ];
    return (color: Color.fromARGB(255, mid[0], mid[1], mid[2]), mixed: far > 95);
  }

  /// The colour on the list that is closest, for its name and for older versions.
  static int nearest(Color c) {
    final rgb = [c.r * 255, c.g * 255, c.b * 255];
    var best = 0;
    for (var i = 1; i < shirtColors.length; i++) {
      if (Who.colourGap(rgb, shirtColors[i].color) < Who.colourGap(rgb, shirtColors[best].color)) best = i;
    }
    return best;
  }

  @override
  State<ShirtPhoto> createState() => _ShirtPhotoState();
}

class _ShirtPhotoState extends State<ShirtPhoto> {
  CameraController? _cam;
  bool _busy = false, _failed = false, _selfie = false, _canTurn = false;
  Color? _shirt; // saved: now the trousers
  ({Color color, bool mixed})? _got;

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _turn() async {
    if (_busy || _cam == null) return;
    final old = _cam;
    setState(() {
      _cam = null;
      _selfie = !_selfie;
    });
    await old?.dispose();
    if (mounted) await _open();
  }

  Future<void> _open() async {
    try {
      final cams = await availableCameras();
      _canTurn = {for (final c in cams) c.lensDirection}.containsAll([CameraLensDirection.back, CameraLensDirection.front]);
      final want = _selfie ? CameraLensDirection.front : CameraLensDirection.back;
      final back = cams.firstWhere((c) => c.lensDirection == want, orElse: () => cams.first);
      final c = CameraController(back, ResolutionPreset.medium, enableAudio: false);
      try {
        await c.initialize();
      } catch (_) {
        await c.dispose();
        rethrow;
      }
      if (!mounted) return await c.dispose();
      setState(() => _cam = c);
      await c.lockCaptureOrientation(DeviceOrientation.landscapeLeft).catchError((_) {});
      await c.setFlashMode(FlashMode.off).catchError((_) {});
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _cam?.dispose();
    super.dispose();
  }

  Future<void> _shoot() async {
    if (_busy || _cam == null) return;
    setState(() => _busy = true);
    File? file;
    try {
      file = File((await _cam!.takePicture()).path);
      final codec = await ui.instantiateImageCodec(await file.readAsBytes(), targetWidth: 160);
      final img = (await codec.getNextFrame()).image;
      final data = await img.toByteData();
      final got = ShirtPhoto.read(data!.buffer.asUint8List(), img.width, img.height);
      img.dispose();
      codec.dispose();
      if (mounted) setState(() => _got = got);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      try {
        await file?.delete();
      } catch (_) {}
      if (mounted) setState(() => _busy = false);
    }
  }

  void _skip() => Navigator.of(context).pop((shirt: _shirt!, legs: null, shoes: null));

  void _keep() {
    final c = _got!.color, s = _shirt;
    if (s != null) return Navigator.of(context).pop((shirt: s, legs: c, shoes: null));
    setState(() {
      _shirt = c;
      _got = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final low = _shirt != null;
    final cam = _cam, got = _got;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(fit: StackFit.expand, children: [
        if (cam != null && got == null) FittedBox(fit: BoxFit.cover, child: SizedBox(width: cam.value.previewSize?.width ?? 16, height: cam.value.previewSize?.height ?? 9, child: CameraPreview(cam))),
        if (got == null && !_failed)
          Center(
            child: FractionallySizedBox(
              widthFactor: .28,
              heightFactor: .42,
              child: DecoratedBox(decoration: BoxDecoration(border: Border.all(color: Colors.white, width: 2), borderRadius: BorderRadius.circular(6))),
            ),
          ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(children: [
              Row(children: [
                BarIcon(icon: Icons.close, color: Colors.white, onTap: () => Navigator.of(context).pop()),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(_failed ? t('shirt_fail') : t(low ? (got == null ? 'legs_aim' : 'legs_got') : (got == null ? 'shirt_aim' : 'shirt_got')),
                      textAlign: TextAlign.center, style: rubik(16).copyWith(shadows: const [Shadow(blurRadius: 6, color: Colors.black)])),
                ),
                const SizedBox(width: 12),
                if (got == null && !_failed && _canTurn) BarIcon(icon: Icons.cameraswitch, color: Colors.white, onTap: _turn) else const SizedBox(width: 32),
              ]),
              const Spacer(),
              if (got != null) ...[
                Container(width: 120, height: 120, decoration: BoxDecoration(color: got.color, shape: BoxShape.circle, border: Border.all(color: Colors.white70, width: 3))),
                const SizedBox(height: 8),
                Text(shirtColors[ShirtPhoto.nearest(got.color)].name, style: rubik(18)),
                if (got.mixed) Text(t('shirt_mixed'), textAlign: TextAlign.center, style: rubik(13, color: const Color(0xFFFFD34D), w: FontWeight.w400)),
                const Spacer(),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  SizedBox(width: 200, child: SlantButton(label: t('shirt_again'), color: kBlue, height: 48, fontSize: 20, onTap: () => setState(() => _got = null))),
                  const SizedBox(width: 14),
                  SizedBox(width: 200, child: SlantButton(label: t('save'), color: kGo, height: 48, fontSize: 20, onTap: _keep)),
                ]),
              ] else if (_failed && low)
                SizedBox(width: 200, child: SlantButton(label: t('save'), color: kGo, height: 48, fontSize: 20, onTap: _skip))
              else if (!_failed)
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  const SizedBox(width: 170),
                  Tap(
                    onTap: _shoot,
                    child: Container(
                      width: 66,
                      height: 66,
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 4)),
                      child: _busy || cam == null ? const CircularProgressIndicator(strokeWidth: 3, color: Colors.white) : const DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white)),
                    ),
                  ),
                  const SizedBox(width: 20),
                  SizedBox(width: 150, child: low ? SlantButton(label: t('legs_skip'), color: kBlue, height: 44, fontSize: 18, onTap: _skip) : null),
                ]),
            ]),
          ),
        ),
      ]),
    );
  }
}
