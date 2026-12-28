import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'hud.dart';
import 'weapons.dart';

/// Someone who may be the person in the picture. Our own people and those
/// already out stand in the field too: leaving them out of the question is how
/// a shot at a friend ends up hurting an enemy.
class Suspect {
  final String id;
  final bool ours, out;
  final Color shirt;
  final Color? legs, shoes; // when they were photographed

  /// How far from where the phone points their own phone says they are: 0 right
  /// there, 1 at the edge of what is possible. Null: not known.
  final double? off;
  const Suspect(this.id, this.shirt, {this.ours = false, this.out = false, this.off, this.legs, this.shoes});
  bool get enemy => !ours && !out;
}

typedef _Low = ({List<double>? legs, List<double>? shoes});

enum Sure { enemy, ours, out, unsure, nobody }

class Who {
  /// How much better an enemy must fit than anybody else standing around.
  static const margin = .10;

  static double colourGap(List<double> a, Color c) {
    final b = [c.r * 255, c.g * 255, c.b * 255];
    final sa = a[0] + a[1] + a[2] + 1, sb = b[0] + b[1] + b[2] + 1;
    double sq(int i) => math.pow(a[i] / sa - b[i] / sb, 2).toDouble();
    // in the dark a hint of colour says little
    final trust = (math.min(sa, sb) / 150).clamp(.15, 1.0);
    return math.sqrt(sq(0) + sq(1) + sq(2)) * 600 * trust + (sa - sb).abs() / 6;
  }

  /// Shirts that look the same in another light: grey, and white or black.
  static bool alike(Color a, Color b) {
    bool plain(Color c) => math.max(c.r, math.max(c.g, c.b)) - math.min(c.r, math.min(c.g, c.b)) < .05;
    bool grey(Color c) => plain(c) && c.g > .25 && c.g < .75;
    return a == b || (plain(a) && plain(b) && (grey(a) || grey(b)));
  }

  /// Two real colours that only a stronger or weaker light sets apart.
  static bool _close(Color a, Color b) {
    double sum(Color c) => c.r + c.g + c.b + .004;
    double sq(double x, double y) => math.pow(x / sum(a) - y / sum(b), 2).toDouble();
    return alike(a, b) || math.sqrt(sq(a.r, b.r) + sq(a.g, b.g) + sq(a.b, b.b)) * 600 < 30;
  }

  static double _place(Suspect s) => (s.off ?? .5) * .3;
  static double _colour(List<double>? shirt, Suspect s) => (shirt == null ? .5 : (colourGap(shirt, s.shirt) / 250).clamp(0.0, 1.0)) * .7;
  // the legs say half as much as the shirt: often in the shade, or hidden.
  // Shoes are a few points of the picture, on a floor that colours them.
  static double _part(List<double>? seen, Color? worn, double share) => seen == null || worn == null ? 0 : (colourGap(seen, worn) / 250).clamp(0.0, 1.0) * share;
  static double _low(_Low l, Suspect s) => _part(l.legs, s.legs, .35) + _part(l.shoes, s.shoes, .14);
  static double _misfit(List<double>? shirt, _Low low, Suspect s) => _place(s) + _colour(shirt, s) + _low(low, s);

  /// How much better [a] fits than [b].
  static double _better(List<double>? shirt, _Low low, Suspect a, Suspect b) =>
      _place(b) -
      _place(a) +
      (_close(a.shirt, b.shirt) ? 0 : _colour(shirt, b) - _colour(shirt, a)) +
      (low.legs == null || _close(a.legs!, b.legs!) ? 0 : _part(low.legs, b.legs, .35) - _part(low.legs, a.legs, .35)) +
      (low.shoes == null || _close(a.shoes!, b.shoes!) ? 0 : _part(low.shoes, b.shoes, .14) - _part(low.shoes, a.shoes, .14));

