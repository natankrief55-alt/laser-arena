import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'gear.dart';
import 'hud.dart';
import 'i18n.dart';
import 'season.dart';
import 'settings.dart';
import 'sfx.dart';
import 'ui.dart';

const _green = Color(0xFF8CFF2E), _gold = Color(0xFFFFC44D);

/// What a reward looks like.
class PrizePicture extends StatelessWidget {
  final Prize p;
  const PrizePicture(this.p, {super.key});

  @override
  Widget build(BuildContext context) => switch (p.kind) {
        PrizeKind.coins => const FittedBox(child: Padding(padding: EdgeInsets.all(5), child: CoinIcon(size: 40))),
        PrizeKind.gear => Image.asset(p.gear.image, fit: BoxFit.contain, filterQuality: FilterQuality.medium),
        PrizeKind.gun => Image.asset(p.gun.at(1).thumb, fit: BoxFit.contain, filterQuality: FilterQuality.medium),
        PrizeKind.up => Stack(alignment: Alignment.center, children: [
            Opacity(opacity: .8, child: Image.asset(p.gun.at(1).thumb, fit: BoxFit.contain, filterQuality: FilterQuality.medium)),
            const FittedBox(child: Icon(Icons.keyboard_double_arrow_up, size: 34, color: _green, shadows: [Shadow(color: Colors.black, blurRadius: 8)])),
          ]),
        PrizeKind.laser => Center(
            child: Container(
              height: 4,
              margin: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(3),
                boxShadow: [for (final r in const [3.0, 9.0, 18.0]) BoxShadow(color: Settings.laserColors[int.parse(p.id)], blurRadius: r, spreadRadius: r / 8)],
              ),
            ),
          ),
        PrizeKind.frame => Center(
            child: AspectRatio(
              aspectRatio: .8,
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: CardFrame(p.id, child: const ColoredBox(color: Color(0xFF1A222B), child: Center(child: Icon(Icons.person, color: Colors.white38)))),
              ),
            ),
          ),
        // the winner's step in green light
        PrizeKind.win => ClipRect(
            child: ColorFiltered(
              colorFilter: const ColorFilter.mode(Color(0xFFA8F05A), BlendMode.modulate),
              child: Image.asset('assets/menu/podium1.webp', fit: BoxFit.cover, alignment: const Alignment(-.42, 0)),
            ),
          ),
      };
}

/// One thing the player just received.
class Reward {
  final Widget picture;
  final String title;
  final String? note;
  final int count;
  final bool coins, special;
  final Color color;
  const Reward({required this.picture, required this.title, required this.color, this.note, this.count = 1, this.coins = false, this.special = false});

  factory Reward.of(Prize p) => Reward(
        picture: PrizePicture(p),
        title: switch (p.kind) { PrizeKind.coins => t('coins'), PrizeKind.gear => p.gear.title, _ => p.title },
        note: switch (p.kind) { PrizeKind.gear => p.gear.about, PrizeKind.gun => p.gun.about, _ => null },
        count: p.kind == PrizeKind.coins || p.kind == PrizeKind.gear ? p.n : 1,
        coins: p.kind == PrizeKind.coins,
        special: p.special,
        color: switch (p.kind) {
          PrizeKind.coins => _gold,
          PrizeKind.gear => const Color(0xFF6FC3FF),
          PrizeKind.gun || PrizeKind.up => p.gun.color,
          PrizeKind.laser => Settings.laserColors[int.parse(p.id)],
          PrizeKind.frame => p.id == 'gold' ? _gold : _green,
          PrizeKind.win => _green,
        },
      );

  static Reward gear(Gear g, int n) => Reward.of(Prize(PrizeKind.gear, g.name, n));
  static Reward gotCoins(int n) => Reward.of(Prize(PrizeKind.coins, '', n));

  /// The same things together, the special ones first.
  static List<Reward> all(List<Prize> list) {
    final sum = <String, Prize>{};
    for (final p in list) {
      final k = '${p.kind.name}${p.id}', old = sum[k];
      sum[k] = Prize(p.kind, p.id, (old?.n ?? 0) + p.n);
    }
    final out = sum.values.toList()..sort((a, b) => a.special == b.special ? b.kind.index.compareTo(a.kind.index) : (a.special ? -1 : 1));
    return [for (final p in out) Reward.of(p)];
  }
}

