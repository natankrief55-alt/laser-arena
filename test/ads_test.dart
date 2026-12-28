import 'dart:io' as io;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laser_arena/ad_view.dart';
import 'package:laser_arena/ads.dart';
import 'package:laser_arena/gear.dart';
import 'package:laser_arena/home_screen.dart';
import 'package:laser_arena/i18n.dart';
import 'package:laser_arena/op_run.dart';
import 'package:laser_arena/op_view.dart';
import 'package:laser_arena/operations.dart';
import 'package:laser_arena/operations_screen.dart';
import 'package:laser_arena/season.dart';
import 'package:laser_arena/season_screen.dart';
import 'package:laser_arena/settings.dart';
import 'package:laser_arena/store_screen.dart';
import 'package:laser_arena/victory.dart';
import 'package:laser_arena/wallet.dart';
import 'package:shared_preferences/shared_preferences.dart';

final shots = io.Platform.environment['RECOIL_SHOTS'] ?? '';
var now = DateTime(2026, 12, 21, 12);
var plays = true; // the pretend ad is watched to the end
var shown = 0;

const all = {
  'enabled': true, 'perDay': 15, 'interstitialEvery': 3, 'gapMinutes': 3, 'chestHours': 4,
  'spots': {
    'revive': {'on': true, 'daily': 5, 'reward': 50}, 'aid': {'on': true, 'daily': 3, 'reward': 20}, 'twice': {'on': true, 'daily': 5, 'reward': 60}, //
    'spin': {'on': true, 'daily': 2}, 'chest': {'on': true, 'daily': 3}, 'smoke': {'on': true, 'daily': 1}, 'shield': {'on': true, 'daily': 3}, 'boost': {'on': true, 'daily': 3, 'reward': 150},
  },
};

Widget app(Widget home) => RepaintBoundary(
    key: const ValueKey('shot'),
    child: MaterialApp(debugShowCheckedModeBanner: false, theme: ThemeData(brightness: Brightness.dark, fontFamily: 'Rubik'), builder: (_, c) => Directionality(textDirection: Lang.direction, child: c!), home: home));

