import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laser_arena/shot_fx.dart';

void main() {
  const size = Size(832, 384);
  Future<ByteData> draw(CustomPainter p) async {
    final r = ui.PictureRecorder();
    p.paint(Canvas(r), size);
    return (await (await r.endRecording().toImage(832, 384)).toByteData())!;
  }

  testWidgets('the hit blink leaves the middle of the screen clear', (t) async {
    await t.runAsync(() async {
      final b = await draw(const HurtPainter(.55));
      int alpha(int x, int y) => b.getUint8((y * 832 + x) * 4 + 3);
      expect(alpha(416, 192), 0);
      expect(alpha(150, 192), 0);
      expect(alpha(416, 80), 0);
      expect(alpha(2, 2), greaterThan(100));
      expect(alpha(2, 192), inInclusiveRange(20, 90));
    });
  });

  testWidgets('a laser starts softly, not with a cut', (t) async {
    await t.runAsync(() async {
      final beam = Beam(const Offset(100, 192), const Offset(700, 192), color: const Color(0xFFFF2E2E));
      await Future<void>.delayed(const Duration(milliseconds: 52));
      final b = await draw(ShotPainter([beam], []));
      int alpha(int x, int y) => b.getUint8((y * 832 + x) * 4 + 3);
      final head = [for (var x = 690; x < 704; x++) alpha(x, 192)].reduce((a, b) => a > b ? a : b);
      expect(head, greaterThan(120));
      expect(alpha(400, 230), 0, reason: 'a thin thread');
      // no jump between neighbours along the tail
      for (var x = 90; x < 400; x++) {
        expect((alpha(x + 1, 192) - alpha(x, 192)).abs(), lessThan(40));
      }
    });
  });

  testWidgets('picture of the lasers', skip: !Platform.environment.containsKey('RECOIL_SHOTS'), (t) async {
    await t.runAsync(() async {
      final bg = (await (await ui.instantiateImageCodec(File('tmp/play23/p2.png').readAsBytesSync())).getNextFrame()).image;
      final r = ui.PictureRecorder(), c = Canvas(r)..scale(1.8);
      for (var i = 0; i < 3; i++) {
        final beams = [
          Beam(const Offset(412, 225), const Offset(416, 192), color: const Color(0xFFFF2E2E)),
          Beam(const Offset(412, 225), const Offset(250, 90), color: const Color(0xFF2E8BFF)),
          Beam(const Offset(560, 150), const Offset(440, 400), color: const Color(0xFFFF2E2E), width: 1.4, incoming: true),
          Beam(const Offset(560, 150), const Offset(915, 250), color: const Color(0xFFFF2E2E), width: 1.1, incoming: true),
        ];
        await Future<void>.delayed(Duration(milliseconds: [35, 70, 110][i]));
        c.save();
        c.translate(0, i * 384);
        c.clipRect(Offset.zero & size);
        c.drawImageRect(bg, Rect.fromLTWH(0, 0, bg.width * 1.0, bg.height * 1.0), Offset.zero & size, Paint());
        if (i == 1) c.drawRect(const Rect.fromLTWH(0, 0, 832, 384), Paint()..color = const Color(0xB0E8E8E0));
        ShotPainter(beams, const []).paint(c, size);
        if (i == 0) const HurtPainter(.55).paint(c, size);
        c.restore();
      }
      final img = await r.endRecording().toImage(1498, 2074);
      File('${Platform.environment['RECOIL_SHOTS']}/lasers.png').writeAsBytesSync((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
    });
  });
}