/// The moment of getting something: the screen goes dark, light bursts, the
/// item flies in, and the player takes it with a button.
Future<void> showReveal(BuildContext context, List<Reward> items) {
  if (items.isEmpty) return Future.value();
  return Navigator.of(context, rootNavigator: true).push(PageRouteBuilder<void>(
    opaque: false,
    barrierDismissible: false,
    transitionDuration: const Duration(milliseconds: 180),
    reverseTransitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (_, __, ___) => Directionality(textDirection: Lang.direction, child: RevealScreen(items)),
    transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
  ));
}

class RevealScreen extends StatefulWidget {
  final List<Reward> items;
  const RevealScreen(this.items, {super.key});

  @override
  State<RevealScreen> createState() => _RevealScreenState();
}

class _RevealScreenState extends State<RevealScreen> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 60))..repeat();
  double _skip = 0; // seconds a touch jumped ahead
  int _heard = 0;

  List<Reward> get _items => widget.items;
  bool get _one => _items.length == 1;
  double get _step => math.min(.16, 1.6 / _items.length); // between two cards
  double get _ready => _one ? 1.15 : .7 + _items.length * _step;
  double get _t => (_c.lastElapsedDuration?.inMicroseconds ?? 0) / 1e6 + _skip;

  @override
  void initState() {
    super.initState();
    Sfx.instance.play(_items.any((r) => r.special) ? 'reveal_big' : 'reveal', volume: .9);
    Buzz.click();
    Future.delayed(const Duration(milliseconds: 330), () => mounted ? Buzz.kill() : null);
    _c.addListener(_tick);
  }

  void _tick() {
    if (_one) return;
    final n = ((_t - .35) / _step).floor().clamp(0, _items.length);
    if (n > _heard) {
      _heard = n;
      Sfx.instance.play('ui_tap', volume: .4);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _touch() {
    if (_t < _ready) setState(() => _skip += _ready - _t);
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: true,
        child: Material(
          color: const Color(0xE605070A),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _touch,
            child: AnimatedBuilder(animation: _c, builder: (_, __) => LayoutBuilder(builder: (_, box) => _page(box.biggest, _t))),
          ),
        ),
      );

  static double _ease(double t, double from, double len) => ((t - from) / len).clamp(0.0, 1.0);

  Widget _page(Size size, double t) {
    final head = Curves.easeOutBack.transform(_ease(t, _one ? .55 : .1, .35)), button = Curves.easeOut.transform(_ease(t, _ready - .25, .3));
    final color = _items.first.color, mid = Offset(size.width / 2, size.height * (_one ? .43 : .48));
    return Stack(fit: StackFit.expand, children: [
      CustomPaint(painter: _Light(t, color, mid, _items.any((r) => r.special), _one)),
      Positioned(
        top: size.height * .045,
        left: 0,
        right: 0,
        child: Opacity(
          opacity: head.clamp(0.0, 1.0),
          child: Transform.scale(scale: .7 + .3 * head, child: Text(tr('you_got_it'), textAlign: TextAlign.center, style: title(34 * Lang.k, color: _gold))),
        ),
      ),
      Positioned(left: 24, right: 24, top: size.height * .15, bottom: size.height * .22, child: _one ? _single(_items.first, t, size) : _grid(t)),
      Positioned(
        left: 0,
        right: 0,
        bottom: size.height * .045,
        child: Center(
          child: Opacity(
            opacity: button,
            child: IgnorePointer(
              ignoring: button < .5,
              // breathes a little, so the eye finds it
              child: Transform.scale(
                scale: .9 + .1 * button + .018 * math.sin(t * 4),
                child: SizedBox(width: 230, child: SlantButton(label: tr('accept'), color: const Color(0xFF3F9A2A), height: 50, fontSize: 28, onTap: () => Navigator.of(context).pop())),
              ),
            ),
          ),
        ),
      ),
    ]);
  }

  Widget _single(Reward r, double t, Size size) {
    final inn = Curves.elasticOut.transform(_ease(t, .22, 1.0)), text = Curves.easeOut.transform(_ease(t, .62, .35));
    // swings in from the side, then turns slowly while it hangs there
    final turn = (1 - Curves.easeOutCubic.transform(_ease(t, .22, .75))) * 2.4 + .22 * math.sin(math.max(0, t - .9) * 1.3) * _ease(t, .9, .6);
    final n = r.coins ? (r.count * Curves.easeOut.transform(_ease(t, .6, .5))).round() : r.count;
    return Column(children: [
      Expanded(
        child: t < .22
            ? const SizedBox()
            : Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, .0012)
                  ..translateByDouble(0, 5 * math.sin(t * 1.8), 0, 1)
                  ..rotateY(turn)
                  ..scaleByDouble(math.max(.01, inn), math.max(.01, inn), 1, 1),
                child: _shine(t, SizedBox(width: size.width * .46, child: r.picture)),
              ),
      ),
      const SizedBox(height: 4),
      Opacity(
        opacity: text,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(r.title, style: rubik(24)),
              if (r.coins || r.count > 1) ...[
                const SizedBox(width: 12),
                Text(r.coins ? '+$n' : '×$n', textDirection: TextDirection.ltr, style: title(36, color: r.color)),
              ],
            ]),
          ),
          if (r.note != null) Text(r.note!, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: rubik(12, color: Colors.white70, w: FontWeight.w400)),
        ]),
      ),
    ]);
  }

  /// A band of light that runs over the item now and then.
  Widget _shine(double t, Widget child) {
    final k = ((t - 1.0) % 2.6) / .7;
    if (t < 1 || k > 1) return child;
    return ShaderMask(
      blendMode: BlendMode.srcATop,
      shaderCallback: (r) => LinearGradient(
        begin: Alignment(-3 + 4 * k, -.6),
        end: Alignment(-1.6 + 4 * k, .6),
        colors: const [Color(0x00FFFFFF), Color(0x99FFFFFF), Color(0x00FFFFFF)],
      ).createShader(r),
      child: child,
    );
  }

  Widget _grid(double t) => Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox(
            width: math.min(7, _items.length <= 4 ? _items.length : math.max(4, (_items.length / 2).ceil())) * 104.0,
            child: Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
              for (final (i, r) in _items.indexed) _card(r, _ease(t, .35 + i * _step, .45)),
            ]),
          ),
        ),
      );

  Widget _card(Reward r, double k) {
    final s = Curves.easeOutBack.transform(k), flash = k <= 0 ? 0.0 : (1 - k);
    return Opacity(
      opacity: k == 0 ? 0 : 1,
      child: Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()
          ..setEntry(3, 2, .0015)
          ..rotateY((1 - Curves.easeOut.transform(k)) * 1.5)
          ..scaleByDouble(.5 + .5 * s, .5 + .5 * s, 1, 1),
        child: Container(
          width: 96,
          height: 108,
          padding: const EdgeInsets.fromLTRB(6, 6, 6, 5),
          foregroundDecoration: BoxDecoration(color: Colors.white.withValues(alpha: .7 * flash * flash)),
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color.lerp(const Color(0xFF20262E), r.color, .28)!, const Color(0xFF12161B)]),
            border: Border.all(color: r.color, width: r.special ? 2.5 : 1.2),
            boxShadow: [BoxShadow(color: r.color.withValues(alpha: r.special ? .6 : .25), blurRadius: r.special ? 18 : 8)],
          ),
          child: Column(children: [
            Expanded(child: r.picture),
            const SizedBox(height: 3),
            FittedBox(fit: BoxFit.scaleDown, child: Text(r.title, style: rubik(11))),
            if (r.coins || r.count > 1) Text(r.coins ? '+${r.count}' : '×${r.count}', textDirection: TextDirection.ltr, style: title(18, color: r.color)),
          ]),
        ),
      ),
    );
  }
}

