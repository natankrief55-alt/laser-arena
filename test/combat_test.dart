import 'package:flutter_test/flutter_test.dart';
import 'package:laser_arena/combat.dart';
import 'package:laser_arena/weapons.dart';

void main() {
  test('no gun drops a full player with one magazine, not even all heads', () {
    for (final w in weapons) {
      final mag = Combat.damage(w, HitZone.head) * w.pellets * w.mag;
      expect(mag, lessThan(Combat.hp), reason: w.id);
      expect(mag, greaterThan(Combat.hp * .8), reason: '${w.id} still hurts');
    }
  });

  test('face to face, a whole magazine through the damage limit leaves both standing', () {
    for (final w in weapons) {
      final book = HitBook();
      var hp = Combat.hp.toDouble();
      for (var i = 0; i < w.mag; i++) {
        hp -= book.allow('x', Combat.damage(w, HitZone.head, near: 1) * w.pellets, Combat.hp, i * w.fireMs);
      }
      expect(hp, greaterThan(Combat.hp * .2), reason: w.id);
    }
  });

  test('two or three magazines on the body do it', () {
    for (final w in weapons) {
      final mags = Combat.hp / (Combat.damage(w, HitZone.body) * w.pellets * w.mag);
      expect(mags, inInclusiveRange(1.0, 2.5), reason: w.id);
    }
  });

  test('head > body > arms > legs, and a close head is worth less', () {
    for (final w in weapons) {
      final d = [for (final z in HitZone.values) Combat.damage(w, z)];
      expect(d[0] > d[1] && d[1] > d[2] && d[2] > d[3], isTrue);
      expect(Combat.damage(w, HitZone.head, near: 1), lessThan(d[0]));
      expect(Combat.damage(w, HitZone.legs, near: 1), d[3]);
    }
  });

  test('distance from the size of the shoulders, whatever the zoom', () {
    double at(double metres, [double zoom = 1]) => Combat.nearness(.533 / metres * zoom, zoom);
    expect(at(1.2), 1);
    expect(at(6), 0);
    expect(at(2.2), inExclusiveRange(0, 1));
    expect(at(2.2, 4), closeTo(at(2.2), 1e-9));
  });

  test('damage per second is limited for each enemy separately', () {
    final b = HitBook(), cap = Combat.hp * Combat.perSecond;
    expect(b.allow('a', 9999, Combat.hp, 0), closeTo(cap, 1e-9));
    expect(b.allow('a', 50, Combat.hp, 500), 0);
    expect(b.allow('b', 50, Combat.hp, 500), 50);
    expect(b.allow('a', 50, Combat.hp, 1001), 50);
  });

  test('"first to N hits" cannot be won with one magazine either', () {
    final w = weapons.first, b = HitBook();
    final n = [for (var i = 0; i < w.mag; i++) b.count('a', i * w.fireMs)].where((x) => x).length;
    expect(n, inInclusiveRange(2, 5));
  });

  test('hits are gathered and sent once', () {
    final b = HitBook();
    b.add('a', 10, HitZone.legs, 0);
    b.add('a', 15, HitZone.head, 100);
    expect(b.due(150), isEmpty);
    final d = b.due(260)['a']!;
    expect((d.damage, d.hits, d.zone), (25, 2, HitZone.head));
    expect(b.due(999), isEmpty);
  });

  test('the dashboard changes the rules, nonsense is held back', () {
    Combat.apply({'hp': 800, 'legs': .7, 'magPower': 'x', 'perSecond': -4});
    expect((Combat.hp, Combat.legs, Combat.magPower, Combat.perSecond), (800, .7, .9, .05));
    Combat.apply({'hp': 500, 'legs': .5, 'perSecond': .35});
  });
}
