import 'dart:math' as math;

import 'geo.dart';

enum Near { close, far, unknown }

/// Where a phone says it is. [ts]: when it was measured, by the server's clock.
class Spot {
  final double lat, lng, acc;
  final int ts;
  const Spot(this.lat, this.lng, this.acc, this.ts);
}

/// A live match is for people in the same place. The position never makes a
/// hit by itself; it only takes away hits that cannot be.
class Reach {
  /// As far as anybody may be hit, in metres, before the error of the GPS.
  static const limit = 100.0;

  /// The error is believed up to this, or a bad position would allow anything.
  static const slack = 100.0;

  /// Worse than this it is only "somewhere in this neighbourhood".
  static const vague = 200.0;

  /// A phone lying indoors may give no new position for a while.
  static const freshMs = 5 * 60 * 1000;

  static ({Near near, double metres}) between(Spot? a, Spot? b, int now) {
    if (a == null || b == null || !_usable(a, now) || !_usable(b, now)) return (near: Near.unknown, metres: 0);
    final d = Geo.distance(a.lat, a.lng, b.lat, b.lng);
    return (near: d <= limit + math.min(slack, a.acc + b.acc) ? Near.close : Near.far, metres: d);
  }

  static bool _usable(Spot s, int now) => s.acc <= vague && (now - s.ts).abs() < freshMs;
}

/// Why each shot counted or not, for play-tests. Newest last.
class ShotLog {
  static final List<String> lines = [];
  static void add(String s) {
    if (lines.isNotEmpty && lines.last.split('  ×').first == s) {
      final n = int.tryParse(lines.last.split('  ×').skip(1).firstOrNull ?? '') ?? 1;
      lines.last = '$s  ×${n + 1}';
    } else {
      lines.add(s);
    }
    if (lines.length > 6) lines.removeAt(0);
  }
}
