import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'weapons.dart';

const kHudWhite = Color(0xFFF2F5F7);
const kHudDim = Color(0x99F2F5F7);
const kHudRed = Color(0xFFFF3B47);
const kHudGreen = Color(0xFF5CFF8A);
const kHudGold = Color(0xFFFFC44D);

TextStyle teko(double size, {Color color = kHudWhite, FontWeight w = FontWeight.w700}) => TextStyle(
      fontFamily: 'Teko',
      fontFamilyFallback: const ['Rubik'],
      fontSize: size,
      fontWeight: w,
      color: color,
      height: 0.9,
      shadows: const [Shadow(color: Color(0xAA000000), blurRadius: 6)],
    );

TextStyle rubik(double size, {Color color = kHudWhite, FontWeight w = FontWeight.w700}) => TextStyle(
      fontFamily: 'Rubik',
      fontSize: size,
      fontWeight: w,
      color: color,
      shadows: const [Shadow(color: Color(0xAA000000), blurRadius: 6)],
    );

/// Horizon level line that stays level with the real world as the phone
/// rolls; turns green when the phone is held straight.
class LevelPainter extends CustomPainter {
  final double roll;
  LevelPainter(this.roll);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final deg = roll * 180 / math.pi;
    final level = deg.abs() < 1.5;
    final col = level ? kHudGreen : kHudWhite;
    final half = size.width * 0.2;
    final gap = 70.0;

    // fixed reference marks (phone frame)
    final ref = Paint()
      ..color = kHudDim
      ..strokeWidth = 2;
    canvas.drawLine(c.translate(-half - 26, 0), c.translate(-half - 8, 0), ref);
    canvas.drawLine(c.translate(half + 8, 0), c.translate(half + 26, 0), ref);

    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(roll);
    final p = Paint()
      ..color = col.withValues(alpha: level ? 0.45 : 0.6)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(-half, 0), Offset(-gap, 0), p);
    canvas.drawLine(Offset(gap, 0), Offset(half, 0), p);
    // ticks along the line
    for (var i = 1; i <= 4; i++) {
      final x = gap + (half - gap) * i / 4;
      final h = i == 4 ? 10.0 : 5.0;
      canvas.drawLine(Offset(x, -h), Offset(x, h), p..strokeWidth = 1.5);
      canvas.drawLine(Offset(-x, -h), Offset(-x, h), p);
    }
    canvas.restore();

    // degree readout
    if (level) return;
    final tp = TextPainter(
      text: TextSpan(text: '${deg.abs().toStringAsFixed(0)}°', style: teko(18, color: col)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, c.translate(half + 34, -tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant LevelPainter old) => (old.roll - roll).abs() > 0.002;
}

/// COD-style compass tape across the top of the screen.
class CompassPainter extends CustomPainter {
  final double heading;
  CompassPainter(this.heading);

  static const _names = {0: 'N', 45: 'NE', 90: 'E', 135: 'SE', 180: 'S', 225: 'SW', 270: 'W', 315: 'NW'};

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, cx = w / 2;
    const span = 120.0; // degrees visible
    final pxPerDeg = w / span;
    final p = Paint()
      ..color = kHudDim
      ..strokeWidth = 1.5;
    final start = (heading - span / 2).floor();
    for (var d = start; d <= heading + span / 2; d++) {
      if (d % 5 != 0) continue;
      final x = cx + (d - heading) * pxPerDeg;
      final fade = 1 - ((x - cx).abs() / cx).clamp(0.0, 1.0);
      final n = ((d % 360) + 360) % 360;
      final major = n % 45 == 0;
      p.color = kHudWhite.withValues(alpha: (major ? 0.9 : 0.45) * fade);
      canvas.drawLine(Offset(x, size.height - (major ? 12 : (n % 15 == 0 ? 8 : 4))), Offset(x, size.height), p);
      if (major) {
        final tp = TextPainter(
          text: TextSpan(text: _names[n], style: teko(n % 90 == 0 ? 24 : 18, color: kHudWhite.withValues(alpha: fade))),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x - tp.width / 2, 0));
      }
    }
    // centre marker
    final m = Paint()..color = kHudGold;
    final path = Path()
      ..moveTo(cx - 6, size.height + 8)
      ..lineTo(cx + 6, size.height + 8)
      ..lineTo(cx, size.height + 1)
      ..close();
    canvas.drawPath(path, m);
  }

  @override
  bool shouldRepaint(covariant CompassPainter old) => (old.heading - heading).abs() > 0.2;
}

/// Four-line dynamic crosshair: opens up while firing, red on a target.
class CrosshairPainter extends CustomPainter {
  final double spread; // px
  final bool locked;
  final bool ads;
  CrosshairPainter({required this.spread, required this.locked, required this.ads});

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final col = locked ? kHudRed : kHudWhite;
    final shadow = Paint()
      ..color = const Color(0x88000000)
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round;
    final p = Paint()
      ..color = col
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    final g = (ads ? 4.0 : 10.0) + spread;
    final l = ads ? 7.0 : 11.0;
    for (final d in const [Offset(1, 0), Offset(-1, 0), Offset(0, 1), Offset(0, -1)]) {
      final a = c + d * g, b = c + d * (g + l);
      canvas.drawLine(a, b, shadow);
      canvas.drawLine(a, b, p);
    }
    canvas.drawCircle(c, 2.6, Paint()..color = const Color(0x88000000));
    canvas.drawCircle(c, 1.8, Paint()..color = col);
  }

  @override
  bool shouldRepaint(covariant CrosshairPainter old) =>
      old.spread != spread || old.locked != locked || old.ads != ads;
}

