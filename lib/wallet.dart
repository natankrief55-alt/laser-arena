import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'remote_config.dart';

/// L-Coins and unlocked items, stored on the device.
class Wallet {
  static final ValueNotifier<int> coins = ValueNotifier(0);
  static final Set<String> _owned = {};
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
    await p.setString('spinDay', _spinDay);
    await p.setInt('spins', spinsToday);
  }

  static Future<void> addCoins(int n) async {
    if (n <= 0) return;
    coins.value += n;
    await _save();
  }

  /// Spend coins on an item. Returns false if there aren't enough.
  static Future<bool> buy(String id, int price) async {
    if (owns(id)) return true;
    if (coins.value < price) return false;
    coins.value -= price;
    _owned.add(id);
    await _save();
    return true;
  }

  static Future<void> grant(String id) async {
    _owned.add(id);
    await _save();
  }

  static bool get canSpin => _spinDay != _today || spinsToday < spinsPerDay;

  static Future<void> useSpin() async {
    if (_spinDay != _today) {
      _spinDay = _today;
      spinsToday = 0;
    }
    spinsToday++;
    await _save();
  }
}
