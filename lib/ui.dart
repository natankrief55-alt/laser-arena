import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'hud.dart';
import 'wallet.dart';

// Menu palette: deep navy, bright blue accents, green for go.
const kNavy = Color(0xFF0E2350);
const kNavyDark = Color(0xFF0A1730);
const kPanel = Color(0xFF1A2D49);
const kPanelHi = Color(0xFF243B5E);
const kBlue = Color(0xFF2E6BFF);
const kGo = Color(0xFF1FA24F);
const kMint = Color(0xFF3CF2A3);
const kRed = Color(0xFFE8344A);

TextStyle title(double size, {Color color = Colors.white}) => teko(size, color: color).copyWith(fontStyle: FontStyle.italic, height: 1.0, letterSpacing: 0.5);

/// Night city skyline + diagonal light, behind every menu.
class ArenaBackground extends StatelessWidget {
  final Widget? child;
  const ArenaBackground({super.key, this.child});

  @override
  Widget build(BuildContext context) {
    return Stack(fit: StackFit.expand, children: [
      const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF0B1E46), Color(0xFF173A80), Color(0xFF2A4C93), Color(0xFF5A4C7A)],
            stops: [0, 0.55, 0.8, 1],
          ),
        ),
      ),
      CustomPaint(painter: _SkylinePainter()),
      const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment(-1, -0.2),
            end: Alignment(1, 0.4),
            colors: [Color(0x00FFFFFF), Color(0x14FFFFFF), Color(0x00FFFFFF), Color(0x0FFFFFFF), Color(0x00FFFFFF)],
            stops: [0.25, 0.42, 0.5, 0.62, 0.7],
          ),
        ),
      ),
      if (child != null) child!,
    ]);
  }
}

class _SkylinePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rng = math.Random(7);
    void layer(double base, double maxH, Color c, double minW, double maxW, bool windows) {
      var x = -10.0;
      while (x < size.width + 10) {
        final w = minW + rng.nextDouble() * (maxW - minW);
        final h = maxH * (0.35 + rng.nextDouble() * 0.65);
        final r = Rect.fromLTWH(x, size.height * base - h, w, h + size.height);
        canvas.drawRect(r, Paint()..color = c);
        if (rng.nextDouble() < 0.3) {
          canvas.drawRect(Rect.fromLTWH(x + w * 0.4, r.top - h * 0.15, w * 0.12, h * 0.15), Paint()..color = c);
        }
        if (windows) {
          final wp = Paint()..color = const Color(0x55FFC870);
          for (var yy = r.top + 6; yy < size.height * base - 4; yy += 7) {
            for (var xx = x + 3; xx < x + w - 4; xx += 6) {
              if (rng.nextDouble() < 0.08) canvas.drawRect(Rect.fromLTWH(xx, yy, 2.2, 2.6), wp);
            }
          }
        }
        x += w + rng.nextDouble() * 4;
      }
    }

    layer(0.86, size.height * 0.38, const Color(0xFF213E7A), 18, 46, false);
    layer(0.93, size.height * 0.3, const Color(0xFF16305F), 22, 60, true);
    layer(1.0, size.height * 0.2, const Color(0xFF0E2046), 30, 80, true);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Big parallelogram call-to-action button.
class SlantButton extends StatelessWidget {
  final String label;
  final Color color;
  final Color textColor;
  final VoidCallback? onTap;
  final double height;
  final double fontSize;
  const SlantButton({super.key, required this.label, required this.color, this.textColor = Colors.white, this.onTap, this.height = 46, this.fontSize = 22});

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return GestureDetector(
      onTap: onTap,
      child: CustomPaint(
        painter: _SlantPainter(enabled ? color : const Color(0xFF34465F)),
        child: SizedBox(
          height: height,
          child: Center(
            child: Text(label, textAlign: TextAlign.center, style: title(fontSize, color: enabled ? textColor : Colors.white38)),
          ),
        ),
      ),
    );
  }
}

class _SlantPainter extends CustomPainter {
  final Color color;
  _SlantPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final cut = size.height * 0.32;
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height - cut)
      ..lineTo(size.width - cut, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(path.shift(const Offset(0, 4)), Paint()
      ..color = color.withValues(alpha: 0.45)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10));
    canvas.drawPath(path.shift(const Offset(0, 3)), Paint()..color = const Color(0x55000000));
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color.lerp(color, Colors.white, 0.12)!, color, Color.lerp(color, Colors.black, 0.15)!],
        ).createShader(Offset.zero & size),
    );
    canvas.save();
    canvas.clipPath(path);
    final sp = Paint()
      ..color = const Color(0x12FFFFFF)
      ..strokeWidth = 5;
    for (var x = -size.height; x < size.width; x += 13) {
      canvas.drawLine(Offset(x, size.height), Offset(x + size.height * 0.7, 0), sp);
    }
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, size.height * 0.5),
      Paint()
        ..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x40FFFFFF), Color(0x05FFFFFF)])
            .createShader(Rect.fromLTWH(0, 0, size.width, size.height * 0.5)),
    );
    canvas.restore();
    canvas.drawPath(path, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = const Color(0x55FFFFFF));
    canvas.drawLine(const Offset(0, 1), Offset(size.width, 1), Paint()..color = const Color(0x66FFFFFF));
  }

  @override
  bool shouldRepaint(covariant _SlantPainter old) => old.color != color;
}

/// Blue "L" coin.
class CoinIcon extends StatelessWidget {
  final double size;
  const CoinIcon({super.key, this.size = 18});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const RadialGradient(center: Alignment(-0.3, -0.4), colors: [Color(0xFF6C9BFF), Color(0xFF2448E0), Color(0xFF16309E)]),
        border: Border.all(color: Colors.white, width: size * 0.07),
      ),
      alignment: Alignment.center,
      child: Text('L', style: title(size * 0.8)),
    );
  }
}

