#!/bin/bash
# Assemble XaryNative.app from source/main.swift + runtime/.
# Requires Xcode command line tools (swiftc, codesign). Apple silicon only for now:
# runtime/xray is an arm64 binary, so the bundle will not run on Intel.
set -euo pipefail
cd "$(dirname "$0")" || exit 1

APP="build/XaryNative.app"
BIN="$APP/Contents/MacOS/Xary"
RES="$APP/Contents/Resources"

command -v swiftc >/dev/null || { echo "swiftc not found — install Xcode command line tools"; exit 1; }
[ -f runtime/xray ] || { echo "runtime/xray missing — restore it from the Release asset"; exit 1; }

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$RES"

echo "==> compiling main.swift"
swiftc -O -framework AppKit -o "$BIN" source/main.swift

echo "==> Info.plist"
cat >"$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Xary</string>
  <key>CFBundleDisplayName</key><string>Xary</string>
  <key>CFBundleExecutable</key><string>Xary</string>
  <key>CFBundleIdentifier</key><string>com.xary.app</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict></plist>
PLIST

echo "==> runtime"
cp -R runtime "$RES/runtime"
chmod +x "$RES/runtime/xray"
# optional icon: iconutil -c icns AppIcon.iconset -o "$RES/AppIcon.icns"
if [ -f runtime/AppIcon.icns ]; then cp runtime/AppIcon.icns "$RES/AppIcon.icns"; fi

echo "==> ad-hoc sign"
codesign --force --deep --sign - "$APP" 2>/dev/null || echo "   (codesign failed — fine for local use)"

# user-level login-environment sync helper (ChatGPT desktop app proxy env)
SYNC="build/XaryProxySync"
if [ -f source/Sync.swift ]; then
  echo "==> compiling Sync.swift"
  swiftc -swift-version 5 -o "$SYNC" source/Sync.swift
  "$SYNC" --selftest
fi

echo
echo "built: $APP"
[ -f "$SYNC" ] && echo "built: $SYNC"
echo "install: xattr -dr com.apple.quarantine $APP && open $APP"
