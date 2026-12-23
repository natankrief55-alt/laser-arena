import 'package:flutter/material.dart';

import 'game_screen.dart';
import 'hud.dart';
import 'loadout_screen.dart';
import 'main.dart';
import 'match.dart';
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
    final ids = s.players.keys.toList();
    final me = s.me;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // code + rules
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('קוד החדר', style: rubik(16, color: AppColors.mute)),
                      Text(s.code, textDirection: TextDirection.ltr, style: teko(84, color: AppColors.acc)),
                      Text('שלחו את הקוד לחברים. כל אחד נכנס ל"הצטרפות עם קוד".', style: rubik(14, color: AppColors.mute, w: FontWeight.w400)),
                      const SizedBox(height: 14),
                      _card([
                        Text('מצב משחק: ${s.mode.title}', style: rubik(17)),
                        const SizedBox(height: 4),
                        Text(s.mode.goal(s.target), style: rubik(14, color: AppColors.mute, w: FontWeight.w400)),
                        const SizedBox(height: 4),
                        Text(s.teams ? 'קבוצות: אדומים מול כחולים' : 'כל אחד לעצמו', style: rubik(14, color: AppColors.mute, w: FontWeight.w400)),
                      ]),
                      const Spacer(),
                      if (s.isHost)
                        SizedBox(
                          height: 54,
                          child: FilledButton(
                            style: FilledButton.styleFrom(backgroundColor: AppColors.hot, foregroundColor: Colors.white),
                            onPressed: ids.length >= 2 ? s.start : null,
                            child: Text(ids.length >= 2 ? 'התחלת משחק' : 'מחכים לעוד שחקן…', style: rubik(18, w: FontWeight.w900)),
                          ),
                        )
                      else
                        Text('מחכים שהמארח יתחיל…', textAlign: TextAlign.center, style: rubik(16, color: AppColors.mute)),
                      const SizedBox(height: 8),
                      TextButton(onPressed: _leave, child: const Text('יציאה מהחדר')),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                // players
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('שחקנים (${ids.length})', style: rubik(16, color: AppColors.mute)),
                      const SizedBox(height: 8),
                      if (s.teams && me != null)
                        Row(children: [
                          for (final t in const ['A', 'B'])
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 4),
                                child: OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    side: BorderSide(color: me.team == t ? (t == 'A' ? kHudRed : const Color(0xFF3D8BFF)) : AppColors.line, width: 2),
                                  ),
                                  onPressed: () => s.setTeam(t),
                                  child: Text(t == 'A' ? 'אדומים' : 'כחולים'),
                                ),
                              ),
                            ),
                        ]),
                      const SizedBox(height: 8),
                      Expanded(
                        child: ListView(
                          children: [
                            for (final id in ids)
                              Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(12)),
                                child: Row(children: [
                                  Container(
                                    width: 22,
                                    height: 22,
                                    decoration: BoxDecoration(color: shirtColors[s.players[id]!.color].color, shape: BoxShape.circle, border: Border.all(color: Colors.white24)),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      '${s.players[id]!.name}${id == s.myId ? ' (אני)' : ''}${id == s.hostId ? ' 👑' : ''}',
                                      style: rubik(16, color: s.players[id]!.online ? AppColors.ink : AppColors.mute),
                                    ),
                                  ),
                                  if (s.teams)
                                    Text(s.players[id]!.team == 'A' ? 'אדומים' : 'כחולים',
                                        style: rubik(13, color: s.players[id]!.team == 'A' ? kHudRed : const Color(0xFF3D8BFF))),
                                ]),
                              ),
                          ],
                        ),
                      ),
                      Text('כל שחקן צריך חולצה בצבע שבחר, כדי שהמשחק יזהה במי פגעו.', style: rubik(13, color: AppColors.mute, w: FontWeight.w400)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _card(List<Widget> children) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.line)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );
}

/// Bottom sheet to choose the rules of a new room.
class CreateRoomSheet extends StatefulWidget {
  final void Function(GameMode mode, int target, bool teams) onCreate;
  const CreateRoomSheet({super.key, required this.onCreate});

  @override
  State<CreateRoomSheet> createState() => _CreateRoomSheetState();
}

class _CreateRoomSheetState extends State<CreateRoomSheet> {
  GameMode _mode = GameMode.hits;
  int _target = 10;
  bool _teams = false;

  List<int> get _options => _mode == GameMode.hits ? const [5, 10, 20, 30] : const [3, 5, 10, 15];

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('חדר חדש', style: rubik(22, w: FontWeight.w900)),
            const SizedBox(height: 12),
            SegmentedButton<GameMode>(
              segments: const [
                ButtonSegment(value: GameMode.hits, label: Text('פגיעות')),
                ButtonSegment(value: GameMode.hp, label: Text('חיים ונזק')),
              ],
              selected: {_mode},
              onSelectionChanged: (v) => setState(() {
                _mode = v.first;
                _target = _options[1];
              }),
            ),
            const SizedBox(height: 8),
            Text(_mode.goal(_target), style: rubik(14, color: AppColors.mute, w: FontWeight.w400)),
            const SizedBox(height: 12),
            Text(_mode == GameMode.hits ? 'כמה פגיעות לניצחון' : 'כמה חיסולים לניצחון', style: rubik(15)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, children: [
              for (final o in _options)
                ChoiceChip(label: Text('$o'), selected: _target == o, onSelected: (_) => setState(() => _target = o)),
            ]),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('קבוצות (אדומים מול כחולים)'),
              value: _teams,
              onChanged: (v) => setState(() => _teams = v),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 52,
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: AppColors.hot, foregroundColor: Colors.white),
                onPressed: () => widget.onCreate(_mode, _target, _teams),
                child: Text('יצירת חדר', style: rubik(18, w: FontWeight.w900)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
