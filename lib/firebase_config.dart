import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Firebase project "laser-arena-85348" (from google-services.json).
/// These are public client identifiers, not secrets; access is controlled
/// by the Realtime Database security rules.
FirebaseOptions get firebaseOptions {
  if (defaultTargetPlatform != TargetPlatform.iOS) return _android;
  // With another platform's app id the iPhone kit stops the whole game.
  if (_ios.appId.isEmpty) throw StateError('No iOS app in Firebase yet');
  return _ios;
}

/// From GoogleService-Info.plist: API_KEY and GOOGLE_APP_ID.
const _ios = FirebaseOptions(
  apiKey: '',
  appId: '',
  messagingSenderId: '280215958773',
  projectId: 'laser-arena-85348',
  databaseURL: 'https://laser-arena-85348-default-rtdb.europe-west1.firebasedatabase.app',
  storageBucket: 'laser-arena-85348.firebasestorage.app',
  iosBundleId: 'com.laserarena.laserlive',
);

const _android = FirebaseOptions(
  apiKey: 'AIzaSyAaVfXklxynrwv_ZFu-oW3mJic-E0zGcc4',
  appId: '1:280215958773:android:a0810113be0197a3e4c1bc',
  messagingSenderId: '280215958773',
  projectId: 'laser-arena-85348',
  databaseURL: 'https://laser-arena-85348-default-rtdb.europe-west1.firebasedatabase.app',
  storageBucket: 'laser-arena-85348.firebasestorage.app',
);
