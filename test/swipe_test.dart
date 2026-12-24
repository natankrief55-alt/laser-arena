import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laser_arena/store_screen.dart';
import 'package:laser_arena/home_screen.dart';
import 'package:laser_arena/i18n.dart';
import 'package:laser_arena/turn_gun.dart';
import 'package:laser_arena/ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  for (var lang = 0; lang < Lang.codes.length; lang++) {
    testWidgets('pushing the lobby sideways moves between tabs (${Lang.codes[lang]})', (tester) async {
      final now = DateTime.now();
      SharedPreferences.setMockInitialValues({'name': 'Test', 'giftShown': '${now.year}-${now.month}-${now.day}', 'lang': Lang.codes[lang]});
      tester.view.physicalSize = const Size(2340, 1080);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      Lang.index.value = lang;
      await tester.pumpWidget(MaterialApp(builder: (_, c) => Directionality(textDirection: Lang.direction, child: c!), home: const HomeScreen()));
      Future<void> settle() async {
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      await settle();
      expect(find.text(t('play')), findsOneWidget);
      // a finger on the gun turns it and stays on the page
      await tester.fling(find.byKey(const ValueKey('turn')), const Offset(-250, 0), 1200);
      await settle();
      expect(find.text(t('play')), findsOneWidget);
      expect(tester.state<TurnGunState>(find.byType(TurnGun)).yaw, lessThan(-30));
      // next to it the page moves
      await tester.flingFrom(const Offset(390, 345), const Offset(-300, 0), 1200);
      await settle();
      expect(find.text(t('power')), findsOneWidget, reason: 'blasters');
      await tester.flingFrom(const Offset(250, 335), const Offset(300, 0), 1200);
      await settle();
      expect(find.text(t('play')), findsOneWidget);
      // the tab bar still works, and so does the way back
      await tester.tap(find.text(t('store')).first);
      await settle();
      expect(find.byType(StoreTab), findsOneWidget);
      await tester.tap(find.byIcon(Icons.chevron_left));
      await settle();
      expect(find.text(t('play')), findsOneWidget);
      // settings: a level slider for each background sound
      await tester.tap(find.byIcon(Icons.settings));
      await settle();
      await tester.tap(find.byIcon(Icons.volume_up));
      await settle();
      expect(find.byType(SoundRow), findsNWidgets(2));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 20));
    });
  }
}
