import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vibration/vibration.dart';

import 'honour.dart';
import 'i18n.dart';
import 'insights.dart';

/// Player preferences kept on the device.
class Settings {
  static bool vibration = true;
  static double volume = 1.0;
  static bool music = true; // menus and waiting room
  static bool ambience = true; // battle sounds during a game
  static double musicLevel = .6, ambienceLevel = .5;
  static bool soloCamera = true; // off: SOLO is played in a drawn place, to save the battery
  static double sfxLevel = 1; // shots and hits, under the main volume
  static double get effects => volume * sfxLevel;
  static bool lefty = false; // FIRE on the left
  static double buttonSize = 1, buttonAlpha = 1, buzz = 1;
  static bool share = false; // crash reports and usage numbers may be sent
  static bool speed = false; // numbers for play-tests
  static bool why = false; // why each shot counted or not, for play-tests
  static bool saver = false; // fewer moving things and frames
  static bool turned = true; // already knows that the gun can be turned
  static int laser = 0;
  static Color? legs, shoes; // their colours, from a photo
  static Color? shirt; // the shirt's real colour, from a photo; null: only the one picked from the list

  static int? _rgb(Color? c) => c == null ? null : c.toARGB32() & 0xFFFFFF;
  static int? get shirtRgb => _rgb(shirt);
  static int? get legsRgb => _rgb(legs);
  static int? get shoesRgb => _rgb(shoes);

  static void resetControls() {
    lefty = false;
    vibration = true;
    buttonSize = buttonAlpha = buzz = 1;
  }

  static Future<void> markTurned() async {
    turned = true;
    await (await SharedPreferences.getInstance()).setBool('turned', true);
  }
  static const laserColors = [Color(0xFFFF3B3B), Color(0xFF39FF88), Color(0xFF3BC9FF), Color(0xFFFFD23B), Color(0xFFD03BFF), Color(0xFFB4FF1E), Color(0xFFFF4F9A)];

  /// Colours from here on come only from a season pass.
  static const seasonLaser = 5;
  static List<String> get laserNames => [t('red'), t('green'), t('cyan'), t('yellow'), t('purple'), t('lime'), t('pink')];
  static Color get laserColor => laserColors[laser.clamp(0, laserColors.length - 1)];

  /// The frame of the player's card and the winner's celebration, both seen
  /// by everyone in the match. Empty: the plain one.
  static const frames = ['acid', 'gold'], wins = ['venom'];
  static String frame = '', win = '';

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    vibration = p.getBool('vib') ?? true;
    volume = p.getDouble('vol') ?? 1.0;
    music = p.getBool('music') ?? true;
    ambience = p.getBool('ambience') ?? true;
    musicLevel = p.getDouble('musicLevel') ?? .6;
    ambienceLevel = p.getDouble('ambienceLevel') ?? .5;
    soloCamera = p.getBool('soloCamera') ?? true;
    laser = p.getInt('laser') ?? 0;
    double d(String k, double or, double lo, double hi) => (p.getDouble(k) ?? or).clamp(lo, hi);
    sfxLevel = d('sfxLevel', 1, 0, 1);
    lefty = p.getBool('lefty') ?? false;
    buttonSize = d('buttonSize', 1, .8, 1.3);
    buttonAlpha = d('buttonAlpha', 1, .3, 1);
    buzz = d('buzz', 1, .2, 1);
    saver = p.getBool('saver') ?? false;
    speed = p.getBool('speed') ?? false;
    why = p.getBool('why') ?? false;
    share = p.getBool('share') ?? Insights.allowedAtFirst(Honour.country);
    turned = p.getBool('turned') ?? false;
    frame = p.getString('frame') ?? '';
    win = p.getString('win') ?? '';
    Color? worn(String k) => p.getInt(k) == null ? null : Color(0xFF000000 | p.getInt(k)!);
    shirt = worn('shirtRgb');
    legs = worn('legsRgb');
    shoes = worn('shoesRgb');
    // the sounds were mixed anew: levels chosen for the old mix no longer fit
    if (p.getInt('mix') != 2) {
      volume = 1;
      ambienceLevel = .5;
      await p.setInt('mix', 2);
      await save();
    }
    Buzz.init();
  }

  static Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('vib', vibration);
    await p.setDouble('vol', volume);
    await p.setBool('music', music);
    await p.setBool('ambience', ambience);
    await p.setDouble('musicLevel', musicLevel);
    await p.setDouble('ambienceLevel', ambienceLevel);
    await p.setBool('soloCamera', soloCamera);
    await p.setInt('laser', laser);
    await p.setDouble('sfxLevel', sfxLevel);
    await p.setBool('lefty', lefty);
    await p.setDouble('buttonSize', buttonSize);
    await p.setDouble('buttonAlpha', buttonAlpha);
    await p.setDouble('buzz', buzz);
    await p.setBool('saver', saver);
    await p.setBool('speed', speed);
    await p.setBool('why', why);
    await p.setBool('share', share);
    await p.setString('frame', frame);
    await p.setString('win', win);
    for (final (k, v) in [('shirtRgb', shirtRgb), ('legsRgb', legsRgb), ('shoesRgb', shoesRgb)]) {
      v == null ? await p.remove(k) : await p.setInt(k, v);
    }
  }
}

