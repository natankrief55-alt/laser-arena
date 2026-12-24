import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'gear.dart';
import 'i18n.dart';
import 'match.dart';
import 'orders.dart';
import 'season.dart';
import 'wallet.dart';

/// The kinds of missions in the campaign.
enum Job { clear, defend, rescue, sniper, timed, stealth, escort, boss }

enum GoalKind { hp, post, medic, heads, accuracy, time, clean, shots }

/// One of the two extra stars of a mission.
class Goal {
  final GoalKind kind;
  final int n;
  const Goal(this.kind, [this.n = 0]);

  String get title => t('goal_${kind == GoalKind.hp ? 'health' : kind.name}', [kind == GoalKind.time ? clock(n) : n]);

  bool met(OpResult r) => switch (kind) {
        GoalKind.hp => r.hp * 100 >= n,
        GoalKind.post || GoalKind.medic => r.guarded * 100 >= n,
        GoalKind.heads => r.heads >= n,
        GoalKind.accuracy => r.shots > 0 && r.hits * 100 >= n * r.shots,
        GoalKind.time => r.secs <= n,
        GoalKind.clean => r.hostagesHit == 0,
        GoalKind.shots => r.shots <= n,
      };

  static String clock(num secs) => '${secs ~/ 60}:${(secs.floor() % 60).toString().padLeft(2, '0')}';
}

/// How a mission went.
class OpResult {
  final double hp, guarded, secs; // hp and guarded: 0..1 of full
  final int heads, hits, shots, hostagesHit, killed;
  const OpResult({this.hp = 1, this.guarded = 1, this.secs = 0, this.heads = 0, this.hits = 0, this.shots = 0, this.hostagesHit = 0, this.killed = 0});
}

/// One mission.
class Op {
  final int chapter, index; // both from 1
  final Job job;
  final bool soldiers; // or drones
  const Op(this.chapter, this.index, this.job, this.soldiers);

  int get id => (chapter - 1) * Ops.perChapter + index;
  double get _hard => 1 + (math.min(chapter, 12) - 1) * 1.25 + (index - 1) * .16;

  /// Drones hit harder than soldiers late in the endless drill, and never
  /// hide; here both are as hard.
  int get level => (soldiers ? _hard : 1 + (_hard - 1) * .66).round();

  Orders get orders {
    final n = (2 + _hard * .28).round(), crowd = math.min(4, 2 + _hard ~/ 5);
    return switch (job) {
      Job.clear => Orders(level: level, waves: [n, n + 1, n + 1], together: crowd),
      Job.defend => Orders(level: level, waves: [n, n, n + 1, n + 1], together: crowd),
      Job.rescue => Orders(level: level, waves: [n + 5], together: math.min(3, crowd)),
      Job.sniper => Orders(level: level, waves: [n + 5], together: 2, far: 2.1),
      Job.timed => Orders(level: math.max(1, level - 1), waves: [n + (soldiers ? 7 : 10)], together: math.min(4, crowd + 1)),
      Job.stealth => Orders(level: level, waves: [n, n + 1], together: 2, hurt: 2.4),
      Job.escort => Orders(level: level, waves: [n - 1, n, n, n], together: crowd),
      Job.boss => Orders(level: level, waves: [n + 1, n], together: math.min(3, crowd), boss: true),
    };
  }

  int get enemies => orders.enemies;

  /// Seconds an enemy is expected to take, with coming in and hiding.
  double get _each => soldiers ? 4.9 : 3.4;

  /// Timed missions are lost after this many seconds.
  int? get limit => job == Job.timed ? _round(15 + enemies * _each) : null;
  static int _round(double s) => (s / 5).round() * 5;

  /// The campaign brings the right gun to a sniper mission.
  int? get weapon => job == Job.sniper ? 3 : null;

  int get hostages => job == Job.rescue ? (chapter < 4 ? 2 : 3) : 0;

