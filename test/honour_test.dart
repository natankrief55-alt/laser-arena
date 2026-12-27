import 'dart:io' as io;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laser_arena/game_screen.dart';
import 'package:laser_arena/honour.dart';
import 'package:laser_arena/i18n.dart';
import 'package:laser_arena/match.dart';
import 'package:laser_arena/progress.dart';
import 'package:laser_arena/victory.dart';
import 'package:shared_preferences/shared_preferences.dart';

final shots = io.Platform.environment['RECOIL_SHOTS'] ?? '';

Future<void> show(WidgetTester t, Widget w, {String name = '', Size size = const Size(2340, 1080), double dpr = 2.8, int ms = 2500}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = dpr;
  addTearDown(t.view.reset);
  await t.pumpWidget(RepaintBoundary(
      key: const ValueKey('shot'),
      child: MaterialApp(debugShowCheckedModeBanner: false, theme: ThemeData(brightness: Brightness.dark, fontFamily: 'Rubik'), builder: (_, c) => Directionality(textDirection: Lang.direction, child: c!), home: Material(color: const Color(0xFF2A3440), child: w))));
  await t.runAsync(() => Future.delayed(Duration(milliseconds: ms))); // the screens count real time
  await t.pump();
  if (shots.isEmpty || name.isEmpty) return;
  for (final e in find.byType(Image).evaluate()) {
    await t.runAsync(() => precacheImage((e.widget as Image).image, e));
  }
  await t.pump(const Duration(milliseconds: 50));
  final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
  await t.runAsync(() async => io.File('$shots/$name.png').writeAsBytesSync((await (await b.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List()));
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
    await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  setUp(() async {
    Lang.index.value = 0;
    SharedPreferences.setMockInitialValues({});
    await Honour.load();
  });

  test('revenge is only for the one who took me down last, and only once', () {
    final f = Feats();
    expect(f.kill('a', 'me', 'me').revenge, isFalse);
    f.kill('b', 'me', 'me');
    expect(f.owed('me'), 'b');
    expect(f.kill('me', 'a', 'me').revenge, isFalse);
    expect(f.kill('me', 'b', 'me'), (revenge: true, run: 2));
    expect((f.owed('me'), f.revenges), (null, 1));
    expect(f.kill('me', 'b', 'me').revenge, isFalse);
  });

  test('a run ends when its owner falls; others do not touch my numbers', () {
    final f = Feats();
    for (var i = 0; i < 4; i++) {
      f.kill('me', 'a', 'me');
    }
    f.kill('b', 'c', 'me');
    expect((f.mine.run, f.bestRun), (4, 4));
    f.kill('a', 'me', 'me');
    expect(f.kill('me', 'c', 'me').run, 1);
    expect(f.bestRun, 4);
    f.clear();
    expect((f.bestRun, f.revenges, f.owed('me')), (0, 0, null));
  });

  test('wins in a row are kept, broken by a loss, and nothing is won alone', () async {
    await Honour.ended(won: true, others: ['x', 'y']);
    await Honour.ended(won: true, others: ['y', 'z']);
    await Honour.ended(won: true, others: []);
    expect((Honour.streak, Honour.best, Honour.friends.join()), (2, 2, 'yzx'));
    await Honour.ended(won: false, others: ['x']);
    await Honour.load();
    expect((Honour.streak, Honour.best, Honour.friends.join()), (0, 2, 'xyz'));
  });

  test('a country is sorted by number, not by letters, and stays by itself', () {
    final l = [Honour.placed('IL', 9), Honour.placed('IL', 100), Honour.placed('IM', 1), Honour.placed('IL', 25)]..sort();
    expect(l.map((s) => int.parse(s.split('_')[1])), [9, 25, 100, 1]);
    expect(l.where((s) => s.compareTo('IL_') >= 0 && s.compareTo('IL_~') <= 0).length, 3);
  });

  test('players of older versions have no rank yet and are read all the same', () {
    final p = PlayerState.fromMap('a', {'name': 'x'});
    expect((p.xp, p.streak), (0, 0));
    expect(PlayerState.fromMap('a', {'xp': 5200, 'streak': 3}).streak, 3);
  });

  for (final (n, size, dpr) in [('s25', const Size(2340, 1080), 2.8), ('small', const Size(1600, 720), 2.2)]) {
    testWidgets('card, kill lines and victory fit: $n', (t) async {
      for (var l = 0; l < Lang.codes.length; l++) {
        Lang.index.value = l;
        await show(t, Center(child: PlayerCard(name: 'Maximilian the Great', gun: 'phoenix', frame: 'gold', xp: 61000, kills: 1240, wins: 88, matches: 190, best: 7, onSettings: () {})), size: size, dpr: dpr, ms: 5, name: l == 0 ? 'card_$n' : '');
        expect(t.takeException(), isNull, reason: 'card ${Lang.code}');
        await show(t, _end(), size: size, dpr: dpr, ms: 2200, name: l == 0 ? 'honours_$n' : '');
        expect(t.takeException(), isNull, reason: 'victory ${Lang.code}');
      }
      Lang.index.value = 0;
      await show(t, Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        const KillLine(from: 'Natan', to: 'Dana', weapon: 'PHOENIX', revenge: true, run: 4, mine: true),
        const SizedBox(height: 4),
        const KillLine(from: 'Omer', to: 'Noa', weapon: 'M4'),
        const SizedBox(height: 20),
        Row(mainAxisSize: MainAxisSize.min, children: [for (final x in [0, 1500, 5000, 12000, 25000, 50000, 100000]) RankBadge(x, size: 70)]),
      ])), size: size, dpr: dpr, ms: 5, name: 'lines_$n');
      expect(t.takeException(), isNull);
    });
  }

  test('every rank has its badge', () {
    for (var i = 0; i < Progress.ranks.length; i++) {
      expect(io.File(RankBadge.picture(i)).existsSync(), isTrue);
    }
  });
}

Widget _end() => VictoryScreen(
      won: true, headline: '', xpWon: 410, xp: 5200, coins: 18, seasonWon: 210, revenges: 2, run: 5, winRun: 3, asked: false, want: 0, all: 3, onRematch: () {}, onRoom: () {},
      players: [for (var i = 0; i < 6; i++) VictoryRow(name: ['Natan', 'Dana', 'Omer', 'Noa', 'Tal', 'Gil'][i], me: i == 0, onPodium: true, score: 9 - i, kills: 9 - i, hits: 40, deaths: 2, accuracy: 40, xp: [5200, 26000, 1600, 0, 0, 0][i])]);
