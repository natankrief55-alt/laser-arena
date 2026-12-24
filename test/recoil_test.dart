import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laser_arena/bgm.dart';
import 'package:laser_arena/motion.dart';
import 'package:laser_arena/settings.dart';
import 'package:laser_arena/weapon_view.dart';
import 'package:laser_arena/weapons.dart';

void main() {
  for (final w in weapons) {
    testWidgets('${w.id}: every shot visibly kicks and settles back', (tester) async {
      tester.view.physicalSize = const Size(2340, 1080);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final c = WeaponController();
      await tester.pumpWidget(MaterialApp(home: ColoredBox(color: const Color(0xFF8AA08C), child: WeaponView(weapon: w, controller: c, motion: Motion()))));
      final shots = Platform.environment['RECOIL_SHOTS'];
      if (shots != null) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1500)));
      }
      for (var i = 0; i < 150; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final rest = c.muzzle;
      if (shots != null) await expectLater(find.byType(WeaponView), matchesGoldenFile('$shots/${w.id}_0.png'));
      c.fire();
      var top = 0.0;
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 8));
        top = top > rest.dy - c.muzzle.dy ? top : rest.dy - c.muzzle.dy;
      }
      if (shots != null) await expectLater(find.byType(WeaponView), matchesGoldenFile('$shots/${w.id}_1.png'));
      debugPrint('KICK ${w.id} muzzle up ${(top * 3).round()} px of 1080');
      expect(top, greaterThan(360 * 0.03));
      for (var i = 0; i < 130; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect((c.muzzle - rest).distance, lessThan(4));
      if (shots != null) {
        c.startReload(w.reloadMs);
        await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: (w.reloadMs * .24).round())));
        await tester.pump(const Duration(milliseconds: 16));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.pump();
        await expectLater(find.byType(WeaponView), matchesGoldenFile('$shots/${w.id}_2.png'));
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('background sound follows the open screen and the switches', (tester) async {
    final b = Bgm.instance, home = Object(), room = Object(), game = Object();
    b.enter(home, Scene.menu);
    expect(Scene.training.inGame && Scene.battle.inGame && !Scene.room.inGame, true);
    b.enter(room, Scene.room);
    b.enter(game, Scene.battle);
    expect(b.wanted, Scene.battle);
    Settings.ambience = false;
    expect(b.wanted, null);
    Settings.ambience = true;
    b.leave(room); // closing order must not matter
    expect(b.wanted, Scene.battle);
    b.leave(game);
    expect(b.wanted, Scene.menu);
    Settings.music = false;
    expect(b.wanted, null);
    Settings.music = true;
    b.didChangeAppLifecycleState(AppLifecycleState.paused);
    expect(b.wanted, null);
    b.didChangeAppLifecycleState(AppLifecycleState.resumed);
    expect(b.wanted, Scene.menu);
    b.leave(home);
    await tester.pump(const Duration(seconds: 1));
  });
}
