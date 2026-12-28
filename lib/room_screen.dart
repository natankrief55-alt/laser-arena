import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'bgm.dart';
import 'game_screen.dart';
import 'geo.dart';
import 'honour.dart';
import 'hud.dart';
import 'i18n.dart';
import 'loadout_screen.dart';
import 'match.dart';
import 'gear.dart';
import 'signature.dart';
import 'store.dart';
import 'wallet.dart';
import 'ui.dart';
import 'who.dart';
import 'weapons.dart';

/// Waiting room: code, players, teams and rules. Moves everyone into the
/// game when the host presses start.
class RoomScreen extends StatefulWidget {
  final MatchSession session;
  const RoomScreen({super.key, required this.session});

  @override
  State<RoomScreen> createState() => _RoomScreenState();
}

class _RoomScreenState extends State<RoomScreen> with WidgetsBindingObserver {
  MatchSession get s => widget.session;
  bool _inGame = false;

  @override
  void initState() {
    super.initState();
    Bgm.instance.enter(this, Scene.room);
    s.addListener(_onChange);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) s.locate(); // back from the phone's settings
  }

  @override
  void dispose() {
    Bgm.instance.leave(this);
    s.removeListener(_onChange);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _onChange() {
    if (!mounted) return;
    if (s.closed) {
      Navigator.of(context).popUntil((r) => r.isFirst);
      return;
    }
    if (s.state == 'playing' && !_inGame && s.gate.gate == Gate.open) {
      _inGame = true;
      final me = s.me;
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => GameScreen(playerName: me?.name ?? '', shirt: me?.color ?? 0, session: s, startWeapon: Loadout.selected)))
          .then((_) => _inGame = false);
    }
    setState(() {});
  }

  Future<void> _leave() async {
    await s.leave();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final ids = s.players.keys.toList()..sort((a, b) => a == s.hostId ? -1 : (b == s.hostId ? 1 : a.compareTo(b)));
    final me = s.me;
    final gate = s.gate, shut = gate.gate != Gate.open;
    final canStart = ids.length >= 2 && !s.waiting && !shut;
    final w = weapons[s.weaponIndex.clamp(0, weapons.length - 1)];
    final pad = MediaQuery.of(context).padding;
    final clash = Who.clashes([for (final p in s.players.values) if (p.online) (color: p.color, team: p.team)], teams: s.teams, seen: [for (final p in s.players.values) if (p.online) p.shirt]);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(fit: StackFit.expand, children: [
          const ArenaBackground(dim: .4),
          Padding(
            padding: EdgeInsets.fromLTRB(18 + pad.left, 10 + pad.top, 18 + pad.right, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              // header
              Row(textDirection: TextDirection.ltr, children: [
                BarIcon(icon: Icons.chevron_left, onTap: _leave),
                const SizedBox(width: 10),
                Container(
                  height: 30,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(color: const Color(0x55000000), border: Border.all(color: const Color(0x22FFFFFF))),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.person, size: 16, color: kMint),
                    const SizedBox(width: 4),
                    Text((me?.name ?? '').toUpperCase(), style: title(17)),
                  ]),
                ),
                const Spacer(),
                Row(mainAxisSize: MainAxisSize.min, textDirection: TextDirection.ltr, children: [
                  Container(width: 8, height: 8, decoration: const BoxDecoration(shape: BoxShape.circle, color: kRed)),
                  const SizedBox(width: 6),
                  Text('${s.teams ? t('team_battle') : t('ffa')}  ·  ${ids.length}/8', style: title(16 * Lang.k, color: Colors.white70)),
                ]),
                const SizedBox(width: 12),
                Tap(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: s.code));
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t('copied'))));
                  },
                  child: GlossCard(
                    colors: const [Color(0xFF2B5BD8), Color(0xFF1A3A9A)],
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 0),
                    child: Row(mainAxisSize: MainAxisSize.min, textDirection: TextDirection.ltr, children: [
                      Text(t('code'), style: title(16 * Lang.k, color: Colors.white70)),
                      Text(s.code, style: title(30, color: const Color(0xFFFFD34D)).copyWith(letterSpacing: 4)),
                      const SizedBox(width: 6),
                      const Icon(Icons.copy, size: 14, color: Colors.white70),
                    ]),
                  ),
                ),
              ]),
              const SizedBox(height: 10),
              Expanded(
                child: s.teams
                    ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, textDirection: TextDirection.ltr, children: [
                        Expanded(child: _team('A', ids, me, w)),
                        const SizedBox(width: 16),
                        Expanded(child: _team('B', ids, me, w)),
                      ])
                    : _team(null, ids, me, w),
              ),
              if (shut) ...[
                const SizedBox(height: 8),
                GateNote(gate: gate, trouble: s.geo.trouble, onTap: () => s.geo.fix().then((_) => s.locate())),
              ],
              const SizedBox(height: 10),
              // footer: rules + start
              Row(textDirection: TextDirection.ltr, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text('${s.mode == GameMode.hits ? t('hits_mode') : t('hp_mode')}  ·  ${t('target', [s.target])}  ·  ${w.code}${s.grenades ? '  ·  ${t('grenades')}' : ''}', style: title(16 * Lang.k, color: Colors.white)),
                    if (clash.isEmpty)
                      Text(t('wear'), style: rubik(11, color: Colors.white54, w: FontWeight.w400))
                    else
                      Text(t('same_shirt', [clash.map((c) => shirtColors[c].name).join(', ')]), maxLines: 2, style: rubik(12, color: const Color(0xFFFFD34D), w: FontWeight.w700)),
                  ]),
                ),
                const SizedBox(width: 14),
                SizedBox(
                  width: 250,
                  child: s.isHost
                      ? SlantButton(label: canStart ? t('start') : t(shut ? (gate.gate == Gate.noPlace ? 'gate_wait' : 'gate_shut') : 'waiting'), color: kGo, height: 52, fontSize: canStart ? 28 : 18, onTap: canStart ? s.start : null)
                      : SlantButton(label: t('ready'), color: kGo, height: 52, fontSize: 28),
                ),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }

  static const _teamColors = {
    'A': [Color(0xFFB23A34), Color(0xFF7A1238)],
    'B': [Color(0xFF3E6FA8), Color(0xFF1B1F7A)],
    null: [Color(0xFFB08A4A), Color(0xFF221A7A)],
  };

  Widget _team(String? team, List<String> ids, PlayerState? me, Weapon w) {
    final members = team == null ? ids : ids.where((id) => s.players[id]!.team == team).toList();
    final slots = team == null ? math.max(4, math.min(8, ids.length + 1)) : math.max(3, members.length);
    final mine = team != null && me?.team == team;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(textDirection: TextDirection.ltr, children: [
        Container(width: 4, height: 18, color: team == 'B' ? const Color(0xFF3E6FA8) : const Color(0xFFB23A34)),
        const SizedBox(width: 8),
        Text(t(team == null ? 'players' : (team == 'A' ? 'red_team' : 'blue_team'), [members.length]), style: title(20 * Lang.k)),
        const Spacer(),
        if (team != null && !mine && me != null)
          Tap(
            onTap: () => s.setTeam(team),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              color: const Color(0x44000000),
              child: Text('${t('switch')} ▸', style: title(15 * Lang.k, color: kMint)),
            ),
          ),
      ]),
      const SizedBox(height: 6),
      Expanded(
        child: LayoutBuilder(builder: (context, box) {
          final cw = math.min(150.0, (box.maxWidth - (slots - 1) * 10) / slots);
          return ListView(scrollDirection: Axis.horizontal, children: [
            for (var i = 0; i < slots; i++)
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: SizedBox(
                  width: cw,
                  child: i < members.length ? _card(i, members[i], team, w) : _empty(i, team),
                ),
              ),
          ]);
        }),
      ),
    ]);
  }

  Widget _card(int i, String id, String? team, Weapon w) {
    final p = s.players[id]!;
    final isMe = id == s.myId, isHost = id == s.hostId;
    final cols = _teamColors[team]!;
    return Column(children: [
      Expanded(
        child: Tap(
          // the shirt really worn, changed on the spot
          onTap: isMe ? () => s.setColor((p.color + 1) % shirtColors.length) : null,
          child: CardFrame(p.frame, child: GlossCard(
          colors: cols,
          selected: isMe,
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              SlotNumber((i + 1).toString().padLeft(2, '0'), size: 46),
              const Spacer(),
              StreakTag(p.streak),
              if (isHost) const Icon(Icons.workspace_premium, color: Color(0xFFFFD34D), size: 20),
              RankBadge(p.xp, size: 30),
            ]),
            Text(p.name.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: title(17)),
            Row(children: [
              Container(width: 9, height: 9, decoration: BoxDecoration(shape: BoxShape.circle, color: p.shirt, border: Border.all(color: Colors.white70))),
              const SizedBox(width: 4),
              Text(shirtColors[p.color].name, style: rubik(10, color: Colors.white70, w: FontWeight.w400)),
              if (isMe) const Padding(padding: EdgeInsets.symmetric(horizontal: 4), child: Icon(Icons.sync, size: 12, color: Colors.white70)),
            ]),
            Expanded(child: Center(child: Image.asset(p.rare(s.weaponIndex)?.at(1).thumb ?? w.thumb, fit: BoxFit.contain))),
          ]),
        ))),
      ),
      const SizedBox(height: 5),
      Text(
        p.online ? (isMe ? t('you_ready') : t('ready')) : t('offline'),
        style: title(14 * Lang.k, color: p.online ? kMint : Colors.white38),
      ),
    ]);
  }

  Widget _empty(int i, String? team) {
    return Column(children: [
      Expanded(
        child: GlossCard(
          colors: const [Color(0x332A3C66), Color(0x22101A33)],
          padding: const EdgeInsets.all(8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SlotNumber((i + 1).toString().padLeft(2, '0'), size: 46, color: Colors.white24),
            const Spacer(),
            Center(child: Icon(Icons.person_add_alt, color: Colors.white.withValues(alpha: 0.25), size: 30)),
            const Spacer(),
          ]),
        ),
      ),
      const SizedBox(height: 5),
      Text(t('open'), style: title(14 * Lang.k, color: Colors.white24)),
    ]);
  }
}

