import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'drones.dart';
import 'hud.dart';
import 'soldiers.dart';
import 'world.dart';

/// Where a grenade held now would land in SOLO. [air]: bursts at a drone.
typedef Landing = ({double yaw, double elev, double dist, bool air, bool hot});

/// Metres a throw reaches with the phone tilted [elev] degrees: down at the
/// floor it lands right there, level about 13 m, raised a little 25 m.
double throwRange(double elev) {
  const eye = SoldierDrill.eye, knee = -12.0;
  double floor(double e) => eye / math.tan(-e * math.pi / 180);
  final d = elev < knee ? floor(elev) : floor(knee) * math.exp((elev - knee) * .055);
  return d.clamp(1.2, 25.0);
}

/// At the drone being pointed at, else as far as the phone is tilted. Nothing
/// pulls it toward a cover: the player alone decides how far.
Landing aimGrenade(WorldView view, {SoldierDrill? troop, DroneDrill? drill}) {
  if (drill != null) {
    Drone? near;
    var best = 6.0;
    for (final d in drill.drones) {
      final a = angleDiff(d.yaw, view.yaw).abs() + (d.elev - view.elev).abs();
      if (d.alive && a < best) {
        best = a;
        near = d;
      }
    }
    if (near != null) return (yaw: near.yaw, elev: near.elev, dist: near.dist, air: true, hot: true);
  }
  return floorLanding(view.yaw, throwRange(view.elev), troop: troop, drill: drill);
}

Landing floorLanding(double yaw, double dist, {SoldierDrill? troop, DroneDrill? drill}) {
  const deg = math.pi / 180;
  final elev = -math.atan(SoldierDrill.eye / dist) / deg;
  final hot = (troop?.blast(math.sin(yaw * deg) * dist, math.cos(yaw * deg) * dist).isNotEmpty ?? false) || (drill?.blast(yaw, elev, dist).isNotEmpty ?? false);
  return (yaw: yaw, elev: elev, dist: dist, air: false, hot: hot);
}

V3 landingPoint(Landing l) {
  const deg = math.pi / 180;
  final flat = l.air ? l.dist * math.cos(l.elev * deg) : l.dist;
  return V3(math.sin(l.yaw * deg) * flat, l.air ? l.dist * math.sin(l.elev * deg) : -SoldierDrill.eye, math.cos(l.yaw * deg) * flat);
}

/// The line the grenade will follow and the ring where it lands.
class ThrowPainter extends CustomPainter {
  final List<Offset?> line, ring;
  final bool hot; // someone is inside the blast
  final double clock, metres;
  const ThrowPainter({required this.metres, required this.line, required this.ring, required this.hot, required this.clock});

  factory ThrowPainter.room(WorldView view, Throw path, {required bool air, required bool hot, required double clock}) {
    final c = path.to, r = math.max(.32, c.length * .045); // still seen from afar
    return ThrowPainter(
      metres: air ? c.length : math.sqrt(c.x * c.x + c.z * c.z),
      line: [for (var i = 0; i <= 48; i++) view.point(path.at(i / 48))],
      ring: [
        for (var i = 0; i <= 32; i++)
          if (i * math.pi / 16 case final a)
            view.point(c + (air ? V3(math.cos(a) * math.cos(path.yaw * math.pi / 180), math.sin(a), -math.cos(a) * math.sin(path.yaw * math.pi / 180)) * r : V3(math.cos(a), 0, math.sin(a)) * r)),
      ],
      hot: hot,
      clock: clock,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final color = hot ? const Color(0xFFFF4A32) : kHudWhite;
    final path = Path();
    var pen = false;
    for (final p in line) {
      if (p == null) {
        pen = false;
        continue;
      }
      pen ? path.lineTo(p.dx, p.dy) : path.moveTo(p.dx, p.dy);
      pen = true;
    }
    Paint stroke(double w, Color c) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = w
      ..color = c;
    canvas.drawPath(path, stroke(2.4, const Color(0x40000000)));
    canvas.drawPath(path, stroke(.8, color.withValues(alpha: .4)));
    // dashes running toward the target
    for (final m in path.computeMetrics()) {
      for (var d = clock * 90 % 22 - 22; d < m.length; d += 22) {
        if (d + 11 > 0) canvas.drawPath(m.extractPath(math.max(0, d), d + 11), stroke(1.5, color));
      }
    }
    if (ring.any((p) => p == null)) return;
    var o = Path()..addPolygon([for (final p in ring) p!], true);
    final b = o.getBounds();
    // seen almost edge-on from afar: keep it open enough to read
    if (b.height < 8) o = Path()..addOval(Rect.fromCenter(center: b.center, width: b.width, height: 8));
    canvas.drawPath(o, Paint()..color = color.withValues(alpha: .12));
    canvas.drawPath(o, stroke(2.2, const Color(0x40000000)));
    canvas.drawPath(o, stroke(1.2, color));
    canvas.drawCircle(b.center, 1.8, Paint()..color = color);
    final label = TextPainter(
      text: TextSpan(text: '${metres.round()} m', style: teko(15, color: color).copyWith(shadows: const [Shadow(color: Color(0xCC000000), blurRadius: 4)])),
      textDirection: TextDirection.ltr,
    )..layout();
    label.paint(canvas, Offset(b.center.dx - label.width / 2, o.getBounds().bottom + 2));
    label.dispose();
  }

  @override
  bool shouldRepaint(covariant ThrowPainter old) => true;
}

/// Hold to aim, let go to throw. Sliding onto the X, or tapping it with the
/// other thumb, puts the grenade back.
class GrenadeButton extends StatefulWidget {
  final int count;
  final bool locked, ready, aiming;
  final Widget icon;
  final bool Function() onHold; // false when it cannot be thrown now
  final VoidCallback onThrow, onCancel, onTap;
  final bool mirror; // on the right side of the screen the X is to its left
  const GrenadeButton({super.key, this.mirror = false, required this.count, required this.locked, required this.ready, required this.aiming, required this.icon, required this.onHold, required this.onThrow, required this.onCancel, required this.onTap});

