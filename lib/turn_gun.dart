import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'hud.dart';
import 'i18n.dart';
import 'settings.dart';
import 'signature.dart';
import 'ui.dart';
import 'weapons.dart';

/// Pictures of one gun from every side, 5 degrees apart (ci/real/turn.py).
/// They are decoded only while the gun is on the screen.
class _Reel {
  static const total = 72;
  final String art;
  final int width, step;
  final VoidCallback onFrame;
  final frames = List<ui.Image?>.filled(total, null);
  int count = 0;
  bool dead = false;

  _Reel(this.art, this.width, this.step, this.onFrame) {
    _load();
  }

  bool get full => count >= total ~/ step;

  /// Coarse first, so it can be turned at once and only gets smoother.
  Future<void> _load() async {
    for (var s = 24; s >= step; s = s == 3 ? step : s ~/ 2) {
      for (var i = 0; i < total; i += s) {
        if (dead) return;
        if (frames[i] != null) continue;
        try {
          final buffer = await rootBundle.loadBuffer('assets/turn/$art/${i.toString().padLeft(2, '0')}.webp');
          final codec = await ui.instantiateImageCodecWithSize(buffer, getTargetSize: (w, h) => w <= width ? const ui.TargetImageSize() : ui.TargetImageSize(width: width));
          final image = (await codec.getNextFrame()).image;
          codec.dispose();
          if (dead) return image.dispose();
          frames[i] = image;
          count++;
          onFrame();
        } catch (_) {
          return; // the still picture stays
        }
      }
      if (s == step) return;
    }
  }

  /// The loaded picture closest to [degrees].
  ui.Image? at(double degrees) {
    final want = (degrees * total / 360).round() % total;
    for (var d = 0; d <= total ~/ 2; d++) {
      final a = frames[(want + d) % total] ?? frames[(want - d + total) % total];
      if (a != null) return a;
    }
    return null;
  }

  void dispose() {
    dead = true;
    for (final f in frames) {
      f?.dispose();
    }
  }
}

/// A gun to turn with a finger: spins on with a flick, tilts, zooms with two
/// fingers. Only touches on the gun itself are taken, so pushing the page
/// sideways next to it still changes tabs.
class TurnGun extends StatefulWidget {
  final Weapon gun;

  /// The gun's own page: all of the area turns it, and the zoom stays.
  final bool inspect;
  final VoidCallback? onHold;
  const TurnGun(this.gun, {super.key, this.inspect = false, this.onHold});

  @override
  State<TurnGun> createState() => TurnGunState();
}

