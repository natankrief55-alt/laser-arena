import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'ad_view.dart';
import 'ads.dart';
import 'hud.dart';
import 'i18n.dart';
import 'loadout_screen.dart';
import 'op_view.dart';
import 'operations.dart';
import 'reveal.dart';
import 'season.dart';
import 'ui.dart';
import 'weapons.dart';

/// The campaign: chapters on the left, the chapter's map in the middle, the
/// chosen mission on the right. [play] opens a mission and returns the one to
/// go on with, if any.
class OperationsScreen extends StatefulWidget {
  final Future<Op?> Function(Op) play;
  final bool feats;
  const OperationsScreen({super.key, required this.play, this.feats = false});

  @override
  State<OperationsScreen> createState() => _OperationsScreenState();
}

class _OperationsScreenState extends State<OperationsScreen> with SingleTickerProviderStateMixin {
  static const _row = 74.0;
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 3))..repeat();
  late Op _op = Ops.next;
  late bool _feats = widget.feats;
  late int _chapter = _op.chapter;
  late final _list = ScrollController(initialScrollOffset: math.max(0, (_chapter - 2) * _row));
  bool _busy = false;

  Chapter get _ch => Ops.chapters[_chapter - 1];
  static String nameOf(Chapter c) => c.name.isNotEmpty ? c.name : t('ch_${c.n}');

  @override
  void dispose() {
    _c.dispose();
    _list.dispose();
    super.dispose();
  }

  Future<void> _go(Op op) async {
    if (_busy || !Ops.open(op)) return;
    _busy = true;
    Op? now = op;
    while (now != null && mounted) {
      final next = await widget.play(now);
      if (!mounted) return;
      setState(() {
        _op = next ?? now!;
        _chapter = _op.chapter;
      });
      now = next;
      Ads.gameOver();
      if (now == null) await Ads.between();
      // the last match lets go of the camera first
      if (now != null) await Future.delayed(const Duration(milliseconds: 550));
    }
    _busy = false;
  }

  Future<void> _claim(Feat f) async {
    final got = Ops.claim(f);
    if (got == null) return;
    await showReveal(context, [
      Reward(picture: FeatBadge(f, tier: f.tier), title: f.title, note: '\u200E+${got.xp} XP', color: FeatBadge.metals[f.tier - 1], special: f.tier == 3),
      if (got.coins > 0) Reward.gotCoins(got.coins),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.of(context).padding;
    return Directionality(
      textDirection: Lang.direction,
      child: Scaffold(
        backgroundColor: kNavyDark,
        body: ArenaBackground(
          dim: .6,
          child: Padding(
            padding: EdgeInsets.fromLTRB(14 + pad.left, 8 + pad.top, 14 + pad.right, 10),
            child: ValueListenableBuilder(
              valueListenable: Ops.version,
              builder: (_, __, ___) => Column(children: [
                SizedBox(
                  height: 34,
                  child: Row(textDirection: TextDirection.ltr, children: [
                    BarIcon(icon: Icons.chevron_left, onTap: () => Navigator.of(context).pop()),
                    const SizedBox(width: 12),
                    for (final (f, key, n) in [(false, 'operations', 0), (true, 'feats', Ops.waiting)])
                      Flexible(
                        child: Tap(
                          onTap: () => setState(() => _feats = f),
                          child: Container(
                            height: 32,
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: f == _feats ? opGold : Colors.transparent, width: 2))),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(t(key), style: title(21 * Lang.k, color: f == _feats ? Colors.white : Colors.white54)))),
                              if (n > 0) Container(margin: const EdgeInsetsDirectional.only(start: 6), padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1), decoration: BoxDecoration(color: const Color(0xFFE0342C), borderRadius: BorderRadius.circular(9)), child: Text('$n', style: rubik(11))),
                            ]),
                          ),
                        ),
                      ),
                    const Spacer(),
                    const OpStar(true, size: 20),
                    const SizedBox(width: 5),
                    Text('${Ops.allStars}/${Ops.all.length * 3}', style: title(19, color: opGold)),
                    const SizedBox(width: 14),
                    const CoinChip(),
                  ]),
                ),
                const SizedBox(height: 8),
                Expanded(child: _feats ? _achievements() : _campaign()),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _campaign() => Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(width: 158, child: ListView.builder(controller: _list, padding: EdgeInsets.zero, itemExtent: _row, itemCount: Ops.chapters.length, itemBuilder: (_, i) => _chapterCard(Ops.chapters[i]))),
        const SizedBox(width: 10),
        Expanded(child: _map()),
        const SizedBox(width: 10),
        SizedBox(width: 224, child: _brief()),
      ]);

  static String _pic(Chapter c) => 'assets/ops/c${(c.n - 1) % Ops.maps + 1}.webp';

  Widget _chapterCard(Chapter c) {
    final open = Ops.chapterOpen(c), sel = c.n == _chapter;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Tap(
        onTap: () => setState(() {
          _chapter = c.n;
          _op = c.ops.firstWhere((o) => Ops.open(o) && !Ops.done(o), orElse: () => c.ops.first);
        }),
        child: Container(
          foregroundDecoration: BoxDecoration(border: Border.all(color: sel ? opGold : const Color(0x33FFFFFF), width: sel ? 2 : 1)),
          child: Stack(fit: StackFit.expand, children: [
            ColorFiltered(
              colorFilter: ColorFilter.mode(open ? const Color(0x33000000) : const Color(0xB3101418), BlendMode.srcATop),
              child: Image.asset(_pic(c), fit: BoxFit.cover, cacheWidth: 420),
            ),
            const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0xCC000000)]))),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 5),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(textDirection: TextDirection.ltr, children: [
                  Text(c.n.toString().padLeft(2, '0'), style: title(24, color: sel ? opGold : Colors.white)),
                  const Spacer(),
                  if (!open) const Icon(Icons.lock, size: 17, color: Colors.white70) else ...[const OpStar(true, size: 13), const SizedBox(width: 3), Text('${Ops.starsIn(c)}/${c.ops.length * 3}', style: teko(15).copyWith(height: 1.1))],
                ]),
                const Spacer(),
                FittedBox(fit: BoxFit.scaleDown, child: Text(nameOf(c), style: rubik(13))),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  /// Where the missions are on the map, 0..1: a way across the land that is
  /// different in every chapter.
  static List<Offset> _way(int chapter) {
    final r = math.Random(chapter * 77 + 5), out = <Offset>[];
    for (var i = 0; i < Ops.perChapter; i++) {
      final y = .5 + .27 * math.sin(i * 1.35 + chapter * 1.7) + (r.nextDouble() - .5) * .1;
      out.add(Offset(.075 + .85 * i / (Ops.perChapter - 1), y.clamp(.2, .76)));
    }
    return out;
  }

  Widget _map() => LayoutBuilder(builder: (_, box) {
        final size = box.biggest, at = [for (final o in _way(_chapter)) Offset(o.dx * size.width, o.dy * size.height)], ops = _ch.ops;
        final reached = ops.where(Ops.open).length;
        return Directionality(
          textDirection: TextDirection.ltr,
          child: ClipRect(
            child: Stack(fit: StackFit.expand, children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 350),
                child: SizedBox.expand(key: ValueKey(_chapter), child: ColorFiltered(colorFilter: ColorFilter.mode(Ops.chapterOpen(_ch) ? const Color(0x40050A10) : const Color(0xB00A0E12), BlendMode.srcATop), child: Image.asset(_pic(_ch), fit: BoxFit.cover))),
              ),
              CustomPaint(painter: _MapPainter(at, reached, _c)),
              for (final (i, o) in ops.indexed) _node(o, at[i]),
              Positioned(left: 8, top: 6, child: Text(nameOf(_ch), textDirection: Lang.direction, style: title(22 * Lang.k).copyWith(shadows: const [Shadow(color: Colors.black, blurRadius: 6)]))),
              // what the chapter gives
              Positioned(right: 8, bottom: 6, child: _chest()),
            ]),
          ),
        );
      });

  Widget _chest() {
    final full = Ops.starsIn(_ch) == _ch.ops.length * 3, boss = Ops.done(_ch.ops.last);
    Widget one(Prize p, bool got, Widget cond) => Container(
          margin: const EdgeInsets.only(left: 6),
          padding: const EdgeInsets.fromLTRB(6, 3, 6, 3),
          color: const Color(0xB3101418),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            cond,
            const SizedBox(width: 5),
            SizedBox(width: 30, height: 26, child: Opacity(opacity: got ? .35 : 1, child: PrizePicture(p))),
            if (got) const Icon(Icons.check, size: 15, color: kHudGreen),
          ]),
        );
    return Row(mainAxisSize: MainAxisSize.min, children: [
      one(Ops.chest(_chapter), boss, Icon(jobIcon(Job.boss), size: 17, color: const Color(0xFFFF7A6E))),
      one(Ops.goldChest(_chapter), full, Row(mainAxisSize: MainAxisSize.min, children: [const OpStar(true, size: 14), const SizedBox(width: 2), Text('${_ch.ops.length * 3}', style: teko(17).copyWith(height: 1.1))])),
    ]);
  }

  Widget _node(Op o, Offset at) {
    final open = Ops.open(o), done = Ops.done(o), sel = o.id == _op.id, boss = o.job == Job.boss, d = boss ? 46.0 : 38.0;
    final edge = sel ? Colors.white : (done ? opGold : (open ? const Color(0xFF7CE08A) : const Color(0xFF59626C)));
    return Positioned(
      left: at.dx - 30,
      top: at.dy - d / 2 - 4,
      width: 60,
      child: Tap(
        onTap: () => setState(() => _op = o),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            width: 60,
            height: d + 8,
            child: Center(
              child: Transform.rotate(
                angle: math.pi / 4,
                child: Container(
                  width: d * .74,
                  height: d * .74,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: boss ? const [Color(0xF07A1A14), Color(0xF02E0C0A)] : (open ? const [Color(0xF0333D48), Color(0xF012171D)] : const [Color(0xD920262D), Color(0xD911151A)])),
                    border: Border.all(color: edge, width: sel ? 2.6 : 1.8),
                    boxShadow: [BoxShadow(color: sel ? const Color(0x88FFFFFF) : const Color(0xCC000000), blurRadius: sel ? 12 : 7)],
                  ),
                  alignment: Alignment.center,
                  child: Transform.rotate(angle: -math.pi / 4, child: Icon(open ? jobIcon(o.job) : Icons.lock, size: d * .43, color: open ? Colors.white : Colors.white38)),
                ),
              ),
            ),
          ),
          if (done)
            Row(mainAxisSize: MainAxisSize.min, children: [for (var i = 0; i < 3; i++) OpStar(i < Ops.stars(o), size: 13)])
          else
            Text('${o.index}', style: teko(16, color: open ? Colors.white : Colors.white38).copyWith(height: 1, shadows: const [Shadow(color: Colors.black, blurRadius: 4)])),
        ]),
      ),
    );
  }

  Widget _brief() {
    final o = _op, open = Ops.open(o), gun = weapons[o.weapon ?? Loadout.selected];
    return Container(
      color: kPanel,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: Stack(fit: StackFit.expand, children: [
            Image.asset('assets/ops/job_${o.job.name}.webp', fit: BoxFit.cover, alignment: const Alignment(0, -.3), errorBuilder: (_, __, ___) => const ColoredBox(color: kPanelHi)),
            const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0xE6000000)], stops: [.35, 1]))),
            if (open) const PositionedDirectional(top: 6, end: 6, child: ShieldOffer(height: 28)),
            Positioned(
              left: 10,
              right: 10,
              bottom: 4,
              child: Row(children: [
                Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: Text(o.title, style: title(25 * Lang.k)))),
                const SizedBox(width: 6),
                Text('${o.chapter}-${o.index}', textDirection: TextDirection.ltr, style: title(20, color: opGold)),
              ]),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(height: 46, child: Text(o.brief, maxLines: 3, overflow: TextOverflow.ellipsis, style: rubik(11.5, color: Colors.white, w: FontWeight.w400).copyWith(height: 1.25))),
            const SizedBox(height: 5),
            for (var i = 0; i < 3; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Row(children: [
                  OpStar(i == 0 ? Ops.done(o) : Ops.goalDone(o, i - 1), size: 16),
                  const SizedBox(width: 7),
                  Expanded(child: Text(i == 0 ? t('goal_done') : o.goals[i - 1].title, maxLines: 1, overflow: TextOverflow.ellipsis, style: rubik(11.5, color: Colors.white70, w: FontWeight.w400))),
                ]),
              ),
            const SizedBox(height: 2),
            SizedBox(
              height: 24,
              child: Row(children: [
                Image.asset(gun.thumb, width: 60, height: 24, fit: BoxFit.contain),
                const SizedBox(width: 6),
                Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: Text(o.weapon == null ? gun.name : t('gun_given', [gun.name]), style: rubik(11, color: Colors.white54, w: FontWeight.w400)))),
              ]),
            ),
            const SizedBox(height: 6),
            SlantButton(label: open ? t('op_go') : t('op_locked'), color: const Color(0xFF3F9A2A), height: 40, fontSize: open ? 24 : 17, onTap: open ? () => _go(o) : null),
          ]),
        ),
      ]),
    );
  }

  // ---- achievements

  Widget _achievements() {
    final list = [...Feat.all]..sort((a, b) => (a.ready ? 0 : (a.full ? 2 : 1)) - (b.ready ? 0 : (b.full ? 2 : 1)));
    return GridView.builder(
      padding: EdgeInsets.zero,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisExtent: 92, crossAxisSpacing: 8, mainAxisSpacing: 8),
      itemCount: list.length,
      itemBuilder: (_, i) {
        final f = list[i];
        return Tap(
          onTap: f.ready ? () => _claim(f) : null,
          child: Container(
            decoration: BoxDecoration(color: f.ready ? const Color(0xF03A3016) : kPanel, border: Border.all(color: f.ready ? opGold : const Color(0x22FFFFFF), width: f.ready ? 2 : 1)),
            padding: const EdgeInsets.fromLTRB(8, 6, 10, 6),
            child: Row(children: [
              SizedBox(width: 58, child: FeatBadge(f, tier: f.tier)),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text(f.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: rubik(13.5)),
                  Text(f.about, maxLines: 2, overflow: TextOverflow.ellipsis, style: rubik(11, color: Colors.white70, w: FontWeight.w400).copyWith(height: 1.15)),
                  const SizedBox(height: 4),
                  if (f.ready)
                    Container(height: 20, color: const Color(0xFF3F9A2A), alignment: Alignment.center, child: FittedBox(child: Text(t('take'), style: rubik(12))))
                  else
                    Row(children: [
                      Expanded(child: LinearProgressIndicator(value: f.count / f.goal, minHeight: 5, color: f.full ? opGold : kHudGreen, backgroundColor: const Color(0x33FFFFFF))),
                      const SizedBox(width: 7),
                      if (f.full) const Icon(Icons.check_circle, size: 16, color: opGold) else Text('${fmtNum(f.count)}/${fmtNum(f.goal)}', textDirection: TextDirection.ltr, style: teko(14, color: Colors.white70).copyWith(height: 1.1)),
                    ]),
                ]),
              ),
            ]),
          ),
        );
      },
    );
  }
}

