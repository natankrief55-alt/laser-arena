import 'package:flutter_test/flutter_test.dart';
import 'package:laser_arena/combat.dart';
import 'package:laser_arena/gear.dart';
import 'package:laser_arena/signature.dart';
import 'package:laser_arena/tactics.dart';
import 'package:laser_arena/wallet.dart';
import 'package:laser_arena/weapons.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('free coins: full pay, then half, then nothing until next week', () {
    expect(Economy.pay(100, thisWeek: 0, thisSeason: 0), 100);
    expect(Economy.pay(100, thisWeek: 125, thisSeason: 0), 50);
    expect(Economy.pay(100, thisWeek: 100, thisSeason: 0), 25 + 38);
    expect(Economy.pay(100, thisWeek: 240, thisSeason: 0), 10);
    expect(Economy.pay(100, thisWeek: 250, thisSeason: 0), 0);
    expect(Economy.pay(100, thisWeek: 900, thisSeason: 0), 0);
    expect(Economy.pay(100, thisWeek: 0, thisSeason: Economy.season - 10), 10);
    expect(Economy.pay(-5, thisWeek: 0, thisSeason: 0), 0);
  });

  test('however much one plays, a week never pays more than its limit', () {
    var week = 0;
    for (var i = 0; i < 200; i++) {
      week += Economy.pay(37, thisWeek: week, thisSeason: 0);
    }
    expect(week, lessThanOrEqualTo(Economy.weekly));
    expect(week, greaterThan(Economy.weekly - 5));
  });

  test('bigger packs are cheaper each, the deal cheaper still', () {
    for (final g in Gear.values) {
      final one = g.packPrice(1), five = g.packPrice(5) / 5, ten = g.packPrice(10) / 10;
      expect(one > five && five > ten, isTrue, reason: g.name);
    }
    final seen = <Gear>{};
    for (var i = 0; i < 8; i++) {
      final d = DateTime(2027, 1, 4 + i * 7);
      seen.add(Economy.deal(d));
      expect(Economy.dealPrice(d), lessThan(Economy.deal(d).packPrice(5)));
      expect(Economy.deal(d), Economy.deal(d.add(const Duration(days: 6))), reason: 'the same all week');
    }
    expect(seen, hasLength(8));
    expect(Economy.starterPrice, lessThan(Economy.starterWorth));
  });

  test('a rare gun has an edge, yet never kills with one magazine', () {
    for (final s in Signature.all) {
      final base = weapons[s.weaponIndex];
      var last = base;
      for (var l = 1; l <= Signature.maxLevel; l++) {
        final w = s.at(l);
        expect(w.reloadMs, lessThan(last.reloadMs));
        expect(w.hipSpread, lessThan(last.hipSpread));
        expect(w.mag, greaterThanOrEqualTo(last.mag));
        expect(Combat.damage(w, HitZone.head), Combat.damage(base, HitZone.head), reason: 'the same bullet');
        expect(Combat.damage(w, HitZone.head) * w.pellets * w.mag, lessThan(Combat.hp), reason: '${s.id} $l');
        expect(w.reloadMs, greaterThan(base.reloadMs * .8));
        last = w;
      }
      expect(s.at(1).id, base.id);
      expect(Signature.byCode(s.at(3).code), s);
    }
  });

  test('buying, using, upgrading, and it is all still there after a restart', () async {
    SharedPreferences.setMockInitialValues({'coins': 3000});
    await Wallet.load();
    expect(await Wallet.buyGear({Gear.smoke: 5}, 135), isTrue);
    expect(await Wallet.buyGear(Economy.starter, 90, once: 'starter'), isTrue);
    expect(await Wallet.buyGear(Economy.starter, 90, once: 'starter'), isFalse, reason: 'one time only');
    expect(await Wallet.buyGear({Gear.emp: 1}, 99999), isFalse);
    expect((Wallet.stock(Gear.smoke), Wallet.coins.value), (7, 2775));
    expect(Wallet.take(Gear.smoke), isTrue);
    expect(Wallet.take(Gear.emp), isFalse);
    final p = Signature.byId('phoenix')!;
    expect(await Wallet.upgrade(p), isFalse, reason: 'not owned');
    expect(await Wallet.buy(p.id, p.price), isTrue);
    expect(await Wallet.upgrade(p), isTrue);
    final paid = Wallet.earn(100);
    await Future<void>.delayed(Duration.zero);
    await Wallet.load();
    expect((Wallet.stock(Gear.smoke), Wallet.level(p), Wallet.weekGot, paid), (6, 2, 100, 100));
    expect(Wallet.coins.value, 2775 - p.price - 150 + 100);
  });

  test('effects last as long as they should and stop with the life', () {
    final t = Tactics();
    t.smoke.start(7);
    t.tick(1);
    expect(t.smoke.level(), 1);
    t.smoke.start(7);
    t.tick(5.5);
    expect(t.smoke.on, isTrue, reason: 'a second one makes it last');
    t.tick(1.6);
    expect(t.smoke.on, isFalse);
    t.drone.start(14);
    var shots = 0;
    for (var i = 0; i < 14 * 60 + 5; i++) {
      t.tick(1 / 60);
      if (t.droneFires(1 / 60)) shots++;
    }
    expect(shots, inInclusiveRange(8, 10));
    t.used = 4;
    expect(t.canUse, isFalse);
    t.emp.start(5);
    t.newLife();
    expect((t.canUse, t.emp.on), (true, false));
  });

  test('the dashboard sets prices, nonsense is held back', () {
    GearRule.apply({'smoke': {'price': 55, 'secs': 9}, 'emp': {'secs': 500}, 'flash': 'x', 'perLife': 2});
    expect((Gear.smoke.rule.price, Gear.smoke.rule.secs, Gear.emp.rule.secs, GearRule.perLife), (55, 9, 30, 2));
    GearRule.apply({'smoke': {'price': 30, 'secs': 7}, 'emp': {'secs': 5}, 'perLife': 4});
    Signature.apply({'void': 900, 'up2': 10});
    expect((Signature.byId('void')!.price, Signature.upgrades.first), (900, 10));
    Signature.apply({'void': 1400, 'up2': 150});
  });
}
