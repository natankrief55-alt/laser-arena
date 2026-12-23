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
  final List<_Shell> _shells = [];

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
      _swap = 0;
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
      _kickV += 26 * (0.85 + _rng.nextDouble() * 0.3);
      _flash = 0.04;
      _flashFrame = _rng.nextInt(4);
      _flashRot = _rng.nextDouble() * math.pi;
      _flashScale = 0.8 + _rng.nextDouble() * 0.4;
      if (!w.boltAction) {
        _shells.add(_Shell(
          w.ejectPort,
          Offset(0.35 + _rng.nextDouble() * 0.25, -(0.9 + _rng.nextDouble() * 0.4)),
          _rng.nextDouble() * 6,
          (_rng.nextDouble() - 0.5) * 30,
        ));
        if (_shells.length > 10) _shells.removeAt(0);
      }
    }

    final k = 1000.0 / w.recoilMs * 4.5;
    _kickV += (-(k * k) * _kick - 2 * k * 0.75 * _kickV) * dt;
    _kick += _kickV * dt;
    _flash = math.max(0, _flash - dt);

    for (final s in _shells) {
      s.v += Offset(0, 3.2 * dt);
      s.p += s.v * dt;
      s.rot += s.spin * dt;
      s.life += dt;
    }
    _shells.removeWhere((s) => s.life > 1.0);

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
      // the renders are 16:9; fit that frame to the screen width, bottom-aligned
      final fw = math.min(sw, sh * 16 / 9) * 0.98; // keep the gun modest and centred
      final fh = fw * 9 / 16;
      final frameTop = sh - fh;
      final gx = (fw - sw) / 2;
      final rect = Rect.fromLTWH(w.left * fw - gx, frameTop + w.top * fh, w.width * fw, w.height * fh);

      final kick = _kick.clamp(-0.5, 2.0);
      final breathe = math.sin(_t * 1.6) * 0.005 * sh;
      final sx = (-_swayX * 0.025 * sw).clamp(-sw * 0.03, sw * 0.03);
      final sy = (_swayY * 0.025 * sh).clamp(-sh * 0.03, sh * 0.03);
      final drop = (_reload * 0.45 + (1 - _swap) * 0.8) * rect.height;
      final tilt = _reload * 0.25 + (1 - _swap) * 0.2;
      final adsDy = _ads * rect.height * 0.12;

      final dx = kick * w.recoilKick * sw * 0.5 + sx;
      final dy = kick * w.recoilKick * sh * 0.7 + sy + breathe + drop + adsDy;
      final rot = kick * w.recoilRot * 0.5 + tilt;
      final scale = 1 + kick * 0.015;

      final muzzle = Offset(w.muzzleX * rect.width, w.muzzleY * rect.height);
      final fs = fw * w.flashSize * _flashScale;
      final shellW = fw * (w.shotgunShell ? 0.022 : 0.012);

      return Stack(
        clipBehavior: Clip.none,
        children: [
          if (_flash > 0)
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment(
                        ((rect.left + muzzle.dx + dx) / sw) * 2 - 1,
                        ((rect.top + muzzle.dy + dy) / sh) * 2 - 1,
                      ),
                      radius: 0.6,
                      colors: const [Color(0x2EFFB45A), Color(0x00FFB45A)],
                    ),
                  ),
                ),
              ),
            ),
          Positioned.fromRect(
            rect: rect,
            child: Transform.translate(
              offset: Offset(dx, dy),
              child: Transform.rotate(
                angle: rot,
                alignment: const Alignment(0.7, 1),
                child: Transform.scale(
                  scale: scale,
                  alignment: Alignment.bottomRight,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Image.asset(w.sprite, width: rect.width, height: rect.height, fit: BoxFit.fill, filterQuality: FilterQuality.medium),
                      for (final s in _shells)
                        Positioned(
                          left: s.p.dx * rect.width,
                          top: s.p.dy * rect.height,
                          child: Opacity(
                            opacity: (1 - s.life).clamp(0.0, 1.0),
                            child: Transform.rotate(
                              angle: s.rot,
                              child: Container(
                                width: shellW,
                                height: shellW * 0.38,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(1.5),
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: w.shotgunShell
                                        ? const [Color(0xFFD8463C), Color(0xFF7A1B16)]
                                        : const [Color(0xFFF7D27A), Color(0xFF9C7026)],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (_flash > 0)
                        Positioned(
                          left: muzzle.dx - fs / 2,
                          top: muzzle.dy - fs / 2,
                          width: fs,
                          height: fs,
                          child: Transform.rotate(
                            angle: _flashRot,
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
