import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'motion.dart';
import 'viewmodel_data.dart';
import 'weapons.dart';

/// Drives the first-person weapon: recoil, muzzle flash, reload and
/// aim-down-sights. The view reports where the muzzle is on screen so the
/// game can draw the laser from it.
class WeaponController extends ChangeNotifier {
  int shotId = 0;
  bool reloading = false;
  bool ads = false;
  DateTime _reloadStart = DateTime.fromMillisecondsSinceEpoch(0);
  int _reloadMs = 1;
  int reloadCycles = 1; // shotgun: shells pushed in one by one

  /// Where the muzzle currently is on screen (updated by the view).
  Offset muzzle = Offset.zero;

  /// 0..1 through the current reload, 0 when not reloading.
  double get reloadProgress =>
      reloading ? (DateTime.now().difference(_reloadStart).inMilliseconds / _reloadMs).clamp(0.0, 1.0) : 0;

  void startReload(int ms, {int cycles = 1}) {
    _reloadStart = DateTime.now();
    _reloadMs = math.max(1, ms);
    reloadCycles = math.max(1, cycles);
    reloading = true;
    notifyListeners();
  }

  void fire() {
    shotId++;
    notifyListeners();
  }

  void setReloading(bool r) {
    reloading = r;
    notifyListeners();
  }

  void setAds(bool a) {
    ads = a;
    notifyListeners();
  }
}

double _ease(double x) {
  x = x.clamp(0.0, 1.0);
  return x * x * (3 - 2 * x);
}

double _easeOut(double x) {
  x = x.clamp(0.0, 1.0);
  return 1 - math.pow(1 - x, 3).toDouble();
}

double _easeIn(double x) {
  x = x.clamp(0.0, 1.0);
  return x * x;
}

/// One moment of the reload: where every layer is.
class _ReloadPose {
  double lift = 0; // 0..1 how far the gun is raised and canted
  double jolt = 0; // short push (fraction of frame height, + = down)
  bool noMag = false; // gun drawn without its magazine
  double oldMag = -1; // -1 hidden, else 0..1 through the fall
  double hand = -1; // -1 hidden, else 0 = off-screen .. 1 = seated
  bool handEmpty = false; // hand has let go of the magazine
}

_ReloadPose _reloadPose(double t, String id, int cycles) {
  final p = _ReloadPose();
  if (t <= 0 || t >= 1) return p;
  // raise and cant the gun, hold, bring it back
  p.lift = t < 0.14 ? _ease(t / 0.14) : (t < 0.84 ? 1 : 1 - _ease((t - 0.84) / 0.16));
  if (id == 'shotgun') {
    // shells pushed into the loading port one by one
    const a = 0.14, b = 0.84;
    if (t >= a && t < b) {
      final f = (t - a) / (b - a) * cycles;
      final c = f - f.floorToDouble();
      if (c < 0.45) {
        p.hand = _easeOut(c / 0.45) * 0.96;
      } else if (c < 0.6) {
        p.hand = 0.96 + 0.04 * _ease((c - 0.45) / 0.15);
        if (c > 0.52) p.jolt = -0.012;
      } else {
        p.hand = 1 - _easeIn((c - 0.6) / 0.4);
        p.handEmpty = true;
      }
    }
    if (t > 0.86 && t < 0.92) p.jolt = 0.02; // pump
    return p;
  }
  // magazine guns
  if (t >= 0.2) p.noMag = true;
  if (t >= 0.2 && t < 0.62) p.oldMag = ((t - 0.2) / 0.32).clamp(0.0, 1.0);
  if (t >= 0.28 && t < 0.56) {
    p.hand = _easeOut((t - 0.28) / 0.28) * 0.94;
  } else if (t >= 0.56 && t < 0.62) {
    p.hand = 0.94 + 0.06 * _ease((t - 0.56) / 0.06);
  } else if (t >= 0.62 && t < 0.68) {
    p.hand = 1;
    p.noMag = false;
    p.handEmpty = true;
  } else if (t >= 0.68 && t < 0.84) {
    p.hand = 1 - _easeIn((t - 0.68) / 0.16);
    p.handEmpty = true;
    p.noMag = false;
  }
  if (t >= 0.62) p.noMag = false;
  if (t > 0.6 && t < 0.66) p.jolt = -0.02; // magazine slapped home
  if (t > 0.8 && t < 0.86) p.jolt = 0.025; // slide / charging handle
  return p;
}