/// The light around it: turning rays, one flash with a ring, and sparks.
class _Light extends CustomPainter {
  final double t;
  final Color color;
  final Offset c;
  final bool big, one;
  const _Light(this.t, this.color, this.c, this.big, this.one);

  @override
  void paint(Canvas canvas, Size size) {
    final far = size.width * .62, on = Curves.easeOut.transform(((t - .15) / .5).clamp(0.0, 1.0));
    void glow(double r, List<Color> colors, [List<double>? stops]) => canvas.drawCircle(c, r, Paint()
      ..blendMode = BlendMode.plus
      ..shader = ui.Gradient.radial(c, r, colors, stops));

    // rays, two fans turning against each other
    for (final (n, speed, alpha, wide) in [(12, .16, one ? .30 : .16, .10), (9, -.10, one ? .18 : .10, .16)]) {
      final path = Path();
      for (var i = 0; i < n; i++) {
        final a = i * math.pi * 2 / n + t * speed;
        path
          ..moveTo(c.dx, c.dy)
          ..lineTo(c.dx + math.cos(a - wide) * far, c.dy + math.sin(a - wide) * far)
          ..lineTo(c.dx + math.cos(a + wide) * far, c.dy + math.sin(a + wide) * far)
          ..close();
      }
      canvas.drawPath(path, Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(c, far * (.35 + .65 * on), [color.withValues(alpha: alpha * on * (big ? 1.5 : 1)), color.withValues(alpha: 0)]));
    }
    glow(size.height * (.42 + .02 * math.sin(t * 2)), [color.withValues(alpha: .42 * on), color.withValues(alpha: .12 * on), color.withValues(alpha: 0)], [0, .5, 1]);

    // the burst it comes out of
    final b = ((t - .18) / .55).clamp(0.0, 1.0);
    if (b > 0 && b < 1) {
      final f = 1 - b;
      glow(size.height * (.2 + .6 * b), [Colors.white.withValues(alpha: f), color.withValues(alpha: .7 * f), color.withValues(alpha: 0)], [0, .4, 1]);
      canvas.drawCircle(c, size.height * .85 * Curves.easeOut.transform(b), Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 10 * f + 1
        ..color = Color.lerp(color, Colors.white, .5)!.withValues(alpha: f));
    }

    // sparks thrown out, then falling
    final rnd = math.Random(5), s = t - .2;
    if (s > 0 && s < 2.2) {
      for (var i = 0; i < (big ? 110 : 64); i++) {
        final a = rnd.nextDouble() * math.pi * 2, v = size.height * (.25 + rnd.nextDouble() * .9), life = s / (1 + rnd.nextDouble() * 1.2), w = 1 + rnd.nextDouble() * 2.6, gold = rnd.nextBool();
        if (life >= 1) continue;
        final e = 1 - math.pow(1 - life, 3).toDouble();
        Offset at(double e, double l) => c + Offset(math.cos(a) * v * e, math.sin(a) * v * e + size.height * .4 * l * l);
        canvas.drawLine(at(e, life), at(math.max(0, e - .05), math.max(0, life - .02)), Paint()
          ..blendMode = BlendMode.plus
          ..strokeCap = StrokeCap.round
          ..strokeWidth = w
          ..color = (gold ? const Color(0xFFFFE09A) : Color.lerp(color, Colors.white, .35)!).withValues(alpha: 1 - life));
      }
    }
    // slow dust in the light
    for (var i = 0; i < 26; i++) {
      final f = (t * (.05 + rnd.nextDouble() * .08) + rnd.nextDouble()) % 1.0, x = rnd.nextDouble();
      canvas.drawCircle(Offset(size.width * (.12 + .76 * x) + 8 * math.sin(t + i), size.height * (1 - f)), .8 + rnd.nextDouble() * 1.4, Paint()
        ..blendMode = BlendMode.plus
        ..color = Color.lerp(color, Colors.white, .5)!.withValues(alpha: .55 * on * math.sin(f * math.pi)));
    }
  }

  @override
  bool shouldRepaint(covariant _Light old) => true;
}
