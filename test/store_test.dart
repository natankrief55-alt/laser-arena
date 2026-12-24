import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laser_arena/game_screen.dart';
import 'package:laser_arena/gear.dart';
import 'package:laser_arena/i18n.dart';
import 'package:laser_arena/shot_fx.dart';
import 'package:laser_arena/signature.dart';
import 'package:laser_arena/store_screen.dart';
import 'package:laser_arena/tactics.dart';
import 'package:laser_arena/ui.dart';
import 'package:laser_arena/wallet.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget page(StoreSection s) => MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Directionality(
        textDirection: Lang.direction,
        child: Scaffold(
          body: ArenaBackground(dim: .55, child: Padding(padding: const EdgeInsets.fromLTRB(28, 66, 28, 14), child: StoreTab(key: UniqueKey(), start: s, onSpin: () {}, onTry: (_) {}))),
        ),
      ),
    );

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'coins': 5000, 'stock': '{"smoke":12}', 'owned': ['void'], 'levels': '{"void":3}'});
    await Wallet.load();
  });

  testWidgets('every section fits a small phone in every language', (t) async {
    addTearDown(t.view.reset);
    for (final s in const [Size(1600, 720), Size(2340, 1080)]) {
      t.view.physicalSize = s;
      t.view.devicePixelRatio = s.width / 800;
      for (var l = 0; l < Lang.codes.length; l++) {
        Lang.index.value = l;
        for (final x in StoreSection.values) {
          await t.pumpWidget(page(x));
          await t.pump();
          expect(t.takeException(), isNull, reason: '${Lang.code} ${x.name} $s');
        }
      }
    }
    Lang.index.value = 1;
  });

  testWidgets('buying asks first, then fills the bag', (t) async {
    t.view.physicalSize = const Size(2340, 1080);
    t.view.devicePixelRatio = 2.8;
    addTearDown(t.view.reset);
    Lang.index.value = 1;
    await t.pumpWidget(page(StoreSection.gear));
    await t.tap(find.text('×5'));
    await t.pumpAndSettle();
    expect(Wallet.stock(Gear.smoke), 12);
    await t.tap(find.text('Buy'));
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect((Wallet.stock(Gear.smoke), Wallet.coins.value), (17, 5000 - Gear.smoke.packPrice(5)));
  });

  testWidgets('the bag opens in the fight and an item is picked', (t) async {
    Gear? got;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: GearTray(open: true, ready: true, items: {for (final g in Gear.values) g: 3}, onToggle: () {}, onPick: (g) => got = g))));
    await t.tap(find.byKey(const ValueKey(Gear.medkit)));
    expect(got, Gear.medkit);
    expect(t.takeException(), isNull);
  });

  test('the kill line knows every killer', () {
    for (final c in ['M4', 'PHOENIX', 'STORM', 'VOID', 'GRENADE', 'DRONE']) {
      expect(File(KillLine.picture(c)!).existsSync(), isTrue, reason: c);
    }
  });

  testWidgets('pictures', skip: !Platform.environment.containsKey('RECOIL_SHOTS'), (t) async {
    await t.runAsync(() async {
      for (final (f, w) in [('Rubik', ['Rubik-400', 'Rubik-700']), ('Teko', ['Teko-500', 'Teko-700'])]) {
        final l = FontLoader(f);
        for (final x in w) {
          l.addFont(rootBundle.load('assets/fonts/$x.ttf'));
        }
        await l.load();
      }
    });
    t.view.physicalSize = const Size(2340, 1080);
    t.view.devicePixelRatio = 2.8125;
    addTearDown(t.view.reset);
    Lang.index.value = 0;
    final key = GlobalKey();
    Future<void> shoot(String n, Widget w) async {
      await t.pumpWidget(RepaintBoundary(key: key, child: w));
      await t.runAsync(() async {
        for (final e in find.byType(Image).evaluate()) {
          await precacheImage((e.widget as Image).image, e);
        }
      });
      await t.pump(const Duration(milliseconds: 100));
      await t.runAsync(() async {
        final img = await (key.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage(pixelRatio: 1.7);
        File('${Platform.environment['RECOIL_SHOTS']}/store_$n.png').writeAsBytesSync((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
      });
    }

    for (final s in StoreSection.values) {
      await shoot(s.name, page(s));
    }
    late ui.Image cloud, quad;
    await t.runAsync(() async {
      Future<ui.Image> load(String a) async => (await (await ui.instantiateImageCodec((await rootBundle.load(a)).buffer.asUint8List())).getNextFrame()).image;
      cloud = await load('assets/fx/smoke.webp');
      quad = await load('assets/drones/quad.webp');
    });
    Widget fx(List<CustomPainter> p) => MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Stack(fit: StackFit.expand, children: [Image.asset('assets/menu/ffa.webp', fit: BoxFit.cover), for (final x in p) CustomPaint(painter: x)]),
        );
    const c = Offset(416, 192);
    final beams = [
      for (final (i, s) in Signature.all.indexed) Beam(Offset(300.0 + i * 120, 380), Offset(130.0 + i * 280, 90), color: s.color, style: s.style),
      Beam(const Offset(30, 380), const Offset(40, 90), color: const Color(0xFFFF3B3B)),
    ];
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 90)));
    await shoot('beams', fx([ShotPainter(beams, const [])]));
    await shoot('smoke', fx([SmokePainter(cloud, 1, 3)]));
    await shoot('emp', fx([const StaticPainter(1, 3)]));
    final d = Spell()..start(14)..tick(4);
    await shoot('drone', fx([HelperDronePainter(d, quad), const RadarPainter([(rel: 35, dist: 12), (rel: -110, dist: 31)], 1, .4)]));
    for (final s in Signature.all) {
      await shoot('kill_${s.id}', fx([_Kill(s.style, c)]));
    }
  });
}

class _Kill extends CustomPainter {
  final BeamStyle s;
  final Offset c;
  _Kill(this.s, this.c);
  @override
  void paint(Canvas canvas, Size size) {
    for (final (i, t) in const [.15, .4, .7].indexed) {
      KillFxPainter.one(canvas, s, c + Offset((i - 1) * 270, 20), 90, t, 7);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}
