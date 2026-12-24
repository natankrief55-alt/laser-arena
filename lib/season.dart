import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'gear.dart';
import 'i18n.dart';
import 'match.dart';
import 'operations.dart';
import 'progress.dart';
import 'settings.dart';
import 'signature.dart';
import 'wallet.dart';

enum PrizeKind { coins, gear, laser, gun, up, frame, win }

/// One reward of the season pass, written as "gear:smoke:2" or "gun:venom".
class Prize {
  final PrizeKind kind;
  final String id;
  final int n;
  const Prize(this.kind, this.id, this.n);

  static Prize? parse(Object? raw) {
    final p = '${raw ?? ''}'.trim().split(':');
    final kind = PrizeKind.values.where((k) => k.name == p[0]).firstOrNull;
    if (kind == null || p.length < 2) return null;
    final n = kind == PrizeKind.coins ? int.tryParse(p[1]) : (p.length > 2 ? int.tryParse(p[2]) : 1);
    if (n == null || n < 1 || n > 100000) return null;
    final ok = switch (kind) {
      PrizeKind.coins => true,
      PrizeKind.gear => Gear.values.any((g) => g.name == p[1]),
      PrizeKind.laser => (int.tryParse(p[1]) ?? -1) > 0 && int.parse(p[1]) < Settings.laserColors.length,
      PrizeKind.gun || PrizeKind.up => Signature.byId(p[1]) != null,
      PrizeKind.frame => Settings.frames.contains(p[1]),
      PrizeKind.win => Settings.wins.contains(p[1]),
    };
    return ok ? Prize(kind, kind == PrizeKind.coins ? '' : p[1], n) : null;
  }

  Gear get gear => Gear.values.byName(id);
  Signature get gun => Signature.byId(id)!;

  /// Worth showing off: the big ones on the track.
  bool get special => kind.index >= PrizeKind.laser.index;

  String get title => switch (kind) {
        PrizeKind.coins => '$n ${t('coins')}',
        PrizeKind.gear => n == 1 ? gear.title : '${gear.title} \u2066×$n\u2069',
        PrizeKind.laser => t('laser_item', [Settings.laserNames[int.parse(id)]]),
        PrizeKind.gun => gun.title,
        PrizeKind.up => t('free_up', [gun.title]),
        PrizeKind.frame => t('frame_$id'),
        PrizeKind.win => t('win_$id'),
      };

  /// What it would cost in the store, for the "worth" line.
  int get worth => switch (kind) {
        PrizeKind.coins => n,
        PrizeKind.gear => gear.rule.price * n,
        PrizeKind.laser || PrizeKind.frame || PrizeKind.win => 200,
        PrizeKind.gun => 1600,
        PrizeKind.up => 250,
      };

  Future<void> give({required bool paid}) async {
    switch (kind) {
      case PrizeKind.coins:
        // coins of the free row count toward the free coin limit
        paid ? await Wallet.addCoins(n) : await Wallet.gift(n);
      case PrizeKind.gear:
        await Wallet.buyGear({gear: n}, 0);
      case PrizeKind.laser:
        await Wallet.grant('laser$id');
      case PrizeKind.gun:
        await Wallet.grant(id);
      case PrizeKind.up:
        await Wallet.raise(gun);
      case PrizeKind.frame:
        await Wallet.grant('frame_$id');
        Settings.frame = id;
        await Settings.save();
      case PrizeKind.win:
        await Wallet.grant('win_$id');
        Settings.win = id;
        await Settings.save();
    }
  }
}

/// Something to do for season points. Progress is counted by [kind].
class Mission {
  final String kind;
  final int goal, xp, coins;
  const Mission(this.kind, this.goal, this.xp, [this.coins = 0]);
  String get title => t(goal == 1 ? 'm_${kind}1' : 'm_$kind', [goal]);
}

/// The season pass: 50 levels, a free row and a premium row. Started, ended
/// and filled from the admin dashboard (config/seasons).
class Season {
  static const levels = 50;

  // ---- what the admin decides
  static int id = 1;
  static bool on = true;
  static String name = 'VENOM';
  static int price = 1200; // coins, once a season
  static int base = 350, step = 14; // points from level n to the next: base + step * n
  static int loginXp = 100, dailyXp = 150, weeklyXp = 600, dailyCoins = 4, weeklyCoins = 15, soloCap = 500, dayCap = 4000;
  static Map<int, Prize> free = _row(defaultFree), premium = _row(defaultPremium);

