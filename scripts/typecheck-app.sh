#!/bin/sh
# Type-checks the app and Quick Action sources against the macOS SDK without Xcode
# (useful with only the Command Line Tools). The real build is done by Xcode/xcodebuild.
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PKG="$ROOT/Packages/GrosKit"
(cd "$PKG" && swift build >/dev/null)
B="$PKG/.build/arm64-apple-macosx/debug"
MAPS=""
for m in "$B"/*.build/module.modulemap; do MAPS="$MAPS -Xcc -fmodule-map-file=$m"; done
for i in $(find "$PKG/.build/checkouts" "$PKG/Sources" -type d -name include); do MAPS="$MAPS -Xcc -I$i"; done
SDK="$(xcrun --show-sdk-path)"
swiftc -typecheck -swift-version 5 -target arm64-apple-macos13.0 -sdk "$SDK" -I "$B/Modules" $MAPS \
  $(find "$ROOT/App" -name '*.swift')
echo "App OK"
swiftc -typecheck -swift-version 5 -target arm64-apple-macos13.0 -sdk "$SDK" -parse-as-library \
  "$ROOT/QuickActions/Shared/ActionRequestHandler.swift"
echo "Quick Action OK"
