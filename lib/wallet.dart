import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'gear.dart';
import 'insights.dart';
import 'remote_config.dart';
import 'signature.dart';

/// L-Coins and unlocked items, stored on the device.
class Wallet {
  static final ValueNotifier<int> coins = ValueNotifier(0);
  static final Set<String> _owned = {};
  static final Map<String, int> _stock = {}, _level = {};
  static int _week = -1, _weekGot = 0, _season = 0, _seasonGot = 0; // coins given for playing
  static int spinsToday = 0;
  static String _spinDay = '';
  static int get spinsPerDay => RC.spinsPerDay;
  static int get startCoins => RC.welcomeCoins; // welcome gift

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    if (!p.containsKey('coins')) await p.setInt('coins', startCoins);
    coins.value = p.getInt('coins') ?? 0;
    _owned
      ..clear()
      ..addAll(p.getStringList('owned') ?? const [])
      ..add('laser0');
    _spinDay = p.getString('spinDay') ?? '';
    Map<String, int> ints(String k) {
      try {
        return {for (final e in (jsonDecode(p.getString(k) ?? '{}') as Map).entries) '${e.key}': (e.value as num).toInt()};
      } catch (_) {
        return {};
      }
    }

    _stock
      ..clear()
      ..addAll(ints('stock'));
    _level
      ..clear()
      ..addAll(ints('levels'));
    final e = ints('earned');
    _week = e['week'] ?? -1;
    _weekGot = e['weekGot'] ?? 0;
    _season = e['season'] ?? 0;
    _seasonGot = e['seasonGot'] ?? 0;
    spinsToday = _spinDay == _today ? (p.getInt('spins') ?? 0) : 0;
  }

  static String get _today {
    final n = DateTime.now();
    return '${n.year}-${n.month}-${n.day}';
  }

  static bool owns(String id) => _owned.contains(id);

  static Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setInt('coins', coins.value);
    await p.setStringList('owned', _owned.toList());
    await p.setString('stock', jsonEncode(_stock));
    await p.setString('levels', jsonEncode(_level));
    await p.setString('earned', jsonEncode({'week': _week, 'weekGot': _weekGot, 'season': _season, 'seasonGot': _seasonGot}));
    await p.setString('spinDay', _spinDay);
    await p.setInt('spins', spinsToday);
  }

  static Future<void> addCoins(int n) async {
    if (n <= 0) return;
    coins.value += n;
    await _save();
  }

  static void _turnWeek() {
    final w = Economy.week(DateTime.now());
    if (w != _week) {
      _week = w;
      _weekGot = 0;
    }
    if (Economy.seasonId != _season) {
      _season = Economy.seasonId;
      _seasonGot = 0;
    }
  }

  /// Coins earned by playing this week, under the weekly limit.
  static int get weekGot {
    _turnWeek();
    return _weekGot;
  }

  /// Coins for playing: scarce on purpose. Returns how many were paid.
  static int earn(int n) {
    _turnWeek();
    final got = Economy.pay(n, thisWeek: _weekGot, thisSeason: _seasonGot);
    if (got <= 0) return 0;
    _weekGot += got;
    _seasonGot += got;
    addCoins(got);
    return got;
  }

  /// A prize that is always paid in full, but still counts toward the week.
  static Future<void> gift(int n) async {
    _turnWeek();
    _weekGot += n;
    _seasonGot += n;
    await addCoins(n);
  }

  /// How much of [n] fits under this week's and this season's free limits.
  static int room(int n) {
    _turnWeek();
    if (Economy.weekly > 0) n = math.min(n, Economy.weekly - _weekGot);
    if (Economy.season > 0) n = math.min(n, Economy.season - _seasonGot);
    return math.max(0, n);
  }

  /// Things of worth [n] that were given for free: they come off what this
  /// season still pays in coins, so the two together stay under its limit.
  static void countWorth(int n) {
    _turnWeek();
    _seasonGot += n;
    _save();
  }

  // ---- tactical items

  static int stock(Gear g) => _stock[g.name] ?? 0;

  static Future<bool> buyGear(Map<Gear, int> what, int price, {String? once}) async {
    if (coins.value < price || (once != null && owns(once))) return false;
    coins.value -= price;
    what.forEach((g, n) => _stock[g.name] = stock(g) + n);
    if (price > 0) Insights.event('coins_spent', {'item': once ?? what.keys.first.name, 'coins': price});
    if (once != null) _owned.add(once);
    await _save();
    return true;
  }

  static bool take(Gear g) {
    if (stock(g) <= 0) return false;
    _stock[g.name] = stock(g) - 1;
    _save();
    return true;
  }

  // ---- rare guns

  static int level(Signature s) => owns(s.id) ? (_level[s.id] ?? 1).clamp(1, Signature.maxLevel) : 0;
  static int? upgradePrice(Signature s) => level(s) == 0 || level(s) >= Signature.maxLevel ? null : Signature.upgrades[level(s) - 1];

  static Future<bool> upgrade(Signature s) async {
    final p = upgradePrice(s);
    if (p == null || coins.value < p) return false;
    coins.value -= p;
    _level[s.id] = level(s) + 1;
    Insights.event('coins_spent', {'item': 'up_${s.id}', 'coins': p});
    await _save();
    return true;
  }

  /// A free upgrade from the season pass; it waits for the gun if it is not
  /// there yet, and turns into coins when nothing is left to upgrade.
  static Future<void> raise(Signature s) async {
    final l = (_level[s.id] ?? 1);
    if (l >= Signature.maxLevel) return addCoins(100);
    _level[s.id] = l + 1;
    await _save();
  }

  static Future<bool> spend(int price) async {
    if (coins.value < price) return false;
    coins.value -= price;
    await _save();
    return true;
  }

  /// Spend coins on an item. Returns false if there aren't enough.
  static Future<bool> buy(String id, int price) async {
    if (owns(id)) return true;
    if (coins.value < price) return false;
    coins.value -= price;
    _owned.add(id);
    Insights.event('coins_spent', {'item': id, 'coins': price});
    await _save();
    return true;
  }

  static Future<void> grant(String id) async {
    _owned.add(id);
    await _save();
  }

  static bool get canSpin => _spinDay != _today || spinsToday < spinsPerDay;

  /// One more turn of the wheel today, for an ad.
  static Future<void> addSpin() async {
    if (canSpin) return;
    spinsToday = spinsPerDay - 1;
    await _save();
  }

  static Future<void> useSpin() async {
    if (_spinDay != _today) {
      _spinDay = _today;
      spinsToday = 0;
    }
    spinsToday++;
    await _save();
  }
}
