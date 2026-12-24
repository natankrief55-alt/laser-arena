
import 'package:flutter/material.dart';

import 'alive.dart';
import 'settings.dart';
import 'sfx.dart';

import 'hud.dart';
import 'i18n.dart';
import 'token.dart';
import 'wallet.dart';

// Menu palette: gun steel and dark glass over photographs, few sober accents.
const kNavy = Color(0xFF11151B);
const kNavyDark = Color(0xFF0B0E12);
const kPanel = Color(0xE6191F27);
const kPanelHi = Color(0xFF2E3742);
const kBlue = Color(0xFF3E6FA8);
const kGo = Color(0xFF4E7A3A);
const kMint = Color(0xFFC9D3A8);
const kRed = Color(0xFFB23A34);

TextStyle title(double size, {Color color = Colors.white}) => teko(size, color: color).copyWith(fontStyle: FontStyle.italic, height: 1.0, letterSpacing: 0.5);

/// The photographed depot behind every menu. [dim] darkens it for pages full
/// of text.
class ArenaBackground extends StatelessWidget {
  final Widget? child;
  final double dim;

  /// The lobby's pages: the depot is alive and moves with them.
  final PageController? pages;
  const ArenaBackground({super.key, this.child, this.dim = 0, this.pages});

  @override
  Widget build(BuildContext context) {
    return Stack(fit: StackFit.expand, children: [
      const ColoredBox(color: kNavyDark),
      pages != null ? LiveDepot(pages!) : Image.asset('assets/menu/home.webp', fit: BoxFit.cover, filterQuality: FilterQuality.medium),
      const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xB3080A0D), Color(0x26080A0D), Color(0x33080A0D), Color(0xCC080A0D)], stops: [0, .28, .62, 1]),
        ),
      ),
      AnimatedContainer(duration: const Duration(milliseconds: 260), color: Color.fromRGBO(8, 10, 13, dim)),
      if (child != null) child!,
    ]);
  }
}

/// Big parallelogram call-to-action button.
/// Anything pressable in the menus: gives under the finger and clicks like a
/// real switch.
class Tap extends StatefulWidget {
  final VoidCallback? onTap;
  final Widget child;
  const Tap({super.key, required this.onTap, required this.child});

  static void click() => Sfx.instance.play('ui_tap', volume: .55);

  @override
  State<Tap> createState() => _TapState();
}

class _TapState extends State<Tap> {
  bool _down = false;

  void _press(bool v) => mounted && v != _down ? setState(() => _down = v) : null;

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: widget.onTap == null ? null : (_) => _press(true),
        onTapCancel: () => _press(false),
        onTapUp: (_) => _press(false),
        onTap: widget.onTap == null
            ? null
            : () {
                Tap.click();
                widget.onTap!();
              },
        child: AnimatedScale(scale: _down ? .955 : 1, duration: const Duration(milliseconds: 90), child: widget.child),
      );
}

/// On/off switch and level for one background sound.
class SoundRow extends StatelessWidget {
  final String label;
  final bool on;
  final double level;
  final ValueChanged<bool> onSwitch;
  final ValueChanged<double> onLevel;
  const SoundRow({super.key, required this.label, required this.on, required this.level, required this.onSwitch, required this.onLevel});

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(flex: 5, child: Text(label, style: rubik(15))),
        Expanded(flex: 6, child: Slider(value: level, onChanged: on ? onLevel : null, onChangeEnd: (_) => Settings.save())),
        Switch(
          value: on,
          onChanged: (v) {
            Tap.click();
            onSwitch(v);
            Settings.save();
          },
        ),
      ]);
}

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
    return Tap(
      onTap: onTap,
      child: CustomPaint(
        painter: _SlantPainter(enabled ? color : const Color(0xFF34465F)),
        child: SizedBox(
          height: height,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, textAlign: TextAlign.center, style: title(fontSize * Lang.k, color: enabled ? textColor : Colors.white38))),
            ),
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
      ..color = const Color(0x99000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8));
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color.lerp(color, Colors.white, 0.07)!, color, Color.lerp(color, Colors.black, 0.28)!],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(path, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0x33FFFFFF));
    canvas.drawLine(const Offset(0, .5), Offset(size.width, .5), Paint()..color = const Color(0x4DFFFFFF));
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
    return CustomPaint(size: Size.square(size), painter: const TokenPainter());
  }
}

