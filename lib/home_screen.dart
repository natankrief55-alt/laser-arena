import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ad_view.dart';
import 'ads.dart';
import 'alive.dart';
import 'game_screen.dart';
import 'gear.dart';
import 'bgm.dart';
import 'honour.dart';
import 'hud.dart';
import 'i18n.dart';
import 'language_screen.dart';
import 'loadout_screen.dart';
import 'match.dart';
import 'operations.dart';
import 'operations_screen.dart';
import 'progress.dart';
import 'remote_config.dart';
import 'reveal.dart';
import 'room_screen.dart';
import 'season.dart';
import 'season_screen.dart';
import 'settings.dart';
import 'settings_screen.dart';
import 'shop.dart';
import 'signature.dart';
import 'store_screen.dart';
import 'token.dart';
import 'turn_gun.dart';
import 'ui.dart';
import 'wallet.dart';
import 'weapons.dart';

/// Main menu: HOME · BLASTERS · STANDINGS · STORE, like a full console game.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

enum _Sub { none, modes, room }

const _rarity = ['rare', 'uncommon', 'rare', 'epic'];
const _rarityColor = [Color(0xFF6C8296), Color(0xFF7C8C5A), Color(0xFF6C8296), Color(0xFFB08A4A)];

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;
  final _pages = PageController();

  void _go(int i) => _pages.animateToPage(i, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);
  _Sub _sub = _Sub.none;
  bool _teams = false;
  String _name = '';
  int _color = 0;
  bool _busy = false;
  String _msg = '';

  @override
  void initState() {
    super.initState();
    Bgm.instance.enter(this, Scene.menu);
    Future.wait([Loadout.load(), Wallet.load(), Settings.load(), Progress.load(), Honour.load()]).then((_) async {
      await Ops.load();
      await Ads.load();
      await Season.load(); // gives rewards, so the wallet comes first
      if (mounted) setState(() {});
      final p = await SharedPreferences.getInstance();
      final gift = _dailyGift(p); // also without a network
      await RC.start(name: p.getString('name') ?? '', coins: Wallet.coins.value);
      Shop.start();
      Standings.refresh().catchError((_) {});
      await gift;
      if (RC.pendingGrant > 0) {
        await Wallet.addCoins(RC.pendingGrant);
        final n = RC.pendingGrant;
        RC.pendingGrant = 0;
        if (mounted) await showReveal(context, [Reward.gotCoins(n)]);
      }
    });
    RC.version.addListener(_rc);
    Shop.version.addListener(_paid);
    SharedPreferences.getInstance().then((p) {
      if (!mounted) return;
      setState(() {
        _name = p.getString('name') ?? '';
        _color = p.getInt('color') ?? 0;
      });
      if (_name.isEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _settings(first: true));
    });
  }

  /// The day's free spin comes by itself, once, the first time the lobby opens.
  Future<void> _dailyGift(SharedPreferences p) async {
    final n = DateTime.now(), day = '${n.year}-${n.month}-${n.day}';
    if (!mounted || (p.getString('name') ?? '').isEmpty || !Wallet.canSpin || p.getString('giftShown') == day) return;
    if (_sub != _Sub.none || ModalRoute.of(context)?.isCurrent != true) return;
    await p.setString('giftShown', day);
    await _spin();
  }

  /// Bought coins came. Never over a game: then they are shown on the way back.
  void _paid() {
    if (!mounted || Shop.arrived == 0 || ModalRoute.of(context)?.isCurrent != true) return;
    showReveal(context, [Reward.gotCoins(Shop.claim())]);
  }

  void _rc() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    RC.version.removeListener(_rc);
    Shop.version.removeListener(_paid);
    Bgm.instance.leave(this);
    _pages.dispose();
    super.dispose();
  }

  bool _blocked({bool online = false}) {
    String? msg;
    if (RC.maintenance) msg = RC.maintenanceText.isEmpty ? t('maintenance') : RC.maintenanceText;
    if (online && RC.banned) msg = t('banned');
    if (msg == null) return false;
    showDialog(context: context, builder: (ctx) => AlertDialog(backgroundColor: kPanel, content: Text(msg!, style: rubik(15, w: FontWeight.w400))));
    return true;
  }

  Future<void> _saveProfile() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('name', _name);
    await p.setInt('color', _color);
  }

  bool _needName() {
    if (_name.trim().isEmpty) {
      _settings(first: true);
      return true;
    }
    return false;
  }

  (int, int) _best = (0, 0); // waves reached against soldiers and drones

  void _operations({bool feats = false}) {
    if (_needName() || _blocked()) return;
    Navigator.of(context)
        .push(MaterialPageRoute(
            builder: (_) => OperationsScreen(
                  feats: feats,
                  play: (op) => Navigator.of(context).push<Op>(MaterialPageRoute(builder: (_) => GameScreen(playerName: _name, shirt: _color, startWeapon: Loadout.selected, op: op))),
                )))
        .then((_) => mounted ? setState(() {}) : null);
  }

  Future<void> _soloPick() async {
    if (_needName() || _blocked()) return;
    final p = await SharedPreferences.getInstance();
    _best = (p.getInt('bestWaveSoldiers') ?? 0, p.getInt('bestWave') ?? 0);
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: kNavy,
        shape: const RoundedRectangleBorder(),
        child: SizedBox(
          width: 640,
          height: 346,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(t('solo_training'), style: title(32 * Lang.k)),
              const SizedBox(height: 8),
              const CameraPicker(),
              const SizedBox(height: 10),
              Expanded(
                child: Row(children: [
                  if (Ops.on) ...[
                    Expanded(
                      flex: 2,
                      child: Tap(
                        onTap: () {
                          Navigator.of(ctx).pop();
                          _operations();
                        },
                        child: GlossCard(
                          colors: const [Color(0xFFFFC44D), Color(0xFF7A5210)],
                          image: 'assets/ops/job_boss.webp',
                          child: CardLabel(t('operations'), size: 36, sub: t('ops_sub', [Ops.next.chapter, Ops.allStars, Ops.all.length * 3])),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Tap(
                      onTap: () {
                        Navigator.of(ctx).pop();
                        _practice(soldiers: true);
                      },
                      child: GlossCard(
                        colors: const [Color(0xFFB08A4A), Color(0xFF4A2A14)],
                        image: 'assets/menu/solo.webp',
                        child: CardLabel(t('soldiers'), size: 24, sub: t('survival', [_best.$1])),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Tap(
                      onTap: () {
                        Navigator.of(ctx).pop();
                        _practice();
                      },
                      child: GlossCard(
                        colors: const [Color(0xFF9A4A34), Color(0xFF7A2214)],
                        image: 'assets/menu/drones.webp',
                        child: CardLabel(t('drones'), size: 24, sub: t('survival', [_best.$2])),
                      ),
                    ),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  void _practice({bool soldiers = false}) {
    if (_needName() || _blocked()) return;
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => GameScreen(playerName: _name, shirt: _color, startWeapon: Loadout.selected, soldiers: soldiers, trial: _trial)))
        .then((_) {
      if (_trial == null) {
        Ads.gameOver();
        Ads.between();
      }
      if (mounted) setState(() => _trial = null);
    });
  }

  Future<void> _run(Future<MatchSession?> Function() f, String failMsg) async {
    setState(() {
      _busy = true;
      _msg = t('connecting');
    });
    try {
      final s = await f().timeout(const Duration(seconds: 15));
      if (!mounted) return;
      if (s == null) {
        setState(() => _msg = failMsg);
      } else {
        setState(() => _msg = '');
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => RoomScreen(session: s)));
        if (mounted) setState(() {});
      }
    } catch (e) {
      if (mounted) setState(() => _msg = t('conn_err'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _create({int? weapon, GameMode? mode}) {
    if (_needName() || _busy || _blocked(online: true)) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: kNavyDark,
      shape: const RoundedRectangleBorder(),
      builder: (ctx) => SingleChildScrollView(
        child: CreateRoomSheet(
          teams: _teams,
          weapon: weapon ?? Loadout.selected,
          mode: mode,
          onCreate: (mode, target, teams, weapon, grenades) {
            Navigator.of(ctx).pop();
            _run(
              () => MatchSession.create(name: _name, color: _color, mode: mode, target: target, teams: teams, weapon: weapon, grenades: grenades),
              t('create_fail'),
            );
          },
        ),
      ),
    );
  }

  void _join() {
    if (_needName() || _busy || _blocked(online: true)) return;
    final codeCtl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: kPanel,
        shape: const RoundedRectangleBorder(),
        child: SizedBox(
          width: 380,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(t('join_room'), textAlign: TextAlign.center, style: title(32 * Lang.k)),
              Text(t('join_hint'), textAlign: TextAlign.center, style: rubik(13, color: Colors.white60, w: FontWeight.w400)),
              const SizedBox(height: 14),
              TextField(
                controller: codeCtl,
                autofocus: true,
                keyboardType: TextInputType.number,
                maxLength: 4,
                textAlign: TextAlign.center,
                style: title(44, color: kMint).copyWith(letterSpacing: 14),
                decoration: const InputDecoration(hintText: '0000', counterText: '', filled: true, fillColor: Color(0x33000000), border: InputBorder.none),
              ),
              const SizedBox(height: 16),
              SlantButton(
                label: t('join'),
                color: kGo,
                onTap: () {
                  final c = codeCtl.text.trim();
                  Navigator.of(ctx).pop();
                  if (c.length != 4) {
                    setState(() => _msg = t('code4'));
                    return;
                  }
                  _run(() => MatchSession.join(code: c, name: _name, color: _color), t('no_room', [c]));
                },
              ),
            ]),
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ settings

  void _settings({bool first = false}) {
    if (!first) {
      Navigator.of(context)
          .push(MaterialPageRoute(
              builder: (_) => SettingsScreen(
                    name: _name,
                    color: _color,
                    onProfile: (n, c) {
                      _name = n;
                      _color = c;
                      _saveProfile();
                    },
                  )))
          .then((_) => mounted ? setState(() {}) : null);
      return;
    }
    final nameCtl = TextEditingController(text: _name);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        return Dialog(
          backgroundColor: kPanel,
          shape: const RoundedRectangleBorder(),
          insetPadding: const EdgeInsets.all(16),
          child: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(t('welcome'), style: title(32 * Lang.k)),
                const SizedBox(height: 8),
                Tap(
                  onTap: () => pickLanguage(ctx).then((_) {
                    set(() {});
                    if (mounted) setState(() {});
                  }),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    decoration: BoxDecoration(color: const Color(0x33000000), border: Border.all(color: Colors.white24)),
                    child: Row(children: [
                      const Icon(Icons.language, color: kMint, size: 20),
                      const SizedBox(width: 8),
                      Text(t('language'), style: rubik(15)),
                      const Spacer(),
                      Text(Lang.names[Lang.index.value], style: rubik(15, color: kMint)),
                      const SizedBox(width: 4),
                      const Icon(Icons.arrow_drop_down, color: Colors.white70),
                    ]),
                  ),
                ),
                const SizedBox(height: 12),
                Text(t('player_name'), style: rubik(13, color: Colors.white60)),
                TextField(
                  controller: nameCtl,
                  maxLength: 14,
                  style: rubik(18),
                  decoration: InputDecoration(counterText: '', filled: true, fillColor: const Color(0x33000000), border: InputBorder.none, hintText: t('name_hint')),
                ),
                const SizedBox(height: 12),
                Text(t('shirt_q'), style: rubik(13, color: Colors.white60)),
                const SizedBox(height: 6),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (var i = 0; i < shirtColors.length; i++)
                    Tap(
                      onTap: () => set(() => _color = i),
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: shirtColors[i].color,
                          shape: BoxShape.circle,
                          border: Border.all(color: i == _color ? kMint : Colors.white24, width: i == _color ? 3 : 1),
                        ),
                      ),
                    ),
                ]),
                const SizedBox(height: 10),
                SlantButton(
                  label: t('lets_go'),
                  color: kGo,
                  onTap: () {
                    final n = nameCtl.text.trim();
                    if (n.isEmpty) return;
                    setState(() => _name = n);
                    _saveProfile();
                    Settings.save();
                    Navigator.of(ctx).pop();
                  },
                ),
              ]),
            ),
          ),
        );
      }),
    );
  }

  // ------------------------------------------------------------------ layout

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.of(context).padding;
    return PopScope(
      canPop: _sub == _Sub.none && _tab == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _back();
      },
      child: Scaffold(
        backgroundColor: kNavyDark,
        body: ArenaBackground(
          pages: _pages,
          dim: _tab == 0 && _sub == _Sub.none ? 0 : .5,
          child: Padding(
            padding: EdgeInsets.fromLTRB(16 + pad.left, 8 + pad.top, 16 + pad.right, 10),
            child: Column(children: [
              _topBar(),
              if (RC.announcement.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(top: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xCC1FA24F), Color(0x661FA24F), Color(0x001FA24F)])),
                  child: Row(children: [
                    const Icon(Icons.campaign, color: Colors.white, size: 18),
                    const SizedBox(width: 8),
                    Expanded(child: Text(RC.announcement, maxLines: 1, overflow: TextOverflow.ellipsis, style: rubik(13))),
                  ]),
                ),
              const SizedBox(height: 8),
              // push the screen sideways to move between the tabs
              Expanded(
                child: Directionality(
                  textDirection: TextDirection.ltr, // same order as the tab bar
                  child: PageView.builder(
                    controller: _pages,
                    itemCount: 4,
                    onPageChanged: (i) => setState(() => _tab = i),
                    itemBuilder: (_, i) => Directionality(
                      textDirection: Lang.direction,
                      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: _body(i)),
                    ),
                  ),
                ),
              ),
              if (_msg.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(_msg, style: rubik(13, color: Colors.white70))),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _topBar() {
    final tabs = [t('home'), t('blasters'), t('standings'), t('store')];
    return SizedBox(
      height: 40,
      child: Row(textDirection: TextDirection.ltr, children: [
        if (_sub != _Sub.none || _tab != 0)
          BarIcon(
            icon: Icons.chevron_left,
            onTap: _back,
          )
        else
          Container(
            width: 32,
            height: 30,
            alignment: Alignment.center,
            child: CustomPaint(size: const Size(26, 26), painter: _LogoPainter()),
          ),
        const Spacer(),
        for (var i = 0; i < tabs.length; i++)
          Tap(
            onTap: () {
              setState(() => _sub = _Sub.none);
              _go(i);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (i == 3) Container(padding: const EdgeInsets.symmetric(horizontal: 4), color: kMint, child: Text(t('sale'), style: teko(9 * Lang.k, color: Colors.black))),
                Badge2(on: i == 1 && Loadout.fresh.isNotEmpty, child: Text(tabs[i], style: teko(17 * Lang.k, color: _tab == i ? Colors.white : Colors.white54).copyWith(letterSpacing: 1))),
                AnimatedContainer(duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic, height: 2, width: _tab == i ? 34 : 0, color: kMint),
              ]),
            ),
          ),
        const Spacer(),
        Badge2(on: Wallet.canSpin || Ads.chestReady, child: BarIcon(icon: Icons.card_giftcard, color: const Color(0xFFFFC83D), onTap: _spin)),
        const SizedBox(width: 6),
        CoinChip(onAdd: () => _go(3)),
        const SizedBox(width: 6),
        BarIcon(icon: Icons.settings, onTap: () => _settings()),
      ]),
    );
  }

  /// My own card, as the others see it; the numbers come when there is a line.
  void _card() {
    final rare = Loadout.wornOn(Loadout.selected), mine = <String, Object?>{'name': _name.isEmpty ? t('operator') : _name, 'gun': rare?.id ?? weapons[Loadout.selected].id, 'frame': Settings.frame, 'xp': Progress.xp.value, 'best': Honour.best};
    final got = Standings.mine();
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(14),
        child: FutureBuilder(
          future: got,
          builder: (_, s) => PlayerCard.of({...?s.data, ...mine}, onSettings: () {
            Navigator.of(ctx).pop();
            _settings();
          }),
        ),
      ),
    );
  }

  
  void didChangeDependencies() {
    super.didChangeDependencies();
    ModalRoute.of(context); // hears when a screen above is closed
    if (Shop.arrived > 0) WidgetsBinding.instance.addPostFrameCallback((_) => _paid());
  }

  void _back() {
    if (_tab != 0) return _go(0);
    setState(() => _sub = _sub == _Sub.room ? _Sub.modes : _Sub.none);
  }

  Widget _body(int tab) {
    if (tab == 1) return _blasters();
    if (tab == 2) return const _StandingsTab();
    if (tab == 3) return _store();
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      child: KeyedSubtree(
        key: ValueKey('$_sub$_teams'),
        child: switch (_sub) { _Sub.modes => _modes(), _Sub.room => _roomPanel(), _ => _home() },
      ),
    );
  }

  // ------------------------------------------------------------------ home

  Widget _home() {
    final i = Loadout.selected, w = Loadout.gun(i), rare = Loadout.wornOn(i);
    return LayoutBuilder(builder: (context, box) {
      return Stack(children: [
        Positioned(
          left: 0,
          top: 4,
          child: SlideIn(
            from: const Offset(-60, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(w.code, textDirection: TextDirection.ltr, style: title(46, color: rare?.color ?? Colors.white)),
              Text(w.name, style: rubik(14, color: Colors.white70)),
            ]),
          ),
        ),
        Positioned(
          left: box.maxWidth * .08,
          right: box.maxWidth * .23,
          top: box.maxHeight * .04,
          bottom: box.maxHeight * .08,
          child: TurnGun(w, onHold: () => InspectScreen.open(context, w, rare: rare)),
        ),
        // player card
        Positioned(
          right: 0,
          top: 6,
          child: SlideIn(from: const Offset(60, 0), child: Tap(
            onTap: _card,
            child: Column(children: [
              Container(
                width: 92,
                height: 92,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(shape: BoxShape.circle, gradient: SweepGradient(colors: [shirtColors[_color].color, kMint, shirtColors[_color].color])),
                child: Container(
                  decoration: const BoxDecoration(shape: BoxShape.circle, color: kNavyDark),
                  alignment: Alignment.center,
                  child: Text(_name.isEmpty ? '?' : _name.characters.first.toUpperCase(), style: title(48, color: shirtColors[_color].color)),
                ),
              ),
              const SizedBox(height: 6),
              Row(mainAxisSize: MainAxisSize.min, children: [
                ValueListenableBuilder(valueListenable: Progress.xp, builder: (_, x, __) => RankBadge(x, size: 27)),
                const SizedBox(width: 3),
                Text(_name.isEmpty ? t('operator') : _name, style: title(22)),
                const SizedBox(width: 4),
                StreakTag(Honour.streak),
              ]),
              Text(t('shirt', [shirtColors[_color].name]), style: rubik(11, color: kMint, w: FontWeight.w400)),
            ]),
          )),
        ),
        Positioned(
          left: 0,
          bottom: 0,
          child: SlideIn(from: const Offset(-60, 0), ms: 560, child: Row(children: [
            Icon(Icons.shield_outlined, color: rare?.color ?? kMint, size: 26),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(rare == null ? t(_rarity[i]) : t('level_n', [Wallet.level(rare)]), style: teko(12 * Lang.k, color: rare?.color ?? _rarityColor[i], w: FontWeight.w500)),
              Text(rare?.title ?? t('factory'), style: title(26 * Lang.k)),
            ]),
          ])),
        ),
        Positioned(right: 0, bottom: 66, width: 230, child: SlideIn(from: const Offset(80, 0), ms: 560, child: SeasonBanner(onTap: _season))),
        Positioned(
          right: 0,
          bottom: 0,
          width: 230,
          child: SlideIn(from: const Offset(80, 0), ms: 680, child: Shine(strength: .38, child: SlantButton(label: t('play'), color: kGo, height: 56, fontSize: 34, onTap: () => setState(() => _sub = _Sub.modes)))),
        ),
      ]);
    });
  }

  // ------------------------------------------------------------------ modes

  Widget _modes() {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text(t('laser_tag'), style: title(34 * Lang.k))),
        const ShieldOffer(),
      ]),
      const SizedBox(height: 8),
      Expanded(
        flex: 5,
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: _ModeCard(
              label: t('solo'),
              sub: t('solo_sub'),
              colors: const [Color(0xFFB08A4A), Color(0xFF8E2C1A)],
              image: 'assets/menu/solo.webp',
              onTap: _soloPick,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _ModeCard(
              label: t('ffa'),
              sub: t('ffa_sub'),
              colors: const [Color(0xFFB23A34), Color(0xFF7A1F3E)],
              image: 'assets/menu/ffa.webp',
              delay: .5,
              onTap: () => setState(() {
                _teams = false;
                _sub = _Sub.room;
              }),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _ModeCard(
              label: t('teams'),
              sub: t('teams_sub'),
              colors: const [Color(0xFF3E6FA8), Color(0xFF241B5E)],
              image: 'assets/menu/teams.webp',
              delay: 1,
              onTap: () => setState(() {
                _teams = true;
                _sub = _Sub.room;
              }),
            ),
          ),
        ]),
      ),
      if (RC.eventOn) const SizedBox(height: 12),
      if (RC.eventOn) Expanded(
        flex: 2,
        child: Tap(
          onTap: () => _create(weapon: RC.eventWeapon.clamp(0, weapons.length - 1), mode: GameMode.hp),
          child: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(colors: [Color(0xE6171B21), Color(0xE62A2322), Color(0xE6171B21)]),
              border: Border(bottom: BorderSide(color: kRed, width: 3)),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Tag(t('limited')),
                const SizedBox(height: 4),
                Text(RC.eventTitle == 'SNIPER DUEL' ? t('sniper_duel') : RC.eventTitle, style: title(32 * Lang.k)),
              ]),
              const Spacer(),
              Image.asset(weapons[RC.eventWeapon.clamp(0, weapons.length - 1)].thumb, height: 70),
            ]),
          ),
        ),
      ),
    ]);
  }

  Widget _roomPanel() {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(t('laser_tag'), style: title(34 * Lang.k)),
      const SizedBox(height: 8),
      Expanded(
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: _teams ? const [Color(0xD9131A24), Color(0xD91C2A3C)] : const [Color(0xD91A1516), Color(0xD9331F1E)],
            ),
            border: const Border(bottom: BorderSide(color: kRed, width: 3)),
          ),
          child: Row(children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Tag(_teams ? t('team_battle') : t('ffa_sub'), color: _teams ? kBlue : kRed),
                  const SizedBox(height: 6),
                  Text(_teams ? t('teams') : t('ffa'), style: title(46 * Lang.k)),
                  Text(
                    _teams ? t('teams_desc') : t('ffa_desc'),
                    style: rubik(13, color: Colors.white70, w: FontWeight.w400),
                  ),
                  const Spacer(),
                  Expanded(flex: 3, child: Image.asset(weapons[Loadout.selected].thumb, fit: BoxFit.contain, alignment: Alignment.centerLeft)),
                ]),
              ),
            ),
            Container(
              width: 250,
              color: const Color(0x33000000),
              padding: const EdgeInsets.all(18),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                SlantButton(label: t('create_room'), color: kGo, onTap: _busy ? null : _create),
                const SizedBox(height: 10),
                SlantButton(label: t('join_room'), color: kPanelHi, onTap: _busy ? null : _join),
                const SizedBox(height: 10),
                SlantButton(label: t('try_it'), color: kPanelHi, onTap: _practice),
                if (_busy) const Padding(padding: EdgeInsets.only(top: 12), child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: kMint))),
              ]),
            ),
          ]),
        ),
      ),
    ]);
  }

  // ------------------------------------------------------------------ blasters

  Widget _blasters() {
    final i = Loadout.selected;
    final w = Loadout.gun(i), worn = Loadout.wornOn(i);
    final maxBody = weapons.map((x) => x.damageFor(HitZone.body) * x.pellets).reduce(math.max);
    final maxRpm = weapons.map((x) => x.roundsPerMinute).reduce(math.max);
    final maxMag = weapons.map((x) => x.mag).reduce(math.max);
    return Column(children: [
      Expanded(
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, textDirection: TextDirection.ltr, children: [
          Expanded(
            child: Stack(children: [
              Positioned(
                left: 0,
                top: 0,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(w.code, textDirection: TextDirection.ltr, style: title(40)),
                  Text(w.name, style: rubik(13, color: Colors.white70)),
                ]),
              ),
              Positioned.fill(top: 14, child: TurnGun(w, onHold: () => InspectScreen.open(context, w, rare: worn))),
            ]),
          ),
          SizedBox(
            width: 220,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              StatBar(t('power'), '${w.damageFor(HitZone.body) * w.pellets}', w.damageFor(HitZone.body) * w.pellets / maxBody),
              StatBar(t('fire_rate'), t('per_min', [w.roundsPerMinute.round()]), w.roundsPerMinute / maxRpm),
              StatBar(t('magazine'), '${w.mag}', w.mag / maxMag),
              StatBar(t('reload_time'), t('secs', [(w.reloadMs / 1000).toStringAsFixed(1)]), 1 - (w.reloadMs - 1500) / 2500),
              StatBar(t('range'), '${(w.range * 100).round()}', w.range),
              const SizedBox(height: 6),
              Expanded(child: Text(w.desc, maxLines: 3, overflow: TextOverflow.ellipsis, style: rubik(11, color: Colors.white60, w: FontWeight.w400))),
              SlantButton(label: t('try_it'), color: kBlue, height: 40, fontSize: 18, onTap: _practice),
            ]),
          ),
        ]),
      ),
      const SizedBox(height: 8),
      SizedBox(
        height: 74,
        child: ListView(scrollDirection: Axis.horizontal, reverse: false, children: [
          for (var j = 0; j < weapons.length; j++)
            Tap(
              onTap: () async {
                await Loadout.save(j);
                await Loadout.wear(j, null);
                setState(() {});
              },
              child: Container(
                width: 150,
                margin: const EdgeInsets.only(left: 10),
                child: GlossCard(
                  colors: [_rarityColor[j], Color.lerp(_rarityColor[j], Colors.black, 0.45)!],
                  selected: j == i && worn == null,
                  child: Stack(children: [
                    Positioned.fill(child: Padding(padding: const EdgeInsets.fromLTRB(8, 4, 8, 18), child: Image.asset(weapons[j].thumb, fit: BoxFit.contain))),
                    Positioned(
                      left: 6,
                      right: 6,
                      bottom: 2,
                      child: Row(textDirection: TextDirection.ltr, children: [
                        Text(weapons[j].code, style: title(16)),
                        const Spacer(),
                        Text(t(_rarity[j]), style: teko(11 * Lang.k, color: Colors.white, w: FontWeight.w500)),
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
          for (final s in Signature.all)
            Tap(
              onTap: () async {
                if (!Wallet.owns(s.id)) {
                  if (!s.forSale) return _season();
                  _shelf = StoreSection.guns;
                  return _go(3);
                }
                await Loadout.see(s);
                await Loadout.wear(s.weaponIndex, s);
                await Loadout.save(s.weaponIndex);
                setState(() {});
              },
              child: Container(
                width: 150,
                margin: const EdgeInsets.only(left: 10),
                child: GlossCard(
                  colors: [s.color, kNavyDark],
                  selected: worn == s,
                  child: Stack(children: [
                    Positioned.fill(child: Padding(padding: const EdgeInsets.fromLTRB(8, 4, 8, 18), child: Image.asset(s.at(1).thumb, fit: BoxFit.contain))),
                    if (Loadout.fresh.contains(s)) Positioned(left: 0, top: 0, child: Tag(t('new_tag'))),
                    Positioned(
                      left: 6,
                      right: 6,
                      bottom: 2,
                      child: Row(textDirection: TextDirection.ltr, children: [
                        Text(s.code, style: title(16, color: Color.lerp(s.color, Colors.white, .4)!)),
                        const Spacer(),
                        Wallet.owns(s.id) ? Text(t('level_n', [Wallet.level(s)]), style: teko(11 * Lang.k, w: FontWeight.w500)) : const Icon(Icons.lock, size: 13, color: Colors.white54),
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
        ]),
      ),
    ]);
  }

  // ------------------------------------------------------------------ store

  Weapon? _trial;
  StoreSection _shelf = StoreSection.deals;

  Widget _store() => StoreTab(
        key: ValueKey(_shelf),
        start: _shelf,
        onSpin: _spin,
        onSeason: _season,
        onTry: (w) {
          _trial = w;
          _soloPick();
        },
      );

  void _season() => Navigator.of(context)
      .push(MaterialPageRoute(
          builder: (_) => SeasonScreen(onCoins: () {
                setState(() => _shelf = StoreSection.coins);
                _go(3);
              })))
      .then((_) => mounted ? setState(() {}) : null);

  // ------------------------------------------------------------------ daily spin

  Future<void> _spin() async {
    await showDialog(context: context, builder: (_) => const _SpinDialog());
    if (mounted) setState(() {});
  }
}

class _ModeCard extends StatelessWidget {
  final String label, sub;
  final List<Color> colors;
  final String image;
  final VoidCallback onTap;
  final double delay;
  const _ModeCard({required this.label, required this.sub, required this.colors, required this.image, required this.onTap, this.delay = 0});

  @override
  Widget build(BuildContext context) {
    return Tap(
      onTap: onTap,
      child: SlideIn(from: const Offset(0, 40), ms: 380 + (delay * 300).round(), child: Shine(delay: delay, strength: .2, child: GlossCard(colors: colors, image: image, child: CardLabel(label, sub: sub)))),
    );
  }
}

/// Name at the foot of a photographed card.
class CardLabel extends StatelessWidget {
  final String label;
  final String? sub;
  final double size;
  const CardLabel(this.label, {super.key, this.sub, this.size = 32});

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.bottomCenter,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(8, 26, 8, 10),
          decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0xD9000000)])),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(label, textAlign: TextAlign.center, style: title(size * Lang.k).copyWith(shadows: const [Shadow(color: Color(0xCC000000), blurRadius: 6)])),
            if (sub != null) Text(sub!, textAlign: TextAlign.center, style: rubik(11, color: Colors.white70, w: FontWeight.w400)),
          ]),
        ),
      );
}

class _LogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final p = Path()
      ..moveTo(w / 2, 0)
      ..lineTo(w, h * 0.25)
      ..lineTo(w, h * 0.75)
      ..lineTo(w / 2, h)
      ..lineTo(0, h * 0.75)
      ..lineTo(0, h * 0.25)
      ..close();
    canvas.drawPath(p, Paint()..color = const Color(0xCC2A313A));
    final st = Paint()
      ..color = Colors.white
      ..strokeWidth = 2.2
      ..style = PaintingStyle.stroke;
    for (var i = 0; i < 3; i++) {
      final y = h * (0.35 + i * 0.15);
      canvas.drawLine(Offset(w * 0.25, y), Offset(w * 0.75, y), st);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ---------------------------------------------------------------- standings

class _StandingsTab extends StatefulWidget {
  const _StandingsTab();

  @override
  State<_StandingsTab> createState() => _StandingsTabState();
}

class _StandingsTabState extends State<_StandingsTab> {
  static const _by = [('kills', 'rank_fights'), ('waveS', 'soldiers'), ('waveD', 'drones')];
  String _key = 'kills';
  Circle _circle = Circle.world;
  late Future<List<Map<String, dynamic>>> _f = Standings.top();

  void _load() => _f = Standings.top(_key, _circle);

  Widget _pick(String name, bool on, VoidCallback f, {bool quiet = false}) => Tap(
        onTap: () => setState(() {
          f();
          _load();
        }),
        child: Container(
          height: 28,
          alignment: Alignment.center,
          margin: const EdgeInsetsDirectional.only(end: 6),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          color: on ? (quiet ? const Color(0xFF3A4654) : kGo) : kPanelHi,
          child: Text(name, style: title(16 * Lang.k, color: on ? Colors.white : Colors.white60)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Row(children: [
              for (final (k, name) in _by) _pick(t(name), k == _key, () => _key = k),
              const SizedBox(width: 22),
              for (final (c, name) in const [(Circle.world, 'world'), (Circle.country, 'my_country'), (Circle.friends, 'friends')])
                if (c != Circle.country || Honour.country.isNotEmpty) _pick(t(name), c == _circle, () => _circle = c, quiet: true),
            ]),
          ),
        ),
        const SizedBox(width: 8),
        BarIcon(icon: Icons.refresh, onTap: () => setState(_load)),
      ]),
      const SizedBox(height: 8),
      Expanded(
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: _f,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator(color: kMint));
            if (snap.hasError) return Center(child: Text(t('no_conn'), style: rubik(15, color: Colors.white60)));
            final rows = snap.data ?? [];
            if (rows.isEmpty) return Center(child: Text(t(_circle == Circle.friends ? 'no_friends' : 'no_results'), style: rubik(15, color: Colors.white60)));
            return ListView.builder(
              itemCount: rows.length,
              itemBuilder: (_, i) {
                final r = rows[i];
                final me = r['id'] == Net.myIdOrEmpty;
                return Tap(onTap: () => PlayerCard.open(context, PlayerCard.of(r)), child: Container(
                  height: 38,
                  margin: const EdgeInsets.only(bottom: 4),
                  color: me ? const Color(0x553CF2A3) : (i.isEven ? kPanel : const Color(0xE6141920)),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(textDirection: TextDirection.ltr, children: [
                    SizedBox(width: 34, child: Text('${i + 1}', style: title(18, color: i < 3 ? const Color(0xFFFFC83D) : Colors.white70))),
                    RankBadge(r['xp'] as int? ?? 0, size: 28),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Row(textDirection: TextDirection.ltr, children: [
                        Flexible(child: Text((r['name'] as String).toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: title(18))),
                        const SizedBox(width: 8),
                        StreakTag(r['streak'] as int? ?? 0),
                      ]),
                    ),
                    if (_key == 'kills') Text(t('wins_n', [r['wins'] ?? 0]), style: teko(14 * Lang.k, color: Colors.white54, w: FontWeight.w500)),
                    const SizedBox(width: 16),
                    SizedBox(width: 90, child: Text(_key == 'kills' ? '${r['kills']} K' : t('wave', [r[_key]]), textDirection: _key == 'kills' ? null : Lang.direction, textAlign: TextAlign.right, style: title(18 * (_key == 'kills' ? 1 : Lang.k), color: kMint))),
                  ]),
                ));
              },
            );
          },
        ),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- daily spin

class _SpinDialog extends StatefulWidget {
  const _SpinDialog();

  @override
  State<_SpinDialog> createState() => _SpinDialogState();
}

class _SpinDialogState extends State<_SpinDialog> with SingleTickerProviderStateMixin {
  static const _prizes = <(String, int, String?)>[
    ('5', 5, null),
    ('20', 20, null),
    ('', 0, 'frag'),
    ('10', 10, null),
    ('', 0, 'laser'),
    ('40', 40, null),
    ('', 0, 'smoke'),
    ('', 0, 'medkit'),
  ];
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 3600));
  double _from = 0, _to = 0;
  int _peg = 0; // the last peg that passed the pointer

  double get _angle => _from + (_to - _from) * Curves.easeOutQuart.transform(_c.value);

  @override
  void initState() {
    super.initState();
    _c.addListener(() {
      final n = (_angle / (math.pi / 4)).floor();
      if (n == _peg) return;
      _peg = n;
      Tap.click();
      if (_c.value > .3) Buzz.click();
    });
  }

  /// Turned with the wheel, but drawn as the real things and not as words.
  Widget _slice((String, int, String?) p) => switch (p.$3) {
        'laser' => const SizedBox(width: 50, height: 40, child: PrizePicture(Prize(PrizeKind.laser, '1', 1))),
        final String g => SizedBox(width: 50, height: 50, child: Image.asset(Gear.values.byName(g).image, fit: BoxFit.contain, filterQuality: FilterQuality.medium)),
        _ => Column(mainAxisSize: MainAxisSize.min, children: [Text(p.$1, style: title(26, color: const Color(0xFFFFD98A))), const CoinIcon(size: 22)]),
      };

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    if (_c.isAnimating || !Wallet.canSpin) return;
    final rng = math.Random();
    // weighted: big prizes are rarer
    const weights = [24, 18, 12, 22, 2, 5, 9, 9];
    var roll = rng.nextInt(weights.reduce((a, b) => a + b));
    var idx = 0;
    while (roll >= weights[idx]) {
      roll -= weights[idx];
      idx++;
    }
    final seg = math.pi * 2 / _prizes.length;
    _from = _to % (math.pi * 2);
    _to = _from + math.pi * 2 * 5 + (math.pi * 2 - (idx * seg + seg / 2)) - _from % (math.pi * 2);
    await Wallet.useSpin();
    setState(() {});
    await _c.forward(from: 0);
    final p = _prizes[idx];
    final Prize won;
    if (p.$3 == 'laser') {
      final locked = [for (var i = 1; i < Settings.seasonLaser; i++) if (!Wallet.owns('laser$i')) i];
      if (locked.isEmpty) {
        await Wallet.gift(40);
        won = const Prize(PrizeKind.coins, '', 40);
      } else {
        final i = locked[rng.nextInt(locked.length)];
        await Wallet.grant('laser$i');
        won = Prize(PrizeKind.laser, '$i', 1);
      }
    } else if (p.$3 != null) {
      final g = Gear.values.byName(p.$3!);
      await Wallet.buyGear({g: 1}, 0);
      won = Prize(PrizeKind.gear, g.name, 1);
    } else {
      await Wallet.gift(p.$2);
      won = Prize(PrizeKind.coins, '', p.$2);
    }
    if (!mounted) return;
    setState(() {});
    await showReveal(context, [Reward.of(won)]);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: kNavy,
      shape: const RoundedRectangleBorder(),
      child: SizedBox(
        width: 620,
        height: 330,
        child: Row(children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t('daily_spin'), style: title(36 * Lang.k)),
                const SizedBox(height: 6),
                Text(t('spins_day', [Wallet.spinsPerDay]), style: rubik(12, color: Colors.white60, w: FontWeight.w400)),
                const Spacer(),
                const ChestCard(),
                const Spacer(),
                const SizedBox(height: 10),
                ValueListenableBuilder(
                  valueListenable: Ads.version,
                  builder: (_, __, ___) => !Wallet.canSpin && !_c.isAnimating && Ads.offers(AdSpot.spin)
                      ? AdButton(
                          spot: AdSpot.spin,
                          label: t('av_spin'),
                          height: 46,
                          fontSize: 22,
                          onEarned: () async {
                            await Wallet.addSpin();
                            if (mounted) await _go();
                          },
                        )
                      : SlantButton(label: Wallet.canSpin ? t('spin') : t('come_back'), color: kGo, onTap: Wallet.canSpin && !_c.isAnimating ? _go : null),
                ),
              ]),
            ),
          ),
          SizedBox(
            width: 300,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: AnimatedBuilder(
                animation: _c,
                builder: (_, __) {
                  // the pointer is pushed by every peg
                  final a = _angle, push = _c.isAnimating ? (1 - (a / (math.pi / 4)) % 1) * math.min(1, (1 - _c.value) * 4) : 0.0;
                  return Stack(alignment: Alignment.center, children: [
                    Transform.rotate(
                      angle: a,
                      child: SizedBox.square(
                        dimension: 272,
                        child: CustomPaint(
                          painter: const _WheelPainter(),
                          child: Stack(alignment: Alignment.center, children: [
                            for (var i = 0; i < _prizes.length; i++)
                              Transform.rotate(angle: (i + .5) * math.pi / 4, child: Transform.translate(offset: const Offset(0, -86), child: _slice(_prizes[i]))),
                          ]),
                        ),
                      ),
                    ),
                    Positioned(top: -2, child: Transform.rotate(angle: -.45 * push, alignment: Alignment.topCenter, child: const CustomPaint(size: Size(26, 34), painter: _PointerPainter()))),
                    const SizedBox.square(dimension: 58, child: CustomPaint(painter: _HubPainter())),
                  ]);
                },
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Steel wedges with brass pegs. The prizes lie on top as pictures.
class _WheelPainter extends CustomPainter {
  const _WheelPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const n = 8, seg = math.pi * 2 / n;
    final c = size.center(Offset.zero), r = size.width / 2, box = Rect.fromCircle(center: c, radius: r);
    canvas.drawCircle(c + const Offset(0, 5), r, Paint()
      ..color = const Color(0xAA000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12));
    for (var i = 0; i < n; i++) {
      final start = -math.pi / 2 + i * seg, special = i == 4 || i == 5; // the laser and the big coins
      canvas.drawArc(box, start, seg, true, Paint()
        ..shader = RadialGradient(colors: special
            ? const [Color(0xFF2A1D08), Color(0xFF8A5F1C)]
            : i.isEven ? const [Color(0xFF12171D), Color(0xFF35414E)] : const [Color(0xFF0E1216), Color(0xFF232B34)]).createShader(box));
      canvas.drawLine(c, c + Offset(math.cos(start), math.sin(start)) * r, Paint()
        ..strokeWidth = 1.6
        ..color = const Color(0xFFB98A3C));
    }
    const brass = SweepGradient(colors: [Color(0xFF7A4E14), Color(0xFFFFE6A6), Color(0xFFB57A24), Color(0xFFFFF0C4), Color(0xFF8A5A18), Color(0xFFE9B95A), Color(0xFF7A4E14)]);
    canvas.drawCircle(c, r - 5, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..shader = brass.createShader(box));
    canvas.drawCircle(c, r - 10.5, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = const Color(0x99000000));
    for (var i = 0; i < n; i++) {
      final a = -math.pi / 2 + i * seg, p = c + Offset(math.cos(a), math.sin(a)) * (r - 5);
      canvas.drawCircle(p + const Offset(.8, 1.2), 4.6, Paint()..color = const Color(0x99000000));
      canvas.drawCircle(p, 4.2, Paint()..shader = const RadialGradient(center: Alignment(-.4, -.5), colors: [Color(0xFFFFFFFF), Color(0xFF9AA4AE), Color(0xFF4A525A)]).createShader(Rect.fromCircle(center: p, radius: 4.2)));
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _HubPainter extends CustomPainter {
  const _HubPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero), r = size.width / 2, box = Rect.fromCircle(center: c, radius: r);
    canvas.drawCircle(c + const Offset(0, 3), r, Paint()
      ..color = const Color(0xB3000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7));
    canvas.drawCircle(c, r, Paint()..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFFE6A6), Color(0xFF8A5A18)]).createShader(box));
    canvas.drawCircle(c, r - 4, Paint()..shader = const RadialGradient(center: Alignment(-.3, -.4), colors: [Color(0xFF46525F), Color(0xFF12171D)]).createShader(box));
    paintToken(canvas, c, r * .52);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _PointerPainter extends CustomPainter {
  const _PointerPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final p = Path()
      ..moveTo(w * .5, h)
      ..lineTo(w * .06, h * .28)
      ..arcToPoint(Offset(w * .94, h * .28), radius: Radius.circular(w * .47))
      ..close();
    canvas.drawPath(p.shift(const Offset(0, 3)), Paint()
      ..color = const Color(0xAA000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
    canvas.drawPath(p, Paint()..shader = const LinearGradient(colors: [Color(0xFFFF7A5C), Color(0xFFC0261C), Color(0xFF7A120C)]).createShader(Offset.zero & size));
    canvas.drawCircle(Offset(w / 2, h * .3), w * .15, Paint()..color = const Color(0xFFFFE6A6));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// SOLO in the real room through the camera, or without it in another place.
class CameraPicker extends StatefulWidget {
  const CameraPicker({super.key});

  @override
  State<CameraPicker> createState() => _CameraPickerState();
}

class _CameraPickerState extends State<CameraPicker> {
  @override
  Widget build(BuildContext context) => Row(children: [
        for (final (on, key, icon) in [(true, 'cam_on', Icons.photo_camera_outlined), (false, 'cam_off', Icons.battery_saver)]) ...[
          if (!on) const SizedBox(width: 14),
          Expanded(
            child: Tap(
              onTap: () {
                setState(() => Settings.soloCamera = on);
                Settings.save();
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Settings.soloCamera == on ? const Color(0xFF4E7A3A) : const Color(0x22FFFFFF),
                  border: Border.all(color: Settings.soloCamera == on ? Colors.white : const Color(0x44FFFFFF)),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(icon, color: Colors.white, size: 18),
                  const SizedBox(width: 8),
                  Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(t(key), style: rubik(14, w: FontWeight.w700)))),
                ]),
              ),
            ),
          ),
        ],
      ]);
}
