import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'ad_view.dart';
import 'ads.dart';
import 'gear.dart';
import 'hud.dart';
import 'i18n.dart';
import 'loadout_screen.dart';
import 'reveal.dart';
import 'season.dart';
import 'settings.dart';
import 'signature.dart';
import 'ui.dart';
import 'wallet.dart';

const _acid = Color(0xFF8CFF2E), _gold = Color(0xFFFFC44D);

/// Season level and its bar in one line, for the end of a game. [all] is what
/// was won in total while [won] counts up.
class SeasonLine extends StatelessWidget {
  final int won;
  final int? all;
  const SeasonLine({super.key, required this.won, this.all});

  @override
  Widget build(BuildContext context) {
    final x = math.max(0, Season.xp - (all ?? won) + won);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Row(textDirection: TextDirection.ltr, children: [
        const Icon(Icons.bolt, color: _acid, size: 18),
        const SizedBox(width: 4),
        Expanded(child: Text('${t('season_n', [Season.id])}  ·  ${t('level_n', [Season.levelAt(x)])}', maxLines: 1, overflow: TextOverflow.ellipsis, style: rubik(12, color: _acid))),
        const SizedBox(width: 8),
        Text('+$won XP', textDirection: TextDirection.ltr, style: teko(18, color: _acid).copyWith(height: 1.1)),
      ]),
      const SizedBox(height: 3),
      ClipRRect(borderRadius: BorderRadius.circular(2), child: LinearProgressIndicator(value: Season.progressAt(x), minHeight: 5, color: _acid, backgroundColor: const Color(0x33FFFFFF))),
    ]);
  }
}

/// The way in from the lobby: the season's gun, the level and what waits.
class SeasonBanner extends StatelessWidget {
  final VoidCallback onTap;
  const SeasonBanner({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: Season.version,
        builder: (_, __, ___) {
          final n = Season.waiting.length;
          return Tap(
            onTap: onTap,
            child: Stack(clipBehavior: Clip.none, children: [
              Container(
                height: 54,
                padding: const EdgeInsets.fromLTRB(10, 4, 10, 5),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [Color(0xF2121A10), Color(0xF22A4A12)]),
                  border: Border.all(color: _acid.withValues(alpha: .55)),
                ),
                child: Row(textDirection: TextDirection.ltr, children: [
                  // the season's gun, lit from behind and larger than its frame
                  SizedBox(
                    width: 86,
                    child: DecoratedBox(
                      decoration: const BoxDecoration(gradient: RadialGradient(radius: .9, colors: [Color(0xB08CFF2E), Color(0x338CFF2E), Color(0x008CFF2E)], stops: [0, .5, 1])),
                      child: OverflowBox(
                        maxWidth: 112,
                        maxHeight: 60,
                        child: Transform.rotate(
                          angle: -.28,
                          child: ColorFiltered(
                            colorFilter: const ColorFilter.matrix([1.7, 0, 0, 0, 12, 0, 1.7, 0, 0, 16, 0, 0, 1.7, 0, 12, 0, 0, 0, 1, 0]),
                            child: Image.asset('assets/weapons/thumb_venom.png', width: 112, fit: BoxFit.contain, filterQuality: FilterQuality.medium),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                      FittedBox(fit: BoxFit.scaleDown, child: Text('${t('season_n', [Season.id])} · ${Season.name}', style: title(17 * Lang.k))),
                      const SizedBox(height: 1),
                      FittedBox(fit: BoxFit.scaleDown, child: Text(Season.on ? t('level_n', [Season.level]) : t('season_off'), style: title(14 * Lang.k, color: _acid))),
                      const SizedBox(height: 2),
                      LinearProgressIndicator(value: Season.progressAt(Season.xp), minHeight: 4, color: _acid, backgroundColor: const Color(0x33FFFFFF)),
                    ]),
                  ),
                ]),
              ),
              if (n > 0)
                Positioned(
                  right: -5,
                  top: -7,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 21),
                    height: 21,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    decoration: BoxDecoration(color: const Color(0xFFE0342C), borderRadius: BorderRadius.circular(11)),
                    child: Text('$n', style: rubik(12).copyWith(height: 1)),
                  ),
                ),
            ]),
          );
        },
      );
}

class SeasonScreen extends StatefulWidget {
  final bool missions;
  final VoidCallback? onCoins;
  const SeasonScreen({super.key, this.missions = false, this.onCoins});

  @override
  State<SeasonScreen> createState() => _SeasonScreenState();
}

