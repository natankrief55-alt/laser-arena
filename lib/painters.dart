import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Corner brackets around detected players, mapped from camera-image space
/// to screen space with the same "cover" fit the preview uses.
class TargetsPainter extends CustomPainter {
  final List<Rect> people;
  final Rect? locked;
  final Size imageSize;

  TargetsPainter({required this.people, required this.locked, required this.imageSize});

  @override
  void paint(Canvas canvas, Size size) {
    if (imageSize.isEmpty) return;
    final s = math.max(size.width / imageSize.width, size.height / imageSize.height);
    final ox = (size.width - imageSize.width * s) / 2;
    final oy = (size.height - imageSize.height * s) / 2;
    for (final r in people) {
      final on = r == locked;
      final p = Paint()
        ..color = on ? const Color(0xFFFF2E63) : const Color(0xAA00E5FF)
        ..strokeWidth = on ? 4 : 2
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      final x = ox + r.left * s, y = oy + r.top * s, w = r.width * s, h = r.height * s;
      final l = math.min(w, h) * 0.18;
      final path = Path()
        ..moveTo(x, y + l)..lineTo(x, y)..lineTo(x + l, y)
        ..moveTo(x + w - l, y)..lineTo(x + w, y)..lineTo(x + w, y + l)
        ..moveTo(x, y + h - l)..lineTo(x, y + h)..lineTo(x + l, y + h)
        ..moveTo(x + w - l, y + h)..lineTo(x + w, y + h)..lineTo(x + w, y + h - l);
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(covariant TargetsPainter old) => true;
}

class CrosshairPainter extends CustomPainter {
  final bool locked;
  CrosshairPainter(this.locked);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final p = Paint()
      ..color = locked ? const Color(0xFFFF2E63) : Colors.white
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final r = size.width / 2;
    canvas.drawCircle(c, r * 0.4, p..strokeWidth = 2);
    p.strokeWidth = 3;
    canvas.drawLine(c.translate(0, -r), c.translate(0, -r * 0.55), p);
    canvas.drawLine(c.translate(0, r), c.translate(0, r * 0.55), p);
    canvas.drawLine(c.translate(-r, 0), c.translate(-r * 0.55, 0), p);
    canvas.drawLine(c.translate(r, 0), c.translate(r * 0.55, 0), p);
    canvas.drawCircle(c, 3, Paint()..color = const Color(0xFFFF2E63));
  }

  @override
  bool shouldRepaint(covariant CrosshairPainter old) => old.locked != locked;
}

class HitMarkerPainter extends CustomPainter {
  final Color color;
  HitMarkerPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    final w = size.width, h = size.height;
    canvas.drawLine(Offset(w * .1, h * .1), Offset(w * .33, h * .33), p);
    canvas.drawLine(Offset(w * .9, h * .1), Offset(w * .67, h * .33), p);
    canvas.drawLine(Offset(w * .1, h * .9), Offset(w * .33, h * .67), p);
    canvas.drawLine(Offset(w * .9, h * .9), Offset(w * .67, h * .67), p);
  }

  @override
  bool shouldRepaint(covariant HitMarkerPainter old) => old.color != color;
}

/// Stylised sci-fi blasters (original designs), drawn in a 300x260 box.
class GunPainter extends CustomPainter {
  final String id;
  final Color glow;
  GunPainter(this.id, this.glow);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 300, size.height / 260);
    final body = Paint()..color = const Color(0xFF1A222D);
    final edge = Paint()
      ..color = glow
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeJoin = StrokeJoin.round;
    final neon = Paint()..color = glow;
    final shadow = Paint()
      ..color = Colors.black54
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14);

    Path p;
    switch (id) {
      case 'rifle':
        p = Path()
          ..moveTo(20, 110)..lineTo(250, 110)..lineTo(280, 124)..lineTo(280, 150)..lineTo(200, 150)
          ..lineTo(186, 180)..lineTo(196, 240)..lineTo(144, 240)..lineTo(136, 182)..lineTo(96, 176)
          ..lineTo(80, 240)..lineTo(32, 240)..lineTo(44, 166)..lineTo(20, 156)..close();
        break;
      case 'shotgun':
        p = Path()
          ..moveTo(10, 116)..lineTo(270, 116)..lineTo(290, 126)..lineTo(290, 156)..lineTo(170, 156)
          ..lineTo(150, 182)..lineTo(168, 252)..lineTo(110, 252)..lineTo(96, 182)..lineTo(48, 170)
          ..lineTo(24, 230)..lineTo(0, 230)..lineTo(16, 148)..close();
        break;
      case 'sniper':
        p = Path()
          ..moveTo(0, 120)..lineTo(280, 120)..lineTo(300, 128)..lineTo(300, 148)..lineTo(190, 148)
          ..lineTo(174, 178)..lineTo(184, 248)..lineTo(134, 248)..lineTo(126, 182)..lineTo(66, 174)
          ..lineTo(46, 244)..lineTo(10, 244)..lineTo(24, 160)..close();
        break;
      default:
        p = Path()
          ..moveTo(70, 120)..lineTo(240, 120)..lineTo(256, 138)..lineTo(256, 162)..lineTo(170, 162)
          ..lineTo(158, 184)..lineTo(176, 256)..lineTo(114, 256)..lineTo(100, 182)..lineTo(70, 172)..close();
    }
    canvas.drawPath(p.shift(const Offset(6, 10)), shadow);
    canvas.drawPath(p, body);
    canvas.drawPath(p, edge);

    switch (id) {
      case 'rifle':
        canvas.drawRRect(RRect.fromLTRBR(40, 122, 240, 130, const Radius.circular(4)), neon);
        final sight = RRect.fromLTRBR(110, 84, 190, 106, const Radius.circular(8));
        canvas.drawRRect(sight, Paint()..color = const Color(0xFF243142));
        canvas.drawRRect(sight, edge..strokeWidth = 3);
        break;
      case 'shotgun':
        canvas.drawRRect(RRect.fromLTRBR(30, 128, 250, 140, const Radius.circular(6)), neon);
        canvas.drawRRect(RRect.fromLTRBR(40, 148, 150, 158, const Radius.circular(5)), Paint()..color = const Color(0xFF6B4A22));
        break;
      case 'sniper':
        final scope = RRect.fromLTRBR(80, 76, 210, 106, const Radius.circular(14));
        canvas.drawRRect(scope, Paint()..color = const Color(0xFF243142));
        canvas.drawRRect(scope, edge..strokeWidth = 3);
        canvas.drawCircle(const Offset(210, 91), 12, Paint()..color = glow.withValues(alpha: .7));
        canvas.drawRRect(RRect.fromLTRBR(20, 130, 260, 136, const Radius.circular(3)), neon);
        break;
      default:
        canvas.drawRRect(RRect.fromLTRBR(90, 132, 230, 142, const Radius.circular(5)), neon);
    }
    canvas.drawCircle(Offset(id == 'pistol' ? 246 : 272, 140), 7, Paint()..color = const Color(0xFFFF2E63));
  }

  @override
  bool shouldRepaint(covariant GunPainter old) => old.id != id;
}