  List<Goal> get goals {
    final e = enemies, heads = soldiers ? Goal(GoalKind.heads, math.max(2, (e * .34).round())) : const Goal(GoalKind.accuracy, 35);
    return switch (job) {
      Job.clear => [const Goal(GoalKind.hp, 50), heads],
      Job.defend => [const Goal(GoalKind.post, 60), heads],
      Job.rescue => [const Goal(GoalKind.clean), Goal(GoalKind.time, _round(20 + e * _each * 1.15))],
      Job.sniper => [Goal(GoalKind.shots, (e * 1.8).round() + 1), heads],
      Job.timed => [Goal(GoalKind.time, _round(limit! * .7)), const Goal(GoalKind.accuracy, 35)],
      Job.stealth => [const Goal(GoalKind.hp, 65), heads],
      Job.escort => [const Goal(GoalKind.medic, 60), const Goal(GoalKind.hp, 50)],
      Job.boss => [const Goal(GoalKind.hp, 40), Goal(GoalKind.time, _round(50 + e * _each * 1.35))],
    };
  }

  String get title => t('job_${job.name}');
  String get brief => t('jb_${job.name}', [enemies, limit ?? 0, hostages]);
}

class Chapter {
  final int n;
  final String name;
  final List<Op> ops;
  const Chapter(this.n, this.name, this.ops);
}

/// What finishing a mission gave.
class OpPay {
  final int stars, fresh; // now, and new ones among them
  final int coins, xp; // xp: for the new stars, on top of the points for playing
  final List<Prize> prizes;
  final bool opened; // a new chapter
  const OpPay({this.stars = 0, this.fresh = 0, this.coins = 0, this.xp = 0, this.prizes = const [], this.opened = false});
}

/// The campaign: chapters of ten missions, their stars, and lifetime
/// achievements. Kept on the phone. The admin can switch it off, change what
/// it pays and add chapters (config/operations).
class Ops {
  static const perChapter = 10;

  /// Small letters are soldiers, capitals are drones.
  static const _jobs = [
    'cCdrTspeDb', 'TcrsDpCetB', 'dCsrpTecDb', 'CtpdrsEDcB', 'srTDepcCdb', //
    'DpCreTsdcB', 'tsdEpCrDcb', 'pDrcTsCedB', 'sCeDptrdTb', 'DrspEcTdCb',
  ];
  static const _letters = {'c': Job.clear, 'd': Job.defend, 'r': Job.rescue, 's': Job.sniper, 't': Job.timed, 'p': Job.stealth, 'e': Job.escort, 'b': Job.boss};
  static const maps = 10; // pictures in assets/ops

  // ---- what the admin decides
  static bool on = true;
  static int coinsFirst = 2, coinsStar = 1, coinsBoss = 12, coinsAgain = 1;
  static List<(String, String)> _extra = const []; // name, jobs

  static List<Chapter> chapters = _build();
  static List<Chapter> _build() => [
        for (var i = 0; i < _jobs.length; i++) Chapter(i + 1, '', parse(i + 1, _jobs[i])!),
        for (final (i, (name, jobs)) in _extra.indexed) Chapter(_jobs.length + i + 1, name, parse(_jobs.length + i + 1, jobs)!),
      ];

  /// Ten letters into ten missions; null when it is not a proper chapter.
  static List<Op>? parse(int chapter, String jobs) {
    final s = jobs.trim();
    if (s.length != perChapter || s.split('').any((c) => !_letters.containsKey(c.toLowerCase()))) return null;
    Op make(int i) {
      final job = _letters[s[i].toLowerCase()]!;
      // people are held and aimed at only by people
      final soldiers = s[i] == s[i].toLowerCase() || const {Job.rescue, Job.sniper, Job.stealth}.contains(job);
      return Op(chapter, i + 1, job, soldiers);
    }

    return [for (var i = 0; i < s.length; i++) make(i)];
  }

  static void apply(Map m) {
    int n(String k, int old) => m[k] is num ? (m[k] as num).toInt().clamp(0, 100000) : old;
    if (m['on'] is bool) on = m['on'] as bool;
    coinsFirst = n('first', coinsFirst);
    coinsStar = n('star', coinsStar);
    coinsBoss = n('boss', coinsBoss);
    coinsAgain = n('again', coinsAgain);
    final x = m['extra'];
    final rows = x is List ? x : (x is Map ? (x.entries.toList()..sort((a, b) => '${a.key}'.compareTo('${b.key}'))).map((e) => e.value).toList() : const []);
    final add = <(String, String)>[];
    for (final r in rows) {
      if (r is! Map || parse(1, '${r['jobs'] ?? ''}') == null || '${r['name'] ?? ''}'.trim().isEmpty) break; // later ones keep their numbers
      add.add(('${r['name']}'.trim(), '${r['jobs']}'.trim()));
    }
    _extra = add;
    chapters = _build();
    version.value++;
  }