/// Bottom sheet to choose the rules of a new room: mode, goal, the one
/// weapon everyone plays with, and whether grenades are allowed.
class CreateRoomSheet extends StatefulWidget {
  final bool teams;
  final int weapon;
  final GameMode? mode;
  final void Function(GameMode mode, int target, bool teams, int weapon, bool grenades) onCreate;
  const CreateRoomSheet({super.key, required this.onCreate, this.teams = false, this.weapon = 0, this.mode});

  @override
  State<CreateRoomSheet> createState() => _CreateRoomSheetState();
}

class _CreateRoomSheetState extends State<CreateRoomSheet> {
  late GameMode _mode = widget.mode ?? GameMode.hits;
  late int _target = _options[1];
  late bool _teams = widget.teams;
  late int _weapon = widget.weapon;
  bool _grenades = true;

  List<int> get _options => _mode == GameMode.hits ? const [5, 10, 20, 30] : const [3, 5, 10, 15];

  Widget _chip(String label, bool on, VoidCallback tap) => Tap(
        onTap: tap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          margin: const EdgeInsets.only(left: 6),
          decoration: BoxDecoration(color: on ? kGo : kPanel, border: Border.all(color: on ? kMint : Colors.white12)),
          child: Text(label, style: rubik(14, color: on ? Colors.white : Colors.white70)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final canGrenade = Store.grenadesUnlocked || Gear.values.any((g) => Wallet.stock(g) > 0);
    return Directionality(
      textDirection: Lang.direction,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t('create_room'), style: title(30 * Lang.k)),
            const SizedBox(height: 8),
            Row(children: [
              Text(t('mode'), style: rubik(14, color: Colors.white60)),
              const SizedBox(width: 6),
              _chip(t('hits'), _mode == GameMode.hits, () => setState(() {
                    _mode = GameMode.hits;
                    _target = _options[1];
                  })),
              _chip(GameMode.hp.title, _mode == GameMode.hp, () => setState(() {
                    _mode = GameMode.hp;
                    _target = _options[1];
                  })),
              const SizedBox(width: 18),
              _chip(_teams ? t('teams') : t('ffa'), true, () => setState(() => _teams = !_teams)),
            ]),
            const SizedBox(height: 6),
            Text(_mode.goal(_target), style: rubik(12, color: Colors.white54, w: FontWeight.w400)),
            const SizedBox(height: 10),
            Row(children: [
              Text(_mode == GameMode.hits ? t('hits_to_win') : t('kills_to_win'), style: rubik(14, color: Colors.white60)),
              const SizedBox(width: 6),
              for (final o in _options) _chip('$o', _target == o, () => setState(() => _target = o)),
            ]),
            const SizedBox(height: 12),
            Text(t('all_weapon'), style: rubik(14, color: Colors.white60)),
            const SizedBox(height: 6),
            SizedBox(
              height: 70,
              child: Row(children: [
                for (var i = 0; i < weapons.length; i++)
                  Expanded(
                    child: Tap(
                      onTap: () => setState(() => _weapon = i),
                      child: Container(
                        margin: const EdgeInsets.only(left: 6),
                        decoration: BoxDecoration(
                          color: i == _weapon ? const Color(0xFF3A3424) : kPanel,
                          border: Border.all(color: i == _weapon ? kMint : Colors.white12, width: i == _weapon ? 2 : 1),
                        ),
                        child: Column(children: [
                          Expanded(child: Padding(padding: const EdgeInsets.all(4), child: Image.asset(weapons[i].thumb, fit: BoxFit.contain))),
                          Text(weapons[i].code, style: title(14)),
                        ]),
                      ),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 6),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(t('allow_gren'), style: rubik(15)),
              subtitle: Text(canGrenade ? t('gren_on') : t('gren_off'), style: rubik(11, color: Colors.white54, w: FontWeight.w400)),
              value: _grenades,
              onChanged: (v) => setState(() => _grenades = v),
            ),
            const SizedBox(height: 6),
            SlantButton(label: t('create'), color: kGo, height: 50, onTap: () => widget.onCreate(_mode, _target, _teams, _weapon, _grenades)),
          ],
        ),
      ),
    );
  }
}

