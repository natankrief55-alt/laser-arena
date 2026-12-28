import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:laser_arena/body_photo.dart';
import 'package:laser_arena/home_screen.dart';
import 'package:laser_arena/honour.dart';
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
    Settings.shirt = Settings.legs = Settings.shoes = null;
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
    Settings.legs = const Color(0xFF3B5378);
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
    expect((await SharedPreferences.getInstance()).getBool('bodyPhotoOk'), isNull);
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

  test('a whole body, however the phone was held: shirt, trousers and shoes', () {
    const w = 300, h = 400, shirt = Color(0xFF1E7F86), legs = Color(0xFF3B5378), shoes = Color(0xFFE8E4DA);
    const at = {
      PoseLandmarkType.leftShoulder: Offset(180, 100), PoseLandmarkType.rightShoulder: Offset(120, 100), PoseLandmarkType.leftHip: Offset(170, 200), PoseLandmarkType.rightHip: Offset(130, 200),
      PoseLandmarkType.leftKnee: Offset(170, 280), PoseLandmarkType.rightKnee: Offset(130, 280), PoseLandmarkType.leftAnkle: Offset(172, 345), PoseLandmarkType.rightAnkle: Offset(128, 345),
      PoseLandmarkType.leftHeel: Offset(172, 358), PoseLandmarkType.rightHeel: Offset(128, 358), PoseLandmarkType.leftFootIndex: Offset(195, 362), PoseLandmarkType.rightFootIndex: Offset(105, 362),
    };
    Pose pose([Set<PoseLandmarkType> hidden = const {}]) => Pose(landmarks: {for (final e in at.entries) e.key: PoseLandmark(type: e.key, x: e.value.dx, y: e.value.dy, z: 0, likelihood: hidden.contains(e.key) ? .1 : .9)});
    List<int> rgb(Color c) => [(c.r * 255).round(), (c.g * 255).round(), (c.b * 255).round()];
    final img = cloth(w, h, (x, y) => x < 95 || x > 205 ? [90, 140, 60] : y < 85 ? [200, 160, 140] : y < 200 ? rgb(shirt) : y < 340 ? rgb(legs) : y < 368 ? rgb(shoes) : [120, 90, 60]);
    final got = BodyPhoto.read(img, w, h, pose())!;
    expect((got.shirt, got.legs, got.shoes), (shirt, legs, shoes));
    expect(BodyPhoto.upright(pose(), w, h), isTrue);
    final part = BodyPhoto.read(img, w, h, pose({PoseLandmarkType.leftHeel, PoseLandmarkType.rightHeel}))!;
    expect((part.legs, part.shoes), (legs, null));
    expect(BodyPhoto.read(img, w, h, pose({PoseLandmarkType.leftHip})), isNull);
    for (final q in [1, 2, 3]) {
      final a = BodyPhoto.turned(img, w, h, q), b = BodyPhoto.turned(a.rgba, a.w, a.h, 4 - q);
      expect((b.w, b.h), (w, h));
      expect(b.rgba, img);
    }
  });

  testWidgets('the card on the home screen opens the camera, after a yes', (t) async {
    phone(t);
    Settings.shirt = const Color(0xFF1E7F86);
    Settings.legs = const Color(0xFF3B5378);
    Settings.shoes = const Color(0xFFE8E4DA);
    var asked = 0;
    await t.pumpWidget(app(Scaffold(backgroundColor: Colors.black, body: Center(child: PlayerCard(name: 'נתן', gun: 'rifle', xp: 2600, kills: 41, wins: 6, matches: 19, best: 3, onSettings: () {}, onPhoto: () => asked++)))));
    await run(t, 300);
    expect(drawn(t), isNull);
    await shot(t, 'card');
    await t.tap(find.text(i18n.t('body_photo')));
    await run(t, 300);
    expect(asked, 1);
  });

  test('same shirts, other trousers: told apart, but only when everybody\'s are known', () {
    const red = Color(0xFFC8282D), jeans = Color(0xFF3B5378), sand = Color(0xFFB9A27C);
    List<double> rgb(Color c, double k) => [c.r * 255 * k, c.g * 255 * k, c.b * 255 * k];
    for (final k in [.6, 1.0]) {
      ({String? id, Sure sure}) who(Color seen, {Color? pal = sand}) => Who.of(rgb(red, k), [const Suspect('foe', red, legs: jeans), Suspect('pal', red, ours: true, legs: pal)], legs: rgb(seen, k));
      expect(who(jeans).id, 'foe');
      expect(who(sand).sure, isNot(Sure.enemy));
      expect(who(jeans, pal: null).sure, Sure.unsure);
    }
  });

  test('any clothes in any light: the wrong side is almost never hurt, and trousers help', () {
    final rnd = math.Random(7);
    Color any() => HSVColor.fromAHSV(1, rnd.nextDouble() * 360, rnd.nextDouble() * .9, .12 + rnd.nextDouble() * .8).toColor();
    var wrong = [0, 0, 0], right = [0, 0, 0];
    const n = 20000;
    for (var i = 0; i < n; i++) {
      final fs = any(), ps = i.isEven ? fs : any(), fl = any(), pl = any(), fb = any(), pb = any(), k = .5 + rnd.nextDouble() * .7, warm = rnd.nextDouble() * 24 - 12;
      List<double> see(Color c) => [c.r * 255 * k + warm, c.g * 255 * k, c.b * 255 * k - warm].map((x) => (x + rnd.nextDouble() * 12 - 6).clamp(0.0, 255.0)).toList();
      final all = [Suspect('foe', fs, legs: fl, shoes: fb), Suspect('pal', ps, ours: true, legs: pl, shoes: pb)];
      for (final low in [0, 1, 2]) {
        if (Who.of(see(ps), all, legs: low == 0 ? null : see(pl), shoes: low < 2 ? null : see(pb)).sure == Sure.enemy) wrong[low]++;
        if (Who.of(see(fs), all, legs: low == 0 ? null : see(fl), shoes: low < 2 ? null : see(fb)).sure == Sure.enemy) right[low]++;
      }
    }
    // ignore: avoid_print
    print('WRONG shirt ${wrong[0] * 100 / n}% with legs ${wrong[1] * 100 / n}%  RIGHT shirt ${right[0] * 100 / n}% with legs ${right[1] * 100 / n}%  SHOES TOO wrong ${wrong[2] * 100 / n}% right ${right[2] * 100 / n}%');
    expect(right[1], greaterThan(right[0]));
    expect(right[2], greaterThan(right[1]));
    expect(wrong[1] / n, lessThan(.02));
    expect(wrong[2] / n, lessThan(.02));
  });

  test('every rank has a picture for the plate', () {
    for (var i = 0; i < Progress.ranks.length; i++) {
      expect(File('assets/ranks/${Progress.ranks[i]}.webp').existsSync(), isTrue);
    }
  });
}
