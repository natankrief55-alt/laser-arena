import 'package:flutter/material.dart';

import 'honour.dart';
import 'hud.dart';
import 'i18n.dart';
import 'progress.dart';
import 'season.dart';
import 'ui.dart';

/// The player on the home screen: a soldier in a frame of the rank's metal,
/// the name, the rank and the way to the next one.
class PlayerPlate extends StatelessWidget {
  final String name;
  final VoidCallback onTap;
  const PlayerPlate({super.key, required this.name, required this.onTap});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: Progress.xp,
        builder: (_, x, __) {
          final r = Progress.rankOf(x), col = Progress.colors[r], left = Progress.missing(x);
          return Tap(
            onTap: onTap,
            child: Container(
              height: 78,
              decoration: BoxDecoration(
                gradient: LinearGradient(begin: AlignmentDirectional.centerStart, end: AlignmentDirectional.centerEnd, colors: [Color.lerp(const Color(0xF0141920), col, .30)!, const Color(0xE6141920)]),
                border: Border(bottom: BorderSide(color: col, width: 2)),
              ),
              child: Row(children: [
                Container(
                  width: 78,
                  padding: const EdgeInsets.all(2.5),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.lerp(col, Colors.white, .65)!, col, Color.lerp(col, Colors.black, .55)!, Color.lerp(col, Colors.white, .3)!]),
                  ),
                  child: const _Portrait(),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(10, 5, 8, 6),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      Row(children: [
                        Flexible(child: FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: Text(name, maxLines: 1, style: title(24 * Lang.k)))),
                        const SizedBox(width: 5),
                        StreakTag(Honour.streak),
                      ]),
                      Row(children: [
                        RankBadge(x, size: 22),
                        const SizedBox(width: 2),
                        Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(t('rank_${Progress.ranks[r]}'), style: rubik(13, color: Color.lerp(col, Colors.white, .25)!)))),
                      ]),
                      LinearProgressIndicator(value: left == null ? 1 : Progress.toNext(x).clamp(0.0, 1.0), minHeight: 4, color: col, backgroundColor: Colors.white12),
                    ]),
                  ),
                ),
              ]),
            ),
          );
        },
      );
}

/// Head and shoulders out of the big menu picture.
class _Portrait extends StatelessWidget {
  const _Portrait();
  // where they are in ffa.webp (900 x 700)
  static const _x = 282.0, _y = 146.0, _side = 206.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, b) {
        final k = b.maxWidth / _side;
        return ClipRect(
          child: Stack(children: [
            Positioned(
              left: -_x * k,
              top: -_y * k,
              width: 900 * k,
              height: 700 * k,
              child: ColorFiltered(
                colorFilter: const ColorFilter.matrix([1.35, 0, 0, 0, 10, 0, 1.35, 0, 0, 10, 0, 0, 1.4, 0, 14, 0, 0, 0, 1, 0]),
                child: Image.asset('assets/menu/ffa.webp', fit: BoxFit.fill, filterQuality: FilterQuality.medium),
              ),
            ),
          ]),
        );
      });
}

/// Today's missions, always in sight; opens them.
class TodayChip extends StatelessWidget {
  final VoidCallback onTap;
  const TodayChip({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: Season.version,
        builder: (_, __, ___) {
          final all = Season.daily, done = all.where((m) => Season.done(m, weekly: false)).length;
          final full = all.fold(0.0, (a, m) => a + (Season.done(m, weekly: false) ? 1 : Season.count(m, weekly: false) / m.goal)) / all.length;
          const gold = Color(0xFFE9C46A);
          return Tap(
            onTap: onTap,
            child: Container(
              height: 30,
              padding: const EdgeInsets.symmetric(horizontal: 9),
              decoration: BoxDecoration(color: const Color(0x99141920), borderRadius: BorderRadius.circular(4), border: Border.all(color: gold.withValues(alpha: .45))),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(
                  width: 19,
                  height: 19,
                  child: Stack(alignment: Alignment.center, children: [
                    CircularProgressIndicator(value: full.clamp(0.0, 1.0), strokeWidth: 2.4, color: gold, backgroundColor: Colors.white12),
                    Icon(done == all.length ? Icons.check : Icons.gps_fixed, size: 11, color: gold),
                  ]),
                ),
                const SizedBox(width: 7),
                ConstrainedBox(constraints: const BoxConstraints(maxWidth: 96), child: FittedBox(fit: BoxFit.scaleDown, child: Text(t('missions'), style: title(16 * Lang.k)))),
                const SizedBox(width: 6),
                Text('$done/${all.length}', textDirection: TextDirection.ltr, style: teko(16, color: gold)),
              ]),
            ),
          );
        },
      );
}
