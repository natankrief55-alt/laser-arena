import 'dart:io' as io;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laser_arena/ads.dart';
import 'package:laser_arena/i18n.dart';
import 'package:laser_arena/own_ads.dart';
import 'package:laser_arena/season.dart';
import 'package:laser_arena/wallet.dart';
import 'package:shared_preferences/shared_preferences.dart';

final shots = io.Platform.environment['RECOIL_SHOTS'] ?? '';
var now = DateTime(2026, 12, 27, 12);
var googles = 0, fetched = 0;

Map one([Map more = const {}]) => {'on': true, 'title': 'מבצע חורף', 'button': '', 'url': 'https://example.com/x', 'from': '', 'to': '', 'secs': 5, 'between': true, 'reward': true, 'v': 1, ...more};
Map own(Map list, {bool on = true, int share = 100}) => {'on': on, 'share': share, 'list': list};
Map google(bool on) => {'enabled': on, 'perDay': 15, 'interstitialEvery': 1, 'gapMinutes': 3};

void main() {
  late Uint8List pic;
  setUpAll(() async {
    for (final (family, files) in [('Rubik', ['Rubik-400', 'Rubik-700', 'Rubik-900']), ('Teko', ['Teko-500', 'Teko-700'])]) {
      final l = FontLoader(family);
      for (final f in files) {
        l.addFont(rootBundle.load('assets/fonts/$f.ttf'));
      }
      await l.load();
    }
    await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    pic = io.File('assets/menu/teams.webp').readAsBytesSync();
  });
  setUp(() async {
    Lang.index.value = 0;
    now = DateTime(2026, 12, 27, 12);
    googles = fetched = 0;
    Ads.clock = () => now;
    Ads.fake = () async {
      googles++;
      return true;
    };
    OwnAds.rng = math.Random(3);
    OwnAds.fakePicture = (_) async {
      fetched++;
      return pic;
    };
    SharedPreferences.setMockInitialValues({'coins': 100});
    await Wallet.load();
    await Season.load(now);
    Season.paid = false;
    await Ads.load();
    Ads.apply(google(false));
    Ads.applyOwn(null);
  });

  test('they work without Google, and nothing is offered before the picture is here', () async {
    expect(Ads.offers(AdSpot.spin), isFalse);
    Ads.applyOwn(own({'a1': one()}));
    expect(Ads.offers(AdSpot.spin), isFalse);
    await pumpEventQueue();
    expect(Ads.offers(AdSpot.spin), isTrue);
    Ads.applyOwn(own({'a1': one()}, on: false));
    expect(Ads.offers(AdSpot.spin), isFalse);
  });

  test('one that is off, over, not begun or only for between games is not offered', () async {
    for (final (m, ok) in [({'on': false}, false), ({'to': '2026-12-26'}, false), ({'from': '2026-12-28'}, false), ({'reward': false}, false), ({'from': '2026-12-27', 'to': '2026-12-27'}, true)]) {
      Ads.applyOwn(own({'a1': one(m)}));
      await pumpEventQueue();
      expect(Ads.offers(AdSpot.spin), ok, reason: '$m');
    }
  });

  test('a picture is fetched once, and again after it was changed', () async {
    for (final v in [1, 1, 2]) {
      Ads.applyOwn(own({'a1': one({'v': v})}));
      await pumpEventQueue();
    }
    expect(fetched, 2);
  });

  test('broken settings and dangerous links do no harm', () {
    Ads.applyOwn('x');
    Ads.applyOwn(own({'../../a': one(), 'b': 'x', 'c': one({'url': 'javascript:alert(1)', 'secs': 999})}));
    expect(OwnAds.ads.map((a) => (a.id, a.url, a.seconds)), [('c', '', 30)]);
  });

  test('the share between mine and Google\'s is kept', () async {
    Ads.apply(google(true));
    Ads.applyOwn(own({'a1': one()}, share: 30));
    await pumpEventQueue();
    var mine = 0;
    for (var i = 0; i < 2000; i++) {
      if (OwnAds.pick(now, reward: true, google: true) != null) mine++;
    }
    expect(mine / 2000, closeTo(.3, .04));
    expect(OwnAds.pick(now, reward: true, google: false), isNotNull);
  });

  Future<void> open(WidgetTester t, Size s, double dpr, String name) async {
    t.view.physicalSize = s;
    t.view.devicePixelRatio = dpr;
    addTearDown(t.view.reset);
    await t.pumpWidget(RepaintBoundary(
        key: const ValueKey('shot'),
        child: MaterialApp(
            debugShowCheckedModeBanner: false, navigatorKey: OwnAds.nav, theme: ThemeData(brightness: Brightness.dark, fontFamily: 'Rubik'), //
            builder: (_, c) => Directionality(textDirection: Lang.direction, child: c!), home: const Scaffold(body: Text('menu')))));
    Ads.applyOwn(own({'a1': one()}));
    await t.pump();
    await t.pump();
    bool? got;
    Ads.watch(AdSpot.spin).then((v) => got = v);
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('פרסומת'), findsOneWidget);
    expect(find.byIcon(Icons.close), findsNothing);
    await t.binding.handlePopRoute(); // the phone's back button does not skip it
    await t.pump(const Duration(seconds: 2));
    expect(find.text('פרסומת'), findsOneWidget);
    if (shots.isNotEmpty) {
      await t.runAsync(() => precacheImage(MemoryImage(pic), OwnAds.nav.currentContext!));
      await t.pump(const Duration(milliseconds: 60));
      final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
      await t.runAsync(() async => io.File('$shots/$name.png').writeAsBytesSync((await (await b.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List()));
    }
    await t.pump(const Duration(seconds: 4));
    await t.pump();
    expect(t.takeException(), isNull);
    expect(got, isNull);
    await t.tap(find.byIcon(Icons.close));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect((got, googles, Ads.seen(AdSpot.spin)), (true, 0, 1));
    expect(find.text('menu'), findsOneWidget);
  }

  testWidgets('watched to the end it gives the reward', (t) => open(t, const Size(2340, 1080), 2.8, 'own_s25'));
  testWidgets('it fits a small phone', (t) => open(t, const Size(1600, 720), 2.2, 'own_small'));

  testWidgets('between games mine is shown, also with Google switched off', (t) async {
    await t.pumpWidget(MaterialApp(navigatorKey: OwnAds.nav, home: const Text('menu')));
    Ads.applyOwn(own({'a1': one({'reward': false})}));
    await t.pump();
    await t.pump();
    for (var i = 0; i < 4; i++) {
      Ads.gameOver();
    }
    Ads.between();
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byType(OwnAdScreen), findsOneWidget);
    await t.pump(const Duration(seconds: 6));
    await t.pump();
    await t.tap(find.byIcon(Icons.close));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect((find.byType(OwnAdScreen).evaluate().length, googles, Ads.showing), (0, 0, false));
  });
}
