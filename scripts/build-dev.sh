#!/bin/bash
# Development build: regenerates the Xcode project, builds Debug (ad-hoc signed, no Apple
# account needed) and copies the app to build/dev/GrosConvert.app.
# Pass --run to (re)launch it and register its Quick Actions.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
xcodegen generate --quiet
xcodebuild -project GrosConvert.xcodeproj -scheme GrosConvert -configuration Debug \
  -derivedDataPath build/DerivedData build > build/dev-build.log 2>&1 \
  || { grep -E "error:|warning: .*(App|QuickActions)/" build/dev-build.log | head -40; echo "Build failed: build/dev-build.log"; exit 1; }
mkdir -p build/dev
rm -rf build/dev/GrosConvert.app
cp -R build/DerivedData/Build/Products/Debug/GrosConvert.app build/dev/
echo "Built build/dev/GrosConvert.app"
if [[ "${1:-}" == "--run" ]]; then
  pkill -x GrosConvert || true
  pluginkit -a build/dev/GrosConvert.app/Contents/PlugIns/*.appex
  open build/dev/GrosConvert.app
fi
