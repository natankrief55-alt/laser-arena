import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'focus_mode.dart';
import 'game_screen.dart';
import 'bgm.dart';
import 'hud.dart';
import 'i18n.dart';
import 'language_screen.dart';
import 'loadout_screen.dart';
import 'match.dart';
import 'progress.dart';
import 'remote_config.dart';
import 'room_screen.dart';
import 'settings.dart';
import 'store.dart';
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
    Future.wait([Loadout.load(), Wallet.load(), Settings.load(), Progress.load()]).then((_) async {
      if (mounted) setState(() {});
      final p = await SharedPreferences.getInstance();
      await RC.start(name: p.getString('name') ?? '', coins: Wallet.coins.value);
      if (RC.pendingGrant > 0) {
        await Wallet.addCoins(RC.pendingGrant);
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t('gift', [RC.pendingGrant]))));
        RC.pendingGrant = 0;
      }
    });
    RC.version.addListener(_rc);
    SharedPreferences.getInstance().then((p) {
      if (!mounted) return;
      setState(() {
        _name = p.getString('name') ?? '';
        _color = p.getInt('color') ?? 0;
      });
      if (_name.isEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _settings(first: true));
    });
  }

  void _rc() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    RC.version.removeListener(_rc);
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

  void _soloPick() {
    if (_needName() || _blocked()) return;
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: kNavy,
        shape: const RoundedRectangleBorder(),
        child: SizedBox(
          width: 600,
          height: 340,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(t('solo_training'), style: title(32 * Lang.k)),
              Text(t('solo_hint'), style: rubik(12, color: Colors.white60, w: FontWeight.w400)),
              const SizedBox(height: 10),
              const RoomPicker(),
              const SizedBox(height: 10),
              Expanded(
                child: Row(children: [
                  Expanded(
                    child: Tap(
                      onTap: () {
                        Navigator.of(ctx).pop();
                        _practice(soldiers: true);
                      },
                      child: GlossCard(
                        colors: const [Color(0xFFB08A4A), Color(0xFF4A2A14)],
                        image: 'assets/menu/solo.webp',
                        child: CardLabel(t('soldiers'), size: 26),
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
                        child: CardLabel(t('drones'), size: 26),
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
        .push(MaterialPageRoute(builder: (_) => GameScreen(playerName: _name, shirt: _color, startWeapon: Loadout.selected, soldiers: soldiers)))
        .then((_) => setState(() {}));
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
    final nameCtl = TextEditingController(text: _name);
    showDialog(
      context: context,
      barrierDismissible: !first,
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
                Text(first ? t('welcome') : t('settings'), style: title(32 * Lang.k)),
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
                if (!first) ...[
                  const SizedBox(height: 14),
                  Text(t('laser_color'), style: rubik(13, color: Colors.white60)),
                  const SizedBox(height: 6),
                  Wrap(spacing: 8, children: [
                    for (var i = 0; i < Settings.laserColors.length; i++)
                      Tap(
                        onTap: Wallet.owns('laser$i') ? () => set(() => Settings.laser = i) : null,
                        child: Opacity(
                          opacity: Wallet.owns('laser$i') ? 1 : 0.35,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: const Color(0x33000000),
                              border: Border.all(color: Settings.laser == i ? Settings.laserColors[i] : Colors.white12, width: 2),
                            ),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              Container(width: 18, height: 4, color: Settings.laserColors[i]),
                              const SizedBox(width: 6),
                              Text(Settings.laserNames[i], style: rubik(12)),
                              if (!Wallet.owns('laser$i')) const Padding(padding: EdgeInsets.only(right: 4), child: Icon(Icons.lock, size: 12, color: Colors.white54)),
                            ]),
                          ),
                        ),
                      ),
                  ]),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(t('focus_mode'), style: rubik(15)),
                    subtitle: Text(t('focus_short'), style: rubik(11, color: Colors.white60, w: FontWeight.w400)),
                    value: FocusMode.active,
                    onChanged: (v) async {
                      Tap.click();
                      await FocusMode.set(v);
                      if (ctx.mounted) set(() {});
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(t('vibration'), style: rubik(15)),
                    value: Settings.vibration,
                    onChanged: (v) => set(() => Settings.vibration = v),
                  ),
                  for (final (key, on, level, put, putLevel) in [
                    ('music', Settings.music, Settings.musicLevel, (bool v) => Settings.music = v, (double v) => Settings.musicLevel = v),
                    ('ambience', Settings.ambience, Settings.ambienceLevel, (bool v) => Settings.ambience = v, (double v) => Settings.ambienceLevel = v),
                  ])
                    SoundRow(
                      label: t(key),
                      on: on,
                      level: level,
                      onSwitch: (v) {
                        set(() => put(v));
                        Bgm.instance.refresh();
                      },
                      onLevel: (v) {
                        set(() => putLevel(v));
                        Bgm.instance.refresh();
                      },
                    ),
                  Row(children: [
                    Text(t('volume'), style: rubik(15)),
                    Expanded(child: Slider(value: Settings.volume, onChanged: (v) {
                      set(() => Settings.volume = v);
                      Bgm.instance.refresh();
                    })),
                  ]),
                ],
                const SizedBox(height: 10),
                SlantButton(
                  label: first ? t('lets_go') : t('save'),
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
                Text(tabs[i], style: teko(17 * Lang.k, color: _tab == i ? Colors.white : Colors.white54).copyWith(letterSpacing: 1)),
                Container(height: 2, width: 26, color: _tab == i ? kMint : Colors.transparent),
              ]),
            ),
          ),
        const Spacer(),
        BarIcon(icon: Icons.card_giftcard, color: const Color(0xFFFFC83D), onTap: _spin),
        const SizedBox(width: 6),
        CoinChip(onAdd: () => _go(3)),
        const SizedBox(width: 6),
        BarIcon(icon: Icons.settings, onTap: () => _settings()),
      ]),
    );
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
    final w = weapons[Loadout.selected];
    return LayoutBuilder(builder: (context, box) {
      return Stack(children: [
        Positioned(
          left: 0,
          top: 4,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(w.code, textDirection: TextDirection.ltr, style: title(46)),
            Text(w.name, style: rubik(14, color: Colors.white70)),
          ]),
        ),
        Positioned(
          left: box.maxWidth * 0.12,
          right: box.maxWidth * 0.22,
          top: box.maxHeight * 0.06,
          bottom: box.maxHeight * 0.12,
          child: _FloatingGun(asset: w.thumb),
        ),
        // player card
        Positioned(
          right: 0,
          top: 6,
          child: Tap(
            onTap: () => _settings(),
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
              Text(_name.isEmpty ? t('operator') : _name, style: title(22)),
              Text(t('shirt', [shirtColors[_color].name]), style: rubik(11, color: kMint, w: FontWeight.w400)),
            ]),
          ),
        ),
        Positioned(
          left: 0,
          bottom: 0,
          child: Row(children: [
            const Icon(Icons.shield_outlined, color: kMint, size: 26),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t(_rarity[Loadout.selected]), style: teko(12 * Lang.k, color: _rarityColor[Loadout.selected], w: FontWeight.w500)),
              Text(t('factory'), style: title(26 * Lang.k)),
            ]),
          ]),
        ),
        Positioned(
          right: 0,
          bottom: 0,
          width: 230,
          child: SlantButton(label: t('play'), color: kGo, height: 56, fontSize: 34, onTap: () => setState(() => _sub = _Sub.modes)),
        ),
      ]);
    });
  }

  // ------------------------------------------------------------------ modes

  Widget _modes() {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(t('laser_tag'), style: title(34 * Lang.k)),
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
    final w = weapons[i];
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
              Positioned.fill(top: 20, child: Padding(padding: const EdgeInsets.all(10), child: _FloatingGun(asset: w.thumb))),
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
                setState(() {});
              },
              child: Container(
                width: 150,
                margin: const EdgeInsets.only(left: 10),
                child: GlossCard(
                  colors: [_rarityColor[j], Color.lerp(_rarityColor[j], Colors.black, 0.45)!],
                  selected: j == i,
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
        ]),
      ),
    ]);
  }

  // ------------------------------------------------------------------ store

  List<(int, double)> get _packs => [for (final p in RC.packs) (p.coins, p.price)];

  void _buyPack(int coins, double price) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kPanel,
        shape: const RoundedRectangleBorder(),
        title: Text('${fmtNum(coins)} L-COINS', style: title(28)),
        content: Text(
          t('buy_info', ['₪${price.toStringAsFixed(2)}']),
          style: rubik(14, w: FontWeight.w400),
        ),
        actions: [TextButton(onPressed: () {
          Tap.click();
          Navigator.of(ctx).pop();
        }, child: Text(t('got_it')))],
      ),
    );
  }

  Future<void> _buyItem(String id, int price, String name) async {
    if (Wallet.owns(id)) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kPanel,
        shape: const RoundedRectangleBorder(),
        title: Text(name, style: rubik(20)),
        content: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(t('buy_for'), style: rubik(15, w: FontWeight.w400)),
          const CoinIcon(size: 18),
          Text(' ${fmtNum(price)}?', style: rubik(15)),
        ]),
        actions: [
          TextButton(onPressed: () {
            Tap.click();
            Navigator.of(ctx).pop(false);
          }, child: Text(t('cancel'))),
          FilledButton(onPressed: () {
            Tap.click();
            Navigator.of(ctx).pop(true);
          }, child: Text(t('buy'))),
        ],
      ),
    );
    if (ok != true) return;
    final done = await Wallet.buy(id, price);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done ? t('unlocked', [name]) : t('no_coins'))));
    setState(() {});
  }

  Widget _store() {
    return ListView(children: [
      Text('L-COINS', style: teko(14, color: Colors.white60, w: FontWeight.w500).copyWith(letterSpacing: 2)),
      const SizedBox(height: 6),
      SizedBox(
        height: 150,
        child: Row(children: [
          for (var i = 0; i < _packs.length; i++)
            Expanded(
              child: Container(
                margin: const EdgeInsets.only(left: 10),
                child: GlossCard(
                colors: const [Color(0xFFB08A4A), Color(0xFF15254D)],
                padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
                child: Column(children: [
                  Expanded(
                    child: Stack(alignment: Alignment.center, children: [
                      for (var k = math.min(i, 3); k >= 0; k--) Transform.translate(offset: Offset(k * 6.0, -k * 4.0), child: CoinIcon(size: 34.0 + i * 5)),
                    ]),
                  ),
                  Text(fmtNum(_packs[i].$1), style: title(24)),
                  if (RC.packs[i].bonus > 0) Text(t('bonus', [RC.packs[i].bonus]), style: rubik(10, color: kMint, w: FontWeight.w400)),
                  const SizedBox(height: 4),
                  SlantButton(label: '₪${_packs[i].$2.toStringAsFixed(2)}', color: kBlue, height: 30, fontSize: 16, onTap: () => _buyPack(_packs[i].$1, _packs[i].$2)),
                ]),
              ),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 14),
      Text(t('upgrades'), style: teko(14 * Lang.k, color: Colors.white60, w: FontWeight.w500).copyWith(letterSpacing: 2)),
      const SizedBox(height: 6),
      SizedBox(
        height: 134,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          _item('grenades', Store.grenadesPrice, t('grenades'), t('grenades_desc'), Icons.blur_circular, const Color(0xFF6B7B3A)),
          for (var i = 1; i < Settings.laserColors.length; i++)
            _item('laser$i', RC.laserPrice, t('laser_item', [Settings.laserNames[i]]), t('laser_desc'), Icons.flash_on, Settings.laserColors[i]),
        ]),
      ),
      const SizedBox(height: 14),
      Tap(
        onTap: _spin,
        child: Container(
          height: 90,
          decoration: BoxDecoration(color: kPanel, border: Border.all(color: kMint.withValues(alpha: 0.4))),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            const Icon(Icons.casino_outlined, color: kMint, size: 40),
            const SizedBox(width: 12),
            Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t('daily_spin'), style: title(28 * Lang.k)),
              Text(Wallet.canSpin ? t('spin_waiting') : t('tomorrow'), style: rubik(12, color: Colors.white60, w: FontWeight.w400)),
            ]),
            const Spacer(),
            Tag(t('free'), color: kGo),
          ]),
        ),
      ),
    ]);
  }

  Widget _item(String id, int price, String name, String desc, IconData icon, Color color) {
    final owned = Wallet.owns(id);
    return Tap(
      onTap: () => _buyItem(id, price, name),
      child: Container(
        width: 190,
        margin: const EdgeInsets.only(left: 8),
        decoration: BoxDecoration(color: kPanel, border: Border(bottom: BorderSide(color: color, width: 3))),
        padding: const EdgeInsets.all(10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icon, color: color, size: 30),
            const Spacer(),
            if (owned) const Icon(Icons.check_circle, color: kMint, size: 20),
          ]),
          const SizedBox(height: 4),
          Text(name, style: rubik(15)),
          Text(desc, maxLines: 2, overflow: TextOverflow.ellipsis, style: rubik(11, color: Colors.white54, w: FontWeight.w400)),
          const Spacer(),
          owned
              ? Text(t('owned'), style: rubik(12, color: kMint))
              : Row(children: [const CoinIcon(size: 16), const SizedBox(width: 4), Text(fmtNum(price), style: title(18))]),
        ]),
      ),
    );
  }

  // ------------------------------------------------------------------ daily spin

  void _spin() {
    showDialog(context: context, builder: (_) => const _SpinDialog()).then((_) => setState(() {}));
  }
}

