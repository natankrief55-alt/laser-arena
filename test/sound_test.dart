import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laser_arena/sfx.dart';

void main() {
  /// Calls to the phone during a second of frames after a burst of shots.
  Future<int> asked(WidgetTester tester, AudioPlayer Function() make) async {
    var n = 0;
    final m = tester.binding.defaultBinaryMessenger;
    m.setMockMethodCallHandler(const MethodChannel('xyz.luan/audioplayers.global'), (_) async => 1);
    m.setMockMethodCallHandler(const MethodChannel('xyz.luan/audioplayers'), (c) async {
      if (c.method == 'getCurrentPosition') n++;
      return c.method.startsWith('get') ? null : 1;
    });
    final p = make();
    await tester.pump();
    for (var i = 0; i < 5; i++) {
      // two shots at once on the same player
      p.stop();
      p.stop();
      p.resume();
      p.resume();
      await tester.pump(const Duration(milliseconds: 16));
    }
    n = 0;
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final out = n;
    p.positionUpdater = null;
    return out;
  }

  testWidgets('sounds leave nothing running behind them', (tester) async {
    final before = await asked(tester, AudioPlayer.new), now = await asked(tester, newPlayer);
    print('CALLS a second after five double shots: plain player $before, ours $now');
    expect(before, greaterThan(59)); // the fault this guards against
    expect(now, 0);
  });

  test('every player in the game is made the quiet way', () {
    for (final f in Directory('lib').listSync().whereType<File>()) {
      final n = RegExp(r'\bAudioPlayer\(\)').allMatches(f.readAsStringSync()).length;
      expect(n, f.path.endsWith('sfx.dart') ? 1 : 0, reason: f.path);
    }
  });
}