class TurnGunState extends State<TurnGun> with SingleTickerProviderStateMixin {
  _Reel? _reel;
  late final Ticker _ticker;
  final _paint = ValueNotifier(0);
  Duration _last = Duration.zero;
  final _fingers = <int, Offset>{};
  Timer? _hold;
  double yaw = 0, speed = 0, tilt = 0, zoom = 1;
  double _moved = 0, _pinch = 0, _zoom0 = 1, _time = 0;
  final _trail = <(Duration, double)>[];
  bool _awake = false, _shown = false;
  Size _size = Size.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick)..start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // off while another screen covers this one: a match needs the memory
    _awake = TickerMode.valuesOf(context).enabled;
    if (!_awake) _drop();
  }

  @override
  void didUpdateWidget(TurnGun old) {
    super.didUpdateWidget(old);
    if (old.gun.art != widget.gun.art) {
      _drop();
      yaw = tilt = speed = 0;
      zoom = 1;
      _shown = false;
    }
  }

  @override
  void dispose() {
    _hold?.cancel();
    _ticker.dispose();
    _drop();
    _paint.dispose();
    super.dispose();
  }

  void _drop() {
    _reel?.dispose();
    _reel = null;
  }

  void _open(Size box) {
    if (_reel != null || !_awake || box.isEmpty) return;
    // as sharp as it is drawn, but no larger: 72 pictures take memory
    final wide = math.min(box.width, box.height / (widget.gun.id == 'pistol' ? .723 : .345)) * MediaQuery.devicePixelRatioOf(context);
    _reel = _Reel(widget.gun.art, Settings.saver ? 480 : wide.clamp(480, 960).round(), Settings.saver || MediaQuery.devicePixelRatioOf(context) < 2 ? 2 : 1, () {
      if (!mounted) return;
      // one turn to greet the player, as soon as it can be smooth
      if (!_shown && _reel!.count >= 24) {
        _shown = true;
        if (yaw == 0 && speed == 0 && _fingers.isEmpty) speed = 792;
      }
      _paint.value++;
      if (_reel!.count == 1) setState(() {});
    });
  }

  void _tick(Duration now) {
    final dt = ((now - _last).inMicroseconds / 1e6).clamp(0.0, .05);
    _last = now;
    _time += dt;
    if (_fingers.isEmpty) {
      yaw += speed * dt;
      speed *= math.exp(-2.2 * dt);
      if (speed.abs() < 8) speed = 0;
      tilt *= math.exp(-4 * dt);
      if (!widget.inspect) zoom = 1 + (zoom - 1) * math.exp(-5 * dt);
    }
    _paint.value++;
  }

  void _down(PointerDownEvent e) {
    _fingers[e.pointer] = e.localPosition;
    speed = 0;
    _hold?.cancel();
    if (_fingers.length == 1) {
      _moved = 0;
      _trail.clear();
      if (widget.onHold != null) {
        _hold = Timer(const Duration(milliseconds: 480), () {
          if (!mounted || _moved > 10 || _fingers.length != 1) return;
          _fingers.clear();
          Buzz.click();
          widget.onHold!();
        });
      }
    } else if (_fingers.length == 2) {
      _pinch = _spread;
      _zoom0 = zoom;
    }
  }

  double get _spread {
    final p = _fingers.values.toList();
    return math.max(1, (p[0] - p[1]).distance);
  }

  void _move(PointerMoveEvent e) {
    if (!_fingers.containsKey(e.pointer)) return;
    _fingers[e.pointer] = e.localPosition;
    _moved += e.delta.distance;
    if (_fingers.length == 2) {
      zoom = (_zoom0 * _spread / _pinch).clamp(1.0, widget.inspect ? 3.0 : 1.7);
      return;
    }
    if (_fingers.length > 2) return;
    // a finger across the whole gun turns it half way round
    yaw += e.delta.dx * 200 / math.max(200, _size.width * .8);
    tilt = (tilt - e.delta.dy * .006).clamp(-.55, .55);
    _trail.add((e.timeStamp, yaw));
    if (_trail.length > 6) _trail.removeAt(0);
    if (_moved > 40 && !Settings.turned) Settings.markTurned();
  }

  void _up(PointerEvent e) {
    if (_fingers.remove(e.pointer) == null) return;
    _hold?.cancel();
    if (_fingers.isNotEmpty) return _trail.clear();
    if (_trail.length > 1) {
      final dt = (e.timeStamp - _trail.first.$1).inMicroseconds / 1e6;
      if (dt > 0 && dt < .25) speed = ((_trail.last.$2 - _trail.first.$2) / dt).clamp(-1100.0, 1100.0);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        _size = box.biggest;
        _open(_size);
        final touch = Listener(
          key: const ValueKey('turn'),
          onPointerDown: _down,
          onPointerMove: _move,
          onPointerUp: _up,
          onPointerCancel: _up,
          child: RawGestureDetector(
            behavior: HitTestBehavior.opaque,
            // claims the finger at once, or the page would slide instead
            gestures: {EagerGestureRecognizer: GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(EagerGestureRecognizer.new, (_) {})},
            child: const SizedBox.expand(),
          ),
        );
        return Stack(fit: StackFit.expand, children: [
          IgnorePointer(
            child: _reel == null || _reel!.count == 0
                ? Padding(padding: EdgeInsets.all(_size.width * .03), child: Image.asset(widget.gun.thumb, fit: BoxFit.contain, filterQuality: FilterQuality.medium))
                : CustomPaint(painter: _GunPainter(this, _paint)),
          ),
          widget.inspect ? touch : Center(child: SizedBox(width: _size.width * .8, height: _size.height * .62, child: touch)),
          // says how until the player has turned it once, then opens it close up
          if (widget.onHold != null || !Settings.turned)
            Align(
              alignment: Alignment(0, widget.inspect ? .8 : 1),
              child: Tap(
                onTap: widget.onHold,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(color: const Color(0x8C0B0E12), border: Border.all(color: Colors.white24)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.threesixty, color: kMint, size: 18),
                    const SizedBox(width: 6),
                    Text(t(Settings.turned ? 'inspect' : 'turn_hint'), style: rubik(12)),
                  ]),
                ),
              ),
            ),
        ]);
      });
}

