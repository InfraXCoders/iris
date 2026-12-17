#!/bin/bash
# Builds the iPhone app as an .ipa file on this Mac. Run:  bash build_ipa.command
# Result: BMPCC-Control-iOS-v<version>-b<build>.ipa in this folder.
#
# Install it on an iPhone (no App Store):
#   - Apple Configurator (free, Mac App Store): plug in the phone, drag the .ipa onto it; or
#   - Xcode > Window > Devices and Simulators > select the phone > drag the .ipa into "Installed Apps".
# With a free Apple ID the app runs on phones that have been plugged into this Mac and opened in Xcode once,
# and stops opening after 7 days (build again). A tester's own phone: Sideloadly / AltStore with their Apple ID.
cd "$(dirname "$0")" || exit 1
mkdir -p logs
set -o pipefail

command -v xcodebuild >/dev/null || { echo "Xcode is missing. Install it from the App Store, open it once, then retry."; exit 1; }
if ! command -v xcodegen >/dev/null; then
  command -v brew >/dev/null || { echo "Install Homebrew first: https://brew.sh"; exit 1; }
  brew install xcodegen || exit 1
fi

# 1. Apple ID team (saved once in Config/Local.xcconfig)
TEAM="$(grep -E '^[[:space:]]*DEVELOPMENT_TEAM' Config/Local.xcconfig 2>/dev/null | head -1 | cut -d= -f2 | tr -d '[:space:]')"
if [ -z "$TEAM" ] || [ "$TEAM" = "ABCDE12345" ]; then
  echo "No Apple ID team saved yet."
  bash set_team.command || exit 1
  TEAM="$(grep -E '^[[:space:]]*DEVELOPMENT_TEAM' Config/Local.xcconfig | head -1 | cut -d= -f2 | tr -d '[:space:]')"
fi
echo "Team: $TEAM"

# 2. Version (same as the Android app) and the next iPhone build number
VERSION="$(grep '^versionName=' android/version.properties | cut -d= -f2 | tr -d '[:space:]')"
[ -n "$VERSION" ] || VERSION="1.0"
BUILD_FILE=Config/ios-build-number
BUILD="$(( $(cat "$BUILD_FILE" 2>/dev/null || echo 0) + 1 ))"
echo "$BUILD" > "$BUILD_FILE"
IPA="BMPCC-Control-iOS-v$VERSION-b$BUILD.ipa"

# 3. Project, archive, export
xcodegen generate > logs/2-xcodegen.log 2>&1 || { echo "xcodegen failed:"; cat logs/2-xcodegen.log; exit 1; }
ARCHIVE=".build/ipa/BMPCCControl.xcarchive"
EXPORT=".build/ipa/export"
rm -rf .build/ipa && mkdir -p .build/ipa
echo "Building version $VERSION (build $BUILD) for iPhone, a few minutes…"
if ! xcodebuild archive -project BMPCCControl.xcodeproj -scheme BMPCCControl-iOS -configuration Release \
     -destination "generic/platform=iOS" -archivePath "$ARCHIVE" -allowProvisioningUpdates \
     DEVELOPMENT_TEAM="$TEAM" CODE_SIGN_STYLE=Automatic \
     MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD" > logs/ipa-build.log 2>&1; then
  echo "BUILD FAILED. The important lines:"
  grep -E "error:|requires a provisioning|No profiles|No Account|device" logs/ipa-build.log | sort -u | head -30
  echo
  echo "If it is about signing or devices: open Xcode once with the iPhone plugged in (bash open_xcode.command, press Run),"
  echo "so Xcode registers the phone with your Apple ID. Full log: logs/ipa-build.log"
  exit 1
fi

cat > .build/ipa/ExportOptions.plist <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>development</string>
  <key>signingStyle</key><string>automatic</string>
  <key>teamID</key><string>$TEAM</string>
  <key>compileBitcode</key><false/>
  <key>stripSwiftSymbols</key><true/>
</dict></plist>
EOF

rm -f BMPCC-Control-iOS-v*.ipa
if xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$EXPORT" \
     -exportOptionsPlist .build/ipa/ExportOptions.plist -allowProvisioningUpdates >> logs/ipa-build.log 2>&1 \
   && [ -f "$EXPORT"/*.ipa ]; then
  cp "$EXPORT"/*.ipa "$IPA"
else
  # Fallback: pack the signed app from the archive (same signature, the way Xcode installs it).
  APP="$(ls -d "$ARCHIVE"/Products/Applications/*.app 2>/dev/null | head -1)"
  [ -n "$APP" ] || { echo "No app in the archive. Full log: logs/ipa-build.log"; exit 1; }
  echo "(Export step failed, packing the signed app from the archive instead.)"
  mkdir -p .build/ipa/pack/Payload
  cp -R "$APP" .build/ipa/pack/Payload/
  (cd .build/ipa/pack && zip -qry "../../../$IPA" Payload) || exit 1
fi

echo
echo "BUILD OK: $(pwd)/$IPA"
echo "In the app, the home screen shows: v$VERSION · build $BUILD"
echo "Install: Apple Configurator, or Xcode > Window > Devices and Simulators > drag the .ipa onto your iPhone."
codesign -d --entitlements - "$ARCHIVE"/Products/Applications/*.app 2>/dev/null | grep -q get-task-allow \
  && echo "Signed for development with team $TEAM (runs 7 days with a free Apple ID)."
open -R "$IPA" 2>/dev/null
exit 0
