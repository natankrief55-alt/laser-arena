import 'dart:async';

import 'package:flutter/material.dart';

import 'ad_view.dart';
import 'ads.dart';
import 'gear.dart';
import 'hud.dart';
import 'i18n.dart';
import 'insights.dart';
import 'loadout_screen.dart';
import 'remote_config.dart';
import 'reveal.dart';
import 'season.dart';
import 'settings.dart';
import 'shop.dart';
import 'signature.dart';
import 'store.dart';
import 'token.dart';
import 'ui.dart';
import 'wallet.dart';
import 'weapons.dart';

enum StoreSection { deals, gear, guns, style, coins }

/// The store: sections on the side, big pictures, one price per button.
class StoreTab extends StatefulWidget {
  final VoidCallback onSpin;
  final ValueChanged<Weapon> onTry;
  final StoreSection start;
  final VoidCallback? onSeason;
  const StoreTab({super.key, required this.onSpin, required this.onTry, this.start = StoreSection.deals, this.onSeason});

  @override
  State<StoreTab> createState() => _StoreTabState();
}

class _StoreTabState extends State<StoreTab> {
  late StoreSection _at = widget.start;
  Gear _gear = Gear.smoke;
  Signature _gun = Signature.all.first;

  late final StreamSubscription _ends = Shop.ends.listen((e) {
    if (mounted && e != ShopEnd.cancelled) _tell(t(e == ShopEnd.waiting ? 'pay_wait' : 'pay_fail'));
  });

  
  void initState() {
    super.initState();
    _ends;
    if (Shop.version.value == 0) Shop.start();
  }

  
  void dispose() {
    _ends.cancel();
    super.dispose();
  }

