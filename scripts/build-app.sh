#!/bin/bash
# Builds dist/Lidrun.app (menu bar app + the lidrun CLI inside it) and dist/Lidrun.zip.
# Universal (Apple Silicon + Intel). Ad hoc by default; scripts/release.sh signs with a
# Developer ID and notarizes.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="$(grep -o 'lidrunVersion = "[^"]*"' Sources/LidrunCore/Models.swift | cut -d'"' -f2)"

ARCHS=(--arch arm64 --arch x86_64)
swift build -c release "${ARCHS[@]}" --product lidrun
swift build -c release "${ARCHS[@]}" --product LidrunMenu
BIN="$(swift build -c release "${ARCHS[@]}" --show-bin-path)"

# App icon: Resources/lidrun.icon (Icon Composer, Liquid Glass on macOS 26),
# compiled to Assets.car plus a flat lidrun.icns for macOS 14 and 15.
ICONWORK="$PWD/.build/icon"
rm -rf "$ICONWORK" && mkdir -p "$ICONWORK"
xcrun actool "$PWD/Resources/lidrun.icon" --compile "$ICONWORK" --app-icon lidrun --platform macosx \
  --minimum-deployment-target 14.0 --target-device mac \
  --output-partial-info-plist "$ICONWORK/icon.plist" >/dev/null

APP=dist/Lidrun.app
rm -rf "$APP" dist/Lidrun.zip
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/bin"
# SwiftPM stamps the binaries "built with the macOS 14 SDK", which makes macOS 26
# draw the app in its old compatibility look. Stamp the real SDK so it gets the
# current design (Liquid Glass). The minimum stays macOS 14.
SDK="$(xcrun --sdk macosx --show-sdk-version)"
for f in LidrunMenu lidrun; do
  xcrun vtool -set-build-version macos 14.0 "$SDK" -replace -output "$BIN/$f.stamped" "$BIN/$f"
done
cp "$BIN/LidrunMenu.stamped" "$APP/Contents/MacOS/LidrunMenu"
cp "$BIN/lidrun.stamped" "$APP/Contents/Resources/bin/lidrun"
cp "$ICONWORK/lidrun.icns" "$ICONWORK/Assets.car" "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>com.lidrun.menu</string>
  <key>CFBundleName</key><string>Lidrun</string>
  <key>CFBundleDisplayName</key><string>Lidrun</string>
  <key>CFBundleExecutable</key><string>LidrunMenu</string>
  <key>CFBundleIconFile</key><string>lidrun</string>
  <key>CFBundleIconName</key><string>lidrun</string>
  <key>NSAppleEventsUsageDescription</key><string>lidrun asks your terminal which tab an agent runs in, so it can take you straight there.</string>
  <key>CFBundleURLTypes</key><array><dict>
    <key>CFBundleURLName</key><string>com.lidrun.menu</string>
    <key>CFBundleURLSchemes</key><array><string>lidrun</string></array>
  </dict></array>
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
# Ad hoc by default. Set LIDRUN_SIGN_IDENTITY (e.g. "Apple Development: Your Name") for your own
# installs: macOS then keeps the Accessibility permission across updates.
SIGN_ID="${LIDRUN_SIGN_IDENTITY:--}"
SIGN_FLAGS=(--force --sign "$SIGN_ID")
if [[ "$SIGN_ID" == "Developer ID Application:"* ]]; then
  # Notarization needs the hardened runtime and a secure timestamp.
  SIGN_FLAGS+=(--options runtime --timestamp)
fi
codesign "${SIGN_FLAGS[@]}" "$APP/Contents/Resources/bin/lidrun"
codesign "${SIGN_FLAGS[@]}" --entitlements Resources/Lidrun.entitlements "$APP"
(cd dist && ditto -c -k --keepParent Lidrun.app Lidrun.zip)
echo "built $APP and dist/Lidrun.zip ($VERSION, $(lipo -archs "$APP/Contents/MacOS/LidrunMenu"))"
