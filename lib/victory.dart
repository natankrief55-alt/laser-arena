import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'ad_view.dart';
import 'honour.dart';
import 'hud.dart';
import 'i18n.dart';
import 'progress.dart';
import 'season.dart';
import 'season_screen.dart' show SeasonLine;
import 'ui.dart';

class VictoryRow {
  final String name;
  final bool me, onPodium, byKills;
  final int score, kills, hits, deaths;
  final int? accuracy;
  final String frame;
  final int xp, streak;
  const VictoryRow({required this.name, required this.me, required this.onPodium, required this.score, required this.kills, required this.hits, required this.deaths, this.accuracy, this.byKills = true, this.frame = '', this.xp = 0, this.streak = 0});
}

/// The end of a match: the best stand on the podium, everyone sees it, and
/// one big button starts the next round.
class VictoryScreen extends StatefulWidget {
  final bool won, asked;
  final String headline;
  final List<VictoryRow> players; // best first
  final String? nemesis;
  final int xpWon, xp, coins, want, all, seasonWon;
  final int revenges, run, winRun; // paid back, most kills in one life, wins in a row
  final String win; // how the winner celebrates
  final VoidCallback onRematch, onRoom;
  final VoidCallback? onStartNow;
  final Future<void> Function()? beforeAd, afterAd;
  const VictoryScreen({
    super.key,
    required this.won,
    required this.headline,
    required this.players,
    this.nemesis,
    required this.xpWon,
    required this.xp,
    required this.coins,
    this.seasonWon = 0,
    this.revenges = 0,
    this.run = 0,
    this.winRun = 0,
    this.win = '',
    required this.asked,
    required this.want,
    required this.all,
    required this.onRematch,
    required this.onRoom,
    this.onStartNow,
    this.beforeAd,
    this.afterAd,
  });

  @override
  State<VictoryScreen> createState() => _VictoryScreenState();
}

/// Middle of each step's front in the podium pictures (ci/real/scene.py), as
/// a part of the picture's width, and the picture's shape.
const _steps = [.2958, .0978, .4947];
const _shape = 2400 / 1080;

