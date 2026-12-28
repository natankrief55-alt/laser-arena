import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hud.dart';
import 'i18n.dart';
import 'progress.dart';
import 'settings.dart';
import 'signature.dart';
import 'ui.dart';
import 'weapons.dart';

/// Wins in a row, and the people this player has met in a room.
class Honour {
  static int streak = 0, best = 0;
  static List<String> friends = []; // newest first

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    streak = p.getInt('winStreak') ?? 0;
    best = p.getInt('winBest') ?? 0;
    friends = p.getStringList('friends') ?? [];
  }

  static Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setInt('winStreak', streak);
    await p.setInt('winBest', best);
    await p.setStringList('friends', friends);
  }

  /// A match is over. Alone in the room nothing is won.
  static Future<void> ended({required bool won, required Iterable<String> others}) {
    if (others.isEmpty) return Future.value();
    streak = won ? streak + 1 : 0;
    if (streak > best) best = streak;
    friends = [...others, ...friends.where((f) => !others.contains(f))].take(40).toList();
    return _save();
  }

  /// Two letters, from the phone's own region.
  static String get country {
    final c = PlatformDispatcher.instance.locale.countryCode ?? '';
    return RegExp(r'^[A-Z]{2}$').hasMatch(c) ? c : '';
  }

  /// Sorts a country's players inside one index: "IL_0000000042".
  static String placed(String cc, int n) => '${cc}_${n.clamp(0, 9999999999).toString().padLeft(10, '0')}';
}

/// What the kills of one match mean: who owes whom, and who is on a run.
/// Every phone works it out by itself from the same events.
class Feats {
  final Map<String, String> _killer = {}; // who took them down last
  final Map<String, int> _run = {};
  int revenges = 0, bestRun = 0; // mine
  ({bool revenge, int run}) mine = (revenge: false, run: 0); // my latest kill

  ({bool revenge, int run}) kill(String from, String to, String me) {
    final revenge = _killer[from] == to, run = _run[from] = (_run[from] ?? 0) + 1;
    if (revenge) _killer.remove(from);
    _killer[to] = from;
    _run[to] = 0;
    final f = (revenge: revenge, run: run);
    if (from == me) {
      mine = f;
      if (revenge) revenges++;
      if (run > bestRun) bestRun = run;
    }
    return f;
  }

  /// The one this player still has to pay back.
  String? owed(String me) => _killer[me];

  void clear() {
    _killer.clear();
    _run.clear();
    revenges = bestRun = 0;
    mine = (revenge: false, run: 0);
  }
}

/// The metal badge of a rank (ci/real/medals.py).
class RankBadge extends StatelessWidget {
  final int xp;
  final double size;
  const RankBadge(this.xp, {super.key, this.size = 26});

  static String picture(int rank) => 'assets/ranks/${Progress.ranks[rank]}.webp';

  @override
  Widget build(BuildContext context) =>
      SizedBox(width: size * 1.3, height: size, child: Image.asset(picture(Progress.rankOf(xp)), fit: BoxFit.contain, filterQuality: FilterQuality.medium));
}

/// Wins in a row, from two on.
class StreakTag extends StatelessWidget {
  final int n;
  final double size;
  const StreakTag(this.n, {super.key, this.size = 15});

  @override
  Widget build(BuildContext context) => n < 2
      ? const SizedBox.shrink()
      : Row(mainAxisSize: MainAxisSize.min, textDirection: TextDirection.ltr, children: [
          ShaderMask(
            shaderCallback: (r) => const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFE27A), Color(0xFFFF7A1A), Color(0xFFD42A12)]).createShader(r),
            child: Icon(Icons.local_fire_department, size: size * 1.15, color: Colors.white),
          ),
          Text('$n', style: teko(size * 1.15, color: const Color(0xFFFFB347)).copyWith(height: 1.05)),
        ]);
}

