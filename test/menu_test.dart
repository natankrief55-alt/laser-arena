import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laser_arena/gear.dart';
import 'package:laser_arena/grenade.dart';
import 'package:laser_arena/home_screen.dart';
import 'package:laser_arena/i18n.dart';
import 'package:laser_arena/loadout_screen.dart';
import 'package:laser_arena/settings.dart';
import 'package:laser_arena/settings_screen.dart';
import 'package:laser_arena/signature.dart';
import 'package:laser_arena/tactics.dart';
import 'package:laser_arena/turn_gun.dart';
import 'package:laser_arena/ui.dart';
import 'package:laser_arena/wallet.dart';
import 'package:laser_arena/weapons.dart';
import 'package:shared_preferences/shared_preferences.dart';

String get today {
  final n = DateTime.now();
  return '${n.year}-${n.month}-${n.day}';
}

Widget app(Widget home) => MaterialApp(debugShowCheckedModeBanner: false, builder: (_, c) => Directionality(textDirection: Lang.direction, child: c!), home: home);

Future<void> run(WidgetTester t, int ms) async {
  for (var i = 0; i < ms; i += 40) {
    await t.pump(const Duration(milliseconds: 40));
  }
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
    Lang.index.value = 1;
    Settings.resetControls();
    Settings.saver = false;
    SharedPreferences.setMockInitialValues({'name': 'Test', 'giftShown': today});
  });
  void phone(WidgetTester t, [Size s = const Size(2340, 1080), double dpr = 2.8]) {
    t.view.physicalSize = s;
    t.view.devicePixelRatio = dpr;
    addTearDown(t.view.reset);
  }

  testWidgets('the gun turns, spins on, stops, tilts back and zooms', (t) async {
    phone(t);
    await t.pumpWidget(app(Scaffold(body: TurnGun(weapons.first))));
    final s = t.state<TurnGunState>(find.byType(TurnGun)), c = t.getCenter(find.byType(TurnGun));
    s.speed = 0;
    s.yaw = 0;
    final f = await t.startGesture(c);
    for (var i = 1; i <= 8; i++) {
      await f.moveBy(const Offset(12, -6), timeStamp: Duration(milliseconds: i * 12));
    }
    final dragged = s.yaw;
    expect(dragged, greaterThan(20));
    expect(s.tilt, greaterThan(.2));
    await f.up(timeStamp: const Duration(milliseconds: 100));
    await run(t, 300);
    expect(s.yaw, greaterThan(dragged + 20));
    await run(t, 6000);
    expect(s.speed, 0);
    expect(s.tilt.abs(), lessThan(.01));
    final a = await t.startGesture(c - const Offset(30, 0), pointer: 5), b = await t.startGesture(c + const Offset(30, 0), pointer: 6);
    await b.moveBy(const Offset(40, 0));
    expect(s.zoom, greaterThan(1.4));
    await a.up();
    await b.up();
    await run(t, 3000);
    expect(s.zoom, closeTo(1, .02));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('holding the gun opens it close up', (t) async {
    phone(t);
    var held = 0;
    await t.pumpWidget(app(Scaffold(body: TurnGun(weapons.first, onHold: () => held++))));
    final f = await t.startGesture(t.getCenter(find.byType(TurnGun)));
    await run(t, 600);
    await f.up();
    expect(held, 1);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('settings and close-up fit in every language', (t) async {
    for (final (s, d) in const [(Size(1600, 720), 2.0), (Size(2340, 1080), 3.0)]) {
      phone(t, s, d);
      for (var l = 0; l < Lang.codes.length; l++) {
        Lang.index.value = l;
        for (final p in SettingsPage.values) {
          await t.pumpWidget(app(SettingsScreen(key: UniqueKey(), name: 'Test', color: 0, onProfile: (_, __) {}, start: p)));
          await t.pump(const Duration(milliseconds: 200));
          expect(t.takeException(), isNull, reason: '${Lang.code} $p $s');
        }
        for (final g in [weapons[1], Signature.all.first.at(1)]) {
          await t.pumpWidget(app(InspectScreen(g, key: UniqueKey())));
          await t.pump(const Duration(milliseconds: 100));
          expect(t.takeException(), isNull, reason: '${Lang.code} inspect $s');
        }
      }
    }
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('controls settings are kept', (t) async {
    phone(t);
    await Settings.load();
    await t.pumpWidget(app(SettingsScreen(name: 'Test', color: 0, onProfile: (_, __) {}, start: SettingsPage.controls)));
    await t.tap(find.byType(Switch).first);
    await t.pump(const Duration(milliseconds: 300));
    expect(Settings.lefty, isTrue);
    await t.drag(find.byType(Slider).first, const Offset(200, 0));
    await t.pump();
    expect(Settings.buttonSize, greaterThan(1.05));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(milliseconds: 50));
    final size = Settings.buttonSize;
    Settings.resetControls();
    await Settings.load();
    expect((Settings.lefty, Settings.buttonSize), (true, size));
  });

  testWidgets('the name changes in the lobby too', (t) async {
    phone(t);
    await t.pumpWidget(app(const HomeScreen()));
    await run(t, 900);
    await t.tap(find.byIcon(Icons.settings));
    await run(t, 600);
    await t.enterText(find.byType(TextField).first, 'Dana');
    await t.tap(find.byIcon(Icons.chevron_left).last);
    await run(t, 600);
    expect(find.text('Dana'), findsOneWidget);
    expect((await SharedPreferences.getInstance()).getString('name'), 'Dana');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  });

  testWidgets('the daily spin comes by itself once a day', (t) async {
    phone(t);
    SharedPreferences.setMockInitialValues({'name': 'Test'});
    for (final times in const [1, 0]) {
      await t.pumpWidget(app(HomeScreen(key: UniqueKey())));
      await run(t, 1600);
      expect(find.text(t0('daily_spin')), findsNWidgets(times));
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 20));
    }
  });

  testWidgets('left-handed: the X and the bag open toward the middle', (t) async {
    phone(t);
    var thrown = 0, cancelled = 0;
    var aiming = false;
    await t.pumpWidget(app(Scaffold(
      body: StatefulBuilder(
        builder: (_, set) => Stack(children: [
          Positioned(
            right: 30,
            bottom: 30,
            child: GrenadeButton(mirror: true, count: 1, locked: false, ready: true, aiming: aiming, icon: const SizedBox(), onHold: () {
              set(() => aiming = true);
              return true;
            }, onThrow: () => thrown++, onCancel: () => cancelled++, onTap: () {}),
          ),
          Positioned(right: 110, top: 30, child: GearTray(mirror: true, open: true, ready: true, items: const {Gear.smoke: 1}, onToggle: () {}, onPick: (_) {})),
        ]),
      ),
    )));
    final box = t.getRect(find.byType(GrenadeButton));
    final f = await t.startGesture(box.topRight + const Offset(-30, 30));
    await t.pump(const Duration(milliseconds: 400));
    final x = t.getCenter(find.byIcon(Icons.close).first);
    expect(x.dx, lessThan(box.right - 80));
    await f.moveTo(x, timeStamp: const Duration(milliseconds: 500));
    await f.up(timeStamp: const Duration(milliseconds: 600));
    expect((thrown, cancelled), (0, 1));
    expect(t.getCenter(find.byIcon(Icons.close).last).dx, greaterThan(t.getCenter(find.byType(Image)).dx));
  });

  test('a new rare gun is marked until it is looked at', () async {
    SharedPreferences.setMockInitialValues({'owned': ['venom']});
    await Wallet.load();
    await Loadout.load();
    expect(Loadout.fresh.map((s) => s.id), ['venom']);
    await Loadout.see(Signature.byId('venom')!);
    await Loadout.load();
    expect(Loadout.fresh, isEmpty);
  });

  testWidgets('pictures', skip: !Platform.environment.containsKey('RECOIL_SHOTS'), (t) async {
    phone(t);
    await t.runAsync(() async {
      final m = FontLoader('MaterialIcons')..addFont(File('C:/Users/user/develop/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf').readAsBytes().then((b) => ByteData.view(b.buffer)));
      await m.load();
    });
    Lang.index.value = 0;
    SharedPreferences.setMockInitialValues({'name': 'Natan', 'giftShown': today, 'coins': 830, 'owned': ['phoenix']});
    Future<void> snap(String name, Widget w, {Future<void> Function()? then}) async {
      final key = GlobalKey();
      await t.pumpWidget(RepaintBoundary(key: key, child: app(w)));
      Future<void> real() => t.runAsync(() async {
            for (final e in find.byType(Image, skipOffstage: false).evaluate()) {
              await precacheImage((e.widget as Image).image, e);
            }
            for (final e in find.byType(DecoratedBox).evaluate()) {
              final d = (e.widget as DecoratedBox).decoration;
              if (d is BoxDecoration && d.image != null) await precacheImage(d.image!.image, e);
            }
            await Future.delayed(const Duration(milliseconds: 700));
          });
      await real();
      await run(t, 900);
      if (then != null) await then();
      await real();
      await run(t, 3600);
      await t.runAsync(() async {
        final im = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 1.6);
        File('${Platform.environment['RECOIL_SHOTS']}/menu_$name.png').writeAsBytesSync((await im.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
      });
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 20));
    }

    await snap('a_home', const HomeScreen());
    await snap('b_modes', HomeScreen(key: UniqueKey()), then: () async {
      await t.tap(find.text(tr('play')));
      await run(t, 900);
    });
    await snap('c_blasters', HomeScreen(key: UniqueKey()), then: () async {
      await t.tap(find.text(tr('blasters')));
      await run(t, 900);
    });
    await snap('d_wheel', HomeScreen(key: UniqueKey()), then: () async {
      await t.tap(find.byIcon(Icons.card_giftcard));
      await run(t, 600);
    });
    await snap('e_inspect', InspectScreen(weapons.first));
    for (final p in SettingsPage.values) {
      await snap('f_set_${p.name}', SettingsScreen(name: 'Natan', color: 1, onProfile: (_, __) {}, start: p));
    }
  });
}

String t0(String k) => tr(k);
