import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'world.dart';

/// A real place all around the player, for playing SOLO with the camera off:
/// far less work for the phone. The picture is a full turn wide and covers 45
/// degrees above and below level.
class Surround {
  static const names = ['depot', 'brick', 'garage', 'burnt', 'tunnel', 'roof'];
  static String asset(int i) => 'assets/places/${names[i % names.length]}.webp';

  static const _over = 30.0, _deg = math.pi / 180;

  /// Direction in the room of a point on the screen: yaw and elevation.
  static (double, double) direction(WorldView v, Offset p) {
    final d = V3((v.size.height / 2 - p.dy) / v.focal, -(p.dx - v.size.width / 2) / v.focal, -1).unit;
    return (math.atan2(d.dot(v.east), d.dot(v.north)) / _deg, math.asin(d.dot(v.up).clamp(-1.0, 1.0)) / _deg);
  }
}

class SurroundPainter extends CustomPainter {
  final ui.FragmentShader shader;
  final ui.Image image;
  final WorldView view;
  const SurroundPainter(this.shader, this.image, this.view);

  static Future<ui.FragmentShader> load() async => (await ui.FragmentProgram.fromAsset('shaders/place.frag')).fragmentShader();

  @override
  void paint(Canvas canvas, Size size) {
    var i = 0;
    for (final v in [
      size.width, size.height, view.focal,
      for (final a in [view.up, view.north, view.east]) ...[a.x, a.y, a.z],
      image.width.toDouble(), image.height.toDouble(),
    ]) {
      shader.setFloat(i++, v);
    }
    shader.setImageSampler(0, image);
    // a little over the edges, for the recoil's shaking
    canvas.drawRect((Offset.zero & size).inflate(Surround._over), Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(SurroundPainter old) => true;
}
