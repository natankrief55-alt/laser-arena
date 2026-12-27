import 'dart:async';

import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart' show PurchaseStateWrapper;
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'insights.dart';
import 'match.dart';
import 'remote_config.dart';
import 'wallet.dart';

enum ShopEnd { waiting, cancelled, failed }

/// Coin packs for real money, through Google Play and the App Store. The packs
/// in the store consoles are named coins_1, coins_2, ... in the order of the
/// admin's list; until they exist there, nothing is sold.
class Shop {
  static String idOf(int slot) => 'coins_${slot + 1}';
  static int? slotOf(String id) {
    final n = int.tryParse(id.startsWith('coins_') ? id.substring(6) : '');
    return n == null || n < 1 || n > RC.packs.length ? null : n - 1;
  }

  static final Map<String, ProductDetails> _items = {};
  static StreamSubscription? _sub;
  static final ValueNotifier<int> version = ValueNotifier(0);
  static int arrived = 0; // coins that were paid for and not yet shown
  static bool busy = false;
  static final _ends = StreamController<ShopEnd>.broadcast();
  static Stream<ShopEnd> get ends => _ends.stream;

  static bool get _phone => !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);
  static bool sells(int slot) => _items.containsKey(idOf(slot));

  /// The price in the player's own money, as the store will charge it.
  static String? price(int slot) => _items[idOf(slot)]?.price;

  static Future<void> start() async {
    if (!_phone) return;
    final kit = InAppPurchase.instance;
    try {
      _sub ??= kit.purchaseStream.listen((l) async {
        for (final p in l) {
          await _settle(p);
        }
      }, onError: (_) {});
      if (!await kit.isAvailable()) return;
      final r = await kit.queryProductDetails({for (var i = 0; i < RC.packs.length; i++) idOf(i)});
      _items
        ..clear()
        ..addAll({for (final p in r.productDetails) p.id: p});
      version.value++;
      // paid, but the game was closed before the coins came
      if (defaultTargetPlatform == TargetPlatform.android) await kit.restorePurchases();
    } catch (_) {}
  }

  static Future<bool> buy(int slot) async {
    final p = _items[idOf(slot)];
    if (p == null || busy) return false;
    busy = true;
    version.value++;
    try {
      // used up only after the coins are in, see _settle
      if (await InAppPurchase.instance.buyConsumable(purchaseParam: PurchaseParam(productDetails: p), autoConsume: false)) return true;
    } catch (_) {}
    _done(ShopEnd.failed);
    return false;
  }

  static void _done([ShopEnd? how]) {
    busy = false;
    if (how != null) _ends.add(how);
    version.value++;
  }

  static Future<void> _settle(PurchaseDetails p) async {
    switch (p.status) {
      case PurchaseStatus.pending:
        return _done(ShopEnd.waiting);
      case PurchaseStatus.canceled:
        if (p.pendingCompletePurchase) await InAppPurchase.instance.completePurchase(p);
        Insights.event('pack_cancelled');
        return _done(ShopEnd.cancelled);
      case PurchaseStatus.error:
        if (p.pendingCompletePurchase) await InAppPurchase.instance.completePurchase(p);
        Insights.event('pack_failed', {'code': p.error?.code ?? ''});
        return _done(ShopEnd.failed);
      case PurchaseStatus.purchased || PurchaseStatus.restored:
    }
    // "restored" on Android also brings the ones still waiting for payment
    if (p is GooglePlayPurchaseDetails && p.billingClientPurchase.purchaseState != PurchaseStateWrapper.purchased) return _done();
    final n = await take(p.purchaseID ?? '', p.productID);
    if (n == null) return _done(); // not one of ours: leave it alone
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        await InAppPurchase.instance.getPlatformAddition<InAppPurchaseAndroidPlatformAddition>().consumePurchase(p);
      } else if (p.pendingCompletePurchase) {
        await InAppPurchase.instance.completePurchase(p);
      }
    } catch (_) {} // comes back at the next start and is not paid twice
    if (n > 0) _record(p, n);
    _done();
  }

  /// Gives the coins of one order, once. 0: given before. Null: unknown.
  @visibleForTesting
  static Future<int?> take(String order, String product) async {
    final slot = slotOf(product);
    if (slot == null || order.isEmpty) return null;
    final p = await SharedPreferences.getInstance(), old = p.getStringList('orders') ?? [];
    if (old.contains(order)) return 0;
    final n = RC.packs[slot].coins;
    await Wallet.addCoins(n);
    await p.setStringList('orders', [...old, order]);
    arrived += n;
    return n;
  }

  /// Takes what still has to be shown.
  static int claim() {
    final n = arrived;
    arrived = 0;
    return n;
  }

  /// Kept beside the player, so a complaint can be checked against the store.
  static void _record(PurchaseDetails p, int coins) {
    final slot = slotOf(p.productID)!, item = _items[p.productID];
    Insights.event('pack_bought', {'slot': slot + 1, 'coins': coins});
    try {
      Net.db.ref('users/${Net.myId}/buys/${p.purchaseID!.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}').set({
        'pack': p.productID,
        'coins': coins,
        'price': item?.rawPrice ?? RC.packs[slot].price,
        'money': item?.currencyCode ?? '',
        'at': ServerValue.timestamp,
        'proof': p.verificationData.serverVerificationData,
      }).catchError((_) {});
    } catch (_) {}
  }
}
