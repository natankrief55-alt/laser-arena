#!/bin/bash
# Adds what the Swift packages cannot carry (ML Kit's pose model) and makes laser-live.ipa.
set -euo pipefail
APP=build/ios/iphoneos/Runner.app
V=9.0.3 # the google-mlkit-swiftpm version that google_mlkit_commons asks for
add() {
  curl -fsSL --retry 3 -o /tmp/b.zip "https://github.com/d-date/google-mlkit-swiftpm/releases/download/$V/$1.bundle.zip"
  echo "$2  /tmp/b.zip" | shasum -a 256 -c -
  unzip -qo /tmp/b.zip -d "$APP"
  [ -d "$APP/$1.bundle" ]
}
add MLKitPoseDetectionFastResources dd5cb8e739e2666a3b7ec59799eb06188189d55ad1890037981aa5a94e9dadb9
add MLKitPoseDetectionAccurateResources d340b39a727b51d78c036b7199b83913cab4b752ea4035c4f7ed09ddc2dbf086
add MLKitPoseDetectionCommonResources f7d97a24e5b27472e55013d7133c724f217b0bc25065fb59287ea94c7ea146ea
add MLKitXenoResources 19497565bc3aa35be2aafd4571b64cf001b6d8624768c3a8770af9db9f49ac40
find "$APP"/MLKit*.bundle -type f | xargs ls -l
find "$APP"/MLKitPoseDetectionFastResources.bundle -name '*.tflite' | grep -q .

plutil -p $APP/Info.plist | grep -E 'Usage|MinimumOS|BundleIdentifier|GAD|BundleVersion|Landscape'
lipo -archs $APP/Runner
rm -rf out && mkdir -p out/Payload && cp -R $APP out/Payload/
(cd out && zip -qry ../laser-live.ipa Payload)
ls -lh laser-live.ipa
