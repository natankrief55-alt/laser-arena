import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laser_arena/home_screen.dart';
import 'package:laser_arena/i18n.dart';
import 'package:laser_arena/i18n.dart' as i18n;
import 'package:laser_arena/match.dart';
import 'package:laser_arena/player_plate.dart';
import 'package:laser_arena/progress.dart';
import 'package:laser_arena/settings.dart';
import 'package:laser_arena/settings_screen.dart';
import 'package:laser_arena/shirt_photo.dart';
import 'package:laser_arena/store_screen.dart';
import 'package:laser_arena/weapons.dart';
import 'package:laser_arena/who.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _key = GlobalKey();

/// Drawing mistakes only: there is no sound player in a test.
Object? drawn(WidgetTester t) {
  Object? e;
  do {
    e = t.takeException();
  } while (e is MissingPluginException);
  return e;
}

Widget app(Widget home) => RepaintBoundary(key: _key, child: MaterialApp(debugShowCheckedModeBanner: false, builder: (_, c) => Directionality(textDirection: Lang.direction, child: c!), home: home));

Future<void> run(WidgetTester t, int ms) async {
  for (var i = 0; i < ms; i += 50) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

/// Pictures for the eye, only where asked for: SHOTS=folder.
Future<void> shot(WidgetTester t, String name) async {
  final dir = Platform.environment['SHOTS'];
  if (dir == null) return;
  await t.runAsync(() async {
    for (final e in find.byType(Image).evaluate()) {
      await precacheImage((e.widget as Image).image, e);
    }
  });
  await run(t, 300);
  await t.runAsync(() async {
    final img = await (_key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 1.6);
    File('$dir/$name.png').writeAsBytesSync((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
  });
}

Uint8List cloth(int w, int h, List<int> Function(int x, int y) at) {
  final b = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      b.setAll((y * w + x) * 4, [...at(x, y), 255]);
    }
  }
  return b;
}

void main() {
  setUpAll(() async {
    for (final (family, files) in [('Rubik', ['Rubik-400', 'Rubik-700', 'Rubik-900']), ('Teko', ['Teko-500', 'Teko-700'])]) {
      final l = FontLoader(family);
      for (final f in files) {
        l.addFont(rootBundle.load('assets/fonts/$f.ttf'));
      }
      await l.load();
    }
  });
  setUp(() {
    Lang.index.value = 0;
    Settings.saver = true;
    Settings.shirt = null;
    final n = DateTime.now();
    SharedPreferences.setMockInitialValues({'name': 'נתן', 'color': 1, 'xp': 2600, 'giftShown': '${n.year}-${n.month}-${n.day}'});
  });
  void phone(WidgetTester t, [Size s = const Size(2340, 1080), double dpr = 2.8]) {
    t.view.physicalSize = s;
    t.view.devicePixelRatio = dpr;
    addTearDown(t.view.reset);
  }

  testWidgets('home: the player plate and today\'s missions, in every language and on a small phone', (t) async {
    phone(t);
    await t.pumpWidget(app(const HomeScreen()));
    await run(t, 1500);
    expect(find.byType(PlayerPlate), findsOneWidget);
    expect(find.byType(TodayChip), findsOneWidget);
    expect(find.text('נ'), findsNothing);
    await shot(t, 'home_he');
    for (var i = 0; i < Lang.codes.length; i++) {
      Lang.index.value = i;
      await t.pumpWidget(app(HomeScreen(key: ValueKey(i))));
      await run(t, 900);
      expect(drawn(t), isNull, reason: Lang.codes[i]);
    }
    t.view.physicalSize = const Size(1280, 720);
    t.view.devicePixelRatio = 2;
    await run(t, 300);
    expect(drawn(t), isNull);
    await shot(t, 'home_small');
    await t.pumpWidget(const SizedBox());
    await run(t, 1000);
  });

  testWidgets('the store opens on the coins, and they come first', (t) async {
    expect(StoreSection.values.first, StoreSection.coins);
    phone(t);
    await t.pumpWidget(app(Scaffold(body: StoreTab(onSpin: () {}, onTry: (_) {}))));
    await run(t, 600);
    await shot(t, 'store');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a photo is taken only after a yes, and a colour from the list replaces it', (t) async {
    phone(t);
    Settings.shirt = const Color(0xFF1E7F86);
    (String, int)? put;
    await t.pumpWidget(app(SettingsScreen(name: 'A', color: 1, onProfile: (n, c) => put = (n, c))));
    await run(t, 500);
    expect(find.text(i18n.t('shirt_mine')), findsOneWidget);
    await shot(t, 'settings');
    await t.tap(find.text(i18n.t('shirt_scan')));
    await run(t, 500);
    expect(find.text(i18n.t('shirt_ask')), findsOneWidget);
    await shot(t, 'consent');
    await t.tap(find.text(i18n.t('cancel')));
    await run(t, 500);
    expect(find.byType(ShirtPhoto), findsNothing);
    expect((await SharedPreferences.getInstance()).getBool('shirtPhotoOk'), isNull);
    await t.tap(find.byWidgetPredicate((w) => w is Container && w.decoration is BoxDecoration && (w.decoration! as BoxDecoration).color == shirtColors[2].color).first);
    await run(t, 300);
    expect(Settings.shirt, isNull);
    expect(put?.$2, 2);
  });

  test('the colour is read from the middle, past a button and a fold', () {
    final got = ShirtPhoto.read(cloth(160, 90, (x, y) => x < 40 || x > 120 ? [240, 240, 240] : x == 80 ? [255, 255, 255] : y > 58 ? [18, 80, 86] : [30, 127, 134]), 160, 90);
    expect(got.color, const Color(0xFF1E7F86));
    expect(got.mixed, isFalse);
    expect(ShirtPhoto.read(cloth(160, 90, (x, y) => (x ~/ 5).isEven ? [250, 250, 250] : [20, 20, 90]), 160, 90).mixed, isTrue);
    for (var i = 0; i < shirtColors.length; i++) {
      expect(ShirtPhoto.nearest(shirtColors[i].color), i);
    }
  });

  test('the real colour travels with the player, and old versions still work', () {
    Settings.shirt = const Color(0xFF1E7F86);
    expect(PlayerState.fromMap('a', {'name': 'a', 'color': 1, 'shirt': Settings.shirtRgb}).shirt, const Color(0xFF1E7F86));
    expect(PlayerState.fromMap('a', {'name': 'a', 'color': 1}).shirt, shirtColors[1].color);
  });

  test('photographed shirts are told apart where the list could not', () {
    // light blue against dark blue: both "blue" on the list
    const light = Color(0xFF6FA8DC), dark = Color(0xFF1B2A5C);
    ({String? id, Sure sure}) who(Color a, Color b, List<double> seen) => Who.of(seen, [Suspect('friend', a, ours: true, off: .2), Suspect('enemy', b, off: .2)]);
    final blue = shirtColors[1].color, seen = [30.0, 45.0, 95.0];
    expect(who(blue, blue, seen).id, isNot('enemy'));
    expect(who(light, dark, seen), (id: 'enemy', sure: Sure.enemy));
    expect(Who.clashes([(color: 1, team: 'A'), (color: 1, team: 'B')], teams: true, seen: [light, dark]), isEmpty);
    expect(Who.clashes([(color: 1, team: 'A'), (color: 1, team: 'B')], teams: true, seen: [dark, dark]), {1});
  });

  test('every rank has a picture for the plate', () {
    for (var i = 0; i < Progress.ranks.length; i++) {
      expect(File('assets/ranks/${Progress.ranks[i]}.webp').existsSync(), isTrue);
    }
  });
}
