import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laser_arena/insights.dart';
import 'package:laser_arena/remote_config.dart';
import 'package:laser_arena/shop.dart';
import 'package:laser_arena/wallet.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'coins': 10});
    await Wallet.load();
    Shop.claim();
  });

  test('the names in the store follow the order of the packs', () {
    expect(Shop.idOf(0), 'coins_1');
    for (var i = 0; i < RC.packs.length; i++) {
      expect(Shop.slotOf(Shop.idOf(i)), i);
    }
    for (final bad in ['', 'coins_0', 'coins_99', 'coins_x', 'gems_1']) {
      expect(Shop.slotOf(bad), isNull, reason: bad);
    }
  });

  test('one order pays once, also after the game was closed', () async {
    final n = RC.packs[1].coins, week = Wallet.weekGot;
    expect(await Shop.take('GPA.1-2', 'coins_2'), n);
    expect(Wallet.coins.value, 10 + n);
    await Wallet.load();
    expect(await Shop.take('GPA.1-2', 'coins_2'), 0);
    expect(Wallet.coins.value, 10 + n);
    expect(await Shop.take('GPA.1-3', 'coins_2'), n);
    expect((Shop.claim(), Shop.claim()), (2 * n, 0));
    expect(Wallet.weekGot, week, reason: 'bought coins are not part of the free limit');
  });

  test('an order that is not ours, or has no number, gives nothing', () async {
    expect(await Shop.take('GPA.1', 'other'), isNull);
    expect(await Shop.take('', 'coins_1'), isNull);
    expect((Wallet.coins.value, Shop.arrived), (10, 0));
  });

  test('without a store on the phone nothing is sold and nothing breaks', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    await Shop.start();
    expect((Shop.sells(0), await Shop.buy(0), Shop.price(0), Shop.busy), (false, false, null, false));
    debugDefaultTargetPlatformOverride = null;
  });

  test('spending is counted, and consent comes first where the law asks', () async {
    final seen = <String>[];
    Insights.spy = (n, w) => seen.add('$n ${w['item']} ${w['coins']}');
    await Wallet.addCoins(1000);
    await Wallet.buy('laser1', 200);
    await Wallet.buy('laser1', 200); // already there
    Insights.spy = null;
    expect(seen, ['coins_spent laser1 200']);
    expect([for (final c in ['IL', 'US', 'DE', 'GB', '']) Insights.allowedAtFirst(c)], [true, true, false, false, false]);
  });
}
