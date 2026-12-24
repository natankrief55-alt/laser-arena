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
import 'package:laser_arena/ui.dart';

List<Prize> row(int upTo) => [for (final e in Season.premium.entries) if (e.key <= upTo) e.value];

void main() {
  test('the same things come together, the special ones first', () {
    final all = Reward.all(row(50));
    expect(all.length, lessThan(20));
    expect(all.where((r) => r.coins).single.count, 350);
    final firstPlain = all.indexWhere((r) => !r.special);
    expect(all.skip(firstPlain).any((r) => r.special), isFalse);
  });

  testWidgets('one reward and many fit in every language', (t) async {
    addTearDown(t.view.reset);
    for (final s in const [Size(1600, 720), Size(2340, 1080)]) {
      t.view.physicalSize = s;
      t.view.devicePixelRatio = s.width / 800;
      for (var l = 0; l < Lang.codes.length; l++) {
        Lang.index.value = l;
        for (final list in [for (final p in row(5)) [Reward.of(p)], [Reward.gear(Gear.drone, 10)], [Reward.of(const Prize(PrizeKind.gun, 'venom', 1))], Reward.all(row(6)), Reward.all(row(50))]) {
          await t.pumpWidget(MaterialApp(home: Directionality(textDirection: Lang.direction, child: RevealScreen(list, key: UniqueKey()))));
          for (final ms in const [100, 300, 500, 1500, 2000]) {
            await t.pump(Duration(milliseconds: ms));
            expect(t.takeException(), isNull, reason: '${Lang.code} ${list.length} $ms $s');
          }
        }
      }
    }
    await t.pumpWidget(const SizedBox());
    Lang.index.value = 1;
  });

  testWidgets('the button closes it, but only once the item is seen', (t) async {
    t.view.physicalSize = const Size(2340, 1080);
    t.view.devicePixelRatio = 2.8;
    addTearDown(t.view.reset);
    Lang.index.value = 1;
    var closed = false;
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => TextButton(onPressed: () => showReveal(c, [Reward.gear(Gear.smoke, 5)]).then((_) => closed = true), child: const Text('go')))));
    await t.tap(find.text('go'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('COLLECT'), warnIfMissed: false); // too early: only hurries it
    await t.pump(const Duration(milliseconds: 50));
    expect(find.byType(RevealScreen), findsOneWidget);
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('COLLECT'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect((closed, find.byType(RevealScreen).evaluate().length), (true, 0));
  });

  testWidgets('pictures', skip: !Platform.environment.containsKey('RECOIL_SHOTS'), (t) async {
    t.view.physicalSize = const Size(2340, 1080);
    t.view.devicePixelRatio = 2.8;
    addTearDown(t.view.reset);
    await t.runAsync(() async {
      final m = FontLoader('MaterialIcons')..addFont(File('C:/Users/user/develop/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf').readAsBytes().then((b) => ByteData.view(b.buffer)));
      await m.load();
      for (final (family, files) in [('Rubik', ['Rubik-400', 'Rubik-700', 'Rubik-900']), ('Teko', ['Teko-500', 'Teko-700'])]) {
        final l = FontLoader(family);
        for (final x in files) {
          l.addFont(rootBundle.load('assets/fonts/$x.ttf'));
        }
        await l.load();
      }
    });
    Lang.index.value = 0;
    for (final (name, list, times) in [
      ('a_frag', [Reward.gear(Gear.frag, 1)], [350, 550, 1000, 2100]),
      ('b_gun', [Reward.of(const Prize(PrizeKind.gun, 'venom', 1))], [2000]),
      ('c_all', Reward.all(row(25)), [900, 3500]),
      ('d_coins', [Reward.gotCoins(40)], [2100]),
    ]) {
      final key = GlobalKey();
      await t.pumpWidget(RepaintBoundary(key: key, child: MaterialApp(debugShowCheckedModeBanner: false, home: Directionality(textDirection: Lang.direction, child: ArenaBackground(child: RevealScreen(list, key: UniqueKey()))))));
      // the item is not built before it flies in, so its picture is loaded first
      await t.runAsync(() async {
        for (final p in ['assets/gear/frag.webp', 'assets/weapons/thumb_venom.png', 'assets/menu/home.webp', 'assets/menu/podium1.webp', for (final g in Gear.values) g.image]) {
          await precacheImage(AssetImage(p), key.currentContext!);
        }
      });
      var at = 0;
      for (final ms in times) {
        await t.pump(Duration(milliseconds: ms - at));
        at = ms;
        await t.runAsync(() async {
          final im = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 1.4);
          File('${Platform.environment['RECOIL_SHOTS']}/reveal_${name}_$ms.png').writeAsBytesSync((await im.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
        });
      }
    }
    await t.pumpWidget(const SizedBox());
  });
}
