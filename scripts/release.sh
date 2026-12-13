#!/bin/bash
# Builds, signs with Developer ID, notarizes and packages GrosConvert into a .dmg.
#
# One-time setup (see docs/DISTRIBUCION.md):
#   1. "Developer ID Application" certificate installed in the login keychain.
#   2. xcrun notarytool store-credentials grosconvert-notary \
#        --apple-id <your Apple ID> --team-id <TEAM_ID> --password <app-specific password>
#
# Usage:
#   TEAM_ID=ABCDE12345 ./scripts/release.sh
#   (optional) NOTARY_PROFILE=grosconvert-notary
set -euo pipefail

: "${TEAM_ID:?Set TEAM_ID to your 10-character Apple Developer Team ID}"
NOTARY_PROFILE="${NOTARY_PROFILE:-grosconvert-notary}"
IDENTITY="Developer ID Application"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$ROOT/build/release"
DIST="$ROOT/dist"
cd "$ROOT"

# Runs a step quietly, logging to build/release/<name>.log; shows the log tail if it fails.
quiet() {
  local name="$1"; shift
  "$@" > "$BUILD/$name.log" 2>&1 || { tail -n 40 "$BUILD/$name.log"; echo "Failed: see $BUILD/$name.log"; exit 1; }
}

VERSION="$(sed -n 's/^ *MARKETING_VERSION: *"\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' project.yml | head -1)"
echo "==> GrosConvert $VERSION (team $TEAM_ID)"

rm -rf "$BUILD"
mkdir -p "$BUILD" "$DIST"

echo "==> Generating project"
xcodegen generate --quiet

echo "==> Archiving (Release, hardened runtime, Developer ID)"
quiet archive xcodebuild -project GrosConvert.xcodeproj -scheme GrosConvert -configuration Release \
  -archivePath "$BUILD/GrosConvert.xcarchive" archive \
  DEVELOPMENT_TEAM="$TEAM_ID" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$IDENTITY" \
  OTHER_CODE_SIGN_FLAGS="--timestamp"

echo "==> Exporting"
sed "s/__TEAM_ID__/$TEAM_ID/" scripts/ExportOptions.plist > "$BUILD/ExportOptions.plist"
quiet export xcodebuild -exportArchive -archivePath "$BUILD/GrosConvert.xcarchive" \
  -exportPath "$BUILD/export" -exportOptionsPlist "$BUILD/ExportOptions.plist"
APP="$BUILD/export/GrosConvert.app"

echo "==> Verifying signature"
codesign --verify --deep --strict --verbose=2 "$APP"
codesign -d --entitlements - "$APP/Contents/PlugIns/"*.appex 2>/dev/null | grep -q app-sandbox \
  || { echo "Quick Action extensions must be sandboxed"; exit 1; }

echo "==> Notarizing the app"
ditto -c -k --keepParent "$APP" "$BUILD/GrosConvert.zip"
xcrun notarytool submit "$BUILD/GrosConvert.zip" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$APP"

echo "==> Building the disk image"
STAGE="$BUILD/dmg"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
DMG="$DIST/GrosConvert-$VERSION.dmg"
rm -f "$DMG"
hdiutil create -volname "GrosConvert" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
codesign --sign "$IDENTITY" --timestamp "$DMG"

echo "==> Notarizing the disk image"
xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$DMG"

echo "==> Gatekeeper check"
spctl -a -t exec -vv "$APP"
spctl -a -t open --context context:primary-signature -vv "$DMG"

# Same image under a fixed name: upload it to every release too, so
# releases/latest/download/GrosConvert.dmg always serves the newest version.
cp "$DMG" "$DIST/GrosConvert.dmg"
echo "Done: $DMG and $DIST/GrosConvert.dmg"