class CoinChip extends StatelessWidget {
  final VoidCallback? onAdd;
  const CoinChip({super.key, this.onAdd});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: Wallet.coins,
      builder: (_, v, __) => Tap(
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
    return Tap(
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
        child: Text(text, style: title(13 * Lang.k)),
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
          Text(label, style: teko(12 * Lang.k, color: Colors.white60, w: FontWeight.w500)),
          const Spacer(),
          Text(value, style: title(15 * Lang.k)),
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
                color: i < on ? const Color(0xFFE6E2D3) : const Color(0x33FFFFFF),
              ),
          ]);
        }),
      ]),
    );
  }
}

/// A dark steel plate, or a photograph when [image] is given. The first of
/// [colors] marks it with a thin line at the bottom.
class GlossCard extends StatelessWidget {
  final List<Color> colors;
  final Widget child;
  final String? image;
  final bool selected;
  final EdgeInsets padding;
  const GlossCard({super.key, required this.colors, required this.child, this.image, this.selected = false, this.padding = EdgeInsets.zero});

  @override
  Widget build(BuildContext context) {
    final mark = Color.lerp(colors.first, const Color(0xFF8A8F96), .25)!;
    return Container(
      foregroundDecoration: BoxDecoration(border: Border.all(color: selected ? const Color(0xFFE9C46A) : const Color(0x33FFFFFF), width: selected ? 2 : 1)),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color.lerp(const Color(0xF0262D36), colors.first, .07)!, Color.lerp(const Color(0xF0141920), colors.last, .07)!],
        ),
        image: image == null ? null : DecorationImage(image: AssetImage(image!), fit: BoxFit.cover, filterQuality: FilterQuality.medium),
        boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 14, offset: Offset(0, 5))],
      ),
      child: Stack(fit: StackFit.passthrough, children: [
        Padding(padding: padding, child: child),
        Positioned(left: 0, right: 0, bottom: 0, height: 3, child: ColoredBox(color: mark)),
      ]),
    );
  }
}

/// A season frame around a player's card or name, seen by everyone.
class CardFrame extends StatelessWidget {
  final String id;
  final Widget child;
  const CardFrame(this.id, {super.key, required this.child});

  @override
  Widget build(BuildContext context) => Settings.frames.contains(id) ? CustomPaint(foregroundPainter: _FramePainter(id), child: child) : child;
}

class _FramePainter extends CustomPainter {
  final String id;
  const _FramePainter(this.id);

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size, small = size.height < 60, gold = id == 'gold';
    final wide = small ? 2.0 : 4.0, base = gold ? const Color(0xFFFFC44D) : const Color(0xFF8CFF2E);
    canvas.drawRect(r, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = wide * 1.6
      ..color = base.withValues(alpha: .5)
      ..maskFilter = MaskFilter.blur(BlurStyle.outer, wide * 2));
    canvas.drawRect(r, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = wide
      ..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: gold
          ? const [Color(0xFFFFF3C4), Color(0xFFB8741A), Color(0xFFFFD978), Color(0xFF8A5210), Color(0xFFFFE9A8)]
          : const [Color(0xFFDCFF9A), Color(0xFF4FA80E), Color(0xFFA6FF3C), Color(0xFF2F6E08), Color(0xFFC8FF6E)]).createShader(r));
    if (gold) {
      // bevelled corners and a fine inner line
      if (!small) {
        canvas.drawRect(r.deflate(7), Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = base.withValues(alpha: .6));
      }
      final s = small ? 6.0 : 15.0, fill = Paint()..color = const Color(0xFFFFDF8A);
      for (final (c, dx, dy) in [(r.topLeft, 1, 1), (r.topRight, -1, 1), (r.bottomLeft, 1, -1), (r.bottomRight, -1, -1)]) {
        canvas.drawPath(Path()
          ..moveTo(c.dx - 2 * dx, c.dy - 2 * dy)
          ..lineTo(c.dx + s * dx, c.dy - 2 * dy)
          ..lineTo(c.dx - 2 * dx, c.dy + s * dy)
          ..close(), fill);
      }
      return;
    }
    // acid running down from the top edge
    var seed = 7;
    for (var x = 5.0; x < size.width - 4; x += small ? 9 : 13) {
      seed = (seed * 31 + 11) % 97;
      final len = (small ? 5.0 : 18.0) * (.25 + seed / 97), w = small ? 2.4 : 5.0;
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, -1, w, len), Radius.circular(w / 2)), Paint()..color = const Color(0xFF8CF02E));
      canvas.drawCircle(Offset(x + w / 2, len - 1), w * .68, Paint()..color = const Color(0xFFB9FF5C));
    }
  }

  @override
  bool shouldRepaint(covariant _FramePainter old) => old.id != id;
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
