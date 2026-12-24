import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laser_arena/i18n.dart';
import 'package:laser_arena/progress.dart';
import 'package:laser_arena/victory.dart';

VictoryRow row(String n, {bool me = false, bool up = true, int k = 5}) => VictoryRow(name: n, me: me, onPodium: up, score: k, kills: k, hits: k * 40, deaths: 3, accuracy: 40 + k);

VictoryScreen screen({bool won = true, int people = 3, bool asked = false, int want = 0, VoidCallback? again, VoidCallback? room, VoidCallback? now}) => VictoryScreen(
      won: won,
      headline: 'x',
      players: [for (var i = 0; i < people; i++) row(['Maximilian the Great', 'Dana', 'Omer', 'Noa', 'Tal', 'Gil', 'Roni', 'Shir'][i], me: won ? i == 0 : i == 1, k: 9 - i)],
      nemesis: 'Omer',
      xpWon: 410,
      xp: 1700,
      coins: 95,
      asked: asked,
      want: want,
      all: people,
      onRematch: again ?? () {},
      onRoom: room ?? () {},
      onStartNow: now,
    );

void main() {
  testWidgets('fits a small phone in every language, winning or losing', (t) async {
    addTearDown(t.view.reset);
    for (final s in const [Size(1600, 720), Size(2340, 1080)]) {
      t.view.physicalSize = s;
      t.view.devicePixelRatio = s.width / 800;
      for (var l = 0; l < Lang.codes.length; l++) {
        Lang.index.value = l;
        for (final won in [true, false]) {
          await t.pumpWidget(MaterialApp(home: Material(child: screen(won: won, people: 8, want: 2, now: () {}))));
          await t.pump(const Duration(seconds: 2));
          expect(t.takeException(), isNull, reason: '${Lang.code} $won $s');
          await t.pumpWidget(const SizedBox());
        }
      }
    }
    Lang.index.value = 1;
  });

  testWidgets('REMATCH and the way back work, and one asks only once', (t) async {
    t.view.physicalSize = const Size(2340, 1080);
    t.view.devicePixelRatio = 2.8;
    addTearDown(t.view.reset);
    Lang.index.value = 1;
    var again = 0, room = 0;
    await t.pumpWidget(MaterialApp(home: Material(child: screen(won: false, again: () => again++, room: () => room++))));
    await t.pump(const Duration(seconds: 2));
    await t.tap(find.text('REVENGE!'));
    await t.tap(find.text('Back to the room'));
    expect((again, room), (1, 1));
    await t.pumpWidget(MaterialApp(home: Material(child: screen(won: false, asked: true, want: 1, again: () => again++))));
    await t.pump();
    await t.tap(find.text('WAITING 1/3'));
    expect(again, 1);
    await t.pumpWidget(const SizedBox());
  });

  test('ranks go up in order', () {
    expect([0, 1499, 1500, 99999, 100000, 1 << 29].map(Progress.rankOf), [0, 0, 1, 5, 6, 6]);
    expect(Progress.toNext(750), .5);
    expect(Progress.toNext(1 << 29), 1);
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
    for (final (n, w) in [('win3', screen(want: 1)), ('lose2', screen(won: false, people: 2)), ('win1', screen(people: 1))]) {
      final key = GlobalKey();
      await t.pumpWidget(RepaintBoundary(key: key, child: MaterialApp(debugShowCheckedModeBanner: false, home: Material(child: w))));
      await t.runAsync(() async {
        for (final e in find.byType(Image).evaluate()) {
          await precacheImage((e.widget as Image).image, e);
        }
        await Future<void>.delayed(const Duration(milliseconds: 2100));
      });
      await t.pump(const Duration(milliseconds: 700));
      await t.runAsync(() async {
        final img = await (key.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage(pixelRatio: 1.9);
        File('${Platform.environment['RECOIL_SHOTS']}/victory_$n.png').writeAsBytesSync((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
      });
      await t.pumpWidget(const SizedBox());
    }
  });
}