/// Grid, way between the missions and a pulse on the one to play.
class _MapPainter extends CustomPainter {
  final List<Offset> at;
  final int reached;
  final Animation<double> c;
  _MapPainter(this.at, this.reached, this.c) : super(repaint: c);

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = const Color(0x24FFFFFF)
      ..strokeWidth = .7;
    for (var x = size.width / 12; x < size.width; x += size.width / 12) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (var y = size.width / 12; y < size.height; y += size.width / 12) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    for (var i = 0; i + 1 < at.length; i++) {
      final on = i + 1 < reached, v = at[i + 1] - at[i], n = (v.distance / 9).floor();
      for (var k = 0; k < n; k++) {
        final a = at[i] + v * (k / n), b = at[i] + v * ((k + .55) / n);
        canvas.drawLine(a, b, Paint()
          ..strokeWidth = 4
          ..color = const Color(0x66000000));
        canvas.drawLine(a, b, Paint()
          ..strokeWidth = 2.2
          ..color = on ? opGold : const Color(0x88FFFFFF));
      }
    }
    if (reached == 0) return;
    final p = at[reached - 1], k = c.value;
    for (final d in const [0.0, .5]) {
      final q = (k + d) % 1;
      canvas.drawCircle(p, 14 + 30 * q, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = const Color(0xFF7CE08A).withValues(alpha: (1 - q) * .8));
    }
  }

  @override
  bool shouldRepaint(covariant _MapPainter old) => old.reached != reached || old.at != at;
}