class _VictoryScreenState extends State<VictoryScreen> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 8))..repeat();
  final _born = DateTime.now();
  double get _age => DateTime.now().difference(_born).inMilliseconds / 1000;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.ltr,
        child: AnimatedBuilder(animation: _c, builder: (context, _) => LayoutBuilder(builder: (context, box) => _page(box.biggest))),
      );

  Widget _page(Size size) {
    final w = widget, age = _age;
    final up = [for (final p in w.players) if (p.onPodium) p].take(3).toList();
    final mvp = w.players.isEmpty ? null : w.players.first;
    // the picture fills the height and keeps to the left
    final scale = math.max(size.height * _shape, size.width) / 2400, pw = 2400 * scale;
    double ease(double from, double len) => Curves.easeOutCubic.transform(((age - from) / len).clamp(0.0, 1.0));
    final intro = ease(0, .7), panel = ease(.25, .5), count = ease(.6, 1.2);
    final tint = w.won ? kHudGold : kHudRed, pad = MediaQuery.of(context).padding;

    return ColoredBox(
      color: const Color(0xFF05070A),
      child: Stack(fit: StackFit.expand, children: [
        Positioned(
          left: 0,
          bottom: 0,
          width: pw,
          height: 1080 * scale,
          child: Transform.scale(
            scale: 1.08 - .08 * intro,
            alignment: const Alignment(-.4, .4),
            child: Image.asset('assets/menu/podium${up.length.clamp(1, 3)}.webp', fit: BoxFit.fill, filterQuality: FilterQuality.medium, color: w.won ? null : const Color(0xFFB9A9AC), colorBlendMode: BlendMode.modulate),
          ),
        ),
        IgnorePointer(child: CustomPaint(painter: _Glory(_c.value, w.won, Offset(_steps[0] * pw, size.height * .3), w.win, pw))),
        const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0x0005070A), Color(0x9905070A), Color(0xF205070A)], stops: [.42, .60, .78]))),
        for (var i = 0; i < up.length; i++)
          Positioned(
            left: _steps[i] * pw - pw * .085,
            width: pw * .17,
            bottom: 5,
            child: Opacity(opacity: ease(.3 + i * .15, .4), child: _plate(up[i], i)),
          ),
        Positioned(
          right: pad.right + 22 - 60 * (1 - panel),
          top: pad.top + 12,
          bottom: pad.bottom + 12,
          width: math.min(size.width * .40, 380),
          child: Opacity(
            opacity: panel,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(height: math.min(66 * Lang.k, size.height * .16), child: FittedBox(child: Text(t(w.won ? 'victory' : 'defeat'), style: teko(72 * Lang.k, color: tint).copyWith(fontStyle: FontStyle.italic, height: .92)))),
              if (_feats().isNotEmpty) _honours() else Text(w.won ? t('your_arena') : (w.nemesis == null ? w.headline : t('took_down', [w.nemesis!])), textAlign: TextAlign.center, textDirection: Lang.direction, maxLines: 1, overflow: TextOverflow.ellipsis, style: rubik(14)),
              const SizedBox(height: 8),
              if (mvp != null && size.height > 380) _mvp(mvp),
              const SizedBox(height: 5),
              Expanded(child: _table()),
              const SizedBox(height: 5),
              _rank(count),
              if (Season.on) Padding(padding: const EdgeInsets.only(top: 4), child: SeasonLine(won: (w.seasonWon * count).round(), all: w.seasonWon)),
              if (!w.asked && age > 1.5) Directionality(textDirection: Lang.direction, child: ResultOffer(lost: false, coins: w.coins, xp: w.seasonWon, height: 34, margin: const EdgeInsets.only(top: 7), before: w.beforeAd, after: w.afterAd)),
              const SizedBox(height: 8),
              Directionality(textDirection: Lang.direction, child: _buttons()),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _plate(VictoryRow p, int i) => CardFrame(p.frame, child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: const Color(0xD9080B10),
          border: Border(bottom: BorderSide(color: p.me ? kHudGreen : const [kHudGold, Color(0xFFC5D0DA), Color(0xFFC98B5A)][i], width: 2)),
        ),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          RankBadge(p.xp, size: 20),
          const SizedBox(width: 3),
          Flexible(child: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: rubik(12, color: p.me ? kHudGreen : kHudWhite))),
          const SizedBox(width: 6),
          Text('${p.score}', style: teko(18, color: kHudGold).copyWith(height: 1.1)),
        ]),
      ));

  List<String> _feats() => [
        if (widget.winRun >= 2) t('win_run', [widget.winRun]),
        if (widget.run >= 3) t('kill_run', [widget.run]),
        if (widget.revenges > 0) t('paid_back', [widget.revenges]),
      ];

  Widget _honours() => FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(textDirection: Lang.direction, children: [
          for (final s in _feats())
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 3),
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0x66FF7A1A), Color(0x33FFC44D)]), border: Border.all(color: const Color(0x99FFC44D))),
              child: Text(s, textDirection: Lang.direction, style: rubik(12, color: const Color(0xFFFFE2A6))),
            ),
        ]),
      );

  Widget _mvp(VictoryRow p) => Container(
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
        decoration: const BoxDecoration(color: Color(0x40FFC44D), border: Border(left: BorderSide(color: kHudGold, width: 3))),
        child: Row(children: [
          Text('MVP', style: teko(22, color: kHudGold).copyWith(fontStyle: FontStyle.italic, height: 1.1)),
          const SizedBox(width: 10),
          Expanded(child: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: rubik(14))),
          Text(_line(p), style: teko(19).copyWith(height: 1.1)),
        ]),
      );

  String _line(VictoryRow p) => [p.byKills ? '${p.kills} / ${p.deaths}' : '${p.hits}', if (p.accuracy != null) '${p.accuracy}%'].join('   ');

  Widget _table() => ListView(padding: EdgeInsets.zero, children: [
        for (final (i, p) in widget.players.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 1.5, horizontal: 10),
            child: Row(children: [
              SizedBox(width: 22, child: Text('${i + 1}', style: teko(16, color: kHudDim).copyWith(height: 1.1))),
              Expanded(child: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: rubik(12, color: p.me ? kHudGreen : kHudWhite, w: FontWeight.w400))),
              Text(_line(p), style: teko(16, color: p.me ? kHudGreen : kHudWhite).copyWith(height: 1.1)),
            ]),
          ),
      ]);

  Widget _rank(double k) {
    final w = widget;
    // the bar fills from where it was before the match
    final x = (w.xp - w.xpWon * (1 - k)).round().clamp(0, 1 << 30), r = Progress.rankOf(x), col = Progress.colors[r];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        RankBadge(x, size: 24),
        const SizedBox(width: 4),
        Expanded(child: Text(t('rank_${Progress.ranks[r]}'), style: rubik(13, color: col))),
        Text('+${(w.xpWon * k).round()} XP', textDirection: TextDirection.ltr, style: teko(19, color: kHudGreen).copyWith(height: 1.1)),
        const SizedBox(width: 12),
        const Icon(Icons.toll, color: kHudGold, size: 15),
        const SizedBox(width: 3),
        Text('+${(w.coins * k).round()}', textDirection: TextDirection.ltr, style: teko(19, color: kHudGold).copyWith(height: 1.1)),
      ]),
      const SizedBox(height: 3),
      ClipRRect(borderRadius: BorderRadius.circular(2), child: LinearProgressIndicator(value: Progress.toNext(x), minHeight: 5, color: col, backgroundColor: const Color(0x33FFFFFF))),
    ]);
  }

  Widget _buttons() {
    final w = widget;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SlantButton(
        label: w.asked ? t('rematch_wait', [w.want, w.all]) : t(w.won ? 'rematch' : 'revenge'),
        color: w.asked ? const Color(0xFF34465F) : (w.won ? const Color(0xFF1E9B4B) : const Color(0xFFC4202B)),
        height: 50,
        fontSize: w.asked ? 20 : 28,
        onTap: w.asked ? null : w.onRematch,
      ),
      if (!w.asked && w.want > 0)
        Padding(padding: const EdgeInsets.only(top: 3), child: Text(t('rematch_ask', [w.want]), textAlign: TextAlign.center, textDirection: Lang.direction, style: rubik(11, color: kHudGreen))),
      const SizedBox(height: 6),
      Row(children: [
        Expanded(child: SlantButton(label: t('back_room'), color: const Color(0xFF22303F), height: 34, fontSize: 17, onTap: w.onRoom)),
        if (w.onStartNow != null) ...[
          const SizedBox(width: 8),
          Expanded(child: SlantButton(label: t('start_now'), color: const Color(0xFF1E9B4B), height: 34, fontSize: 17, onTap: w.onStartNow)),
        ],
      ]),
    ]);
  }
}