/// Why a live match cannot start here, and what to do about it.
class GateNote extends StatelessWidget {
  final ({Gate gate, String who, double metres}) gate;
  final GeoTrouble trouble;
  final VoidCallback onTap;
  const GateNote({super.key, required this.gate, required this.trouble, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final mine = gate.gate == Gate.noPlace && trouble != GeoTrouble.none;
    final text = switch (gate.gate) {
      Gate.far => t('gate_far', [gate.who, far(gate.metres)]),
      Gate.oldVersion => t('gate_old', [gate.who]),
      _ => mine ? t('gate_fix') : t('gate_noloc', [gate.who]),
    };
    return Tap(
      onTap: mine ? onTap : null,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(color: const Color(0xE63A1420), border: Border.all(color: gate.gate == Gate.noPlace ? const Color(0xFFFFD34D) : kRed, width: 1.5)),
        child: Row(textDirection: Lang.direction, children: [
          Icon(gate.gate == Gate.oldVersion ? Icons.system_update : Icons.location_on, color: const Color(0xFFFFD34D), size: 22),
          const SizedBox(width: 10),
          Expanded(child: Text(text, textDirection: Lang.direction, maxLines: 2, overflow: TextOverflow.ellipsis, style: rubik(13, color: Colors.white, w: FontWeight.w700))),
        ]),
      ),
    );
  }
}