class _SeasonScreenState extends State<SeasonScreen> {
  static const _cell = 96.0;
  late bool _missions = widget.missions;
  late final _scroll = ScrollController(initialScrollOffset: math.max(0, (Season.level - 2) * _cell));

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _tell(String s) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(s), duration: const Duration(seconds: 2)));

  /// A new gun goes straight into the player's hands.
  Future<void> _hold(Prize p) async {
    if (p.kind == PrizeKind.gun) await Loadout.wear(p.gun.weaponIndex, p.gun);
  }

  Future<void> _touch(int l, bool premium) async {
    final p = (premium ? Season.premium : Season.free)[l];
    if (p == null) return;
    if (!Season.canTake(l, premium: premium)) return _show(p, l, premium);
    if (await Season.take(l, premium: premium) == null) return;
    await _hold(p);
    if (mounted) await showReveal(context, [Reward.of(p)]);
  }

  Future<void> _all() async {
    final got = await Season.takeAll();
    for (final p in got) {
      await _hold(p);
    }
    if (mounted) await showReveal(context, Reward.all(got));
  }

  void _show(Prize p, int l, bool premium) => showDialog(
        context: context,
        builder: (ctx) => Directionality(textDirection: Lang.direction, child: Dialog(
          backgroundColor: kPanel,
          shape: const RoundedRectangleBorder(),
          child: SizedBox(
            width: 420,
            height: 250,
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(child: PrizePicture(p)),
                const SizedBox(height: 8),
                Text(p.title, textAlign: TextAlign.center, style: rubik(18)),
                if (p.kind == PrizeKind.gun || p.kind == PrizeKind.gear)
                  Text(p.kind == PrizeKind.gun ? p.gun.about : p.gear.about, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: rubik(12, color: Colors.white70, w: FontWeight.w400)),
                const SizedBox(height: 4),
                Text(
                  Season.got(l, premium: premium) ? t('owned') : (premium && !Season.paid ? '${t('premium_need')} · ${t('level_n', [l])}' : t('opens_at', [l])),
                  textAlign: TextAlign.center,
                  style: rubik(13, color: premium ? _gold : kMint),
                ),
              ]),
            ),
          ),
        )),
      );

  Future<void> _buy() async {
    final big = [for (final e in Season.premium.entries) if (e.value.special && e.value.kind != PrizeKind.up) e];
    final now = [for (final l in Season.premium.keys) if (l <= Season.level) l].length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(textDirection: Lang.direction, child: Dialog(
        backgroundColor: kNavy,
        shape: Border.all(color: _gold),
        insetPadding: const EdgeInsets.all(14),
        child: SizedBox(
          width: 600,
          height: 310,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: Text('${t('premium')} · ${t('season_n', [Season.id])} · ${Season.name}', style: title(28 * Lang.k, color: _gold))),
              Text(t('premium_info'), maxLines: 2, overflow: TextOverflow.ellipsis, style: rubik(12, color: Colors.white70, w: FontWeight.w400)),
              const SizedBox(height: 10),
              Expanded(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (final e in big.take(5))
                    Expanded(
                      flex: e.value.kind == PrizeKind.gun ? 2 : 1,
                      child: Container(
                        margin: const EdgeInsetsDirectional.only(end: 8),
                        padding: const EdgeInsets.all(6),
                        color: const Color(0x33FFC44D),
                        child: Column(children: [
                          Expanded(child: PrizePicture(e.value)),
                          const SizedBox(height: 4),
                          FittedBox(fit: BoxFit.scaleDown, child: Text(e.value.title, style: rubik(11))),
                          FittedBox(fit: BoxFit.scaleDown, child: Text(t('level_n', [e.key]), style: rubik(10, color: _gold))),
                        ]),
                      ),
                    ),
                ]),
              ),
              const SizedBox(height: 8),
              Text(t('premium_more', [Season.premium.length, now]), maxLines: 1, overflow: TextOverflow.ellipsis, style: rubik(12, color: kMint)),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: SlantButton(label: t('cancel'), color: kPanelHi, height: 42, fontSize: 18, onTap: () => Navigator.of(ctx).pop(false))),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: Tap(
                    onTap: () => Navigator.of(ctx).pop(true),
                    child: Container(
                      height: 42,
                      color: const Color(0xFFB07A12),
                      alignment: Alignment.center,
                      child: FittedBox(
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Text('${t('get_premium')}   ', style: title(20 * Lang.k)),
                          const CoinIcon(size: 20),
                          Text(' ${fmtNum(Season.price)}', style: title(22)),
                        ]),
                      ),
                    ),
                  ),
                ),
              ]),
            ]),
          ),
        ),
      )),
    );
    if (ok != true || !mounted) return;
    if (await Season.buy()) {
      await _all(); // everything already reached comes at once
    } else if (mounted) {
      _tell(t('no_coins'));
      if (widget.onCoins != null) {
        Navigator.of(context).pop();
        widget.onCoins!();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.of(context).padding;
    return Directionality(
      textDirection: Lang.direction,
      child: Scaffold(
        backgroundColor: kNavyDark,
        body: ArenaBackground(
          dim: .55,
          child: Padding(
            padding: EdgeInsets.fromLTRB(16 + pad.left, 8 + pad.top, 16 + pad.right, 10),
            child: ValueListenableBuilder(
              valueListenable: Season.version,
              builder: (_, __, ___) => Column(children: [
                SizedBox(
                  height: 34,
                  child: Row(textDirection: TextDirection.ltr, children: [
                    BarIcon(icon: Icons.chevron_left, onTap: () => Navigator.of(context).pop()),
                    const SizedBox(width: 12),
                    Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text('${t('season_n', [Season.id])} · ${Season.name}', style: title(26 * Lang.k, color: _acid)))),
                    const SizedBox(width: 18),
                    for (final (m, key) in const [(false, 'rewards'), (true, 'missions')])
                      Tap(
                        onTap: () => setState(() => _missions = m),
                        child: Container(
                          height: 30,
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: m == _missions ? _acid : Colors.transparent, width: 2))),
                          child: Text(t(key), style: title(18 * Lang.k, color: m == _missions ? Colors.white : Colors.white54)),
                        ),
                      ),
                    const Spacer(),
                    const CoinChip(),
                  ]),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    SizedBox(width: 178, child: _side()),
                    const SizedBox(width: 12),
                    Expanded(child: _missions ? _tasks() : _track()),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _side() {
    final l = Season.level, n = Season.waiting.length, top = l >= Season.levels;
    return Container(
      color: kPanel,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Padding(padding: const EdgeInsets.all(6), child: Text(t('level_n', [l]), style: title(46, color: _acid))),
          ),
        ),
        const SizedBox(height: 6),
        ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: Season.progressAt(Season.xp), minHeight: 7, color: _acid, backgroundColor: const Color(0x33FFFFFF))),
        const SizedBox(height: 4),
        FittedBox(fit: BoxFit.scaleDown, child: Text(!Season.on ? t('season_off') : (top ? t('top_level') : t('xp_left', [fmtNum(Season.startOf(l + 1) - Season.xp), l + 1])), style: rubik(11, color: Colors.white70, w: FontWeight.w400))),
        const SizedBox(height: 8),
        SlantButton(label: '${t('take_all')}${n > 0 ? ' ($n)' : ''}', color: kGo, height: 38, fontSize: 18, onTap: n > 0 ? _all : null),
        const SizedBox(height: 7),
        if (Season.paid)
          Container(height: 40, alignment: Alignment.center, decoration: BoxDecoration(border: Border.all(color: _gold)), child: FittedBox(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Text(t('premium_on'), style: title(16 * Lang.k, color: _gold)))))
        else
          SlantButton(label: t('get_premium'), color: const Color(0xFFB07A12), height: 40, fontSize: 18, onTap: Season.on ? _buy : null),
        if (Season.on)
          AdButton(
            spot: AdSpot.boost,
            label: t('av_boost', [Ads.rules[AdSpot.boost]!.reward]),
            height: 36,
            fontSize: 16,
            margin: const EdgeInsets.only(top: 7),
            onEarned: () async {
              final n = Ads.rules[AdSpot.boost]!.reward;
              Season.bonus(n);
              if (mounted) await showReveal(context, [xpReward(n)]);
            },
          ),
      ]),
    );
  }

  Widget _track() => Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // which row is which
        SizedBox(
          width: 24,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final (key, tone) in const [('free', Color(0xFFB8C4D0)), ('', _acid), ('premium', _gold)])
              key.isEmpty
                  ? const SizedBox(height: 24)
                  : Expanded(
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 3),
                        color: tone.withValues(alpha: .18),
                        alignment: Alignment.center,
                        child: RotatedBox(quarterTurns: Lang.rtl ? 1 : 3, child: FittedBox(child: Text(t(key), style: title(16 * Lang.k, color: tone)))),
                      ),
                    ),
          ]),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: ListView.builder(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            itemCount: Season.levels,
            itemExtent: _cell,
            itemBuilder: (_, i) {
              final l = i + 1, reached = l <= Season.level;
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(child: _prize(l, false)),
                Container(
                  height: 24,
                  alignment: Alignment.center,
                  color: reached ? const Color(0xFF3C6A16) : const Color(0xFF1C232B),
                  child: Text('$l', style: title(18, color: l == Season.level ? _acid : (reached ? Colors.white : Colors.white54))),
                ),
                Expanded(child: _prize(l, true)),
              ]);
            },
          ),
        ),
      ]);

  Widget _prize(int l, bool premium) {
    final p = (premium ? Season.premium : Season.free)[l];
    final can = Season.canTake(l, premium: premium), got = Season.got(l, premium: premium);
    final tone = premium ? _gold : const Color(0xFFB8C4D0);
    if (p == null) return Container(margin: const EdgeInsets.all(3), color: const Color(0x55141920));
    return Tap(
      onTap: () => _touch(l, premium),
      child: Container(
        margin: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: premium ? const [Color(0xF0322A18), Color(0xF0171410)] : const [Color(0xF0262D36), Color(0xF0141920)]),
          border: Border.all(color: can ? _acid : (p.special ? tone : tone.withValues(alpha: .25)), width: can || p.special ? 2 : 1),
        ),
        child: Stack(children: [
          Positioned.fill(
            child: Opacity(
              opacity: got ? .3 : (can || l <= Season.level + 5 || p.special ? 1 : .6),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(5, 5, 5, 4),
                child: Column(children: [
                  Expanded(child: PrizePicture(p)),
                  const SizedBox(height: 2),
                  FittedBox(fit: BoxFit.scaleDown, child: Text(p.kind == PrizeKind.coins ? '${p.n}' : p.title, style: rubik(11))),
                ]),
              ),
            ),
          ),
          if (got) const Center(child: Icon(Icons.check_circle, color: _acid, size: 30)),
          if (premium && !Season.paid) const Positioned(right: 3, top: 3, child: Icon(Icons.lock, size: 15, color: _gold, shadows: [Shadow(color: Colors.black, blurRadius: 4)])),
          if (can) Positioned(left: 0, right: 0, top: 0, child: Container(color: const Color(0xE6467A18), alignment: Alignment.center, child: FittedBox(child: Text(t('take'), style: rubik(11))))),
        ]),
      ),
    );
  }

  Widget _tasks() => Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (key, list, weekly) in [('daily_m', Season.daily, false), ('weekly_m', Season.weekly, true)])
          Expanded(
            child: Container(
              margin: EdgeInsetsDirectional.only(end: weekly ? 0 : 10),
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              color: kPanel,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(t(key), style: title(21 * Lang.k, color: weekly ? _gold : _acid)),
                for (final m in list) Expanded(child: _task(m, weekly)),
              ]),
            ),
          ),
      ]);

  Widget _task(Mission m, bool weekly) {
    final done = Season.done(m, weekly: weekly), n = done ? m.goal : Season.count(m, weekly: weekly);
    return Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text(m.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: rubik(12, color: done ? Colors.white54 : Colors.white, w: FontWeight.w400))),
        const SizedBox(width: 8),
        done ? const Icon(Icons.check_circle, size: 20, color: _acid) : Text('+${m.xp} XP', textDirection: TextDirection.ltr, style: teko(18, color: _acid).copyWith(height: 1.1)),
        if (!done && m.coins > 0) ...[
          const SizedBox(width: 7),
          Text('+${m.coins}', textDirection: TextDirection.ltr, style: teko(18, color: _gold).copyWith(height: 1.1)),
          const SizedBox(width: 2),
          const CoinIcon(size: 13),
        ],
      ]),
      const SizedBox(height: 4),
      Row(children: [
        Expanded(child: LinearProgressIndicator(value: n / m.goal, minHeight: 5, color: weekly ? _gold : _acid, backgroundColor: const Color(0x33FFFFFF))),
        const SizedBox(width: 8),
        Text('$n/${m.goal}', textDirection: TextDirection.ltr, style: teko(15, color: Colors.white70).copyWith(height: 1)),
      ]),
    ]);
  }
}

/// Settings row: the frame and the celebration the player owns.
class StylePicker extends StatelessWidget {
  final VoidCallback onChange;
  const StylePicker({super.key, required this.onChange});

  static bool get any => [for (final f in Settings.frames) 'frame_$f', for (final w in Settings.wins) 'win_$w'].any(Wallet.owns);

  @override
  Widget build(BuildContext context) {
    Widget chip(String label, bool on, VoidCallback tap) => Tap(
          onTap: () {
            tap();
            onChange();
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(color: const Color(0x33000000), border: Border.all(color: on ? _acid : Colors.white12, width: 2)),
            child: Text(label, style: rubik(12)),
          ),
        );
    return Wrap(spacing: 8, runSpacing: 6, children: [
      for (final f in Settings.frames)
        if (Wallet.owns('frame_$f')) chip(t('frame_$f'), Settings.frame == f, () => Settings.frame = Settings.frame == f ? '' : f),
      for (final w in Settings.wins)
        if (Wallet.owns('win_$w')) chip(t('win_$w'), Settings.win == w, () => Settings.win = Settings.win == w ? '' : w),
    ]);
  }
}