/// A medal struck in the metal of the step that was reached.
class FeatBadge extends StatelessWidget {
  final Feat f;
  final int tier; // 0: not yet
  const FeatBadge(this.f, {super.key, required this.tier});

  static const metals = [Color(0xFFC98B5A), Color(0xFFC5D0DA), Color(0xFFFFC44D)];
  static const _icons = {
    'kills': Icons.gps_fixed, 'head': Icons.my_location, 'ops': Icons.map, 'stars': Icons.star, 'boss': Icons.military_tech, 'saved': Icons.groups, //
    'held': Icons.shield, 'wave': Icons.waves, 'win': Icons.emoji_events, 'gear': Icons.backpack, 'level': Icons.trending_up, 'days': Icons.calendar_month,
  };

  @override
  Widget build(BuildContext context) => FittedBox(
        child: CustomPaint(
          painter: _MedalPainter(tier == 0 ? const Color(0xFF4A535D) : metals[tier - 1]),
          child: SizedBox(
            width: 90,
            height: 90,
            child: Icon(_icons[f.kind], size: 38, color: tier == 0 ? const Color(0xFF8A95A1) : const Color(0xFF2A1C08), shadows: [Shadow(color: tier == 0 ? Colors.black54 : const Color(0x99FFFFFF), offset: const Offset(0, 1.4))]),
          ),
        ),
      );
}

