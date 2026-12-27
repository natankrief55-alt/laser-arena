import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'drones.dart' show LookHint;
import 'ad_view.dart';
import 'hud.dart';
import 'i18n.dart';
import 'op_run.dart';
import 'operations.dart';
import 'season.dart';
import 'season_screen.dart' show SeasonLine;
import 'sfx.dart';
import 'soldiers.dart' show Act;
import 'ui.dart';
import 'world.dart';

const opGold = Color(0xFFFFC44D);

IconData jobIcon(Job j) => switch (j) {
      Job.clear => Icons.gps_fixed,
      Job.defend => Icons.cell_tower,
      Job.rescue => Icons.groups,
      Job.sniper => Icons.center_focus_strong,
      Job.timed => Icons.timer,
      Job.stealth => Icons.visibility_off,
      Job.escort => Icons.medical_services,
      Job.boss => Icons.military_tech,
    };

/// The one line at the top while a mission is played: how many are left, the
/// clock, the strikes. Under it the leader's strength.
class OpHud extends StatelessWidget {
  final OpRun run;
  final WorldView? view;
  final double hp;
  const OpHud({super.key, required this.run, required this.view, required this.hp});

  @override
  Widget build(BuildContext context) {
    final op = run.op, troop = run.troop, drill = run.drill, v = view;
    final banner = (troop?.waveBanner ?? drill!.waveBanner) > 0;
    final LookHint? look = v == null || run.covered ? null : (troop != null ? troop.hint(v) : drill!.hint(v));
    final bossHp = troop != null ? (troop.boss == null ? null : troop.boss!.hp / troop.boss!.maxHp) : (drill!.boss == null ? null : drill.boss!.hp / drill.boss!.maxHp);
    // somebody is about to fire: the moment to go down
    final hide = op.job == Job.stealth && !run.covered && (troop?.soldiers.any((s) => s.act == Act.aim && s.charge > .3) ?? false);
    final secs = run.secondsLeft, waves = op.orders.waves.length;
    final text = hide
        ? t('hide_now')
        : run.covered
            ? t('in_cover')
            : banner
                ? (run.wave == 1 ? op.title : (bossHp != null || (troop?.bossWave ?? drill!.bossWave) ? t('boss_here') : t('wave_of', [run.wave, waves])))
                : look != null
                    ? t('look_${look.name}')
                    : null;
    final style = teko(19 * Lang.k).copyWith(fontStyle: FontStyle.italic, height: 1.1);
    Widget chip(IconData i, String s, [Color c = kHudWhite]) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 7),
          child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(i, size: 15, color: c == kHudWhite ? kHudDim : c), const SizedBox(width: 4), Text(s, style: teko(20, color: c).copyWith(fontStyle: FontStyle.italic, height: 1.1))]),
        );
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Container(
        padding: const EdgeInsets.fromLTRB(9, 4, 9, 3),
        decoration: BoxDecoration(
          color: hide ? const Color(0xF0A3241C) : const Color(0xE620262D),
          border: Border(left: BorderSide(color: hide ? Colors.white : (run.covered ? kHudGreen : opGold), width: 3)),
        ),
        child: text != null
            ? Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Text(text, textDirection: Lang.direction, style: style))
            : Row(mainAxisSize: MainAxisSize.min, textDirection: TextDirection.ltr, children: [
                chip(op.soldiers ? Icons.person : Icons.flight, '${run.left}'),
                if (secs != null) chip(Icons.timer_outlined, Goal.clock(secs), secs <= 10 ? kHudRed : kHudWhite),
                if (op.job == Job.rescue)
                  for (var i = 0; i <= OpRun.allowed; i++) Padding(padding: const EdgeInsets.symmetric(horizontal: 1), child: Icon(i < run.hostagesHit ? Icons.close : Icons.favorite, size: 14, color: i < run.hostagesHit ? kHudRed : kHudGreen)),
              ]),
      ),
      if (bossHp != null)
        Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Container(
            width: 220,
            height: 7,
            color: const Color(0x99000000),
            padding: const EdgeInsets.all(1),
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(widthFactor: bossHp.clamp(0.0, 1.0), child: const ColoredBox(color: kHudRed, child: SizedBox.expand())),
          ),
        ),
    ]);
  }
}

