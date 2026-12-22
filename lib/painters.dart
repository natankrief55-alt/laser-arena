import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Thin corner brackets around detected players, mapped from camera-image
/// space to screen space with the same "cover" fit the preview uses.
class TargetsPainter extends CustomPainter {
  final List<Rect> people;
  final Rect? locked;
  final Size imageSize;
  final double zoom;

  TargetsPainter({required this.people, required this.locked, required this.imageSize, this.zoom = 1});

  @override
  void paint(Canvas canvas, Size size) {
    if (imageSize.isEmpty) return;
    final s = math.max(size.width / imageSize.width, size.height / imageSize.height);
    final ox = (size.width - imageSize.width * s) / 2;
    final oy = (size.height - imageSize.height * s) / 2;
    final c = size.center(Offset.zero);
    for (final r in people) {
      final on = r == locked;
      var rect = Rect.fromLTWH(ox + r.left * s, oy + r.top * s, r.width * s, r.height * s);
      // the camera zoom happens in the image stream too, so this is already in view space
      if (zoom != 1) {
        rect = Rect.fromCenter(center: c + (rect.center - c), width: rect.width, height: rect.height);
      }
      final p = Paint()
        ..color = on ? const Color(0xFFFF3B47) : const Color(0x99FFFFFF)
        ..strokeWidth = on ? 3 : 1.6
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.square;
      final x = rect.left, y = rect.top, w = rect.width, h = rect.height;
      final l = math.min(w, h) * 0.14;
      final path = Path()
        ..moveTo(x, y + l)..lineTo(x, y)..lineTo(x + l, y)
        ..moveTo(x + w - l, y)..lineTo(x + w, y)..lineTo(x + w, y + l)
        ..moveTo(x, y + h - l)..lineTo(x, y + h)..lineTo(x + l, y + h)
        ..moveTo(x + w - l, y + h)..lineTo(x + w, y + h)..lineTo(x + w, y + h - l);
      canvas.drawPath(path, p);
      if (on) {
        // enemy chevron above the head
        final tip = Offset(rect.center.dx, y - 10);
        final tri = Path()
          ..moveTo(tip.dx - 9, tip.dy - 12)
          ..lineTo(tip.dx + 9, tip.dy - 12)
          ..lineTo(tip.dx, tip.dy)
          ..close();
        canvas.drawPath(tri, Paint()..color = const Color(0xFFFF3B47));
      }
    }
  }

  @override
  bool shouldRepaint(covariant TargetsPainter old) => true;
}