  // ---- what the player did
  static final ValueNotifier<int> version = ValueNotifier(0);
  static final Map<int, int> _got = {}; // mission -> bits: done, first goal, second goal
  static final Set<String> _paid = {}; // chapter chests handed out
  static final Map<String, int> _stats = {}, _claimed = {};
  static int _fails = 0, _failed = 0; // in a row, at this mission
  static int _lastDay = -1;

  static List<Op> get all => [for (final c in chapters) ...c.ops];
  static bool done(Op o) => (_got[o.id] ?? 0) & 1 == 1;
  static bool goalDone(Op o, int i) => (_got[o.id] ?? 0) & (2 << i) != 0;
  static int stars(Op o) => _bits(_got[o.id] ?? 0);
  static int _bits(int b) => (b & 1) + (b >> 1 & 1) + (b >> 2 & 1);
  static int starsIn(Chapter c) => c.ops.fold(0, (a, o) => a + stars(o));
  static int get allStars => chapters.fold(0, (a, c) => a + starsIn(c));
  static bool open(Op o) => o.id == 1 || done(o) || (_got[o.id - 1] ?? 0) & 1 == 1;
  static bool chapterOpen(Chapter c) => open(c.ops.first);

  /// The mission to play now.
  static Op get next => all.firstWhere((o) => !done(o), orElse: () => all.last);
  static Op? after(Op o) => all.where((x) => x.id == o.id + 1).firstOrNull;

  /// Losing the same mission again and again makes the hits on the player a
  /// little lighter, so nobody stays stuck.
  static double mercy(Op o) => _failed == o.id ? math.max(.6, 1 - _fails * .1) : 1;

  static void lost(Op o) {
    _fails = _failed == o.id ? _fails + 1 : 1;
    _failed = o.id;
    _save();
  }

  /// A mission was finished. Coins are for new stars; playing it again for fun
  /// pays next to nothing.
  static OpPay won(Op o, OpResult r) {
    final old = _got[o.id] ?? 0, chapter = chapters[o.chapter - 1];
    var bits = old | 1;
    for (final (i, g) in o.goals.indexed) {
      if (g.met(r)) bits |= 2 << i;
    }
    _got[o.id] = bits;
    if (_failed == o.id) _fails = _failed = 0;
    final first = old & 1 == 0, fresh = _bits(bits) - _bits(old);
    final want = (first ? (o.job == Job.boss ? coinsBoss : coinsFirst) : coinsAgain) + fresh * coinsStar;
    final prizes = <Prize>[
      if (o.job == Job.boss && _paid.add('boss${o.chapter}')) chest(o.chapter),
      if (starsIn(chapter) == perChapter * 3 && _paid.add('gold${o.chapter}')) goldChest(o.chapter),
    ];
    for (final p in prizes) {
      p.give(paid: false);
      // what it is worth comes off this season's free coins
      Wallet.countWorth(p.worth);
    }
    did({
      'ops': first ? 1 : 0,
      'stars': fresh,
      'boss': first && o.job == Job.boss ? 1 : 0,
      'saved': math.max(0, o.hostages - r.hostagesHit),
      'held': o.job == Job.defend || o.job == Job.escort ? 1 : 0,
    });
    return OpPay(stars: _bits(bits), fresh: fresh, coins: Wallet.earn(want), xp: fresh * 40 + (first && o.job == Job.boss ? 150 : 0), prizes: prizes, opened: first && o.job == Job.boss && o.chapter < chapters.length);
  }

  /// For beating a chapter's boss, and for all of its stars.
  static Prize chest(int chapter) => Prize(PrizeKind.gear, const [Gear.frag, Gear.smoke, Gear.medkit, Gear.flash, Gear.radar][(chapter - 1) % 5].name, 1);
  static Prize goldChest(int chapter) => Prize(PrizeKind.gear, const [Gear.shield, Gear.emp, Gear.medkit, Gear.drone, Gear.flash][(chapter - 1) % 5].name, 1);