/// Light behind the winner and gold falling around him; embers for the others.
class _Glory extends CustomPainter {
  final double t;
  final bool won;
  final Offset at;
  final String win;
  final double wide;
  const _Glory(this.t, this.won, this.at, this.win, this.wide);

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.height * .75;
    if (win == 'venom') _venom(canvas, size);
    canvas.drawCircle(at, r, Paint()
      ..blendMode = BlendMode.plus
      ..shader = RadialGradient(colors: [(won ? kHudGold : kHudRed).withValues(alpha: .17 + .04 * math.sin(t * math.pi * 6)), const Color(0x00000000)]).createShader(Rect.fromCircle(center: at, radius: r)));
    final rng = math.Random(7), p = Paint()..blendMode = BlendMode.plus;
    for (var i = 0; i < (won ? 70 : 24); i++) {
      final x0 = rng.nextDouble(), speed = 1 + rng.nextInt(3), ph = rng.nextDouble(), s = .8 + rng.nextDouble() * 1.7, turn = rng.nextDouble() * 6;
      final f = (t * speed + ph) % 1.0, a = math.sin(f * math.pi);
      final q = Offset(size.width * (x0 * .72 + .015 * math.sin(f * 9 + turn)), size.height * (won ? f : 1 - f));
      if (won) {
        // flat flakes flash as they turn
        final flash = math.sin(f * 40 + turn).abs();
        p.color = Color.lerp(const Color(0xFFB8782A), const Color(0xFFFFF0C0), flash)!.withValues(alpha: a * (.35 + .6 * flash));
        canvas.save();
        canvas.translate(q.dx, q.dy);
        canvas.rotate(turn + f * 8);
        canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: s * 2.6, height: s * (.5 + 1.2 * flash)), p);
        canvas.restore();
      } else {
        p.color = const Color(0xFFFF5A2A).withValues(alpha: a * .5);
        canvas.drawCircle(q, s * .8, p);
      }
    }
  }

  /// Poison boils up around the winner's step: cloud, bubbles and drops.
  void _venom(Canvas canvas, Size size) {
    final rng = math.Random(19), foot = Offset(at.dx, size.height * .82), w = wide * .17;
    canvas.drawCircle(foot, w * 1.5, Paint()
      ..blendMode = BlendMode.plus
      ..shader = RadialGradient(colors: [Color.fromRGBO(120, 255, 30, .42 + .08 * math.sin(t * math.pi * 10)), const Color(0x0040C000)]).createShader(Rect.fromCircle(center: foot, radius: w * 1.5)));
    for (var i = 0; i < 26; i++) {
      final f = (t * (1 + rng.nextInt(3)) + rng.nextDouble()) % 1.0, x = (rng.nextDouble() - .5) * 2, s = w * (.22 + .5 * f), a = math.sin(f * math.pi);
      final p = foot + Offset(x * w * (.8 + .5 * f), -size.height * .75 * f * (.5 + rng.nextDouble() * .5));
      canvas.drawCircle(p, s, Paint()..shader = RadialGradient(colors: [Color.fromRGBO(130, 215, 45, .20 * a), const Color(0x0060A010)]).createShader(Rect.fromCircle(center: p, radius: s)));
    }
    for (var i = 0; i < 44; i++) {
      final f = (t * (2 + rng.nextInt(4)) + rng.nextDouble()) % 1.0, s = 1.5 + rng.nextDouble() * 5;
      final p = foot + Offset((rng.nextDouble() - .5) * w * 2.2 + 5 * math.sin(f * 12 + i), -size.height * .8 * f);
      canvas.drawCircle(p, s, Paint()
        ..style = i % 3 == 0 ? PaintingStyle.fill : PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Color.fromRGBO(190, 255, 90, math.sin(f * math.pi) * .85));
    }
  }

  @override
  bool shouldRepaint(covariant _Glory old) => true;
}