Future<void> shot(WidgetTester t, String name) async {
  if (shots.isEmpty) return;
  for (final e in find.byType(Image).evaluate()) {
    await t.runAsync(() => precacheImage((e.widget as Image).image, e));
  }
  await t.pump(const Duration(milliseconds: 60));
  final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
  await t.runAsync(() async {
    final img = await b.toImage(pixelRatio: 2);
    io.File('$shots/$name.png').writeAsBytesSync((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
  });
}

void phone(WidgetTester t, [Size s = const Size(2340, 1080), double dpr = 2.8]) {
  t.view.physicalSize = s;
  t.view.devicePixelRatio = dpr;
  addTearDown(t.view.reset);
}

Future<void> run(WidgetTester t, int ms) async {
  for (var i = 0; i < ms; i += 50) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

Widget victory() => VictoryScreen(
      won: true, headline: '', xpWon: 200, xp: 900, coins: 18, seasonWon: 210, asked: false, want: 1, all: 3, onRematch: () {}, onRoom: () {}, onStartNow: () {},
      players: [for (var i = 0; i < 6; i++) VictoryRow(name: 'Player $i', me: i == 0, onPodium: true, score: 9 - i, kills: 9 - i, hits: 40, deaths: 2, accuracy: 40)]);

void main() {
  setUpAll(() async {
    for (final (family, files) in [('Rubik', ['Rubik-400', 'Rubik-700', 'Rubik-900']), ('Teko', ['Teko-500', 'Teko-700'])]) {
      final l = FontLoader(family);
      for (final f in files) {
        l.addFont(rootBundle.load('assets/fonts/$f.ttf'));
      }
      await l.load();
    }
    final l = FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await l.load();
  });
  setUp(() async {
    Lang.index.value = 0;
    now = DateTime(2026, 12, 21, 12);
    plays = true;
    shown = 0;
    Ads.clock = () => now;
    Ads.fake = () async {
      shown++;
      return plays;
    };
    final d = DateTime.now();
    SharedPreferences.setMockInitialValues({'name': 'Test', 'coins': 100, 'giftShown': '${d.year}-${d.month}-${d.day}'});
    Season.on = true;
    await Settings.load();
    await Wallet.load();
    await Ops.load();
    await Season.load(DateTime(2026, 12, 21));
    await Ads.load();
    Ads.apply(all);
  });

  test('each place has its own limit, the day has one for all, and midnight clears them', () async {
    for (var i = 0; i < 4; i++) {
      await Ads.watch(AdSpot.boost);
    }
    expect((shown, Ads.can(AdSpot.boost), Ads.can(AdSpot.spin)), (3, false, true));
    await Ads.load(); // kept when the app is closed
    expect(Ads.can(AdSpot.boost), isFalse);
    for (var i = 0; i < 30; i++) {
      for (final s in AdSpot.values) {
        await Ads.watch(s);
      }
    }
    expect(shown, 15);
    expect(AdSpot.values.any(Ads.can), isFalse);
    now = now.add(const Duration(days: 1));
    expect(AdSpot.values.every(Ads.can), isTrue);
  });

  test('an ad that was closed early gives nothing and costs nothing', () async {
    plays = false;
    expect(await Ads.watch(AdSpot.smoke), isFalse);
    expect(Ads.can(AdSpot.smoke), isTrue);
  });

  test('switched off in the admin: no offers at all', () {
    Ads.apply({'enabled': false});
    expect(AdSpot.values.any(Ads.offers), isFalse);
    Ads.apply({'enabled': true, 'spots': {'spin': {'on': false}}});
    expect((Ads.offers(AdSpot.spin), Ads.offers(AdSpot.aid)), (false, true));
  });

  test('broken ad ids are ignored, real ones end the test ads', () {
    Ads.apply({'android': {'rewarded': 'hello'}});
    expect(Ads.testing, isTrue);
    Ads.apply({'android': {'rewarded': 'ca-app-pub-123/456'}});
    expect(Ads.testing, isFalse);
    Ads.apply({'android': {'rewarded': ''}});
    expect(Ads.testing, isTrue);
  });

  test('between games: not for newcomers, not for premium, not soon after another', () async {
    for (var i = 0; i < 3; i++) {
      Ads.gameOver();
      await Ads.between();
    }
    expect(shown, 0, reason: 'the first three games are quiet');
    Ads.gameOver();
    await Ads.between();
    expect(shown, 1);
    for (var i = 0; i < 3; i++) {
      Ads.gameOver();
    }
    await Ads.between();
    expect(shown, 1, reason: 'too soon');
    now = now.add(const Duration(minutes: 4));
    await Ads.between();
    expect(shown, 2);
    Season.paid = true;
    for (var i = 0; i < 5; i++) {
      Ads.gameOver();
    }
    now = now.add(const Duration(minutes: 9));
    await Ads.between();
    expect(shown, 2);
    Season.paid = false;
  });

  test('the crate opens every four hours, also when the clock was moved', () async {
    expect(Ads.chestReady, isTrue);
    await Ads.openChest(math.Random(1));
    expect(Ads.chestReady, isFalse);
    now = now.add(const Duration(hours: 4));
    expect(Ads.chestReady, isTrue);
    await Ads.openChest(math.Random(1));
    now = now.subtract(const Duration(days: 9));
    expect(Ads.chestIn, const Duration(hours: 4));
  });

  test('a whole season of crates stays under the free limit', () async {
    final rng = math.Random(5);
    var points = 0;
    for (var i = 0; i < 400; i++) {
      now = now.add(const Duration(hours: 4));
      if (await Ads.openChest(rng) == null) points++;
    }
    final gear = Gear.values.fold(0, (a, g) => a + Wallet.stock(g) * g.rule.price);
    expect(Wallet.coins.value - 100 + gear, lessThanOrEqualTo(Economy.season));
    expect(points, greaterThan(0));
  });

  test('the shield waits for one game only', () async {
    await Ads.keepShield();
    await Ads.load();
    expect((Ads.useShield(), Ads.useShield()), (true, false));
  });

  test('saved: whom we guard is patched up and the mission goes on', () {
    final o = Ops.all.firstWhere((o) => o.job == Job.defend && o.soldiers), r = OpRun(o, seed: 1)..lost = Loss.post;
    r.guarded!.hp = 0;
    r.save(.5);
    expect((r.lost, r.guarded!.hp, r.over), (null, .5, false));
  });

  testWidgets('doubling pays exactly what the button promised, once', (t) async {
    phone(t);
    final before = Wallet.coins.value, xp = Season.xp;
    await t.pumpWidget(app(const Scaffold(body: Center(child: ResultOffer(lost: false, coins: 90, xp: 120)))));
    expect(find.textContaining('+60'), findsOneWidget);
    await t.tap(find.byType(AdButton));
    await run(t, 2500);
    expect(Wallet.coins.value, before + 60);
    expect(Season.xp, xp + 120);
    expect(find.text(tr('accept')), findsOneWidget, reason: 'shown on the reveal screen');
    await t.tap(find.text(tr('accept')));
    await run(t, 600);
    expect(find.byType(AdMark), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('no coins are promised once the free limit is reached', (t) async {
    phone(t);
    await Wallet.gift(Economy.weekly);
    await t.pumpWidget(app(const Scaffold(body: Center(child: ResultOffer(lost: true, coins: 0, xp: 0)))));
    expect(find.text(Gear.frag.title), findsOneWidget);
    expect(find.textContaining('20'), findsNothing);
    final c = Wallet.coins.value;
    await t.tap(find.byType(AdButton));
    await run(t, 2500);
    expect((Wallet.coins.value, Wallet.stock(Gear.frag)), (c, 1));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('nothing to press while no ad is waiting', (t) async {
    phone(t);
    Ads.fake = null;
    await t.pumpWidget(app(const Scaffold(body: Center(child: ResultOffer(lost: true, coins: 0, xp: 0)))));
    expect(find.byType(AdMark), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('all offers fit in every language', (t) async {
    await Ops.load();
    final o = Ops.all.first;
    final screens = <String, Widget Function()>{
      'second': () => Scaffold(body: SecondChance(onBack: () async {}, onEnd: () {}, facts: [tr('sv_boss_in', [2]), tr('sv_best', [8, 12]), tr('sv_keep', [3])])),
      'won': () => Scaffold(body: OpResults(op: o, loss: null, result: const OpResult(hp: .7, secs: 48, heads: 5, hits: 22, shots: 51, killed: 9), pay: const OpPay(stars: 2, fresh: 2, coins: 4), coins: 24, seasonWon: 146, onNext: () {}, onAgain: () {}, onMap: () {})),
      'lost': () => Scaffold(body: OpResults(op: o, loss: Loss.down, result: const OpResult(killed: 4), pay: null, coins: 0, seasonWon: 20, onNext: () {}, onAgain: () {}, onMap: () {})),
      'victory': () => Scaffold(body: victory()),
      'season': () => const SeasonScreen(),
      'ops': () => OperationsScreen(play: (_) async => null),
      'store': () => Scaffold(backgroundColor: const Color(0xFF12171D), body: Padding(padding: const EdgeInsets.fromLTRB(20, 60, 20, 14), child: StoreTab(start: StoreSection.deals, onSpin: () {}, onTry: (_) {}))),
    };
    for (final (s, d) in const [(Size(1600, 720), 2.0), (Size(2340, 1080), 2.8)]) {
      phone(t, s, d);
      for (var l = 0; l < Lang.codes.length; l++) {
        Lang.index.value = l;
        for (final e in screens.entries) {
          await t.pumpWidget(app(KeyedSubtree(key: UniqueKey(), child: e.value())));
          await t.pump(const Duration(milliseconds: 100));
          // the results count from the wall clock
          if (e.key == 'victory') await t.runAsync(() => Future.delayed(const Duration(milliseconds: 1550)));
          await t.pump(const Duration(milliseconds: 2300));
          expect(t.takeException(), isNull, reason: '${e.key} ${Lang.code} $s');
          expect(find.byType(AdMark), findsWidgets, reason: '${e.key} ${Lang.code}');
          if (l == 0 && d > 2) await shot(t, 'ads_${e.key}');
        }
      }
    }
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('the wheel: crate, then one more spin for an ad', (t) async {
    phone(t);
    Lang.index.value = 0;
    for (var i = 0; i < Wallet.spinsPerDay; i++) {
      await Wallet.useSpin();
    }
    await t.pumpWidget(app(const HomeScreen()));
    await run(t, 1500);
    await t.tap(find.byIcon(Icons.card_giftcard));
    await run(t, 600);
    expect(find.text(tr('av_spin')), findsOneWidget);
    await shot(t, 'ads_wheel');
    await t.tap(find.text(tr('av_open')));
    await run(t, 2500);
    await t.tap(find.text(tr('accept')));
    await run(t, 600);
    expect(find.text(tr('av_open_now')), findsOneWidget);
    await shot(t, 'ads_wheel2');
    await t.tap(find.text(tr('av_spin')));
    await run(t, 7500);
    expect(find.text(tr('accept')), findsOneWidget);
    expect((shown, Wallet.canSpin), (1, false));
    await t.tap(find.text(tr('accept')));
    await run(t, 600);
    await t.tapAt(const Offset(5, 5));
    await run(t, 500);
    await t.tap(find.text(tr('play')).first);
    await run(t, 1000);
    expect(find.text(tr('av_shield')), findsOneWidget);
    await shot(t, 'ads_modes');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  });
}