class _GunPainter extends CustomPainter {
  final TurnGunState s;
  _GunPainter(this.s, Listenable tick) : super(repaint: tick);

  @override
  void paint(Canvas canvas, Size size) {
    final im = s._reel?.at(s.yaw);
    if (im == null) return;
    final scale = math.min(size.width / im.width, size.height / im.height), w = im.width * scale, h = im.height * scale;
    final c = size.center(Offset(0, math.sin(s._time * 1.6) * 2.5)), a = s.yaw * math.pi / 180;
    // its shadow on the floor grows and shrinks with the turn
    final wide = w * (.10 + .36 * math.cos(a - .24).abs()) * s.zoom;
    canvas.drawOval(
      Rect.fromCenter(center: Offset(c.dx, c.dy + (h * .5 + 8) * s.zoom), width: wide * 2, height: h * .15),
      Paint()
        ..color = const Color(0x80000000)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, h * .045),
    );
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.transform((Matrix4.identity()
          ..setEntry(3, 2, .0011)
          ..rotateX(s.tilt)
          ..scaleByDouble(s.zoom, s.zoom, 1, 1))
        .storage);
    canvas.drawImageRect(im, Rect.fromLTWH(0, 0, im.width.toDouble(), im.height.toDouble()), Rect.fromCenter(center: Offset.zero, width: w, height: h), Paint()..filterQuality = FilterQuality.medium);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _GunPainter old) => true;
}

/// The gun alone, close up.
class InspectScreen extends StatelessWidget {
  final Weapon gun;
  final Signature? rare;
  const InspectScreen(this.gun, {super.key, this.rare});

  static Future<void> open(BuildContext context, Weapon gun, {Signature? rare}) => Navigator.of(context).push(PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 260),
        pageBuilder: (_, __, ___) => InspectScreen(gun, rare: rare),
        transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
      ));

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.of(context).padding, glow = rare?.color ?? const Color(0xFF9DB4CC);
    Widget fact(String label, String value) => Padding(
          padding: const EdgeInsetsDirectional.only(end: 26),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(label, style: rubik(11, color: Colors.white54, w: FontWeight.w400)),
            Text(value, style: title(22 * Lang.k)),
          ]),
        );
    return Scaffold(
      backgroundColor: kNavyDark,
      body: Stack(fit: StackFit.expand, children: [
        DecoratedBox(decoration: BoxDecoration(gradient: RadialGradient(radius: .85, colors: [Color.lerp(const Color(0xFF2B333D), glow, .22)!, const Color(0xFF14191F), kNavyDark], stops: const [0, .55, 1]))),
        Positioned.fill(left: 20, right: 20, top: 10, bottom: 26, child: TurnGun(gun, inspect: true)),
        Positioned(
          left: 16 + pad.left,
          top: 12 + pad.top,
          child: Row(textDirection: TextDirection.ltr, children: [
            BarIcon(icon: Icons.chevron_left, onTap: () => Navigator.of(context).pop()),
            const SizedBox(width: 14),
            Text(gun.code, style: title(34, color: rare?.color ?? Colors.white)),
          ]),
        ),
        Positioned(
          left: 20 + pad.left,
          right: 20 + pad.right,
          bottom: 14,
          child: IgnorePointer(
            child: Row(children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.bottomStart,
                  child: Row(children: [
                    fact(t('power'), '${gun.damageFor(HitZone.body) * gun.pellets}'),
                    fact(t('fire_rate'), t('per_min', [gun.roundsPerMinute.round()])),
                    fact(t('magazine'), '${gun.mag}'),
                    fact(t('reload_time'), t('secs', [(gun.reloadMs / 1000).toStringAsFixed(1)])),
                  ]),
                ),
              ),
              const Icon(Icons.pinch, color: Colors.white38, size: 22),
              const SizedBox(width: 10),
              const Icon(Icons.threesixty, color: Colors.white38, size: 24),
            ]),
          ),
        ),
      ]),
    );
  }
}
