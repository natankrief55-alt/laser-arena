import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'game_screen.dart';
import 'hud.dart';
import 'loadout_screen.dart';
import 'lobby_screen.dart';
import 'main.dart';
import 'match.dart';
import 'store.dart';
import 'ui.dart';
import 'weapons.dart';

/// Waiting room: code, players, teams and rules. Moves everyone into the
/// game when the host presses start.
class RoomScreen extends StatefulWidget {
  final MatchSession session;
  const RoomScreen({super.key, required this.session});

  @override
  State<RoomScreen> createState() => _RoomScreenState();
}

class _RoomScreenState extends State<RoomScreen> {
  MatchSession get s => widget.session;
  bool _inGame = false;

  @override
  void initState() {
    super.initState();
    s.addListener(_onChange);
  }

  @override
  void dispose() {
    s.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (!mounted) return;
    if (s.closed) {
      Navigator.of(context).popUntil((r) => r.isFirst);
      return;
    }
    if (s.state == 'playing' && !_inGame) {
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
    final ids = s.players.keys.toList()
      ..sort((a, b) => a == s.hostId ? -1 : (b == s.hostId ? 1 : 0));
    final me = s.me;
    final canStart = ids.length >= 2;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(fit: StackFit.expand, children: [
          const ArenaBackground(),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
              child: Column(children: [
                // header: back, room code, mode
                Row(children: [
                  _glassIcon(Icons.arrow_forward, _leave),
                  const SizedBox(width: 14),
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('חדר משחק', style: rubik(12, color: _gold)),
                    Text('${s.mode.title} · ${s.teams ? 'קבוצות' : 'כל אחד לעצמו'} · יעד ${s.target} · נשק ${weapons[s.weaponIndex.clamp(0, weapons.length - 1)].code}${s.grenades ? ' · רימונים' : ''}', style: rubik(14, color: Colors.white70, w: FontWeight.w400)),
                  ]),
                  const Spacer(),
                  GestureDetector(
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: s.code));
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('הקוד הועתק')));
                    },
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(16, 2, 12, 2),
                      decoration: _glass(border: _gold.withValues(alpha: 0.6)),
                      child: Row(mainAxisSize: MainAxisSize.min, textDirection: TextDirection.ltr, children: [
                        Text('CODE ', style: teko(18, color: Colors.white54)),
                        Text(s.code, style: teko(38, color: _gold).copyWith(letterSpacing: 4, height: 1.1)),
                        const SizedBox(width: 8),
                        const Icon(Icons.copy, size: 16, color: Colors.white54),
                      ]),
                    ),
                  ),
                ]),
                const SizedBox(height: 12),
                // player cards
                Expanded(
                  child: s.teams
                      ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Expanded(child: _teamColumn('A', ids, me)),
                          const SizedBox(width: 12),
                          Center(child: Text('VS', style: teko(40, color: Colors.white38))),
                          const SizedBox(width: 12),
                          Expanded(child: _teamColumn('B', ids, me)),
                        ])
                      : _grid(ids),
                ),
                const SizedBox(height: 10),
                // footer
                Row(children: [
                  Expanded(
                    child: Text(
                      'כל שחקן לובש חולצה בצבע שבחר, ומפעיל מיקום (GPS), כדי שהמשחק יזהה במי פגעו.',
                      style: rubik(12, color: Colors.white54, w: FontWeight.w400),
                    ),
                  ),
                  const SizedBox(width: 12),
                  if (s.isHost)
                    GestureDetector(
                      onTap: canStart ? s.start : null,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        width: 230,
                        height: 54,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          gradient: canStart
                              ? const LinearGradient(colors: [Color(0xFFFFC53D), Color(0xFFF2A900), Color(0xFFD48A00)], begin: Alignment.topCenter, end: Alignment.bottomCenter)
                              : null,
                          color: canStart ? null : const Color(0x33FFFFFF),
                          borderRadius: BorderRadius.circular(4),
                          boxShadow: canStart ? [BoxShadow(color: _gold.withValues(alpha: 0.45), blurRadius: 18)] : null,
                        ),
                        child: Text(canStart ? 'התחל משחק' : 'מחכים לשחקנים…',
                            style: rubik(19, w: FontWeight.w900, color: canStart ? Colors.black : Colors.white54)),
                      ),
                    )
                  else
                    Container(
                      width: 230,
                      height: 54,
                      alignment: Alignment.center,
                      decoration: _glass(),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: _gold)),
                        const SizedBox(width: 10),
                        Text('מחכים למארח…', style: rubik(16, color: Colors.white70)),
                      ]),
                    ),
                ]),
              ]),
            ),
          ),
        ]),
      ),
    );
  }

  static const _gold = Color(0xFFF2A900);
  static const _blue = Color(0xFF3D8BFF);

  BoxDecoration _glass({Color? border}) => BoxDecoration(
        color: const Color(0x66000000),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: border ?? const Color(0x33FFFFFF)),
      );

  Widget _glassIcon(IconData i, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(width: 40, height: 40, decoration: _glass(), child: Icon(i, color: Colors.white70, size: 20)),
      );

  Widget _grid(List<String> ids) {
    const slots = 8;
    return LayoutBuilder(builder: (context, box) {
      final cols = box.maxWidth > 700 ? 4 : 3;
      final w = (box.maxWidth - (cols - 1) * 10) / cols;
      return SingleChildScrollView(
        child: Wrap(spacing: 10, runSpacing: 10, children: [
          for (var i = 0; i < math.max(slots, ids.length); i++)
            SizedBox(width: w, height: 74, child: i < ids.length ? _playerCard(ids[i]) : _emptySlot()),
        ]),
      );
    });
  }

  Widget _teamColumn(String team, List<String> ids, PlayerState? me) {
    final col = team == 'A' ? kHudRed : _blue;
    final members = ids.where((id) => s.players[id]!.team == team).toList();
    final mine = me?.team == team;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [col.withValues(alpha: 0.18), const Color(0x22000000)], begin: Alignment.topCenter, end: Alignment.bottomCenter),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: col.withValues(alpha: mine ? 0.9 : 0.35), width: mine ? 1.5 : 1),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(width: 4, height: 18, color: col),
          const SizedBox(width: 8),
          Text(team == 'A' ? 'אדומים' : 'כחולים', style: rubik(17, w: FontWeight.w900, color: col)),
          const SizedBox(width: 6),
          Text('${members.length}', style: teko(20, color: Colors.white54)),
          const Spacer(),
          if (!mine && me != null)
            GestureDetector(
              onTap: () => s.setTeam(team),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(border: Border.all(color: col), borderRadius: BorderRadius.circular(4)),
                child: Text('הצטרף', style: rubik(13, color: col)),
              ),
            ),
        ]),
        const SizedBox(height: 8),
        Expanded(
          child: ListView(children: [
            for (final id in members) Padding(padding: const EdgeInsets.only(bottom: 8), child: SizedBox(height: 64, child: _playerCard(id))),
          ]),
        ),
      ]),
    );
  }

  Widget _emptySlot() => Container(
        decoration: BoxDecoration(
          color: const Color(0x22000000),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0x1AFFFFFF)),
        ),
        alignment: Alignment.center,
        child: Text('מקום פנוי', style: rubik(13, color: Colors.white24, w: FontWeight.w400)),
      );

  Widget _playerCard(String id) {
    final p = s.players[id]!;
    final isMe = id == s.myId, isHost = id == s.hostId;
    final shirt = shirtColors[p.color].color;
    final initials = p.name.trim().isEmpty ? '?' : p.name.trim().characters.first.toUpperCase();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [isMe ? const Color(0x55F2A900) : const Color(0x55222A35), const Color(0x99101318)],
          begin: Alignment.centerRight,
          end: Alignment.centerLeft,
        ),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: isMe ? _gold.withValues(alpha: 0.7) : const Color(0x33FFFFFF)),
      ),
      child: Row(children: [
        // avatar ring in the player's shirt colour
        Container(
          width: 46,
          height: 46,
          padding: const EdgeInsets.all(2.5),
          decoration: BoxDecoration(shape: BoxShape.circle, gradient: SweepGradient(colors: [shirt, shirt.withValues(alpha: 0.4), shirt])),
          child: Container(
            decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFF141A22)),
            alignment: Alignment.center,
            child: Text(initials, style: rubik(20, w: FontWeight.w900, color: shirt)),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Flexible(child: Text(p.name, overflow: TextOverflow.ellipsis, style: rubik(16, w: FontWeight.w700, color: p.online ? Colors.white : Colors.white38))),
              if (isHost) ...[const SizedBox(width: 6), const Icon(Icons.workspace_premium, size: 16, color: _gold)],
            ]),
            const SizedBox(height: 2),
            Row(children: [
              Container(width: 7, height: 7, decoration: BoxDecoration(shape: BoxShape.circle, color: p.online ? kHudGreen : Colors.white24)),
              const SizedBox(width: 5),
              Text(p.online ? (isHost ? 'מארח · מוכן' : 'מוכן') : 'מנותק', style: rubik(12, color: Colors.white54, w: FontWeight.w400)),
              if (isMe) Text('  · אני', style: rubik(12, color: _gold, w: FontWeight.w400)),
            ]),
          ]),
        ),
      ]),
    );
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
  bool _grenades = false;

  List<int> get _options => _mode == GameMode.hits ? const [5, 10, 20, 30] : const [3, 5, 10, 15];

  Widget _chip(String label, bool on, VoidCallback tap) => GestureDetector(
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
    final canGrenade = Store.grenadesUnlocked;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('CREATE ROOM', style: title(30)),
            const SizedBox(height: 8),
            Row(children: [
              Text('מצב:', style: rubik(14, color: Colors.white60)),
              const SizedBox(width: 6),
              _chip('פגיעות', _mode == GameMode.hits, () => setState(() {
                    _mode = GameMode.hits;
                    _target = _options[1];
                  })),
              _chip('חיים ונזק', _mode == GameMode.hp, () => setState(() {
                    _mode = GameMode.hp;
                    _target = _options[1];
                  })),
              const SizedBox(width: 18),
              _chip(_teams ? 'קבוצות' : 'כל אחד לעצמו', true, () => setState(() => _teams = !_teams)),
            ]),
            const SizedBox(height: 6),
            Text(_mode.goal(_target), style: rubik(12, color: Colors.white54, w: FontWeight.w400)),
            const SizedBox(height: 10),
            Row(children: [
              Text(_mode == GameMode.hits ? 'פגיעות לניצחון:' : 'חיסולים לניצחון:', style: rubik(14, color: Colors.white60)),
              const SizedBox(width: 6),
              for (final o in _options) _chip('$o', _target == o, () => setState(() => _target = o)),
            ]),
            const SizedBox(height: 12),
            Text('הנשק של כולם במשחק', style: rubik(14, color: Colors.white60)),
            const SizedBox(height: 6),
            SizedBox(
              height: 70,
              child: Row(children: [
                for (var i = 0; i < weapons.length; i++)
                  Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => _weapon = i),
                      child: Container(
                        margin: const EdgeInsets.only(left: 6),
                        decoration: BoxDecoration(
                          color: i == _weapon ? const Color(0xFF214A7E) : kPanel,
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
              title: Text('לאפשר רימונים', style: rubik(15)),
              subtitle: Text(canGrenade ? 'רק שחקנים שפתחו רימונים בחנות יוכלו לזרוק' : 'פתחו רימונים בחנות כדי להשתמש בהם', style: rubik(11, color: Colors.white54, w: FontWeight.w400)),
              value: _grenades,
              onChanged: (v) => setState(() => _grenades = v),
            ),
            const SizedBox(height: 6),
            SlantButton(label: 'CREATE', color: kGo, height: 50, onTap: () => widget.onCreate(_mode, _target, _teams, _weapon, _grenades)),
          ],
        ),
      ),
    );
  }
}
