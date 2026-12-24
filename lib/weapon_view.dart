import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'motion.dart';
import 'viewmodel_data.dart';
import 'viewmodel_sig.dart';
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

/// How a gun kicks. Sizes are fractions of the frame height.
class _Recoil {
  final double back; // comes toward the shooter (grows)
  final double climb; // muzzle rises while the grip stays put
  final double up; // whole gun jumps
  final double rot; // twist, radians
  final double tau; // seconds to settle
  const _Recoil(this.back, this.climb, this.up, this.rot, this.tau);
}

const _recoils = {
  'rifle': _Recoil(.07, .07, .018, .03, .065),
  'pistol': _Recoil(.09, .16, .03, .06, .10),
  'shotgun': _Recoil(.13, .11, .03, .06, .17),
  'sniper': _Recoil(.13, .11, .03, .05, .20),
};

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

Viewmodel? viewmodelOf(Weapon w) => signatureViewmodels[w.art] ?? viewmodels[w.id];

/// Decoded pictures kept outside a match.
const lobbyCache = 64 << 20;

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

  double _push = 0, _kick = 0; // the shot's energy, and the gun following it
  double _side = 0, _sideTo = 0; // each shot pulls a little left or right
  double _sinceShot = 9;
  double _flash = 0;
  int _flashFrame = 0;
  double _flashRot = 0, _flashScale = 1;
  int _lastShot = 0;
  double _ads = 0, _raise = 0;
  double _swayX = 0, _swayY = 0, _swayZ = 0;
  double _vx = 0, _vy = 0, _vz = 0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick)..start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final vm = viewmodelOf(widget.weapon);
    if (vm == null) return;
    // all frames of one weapon must stay decoded, or the reload stutters
    final cache = PaintingBinding.instance.imageCache;
    cache.maximumSizeBytes = math.max(cache.maximumSizeBytes, 256 << 20);
    precacheImage(AssetImage(vm.idle.asset), context);
    final seq = vm.reload;
    if (seq != null) {
      for (var i = 0; i < seq.frames; i++) {
        precacheImage(AssetImage(seq.frame(i)), context);
      }
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    // the lobby does not need the match's frames: the setter lets them go
    PaintingBinding.instance.imageCache.maximumSizeBytes = lobbyCache;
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
      _push = math.min(1.35, _push + 0.9 + _rng.nextDouble() * 0.25);
      _sideTo = _rng.nextDouble() * 2 - 1;
      _sinceShot = 0;
      _flash = 0.05;
      _flashFrame = _rng.nextInt(4);
      _flashRot = _rng.nextDouble() * math.pi;
      _flashScale = 0.8 + _rng.nextDouble() * 0.4;
    }
    // snaps back within a couple of frames, then settles
    _sinceShot += dt;
    _kick += (_push - _kick) * (1 - math.exp(-dt * 85));
    _push *= math.exp(-dt / _recoils[w.id]!.tau);
    _side += (_sideTo * _kick - _side) * (1 - math.exp(-dt * 40));
    _flash = math.max(0, _flash - dt);
    _ads += ((c.ads ? 1 : 0) - _ads) * math.min(1, dt * 12);
    _raise += (1 - _raise) * math.min(1, dt * 5);
    // the gun has weight: it trails a turn, swings a touch past and settles
    final m = widget.motion;
    const k = 150.0, d = 15.0;
    _vx += ((m.swayX - _swayX) * k - _vx * d) * dt;
    _vy += ((m.swayY - _swayY) * k - _vy * d) * dt;
    _vz += ((m.swayZ - _swayZ) * k - _vz * d) * dt;
    _swayX += _vx * dt;
    _swayY += _vy * dt;
    _swayZ += _vz * dt;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.weapon;
    final vm = viewmodelOf(w);
    if (vm == null) return const SizedBox.shrink();
    final c = widget.controller;
    final rp = vm.reload != null ? _ReloadPose() : _reloadPose(c.reloadProgress, w.id, c.reloadCycles);

    return LayoutBuilder(builder: (context, box) {
      final sw = box.maxWidth, sh = box.maxHeight;
      // the renders are a 16:9 frame (plus room below for the arms); its
      // centre is the camera's aim point, so centre it on the crosshair
      final fw = sw;
      final fh = fw * 9 / 16;
      final ox = 0.0, oy = (sh - fh) / 2;
      Rect place(Rect r) => Rect.fromLTWH(ox + r.left * fw, oy + r.top * fh, r.width * fw, r.height * fh);
      Offset pt(Offset p) => Offset(ox + p.dx * fw, oy + p.dy * fh);

      final rc = _recoils[w.id]!;
      // wide phones crop the frame's bottom, where the hands work: hold the gun
      // higher while reloading so the magazine change is in view
      final rt = c.reloading ? c.reloadProgress : 0.0;
      final near = _ease(rt / 0.15) * (1 - _ease((rt - 0.84) / 0.16)) ; // 0..1
      final kick = _kick * (1 - 0.4 * _ads);
      // working the pump / bolt after the shot tugs the gun
      double tug(double at) => c.reloading ? 0 : math.exp(-math.pow((_sinceShot - at) / 0.055, 2).toDouble());
      final work = w.id == 'shotgun' ? tug(.42) - tug(.60) * .7 : (w.boltAction ? tug(.50) - tug(.84) * .7 : 0.0);
      final breathe = math.sin(_t * 1.6) * 0.004 * sh;
      final sx = (-_swayX * 0.026 * sw).clamp(-sw * 0.05, sw * 0.05) * (1 - .6 * _ads);
      final sy = (_swayY * 0.04 * sh).clamp(-sh * 0.06, sh * 0.06) * (1 - .6 * _ads);
      final pivot = pt(vm.pivot);
      // the hands need room below the gun; show it all smaller rather than
      // let the raised gun cover the fight
      final small = 1 - (w.id == 'pistol' ? .16 : .32) * near;
      final low = oy + fh * (w.id == 'sniper' ? 1.12 : (w.id == 'pistol' ? 1.17 : 1.22));
      final show = near * math.max(0.0, pivot.dy + (low - pivot.dy) * small - sh);

      // aim down sights: bring the muzzle toward the centre and up a little
      final m0 = pt(vm.muzzle);
      final adsDx = (sw / 2 - m0.dx) * 0.55 * _ads;
      final adsDy = -fh * 0.05 * _ads;

      final lift = rp.lift;
      final dx = sx + adsDx - lift * fw * vm.reloadShift.dx;
      final dy = sy + breathe + adsDy - lift * fh * vm.reloadShift.dy - kick * rc.up * fh + work * 0.022 * fh - show + rp.jolt * fh + (1 - _raise) * fh * 0.6;
      final rot = lift * vm.reloadCant + rc.rot * (kick * 0.6 + _side * 0.6) + work * 0.03 + ((_swayZ * .055).clamp(-.17, .17) - (_swayX * .02).clamp(-.05, .05)) * (1 - .5 * _ads);
      final scale = (1 + kick * rc.back + _ads * 0.04) * small;
      final scaleY = scale * (1 + kick * rc.climb);

      // muzzle on screen after the transform
      Offset tf(Offset p) {
        final v = Offset((p.dx - pivot.dx) * scale, (p.dy - pivot.dy) * scaleY);
        final cs = math.cos(rot), sn = math.sin(rot);
        return pivot + Offset(v.dx * cs - v.dy * sn, v.dx * sn + v.dy * cs) + Offset(dx, dy);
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
      final seq = vm.reload;
      final rpT = c.reloadProgress;
      if (c.reloading && seq != null && rpT > 0 && rpT < 1) {
        // the reload is a real 3D animation: show one sharp frame at a time
        // (cross-fading two of them would show the hand twice). Every frame has
        // its own crop, so the image must be keyed to never lag behind its rect.
        final i = seq.at(rpT);
        layers.add(Positioned.fromRect(
          rect: place(seq.list[i].rect),
          child: Image.asset(seq.frame(i), key: ValueKey(i), fit: BoxFit.fill, filterQuality: FilterQuality.medium),
        ));
      } else {
        layers.add(img(vm.idle));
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
              ..scale(scale, scaleY)
              ..translate(-pivot.dx, -pivot.dy),
            child: Stack(clipBehavior: Clip.none, children: layers),
          ),
        ),
      ]);
    });
  }
}