class WeaponView extends StatefulWidget {
  final Weapon weapon;
  final WeaponController controller;
  final Motion motion;
  const WeaponView({super.key, required this.weapon, required this.controller, required this.motion});

  @override
  State<WeaponView> createState() => _WeaponViewState();
}

class _WeaponViewState extends State<WeaponView> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _rng = math.Random();
  Duration _last = Duration.zero;
  double _t = 0;

  double _kick = 0, _kickV = 0;
  double _flash = 0;
  int _flashFrame = 0;
  double _flashRot = 0, _flashScale = 1;
  int _lastShot = 0;
  double _ads = 0, _raise = 0;
  double _swayX = 0, _swayY = 0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick)..start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final vm = viewmodels[widget.weapon.id];
    if (vm == null) return;
    for (final l in [vm.idle, vm.nomag, vm.mag, vm.lhand, vm.lhandE]) {
      if (l != null) precacheImage(AssetImage(l.asset), context);
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _tick(Duration now) {
    final dt = math.min(0.05, (now - _last).inMicroseconds / 1e6);
    _last = now;
    _t += dt;
    final c = widget.controller;
    final w = widget.weapon;

    if (c.shotId != _lastShot) {
      _lastShot = c.shotId;
      _kickV += 26 * (0.85 + _rng.nextDouble() * 0.3);
      _flash = 0.05;
      _flashFrame = _rng.nextInt(4);
      _flashRot = _rng.nextDouble() * math.pi;
      _flashScale = 0.8 + _rng.nextDouble() * 0.4;
    }
    final k = 1000.0 / w.recoilMs * 4.5;
    _kickV += (-(k * k) * _kick - 2 * k * 0.75 * _kickV) * dt;
    _kick += _kickV * dt;
    _flash = math.max(0, _flash - dt);
    _ads += ((c.ads ? 1 : 0) - _ads) * math.min(1, dt * 12);
    _raise += (1 - _raise) * math.min(1, dt * 5);
    _swayX += (widget.motion.swayX - _swayX) * math.min(1, dt * 6);
    _swayY += (widget.motion.swayY - _swayY) * math.min(1, dt * 6);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.weapon;
    final vm = viewmodels[w.id];
    if (vm == null) return const SizedBox.shrink();
    final c = widget.controller;
    final rp = _reloadPose(c.reloadProgress, w.id, c.reloadCycles);

    return LayoutBuilder(builder: (context, box) {
      final sw = box.maxWidth, sh = box.maxHeight;
      // the renders are a 16:9 frame (plus room below for the arms); its
      // centre is the camera's aim point, so centre it on the crosshair
      final fw = sw * 0.9;
      final fh = fw * 9 / 16;
      // keep the frame's right edge on the screen edge so the sleeve never shows a cut
      final ox = sw - fw, oy = (sh - fh) / 2;
      Rect place(Rect r) => Rect.fromLTWH(ox + r.left * fw, oy + r.top * fh, r.width * fw, r.height * fh);
      Offset pt(Offset p) => Offset(ox + p.dx * fw, oy + p.dy * fh);

      final kick = _kick.clamp(-0.5, 2.0);
      final breathe = math.sin(_t * 1.6) * 0.004 * sh;
      final sx = (-_swayX * 0.025 * sw).clamp(-sw * 0.03, sw * 0.03);
      final sy = (_swayY * 0.025 * sh).clamp(-sh * 0.03, sh * 0.03);
      final pivot = pt(vm.pivot);

      // aim down sights: bring the muzzle toward the centre and up a little
      final m0 = pt(vm.muzzle);
      final adsDx = (sw / 2 - m0.dx) * 0.55 * _ads;
      final adsDy = -fh * 0.05 * _ads;

      final lift = rp.lift;
      final dx = sx + adsDx - lift * fw * vm.reloadShift.dx + kick * w.recoilKick * sw * 0.25;
      final dy = sy + breathe + adsDy - lift * fh * vm.reloadShift.dy + kick * w.recoilKick * sh * 0.9 + rp.jolt * fh + (1 - _raise) * fh * 0.6;
      final rot = lift * vm.reloadCant - kick * w.recoilRot * 0.35;
      final scale = 1 + kick * 0.02 + _ads * 0.04;

      // muzzle on screen after the transform
      Offset tf(Offset p) {
        final v = p - pivot;
        final cs = math.cos(rot), sn = math.sin(rot);
        return pivot + Offset(v.dx * cs - v.dy * sn, v.dx * sn + v.dy * cs) * scale + Offset(dx, dy);
      }

      c.muzzle = tf(m0);

      Widget img(VmLayer l, {double opacity = 1}) {
        final r = place(l.r);
        return Positioned.fromRect(
          rect: r,
          child: Opacity(
            opacity: opacity.clamp(0.0, 1.0),
            child: Image.asset(l.asset, fit: BoxFit.fill, filterQuality: FilterQuality.high, gaplessPlayback: true),
          ),
        );
      }

      final layers = <Widget>[];
      // old magazine falling out (behind the gun)
      if (rp.oldMag >= 0 && vm.mag != null) {
        final f = rp.oldMag;
        final r = place(vm.mag!.r);
        layers.add(Positioned.fromRect(
          rect: r.shift(Offset(f * fw * 0.03, f * f * fh * 0.9)),
          child: Transform.rotate(
            angle: f * 0.7,
            child: Opacity(
              opacity: (1 - _ease((f - 0.6) / 0.4)).clamp(0.0, 1.0),
              child: Image.asset(vm.mag!.asset, fit: BoxFit.fill, filterQuality: FilterQuality.high, gaplessPlayback: true),
            ),
          ),
        ));
      }
      // gun with the right hand
      final gunLayer = rp.noMag && vm.nomag != null ? vm.nomag! : vm.idle;
      layers.add(img(gunLayer));
      // left hand bringing the new magazine / shell (masked by the gun at its end pose)
      if (rp.hand >= 0) {
        final l = rp.handEmpty ? vm.lhandE : vm.lhand;
        final off = Offset(-fw * 0.16, fh * 0.75) * (1 - rp.hand);
        final r = place(l.r).shift(off);
        layers.add(Positioned.fromRect(
          rect: r,
          child: Transform.rotate(
            angle: (1 - rp.hand) * -0.5,
            alignment: Alignment.topCenter,
            child: Image.asset(l.asset, fit: BoxFit.fill, filterQuality: FilterQuality.high, gaplessPlayback: true),
          ),
        ));
      }
      // muzzle flash
      if (_flash > 0) {
        final fs = fw * 0.05 * _flashScale * (w.id == 'shotgun' ? 1.5 : 1);
        layers.add(Positioned(
          left: m0.dx - fs / 2,
          top: m0.dy - fs / 2,
          width: fs,
          height: fs,
          child: Transform.rotate(
            angle: _flashRot,
            child: Image.asset('assets/fx/flash$_flashFrame.png', fit: BoxFit.fill),
          ),
        ));
      }

      return Stack(clipBehavior: Clip.none, children: [
        if (_flash > 0)
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment((c.muzzle.dx / sw) * 2 - 1, (c.muzzle.dy / sh) * 2 - 1),
                  radius: 0.7,
                  colors: const [Color(0x33FFB45A), Color(0x00FFB45A)],
                ),
              ),
            ),
          ),
        Positioned.fill(
          child: Transform(
            transform: Matrix4.identity()
              ..translate(dx + pivot.dx, dy + pivot.dy)
              ..rotateZ(rot)
              ..scale(scale)
              ..translate(-pivot.dx, -pivot.dy),
            child: Stack(clipBehavior: Clip.none, children: layers),
          ),
        ),
      ]);
    });
  }
}