class CoinChip extends StatelessWidget {
  final VoidCallback? onAdd;
  const CoinChip({super.key, this.onAdd});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: Wallet.coins,
      builder: (_, v, __) => GestureDetector(
        onTap: onAdd,
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(color: const Color(0x55000000), borderRadius: BorderRadius.circular(4), border: Border.all(color: const Color(0x22FFFFFF))),
          child: Row(mainAxisSize: MainAxisSize.min, textDirection: TextDirection.ltr, children: [
            const CoinIcon(size: 18),
            const SizedBox(width: 6),
            Text(_fmt(v), style: title(18)),
            const SizedBox(width: 6),
            const Icon(Icons.add, size: 16, color: kMint),
          ]),
        ),
      ),
    );
  }
}

String _fmt(int v) {
  final s = v.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

String fmtNum(int v) => _fmt(v);

/// Square icon button used in the top bar.
class BarIcon extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final Color color;
  const BarIcon({super.key, required this.icon, required this.onTap, this.color = Colors.white70});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 32,
        height: 30,
        decoration: BoxDecoration(color: const Color(0x55000000), borderRadius: BorderRadius.circular(4), border: Border.all(color: const Color(0x22FFFFFF))),
        child: Directionality(textDirection: TextDirection.ltr, child: Icon(icon, size: 18, color: color)),
      ),
    );
  }
}

/// Little tag like "RARE" / "LIMITED TIME".
class Tag extends StatelessWidget {
  final String text;
  final Color color;
  const Tag(this.text, {super.key, this.color = kRed});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(8, 1, 10, 1),
        decoration: BoxDecoration(color: color),
        child: Text(text, style: title(13)),
      );
}

/// Stat line with a dashed bar, as on the weapon screen.
class StatBar extends StatelessWidget {
  final String label;
  final String value;
  final double v;
  const StatBar(this.label, this.value, this.v, {super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(textDirection: TextDirection.ltr, children: [
          Text(label, style: teko(12, color: Colors.white60, w: FontWeight.w500)),
          const Spacer(),
          Text(value, style: title(15)),
        ]),
        const SizedBox(height: 2),
        LayoutBuilder(builder: (_, b) {
          const n = 22;
          final on = (v.clamp(0.0, 1.0) * n).round();
          return Row(textDirection: TextDirection.ltr, children: [
            for (var i = 0; i < n; i++)
              Container(
                width: (b.maxWidth - n * 2) / n,
                height: 3,
                margin: const EdgeInsets.only(right: 2),
                color: i < on ? const Color(0xFF7FD8FF) : const Color(0x33FFFFFF),
              ),
          ]);
        }),
      ]),
    );
  }
}

/// Diagonal light stripes + gloss used on cards and buttons.
class StripesPainter extends CustomPainter {
  final double alpha;
  final double spacing;
  StripesPainter({this.alpha = 0.07, this.spacing = 14});

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Colors.white.withValues(alpha: alpha)
      ..strokeWidth = spacing * 0.35;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (var x = -size.height; x < size.width + size.height; x += spacing) {
      canvas.drawLine(Offset(x, size.height), Offset(x + size.height * 0.7, 0), p);
    }
    // gloss on the top half
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, size.height * 0.45),
      Paint()
        ..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x33FFFFFF), Color(0x00FFFFFF)])
            .createShader(Rect.fromLTWH(0, 0, size.width, size.height * 0.45)),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant StripesPainter old) => false;
}

/// A premium card: colour gradient, stripes, gloss, light edge, glow.
class GlossCard extends StatelessWidget {
  final List<Color> colors;
  final Widget child;
  final Color? glow;
  final double skew;
  final bool selected;
  final EdgeInsets padding;
  const GlossCard({super.key, required this.colors, required this.child, this.glow, this.skew = -0.1, this.selected = false, this.padding = EdgeInsets.zero});

  @override
  Widget build(BuildContext context) {
    return Transform(
      alignment: Alignment.center,
      transform: Matrix4.skewX(skew),
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
          border: Border.all(color: selected ? const Color(0xFFFFD34D) : Colors.white.withValues(alpha: 0.28), width: selected ? 2.4 : 1.2),
          boxShadow: [
            BoxShadow(color: (glow ?? colors.first).withValues(alpha: selected ? 0.6 : 0.35), blurRadius: selected ? 22 : 14, spreadRadius: -2),
            const BoxShadow(color: Color(0x66000000), blurRadius: 8, offset: Offset(0, 4)),
          ],
        ),
        child: Stack(fit: StackFit.passthrough, children: [
          Positioned.fill(child: CustomPaint(painter: StripesPainter())),
          Transform(alignment: Alignment.center, transform: Matrix4.skewX(-skew), child: Padding(padding: padding, child: child)),
        ]),
      ),
    );
  }
}

/// Big outlined italic number, like "01" on the lobby cards.
class SlotNumber extends StatelessWidget {
  final String text;
  final double size;
  final Color color;
  const SlotNumber(this.text, {super.key, this.size = 44, this.color = Colors.white});

  @override
  Widget build(BuildContext context) {
    final base = teko(size).copyWith(fontStyle: FontStyle.italic, height: 1, letterSpacing: -1);
    return Stack(children: [
      Text(text, style: base.copyWith(foreground: Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..color = const Color(0xFF0B1636))),
      Text(text, style: base.copyWith(color: color, shadows: const [Shadow(color: Color(0x88000000), blurRadius: 6, offset: Offset(2, 2))])),
    ]);
  }
}