  static const defaultFree = '1 gear:smoke:1;3 coins:10;5 gear:frag:1;8 coins:15;10 gear:medkit:1;13 coins:15;15 gear:flash:1;18 coins:15;20 gear:shield:1;'
      '23 coins:20;25 gear:radar:1;28 coins:20;30 gear:emp:1;33 coins:20;35 gear:smoke:2;38 coins:25;40 gear:drone:1;43 coins:25;45 gear:medkit:2;48 coins:35;50 laser:6';
  static const defaultPremium = '1 laser:5;2 gear:smoke:2;3 coins:20;4 gear:medkit:2;5 frame:acid;6 gear:frag:3;7 coins:20;8 gear:flash:2;9 gear:radar:2;10 gear:drone:1;'
      '11 coins:20;12 gear:shield:2;13 gear:emp:2;14 gear:smoke:3;15 gun:venom;16 coins:20;17 gear:frag:3;18 gear:medkit:2;19 gear:flash:2;20 up:venom;'
      '21 coins:20;22 gear:radar:2;23 gear:drone:1;24 gear:smoke:3;25 win:venom;26 coins:20;27 gear:shield:2;28 gear:emp:2;29 gear:frag:3;30 up:venom;'
      '31 coins:20;32 gear:medkit:3;33 gear:flash:3;34 gear:radar:3;35 gear:drone:2;36 coins:30;37 gear:smoke:3;38 gear:shield:2;39 gear:emp:2;40 up:venom;'
      '41 coins:30;42 gear:frag:5;43 gear:medkit:3;44 gear:drone:2;45 up:venom;46 coins:50;47 gear:shield:3;48 gear:emp:3;49 coins:100;50 frame:gold';

  static Map<int, Prize> _row(String s) => {
        for (final e in s.split(';'))
          if (Prize.parse(e.split(' ').last) case final p?) int.parse(e.split(' ').first): p,
      };

  // ---- what the player did
  static final ValueNotifier<int> version = ValueNotifier(0);
  static int xp = 0;
  static bool paid = false;
  static final Set<int> _gotFree = {}, _gotPaid = {};
  static int _state = 0; // the season all this belongs to; 0: none yet
  static int _day = -1, _week = -1, _dayXp = 0, _soloXp = 0;
  static final Map<String, int> _daily = {}, _weekly = {};
  static final Set<String> _doneDaily = {}, _doneWeekly = {};
  static bool _loaded = false;

  // ---- levels

  static int need(int level) => base + step * level;
  static int startOf(int level) => base * (level - 1) + step * level * (level - 1) ~/ 2;
  static int levelAt(int x) {
    var l = 1;
    while (l < levels && x >= startOf(l + 1)) {
      l++;
    }
    return l;
  }

  static int get level => levelAt(xp);

  /// 0..1 of the way to the next level.
  static double progressAt(int x) {
    final l = levelAt(x);
    return l >= levels ? 1 : ((x - startOf(l)) / need(l)).clamp(0.0, 1.0);
  }

  // ---- rewards

  static bool got(int l, {required bool premium}) => (premium ? _gotPaid : _gotFree).contains(l);
  static bool canTake(int l, {required bool premium}) => (premium ? Season.premium : free).containsKey(l) && l <= level && (!premium || paid) && !got(l, premium: premium);

  static List<(int, bool)> get waiting => [
        for (var l = 1; l <= level; l++)
          for (final p in const [false, true])
            if (canTake(l, premium: p)) (l, p),
      ];

  static Future<Prize?> take(int l, {required bool premium}) async {
    if (!canTake(l, premium: premium)) return null;
    final p = (premium ? Season.premium : free)[l]!;
    (premium ? _gotPaid : _gotFree).add(l); // before the gift, so a second touch gets nothing
    await p.give(paid: premium);
    await _save();
    return p;
  }

  static Future<List<Prize>> takeAll() async {
    final out = <Prize>[];
    for (final (l, p) in waiting) {
      if (await take(l, premium: p) case final x?) out.add(x);
    }
    return out;
  }

  /// Opens the premium row for this season, with everything already reached.
  static Future<bool> buy() async {
    if (paid || !on || !await Wallet.spend(price)) return false;
    paid = true;
    await _save();
    return true;
  }

  static int get premiumWorth => premium.values.fold(0, (a, p) => a + p.worth);

  // ---- missions