class HitMarkerPainter extends CustomPainter {
  final Color color;
  final double t; // 0..1 progress
  HitMarkerPainter(this.color, this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final s = 1 + (1 - t) * 0.4;
    final p = Paint()
      ..color = color.withValues(alpha: 1 - t)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (final d in const [Offset(1, 1), Offset(-1, 1), Offset(1, -1), Offset(-1, -1)]) {
      canvas.drawLine(c + d * 7 * s, c + d * 17 * s, p);
    }
  }

  @override
  bool shouldRepaint(covariant HitMarkerPainter old) => true;
}

/// Ammo readout, bottom right, COD-mobile style.
class AmmoPanel extends StatelessWidget {
  final Weapon weapon;
  final int ammo;
  final int reserve;
  final bool reloading;
  const AmmoPanel({super.key, required this.weapon, required this.ammo, required this.reserve, required this.reloading});

  @override
  Widget build(BuildContext context) {
    final low = ammo <= (weapon.mag / 4).ceil();
    final pips = math.min(weapon.mag, 30);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          textDirection: TextDirection.ltr,
          children: [
            Text('$ammo', style: teko(44, color: low ? kHudRed : kHudWhite)),
            const SizedBox(width: 6),
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text('/ $reserve', style: teko(22, color: kHudDim, w: FontWeight.w500)),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisSize: MainAxisSize.min,
          textDirection: TextDirection.ltr,
          children: [
            for (var i = 0; i < pips; i++)
              Container(
                width: weapon.mag > 15 ? 3 : 5,
                height: 9,
                margin: const EdgeInsets.only(right: 2),
                color: i < (ammo * pips / weapon.mag).round() ? (low ? kHudRed : kHudWhite) : const Color(0x33FFFFFF),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(reloading ? 'RELOADING' : weapon.code, style: teko(18, color: reloading ? kHudGold : kHudDim, w: FontWeight.w500)),
      ],
    );
  }
}

/// Health bar, segmented, bottom left.
class HealthPanel extends StatelessWidget {
  final double hp;
  final String name;
  const HealthPanel({super.key, required this.hp, required this.name});

  @override
  Widget build(BuildContext context) {
    const segs = 10;
    final col = hp > 50 ? kHudWhite : (hp > 25 ? kHudGold : kHudRed);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(name, style: rubik(14, color: kHudDim, w: FontWeight.w400)),
        const SizedBox(height: 4),
        Row(
          mainAxisSize: MainAxisSize.min,
          textDirection: TextDirection.ltr,
          children: [
            const Icon(Icons.add, color: kHudWhite, size: 20, shadows: [Shadow(blurRadius: 6)]),
            const SizedBox(width: 4),
            for (var i = 0; i < segs; i++)
              Container(
                width: 17,
                height: 9,
                margin: const EdgeInsets.only(right: 3),
                decoration: BoxDecoration(
                  color: hp >= (i + 1) * 100 / segs ? col : const Color(0x33FFFFFF),
                  boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 4)],
                ),
              ),
            const SizedBox(width: 6),
            Text('${hp.round()}', style: teko(26, color: col)),
          ],
        ),
      ],
    );
  }
}

/// Round translucent action button with a press state.
class HudButton extends StatefulWidget {
  final double size;
  final Widget child;
  final VoidCallback? onDown;
  final VoidCallback? onUp;
  final VoidCallback? onTap;
  final Color ring;
  final bool active;
  const HudButton({
    super.key,
    required this.size,
    required this.child,
    this.onDown,
    this.onUp,
    this.onTap,
    this.ring = const Color(0x88FFFFFF),
    this.active = false,
  });

  @override
  State<HudButton> createState() => _HudButtonState();
}

class _HudButtonState extends State<HudButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final on = _down || widget.active;
    return Listener(
      onPointerDown: (_) {
        setState(() => _down = true);
        widget.onDown?.call();
      },
      onPointerUp: (_) {
        setState(() => _down = false);
        widget.onUp?.call();
        widget.onTap?.call();
      },
      onPointerCancel: (_) {
        setState(() => _down = false);
        widget.onUp?.call();
      },
      child: AnimatedScale(
        scale: _down ? 0.92 : 1,
        duration: const Duration(milliseconds: 70),
        child: Container(
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: on ? const Color(0x55FFFFFF) : const Color(0x33000000),
            border: Border.all(color: on ? kHudWhite : widget.ring, width: 2),
            boxShadow: const [BoxShadow(color: Color(0x44000000), blurRadius: 8)],
          ),
          alignment: Alignment.center,
          padding: const EdgeInsets.all(5),
          child: FittedBox(fit: BoxFit.scaleDown, child: widget.child),
        ),
      ),
    );
  }
}

/// Bullet icon used on the fire button.
class BulletIcon extends StatelessWidget {
  final double size;
  const BulletIcon({super.key, required this.size});

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size(size, size), painter: _BulletPainter());
}

class _BulletPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width * 0.32, h = s.height * 0.8;
    final x = (s.width - w) / 2, y = (s.height - h) / 2;
    final p = Paint()..color = kHudWhite;
    final tip = Path()
      ..moveTo(x, y + h * 0.38)
      ..quadraticBezierTo(x + w / 2, y - h * 0.05, x + w, y + h * 0.38)
      ..close();
    canvas.drawPath(tip, p);
    canvas.drawRect(Rect.fromLTWH(x, y + h * 0.42, w, h * 0.5), p);
    canvas.drawRect(Rect.fromLTWH(x - 2, y + h * 0.94, w + 4, h * 0.06), p);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
