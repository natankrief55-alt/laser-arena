import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'drones.dart' show drawEdgeMarker;
import 'light.dart';
import 'soldiers.dart';
import 'world.dart';

enum PropKind { post, hostage, medic }

/// Someone or something of ours in the room: the radio post, a hostage, the
/// medic. It stands [off] degrees from the middle of the fight, so it is never
/// behind the player's back.
class Prop {
  static const civClips = <String, (int, int)>{'fear': (0, 8), 'up': (8, 6), 'side': (14, 12), 'front': (26, 12)};
  static const civCols = 8, civW = 336.0, civH = 448.0, postW = 720.0, postH = 560.0;

  final PropKind kind;
  final String art; // file in assets/ops
  double off, dist, yaw = 0;
  double hp = 1; // 0..1
  double age = 0, t = 0, hitFlash = 0, gone = 0; // gone: 0..1 fading away
  String clip = 'fear';
  bool flip = false;
  Prop(this.kind, this.art, this.off, this.dist);

  bool get person => kind != PropKind.post;

  int get frame {
    final (from, n) = civClips[clip]!;
    final f = switch (clip) { 'fear' => t / 1.9 % 1, 'up' => (t / .55).clamp(0.0, .999), _ => t / .66 % 1 };
    return from + (f * n).floor().clamp(0, n - 1);
  }

  void play(String c) {
    if (clip == c) return;
    clip = c;
    t = 0;
  }

  Standing? place(WorldView v) => standAt(v, yaw, dist, person ? civW / civH * 2.16 : postW / postH * 2.16, 2.16, 1);

  /// Whether a shot at [p] lands on it.
  bool at(Offset p, WorldView v) {
    if (!person || gone > 0) return false;
    final pl = place(v);
    if (pl == null) return false;
    final m = pl.toMetres(p), tall = clip == 'fear' ? 1.24 : 1.72;
    return m.dy > 0 && m.dy < tall && m.dx.abs() < (m.dy > tall - .28 ? .13 : .23);
  }

  Offset? aimPoint(WorldView v) => place(v)?.fromMetres(Offset(0, person ? .8 : .7));

  void paint(Canvas canvas, Map<String, ui.Image> pics, WorldView v, Paint Function(double alpha, double least) brush) {
    final img = pics[art], p = place(v);
    if (img == null || p == null) return;
    final a = math.min((age / .6).clamp(0.0, 1.0), 1 - gone);
    if (a <= 0) return;
    canvas.save();
    canvas.translate(p.foot.dx, p.foot.dy);
    canvas.rotate(p.angle);
    if (person) footShadow(canvas, p.metre, .4 * a);
    if (flip) canvas.scale(-1, 1);
    final f = frame, src = person ? Rect.fromLTWH(f % civCols * civW, f ~/ civCols * civH, civW, civH) : const Rect.fromLTWH(0, 0, postW, postH);
    canvas.drawImageRect(img, src, p.rect, brush(a, .42));
    if (hitFlash > 0) canvas.drawImageRect(img, src, p.rect, Paint()..colorFilter = ColorFilter.mode(Color.fromRGBO(255, 70, 50, hitFlash * .55 * a), BlendMode.srcATop));
    canvas.restore();
    if (!person) _postLife(canvas, p, a);
  }