  static const _soloDaily = [Mission('solo', 20, 0), Mission('head', 8, 0), Mission('ops', 3, 0), Mission('wave', 5, 0), Mission('gear', 2, 0)];
  static const _duelDaily = [Mission('match', 2, 0), Mission('hit', 30, 0), Mission('win', 1, 0)];
  static const _soloWeekly = [Mission('solo', 150, 0), Mission('head', 60, 0), Mission('ops', 12, 0), Mission('gear', 12, 0)];
  static const _duelWeekly = [Mission('match', 10, 0), Mission('hit', 200, 0), Mission('win', 4, 0)];

  /// Two that can be done alone and one against people, new every day.
  static List<Mission> _pick(List<Mission> all, List<Mission> duel, int k, int xp, int coins) {
    // the campaign can be switched off in the admin
    final solo = [for (final m in all) if (m.kind != 'ops' || Ops.on) m];
    final a = k % solo.length, b = (a + 1 + (k ~/ solo.length) % (solo.length - 1)) % solo.length;
    return [for (final m in [solo[a], solo[b], duel[k % duel.length]]) Mission(m.kind, m.goal, xp, coins)];
  }

  static List<Mission> get daily => _pick(_soloDaily, _duelDaily, math.max(0, _day), dailyXp, dailyCoins);
  static List<Mission> get weekly => _pick(_soloWeekly, _duelWeekly, math.max(0, _week), weeklyXp, weeklyCoins);
  static int count(Mission m, {required bool weekly}) => math.min(m.goal, (weekly ? _weekly : _daily)[m.kind] ?? 0);
  static bool done(Mission m, {required bool weekly}) => (weekly ? _doneWeekly : _doneDaily).contains(m.kind);