/// Phone vibration for shots: a real motor pulse where the phone supports
/// it, the system haptic otherwise.
class Buzz {
  static bool? _has;
  static bool? _amp;

  static void init() => _has == null ? _probe() : null;

  /// A sharp kick and a fading tail, shaped by the gun: (ms, strength) pairs.
  static const _guns = <String, List<(int, int)>>{
    'pistol': [(30, 255), (26, 110)],
    'rifle': [(32, 255), (18, 120)],
    'shotgun': [(62, 255), (50, 170), (60, 70)],
    'sniper': [(75, 255), (60, 180), (90, 80)],
  };

  static int _soft(int strength) => (strength * Settings.buzz).round().clamp(1, 255);

  static void _play(List<(int, int)> steps, VoidCallback fallback) {
    if (!Settings.vibration) return;
    if (_has != true) {
      if (_has == null) _probe();
      fallback();
      return;
    }
    try {
      if (_amp == true) {
        Vibration.vibrate(pattern: [0, for (final s in steps) s.$1], intensities: [0, for (final s in steps) _soft(s.$2)]);
      } else {
        Vibration.vibrate(duration: (steps.first.$1 * Settings.buzz).ceil());
      }
    } catch (_) {
      fallback();
    }
  }

  static void gun(String id) => _play(_guns[id]!, HapticFeedback.heavyImpact);

  /// A grenade going off.
  static void boom() => _play(const [(120, 255), (90, 200), (140, 120), (160, 50)], HapticFeedback.heavyImpact);

  /// Metal on metal: magazine, bolt, pump.
  static void click() => _play(const [(14, 150)], HapticFeedback.lightImpact);

  /// An enemy goes down: a double thud, just after the shot's own kick.
  static void kill() => Future.delayed(const Duration(milliseconds: 95), () => _play(const [(40, 255), (45, 1), (70, 210), (60, 80)], HapticFeedback.heavyImpact));

  static Future<void> _probe() async {
    try {
      _has = await Vibration.hasVibrator() == true;
      _amp = await Vibration.hasAmplitudeControl() == true;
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
          Vibration.vibrate(duration: heavy ? 70 : 35, amplitude: _soft(heavy ? 255 : 200));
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
        if (_amp == true) {
          Vibration.vibrate(pattern: [0, 70, 50, 120, 90], intensities: [0, _soft(255), 1, _soft(220), _soft(90)]);
        } else {
          Vibration.vibrate(pattern: [0, 60, 60, 120]);
        }
        return;
      }
    } catch (_) {}
    HapticFeedback.heavyImpact();
  }
}
