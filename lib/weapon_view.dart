import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'motion.dart';
import 'weapons.dart';

/// Drives the first-person weapon: recoil, muzzle flash, ejected shells,
/// reload and aim-down-sights, plus idle sway from the gyroscope.
class WeaponController extends ChangeNotifier {
  int shotId = 0;
  bool reloading = false;
  bool ads = false;
  int reloadMs = 1000;

  void fire() {
    shotId++;
    notifyListeners();
  }

  void setReloading(bool r, int ms) {
    reloading = r;
    reloadMs = ms;
    notifyListeners();
  }

  void setAds(bool a) {
    ads = a;
    notifyListeners();
  }
}

class _Shell {
  Offset p, v;
  double rot, spin, life;
  _Shell(this.p, this.v, this.rot, this.spin) : life = 0;
}

class WeaponView extends StatefulWidget {
  final Weapon weapon;
  final WeaponController controller;
  final Motion motion;
  const WeaponView({super.key, required this.weapon, required this.controller, required this.motion});

  @override
  State<WeaponView> createState() => _WeaponViewState();
}

class _WeaponViewState extends State<WeaponView> with TickerProviderStateMixin {
  late final Ticker _ticker;
  final _rng = math.Random();
  Duration _last = Duration.zero;
  double _t = 0; // seconds

  // recoil state (spring)
  double _kick = 0, _kickV = 0;
  double _flash = 0; // remaining flash time
  int _flashFrame = 0;
  double _flashRot = 0, _flashScale = 1;
  int _lastShot = 0;
  final List<_Shell> _shells = [];

  // reload + ads blend 0..1
  double _reload = 0, _ads = 0, _swap = 1;
  double _swayX = 0, _swayY = 0;
  String _wid = '';

  @override
  void initState() {
    super.initState();
    _wid = widget.weapon.id;
    _ticker = createTicker(_tick)..start();
  }

  @override
  void didUpdateWidget(covariant WeaponView old) {
    super.didUpdateWidget(old);
    if (widget.weapon.id != _wid) {
      _wid = widget.weapon.id;
      _swap = 0; // raise new weapon from below
      _shells.clear();
      _kick = 0;
      _kickV = 0;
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
      _kickV += 26 * (0.8 + _rng.nextDouble() * 0.4);
      _flash = 0.055;
      _flashFrame = _rng.nextInt(3);
      _flashRot = (_rng.nextDouble() - 0.5) * 0.35;
      _flashScale = 0.85 + _rng.nextDouble() * 0.35;
      _shells.add(_Shell(
        const Offset(0.5, 0.28),
        Offset(0.9 + _rng.nextDouble() * 0.5, -(1.6 + _rng.nextDouble() * 0.6)),
        _rng.nextDouble() * 6,
        (_rng.nextDouble() - 0.5) * 30,
      ));
      if (_shells.length > 12) _shells.removeAt(0);
    }

    // critically damped-ish spring back to rest; stiffer for light guns
    final k = 1000.0 / w.recoilMs * 4.5;
    final stiffness = k * k, damping = 2 * k * 0.75;
    _kickV += (-stiffness * _kick - damping * _kickV) * dt;
    _kick += _kickV * dt;
    _flash = math.max(0, _flash - dt);

    for (final s in _shells) {
      s.v += Offset(0, 6.5 * dt);
      s.p += s.v * dt;
      s.rot += s.spin * dt;
      s.life += dt;
    }
    _shells.removeWhere((s) => s.life > 1.2);

    _reload += ((c.reloading ? 1 : 0) - _reload) * math.min(1, dt * 9);
    _ads += ((c.ads ? 1 : 0) - _ads) * math.min(1, dt * 12);
    _swap += (1 - _swap) * math.min(1, dt * 7);
    _swayX += (widget.motion.swayX - _swayX) * math.min(1, dt * 6);
    _swayY += (widget.motion.swayY - _swayY) * math.min(1, dt * 6);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.weapon;
    return LayoutBuilder(builder: (context, box) {
      final sw = box.maxWidth, sh = box.maxHeight;
      final base = math.min(sw, sh * 16 / 9) * 1.04;
      final gw = w.spriteWidth * base;
      final gh = gw / w.aspect;

      final kick = _kick.clamp(-0.5, 2.0);
      final breathe = math.sin(_t * 1.6) * 0.006 * sh + math.sin(_t * 0.9) * 0.004 * sw;
      final sx = (-_swayX * 0.03 * sw).clamp(-sw * 0.04, sw * 0.04);
      final sy = (_swayY * 0.03 * sh).clamp(-sh * 0.04, sh * 0.04);

      // aim-down-sights: pull the gun toward centre-bottom and lower it
      final adsDx = -_ads * gw * 0.18, adsDy = _ads * gh * 0.28;
      // reload / weapon swap: drop below the screen and tilt
      final drop = (_reload * 0.55 + (1 - _swap) * 0.9) * gh;
      final tilt = _reload * 0.35 + (1 - _swap) * 0.3;

      final dx = kick * w.recoilKick * sw * 0.55 + sx + adsDx;
      final dy = kick * w.recoilKick * sh * 0.8 + sy + breathe + drop + adsDy;
      final rot = kick * w.recoilRot * 0.6 + tilt;
      final scale = 1 + kick * 0.02 - _ads * 0.05;

      final muzzle = Offset(0, w.muzzleY * gh);
      final fs = gh * w.flashSize * _flashScale;

      return Stack(
        clipBehavior: Clip.none,
        children: [
          // light thrown on the scene by the muzzle flash
          if (_flash > 0)
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment(((sw - gw + dx) / sw) * 2 - 1, ((sh - gh + muzzle.dy + dy) / sh) * 2 - 1),
                      radius: 0.9,
                      colors: [const Color(0x55FFB040), const Color(0x00FFB040)],
                    ),
                  ),
                ),
              ),
            ),
          Positioned(
            right: -dx * 0 - gw * 0.02,
            bottom: -gh * 0.02,
            width: gw,
            height: gh,
            child: Transform.translate(
              offset: Offset(dx, dy),
              child: Transform.rotate(
                angle: rot,
                alignment: const Alignment(0.8, 0.9),
                child: Transform.scale(
                  scale: scale,
                  alignment: Alignment.bottomRight,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      // shells fly out of the ejection port (behind the flash, above the gun)
                      for (final s in _shells)
                        Positioned(
                          left: s.p.dx * gw,
                          top: s.p.dy * gh,
                          child: Opacity(
                            opacity: (1 - s.life / 1.2).clamp(0.0, 1.0),
                            child: Transform.rotate(
                              angle: s.rot,
                              child: Container(
                                width: gh * (w.shotgunShell ? 0.09 : 0.06),
                                height: gh * (w.shotgunShell ? 0.035 : 0.022),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(2),
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: w.shotgunShell
                                        ? const [Color(0xFFE0453A), Color(0xFF8A1E18)]
                                        : const [Color(0xFFFFE08A), Color(0xFFB8862E)],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      Image.asset(w.sprite, width: gw, height: gh, fit: BoxFit.fill, filterQuality: FilterQuality.medium),
                      if (_flash > 0)
                        Positioned(
                          left: muzzle.dx - fs * 0.92,
                          top: muzzle.dy - fs / 2,
                          width: fs,
                          height: fs,
                          child: Transform.rotate(
                            angle: _flashRot,
                            alignment: const Alignment(0.84, 0),
                            child: Image.asset('assets/fx/flash$_flashFrame.png', fit: BoxFit.fill),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    });
  }
}
