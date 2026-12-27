import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'match.dart';

/// Experience points and the rank they earn. Kept on the phone and copied to
/// the player's own record, where the seasons will read it.
class Progress {
  static final ValueNotifier<int> xp = ValueNotifier(0);

  // config/rewards
  static int perKill = 40, perHit = 4, win = 150, play = 60;

  static const perRevenge = 25;

  static const ranks = ['bronze', 'silver', 'gold', 'platinum', 'diamond', 'master', 'legend'];
  static const _from = [0, 1500, 5000, 12000, 25000, 50000, 100000];
  static const colors = [Color(0xFFC98B5A), Color(0xFFC5D0DA), Color(0xFFFFC44D), Color(0xFF7FE3E0), Color(0xFF6FA8FF), Color(0xFFC07BFF), Color(0xFFFF5B4A)];

  static Future<void> load() async => xp.value = (await SharedPreferences.getInstance()).getInt('xp') ?? 0;

  static int rankOf(int x) => _from.lastIndexWhere((f) => x >= f).clamp(0, ranks.length - 1);

  /// 0..1 of the way from this rank to the next.
  static double toNext(int x) {
    final r = rankOf(x);
    return r == ranks.length - 1 ? 1 : (x - _from[r]) / (_from[r + 1] - _from[r]);
  }

  static int? missing(int x) => rankOf(x) == ranks.length - 1 ? null : _from[rankOf(x) + 1] - x;

  static int forMatch({required int kills, required int hits, required bool won, int revenges = 0}) => math.min(1500, kills * perKill + revenges * perRevenge + hits * perHit + (won ? win : 0) + play);

  static Future<void> add(int n) async {
    if (n <= 0) return;
    xp.value += n;
    await (await SharedPreferences.getInstance()).setInt('xp', xp.value);
    try {
      if (Net.myIdOrEmpty.isNotEmpty) await Net.db.ref('users/${Net.myId}/xp').set(xp.value);
    } catch (_) {}
  }
}
