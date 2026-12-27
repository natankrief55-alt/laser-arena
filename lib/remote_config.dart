import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ads.dart';
import 'combat.dart';
import 'gear.dart';
import 'i18n.dart';
import 'insights.dart';
import 'match.dart';
import 'operations.dart';
import 'progress.dart';
import 'season.dart';
import 'signature.dart';

/// Everything the admin dashboard can change without a new app version:
/// prices, rewards, ads, announcements, events, maintenance.
class RC {
  static final ValueNotifier<int> version = ValueNotifier(0); // bumps on every change

  // store
  static List<({int coins, double price, int bonus})> packs = const [
    (coins: 100, price: 1.90, bonus: 0),
    (coins: 550, price: 8.90, bonus: 0),
    (coins: 1200, price: 17.90, bonus: 10),
    (coins: 7000, price: 89.90, bonus: 25),
    (coins: 15000, price: 169.90, bonus: 40),
  ];
  static int grenadesPrice = 450;
  static int laserPrice = 200;
  static int welcomeCoins = 300;
  static int spinsPerDay = 2;
  static double saleDiscount = 0; // 0..0.9, shown in the store
  // rewards
  static int coinsPerKill = 10;
  static int coinsPerHit = 2;
  static int coinsWin = 60;
  static int coinsPlay = 15;
  // messages
  static String announcement = '';
  static bool maintenance = false;
  static String maintenanceText = '';
  static int minBuild = 0;
  static String eventTitle = 'SNIPER DUEL';
  static int eventWeapon = 3;
  static bool eventOn = true;

  static StreamSubscription? _sub;
  static bool banned = false;
  static int pendingGrant = 0;

  static T _v<T>(Map m, String k, T d) {
    final v = m[k];
    if (v == null) return d;
    if (d is int && v is num) return v.toInt() as T;
    if (d is double && v is num) return v.toDouble() as T;
    if (d is bool && v is bool) return v as T;
    if (d is String) return v.toString() as T;
    return d;
  }

  static void _apply(Map m) {
    final st = m['store'] is Map ? Map.from(m['store'] as Map) : {};
    if (st['packs'] is List || st['packs'] is Map) {
      final raw = st['packs'] is List ? st['packs'] as List : (st['packs'] as Map).values.toList();
      final list = <({int coins, double price, int bonus})>[];
      for (final e in raw) {
        if (e is Map) list.add((coins: ((e['coins'] ?? 0) as num).toInt(), price: ((e['price'] ?? 0) as num).toDouble(), bonus: ((e['bonus'] ?? 0) as num).toInt()));
      }
      if (list.isNotEmpty) packs = list;
    }
    grenadesPrice = _v(st, 'grenadesPrice', grenadesPrice);
    laserPrice = _v(st, 'laserPrice', laserPrice);
    welcomeCoins = _v(st, 'welcomeCoins', welcomeCoins);
    spinsPerDay = _v(st, 'spinsPerDay', spinsPerDay);
    saleDiscount = _v(st, 'saleDiscount', saleDiscount);
    final rw = m['rewards'] is Map ? Map.from(m['rewards'] as Map) : {};
    coinsPerKill = _v(rw, 'kill', coinsPerKill);
    coinsPerHit = _v(rw, 'hit', coinsPerHit);
    coinsWin = _v(rw, 'win', coinsWin);
    coinsPlay = _v(rw, 'play', coinsPlay);
    Progress.perKill = _v(rw, 'xpKill', Progress.perKill);
    Progress.perHit = _v(rw, 'xpHit', Progress.perHit);
    Progress.win = _v(rw, 'xpWin', Progress.win);
    Progress.play = _v(rw, 'xpPlay', Progress.play);
    if (m['combat'] is Map) Combat.apply(m['combat'] as Map);
    if (m['gear'] is Map) GearRule.apply(m['gear'] as Map);
    if (m['guns'] is Map) Signature.apply(m['guns'] as Map);
    if (m['economy'] is Map) Economy.apply(m['economy'] as Map);
    if (m['operations'] is Map) Ops.apply(m['operations'] as Map);
    if (m['seasons'] is Map) Season.apply(m['seasons'] as Map);
    if (m['ads'] is Map) Ads.apply(m['ads'] as Map);
    Ads.applyOwn(m['own']);
    final ms = m['app'] is Map ? Map.from(m['app'] as Map) : {};
    announcement = _v(ms, 'announcement', '');
    maintenance = _v(ms, 'maintenance', false);
    maintenanceText = _v(ms, 'maintenanceText', maintenanceText);
    minBuild = _v(ms, 'minBuild', 0);
    final ev = m['event'] is Map ? Map.from(m['event'] as Map) : {};
    eventOn = _v(ev, 'on', eventOn);
    eventTitle = _v(ev, 'title', eventTitle);
    eventWeapon = _v(ev, 'weapon', eventWeapon);
    version.value++;
  }

  /// A player's message about a problem, shown beside their name in the admin.
  static Future<bool> report(String text) async {
    try {
      await Net.init();
      await Net.db.ref('users/${Net.myId}/report').set({'text': text, 'at': ServerValue.timestamp, 'lang': Lang.code}).timeout(const Duration(seconds: 10));
      return true;
    } catch (_) {
      return false;
    }
  }

  /// The player asked to be forgotten. The phone is cleared only after the
  /// server is, so it can be tried again.
  static Future<bool> erase() async {
    try {
      await Net.init();
      for (final where in const ['leaderboard', 'users']) {
        await Net.db.ref('$where/${Net.myId}').remove().timeout(const Duration(seconds: 10));
      }
      await Insights.forget();
      await FirebaseAuth.instance.currentUser?.delete().timeout(const Duration(seconds: 10)).catchError((_) {});
      await (await SharedPreferences.getInstance()).clear();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Connect once at start-up: live config, player record, stats, bans, gifts.
  static Future<void> start({required String name, required int coins}) async {
    try {
      await Net.init();
      _sub ??= Net.db.ref('config').onValue.listen((e) {
        final v = e.snapshot.value;
        if (v is Map) _apply(v);
      }, onError: (_) {});
      final id = Net.myId;
      final me = Net.db.ref('users/$id');
      final snap = await me.child('created').get();
      if (!snap.exists) {
        await me.update({'created': ServerValue.timestamp});
        await Net.db.ref('stats/users').set(ServerValue.increment(1));
      }
      await me.update({'name': name, 'lastSeen': ServerValue.timestamp, 'coins': coins, 'platform': defaultTargetPlatform.name});
      // daily active users, counted once per device per day
      final p = await SharedPreferences.getInstance();
      final n = DateTime.now().toUtc();
      final day = '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
      if (p.getString('dauDay') != day) {
        await Net.db.ref('stats/dau/$day').set(ServerValue.increment(1));
        await p.setString('dauDay', day);
      }
      final b = await Net.db.ref('banned/$id').get();
      banned = b.value == true;
      final g = await Net.db.ref('grants/$id').get();
      if (g.value is num && (g.value as num) > 0) {
        pendingGrant = (g.value as num).toInt();
        await Net.db.ref('grants/$id').remove();
      }
      version.value++;
    } catch (_) {}
  }

  static Future<void> countMatch() async {
    try {
      await Net.db.ref('stats/matches').set(ServerValue.increment(1));
    } catch (_) {}
  }
}