  void _tell(String s) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(s), duration: const Duration(seconds: 2)));

  Future<bool> _sure(String name, int price) async {
    if (Wallet.coins.value < price) {
      _tell(t('no_coins'));
      setState(() => _at = StoreSection.coins);
      return false;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kPanel,
        shape: const RoundedRectangleBorder(),
        title: Text(name, style: rubik(20)),
        content: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(t('buy_for'), style: rubik(15, w: FontWeight.w400)),
          const CoinIcon(size: 18),
          Text(' ${fmtNum(price)}', style: rubik(15)),
        ]),
        actions: [
          TextButton(
              onPressed: () {
                Tap.click();
                Navigator.of(ctx).pop(false);
              },
              child: Text(t('cancel'))),
          FilledButton(
              onPressed: () {
                Tap.click();
                Navigator.of(ctx).pop(true);
              },
              child: Text(t('buy'))),
        ],
      ),
    );
    return ok == true && mounted;
  }

  Future<void> _buyGear(Map<Gear, int> what, int price, String name, {String? once}) async {
    if (!await _sure(name, price)) return;
    if (await Wallet.buyGear(what, price, once: once) && mounted) await showReveal(context, [for (final e in what.entries) Reward.gear(e.key, e.value)]);
    if (mounted) setState(() {});
  }

  Future<void> _own(String id, int price, String name) async {
    if (!await _sure(name, price)) return;
    if (await Wallet.buy(id, price) && mounted) {
      final gun = Signature.byId(id);
      await showReveal(context, [
        if (gun != null)
          Reward.of(Prize(PrizeKind.gun, id, 1))
        else if (id.startsWith('laser'))
          Reward.of(Prize(PrizeKind.laser, id.substring(5), 1))
        else
          Reward(picture: Image.asset(Gear.frag.image, fit: BoxFit.contain), title: name, note: t('grenades_desc'), count: Store.grenadesPerLife, color: const Color(0xFF9CC45A), special: true),
      ]);
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: 136,
          child: ListView(padding: EdgeInsets.zero, children: [
            for (final s in StoreSection.values)
              Tap(
                onTap: () => setState(() {
                  _at = s;
                  Insights.event('store_open', {'part': s.name});
                }),
                child: Container(
                  height: 42,
                  margin: const EdgeInsets.only(bottom: 5),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: AlignmentDirectional.centerStart,
                  decoration: BoxDecoration(
                    color: s == _at ? const Color(0xF0343D48) : const Color(0xB3141920),
                    border: BorderDirectional(start: BorderSide(color: s == _at ? const Color(0xFFE9C46A) : Colors.transparent, width: 3)),
                  ),
                  child: FittedBox(fit: BoxFit.scaleDown, child: Text(t('sec_${s.name}'), style: title(19 * Lang.k, color: s == _at ? Colors.white : Colors.white70))),
                ),
              ),
          ]),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: switch (_at) {
            StoreSection.deals => _deals(),
            StoreSection.gear => _gears(),
            StoreSection.guns => _guns(),
            StoreSection.style => _style(),
            StoreSection.coins => _coins(),
          },
        ),
      ]);

  Widget _price(int p, {int? was, double size = 20}) => Row(mainAxisSize: MainAxisSize.min, textDirection: TextDirection.ltr, children: [
        CoinIcon(size: size * .85),
        const SizedBox(width: 5),
        Text(fmtNum(p), style: title(size)),
        if (was != null && was > p) ...[
          const SizedBox(width: 7),
          Text(fmtNum(was), style: title(size * .72, color: Colors.white54).copyWith(decoration: TextDecoration.lineThrough, decorationColor: Colors.white54)),
        ],
      ]);

  Widget _buyButton(Widget child, VoidCallback? onTap, {Color color = kGo, double height = 40}) => Tap(
        onTap: onTap,
        child: Container(
          height: height,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(color: onTap == null ? const Color(0xFF2A323C) : color, borderRadius: BorderRadius.circular(3)),
          child: FittedBox(fit: BoxFit.scaleDown, child: child),
        ),
      );

  // ---- deals

  Widget _deals() {
    final now = DateTime.now(), deal = Economy.deal(now), price = Economy.dealPrice(now), was = deal.rule.price * 5;
    final had = Wallet.owns('starter');
    return Column(children: [
      Expanded(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (!had)
            Expanded(
              flex: 6,
              child: GlossCard(
                colors: const [Color(0xFFB08A4A), Color(0xFF3A2A12)],
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: FittedBox(alignment: AlignmentDirectional.centerStart, fit: BoxFit.scaleDown, child: Text(t('starter'), style: title(28 * Lang.k)))),
                    Tag('\u200e-${100 - (Economy.starterPrice * 100 / Economy.starterWorth).round()}%', color: kRed),
                  ]),
                  Text(t('once'), style: rubik(12, color: Colors.white60, w: FontWeight.w400)),
                  Expanded(
                    child: Row(children: [
                      for (final e in Economy.starter.entries)
                        Expanded(
                          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                            Flexible(child: Image.asset(e.key.image, fit: BoxFit.contain)),
                            Text('×${e.value}', textDirection: TextDirection.ltr, style: title(18)),
                          ]),
                        ),
                    ]),
                  ),
                  _buyButton(_price(Economy.starterPrice, was: Economy.starterWorth), () => _buyGear(Economy.starter, Economy.starterPrice, t('starter'), once: 'starter')),
                ]),
              ),
            ),
          if (!had) const SizedBox(width: 10),
          Expanded(
            flex: 4,
            child: GlossCard(
              colors: const [Color(0xFFB23A34), Color(0xFF3A1412)],
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: FittedBox(alignment: AlignmentDirectional.centerStart, fit: BoxFit.scaleDown, child: Text(t('week_deal'), style: title(24 * Lang.k)))),
                  const SizedBox(width: 6),
                  Tag('\u200e-${100 - (price * 100 / was).round()}%', color: kRed),
                ]),
                Expanded(child: Center(child: Image.asset(deal.image, fit: BoxFit.contain))),
                FittedBox(fit: BoxFit.scaleDown, child: Text('${deal.title}  ×5', style: rubik(15))),
                const SizedBox(height: 6),
                SizedBox(width: double.infinity, child: _buyButton(_price(price, was: was), () => _buyGear({deal: 5}, price, '${deal.title} ×5'))),
              ]),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 10),
      Row(children: [
      Expanded(child: Tap(
        onTap: widget.onSpin,
        child: Container(
          height: 54,
          decoration: BoxDecoration(color: kPanel, border: Border.all(color: kMint.withValues(alpha: 0.4))),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(children: [
            const Icon(Icons.casino_outlined, color: kMint, size: 28),
            const SizedBox(width: 10),
            Flexible(flex: 3, child: FittedBox(fit: BoxFit.scaleDown, child: Text(t('daily_spin'), style: title(22 * Lang.k)))),
            const SizedBox(width: 10),
            Expanded(flex: 2, child: Text(Wallet.canSpin ? t('spin_waiting') : t('tomorrow'), maxLines: 1, overflow: TextOverflow.ellipsis, style: rubik(12, color: Colors.white60, w: FontWeight.w400))),
            Tag(t('free'), color: kGo),
          ]),
        ),
      )),
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 235),
        child: AdButton(
          spot: AdSpot.smoke,
          label: t('av_smoke'),
          height: 54,
          margin: const EdgeInsetsDirectional.only(start: 10).resolve(Lang.direction),
          picture: Image.asset(Gear.smoke.image, fit: BoxFit.contain),
          onEarned: () async {
            await Wallet.buyGear({Gear.smoke: 1}, 0);
            if (mounted) await showReveal(context, [Reward.gear(Gear.smoke, 1)]);
          },
        ),
      ),
      ]),
    ]);
  }

  // ---- tactical items

  Widget _gears() {
    final g = _gear;
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        flex: 6,
        child: LayoutBuilder(
          builder: (_, box) => GridView.count(
            padding: EdgeInsets.zero,
            crossAxisCount: 4,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: ((box.maxWidth - 24) / 4) / ((box.maxHeight - 8) / 2).clamp(70, 400),
            children: [
              for (final x in Gear.values)
                Tap(
                  onTap: () => setState(() => _gear = x),
                  child: GlossCard(
                    colors: [x.thrown ? const Color(0xFF7C8C5A) : const Color(0xFF3E6FA8), kNavyDark],
                    selected: x == g,
                    padding: const EdgeInsets.fromLTRB(6, 5, 6, 7),
                    child: Column(children: [
                      Expanded(
                        child: Stack(children: [
                          Positioned.fill(child: Image.asset(x.image, fit: BoxFit.contain)),
                          if (Wallet.stock(x) > 0)
                            PositionedDirectional(
                              end: 0,
                              top: 0,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6),
                                decoration: BoxDecoration(color: const Color(0xFFE9C46A), borderRadius: BorderRadius.circular(8)),
                                child: Text('${Wallet.stock(x)}', style: teko(15, color: Colors.black)),
                              ),
                            ),
                        ]),
                      ),
                      const SizedBox(height: 2),
                      FittedBox(fit: BoxFit.scaleDown, child: Text(x.title, style: rubik(12))),
                    ]),
                  ),
                ),
            ],
          ),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        flex: 4,
        child: Container(
          color: kPanel,
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    FittedBox(fit: BoxFit.scaleDown, child: Text(g.title, style: title(25 * Lang.k))),
                    const SizedBox(height: 3),
                    Flexible(child: Text(g.about, maxLines: 4, overflow: TextOverflow.ellipsis, style: rubik(12, color: Colors.white70, w: FontWeight.w400))),
                    const SizedBox(height: 4),
                    Text(t('have_n', [Wallet.stock(g)]), style: rubik(12, color: kMint)),
                  ]),
                ),
                SizedBox(width: 84, child: Image.asset(g.image, fit: BoxFit.contain)),
              ]),
            ),
            for (final n in const [1, 5, 10])
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: _buyButton(
                  Row(mainAxisSize: MainAxisSize.min, textDirection: TextDirection.ltr, children: [
                    Text('×$n', style: title(20)),
                    const SizedBox(width: 16),
                    _price(g.packPrice(n), was: g.rule.price * n),
                  ]),
                  () => _buyGear({g: n}, g.packPrice(n), '${g.title} ×$n'),
                  color: n == 10 ? kGo : kPanelHi,
                  height: 36,
                ),
              ),
          ]),
        ),
      ),
    ]);
  }

  // ---- rare guns

  Widget _guns() {
    final s = _gun, lvl = Wallet.level(s), shown = lvl == 0 ? 1 : lvl, w = s.at(shown), worn = Loadout.wornOn(s.weaponIndex) == s;
    final up = Wallet.upgradePrice(s), extra = Signature.extraRounds(weapons[s.weaponIndex].mag, shown);
    Widget perk(IconData i, String text) => Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Row(children: [
            Icon(i, size: 15, color: s.color),
            const SizedBox(width: 6),
            Expanded(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: rubik(12, w: FontWeight.w400))),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: Container(
          decoration: BoxDecoration(
            gradient: RadialGradient(center: const Alignment(-.2, 0), radius: 1, colors: [s.color.withValues(alpha: .30), const Color(0xE6101418)]),
            border: Border(bottom: BorderSide(color: s.color, width: 3)),
          ),
          padding: const EdgeInsets.all(12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(textDirection: TextDirection.ltr, children: [
                  Text(s.code, style: title(34, color: Color.lerp(s.color, Colors.white, .35)!)),
                  const SizedBox(width: 12),
                  if (lvl > 0) Tag(t('level_n', [lvl]), color: s.color),
                ]),
                Expanded(child: Center(child: Image.asset(w.thumb, fit: BoxFit.contain, filterQuality: FilterQuality.medium))),
                Text(s.about, maxLines: 2, overflow: TextOverflow.ellipsis, style: rubik(12, color: Colors.white70, w: FontWeight.w400)),
              ]),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 196,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(textDirection: TextDirection.ltr, children: [
                  for (var i = 1; i <= Signature.maxLevel; i++)
                    Expanded(child: Container(height: 5, margin: const EdgeInsets.only(right: 3), color: i <= lvl ? s.color : Colors.white24)),
                ]),
                const SizedBox(height: 4),
                perk(Icons.autorenew, t('perk_reload', [((1 - Signature.reload(shown)) * 100).round()])),
                perk(Icons.gps_fixed, t('perk_steady', [((1 - Signature.spread(shown)) * 100).round()])),
                if (extra > 0) perk(Icons.add_box_outlined, t('perk_mag', [extra])),
                perk(Icons.groups, t('seen_by_all')),
                const Spacer(),
                _buyButton(Text(t('try_free'), style: title(18 * Lang.k)), () => widget.onTry(w), color: kPanelHi, height: 34),
                const SizedBox(height: 6),
                if (lvl == 0 && !s.forSale)
                  _buyButton(Text(t('in_season'), style: title(18 * Lang.k)), widget.onSeason)
                else if (lvl == 0)
                  _buyButton(_price(s.price), () async {
                    await _own(s.id, s.price, s.title);
                    if (Wallet.owns(s.id)) await Loadout.wear(s.weaponIndex, s);
                    if (mounted) setState(() {});
                  })
                else ...[
                  _buyButton(Text(t(worn ? 'equipped' : 'equip'), style: title(18 * Lang.k)), () async {
                    await Loadout.wear(s.weaponIndex, worn ? null : s);
                    if (!worn) await Loadout.save(s.weaponIndex);
                    if (mounted) setState(() {});
                  }, color: worn ? kPanelHi : kGo, height: 34),
                  if (up != null) ...[
                    const SizedBox(height: 6),
                    _buyButton(
                      Row(mainAxisSize: MainAxisSize.min, children: [Text('${t('upgrade')}  ', style: title(17 * Lang.k)), _price(up, size: 18)]),
                      () async {
                        if (!await _sure('${s.title} · ${t('level_n', [lvl + 1])}', up)) return;
                        if (await Wallet.upgrade(s) && mounted) await showReveal(context, [Reward(picture: PrizePicture(Prize(PrizeKind.up, s.id, 1)), title: '${s.title} · ${t('level_n', [Wallet.level(s)])}', color: s.color, special: true)]);
                        if (mounted) setState(() {});
                      },
                      color: Color.lerp(s.color, Colors.black, .45)!,
                      height: 34,
                    ),
                  ],
                ],
              ]),
            ),
          ]),
        ),
      ),
      const SizedBox(height: 8),
      SizedBox(
        height: 62,
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final x in Signature.all)
            Expanded(
              child: Tap(
                onTap: () => setState(() => _gun = x),
                child: Container(
                  margin: const EdgeInsetsDirectional.only(end: 8),
                  child: GlossCard(
                    colors: [x.color, kNavyDark],
                    selected: x == s,
                    padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
                    child: Row(children: [
                      Expanded(child: Image.asset(x.at(1).thumb, fit: BoxFit.contain)),
                      const SizedBox(width: 8),
                      Icon(Wallet.owns(x.id) ? Icons.check_circle : Icons.lock_outline, size: 17, color: Wallet.owns(x.id) ? kMint : Colors.white38),
                    ]),
                  ),
                ),
              ),
            ),
        ]),
      ),
    ]);
  }

  // ---- laser colours and the grenade pouch

  Widget _style() {
    Widget item(String id, int price, String name, String desc, Widget picture, Color color) {
      final owned = Wallet.owns(id);
      return Tap(
        onTap: owned ? null : () => _own(id, price, name),
        child: GlossCard(
          colors: [color, kNavyDark],
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Center(child: picture)),
            FittedBox(fit: BoxFit.scaleDown, child: Text(name, style: rubik(15))),
            Text(desc, maxLines: 2, overflow: TextOverflow.ellipsis, style: rubik(11, color: Colors.white60, w: FontWeight.w400)),
            const SizedBox(height: 4),
            owned ? Text(t('owned'), style: rubik(13, color: kMint)) : _price(price),
          ]),
        ),
      );
    }

    final items = [
      for (var i = 1; i < Settings.seasonLaser; i++)
        item(
          'laser$i',
          RC.laserPrice,
          t('laser_item', [Settings.laserNames[i]]),
          t('laser_desc'),
          Container(
            height: 5,
            margin: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(3),
              boxShadow: [for (final r in const [4.0, 12.0, 24.0]) BoxShadow(color: Settings.laserColors[i], blurRadius: r, spreadRadius: r / 8)],
            ),
          ),
          Settings.laserColors[i],
        ),
      item('grenades', Store.grenadesPrice, t('grenades'), '×${Store.grenadesPerLife} · ${t('grenades_desc')}', Image.asset(Gear.frag.image, fit: BoxFit.contain), const Color(0xFF7C8C5A)),
    ];
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final w in items) Expanded(child: Padding(padding: const EdgeInsetsDirectional.only(end: 8), child: w)),
    ]);
  }

  // ---- coins

  /// A pack for real money: the phone's own store asks and charges.
  Future<void> _pay(int slot) async {
    final p = RC.packs[slot];
    Insights.event('pack_tap', {'slot': slot + 1, 'open': Shop.sells(slot) ? 1 : 0});
    if (!Shop.sells(slot)) return _pack(p.coins, p.price);
    await Shop.buy(slot);
  }

  Future<void> _pack(int coins, double price) => showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: kPanel,
          shape: const RoundedRectangleBorder(),
          title: Text('${fmtNum(coins)} L-COINS', style: title(28)),
          content: Text(t('buy_info', ['₪${price.toStringAsFixed(2)}']), style: rubik(14, w: FontWeight.w400)),
          actions: [
            TextButton(
                onPressed: () {
                  Tap.click();
                  Navigator.of(ctx).pop();
                },
                child: Text(t('got_it'))),
          ],
        ),
      );

  Widget _coins() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final (i, p) in RC.packs.indexed)
              Expanded(
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: GlossCard(
                    colors: const [Color(0xFFB08A4A), Color(0xFF15254D)],
                    padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
                    child: Column(children: [
                      Expanded(
                        child: Stack(alignment: Alignment.center, children: [
                          for (var k = i.clamp(0, 3); k >= 0; k--) Transform.translate(offset: Offset(k * 7.0, -k * 5.0), child: CoinIcon(size: 40.0 + i * 5)),
                        ]),
                      ),
                      FittedBox(child: Text(fmtNum(p.coins), style: title(26))),
                      SizedBox(height: 16, child: p.bonus > 0 ? FittedBox(child: Text(t('bonus', [p.bonus]), style: rubik(11, color: kMint, w: FontWeight.w400))) : null),
                      const SizedBox(height: 6),
                      SizedBox(width: double.infinity, child: ValueListenableBuilder(
                        valueListenable: Shop.version,
                        builder: (_, __, ___) => _buyButton(
                          Shop.busy
                              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                              : FittedBox(child: Text(Shop.price(i) ?? '₪${p.price.toStringAsFixed(2)}', textDirection: TextDirection.ltr, style: title(18))),
                          Shop.busy ? null : () => _pay(i),
                          color: kBlue,
                          height: 36,
                        ),
                      )),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
        if (Economy.weekly > 0) ...[
          const SizedBox(height: 10),
          Text(t('week_free', [Wallet.weekGot.clamp(0, Economy.weekly), Economy.weekly]), style: rubik(12, color: Colors.white70, w: FontWeight.w400)),
          const SizedBox(height: 4),
          LinearProgressIndicator(value: (Wallet.weekGot / Economy.weekly).clamp(0.0, 1.0), minHeight: 4, color: const Color(0xFFE9C46A), backgroundColor: Colors.white12),
        ],
      ]);
}