  /// A touch shorter than this is a slip, not a throw.
  static const slip = Duration(milliseconds: 200);
  static const box = Size(160, 60), x = Offset(128, 30), xMirror = Offset(-68, 30); // from the button's corner

  @override
  State<GrenadeButton> createState() => _GrenadeButtonState();
}

class _GrenadeButtonState extends State<GrenadeButton> {
  int? _finger;
  Duration _since = Duration.zero;
  bool _overX = false;

  void _drop() => setState(() {
        _finger = null;
        _overX = false;
      });

  void _cancel() {
    if (_finger == null) return;
    _drop();
    widget.onCancel();
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.aiming && _finger != null, m = widget.mirror, x = m ? GrenadeButton.xMirror : GrenadeButton.x, left = m ? 100.0 : 0.0;
    return SizedBox.fromSize(
      size: GrenadeButton.box,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned(
          left: left,
          top: 0,
          child: Listener(
            onPointerDown: (e) {
              if (_finger != null) return;
              if (widget.locked) {
                widget.onTap();
                return;
              }
              if (!widget.onHold()) return;
              setState(() => _finger = e.pointer);
              _since = e.timeStamp;
            },
            onPointerMove: (e) {
              if (e.pointer != _finger) return;
              final over = (e.localPosition - x).distance < 40;
              if (over != _overX) setState(() => _overX = over);
            },
            onPointerUp: (e) {
              if (e.pointer != _finger) return;
              if (_overX) return _cancel();
              if (e.timeStamp - _since < GrenadeButton.slip) {
                _cancel();
                widget.onTap();
                return;
              }
              _drop();
              widget.onThrow();
            },
            onPointerCancel: (e) => e.pointer == _finger ? _cancel() : null,
            child: Opacity(
              opacity: widget.ready || on ? 1 : .45,
              child: Container(
                width: 60,
                height: 60,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: on ? const Color(0x88FF4A32) : const Color(0x33000000),
                  border: Border.all(color: kHudWhite, width: 2),
                  boxShadow: const [BoxShadow(color: Color(0x44000000), blurRadius: 8)],
                ),
                child: widget.icon,
              ),
            ),
          ),
        ),
        Positioned(
          left: left + 42,
          top: -4,
          child: IgnorePointer(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(color: kHudGold, borderRadius: BorderRadius.circular(8)),
              child: widget.locked ? const Icon(Icons.lock, size: 13, color: Colors.black) : Text('${widget.count}', style: teko(13, color: Colors.black)),
            ),
          ),
        ),
        if (on)
          Positioned(
            left: left + x.dx - 28,
            top: x.dy - 28,
            child: Listener(
              onPointerDown: (_) => _cancel(),
              child: AnimatedScale(
                scale: _overX ? 1.2 : 1,
                duration: const Duration(milliseconds: 90),
                child: Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _overX ? const Color(0xFFD92B20) : const Color(0x99400808),
                    border: Border.all(color: kHudWhite, width: 2),
                  ),
                  child: const Icon(Icons.close, color: Colors.white, size: 30),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}