  /// The lamp on the mast, and smoke once the post is badly hit.
  void _postLife(Canvas canvas, Standing p, double a) {
    final lamp = p.fromMetres(const Offset(-.02, 1.95)), c = hp > .3 ? const Color(0xFF5BFF7A) : const Color(0xFFFF4A36);
    final beat = .45 + .55 * math.pow(math.sin(age * (hp > .3 ? 2.2 : 6)).abs(), 2), r = p.metre * .16;
    canvas.drawCircle(lamp, r, Paint()
      ..blendMode = BlendMode.plus
      ..shader = RadialGradient(colors: [c.withValues(alpha: beat * a), c.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: lamp, radius: r)));
    if (hp > .5) return;
    for (var i = 0; i < 5; i++) {
      final k = (age * .32 + i / 5) % 1, s = p.fromMetres(Offset(.45 + math.sin(i * 2.4 + k * 3) * .12 + k * .2, .7 + k * 1.3));
      canvas.drawCircle(s, p.metre * (.08 + .22 * k), Paint()
        ..color = Color.fromRGBO(52, 50, 48, (.5 - hp * .6).clamp(.12, .5) * (1 - k) * a)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, p.metre * .06));
    }
  }

  /// A green mark over our people, and how much is left of what is guarded.
  void mark(Canvas canvas, Size size, WorldView v, EdgeInsets keep) {
    if (gone > 0) return;
    final p = place(v);
    final top = p?.fromMetres(Offset(0, person ? (clip == 'fear' ? 1.42 : 1.92) : 2.12));
    if (top == null || top.dx < keep.left || top.dx > size.width - keep.right) {
      if (kind != PropKind.hostage) drawEdgeMarker(canvas, size, v, yaw, -4, keep, _green);
      return;
    }
    final a = (age / .6).clamp(0.0, 1.0);
    final w = math.max(34.0, p!.metre * .5), r = Rect.fromCenter(center: top, width: w, height: 4);
    if (kind == PropKind.hostage) {
      final h = Path()
        ..moveTo(top.dx - 6, top.dy - 6)
        ..lineTo(top.dx + 6, top.dy - 6)
        ..lineTo(top.dx, top.dy + 3)
        ..close();
      canvas.drawPath(h.shift(const Offset(0, 1.5)), Paint()..color = Color.fromRGBO(0, 0, 0, .4 * a));
      canvas.drawPath(h, Paint()..color = _green.withValues(alpha: a));
      return;
    }
    canvas.drawRect(r.inflate(1), Paint()..color = Color.fromRGBO(0, 0, 0, .55 * a));
    canvas.drawRect(Rect.fromLTWH(r.left, r.top, r.width * hp.clamp(0.0, 1.0), 4), Paint()..color = (hp > .3 ? _green : const Color(0xFFFF4A36)).withValues(alpha: a));
  }

  static const _green = Color(0xFF5BE37A);
}

/// Shared brush of the painters: the light of the room.
Paint roomBrush(double alpha, double least, RoomLight? light) => Paint()
  ..filterQuality = FilterQuality.medium
  ..colorFilter = light?.filter(least)
  ..color = Color.fromRGBO(255, 255, 255, alpha);

/// Motion blur when the phone turns. The whole room slides together, so one
/// blur does for all that is drawn in it: a blur for each picture, as it once
/// was, costs more than all the rest of the frame. [area] is where they are.
void smeared(Canvas canvas, Size size, Offset smear, Rect? area, void Function() draw) {
  final screen = (Offset.zero & size).inflate(30);
  if (smear.distance < 2 || area == null || !area.overlaps(screen)) return draw();
  canvas.saveLayer(
    area.intersect(screen),
    Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: math.min(9, smear.dx.abs() * .4), sigmaY: math.min(9, smear.dy.abs() * .4), tileMode: TileMode.decal),
  );
  draw();
  canvas.restore();
}

/// The soft shadow under someone's feet, around the current origin.
void footShadow(Canvas canvas, double metre, double strength) {
  final r = metre * .56;
  canvas.save();
  canvas.translate(0, -metre * .02);
  canvas.scale(1, .22);
  canvas.drawCircle(Offset.zero, r, Paint()
    ..shader = RadialGradient(colors: [Color.fromRGBO(0, 0, 0, strength), Color.fromRGBO(0, 0, 0, strength * .85), const Color(0x00000000)], stops: const [0, .5, 1])
        .createShader(Rect.fromCircle(center: Offset.zero, radius: r)));
  canvas.restore();
}