  /// Who the person wearing [shirt] is. An enemy is named only when nobody of
  /// ours, and nobody already out, fits about as well.
  /// The [legs] and [shoes] count only when everybody's are known, or those who gave none would gain.
  static ({String? id, Sure sure}) of(List<double>? shirt, Iterable<Suspect> all, {List<double>? legs, List<double>? shoes}) {
    if (all.isEmpty) return (id: null, sure: Sure.nobody);
    final low = (legs: all.any((s) => s.legs == null) ? null : legs, shoes: all.any((s) => s.shoes == null) ? null : shoes);
    Suspect? foe, other;
    var foeFit = 9.0, otherFit = 9.0;
    for (final s in all) {
      final m = _misfit(shirt, low, s);
      if (s.enemy && m < foeFit) {
        foe = s;
        foeFit = m;
      } else if (!s.enemy && m < otherFit) {
        other = s;
        otherFit = m;
      }
    }
    if (foe != null && all.every((s) => s.enemy || _better(shirt, low, foe!, s) >= margin)) return (id: foe.id, sure: Sure.enemy);
    if (other != null && (foe == null || otherFit + margin <= foeFit)) return (id: other.id, sure: other.ours ? Sure.ours : Sure.out);
    return (id: null, sure: Sure.unsure);
  }

  /// Rivals who chose the same shirt colour cannot be told apart by it.
  /// [seen]: their real colours, in the same order, when known.
  static Set<int> clashes(Iterable<({int color, String team})> players, {required bool teams, List<Color>? seen}) {
    final l = players.toList(), out = <int>{};
    for (var i = 0; i < l.length; i++) {
      for (var j = i + 1; j < l.length; j++) {
        if (teams && l[i].team == l[j].team) continue;
        final a = seen?[i] ?? shirtColors[l[i].color].color, b = seen?[j] ?? shirtColors[l[j].color].color;
        if (alike(a, b) || (seen != null && colourGap([a.r * 255, a.g * 255, a.b * 255], b) < 22)) out.addAll([l[i].color, l[j].color]);
      }
    }
    return out;
  }
}

/// Someone marked on the screen: a frame around the body when the camera sees
/// them, or only a sign over the place where their phone says they are.
class Mark {
  final Rect? body;
  final double x; // for a sign without a body
  final bool enemy;
  final String text;
  const Mark.seen(Rect this.body, this.text, {required this.enemy}) : x = 0;
  const Mark.near(this.x, this.text)
      : body = null,
        enemy = true;
}

class MarkPainter extends CustomPainter {
  final List<Mark> marks;
  const MarkPainter(this.marks);

  @override
  void paint(Canvas canvas, Size size) {
    for (final m in marks) {
      final col = m.enemy ? kHudRed : const Color(0xFF5FE3A1), b = m.body;
      if (b != null) {
        final r = b.inflate(6), l = (r.shortestSide * .22).clamp(8.0, 26.0);
        final p = Path();
        for (final (c, dx, dy) in [(r.topLeft, 1, 1), (r.topRight, -1, 1), (r.bottomLeft, 1, -1), (r.bottomRight, -1, -1)]) {
          p
            ..moveTo(c.dx + l * dx, c.dy)
            ..lineTo(c.dx, c.dy)
            ..lineTo(c.dx, c.dy + l * dy);
        }
        final line = Paint()..style = PaintingStyle.stroke;
        canvas.drawPath(p, line..color = const Color(0x88000000)..strokeWidth = 4);
        canvas.drawPath(p, line..color = col..strokeWidth = 2);
        _text(canvas, size, m.text, Offset(r.center.dx, r.top - 20), col);
      } else {
        final y = size.height * .30, x = m.x.clamp(20.0, size.width - 20);
        final p = Path()
          ..moveTo(x - 9, y)
          ..lineTo(x + 9, y)
          ..lineTo(x, y + 10)
          ..close();
        canvas.drawPath(p, Paint()..color = col.withValues(alpha: .85));
        _text(canvas, size, m.text, Offset(x, y - 20), col);
      }
    }
  }

  void _text(Canvas canvas, Size size, String s, Offset at, Color c) {
    final t = TextPainter(
      text: TextSpan(text: s, style: rubik(12, color: c, w: FontWeight.w700).copyWith(shadows: const [Shadow(blurRadius: 4, color: Colors.black)])),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: 160);
    t.paint(canvas, Offset((at.dx - t.width / 2).clamp(4.0, math.max(4.0, size.width - t.width - 4)), math.max(4, at.dy)));
    t.dispose();
  }

  @override
  bool shouldRepaint(MarkPainter old) => true;
}
