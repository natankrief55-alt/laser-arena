import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laser_arena/gear.dart';
import 'package:laser_arena/i18n.dart';
import 'package:laser_arena/reveal.dart';
import 'package:laser_arena/season.dart';
import 'package:laser_arena/season_screen.dart';
import 'package:laser_arena/settings.dart';
import 'package:laser_arena/signature.dart';
import 'package:laser_arena/tactics.dart';
import 'package:laser_arena/ui.dart';
import 'package:laser_arena/victory.dart';
import 'package:laser_arena/wallet.dart';
import 'package:shared_preferences/shared_preferences.dart';

final monday = DateTime(2026, 12, 21);

Future<void> fresh({int coins = 5000, String? season}) async {
  SharedPreferences.setMockInitialValues({'coins': coins, if (season != null) 'season': season});
  Season.id = 1;
  Season.on = true;
  await Settings.load();
  await Wallet.load();
  await Season.load(monday);
}

void main() {
  setUp(fresh);

  test('levels', () {
    expect((Season.levelAt(0), Season.levelAt(Season.need(1) - 1), Season.levelAt(Season.need(1))), (1, 1, 2));
    for (var l = 1; l < Season.levels; l++) {
      expect(Season.startOf(l + 1) - Season.startOf(l), Season.need(l));
    }
    expect(Season.levelAt(1 << 40), 50);
    expect(Season.progressAt(1 << 40), 1);
  });

  test('the reward rows are whole and the free one stays small', () {
    expect(Season.premium.length, 50);
    expect(Season.free.length, Season.defaultFree.split(';').length);
    final coins = Season.free.values.where((p) => p.kind == PrizeKind.coins).fold(0, (a, p) => a + p.n);
    final rest = Season.free.values.where((p) => p.kind == PrizeKind.gear).fold(0, (a, p) => a + p.worth);
    // coins count in the season's limit, items come on top; ₪17.90 buys 1200
    expect(coins, lessThanOrEqualTo(250));
    expect((Economy.season + rest) * 17.9 / 1200, lessThan(32));
    expect(Season.premiumWorth, greaterThan(Season.price * 3));
    // the gun comes before its upgrades, which end at the top level
    final gun = Season.premium.entries.firstWhere((e) => e.value.kind == PrizeKind.gun).key;
    final ups = [for (final e in Season.premium.entries) if (e.value.kind == PrizeKind.up) e.key];
    expect(ups.every((l) => l > gun), isTrue);
    expect(ups.length, Signature.maxLevel - 1);
  });

  test('a reward is given once and only when it is due', () async {
    expect(Season.canTake(1, premium: false), isTrue);
    expect(Season.canTake(1, premium: true), isFalse);
    final two = await Future.wait([Season.take(1, premium: false), Season.take(1, premium: false)]);
    expect(two.whereType<Prize>().length, 1);
    expect(Wallet.stock(Gear.smoke), 1);
    expect(await Season.take(3, premium: false), isNull);
    await Season.load(monday);
    expect(await Season.take(1, premium: false), isNull);
  });

  test('premium opens everything already reached', () async {
    Season.xp = Season.startOf(50);
    await Season.takeAll();
    expect(Wallet.owns('venom'), isFalse);
    final before = Wallet.coins.value;
    expect(await Season.buy(), isTrue);
    expect(Wallet.coins.value, before - Season.price);
    expect(await Season.buy(), isFalse);
    expect((await Season.takeAll()).length, 50);
    final venom = Signature.byId('venom')!;
    expect((Wallet.level(venom), venom.forSale), (5, false));
    expect(Wallet.owns('laser5') && Wallet.owns('frame_gold') && Wallet.owns('win_venom'), isTrue);
    expect(Season.waiting, isEmpty);
  });

  test('without enough coins nothing opens', () async {
    await fresh(coins: 10);
    expect(await Season.buy(), isFalse);
    expect((Season.paid, Wallet.coins.value), (false, 10));
  });

  test('points: daily login once, training and the day are limited, missions pay once', () async {
    expect(Season.xp, Season.loginXp);
    await Season.load(monday);
    expect(Season.xp, Season.loginXp);
    var sum = 0;
    for (var i = 0; i < 10; i++) {
      sum += Season.played(const {}, 250, solo: true, now: monday);
    }
    expect(sum, Season.soloCap);
    for (final m in Season.daily) {
      expect(Season.played({m.kind: m.goal}, 0, now: monday), greaterThanOrEqualTo(m.xp));
      expect(Season.done(m, weekly: false), isTrue);
    }
    for (final m in Season.daily) {
      expect(Season.played({m.kind: m.kind == 'wave' ? 1 : 0}, 0, now: monday), 0);
    }
    for (var i = 0; i < 9; i++) {
      Season.played(const {}, 1500, now: monday);
    }
    expect(Season.played(const {}, 1500, now: monday), 0);
    expect(Season.played(const {}, 100, now: monday.add(const Duration(days: 1))), 100);
    expect(Season.daily.any((m) => Season.done(m, weekly: false)), isFalse);
  });

  test('every mission has its text', () {
    for (var d = 0; d < 12; d++) {
      Season.played(const {}, 0, now: monday.add(Duration(days: d * 7 + d)));
      for (final m in [...Season.daily, ...Season.weekly]) {
        expect(m.title, isNot(startsWith('m_')));
      }
    }
  });

  test('missions change, and most can be done alone', () {
    const alone = {'solo', 'head', 'wave', 'gear', 'ops'};
    final seen = <String>{};
    for (var d = 0; d < 12; d++) {
      Season.played(const {}, 0, now: monday.add(Duration(days: d)));
      for (final list in [Season.daily, Season.weekly]) {
        expect(list.map((m) => m.kind).toSet().length, 3);
        expect(list.where((m) => alone.contains(m.kind)).length, 2);
      }
      seen.add(Season.daily.map((m) => m.kind).join());
    }
    expect(seen.length, greaterThan(6));
  });

  test('a new season hands over what was earned and starts clean', () async {
    Season.xp = Season.startOf(10);
    await Season.buy();
    await Season.apply({'active': 2, 'on': true, 's2': {'name': 'ICE', 'price': 990, 'free': {'l1': 'coins:7'}, 'premium': {'l1': 'gear:emp:4', 'l2': 'nonsense'}}});
    expect(Wallet.owns('frame_acid'), isTrue);
    expect((Season.id, Season.name, Season.price, Season.xp, Season.paid), (2, 'ICE', 990, 0, false));
    expect((Season.free.length, Season.premium.length, Season.premium[1]!.n), (1, 1, 4));
    // started again without a network: still the second season
    Season.id = 1;
    Season.xp = 77;
    await Season.apply({'active': 2});
    await Season.load(monday);
    expect(Season.id, 2);
    await Season.apply({'active': 1, 's1': {'name': 'VENOM', 'price': 1200, 'free': _map(Season.defaultFree), 'premium': _map(Season.defaultPremium)}});
    expect(Season.premium.length, 50);
  });

  test('a season that is off gives no points and sells nothing', () async {
    Season.on = false;
    final x = Season.xp;
    expect(Season.played({'solo': 99}, 300, now: monday), 0);
    expect((Season.xp, await Season.buy()), (x, false));
  });

  testWidgets('the season fits a small phone in every language', (t) async {
    addTearDown(t.view.reset);
    Season.xp = Season.startOf(16);
    for (final s in const [Size(1600, 720), Size(2340, 1080)]) {
      t.view.physicalSize = s;
      t.view.devicePixelRatio = s.width / 800;
      for (var l = 0; l < Lang.codes.length; l++) {
        Lang.index.value = l;
        for (final m in const [false, true]) {
          await t.pumpWidget(MaterialApp(home: SeasonScreen(key: UniqueKey(), missions: m)));
          await t.pump();
          expect(t.takeException(), isNull, reason: '${Lang.code} $m $s');
        }
        await t.pumpWidget(MaterialApp(home: SeasonScreen(key: UniqueKey())));
        await t.tap(find.text(tr('get_premium')));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull, reason: '${Lang.code} buy $s');
        await t.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: SizedBox(width: 230, child: SeasonBanner(onTap: () {}))))));
        expect(t.takeException(), isNull, reason: '${Lang.code} banner');
      }
    }
    Lang.index.value = 1;
  });

  testWidgets('one touch takes a reward', (t) async {
    t.view.physicalSize = const Size(2340, 1080);
    t.view.devicePixelRatio = 2.8;
    addTearDown(t.view.reset);
    Lang.index.value = 1;
    await t.pumpWidget(const MaterialApp(home: SeasonScreen()));
    await t.tap(find.text('TAKE'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byType(RevealScreen), findsOneWidget);
    expect(Wallet.stock(Gear.smoke), 1);
    await t.pump(const Duration(seconds: 2));
    await t.tap(find.text('COLLECT'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byType(RevealScreen), findsNothing);
  });

  testWidgets('pictures', skip: !Platform.environment.containsKey('RECOIL_SHOTS'), (t) async {
    t.view.physicalSize = const Size(2340, 1080);
    t.view.devicePixelRatio = 2.8;
    addTearDown(t.view.reset);
    final font = FontLoader('MaterialIcons');
    final f = File('C:/Users/user/develop/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    await t.runAsync(() async {
      if (f.existsSync()) {
        font.addFont(f.readAsBytes().then((b) => ByteData.view(b.buffer)));
        await font.load();
      }
      for (final (family, files) in [('Rubik', ['Rubik-400', 'Rubik-700', 'Rubik-900']), ('Teko', ['Teko-500', 'Teko-700'])]) {
        final l = FontLoader(family);
        for (final x in files) {
          l.addFont(rootBundle.load('assets/fonts/$x.ttf'));
        }
        await l.load();
      }
    });
    Lang.index.value = 0;
    Future<void> snap(String name, Widget w, {Future<void> Function()? then, Duration wait = Duration.zero}) async {
      final key = GlobalKey();
      await t.pumpWidget(RepaintBoundary(key: key, child: MaterialApp(debugShowCheckedModeBanner: false, home: w)));
      if (then != null) await then();
      await t.runAsync(() async {
        for (final e in find.byType(Image).evaluate()) {
          await precacheImage((e.widget as Image).image, e);
        }
        for (final e in find.byType(DecoratedBox).evaluate()) {
          final d = (e.widget as DecoratedBox).decoration;
          if (d is BoxDecoration && d.image != null) await precacheImage(d.image!.image, e);
        }
        if (wait > Duration.zero) await Future.delayed(wait);
      });
      await t.pump(const Duration(milliseconds: 900));
      await t.runAsync(() async {
        final im = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 1.6);
        File('${Platform.environment['RECOIL_SHOTS']}/season_$name.png').writeAsBytesSync((await im.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
      });
    }

    Season.xp = Season.startOf(6) + 200;
    await snap('track', const SeasonScreen());
    await snap('buy', SeasonScreen(key: UniqueKey()), then: () async {
      await t.tap(find.text(tr('get_premium')));
      await t.pumpAndSettle();
    });
    await Season.buy();
    await Season.takeAll();
    Season.xp = Season.startOf(16);
    Season.played(const {'solo': 31, 'head': 5, 'gear': 1}, 0, now: monday);
    await snap('paid', SeasonScreen(key: UniqueKey()));
    await snap('missions', SeasonScreen(key: UniqueKey(), missions: true));
    await snap('kill', Scaffold(body: Stack(fit: StackFit.expand, children: [
      Image.asset('assets/menu/solo.webp', fit: BoxFit.cover),
      CustomPaint(painter: _Kills()),
    ])));
    await snap('victory', VictoryScreen(
      won: true, headline: '', win: 'venom', xpWon: 420, xp: 5200, coins: 85, seasonWon: 420, asked: false, want: 0, all: 3, onRematch: () {}, onRoom: () {},
      players: const [
        VictoryRow(name: 'Natan', me: true, onPodium: true, score: 5, kills: 5, hits: 31, deaths: 2, accuracy: 44, frame: 'gold'),
        VictoryRow(name: 'Dana', me: false, onPodium: true, score: 3, kills: 3, hits: 22, deaths: 4, accuracy: 31, frame: 'acid'),
        VictoryRow(name: 'Amir', me: false, onPodium: true, score: 2, kills: 2, hits: 15, deaths: 4, accuracy: 27),
      ],
    ), wait: const Duration(seconds: 2));
    await t.pumpWidget(const SizedBox());
  });
}

Map<String, String> _map(String s) => {for (final e in s.split(';')) 'l${e.split(' ').first}': e.split(' ').last};

class _Kills extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    for (final (i, x) in const [.12, .4, .7].indexed) {
      KillFxPainter.one(canvas, BeamStyle.acid, Offset(size.width * .2 + size.width * .3 * i, size.height * .5), 62, x, 5);
    }
  }

  @override
  bool shouldRepaint(_) => false;
}
