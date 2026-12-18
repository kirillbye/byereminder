#!/bin/bash
set -euo pipefail
mkdir -p build/Payload
xcodebuild build -project ByeReminder.xcodeproj -scheme ByeReminder -configuration Release \
  -destination 'generic/platform=iOS' -sdk iphoneos -derivedDataPath build/device \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=NO CURRENT_PROJECT_VERSION="$GITHUB_RUN_NUMBER" | tee build/release.log
cd build
app=Payload/ByeReminder.app
ditto device/Build/Products/Release-iphoneos/ByeReminder.app "$app"
test -x "$app/ByeReminder"
test ! -f "$app/embedded.mobileprovision"
test ! -d "$app/PlugIns"
test "$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")" = com.byereminder.app
test "$(plutil -extract CFBundleVersion raw "$app/Info.plist")" = "$GITHUB_RUN_NUMBER"
lipo Payload/ByeReminder.app/ByeReminder -verify_arch arm64
ditto -c -k --keepParent --norsrc Payload ByeReminder.ipa
unzip -tq ByeReminder.ipa
python3 ../scripts/check_ipa.py ByeReminder.ipa
shasum -a 256 ByeReminder.ipa
