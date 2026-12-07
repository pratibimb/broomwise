#!/bin/bash
# Builds Broomwise.app in this folder and installs a copy to ~/Applications.
# Optional environment variables:
#   SIGN_IDENTITY  your own code-signing identity (default "-", ad-hoc, no certificate needed)
#   BUNDLE_ID      app identifier (default local.broomwise)
#   INSTALL=0      build only, do not copy to ~/Applications
#   UNIVERSAL=1    build for both Apple silicon and Intel
set -euo pipefail
cd "$(dirname "$0")"
APP="Broomwise.app"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
BUNDLE_ID="${BUNDLE_ID:-local.broomwise}"
ARGS=(-c release)
[ "${UNIVERSAL:-0}" = "1" ] && ARGS+=(--arch arm64 --arch x86_64)
swift build "${ARGS[@]}"
BIN="$(swift build "${ARGS[@]}" --show-bin-path)/Broomwise"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Broomwise"
# Drop local symbol paths (they contain your username).
strip -S "$APP/Contents/MacOS/Broomwise"

# Icon
TMP="$(mktemp -d)"
swift Resources/make_icon.swift "$TMP/icon.png"
mkdir "$TMP/AppIcon.iconset"
for s in 16 32 128 256 512; do
  sips -z $s $s "$TMP/icon.png" --out "$TMP/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$TMP/icon.png" --out "$TMP/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$TMP/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$TMP"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Broomwise</string>
  <key>CFBundleDisplayName</key><string>Broomwise</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>Broomwise</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0.2</string>
  <key>CFBundleVersion</key><string>3</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>Needed to list and remove login items.</string>
</dict></plist>
PLIST

# Hardened Runtime stops other processes injecting code to borrow this app's Full Disk Access.
TS=(); [ "$SIGN_IDENTITY" = "-" ] || TS=(--timestamp)
codesign --force --options runtime ${TS[@]+"${TS[@]}"} \
  --entitlements Resources/Broomwise.entitlements --sign "$SIGN_IDENTITY" "$APP"
codesign --verify --strict "$APP"

if [ "${INSTALL:-1}" = "1" ]; then
  mkdir -p ~/Applications
  rm -rf ~/Applications/"$APP"
  cp -R "$APP" ~/Applications/
  echo "Installed to ~/Applications"
fi
echo "Built: $PWD/$APP"