/// The dark edges of somebody crouching behind something.
class CoverShade extends StatelessWidget {
  const CoverShade({super.key});

  @override
  Widget build(BuildContext context) => const DecoratedBox(
        decoration: BoxDecoration(gradient: RadialGradient(radius: 1, colors: [Color(0x22000000), Color(0x77000000), Color(0xD9000000)], stops: [.2, .6, 1])),
      );
}

class OpStar extends StatelessWidget {
  final bool on;
  final double size;
  const OpStar(this.on, {super.key, this.size = 14});

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _StarPainter(on));
}

/// A cast metal star: gold when won, dark steel when not.
class _StarPainter extends CustomPainter {
  final bool on;
  _StarPainter(this.on);

  @override
  void paint(Canvas canvas, Size s) {
    final c = s.center(Offset.zero), r = s.width / 2;
    Offset at(int i, double k) => c + Offset(math.sin(i * math.pi / 5), -math.cos(i * math.pi / 5)) * r * k;
    final all = Path()..addPolygon([for (var i = 0; i < 10; i++) at(i, i.isEven ? 1 : .46)], true);
    if (s.width > 20) canvas.drawPath(all.shift(Offset(0, r * .1)), Paint()..color = const Color(0x99000000)..maskFilter = MaskFilter.blur(BlurStyle.normal, r * .12));
    final hi = on ? const Color(0xFFFFE9A8) : const Color(0xFF5A636E), mid = on ? const Color(0xFFFFB92E) : const Color(0xFF39414B), low = on ? const Color(0xFFA8650C) : const Color(0xFF20262D);
    // ten facets, lit from the upper left
    for (var i = 0; i < 10; i++) {
      final a = at(i, i.isEven ? 1 : .46), b = at(i + 1, i.isEven ? .46 : 1), m = (a + b) / 2 - c;
      final l = (-(m.dx + m.dy) / (m.distance * 1.4142) + 1) / 2, side = i.isEven ? .16 : -.16;
      final k = (l + side).clamp(0.0, 1.0);
      canvas.drawPath(Path()..addPolygon([c, a, b], true), Paint()..color = k > .5 ? Color.lerp(mid, hi, (k - .5) * 2)! : Color.lerp(low, mid, k * 2)!);
    }
    canvas.drawPath(all, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(.6, r * .04)
      ..color = on ? const Color(0xAAFFF3CF) : const Color(0x55FFFFFF));
  }

  @override
  bool shouldRepaint(covariant _StarPainter old) => old.on != on;
}

/// The end of a mission: the stars land one by one, each with what it was for.
class OpResults extends StatefulWidget {
  final Op op;
  final Loss? loss;
  final OpResult result;
  final OpPay? pay;
  final int coins, seasonWon;
  final VoidCallback onNext, onAgain, onMap;
  const OpResults({super.key, required this.op, required this.loss, required this.result, required this.pay, required this.coins, required this.seasonWon, required this.onNext, required this.onAgain, required this.onMap});

  @override
  State<OpResults> createState() => _OpResultsState();
}

