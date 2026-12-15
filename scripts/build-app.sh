#!/bin/bash
# Builds dist/Lidrun.app (menu bar app + the lidrun CLI inside it) and dist/Lidrun.zip.
# Universal (Apple Silicon + Intel). Signed ad hoc; not notarized.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="$(grep -o 'lidrunVersion = "[^"]*"' Sources/LidrunCore/Models.swift | cut -d'"' -f2)"

ARCHS=(--arch arm64 --arch x86_64)
swift build -c release "${ARCHS[@]}" --product lidrun
swift build -c release "${ARCHS[@]}" --product LidrunMenu
BIN="$(swift build -c release "${ARCHS[@]}" --show-bin-path)"

# App icon, drawn by scripts/make-icon.swift.
ICONWORK=.build/icon
rm -rf "$ICONWORK" && mkdir -p "$ICONWORK"
swift scripts/make-icon.swift "$ICONWORK" >/dev/null
iconutil -c icns "$ICONWORK/AppIcon.iconset" -o "$ICONWORK/AppIcon.icns"

APP=dist/Lidrun.app
rm -rf "$APP" dist/Lidrun.zip
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/bin"
cp "$BIN/LidrunMenu" "$APP/Contents/MacOS/LidrunMenu"
cp "$BIN/lidrun" "$APP/Contents/Resources/bin/lidrun"
cp "$ICONWORK/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>com.lidrun.menu</string>
  <key>CFBundleName</key><string>Lidrun</string>
  <key>CFBundleDisplayName</key><string>Lidrun</string>
  <key>CFBundleExecutable</key><string>LidrunMenu</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${VERSION}</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>MIT License</string>
</dict>
</plist>
PLIST
codesign --force --sign - "$APP/Contents/Resources/bin/lidrun"
codesign --force --sign - "$APP"
(cd dist && ditto -c -k --keepParent Lidrun.app Lidrun.zip)
echo "built $APP and dist/Lidrun.zip ($VERSION, $(lipo -archs "$APP/Contents/MacOS/LidrunMenu"))"