  static int dayOf(DateTime d) => DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(2024)).inDays;

  static bool _turnDay(DateTime now) {
    final d = dayOf(now), w = Economy.week(now), fresh = d != _day;
    if (fresh) {
      _day = d;
      _dayXp = _soloXp = 0;
      _daily.clear();
      _doneDaily.clear();
    }
    if (w != _week) {
      _week = w;
      _weekly.clear();
      _doneWeekly.clear();
    }
    return fresh;
  }

  /// Counts what was done. 'wave' keeps the best, the rest adds up. Returns
  /// the points that the finished missions gave.
  static int _report(Map<String, int> did) {
    did.forEach((k, n) {
      for (final m in [_daily, _weekly]) {
        m[k] = k == 'wave' ? math.max(m[k] ?? 0, n) : (m[k] ?? 0) + n;
      }
    });
    var won = 0, coins = 0;
    for (final (list, weekly) in [(daily, false), (Season.weekly, true)]) {
      for (final m in list) {
        if (count(m, weekly: weekly) >= m.goal && (weekly ? _doneWeekly : _doneDaily).add(m.kind)) {
          won += m.xp;
          coins += m.coins;
        }
      }
    }
    missionCoins = Wallet.earn(coins);
    return won;
  }

  /// Coins that finished missions gave in the last [played].
  static int missionCoins = 0;

  /// Points outside the daily limits: achievements.
  static void bonus(int n) {
    if (!_loaded || !on || n <= 0) return;
    xp += n;
    _save();
  }

  /// Points for playing, under the day's limits, plus finished missions.
  /// Returns what was added.
  static int played(Map<String, int> did, int points, {bool solo = false, DateTime? now}) {
    missionCoins = 0;
    Ops.did({for (final e in did.entries) e.key: e.key == 'ops' ? 0 : e.value}, now: now);
    if (!_loaded || !on) return 0;
    _turnDay(now ?? DateTime.now());
    if (solo) {
      points = math.min(points, soloCap - _soloXp);
      _soloXp += math.max(0, points);
    }
    points = math.max(0, math.min(points, dayCap - _dayXp));
    _dayXp += points;
    final all = points + _report(did);
    xp += all;
    Ops.did({'level': level}, now: now);
    _save();
    return all;
  }

  /// A training run: a little for every enemy and wave.
  static int forSolo(int killed, int wave) => math.min(250, killed * 6 + wave * 12);

  // ---- keeping it

  static Future<void> load([DateTime? now]) async {
    final p = await SharedPreferences.getInstance();
    Map m(String k) {
      try {
        return jsonDecode(p.getString(k) ?? '{}') as Map;
      } catch (_) {
        return {};
      }
    }

    final s = m('season');
    int n(String k, [int d = 0]) => (s[k] as num?)?.toInt() ?? d;
    void set(Set<int> to, String k) => to
      ..clear()
      ..addAll([for (final x in s[k] as List? ?? const []) (x as num).toInt()]);
    void counts(Map<String, int> to, String k) => to
      ..clear()
      ..addAll({for (final e in (s[k] as Map? ?? const {}).entries) '${e.key}': (e.value as num).toInt()});
    void names(Set<String> to, String k) => to
      ..clear()
      ..addAll([for (final x in s[k] as List? ?? const []) '$x']);
    _state = n('id');
    xp = n('xp');
    paid = s['paid'] == true;
    set(_gotFree, 'free');
    set(_gotPaid, 'prem');
    _day = n('day', -1);
    _week = n('week', -1);
    _dayXp = n('dayXp');
    _soloXp = n('soloXp');
    counts(_daily, 'daily');
    counts(_weekly, 'weekly');
    names(_doneDaily, 'doneDaily');
    names(_doneWeekly, 'doneWeekly');
    // the last known season, so that a start without a network keeps it
    final c = m('seasonConfig');
    if (c.isNotEmpty) _read(c);
    _loaded = true;
    if (_state == 0) _state = id;
    if (_state != id) await _next(id);
    if (on && _turnDay(now ?? DateTime.now())) xp += loginXp;
    await _save();
  }

  /// config/seasons: {active, on, s1: {name, price, ..., free: {l1: ...}, premium: {...}}}
  static Future<void> apply(Map m) async {
    final to = m['active'] is num ? (m['active'] as num).toInt() : id;
    // the old season's rewards that were earned and forgotten are handed over
    if (_loaded && to != _state) await _next(to);
    _read(m);
    version.value++;
    if (!_loaded) return;
    await (await SharedPreferences.getInstance()).setString('seasonConfig', jsonEncode(m));
  }

  static Future<void> _next(int to) async {
    if (_state != 0) await takeAll();
    _state = to;
    xp = 0;
    paid = false;
    _gotFree.clear();
    _gotPaid.clear();
    _dayXp = _soloXp = 0;
    await _save();
  }

  static void _read(Map m) {
    if (m['active'] is num) id = (m['active'] as num).toInt();
    if (m['on'] is bool) on = m['on'] as bool;
    final s = m['s$id'];
    if (s is! Map) return;
    int n(String k, int old, int lo, int hi) => s[k] is num ? (s[k] as num).toInt().clamp(lo, hi) : old;
    if ('${s['name'] ?? ''}'.trim().isNotEmpty) name = '${s['name']}'.trim();
    price = n('price', price, 1, 1000000);
    base = n('base', base, 10, 1000000);
    step = n('step', step, 0, 100000);
    loginXp = n('loginXp', loginXp, 0, 100000);
    dailyXp = n('dailyXp', dailyXp, 0, 100000);
    weeklyXp = n('weeklyXp', weeklyXp, 0, 100000);
    dailyCoins = n('dailyCoins', dailyCoins, 0, 1000);
    weeklyCoins = n('weeklyCoins', weeklyCoins, 0, 1000);
    soloCap = n('soloCap', soloCap, 0, 1000000);
    dayCap = n('dayCap', dayCap, 0, 1000000);
    Map<int, Prize>? row(Object? r) => r is! Map
        ? null
        : {
            for (var l = 1; l <= levels; l++)
              if (Prize.parse(r['l$l']) case final p?) l: p,
          };
    free = row(s['free']) ?? free;
    premium = row(s['premium']) ?? premium;
  }

  static Future<void> _save() async {
    version.value++;
    final p = await SharedPreferences.getInstance();
    await p.setString(
        'season',
        jsonEncode({
          'id': _state, 'xp': xp, 'paid': paid, 'free': _gotFree.toList(), 'prem': _gotPaid.toList(),
          'day': _day, 'week': _week, 'dayXp': _dayXp, 'soloXp': _soloXp,
          'daily': _daily, 'weekly': _weekly, 'doneDaily': _doneDaily.toList(), 'doneWeekly': _doneWeekly.toList(),
        }));
    try {
      if (Net.myIdOrEmpty.isNotEmpty) await Net.db.ref('users/${Net.myId}/season').set({'id': _state, 'xp': xp, 'level': level, 'paid': paid});
    } catch (_) {}
  }

  /// Rank points of a match count for the season as they are.
  static int forMatch({required int kills, required int hits, required bool won}) => Progress.forMatch(kills: kills, hits: hits, won: won);
}
