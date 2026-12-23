import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vibration/vibration.dart';

/// Player preferences kept on the device.
class Settings {
  static bool vibration = true;
  static double volume = 1.0;
  static int laser = 0;
  static const laserColors = [Color(0xFFFF3B3B), Color(0xFF39FF88), Color(0xFF3BC9FF), Color(0xFFFFD23B), Color(0xFFD03BFF)];
  static const laserNames = ['אדום', 'ירוק', 'תכלת', 'צהוב', 'סגול'];
  static Color get laserColor => laserColors[laser.clamp(0, laserColors.length - 1)];

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    vibration = p.getBool('vib') ?? true;
    volume = p.getDouble('vol') ?? 1.0;
    laser = p.getInt('laser') ?? 0;
  }

  static Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('vib', vibration);
    await p.setDouble('vol', volume);
    await p.setInt('laser', laser);
  }
}

/// Phone vibration for shots: a real motor pulse where the phone supports
/// it, the system haptic otherwise.
class Buzz {
  static bool? _has;
  static bool? _amp;

  static Future<void> _probe() async {
    try {
      _has = await Vibration.hasVibrator() ?? false;
      _amp = await Vibration.hasAmplitudeControl() ?? false;
    } catch (_) {
      _has = false;
      _amp = false;
    }
  }

  static void shot({bool heavy = false}) {
    if (!Settings.vibration) return;
    if (_has == null) {
      _probe();
      HapticFeedback.heavyImpact();
      return;
    }
    if (_has == true) {
      try {
        if (_amp == true) {
          Vibration.vibrate(duration: heavy ? 70 : 35, amplitude: heavy ? 255 : 200);
        } else {
          Vibration.vibrate(duration: heavy ? 70 : 35);
        }
        return;
      } catch (_) {}
    }
    heavy ? HapticFeedback.heavyImpact() : HapticFeedback.mediumImpact();
  }

  static void hurt() {
    if (!Settings.vibration) return;
    try {
      if (_has == true) {
        Vibration.vibrate(pattern: [0, 60, 60, 120]);
        return;
      }
    } catch (_) {}
    HapticFeedback.heavyImpact();
  }
}
