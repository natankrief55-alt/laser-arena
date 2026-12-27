import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laser_arena/surround.dart';
import 'package:laser_arena/weapons.dart';
import 'package:laser_arena/who.dart';
import 'package:laser_arena/world.dart';

List<double> seen(Color c, [double light = 1, double warm = 0]) => [c.r * 255 * light + warm, c.g * 255 * light, c.b * 255 * light - warm].map((x) => x.clamp(0.0, 255.0)).toList();
Color shirt(String k) => shirtColors.firstWhere((c) => c.key == k).color;

void main() {
  final foe = Suspect('foe', shirt('red')), pal = Suspect('pal', shirt('blue'), ours: true);

  test('a shot at a friend never hurts an enemy', () {
    expect(Who.of(seen(shirt('blue')), [foe, pal]), (id: 'pal', sure: Sure.ours));
    expect(Who.of(seen(shirt('red')), [foe, pal]), (id: 'foe', sure: Sure.enemy));
  });

  test('in any light, with any two different shirts, never the wrong side', () {
    var clear = 0, all = 0, wrong = 0;
    for (final a in shirtColors) {
      for (final b in shirtColors) {
        if (a == b) continue;
        for (final light in [.5, .7, 1.0]) {
          for (final warm in [-12.0, 0.0, 12.0]) {
            final w = Who.of(seen(b.color, light, warm), [Suspect('foe', a.color), Suspect('pal', b.color, ours: true)]);
            final ok = Who.of(seen(a.color, light, warm), [Suspect('foe', a.color), Suspect('pal', b.color, ours: true)]);
            all++;
            if (w.sure == Sure.enemy) wrong++;
            if (w.sure == Sure.enemy) print('WRONG ${b.key} taken for ${a.key} light $light warm $warm');
            if (ok.sure == Sure.enemy) clear++;
          }
        }
      }
    }
    print('CLEAR $clear of $all');
    expect(wrong, 0);
    expect(clear / all, greaterThan(.7));
  });

  test('same shirts: decided by place, or by nobody', () {
    final r = shirt('red');
    expect(Who.of(seen(r), [Suspect('foe', r), Suspect('pal', r, ours: true)]).sure, Sure.unsure);
    expect(Who.of(seen(r), [Suspect('foe', r, off: .05), Suspect('pal', r, ours: true, off: .8)]).id, 'foe');
  });

  test('somebody already out is not another enemy', () {
    expect(Who.of(seen(shirt('green')), [foe, Suspect('dead', shirt('green'), out: true)]).sure, Sure.out);
    expect(Who.of(null, []).sure, Sure.nobody);
    expect(Who.of(null, [foe]).id, 'foe');
  });

  test('rivals in the same shirt are pointed out', () {
    final p = [(color: 1, team: 'A'), (color: 1, team: 'A'), (color: 2, team: 'B')];
    expect(Who.clashes(p, teams: true), isEmpty);
    expect(Who.clashes(p, teams: false), {1});
    expect(Who.clashes([...p, (color: 1, team: 'B')], teams: true), {1});
  });

  test('a point on the screen and its direction agree', () {
    const size = Size(780, 360);
    final a = 17 * math.pi / 180;
    final w = WorldView(size, const V3(1, 0, 0), V3(0, -math.sin(a), -math.cos(a)));
    for (final (y, e) in [(20.0, 5.0), (0.0, -12.0), (35.0, 9.0)]) {
      final p = w.project(y, e)!;
      final (yy, ee) = Surround.direction(w, p);
      expect(yy, closeTo(y, .01));
      expect(ee, closeTo(e, .01));
    }
  });

  testWidgets('the places fill the screen', (tester) async {
    tester.view.physicalSize = const Size(1560, 720);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    const size = Size(780, 360);
    final shader = (await tester.runAsync(SurroundPainter.load))!;
    for (var i = 0; i < Surround.names.length; i++) {
      final img = await tester.runAsync(() async => (await (await ui.instantiateImageCodec(File(Surround.asset(i)).readAsBytesSync())).getNextFrame()).image);
      for (final yaw in [0.0, 178.0]) {
        final y = yaw * math.pi / 180, key = GlobalKey();
        final v = WorldView(size, const V3(1, 0, 0), V3(0, -math.sin(y), -math.cos(y)));
        await tester.pumpWidget(RepaintBoundary(key: key, child: CustomPaint(size: size, painter: SurroundPainter(shader, img!, v), foregroundPainter: const MarkPainter([Mark.seen(Rect.fromLTWH(350, 120, 60, 150), 'DANI', enemy: true), Mark.seen(Rect.fromLTWH(560, 130, 50, 130), 'NOA', enemy: false), Mark.near(170, '~14m')]))));
        final dir = Platform.environment['RECOIL_SHOTS'];
        await tester.runAsync(() async {
          final out = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 1.5);
          final raw = (await out.toByteData())!;
          expect(raw.getUint8(raw.lengthInBytes ~/ 2) + raw.getUint8(raw.lengthInBytes ~/ 2 + 1), greaterThan(0));
          if (dir != null) File('$dir/place_${Surround.names[i]}_${yaw.round()}.png').writeAsBytesSync((await out.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
        });
      }
      img!.dispose();
    }
  });
}
