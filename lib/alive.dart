import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'settings.dart';

/// The depot of the lobby, alive: it slides with the pages, light falls from
/// the windows and dust floats in it.
class LiveDepot extends StatefulWidget {
  /// Where the pages are, 0 to 3, also between two of them.
  final PageController pages;
  const LiveDepot(this.pages, {super.key});

  @override
  State<LiveDepot> createState() => _LiveDepotState();
}

class _LiveDepotState extends State<LiveDepot> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 120));

  @override
  void initState() {
    super.initState();
    if (!Settings.saver) _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        AnimatedBuilder(
          animation: Listenable.merge([_c, widget.pages]),
          builder: (_, child) {
            final p = widget.pages.hasClients && widget.pages.position.hasContentDimensions ? widget.pages.page ?? 0 : 0.0, a = _c.value * math.pi * 2;
            return LayoutBuilder(
              builder: (_, box) => Transform.translate(
                offset: Offset(box.maxWidth * (.045 - .03 * p + .008 * math.sin(a * 5)), box.maxHeight * .012 * math.sin(a * 4)),
                child: Transform.scale(scale: 1.13, child: child),
              ),
            );
          },
          child: Image.asset('assets/menu/home.webp', fit: BoxFit.cover, filterQuality: FilterQuality.medium),
        ),
        if (!Settings.saver) RepaintBoundary(child: CustomPaint(painter: LightDust(_c))),
      ]);
}

class LightDust extends CustomPainter {
  final Animation<double> c;
  LightDust(this.c) : super(repaint: c);

  @override
  void paint(Canvas canvas, Size size) {
    final t = c.value * 120, w = size.width, h = size.height;
    // shafts of light from the panes of the high windows, each on its own
    for (final (i, (x, wide, lean, k)) in const [
      (.035, .030, .17, .50), (.085, .018, .18, .38), (.125, .034, .19, .55), (.205, .020, .21, .36), (.245, .030, .22, .48), (.315, .018, .23, .34), //
      (.715, .026, -.15, .40), (.765, .036, -.16, .52), (.845, .020, -.18, .38), (.895, .034, -.19, .55), (.955, .022, -.20, .40),
    ].indexed) {
      final a = k * (.62 + .38 * math.sin(t * (.31 + .07 * (i % 4)) + i * 1.9)), top = Offset(w * x, h * .13), end = Offset(w * (x + lean), h * .92);
      canvas.drawPath(
        Path()
          ..moveTo(top.dx, top.dy)
          ..lineTo(top.dx + w * wide, top.dy)
          ..lineTo(end.dx + w * wide * 2.2, end.dy)
          ..lineTo(end.dx, end.dy)
          ..close(),
        Paint()
          ..blendMode = BlendMode.plus
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4)
          ..shader = ui.Gradient.linear(top, end, [Color.fromRGBO(200, 222, 245, a), Color.fromRGBO(200, 222, 245, a * .35), const Color(0x00C8DEF5)], const [0, .45, 1]),
      );
    }
    final rnd = math.Random(3), dot = Paint()..blendMode = BlendMode.plus;
    for (var i = 0; i < 46; i++) {
      final depth = .4 + rnd.nextDouble() * .6, x0 = rnd.nextDouble(), y0 = rnd.nextDouble(), v = .010 + rnd.nextDouble() * .014, ph = rnd.nextDouble() * 6;
      final x = (x0 + t * v * depth + .012 * math.sin(t * .6 + ph)) % 1.0, y = (y0 - t * v * .45 + .015 * math.sin(t * .4 + ph)) % 1.0;
      dot.color = Color.fromRGBO(225, 235, 245, .42 * depth * math.sin(x * math.pi) * (.6 + .4 * math.sin(t * 1.3 + ph)));
      canvas.drawCircle(Offset(x * w, y * h), 1.7 * depth, dot);
    }
  }

  @override
  bool shouldRepaint(covariant LightDust old) => false;
}

/// A glint that runs over [child] every few seconds.
class Shine extends StatefulWidget {
  final Widget child;
  final double delay; // seconds, so neighbours follow each other
  final double strength;
  const Shine({super.key, required this.child, this.delay = 0, this.strength = .3});

  @override
  State<Shine> createState() => _ShineState();
}

class _ShineState extends State<Shine> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 4200));

  @override
  void initState() {
    super.initState();
    if (!Settings.saver) _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(foregroundPainter: _ShinePainter(_c, widget.delay / 4.2, widget.strength), child: widget.child);
}

class _ShinePainter extends CustomPainter {
  final Animation<double> c;
  final double delay, strength;
  _ShinePainter(this.c, this.delay, this.strength) : super(repaint: c);

  @override
  void paint(Canvas canvas, Size size) {
    if (!c.isAnimating) return;
    final k = ((c.value - delay) % 1.0) / .22;
    if (k >= 1) return;
    final band = size.height * .7 + 24, x = -band * 2 + (size.width + band * 3) * Curves.easeInOut.transform(k);
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.linear(Offset(x, 0), Offset(x + band, band * .45), [const Color(0x00FFFFFF), Color.fromRGBO(255, 255, 255, strength), const Color(0x00FFFFFF)], const [0, .5, 1]),
    );
  }

  @override
  bool shouldRepaint(covariant _ShinePainter old) => old.delay != delay;
}

/// Slides into its place once, when the page opens.
class SlideIn extends StatelessWidget {
  final Offset from;
  final int ms; // later pieces take longer
  final Widget child;
  const SlideIn({super.key, required this.from, this.ms = 420, required this.child});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: Duration(milliseconds: ms),
        curve: Curves.easeOutCubic,
        builder: (_, k, child) => Opacity(opacity: k, child: Transform.translate(offset: from * (1 - k), child: child)),
        child: child,
      );
}

/// Red mark on something that waits for the player; [text] may be a number.
class Badge2 extends StatelessWidget {
  final Widget child;
  final bool on;
  final String text;
  const Badge2({super.key, required this.child, required this.on, this.text = ''});

  @override
  Widget build(BuildContext context) => Stack(clipBehavior: Clip.none, children: [
        child,
        if (on)
          Positioned(
            right: text.isEmpty ? -7 : -8,
            top: text.isEmpty ? -4 : -6,
            child: IgnorePointer(
              child: Container(
                constraints: BoxConstraints(minWidth: text.isEmpty ? 10 : 15),
                height: text.isEmpty ? 10 : 15,
                padding: EdgeInsets.symmetric(horizontal: text.isEmpty ? 0 : 4),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: const Color(0xFFE0342C), borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.white70, width: 1)),
                child: text.isEmpty ? null : Text(text, style: const TextStyle(fontFamily: 'Rubik', fontWeight: FontWeight.w700, fontSize: 9, height: 1, color: Colors.white)),
              ),
            ),
          ),
      ]);
}
