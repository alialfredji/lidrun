#!/bin/bash
# Builds dist/Lidrun.app: menu bar app + the lidrun CLI inside it. Signed ad hoc (local use).
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="$(grep -o 'lidrunVersion = "[^"]*"' Sources/LidrunCore/Models.swift | cut -d'"' -f2)"
swift build -c release --product lidrun
swift build -c release --product LidrunMenu
APP=dist/Lidrun.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/bin"
cp .build/release/LidrunMenu "$APP/Contents/MacOS/LidrunMenu"
cp .build/release/lidrun "$APP/Contents/Resources/bin/lidrun"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>com.lidrun.menu</string>
  <key>CFBundleName</key><string>Lidrun</string>
  <key>CFBundleDisplayName</key><string>Lidrun</string>
  <key>CFBundleExecutable</key><string>LidrunMenu</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${VERSION}</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$APP/Contents/Resources/bin/lidrun"
codesign --force --sign - "$APP"
echo "built $APP ($VERSION)"
