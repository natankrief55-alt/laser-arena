import 'dart:async';

import 'package:flutter/material.dart';

import 'ads.dart';
import 'gear.dart';
import 'honour.dart';
import 'hud.dart';
import 'i18n.dart';
import 'progress.dart';
import 'reveal.dart';
import 'season.dart';
import 'ui.dart';
import 'wallet.dart';

const _gold = Color(0xFFFFC44D), _acid = Color(0xFF8CFF2E);

/// The sign on every button that opens an ad: a film frame with a play mark.
class AdMark extends StatelessWidget {
  final double size;
  const AdMark({super.key, this.size = 18});

  @override
  Widget build(BuildContext context) => Container(
        width: size * 1.35,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: const Color(0xFFFFFFFF), borderRadius: BorderRadius.circular(size * .2)),
        child: Icon(Icons.play_arrow, size: size * .95, color: const Color(0xFF12171D)),
      );
}

/// Season points as a reward.
Reward xpReward(int n) => Reward(
      picture: const FittedBox(child: Padding(padding: EdgeInsets.all(3), child: Icon(Icons.bolt, size: 40, color: _acid, shadows: [Shadow(color: _acid, blurRadius: 14)]))),
      title: '\u200E+$n XP',
      color: _acid,
    );

/// A rank that was just reached.
Reward rankReward(int xp) {
  final r = Progress.rankOf(xp);
  return Reward(picture: Image.asset(RankBadge.picture(r), fit: BoxFit.contain, filterQuality: FilterQuality.medium), title: t('rank_${Progress.ranks[r]}'), note: t('new_rank'), color: Progress.colors[r], special: true);
}

/// Watch an ad, then get something. Not there at all while it is not allowed
/// or no ad is waiting, so nobody presses for nothing.
class AdButton extends StatefulWidget {
  final AdSpot spot;
  final String label;
  final Future<void> Function() onEarned;
  final Future<void> Function()? before, after; // around the ad
  final double height, fontSize;
  final EdgeInsets margin; // only while it is shown
  final Widget? picture;
  final Color color;
  const AdButton({super.key, required this.spot, required this.label, required this.onEarned, this.before, this.after, this.height = 38, this.fontSize = 17, this.margin = EdgeInsets.zero, this.picture, this.color = const Color(0xFF3A3020)});

  @override
  State<AdButton> createState() => _AdButtonState();
}

class _AdButtonState extends State<AdButton> {
  bool _busy = false;

  Future<void> _go() async {
    if (_busy) return;
    setState(() => _busy = true);
    var got = false;
    try {
      await widget.before?.call();
      got = await Ads.watch(widget.spot);
    } finally {
      await widget.after?.call();
      if (mounted) setState(() => _busy = false);
    }
    if (got) await widget.onEarned();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: Ads.version,
        builder: (_, __, ___) {
          if (!_busy && !Ads.offers(widget.spot)) return const SizedBox.shrink();
          return Padding(
            padding: widget.margin,
            child: Tap(
              onTap: _busy ? null : _go,
              child: Container(
                height: widget.height,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(color: widget.color, border: Border.all(color: _gold.withValues(alpha: .75)), borderRadius: BorderRadius.circular(3)),
                alignment: Alignment.center,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    AdMark(size: widget.fontSize * .95),
                    const SizedBox(width: 9),
                    if (widget.picture != null) ...[SizedBox(width: widget.height * .8, height: widget.height * .8, child: widget.picture), const SizedBox(width: 6)],
                    Text(widget.label, style: title(widget.fontSize * Lang.k)),
                  ]),
                ),
              ),
            ),
          );
        },
      );
}

/// One offer for the end of a game: more of what was won, or a little help
/// after a loss. Never both, and gone once it was used.
class ResultOffer extends StatefulWidget {
  final bool lost;
  final int coins, xp; // won in this game
  final Future<void> Function()? before, after;
  final double height;
  final EdgeInsets margin;
  const ResultOffer({super.key, required this.lost, required this.coins, required this.xp, this.before, this.after, this.height = 36, this.margin = EdgeInsets.zero});

  @override
  State<ResultOffer> createState() => _ResultOfferState();
}

class _ResultOfferState extends State<ResultOffer> {
  bool _used = false;

  @override
  Widget build(BuildContext context) {
    if (_used) return const SizedBox.shrink();
    // promise only what the free limit still lets the player have
    final most = Ads.rules[AdSpot.twice]!.reward;
    final coins = Wallet.room(widget.coins > most ? most : widget.coins), xp = Season.on ? widget.xp.clamp(0, 400) : 0;
    if (!widget.lost && (coins >= 3 || xp >= 40)) {
      return AdButton(
        spot: AdSpot.twice,
        height: widget.height,
        margin: widget.margin,
        before: widget.before,
        after: widget.after,
        label: '${t('av_twice')}  ${[if (coins > 0) '\u200E+$coins\u200E ${t('coins')}', if (xp > 0) '\u200E+$xp XP\u200E'].join('  ')}',
        onEarned: () async {
          if (coins > 0) await Wallet.gift(coins);
          Season.bonus(xp);
          if (!mounted) return;
          setState(() => _used = true);
          await showReveal(context, [if (coins > 0) Reward.gotCoins(coins), if (xp > 0) xpReward(xp)]);
        },
      );
    }
    if (!widget.lost) return const SizedBox.shrink();
    final aid = Wallet.room(Ads.rules[AdSpot.aid]!.reward);
    return AdButton(
      spot: AdSpot.aid,
      height: widget.height,
      margin: widget.margin,
      before: widget.before,
      after: widget.after,
      picture: Image.asset(Gear.frag.image, fit: BoxFit.contain),
      label: aid > 0 ? t('av_aid', [aid]) : Gear.frag.title,
      onEarned: () async {
        await Wallet.buyGear({Gear.frag: 1}, 0);
        if (aid > 0) await Wallet.gift(aid);
        if (!mounted) return;
        setState(() => _used = true);
        await showReveal(context, [Reward.gear(Gear.frag, 1), if (aid > 0) Reward.gotCoins(aid)]);
      },
    );
  }
}

