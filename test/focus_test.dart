import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laser_arena/focus_mode.dart';
import 'package:laser_arena/home_screen.dart';
import 'package:laser_arena/i18n.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const ch = MethodChannel('laser_arena/focus');
  for (var lang = 0; lang < Lang.codes.length; lang++) {
    testWidgets('focus mode is asked once and follows the permission (${Lang.codes[lang]})', (tester) async {
      SharedPreferences.setMockInitialValues({'name': 'Test'});
      tester.view.physicalSize = const Size(2340, 1080);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      Lang.index.value = lang;
      var granted = false, wanted = false, asks = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, (c) async {
        if (c.method == 'granted') return granted;
        if (c.method == 'wanted') return wanted;
        if (c.method == 'set') wanted = c.arguments == true;
        if (c.method == 'ask') asks++;
        return null;
      });
      await FocusMode.load();
      expect(FocusMode.asked, false);
      await tester.pumpWidget(MaterialApp(builder: (_, c) => Directionality(textDirection: Lang.direction, child: c!), home: FocusMode.firstScreen()));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text(t('focus_ok')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(asks, 1);
      expect(find.byType(FocusScreen), findsOneWidget, reason: 'waits for the permission');
      granted = true; // switched on in the phone settings, back to the game
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(FocusMode.active, true);
      expect(asks, 1);
      await FocusMode.load();
      expect(FocusMode.asked, true);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 20));
    });
  }
}