/// Rendered gun gently floating, for the menus.
class _FloatingGun extends StatefulWidget {
  final String asset;
  const _FloatingGun({required this.asset});

  @override
  State<_FloatingGun> createState() => _FloatingGunState();
}

class _FloatingGunState extends State<_FloatingGun> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 4))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, child) {
        final t = _c.value * math.pi * 2;
        return Transform.translate(
          offset: Offset(math.cos(t) * 1.5, math.sin(t) * 2.5),
          child: Transform.rotate(angle: math.sin(t) * 0.004, child: child),
        );
      },
      child: Stack(alignment: Alignment.center, children: [
        Container(
          decoration: const BoxDecoration(
            gradient: RadialGradient(colors: [Color(0x40DCE6F0), Color(0x00000000)], radius: 0.7),
          ),
        ),
        Image.asset(widget.asset, fit: BoxFit.contain),
      ]),
    );
  }
}

class _ModeCard extends StatelessWidget {
  final String label, sub;
  final List<Color> colors;
  final String image;
  final VoidCallback onTap;
  const _ModeCard({required this.label, required this.sub, required this.colors, required this.image, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Tap(
      onTap: onTap,
      child: GlossCard(colors: colors, image: image, child: CardLabel(label, sub: sub)),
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
  late Future<List<Map<String, dynamic>>> _f = Standings.top();

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Tag(t('all_time'), color: kGo),
        const SizedBox(width: 10),
        Text(t('top50'), style: teko(14 * Lang.k, color: Colors.white60, w: FontWeight.w500)),
        const Spacer(),
        Tap(
          onTap: () => setState(() => _f = Standings.top()),
          child: Container(color: kPanelHi, padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4), child: Text(t('refresh'), style: title(16 * Lang.k))),
        ),
      ]),
      const SizedBox(height: 8),
      Expanded(
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: _f,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator(color: kMint));
            if (snap.hasError) return Center(child: Text(t('no_conn'), style: rubik(15, color: Colors.white60)));
            final rows = snap.data ?? [];
            if (rows.isEmpty) return Center(child: Text(t('no_results'), style: rubik(15, color: Colors.white60)));
            return ListView.builder(
              itemCount: rows.length,
              itemBuilder: (_, i) {
                final r = rows[i];
                final me = r['id'] == Net.myIdOrEmpty;
                return Container(
                  height: 38,
                  margin: const EdgeInsets.only(bottom: 4),
                  color: me ? const Color(0x553CF2A3) : (i.isEven ? kPanel : const Color(0xE6141920)),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(textDirection: TextDirection.ltr, children: [
                    SizedBox(width: 34, child: Text('${i + 1}', style: title(18, color: i < 3 ? const Color(0xFFFFC83D) : Colors.white70))),
                    Expanded(child: Text((r['name'] as String).toUpperCase(), style: title(18))),
                    Text(t('wins_n', [r['wins'] ?? 0]), style: teko(14 * Lang.k, color: Colors.white54, w: FontWeight.w500)),
                    const SizedBox(width: 16),
                    SizedBox(width: 70, child: Text('${r['kills']} K', textAlign: TextAlign.right, style: title(18, color: kMint))),
                  ]),
                );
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
    ('20', 20, null),
    ('50', 50, null),
    ('100', 100, null),
    ('30', 30, null),
    ('', 0, 'laser'),
    ('250', 250, null),
    ('40', 40, null),
    ('75', 75, null),
  ];
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 3600));
  double _from = 0, _to = 0;
  String _result = '';

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    if (_c.isAnimating || !Wallet.canSpin) return;
    final rng = math.Random();
    // weighted: big prizes are rarer
    const weights = [24, 18, 10, 22, 6, 3, 20, 12];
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
    setState(() => _result = '');
    await _c.forward(from: 0);
    final p = _prizes[idx];
    if (p.$3 == 'laser') {
      final locked = [for (var i = 1; i < Settings.laserColors.length; i++) if (!Wallet.owns('laser$i')) i];
      if (locked.isEmpty) {
        await Wallet.addCoins(150);
        _result = t('coins_won', [150]);
      } else {
        final i = locked[rng.nextInt(locked.length)];
        await Wallet.grant('laser$i');
        _result = t('unlocked', [t('laser_item', [Settings.laserNames[i]])]);
      }
    } else {
      await Wallet.addCoins(p.$2);
      _result = t('coins_won', [p.$2]);
    }
    if (mounted) setState(() {});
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
                if (_result.isNotEmpty) Text(_result, style: title(30 * Lang.k, color: kMint)),
                const SizedBox(height: 10),
                SlantButton(label: Wallet.canSpin ? t('spin') : t('come_back'), color: kGo, onTap: Wallet.canSpin && !_c.isAnimating ? _go : null),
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
                  final a = _from + (_to - _from) * Curves.easeOutQuart.transform(_c.value);
                  return Stack(alignment: Alignment.center, children: [
                    Transform.rotate(angle: a, child: CustomPaint(size: const Size(272, 272), painter: _WheelPainter(_prizes.map((e) => e.$1.isEmpty ? t('laser') : e.$1).toList()))),
                    const Positioned(top: 0, child: Icon(Icons.arrow_drop_down, size: 44, color: Colors.white)),
                    Container(width: 46, height: 46, decoration: const BoxDecoration(shape: BoxShape.circle, color: kBlue)),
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

class _WheelPainter extends CustomPainter {
  final List<String> labels;
  _WheelPainter(this.labels);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    final seg = math.pi * 2 / labels.length;
    for (var i = 0; i < labels.length; i++) {
      final start = -math.pi / 2 + i * seg;
      canvas.drawArc(Rect.fromCircle(center: c, radius: r), start, seg, true, Paint()..color = i.isEven ? const Color(0xFF20262E) : const Color(0xFF2C343E));
      canvas.drawArc(Rect.fromCircle(center: c, radius: r), start, seg, true,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = const Color(0x553CF2A3));
      final mid = start + seg / 2;
      final tp = TextPainter(
        text: TextSpan(text: labels[i], style: title(22, color: labels[i] == t('laser') ? const Color(0xFFFF6B6B) : Colors.white)),
        textDirection: Lang.direction,
      )..layout();
      canvas.save();
      canvas.translate(c.dx + math.cos(mid) * r * 0.66, c.dy + math.sin(mid) * r * 0.66);
      canvas.rotate(mid + math.pi / 2);
      tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
      canvas.restore();
    }
    canvas.drawCircle(c, r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..shader = const SweepGradient(colors: [Color(0xFF3CF2A3), Color(0xFF2E6BFF), Color(0xFFFF3B6B), Color(0xFFFFC83D), Color(0xFF3CF2A3)]).createShader(Rect.fromCircle(center: c, radius: r)));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Where SOLO is played: decides how far away the enemies stand.
class RoomPicker extends StatefulWidget {
  const RoomPicker({super.key});

  @override
  State<RoomPicker> createState() => _RoomPickerState();
}

class _RoomPickerState extends State<RoomPicker> {
  @override
  Widget build(BuildContext context) => Row(children: [
        for (final (small, key, icon) in [(true, 'small_room', Icons.weekend_outlined), (false, 'big_space', Icons.park_outlined)]) ...[
          if (!small) const SizedBox(width: 14),
          Expanded(
            child: Tap(
              onTap: () {
                setState(() => Settings.smallRoom = small);
                Settings.save();
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Settings.smallRoom == small ? const Color(0xFF4E7A3A) : const Color(0x22FFFFFF),
                  border: Border.all(color: Settings.smallRoom == small ? Colors.white : const Color(0x44FFFFFF)),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(icon, color: Colors.white, size: 18),
                  const SizedBox(width: 8),
                  Text(t(key), style: rubik(14, w: FontWeight.w700)),
                ]),
              ),
            ),
          ),
        ],
      ]);
}