/// A player as the others see them: rank, favourite gun, and what they did.
class PlayerCard extends StatelessWidget {
  final String name, gun, frame;
  final int xp, kills, wins, matches, best;
  final VoidCallback? onSettings, onPhoto; // only on one's own card
  const PlayerCard({super.key, required this.name, this.gun = '', this.frame = '', this.xp = 0, this.kills = 0, this.wins = 0, this.matches = 0, this.best = 0, this.onSettings, this.onPhoto});

  factory PlayerCard.of(Map m, {VoidCallback? onSettings, VoidCallback? onPhoto}) {
    int n(String k) => (m[k] as num?)?.toInt() ?? 0;
    return PlayerCard(name: '${m['name'] ?? '?'}', gun: '${m['gun'] ?? ''}', frame: '${m['frame'] ?? ''}', xp: n('xp'), kills: n('kills'), wins: n('wins'), matches: n('matches'), best: n('best'), onSettings: onSettings, onPhoto: onPhoto);
  }

  static Future<void> open(BuildContext context, PlayerCard card) => showDialog<void>(
        context: context,
        builder: (_) => Dialog(backgroundColor: Colors.transparent, insetPadding: const EdgeInsets.all(14), child: card),
      );

  /// A rare gun's own picture, or the plain one's.
  static String? gunPicture(String id) => Signature.byId(id) != null ? 'assets/weapons/thumb_$id.png' : weapons.where((w) => w.id == id).firstOrNull?.thumb;

  @override
  Widget build(BuildContext context) {
    final r = Progress.rankOf(xp), col = Progress.colors[r], pic = gunPicture(gun), left = Progress.missing(xp);
    Widget number(String key, int n) => Expanded(
          child: Column(children: [
            FittedBox(child: Text(fmtNum(n), style: teko(28).copyWith(height: 1.05))),
            FittedBox(child: Text(t(key), style: rubik(11, color: Colors.white60, w: FontWeight.w400))),
          ]),
        );
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 520, maxHeight: 330),
      child: CardFrame(
        frame,
        child: Container(
          decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.lerp(col, const Color(0xFF10161E), .72)!, const Color(0xFF0B0F15)])),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Flexible(
              child: Row(children: [
                RankBadge(xp, size: 104),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    FittedBox(fit: BoxFit.scaleDown, child: Text(name, maxLines: 1, style: title(32))),
                    Text(t('rank_${Progress.ranks[r]}'), style: rubik(16, color: col)),
                    const SizedBox(height: 7),
                    LinearProgressIndicator(value: Progress.toNext(xp), minHeight: 5, color: col, backgroundColor: Colors.white12),
                    const SizedBox(height: 3),
                    Text(left == null ? '${fmtNum(xp)} XP' : '${fmtNum(xp)} / ${fmtNum(xp + left)} XP', textDirection: TextDirection.ltr, style: teko(14, color: Colors.white60)),
                  ]),
                ),
                if (pic != null) SizedBox(width: 130, height: 84, child: Image.asset(pic, fit: BoxFit.contain, filterQuality: FilterQuality.medium)),
              ]),
            ),
            const SizedBox(height: 12),
            Row(children: [number('kills_l', kills), number('wins_l', wins), number('rank_fights', matches), number('best_run', best)]),
            if (onSettings != null) ...[
              const SizedBox(height: 10),
              Row(children: [
                if (onPhoto != null) ...[
                  Expanded(flex: 3, child: SlantButton(label: t('body_photo'), color: kGo, height: 40, fontSize: 18, onTap: onPhoto)),
                  const SizedBox(width: 8),
                  for (final c in [Settings.shirt, Settings.legs, Settings.shoes])
                    if (c != null) Container(width: 20, height: 20, margin: const EdgeInsetsDirectional.only(end: 6), decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: Colors.white70, width: 1.5))),
                ],
                Expanded(flex: 2, child: SlantButton(label: t('settings'), color: const Color(0xFF22303F), height: 40, fontSize: 18, onTap: onSettings)),
              ]),
            ],
          ]),
        ),
      ),
    );
  }
}