class _OpResultsState extends State<OpResults> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200))..forward();
  late final _got = [widget.loss == null, for (final g in widget.op.goals) widget.loss == null && g.met(widget.result)];
  int _heard = 0;

  @override
  void initState() {
    super.initState();
    _c.addListener(() {
      final n = [for (var i = 0; i < 3; i++) if (_got[i] && _c.value > .2 + i * .17) i].length;
      if (n <= _heard) return;
      _heard = n;
      Sfx.instance.play('coin_get', volume: .8);
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget, won = w.loss == null, op = w.op, r = w.result, next = Ops.after(op), pad = MediaQuery.paddingOf(context);
    final acc = r.shots == 0 ? 0 : (r.hits * 100 / r.shots).round();
    Widget fact(String v, String l) => Expanded(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(v, textDirection: TextDirection.ltr, style: teko(23).copyWith(height: 1.05)),
            FittedBox(fit: BoxFit.scaleDown, child: Text(l, style: rubik(11, color: kHudDim, w: FontWeight.w400))),
          ]),
        );
    return Directionality(
      textDirection: Lang.direction,
      child: Stack(fit: StackFit.expand, children: [
        Image.asset('assets/ops/job_${op.job.name}.webp', fit: BoxFit.cover, errorBuilder: (_, __, ___) => const ColoredBox(color: kNavyDark)),
        DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(won ? 0xCC0B0E12 : 0xDD1A0B0A), Color(won ? 0xEE0B0E12 : 0xF2140808)]))),
        Padding(
          padding: EdgeInsets.fromLTRB(26 + pad.left, 14 + pad.top, 26 + pad.right, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FittedBox(fit: BoxFit.scaleDown, child: Text(won ? t('op_won') : t('op_lost'), style: title(44 * Lang.k, color: won ? opGold : const Color(0xFFFF7A6E)))),
            Text(won ? '${op.title} · ${op.chapter}-${op.index}' : t('loss_${w.loss!.name}'), textAlign: TextAlign.center, style: rubik(14, color: Colors.white70)),
            const SizedBox(height: 6),
            Expanded(
              child: AnimatedBuilder(
                animation: _c,
                builder: (_, __) => Row(children: [
                  for (var i = 0; i < 3; i++)
                    Expanded(
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Flexible(
                          child: FittedBox(
                            child: Stack(alignment: Alignment.center, children: [
                              const OpStar(false, size: 84),
                              if (_got[i] && _c.value > .12 + i * .17)
                                Transform.scale(scale: 2.4 - 1.4 * Curves.easeOutBack.transform(((_c.value - .12 - i * .17) / .14).clamp(0.0, 1.0)), child: const OpStar(true, size: 84)),
                            ]),
                          ),
                        ),
                        const SizedBox(height: 6),
                        SizedBox(
                          height: 34,
                          child: Text(i == 0 ? t('goal_done') : op.goals[i - 1].title, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: rubik(12.5, color: _got[i] ? Colors.white : Colors.white54, w: FontWeight.w500)),
                        ),
                      ]),
                    ),
                ]),
              ),
            ),
            Container(
              color: const Color(0x66000000),
              padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 8),
              child: Row(children: [
                fact('${r.killed}', t('ach_kills_n')),
                fact('$acc%', t('accuracy')),
                fact('${r.heads}', t('headshots')),
                fact(Goal.clock(r.secs), t('time')),
                Expanded(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Row(mainAxisAlignment: MainAxisAlignment.center, textDirection: TextDirection.ltr, children: [const CoinIcon(size: 17), const SizedBox(width: 4), Text('+${w.coins}', textDirection: TextDirection.ltr, style: teko(23, color: opGold).copyWith(height: 1.05))]),
                    FittedBox(fit: BoxFit.scaleDown, child: Text(t('coins'), style: rubik(11, color: kHudDim, w: FontWeight.w400))),
                  ]),
                ),
                if (Season.on) Expanded(flex: 2, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: SeasonLine(won: w.seasonWon))),
              ]),
            ),
            ResultOffer(lost: !won, coins: w.coins, xp: w.seasonWon, margin: const EdgeInsets.only(top: 8)),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: SlantButton(label: t('op_map'), color: kPanelHi, height: 44, onTap: w.onMap)),
              const SizedBox(width: 12),
              Expanded(child: SlantButton(label: t('op_again'), color: won ? kPanelHi : const Color(0xFF3F9A2A), height: 44, onTap: w.onAgain)),
              if (won && next != null) ...[
                const SizedBox(width: 12),
                Expanded(flex: 2, child: SlantButton(label: t('op_next'), color: const Color(0xFF3F9A2A), height: 44, onTap: w.onNext)),
              ],
            ]),
          ]),
        ),
      ]),
    );
  }
}
