import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laser_arena/drones.dart';
import 'package:laser_arena/drone_data.dart';
import 'package:laser_arena/home_screen.dart';
import 'package:laser_arena/i18n.dart';
import 'package:laser_arena/op_run.dart';
import 'package:laser_arena/op_view.dart';
import 'package:laser_arena/operations.dart';
import 'package:laser_arena/operations_screen.dart';
import 'package:laser_arena/season.dart';
import 'package:laser_arena/settings.dart';
import 'package:laser_arena/soldiers.dart';
import 'package:laser_arena/wallet.dart';
import 'package:laser_arena/world.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Where to write pictures for a look; empty: only check.
final shots = Platform.environment['RECOIL_SHOTS'] ?? '';
const phones = [(Size(1600, 720), 2.0), (Size(2340, 1080), 2.8)];

void phone(WidgetTester t, [Size s = const Size(2340, 1080), double dpr = 2.8]) {
  t.view.physicalSize = s;
  t.view.devicePixelRatio = dpr;
  addTearDown(t.view.reset);
}

Widget app(Widget home) => MaterialApp(debugShowCheckedModeBanner: false, builder: (_, c) => Directionality(textDirection: Lang.direction, child: c!), home: RepaintBoundary(key: const ValueKey('shot'), child: home));

Future<void> shot(WidgetTester t, String name) async {
  if (shots.isEmpty) return;
  for (final e in find.byType(Image).evaluate()) {
    await t.runAsync(() => precacheImage((e.widget as Image).image, e));
  }
  for (final e in find.byType(Container).evaluate()) {
    final d = (e.widget as Container).decoration;
    if (d is BoxDecoration && d.image != null) await t.runAsync(() => precacheImage(d.image!.image, e));
  }
  await t.pump(const Duration(milliseconds: 60));
  final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
  await t.runAsync(() async {
    final img = await b.toImage(pixelRatio: 2);
    File('$shots/$name.png').writeAsBytesSync((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
  });
}

final won = '{"got":{${[for (var i = 1; i < 14; i++) '"$i":${i % 3 == 0 ? 7 : (i.isEven ? 5 : 3)}'].join(',')}},"stats":{"solo":640,"head":52,"ops":13,"stars":31,"boss":1,"saved":4,"wave":7,"gear":3,"days":3},"claimed":{"kills":1},"paid":["boss1"]}';

void main() {
  setUpAll(() async {
    for (final (family, files) in [('Rubik', ['Rubik-400', 'Rubik-700', 'Rubik-900']), ('Teko', ['Teko-500', 'Teko-700']), ('MaterialIcons', <String>[])]) {
      final l = FontLoader(family);
      for (final f in files) {
        l.addFont(rootBundle.load('assets/fonts/$f.ttf'));
      }
      if (files.isEmpty) l.addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
      await l.load();
    }
  });
  setUp(() async {
    Lang.index.value = 0;
    SharedPreferences.setMockInitialValues({'name': 'Test', 'coins': 340, 'ops': won, 'giftShown': '${DateTime.now().year}-${DateTime.now().month}-${DateTime.now().day}'});
    await Settings.load();
    await Wallet.load();
    await Ops.load();
    await Season.load(DateTime(2026, 12, 21));
  });

  testWidgets('the campaign and the achievements fit in every language', (t) async {
    for (final (s, d) in phones) {
      phone(t, s, d);
      for (var l = 0; l < Lang.codes.length; l++) {
        Lang.index.value = l;
        for (final f in const [false, true]) {
          await t.pumpWidget(app(OperationsScreen(key: UniqueKey(), feats: f, play: (_) async => null)));
          await t.pump(const Duration(milliseconds: 400));
          expect(t.takeException(), isNull, reason: '${Lang.code} $f $s');
          if (l == 0 && d > 2) await shot(t, f ? 'ops_feats' : 'ops_map');
        }
      }
    }
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('results fit in every language', (t) async {
    final o = Ops.all[3];
    for (final (s, d) in phones) {
      phone(t, s, d);
      for (var l = 0; l < Lang.codes.length; l++) {
        Lang.index.value = l;
        for (final loss in [null, ...Loss.values]) {
          await t.pumpWidget(app(Scaffold(
            body: OpResults(
              key: UniqueKey(), op: o, loss: loss, result: const OpResult(hp: .7, secs: 48, heads: 5, hits: 22, shots: 51, hostagesHit: 1, killed: 9),
              pay: loss == null ? const OpPay(stars: 2, fresh: 2, coins: 4, xp: 80) : null, coins: loss == null ? 4 : 0, seasonWon: 146, onNext: () {}, onAgain: () {}, onMap: () {}),
          )));
          await t.pump(const Duration(milliseconds: 100));
          await t.pump(const Duration(milliseconds: 2300));
          expect(t.takeException(), isNull, reason: '${Lang.code} $loss $s');
          if (l == 0 && d > 2 && (loss == null || loss == Loss.hostages)) await shot(t, loss == null ? 'ops_won' : 'ops_lost');
        }
      }
    }
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a mission is opened, and the next one follows', (t) async {
    phone(t);
    final played = <int>[];
    await t.pumpWidget(app(OperationsScreen(play: (op) async {
      played.add(op.id);
      return played.length == 1 ? Ops.after(op) : null;
    })));
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text(tr('op_go')));
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    expect(played, [14, 15]);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('an achievement is taken on the reveal screen', (t) async {
    phone(t);
    await t.pumpWidget(app(OperationsScreen(feats: true, play: (_) async => null)));
    await t.pump(const Duration(milliseconds: 400));
    final before = Ops.waiting;
    expect(before, greaterThan(0));
    await t.tap(find.text(tr('take')).first);
    await t.pump(const Duration(milliseconds: 300));
    for (var i = 0; i < 40; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.text(tr('accept')), findsOneWidget);
    expect(Ops.waiting, before - 1);
    await t.tap(find.text(tr('accept')));
    await t.pump(const Duration(milliseconds: 600));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('training opens with the campaign first', (t) async {
    phone(t);
    await t.pumpWidget(app(const HomeScreen()));
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    await t.tap(find.text(tr('play')).first);
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    await t.tap(find.text(tr('solo')).first);
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.text(tr('operations')), findsWidgets);
    if (shots.isNotEmpty) {
      // dialogs are above the home page's boundary
      await t.runAsync(() async {
        for (final e in find.byType(Image, skipOffstage: false).evaluate()) {
          await precacheImage((e.widget as Image).image, e);
        }
        await precacheImage(const AssetImage('assets/ops/job_boss.webp'), t.element(find.byType(Dialog)));
        await precacheImage(const AssetImage('assets/menu/solo.webp'), t.element(find.byType(Dialog)));
        await precacheImage(const AssetImage('assets/menu/drones.webp'), t.element(find.byType(Dialog)));
      });
      await t.pump(const Duration(milliseconds: 60));
      await t.runAsync(() async {
        final r = t.binding.rootElement!.renderObject!;
        final layer = r.debugLayer! as OffsetLayer;
        final img = await layer.toImage(Offset.zero & t.view.physicalSize);
        File('$shots/ops_pick.png').writeAsBytesSync((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
      });
    }
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('missions as they look in the room', (t) async {
    if (shots.isEmpty) return;
    phone(t);
    await t.runAsync(() async {
      Future<ui.Image> load(String a) async => (await (await ui.instantiateImageCodec((await rootBundle.load(a)).buffer.asUint8List())).getNextFrame()).image;
      final pics = {for (final a in ['man', 'woman', 'medic', 'post', 'elite']) a: await load('assets/ops/$a.webp')};
      final sol = await load('assets/soldier/soldier.webp'), cov = await load('assets/soldier/covers.webp');
      final dr = {for (final e in droneSprites.entries) e.key: await load(e.value.asset)};
      const size = Size(835, 385);
      for (final (job, soldiers, at) in [(Job.rescue, true, 9.0), (Job.rescue, true, -1.0), (Job.defend, true, 12.0), (Job.defend, false, 9.0), (Job.escort, true, 11.0), (Job.boss, true, -2.0), (Job.sniper, true, 9.0)]) {
        final o = Ops.all.lastWhere((o) => o.job == job && o.soldiers == soldiers && o.chapter < 6);
        final troop = soldiers ? SoldierDrill(4, false, o.orders) : null, drill = soldiers ? null : DroneDrill(4, false, o.orders);
        final run = OpRun(o, troop: troop, drill: drill, seed: 2);
        final v = (Attitude()..gravity(const V3(9.81, 0, .6))).view(size, zoom: job == Job.sniper ? 4 : 1);
        for (var i = 0; i < 30 * 120; i++) {
          troop?.tick(1 / 30, v, (_, __) {});
          drill?.tick(1 / 30, v, (_) {});
          run.tick(1 / 30, v);
          if (at > 0 && i > at * 30) break;
          if (at < 0) {
            if (at == -2 && troop!.boss != null && troop.boss!.act == Act.aim) break;
            if (troop!.over && at == -1 && run.props.first.clip == 'front' && run.props.first.t > .3) break;
            if (i % 40 == 0) {
              for (final s in [...troop.soldiers]) {
                if (s.alive && !s.boss) troop.hurt(s, 999);
              }
            }
          }
        }
        if (job == Job.defend) run.props.first.hp = .3;
        final rec = ui.PictureRecorder(), c = Canvas(rec)..scale(2);
        c.drawRect(Offset.zero & size, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFB9B2A6), Color(0xFF9A9184), Color(0xFF6F6355)], stops: [0, .6, 1]).createShader(Offset.zero & size));
        (troop != null ? SoldierPainter(troop, v, sol, cov, 1, props: run.props, pics: pics) : DronePainter(drill!, v, dr, 1, props: run.props, pics: pics) as CustomPainter).paint(c, size);
        final img = await rec.endRecording().toImage(1670, 770);
        File('$shots/room_${job.name}${soldiers ? '' : '_d'}${at < 0 ? '_end' : ''}.png').writeAsBytesSync((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
      }
    });
    expect(math.pi, greaterThan(3));
  });
}
