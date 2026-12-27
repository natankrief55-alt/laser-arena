import 'dart:async';

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

import 'match.dart';
import 'settings.dart';

/// Crash reports and anonymous usage numbers, only while the player agrees
/// (Settings.share). Nothing here may ever disturb the game.
class Insights {
  static bool _up = false;

  /// Where the law asks for a yes first, nothing is sent until it is given.
  static const _askFirst = {
    'AT', 'BE', 'BG', 'HR', 'CY', 'CZ', 'DK', 'EE', 'FI', 'FR', 'DE', 'GR', 'HU', 'IE', 'IT', 'LV', 'LT', 'LU', 'MT', 'NL', 'PL', 'PT', 'RO', 'SK', 'SI', 'ES', 'SE', //
    'IS', 'LI', 'NO', 'GB', 'CH', 'BR',
  };
  static bool allowedAtFirst(String country) => country.isNotEmpty && !_askFirst.contains(country);

  static bool get _phone => !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  static Future<void> start() async {
    if (!_phone) return;
    final show = FlutterError.onError;
    FlutterError.onError = (e) {
      show?.call(e);
      if (_up) FirebaseCrashlytics.instance.recordFlutterError(e).catchError((_) {});
    };
    PlatformDispatcher.instance.onError = (e, s) {
      debugPrint('$e\n$s');
      if (_up) FirebaseCrashlytics.instance.recordError(e, s).catchError((_) {});
      return true;
    };
    await apply();
  }

  /// Follows the switch in the settings.
  static Future<void> apply() async {
    if (!_phone) return;
    try {
      await Net.app();
      final on = Settings.share;
      await FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(on && kReleaseMode);
      await FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(on);
      _up = on;
    } catch (_) {
      _up = false;
    }
  }

  /// Stands in for Firebase in tests.
  @visibleForTesting
  static void Function(String name, Map<String, Object> what)? spy;

  static void event(String name, [Map<String, Object> what = const {}]) {
    spy?.call(name, what);
    if (!_up) return;
    FirebaseAnalytics.instance.logEvent(name: name, parameters: what.isEmpty ? null : what).catchError((_) {});
  }

  /// The numbers of this phone start over.
  static Future<void> forget() async {
    if (!_up) return;
    try {
      await FirebaseAnalytics.instance.resetAnalyticsData();
      await FirebaseCrashlytics.instance.deleteUnsentReports();
    } catch (_) {}
  }
}
