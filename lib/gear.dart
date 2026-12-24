import 'dart:math' as math;

import 'i18n.dart';

/// The tactical items. The first four are thrown, the rest work at once.
enum Gear { smoke, frag, flash, emp, shield, medkit, drone, radar }

/// What each item costs and does. Everything can be changed from the admin
/// dashboard (config/gear) without a new version.
class GearRule {
  int price; // coins for one
  double secs; // how long it works
  double power; // part of full health it deals, absorbs or gives back
  GearRule(this.price, this.secs, this.power);

  static final Map<Gear, GearRule> _all = {
    Gear.smoke: GearRule(30, 7, 0),
    Gear.frag: GearRule(25, 0, 0), // its damage is Combat.grenade
    Gear.flash: GearRule(30, 3.5, 0),
    Gear.emp: GearRule(40, 5, 0),
    Gear.shield: GearRule(35, 0, .3),
    Gear.medkit: GearRule(25, 0, .4),
    Gear.drone: GearRule(60, 14, .03),
    Gear.radar: GearRule(25, 8, 0),
  };

  /// Bought items one player may use between two respawns.
  static int perLife = 4;

  /// Off for the bigger packs.
  static double off5 = .1, off10 = .2;

  static void apply(Map m) {
    double n(Object? v, double old, double lo, double hi) => v is num ? v.toDouble().clamp(lo, hi) : old;
    perLife = n(m['perLife'], perLife.toDouble(), 0, 50).round();
    off5 = n(m['off5'], off5, 0, .9);
    off10 = n(m['off10'], off10, 0, .9);
    for (final g in Gear.values) {
      final e = m[g.name];
      if (e is! Map) continue;
      final r = _all[g]!;
      r.price = n(e['price'], r.price.toDouble(), 1, 100000).round();
      r.secs = n(e['secs'], r.secs, 0, 30);
      r.power = n(e['power'], r.power, 0, 1);
    }
  }
}

extension GearInfo on Gear {
  GearRule get rule => GearRule._all[this]!;
  bool get thrown => index <= Gear.emp.index;

  /// Only means something where there is a health bar.
  bool get needsHealth => this == Gear.shield || this == Gear.medkit;
  String get title => t('gear_$name');
  String get about => t('gd_$name', [rule.secs % 1 == 0 ? rule.secs.round() : rule.secs]);
  String get image => 'assets/gear/$name.webp';

  /// Coins for a pack of [n]; [sale] 0..0.9 is taken off on top.
  int packPrice(int n, {double sale = 0}) {
    final off = n >= 10 ? GearRule.off10 : (n >= 5 ? GearRule.off5 : 0.0);
    return math.max(1, (rule.price * n * (1 - off) * (1 - sale)).round());
  }
}

/// Coins that are given for playing stay scarce: full pay for the first half
/// of the week's limit, half pay up to the limit, and a limit for the season.
class Economy {
  static int weekly = 250, season = 1700; // 0: no limit; the free pass adds about 300 more

  /// The admin raises this number to open a new season's limit.
  static int seasonId = 1;

  static double dealOff = .35;
  static int starterPrice = 90;
  static const starter = {Gear.smoke: 2, Gear.flash: 2, Gear.shield: 1, Gear.medkit: 2, Gear.drone: 1};

  static void apply(Map m) {
    int n(String k, int old) => m[k] is num ? (m[k] as num).toInt().clamp(0, 10000000) : old;
    weekly = n('weekly', weekly);
    season = n('season', season);
    seasonId = n('seasonId', seasonId);
    starterPrice = n('starterPrice', starterPrice);
    if (m['dealOff'] is num) dealOff = (m['dealOff'] as num).toDouble().clamp(0, .9);
  }

  /// How many of [n] earned coins are really paid.
  static int pay(int n, {required int thisWeek, required int thisSeason}) {
    if (n <= 0) return 0;
    var out = n;
    if (weekly > 0) {
      final half = weekly / 2, full = math.min(n.toDouble(), math.max(0.0, half - thisWeek));
      out = math.min((full + (n - full) / 2).round(), math.max(0, weekly - thisWeek));
    }
    if (season > 0) out = math.min(out, math.max(0, season - thisSeason));
    return out;
  }

  /// Weeks are counted from a Monday.
  static int week(DateTime d) => DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(2024)).inDays ~/ 7;

  /// The item on sale this week, sold in fives.
  static Gear deal(DateTime d) => Gear.values[week(d) * 3 % Gear.values.length];
  static int dealPrice(DateTime d) => deal(d).packPrice(5, sale: dealOff);
  static int get starterWorth => starter.entries.fold(0, (a, e) => a + e.key.rule.price * e.value);
}