  // ---- achievements

  /// Adds to the lifetime numbers. 'wave' and 'level' keep the best.
  static void did(Map<String, int> what, {DateTime? now}) {
    what.forEach((k, n) {
      if (n <= 0) return;
      _stats[k] = k == 'wave' || k == 'level' ? math.max(_stats[k] ?? 0, n) : (_stats[k] ?? 0) + n;
    });
    final day = Season.dayOf(now ?? DateTime.now());
    if (day != _lastDay) {
      _stats['days'] = (_stats['days'] ?? 0) + 1;
      _lastDay = day;
    }
    _save();
  }

  static int stat(String k) => switch (k) {
        'kills' => (_stats['solo'] ?? 0) + (_stats['kill'] ?? 0),
        _ => _stats[k] ?? 0,
      };

  static int get waiting => Feat.all.where((f) => f.ready).length;
  static int tierOf(Feat f) => _claimed[f.kind] ?? 0;

  /// Takes the next step of an achievement: coins (under the usual limits)
  /// and season points. Null when there is nothing to take.
  static ({int coins, int xp})? claim(Feat f) {
    if (!f.ready) return null;
    final i = tierOf(f);
    _claimed[f.kind] = i + 1;
    final got = Wallet.earn(Feat.coins[i]);
    Season.bonus(Feat.xp[i]);
    _save();
    return (coins: got, xp: Feat.xp[i]);
  }

  // ---- keeping it

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    Map s;
    try {
      s = jsonDecode(p.getString('ops') ?? '{}') as Map;
    } catch (_) {
      s = {};
    }
    Map<String, int> ints(String k) => {for (final e in (s[k] as Map? ?? const {}).entries) '${e.key}': (e.value as num).toInt()};
    _got
      ..clear()
      ..addAll({for (final e in ints('got').entries) int.parse(e.key): e.value});
    _stats
      ..clear()
      ..addAll(ints('stats'));
    _claimed
      ..clear()
      ..addAll(ints('claimed'));
    _paid
      ..clear()
      ..addAll([for (final x in s['paid'] as List? ?? const []) '$x']);
    _fails = (s['fails'] as num?)?.toInt() ?? 0;
    _failed = (s['failed'] as num?)?.toInt() ?? 0;
    _lastDay = (s['day'] as num?)?.toInt() ?? -1;
    version.value++;
  }

  static Future<void> _save() async {
    version.value++;
    final p = await SharedPreferences.getInstance();
    await p.setString(
        'ops',
        jsonEncode({
          'got': {for (final e in _got.entries) '${e.key}': e.value},
          'stats': _stats, 'claimed': _claimed, 'paid': _paid.toList(), 'fails': _fails, 'failed': _failed, 'day': _lastDay,
        }));
    try {
      if (Net.myIdOrEmpty.isNotEmpty) await Net.db.ref('users/${Net.myId}/ops').set({'done': _got.values.where((b) => b & 1 == 1).length, 'stars': allStars});
    } catch (_) {}
  }
}

/// A lifetime achievement in three steps: bronze, silver, gold.
class Feat {
  final String kind;
  final List<int> steps;
  const Feat(this.kind, this.steps);

  static const coins = [5, 12, 25], xp = [100, 250, 500];
  static const all = [
    Feat('kills', [100, 1000, 5000]),
    Feat('head', [50, 500, 2500]),
    Feat('ops', [10, 50, 100]),
    Feat('stars', [30, 150, 300]),
    Feat('boss', [1, 5, 10]),
    Feat('saved', [6, 30, 100]),
    Feat('held', [3, 15, 40]),
    Feat('wave', [5, 10, 20]),
    Feat('win', [1, 25, 100]),
    Feat('gear', [10, 100, 500]),
    Feat('level', [10, 30, 50]),
    Feat('days', [3, 14, 60]),
  ];

  int get tier => Ops.tierOf(this); // steps already taken
  bool get full => tier >= steps.length;
  int get goal => steps[math.min(tier, steps.length - 1)];
  int get count => math.min(goal, Ops.stat(kind));
  bool get ready => !full && Ops.stat(kind) >= goal;
  String get title => t('ach_$kind');
  String get about => t('ad_$kind', [goal]);
}
