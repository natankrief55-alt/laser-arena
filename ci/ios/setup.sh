#!/bin/bash
# Makes the ios folder ready to build. Runs on a Mac (GitHub Actions), from the project folder.
set -euo pipefail
[ -d ios ] || flutter create --platforms=ios --org com.laserarena --project-name laser_arena .
rm -f test/widget_test.dart
cp ci/ios/AppDelegate.swift ios/Runner/AppDelegate.swift
sed -i '' 's/PRODUCT_BUNDLE_IDENTIFIER = com\.laserarena\.laserArena;/PRODUCT_BUNDLE_IDENTIFIER = com.laserarena.laserlive;/' ios/Runner.xcodeproj/project.pbxproj
grep -q 'com.laserarena.laserlive;' ios/Runner.xcodeproj/project.pbxproj

P=ios/Runner/Info.plist
put() { plutil -replace "$1" "-$2" "$3" $P; }
put CFBundleDisplayName string "Laser Live"
put NSCameraUsageDescription string "המצלמה היא הכוונת שלך. התמונה מעובדת רק בטלפון ולא נשלחת. / The camera is your gunsight. The picture stays on your phone."
put NSLocationWhenInUseUsageDescription string "במשחק עם חברים, המיקום עוזר לדעת על מי כיוונת. / In a match with friends, your location helps tell who you aimed at."
put NSMotionUsageDescription string "חיישני התנועה משאירים את האויבים במקום כשמזיזים את הטלפון. / Motion sensors keep enemies in place as you move the phone."
put NSUserTrackingUsageDescription string "כדי להציג פרסומות שמתאימות לך. / To show ads that suit you."
# Google's public sample app: the ad kit stops the game at once without an id
put GADApplicationIdentifier string "ca-app-pub-3940256099942544~1458002511"
# crash reports and statistics stay off until the game itself turns them on (Insights)
put FIREBASE_ANALYTICS_COLLECTION_ENABLED bool NO
put FirebaseCrashlyticsCollectionEnabled bool NO
put ITSAppUsesNonExemptEncryption bool NO
put UIRequiresFullScreen bool YES
put UIStatusBarHidden bool YES
# one way up only, the same as on Android: the top of the phone to the left
put UISupportedInterfaceOrientations json '["UIInterfaceOrientationLandscapeRight"]'
put "UISupportedInterfaceOrientations~ipad" json '["UIInterfaceOrientationLandscapeRight"]'
plutil -lint $P

for f in ios/Runner/Assets.xcassets/AppIcon.appiconset/*.png; do
  s=$(sips -g pixelWidth "$f" | awk '/pixelWidth/{print $2}')
  sips -z "$s" "$s" ci/android/store_icon_512.png --out "$f" >/dev/null
done

# older iPhones cannot play ogg; the workflow made m4a files of them on Linux
ls assets/music/*.m4a
[ "$(ls assets/music/*.m4a | wc -l)" -eq "$(ls assets/music/*.ogg | wc -l)" ]
rm assets/music/*.ogg

# ML Kit registers its classes and model by itself; without these the linker drops them
printf '\nOTHER_LDFLAGS = $(inherited) -ObjC -all_load\n' >> ios/Flutter/Release.xcconfig
