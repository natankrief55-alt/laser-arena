import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'game_screen.dart';
import 'hud.dart';
import 'loadout_screen.dart';
import 'match.dart';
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

const _rarity = ['RARE', 'UNCOMMON', 'RARE', 'EPIC'];
const _rarityColor = [Color(0xFF2E6BFF), Color(0xFF1FA24F), Color(0xFF2E6BFF), Color(0xFF9B3BFF)];

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;
  _Sub _sub = _Sub.none;
  bool _teams = false;
  String _name = '';
  int _color = 0;
  bool _busy = false;
  String _msg = '';

  @override
  void initState() {
    super.initState();
    Future.wait([Loadout.load(), Wallet.load(), Settings.load()]).then((_) async {
      if (mounted) setState(() {});
      final p = await SharedPreferences.getInstance();
      await RC.start(name: p.getString('name') ?? '', coins: Wallet.coins.value);
      if (RC.pendingGrant > 0) {
        await Wallet.addCoins(RC.pendingGrant);
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('קיבלת ${RC.pendingGrant} מטבעות מתנה!')));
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
    super.dispose();
  }

  bool _blocked({bool online = false}) {
    String? msg;
    if (RC.maintenance) msg = RC.maintenanceText;
    if (online && RC.banned) msg = 'החשבון הזה הושעה ממשחקים מקוונים.';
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
          height: 300,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('SOLO TRAINING', style: title(32)),
              Text('מתחילים קל: מטרה גדולה וכמעט נייחת, וכל חיסול מקשה', style: rubik(12, color: Colors.white60, w: FontWeight.w400)),
              const SizedBox(height: 12),
              Expanded(
                child: Row(children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: () {
                        Navigator.of(ctx).pop();
                        _practice(soldiers: true);
                      },
                      child: GlossCard(
                        colors: const [Color(0xFF8E5A2B), Color(0xFF4A2A14)],
                        skew: -0.06,
                        child: Stack(children: [
                          Positioned.fill(child: Padding(padding: const EdgeInsets.fromLTRB(10, 8, 10, 40), child: Image.asset('assets/soldier/idle/00.webp', fit: BoxFit.contain))),
                          Positioned(left: 0, right: 0, bottom: 8, child: Text('SOLDIERS', textAlign: TextAlign.center, style: title(26))),
                        ]),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: GestureDetector(
                      onTap: () {
                        Navigator.of(ctx).pop();
                        _practice();
                      },
                      child: GlossCard(
                        colors: const [Color(0xFFE8572C), Color(0xFF7A2214)],
                        skew: -0.06,
                        child: Stack(children: [
                          Positioned.fill(child: Padding(padding: const EdgeInsets.fromLTRB(10, 8, 10, 40), child: Image.asset('assets/fx/drone0.png', fit: BoxFit.contain))),
                          Positioned(left: 0, right: 0, bottom: 8, child: Text('DRONES', textAlign: TextAlign.center, style: title(26))),
                        ]),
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
      _msg = 'מתחבר…';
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
      if (mounted) setState(() => _msg = 'בעיית חיבור לשרת. בדקו אינטרנט ונסו שוב.');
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
              'לא הצלחתי ליצור חדר',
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
              Text('JOIN ROOM', textAlign: TextAlign.center, style: title(32)),
              Text('הקלידו את קוד החדר שקיבלתם', textAlign: TextAlign.center, style: rubik(13, color: Colors.white60, w: FontWeight.w400)),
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
                label: 'JOIN',
                color: kGo,
                onTap: () {
                  final c = codeCtl.text.trim();
                  Navigator.of(ctx).pop();
                  if (c.length != 4) {
                    setState(() => _msg = 'קוד חדר הוא 4 ספרות');
                    return;
                  }
                  _run(() => MatchSession.join(code: c, name: _name, color: _color), 'לא נמצא חדר עם הקוד $c');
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
                Text(first ? 'WELCOME, OPERATOR' : 'SETTINGS', style: title(32)),
                const SizedBox(height: 10),
                Text('שם שחקן', style: rubik(13, color: Colors.white60)),
                TextField(
                  controller: nameCtl,
                  maxLength: 14,
                  style: rubik(18),
                  decoration: const InputDecoration(counterText: '', filled: true, fillColor: Color(0x33000000), border: InputBorder.none, hintText: 'השם שיופיע לכולם'),
                ),
                const SizedBox(height: 12),
                Text('צבע החולצה שלבשתם היום (ככה המשחק יודע במי פגעו)', style: rubik(13, color: Colors.white60)),
                const SizedBox(height: 6),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (var i = 0; i < shirtColors.length; i++)
                    GestureDetector(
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
                  Text('צבע הלייזר', style: rubik(13, color: Colors.white60)),
                  const SizedBox(height: 6),
                  Wrap(spacing: 8, children: [
                    for (var i = 0; i < Settings.laserColors.length; i++)
                      GestureDetector(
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
                    title: Text('רטט ביריות', style: rubik(15)),
                    value: Settings.vibration,
                    onChanged: (v) => set(() => Settings.vibration = v),
                  ),
                  Row(children: [
                    Text('עוצמת צלילים', style: rubik(15)),
                    Expanded(child: Slider(value: Settings.volume, onChanged: (v) => set(() => Settings.volume = v))),
                  ]),
                ],
                const SizedBox(height: 10),
                SlantButton(
                  label: first ? "LET'S GO" : 'SAVE',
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
        setState(() {
          if (_sub == _Sub.room) {
            _sub = _Sub.modes;
          } else if (_sub == _Sub.modes) {
            _sub = _Sub.none;
          } else {
            _tab = 0;
          }
        });
      },
      child: Scaffold(
        backgroundColor: kNavyDark,
        body: ArenaBackground(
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
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: KeyedSubtree(key: ValueKey('$_tab$_sub$_teams'), child: _body()),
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
    const tabs = ['HOME', 'BLASTERS', 'STANDINGS', 'STORE'];
    return SizedBox(
      height: 40,
      child: Row(textDirection: TextDirection.ltr, children: [
        if (_sub != _Sub.none || _tab != 0)
          BarIcon(
            icon: Icons.chevron_left,
            onTap: () => setState(() {
              if (_sub == _Sub.room) {
                _sub = _Sub.modes;
              } else if (_sub == _Sub.modes) {
                _sub = _Sub.none;
              } else {
                _tab = 0;
              }
            }),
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
          GestureDetector(
            onTap: () => setState(() {
              _tab = i;
              _sub = _Sub.none;
            }),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (i == 3) Container(padding: const EdgeInsets.symmetric(horizontal: 4), color: kMint, child: Text('SALE', style: teko(9, color: Colors.black))),
                Text(tabs[i], style: teko(17, color: _tab == i ? Colors.white : Colors.white54).copyWith(letterSpacing: 1)),
                Container(height: 2, width: 26, color: _tab == i ? kMint : Colors.transparent),
              ]),
            ),
          ),
        const Spacer(),
        BarIcon(icon: Icons.card_giftcard, color: const Color(0xFFFFC83D), onTap: _spin),
        const SizedBox(width: 6),
        CoinChip(onAdd: () => setState(() => _tab = 3)),
        const SizedBox(width: 6),
        BarIcon(icon: Icons.settings, onTap: () => _settings()),
      ]),
    );
  }

  Widget _body() {
    if (_tab == 0) {
      if (_sub == _Sub.modes) return _modes();
      if (_sub == _Sub.room) return _roomPanel();
      return _home();
    }
    if (_tab == 1) return _blasters();
    if (_tab == 2) return const _StandingsTab();
    return _store();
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
          child: GestureDetector(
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
              Text(_name.isEmpty ? 'OPERATOR' : _name, style: title(22)),
              Text('חולצה: ${shirtColors[_color].name}', style: rubik(11, color: kMint, w: FontWeight.w400)),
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
              Text(_rarity[Loadout.selected], style: teko(12, color: _rarityColor[Loadout.selected], w: FontWeight.w500)),
              Text('FACTORY', style: title(26)),
            ]),
          ]),
        ),
        Positioned(
          right: 0,
          bottom: 0,
          width: 230,
          child: SlantButton(label: 'PLAY', color: kGo, height: 56, fontSize: 34, onTap: () => setState(() => _sub = _Sub.modes)),
        ),
      ]);
    });
  }

  // ------------------------------------------------------------------ modes

  Widget _modes() {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('LASER TAG', style: title(34)),
      const SizedBox(height: 8),
      Expanded(
        flex: 5,
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: _ModeCard(
              label: 'SOLO',
              sub: 'אימון מול לוחמים או רחפנים',
              colors: const [Color(0xFFFFB347), Color(0xFFE8572C), Color(0xFF8E2C1A)],
              art: Row(children: [
                Expanded(child: Image.asset('assets/soldier/idle/00.webp', fit: BoxFit.contain)),
                Expanded(flex: 2, child: Image.asset('assets/fx/drone0.png', fit: BoxFit.contain)),
              ]),
              onTap: _soloPick,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _ModeCard(
              label: 'FREE FOR ALL',
              sub: 'כל אחד לעצמו',
              colors: const [Color(0xFFFF8E7A), Color(0xFFE8455A), Color(0xFF7A1F3E)],
              art: Transform.rotate(angle: -0.12, child: Image.asset(weapons[1].thumb, fit: BoxFit.contain)),
              onTap: () => setState(() {
                _teams = false;
                _sub = _Sub.room;
              }),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _ModeCard(
              label: 'TEAMS',
              sub: 'אדומים מול כחולים',
              colors: const [Color(0xFF6E7BFF), Color(0xFF4636B8), Color(0xFF241B5E)],
              art: Stack(fit: StackFit.expand, children: [
                Transform.rotate(angle: 0.5, child: Image.asset(weapons[0].thumb, fit: BoxFit.contain)),
                Transform(alignment: Alignment.center, transform: Matrix4.rotationZ(-0.5)..scale(-1.0, 1.0, 1.0), child: Image.asset(weapons[0].thumb, fit: BoxFit.contain)),
              ]),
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
        child: GestureDetector(
          onTap: () => _create(weapon: RC.eventWeapon.clamp(0, weapons.length - 1), mode: GameMode.hp),
          child: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(colors: [Color(0xFF6B2340), Color(0xFF8F2F45), Color(0xFF5A1E3A)]),
              border: Border(bottom: BorderSide(color: kRed, width: 3)),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Tag('LIMITED TIME'),
                const SizedBox(height: 4),
                Text(RC.eventTitle, style: title(32)),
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
      Text('LASER TAG', style: title(34)),
      const SizedBox(height: 8),
      Expanded(
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: _teams ? const [Color(0xFF2B2370), Color(0xFF3D2F8C)] : const [Color(0xFF5A1F3A), Color(0xFF7D2A44)],
            ),
            border: const Border(bottom: BorderSide(color: kRed, width: 3)),
          ),
          child: Row(children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Tag(_teams ? 'TEAM BATTLE' : 'EVERYONE VS EVERYONE', color: _teams ? kBlue : kRed),
                  const SizedBox(height: 6),
                  Text(_teams ? 'TEAMS' : 'FREE FOR ALL', style: title(46)),
                  Text(
                    _teams ? 'שתי קבוצות. כל אחד בטלפון שלו, באותו חדר משחק.' : 'כל אחד לעצמו. המארח בוחר נשק אחד לכולם.',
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
                SlantButton(label: 'CREATE ROOM', color: kGo, onTap: _busy ? null : _create),
                const SizedBox(height: 10),
                SlantButton(label: 'JOIN ROOM', color: kPanelHi, onTap: _busy ? null : _join),
                const SizedBox(height: 10),
                SlantButton(label: 'TRY IT', color: kPanelHi, onTap: _practice),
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
              StatBar('POWER', '${w.damageFor(HitZone.body) * w.pellets}', w.damageFor(HitZone.body) * w.pellets / maxBody),
              StatBar('PULSE RATE', '${w.roundsPerMinute.round()} /MIN', w.roundsPerMinute / maxRpm),
              StatBar('CELL', '${w.mag}', w.mag / maxMag),
              StatBar('RECHARGE', '${(w.reloadMs / 1000).toStringAsFixed(1)} S', 1 - (w.reloadMs - 1500) / 2500),
              StatBar('RANGE', '${(w.range * 100).round()}', w.range),
              const SizedBox(height: 6),
              Text(w.desc, maxLines: 3, overflow: TextOverflow.ellipsis, style: rubik(11, color: Colors.white60, w: FontWeight.w400)),
              const Spacer(),
              SlantButton(label: '▶  TRY', color: kBlue, height: 40, fontSize: 18, onTap: _practice),
            ]),
          ),
        ]),
      ),
      const SizedBox(height: 8),
      SizedBox(
        height: 74,
        child: ListView(scrollDirection: Axis.horizontal, reverse: false, children: [
          for (var j = 0; j < weapons.length; j++)
            GestureDetector(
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
                  skew: -0.12,
                  child: Stack(children: [
                    Positioned.fill(child: Padding(padding: const EdgeInsets.fromLTRB(8, 4, 8, 18), child: Image.asset(weapons[j].thumb, fit: BoxFit.contain))),
                    Positioned(
                      left: 6,
                      right: 6,
                      bottom: 2,
                      child: Row(textDirection: TextDirection.ltr, children: [
                        Text(weapons[j].code, style: title(16)),
                        const Spacer(),
                        Text(_rarity[j], style: teko(11, color: Colors.white, w: FontWeight.w500)),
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
          'הרכישה בכסף אמיתי (₪${price.toStringAsFixed(2)}) תיפתח כשהמשחק יעלה לחנות Google Play.\nבינתיים אפשר להרוויח מטבעות מאימונים, ממשחקים ומהגלגל היומי.',
          style: rubik(14, w: FontWeight.w400),
        ),
        actions: [TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('הבנתי'))],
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
          Text('לקנות ב-', style: rubik(15, w: FontWeight.w400)),
          const CoinIcon(size: 18),
          Text(' ${fmtNum(price)}?', style: rubik(15)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('ביטול')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('קנייה')),
        ],
      ),
    );
    if (ok != true) return;
    final done = await Wallet.buy(id, price);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done ? '$name נפתח!' : 'אין מספיק מטבעות')));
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
                colors: const [Color(0xFF26407A), Color(0xFF15254D)],
                skew: -0.05,
                padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
                child: Column(children: [
                  Expanded(
                    child: Stack(alignment: Alignment.center, children: [
                      for (var k = math.min(i, 3); k >= 0; k--) Transform.translate(offset: Offset(k * 6.0, -k * 4.0), child: CoinIcon(size: 34.0 + i * 5)),
                    ]),
                  ),
                  Text(fmtNum(_packs[i].$1), style: title(24)),
                  if (RC.packs[i].bonus > 0) Text('+${RC.packs[i].bonus}% בונוס', style: rubik(10, color: kMint, w: FontWeight.w400)),
                  const SizedBox(height: 4),
                  SlantButton(label: '₪${_packs[i].$2.toStringAsFixed(2)}', color: kBlue, height: 30, fontSize: 16, onTap: () => _buyPack(_packs[i].$1, _packs[i].$2)),
                ]),
              ),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 14),
      Text('UPGRADES', style: teko(14, color: Colors.white60, w: FontWeight.w500).copyWith(letterSpacing: 2)),
      const SizedBox(height: 6),
      SizedBox(
        height: 134,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          _item('grenades', Store.grenadesPrice, 'רימונים', 'פותח רימונים בחדרים שהמארח מאפשר', Icons.blur_circular, const Color(0xFF6B7B3A)),
          for (var i = 1; i < Settings.laserColors.length; i++)
            _item('laser$i', RC.laserPrice, 'לייזר ${Settings.laserNames[i]}', 'צבע אחר לקרן שלך', Icons.flash_on, Settings.laserColors[i]),
        ]),
      ),
      const SizedBox(height: 14),
      GestureDetector(
        onTap: _spin,
        child: Container(
          height: 90,
          decoration: BoxDecoration(color: kPanel, border: Border.all(color: kMint.withValues(alpha: 0.4))),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            const Icon(Icons.casino_outlined, color: kMint, size: 40),
            const SizedBox(width: 12),
            Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('DAILY SPIN', style: title(28)),
              Text(Wallet.canSpin ? 'סיבוב חינם מחכה לך' : 'חוזר מחר', style: rubik(12, color: Colors.white60, w: FontWeight.w400)),
            ]),
            const Spacer(),
            const Tag('FREE', color: kGo),
          ]),
        ),
      ),
    ]);
  }

  Widget _item(String id, int price, String name, String desc, IconData icon, Color color) {
    final owned = Wallet.owns(id);
    return GestureDetector(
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
              ? Text('בבעלותך', style: rubik(12, color: kMint))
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
          offset: Offset(0, math.sin(t) * 6),
          child: Transform.rotate(angle: math.sin(t) * 0.015, child: child),
        );
      },
      child: Stack(alignment: Alignment.center, children: [
        Container(
          decoration: const BoxDecoration(
            gradient: RadialGradient(colors: [Color(0x553CF2A3), Color(0x00000000)], radius: 0.6),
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
  final Widget art;
  final VoidCallback onTap;
  const _ModeCard({required this.label, required this.sub, required this.colors, required this.art, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: GlossCard(
        colors: colors,
        skew: -0.06,
        child: Stack(children: [
          Positioned.fill(child: CustomPaint(painter: _HillsPainter(colors.last))),
          // sun glow
          Positioned(
            right: 18,
            top: 14,
            child: Container(
              width: 70,
              height: 70,
              decoration: const BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [Color(0xAAFFF1C9), Color(0x00FFF1C9)])),
            ),
          ),
          Positioned(left: 10, right: 10, top: 12, bottom: 58, child: art),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
              decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0x99000000)])),
              child: Column(children: [
                Text(label, style: title(32).copyWith(shadows: const [Shadow(color: Color(0x99000000), blurRadius: 8, offset: Offset(2, 2))])),
                Text(sub, style: rubik(11, color: Colors.white, w: FontWeight.w400)),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

class _HillsPainter extends CustomPainter {
  final Color c;
  _HillsPainter(this.c);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Path()..moveTo(0, size.height);
    for (var x = 0.0; x <= size.width; x += 8) {
      p.lineTo(x, size.height * 0.62 + math.sin(x / 23) * 10 + math.sin(x / 7) * 4);
    }
    p
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(p, Paint()..color = c.withValues(alpha: 0.85));
    
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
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
    canvas.drawPath(p, Paint()..color = const Color(0xFFE8572C));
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
        const Tag('ALL TIME', color: kGo),
        const SizedBox(width: 10),
        Text('TOP 50  ·  KILLS', style: teko(14, color: Colors.white60, w: FontWeight.w500)),
        const Spacer(),
        GestureDetector(
          onTap: () => setState(() => _f = Standings.top()),
          child: Container(color: kPanelHi, padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4), child: Text('REFRESH', style: title(16))),
        ),
      ]),
      const SizedBox(height: 8),
      Expanded(
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: _f,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator(color: kMint));
            if (snap.hasError) return Center(child: Text('אין חיבור כרגע', style: rubik(15, color: Colors.white60)));
            final rows = snap.data ?? [];
            if (rows.isEmpty) return Center(child: Text('עוד אין תוצאות. שחקו משחק ראשון!', style: rubik(15, color: Colors.white60)));
            return ListView.builder(
              itemCount: rows.length,
              itemBuilder: (_, i) {
                final r = rows[i];
                final me = r['id'] == Net.myIdOrEmpty;
                return Container(
                  height: 38,
                  margin: const EdgeInsets.only(bottom: 4),
                  color: me ? const Color(0x553CF2A3) : (i.isEven ? kPanel : const Color(0xFF16263D)),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(textDirection: TextDirection.ltr, children: [
                    SizedBox(width: 34, child: Text('${i + 1}', style: title(18, color: i < 3 ? const Color(0xFFFFC83D) : Colors.white70))),
                    Expanded(child: Text((r['name'] as String).toUpperCase(), style: title(18))),
                    Text('${r['wins']} W', style: teko(14, color: Colors.white54, w: FontWeight.w500)),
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
    ('לייזר', 0, 'laser'),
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
        _result = '+150 מטבעות';
      } else {
        final i = locked[rng.nextInt(locked.length)];
        await Wallet.grant('laser$i');
        _result = 'לייזר ${Settings.laserNames[i]} נפתח!';
      }
    } else {
      await Wallet.addCoins(p.$2);
      _result = '+${p.$2} מטבעות';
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
                Text('DAILY SPIN', style: title(36)),
                const SizedBox(height: 6),
                Text('${Wallet.spinsPerDay} סיבובים ביום, מתאפס בחצות', style: rubik(12, color: Colors.white60, w: FontWeight.w400)),
                const Spacer(),
                if (_result.isNotEmpty) Text(_result, style: title(30, color: kMint)),
                const SizedBox(height: 10),
                SlantButton(label: Wallet.canSpin ? 'SPIN' : 'COME BACK TOMORROW', color: kGo, onTap: Wallet.canSpin && !_c.isAnimating ? _go : null),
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
                    Transform.rotate(angle: a, child: CustomPaint(size: const Size(272, 272), painter: _WheelPainter(_prizes.map((e) => e.$1).toList()))),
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
      canvas.drawArc(Rect.fromCircle(center: c, radius: r), start, seg, true, Paint()..color = i.isEven ? const Color(0xFF1A3466) : const Color(0xFF22427E));
      canvas.drawArc(Rect.fromCircle(center: c, radius: r), start, seg, true,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = const Color(0x553CF2A3));
      final mid = start + seg / 2;
      final tp = TextPainter(
        text: TextSpan(text: labels[i], style: title(22, color: labels[i] == 'לייזר' ? const Color(0xFFFF6B6B) : Colors.white)),
        textDirection: TextDirection.rtl,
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