class _MedalPainter extends CustomPainter {
  final Color metal;
  _MedalPainter(this.metal);

  @override
  void paint(Canvas canvas, Size s) {
    final c = s.center(Offset.zero), r = s.width * .46;
    final hi = Color.lerp(metal, Colors.white, .6)!, low = Color.lerp(metal, Colors.black, .62)!;
    Path hex(double k) => Path()..addPolygon([for (var i = 0; i < 6; i++) c + Offset(math.sin(i * math.pi / 3), -math.cos(i * math.pi / 3)) * r * k], true);
    canvas.drawPath(hex(1).shift(const Offset(0, 3)), Paint()
      ..color = const Color(0xAA000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
    // a bevelled rim: every side catches the light differently
    for (var i = 0; i < 6; i++) {
      Offset at(int j, double k) => c + Offset(math.sin(j * math.pi / 3), -math.cos(j * math.pi / 3)) * r * k;
      final m = (at(i, 1) + at(i + 1, 1)) / 2 - c, l = (-(m.dx * .6 + m.dy) / (m.distance * 1.17) + 1) / 2;
      canvas.drawPath(Path()..addPolygon([at(i, 1), at(i + 1, 1), at(i + 1, .84), at(i, .84)], true), Paint()..color = Color.lerp(low, hi, l)!);
    }
    canvas.drawPath(hex(.84), Paint()
      ..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [hi, metal, low, metal], stops: const [0, .35, .72, 1]).createShader(Rect.fromCircle(center: c, radius: r)));
    canvas.save();
    canvas.clipPath(hex(.84));
    for (var i = 0; i < 34; i++) {
      final y = c.dy - r + i * r / 17; // brushed metal
      canvas.drawLine(Offset(0, y), Offset(s.width, y - 6), Paint()
        ..strokeWidth = .6
        ..color = (i * 7 % 5 < 2 ? Colors.white : Colors.black).withValues(alpha: .07));
    }
    canvas.restore();
    canvas.drawPath(hex(.84), Paint()
      ..style = PaintingStyle.stroke
      ..color = const Color(0x66000000));
  }

  @override
  bool shouldRepaint(covariant _MedalPainter old) => old.metal != metal;
}