/// Down in training: get up again for an ad, or finish.
class SecondChance extends StatelessWidget {
  final Future<void> Function() onBack;
  final VoidCallback onEnd;
  final List<String> facts; // what going on is worth
  final Future<void> Function()? before, after; // around the ad: the camera rests
  const SecondChance({super.key, required this.onBack, required this.onEnd, this.before, this.after, this.facts = const []});

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: Lang.direction,
        child: Container(
          color: const Color(0xD9100607),
          alignment: Alignment.center,
          child: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              FittedBox(fit: BoxFit.scaleDown, child: Text(t('av_second'), style: title(48 * Lang.k, color: kHudRed))),
              const SizedBox(height: 4),
              Text(t('av_revive_d', [Ads.rules[AdSpot.revive]!.reward]), textAlign: TextAlign.center, style: rubik(14, color: Colors.white70, w: FontWeight.w400)),
              for (final f in facts)
                Padding(
                  padding: const EdgeInsets.only(top: 7),
                  child: FittedBox(fit: BoxFit.scaleDown, child: Text(f, style: title(20 * Lang.k, color: _gold))),
                ),
              const SizedBox(height: 18),
              AdButton(spot: AdSpot.revive, label: t('av_revive'), height: 56, fontSize: 28, color: const Color(0xFF2F7A22), margin: const EdgeInsets.only(bottom: 12), before: before, after: after, onEarned: onBack),
              SlantButton(label: t('av_end'), color: kPanelHi, height: 44, fontSize: 20, onTap: onEnd),
            ]),
          ),
        ),
      );
}

/// The supply chest: free every few hours, sooner for an ad.
class ChestCard extends StatefulWidget {
  const ChestCard({super.key});

  @override
  State<ChestCard> createState() => _ChestCardState();
}

class _ChestCardState extends State<ChestCard> {
  late final Timer _t = Timer.periodic(const Duration(seconds: 1), (_) => mounted ? setState(() {}) : null);

  @override
  void initState() {
    super.initState();
    _t.isActive;
  }

  @override
  void dispose() {
    _t.cancel();
    super.dispose();
  }

  Future<void> _open() async {
    final p = await Ads.openChest();
    if (!mounted) return;
    setState(() {});
    await showReveal(context, [p == null ? xpReward(Ads.chestXp) : Reward.of(p)]);
  }

  static String _clock(Duration d) => '${d.inHours}:${(d.inMinutes % 60).toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final left = Ads.chestIn, ready = left == Duration.zero;
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 6, 10, 8),
      decoration: BoxDecoration(color: const Color(0x55000000), border: Border.all(color: ready ? _gold : const Color(0x22FFFFFF))),
      child: Row(children: [
        SizedBox(width: 92, height: 74, child: Image.asset('assets/menu/chest.webp', fit: BoxFit.contain, filterQuality: FilterQuality.medium)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: Text(t('av_chest'), style: title(20 * Lang.k))),
            FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: Text(ready ? t('av_chest_now') : t('av_chest_in', [_clock(left)]), style: rubik(11.5, color: ready ? _gold : Colors.white60, w: FontWeight.w400))),
            const SizedBox(height: 5),
            if (ready)
              SlantButton(label: t('av_open'), color: kGo, height: 32, fontSize: 18, onTap: _open)
            else
              AdButton(spot: AdSpot.chest, label: t('av_open_now'), height: 32, fontSize: 15, onEarned: _open),
          ]),
        ),
      ]),
    );
  }
}

/// A shield for the next game: offered before it, never inside it.
class ShieldOffer extends StatelessWidget {
  final double height;
  const ShieldOffer({super.key, this.height = 32});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: Ads.version,
        builder: (_, __, ___) {
          final picture = Image.asset(Gear.shield.image, fit: BoxFit.contain);
          if (!Ads.shieldNext) {
            return AdButton(
              spot: AdSpot.shield,
              label: t('av_shield'),
              height: height,
              fontSize: 15,
              picture: picture,
              onEarned: () async {
                await Ads.keepShield();
                if (context.mounted) await showReveal(context, [Reward(picture: picture, title: Gear.shield.title, note: t('av_shield_d'), color: const Color(0xFF6FC3FF))]);
              },
            );
          }
          return Container(
            height: height,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(color: const Color(0xCC10202C), border: Border.all(color: const Color(0xFF6FC3FF))),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(width: height * .8, height: height * .8, child: picture),
                const SizedBox(width: 6),
                Text(t('av_shield_on'), style: title(15 * Lang.k, color: const Color(0xFFBFE6FF))),
              ]),
            ),
          );
        },
      );
}
