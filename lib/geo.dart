import 'dart:async';
import 'dart:math' as math;

import 'package:firebase_database/firebase_database.dart';
import 'package:geolocator/geolocator.dart';

/// Shares this phone's GPS position with the room, about once a second.
class GeoTracker {
  final DatabaseReference meRef;
  StreamSubscription<Position>? _sub;
  Position? last;
  DateTime _lastSent = DateTime.fromMillisecondsSinceEpoch(0);
  String status = '';

  GeoTracker(this.meRef);

  Future<void> start() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        status = 'GPS כבוי';
        return;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        status = 'אין הרשאת מיקום';
        return;
      }
      _sub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.best, distanceFilter: 0),
      ).listen((p) {
        last = p;
        final now = DateTime.now();
        if (now.difference(_lastSent).inMilliseconds >= 900) {
          _lastSent = now;
          meRef.child('loc').set({
            'lat': p.latitude,
            'lng': p.longitude,
            'acc': p.accuracy,
            'ts': ServerValue.timestamp,
          });
        }
      }, onError: (_) => status = 'שגיאת GPS');
    } catch (_) {
      status = 'שגיאת GPS';
    }
  }

  void stop() {
    _sub?.cancel();
    meRef.child('loc').remove();
  }
}

class Geo {
  static const _r = 6371000.0;
  static double _rad(double d) => d * math.pi / 180;

  /// Distance in metres between two lat/lng points.
  static double distance(double lat1, double lng1, double lat2, double lng2) {
    final dLat = _rad(lat2 - lat1), dLng = _rad(lng2 - lng1);
    final a = math.pow(math.sin(dLat / 2), 2) + math.cos(_rad(lat1)) * math.cos(_rad(lat2)) * math.pow(math.sin(dLng / 2), 2);
    return 2 * _r * math.asin(math.min(1, math.sqrt(a)));
  }

  /// Compass bearing (0 = north, clockwise, degrees) from point 1 to point 2.
  static double bearing(double lat1, double lng1, double lat2, double lng2) {
    final y = math.sin(_rad(lng2 - lng1)) * math.cos(_rad(lat2));
    final x = math.cos(_rad(lat1)) * math.sin(_rad(lat2)) - math.sin(_rad(lat1)) * math.cos(_rad(lat2)) * math.cos(_rad(lng2 - lng1));
    return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
  }

  /// The point [dist] metres from (lat, lng) along compass [bearingDeg].
  static (double, double) destination(double lat, double lng, double bearingDeg, double dist) {
    final d = dist / _r, b = _rad(bearingDeg), p1 = _rad(lat), l1 = _rad(lng);
    final p2 = math.asin(math.sin(p1) * math.cos(d) + math.cos(p1) * math.sin(d) * math.cos(b));
    final l2 = l1 + math.atan2(math.sin(b) * math.sin(d) * math.cos(p1), math.cos(d) - math.sin(p1) * math.sin(p2));
    return (p2 * 180 / math.pi, l2 * 180 / math.pi);
  }

  /// Smallest signed difference a - b in degrees, -180..180.
  static double angleDiff(double a, double b) {
    var d = (a - b) % 360;
    if (d > 180) d -= 360;
    if (d < -180) d += 360;
    return d;
  }
}
