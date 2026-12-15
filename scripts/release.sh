#!/bin/bash
# Builds a signed, notarized Lidrun for the public: dist/Lidrun.zip (used by install.sh)
# and dist/Lidrun.dmg (the website's download button). Both are stapled, so they open
# offline without a warning.
#
# Needs, on the release Mac:
#   - the "Developer ID Application" certificate in the keychain
#   - a notarytool keychain profile:
#       xcrun notarytool store-credentials <profile> --apple-id … --team-id … --password <app-specific>
#
# Usage: scripts/release.sh            (defaults below)
#        LIDRUN_RELEASE_IDENTITY=… LIDRUN_NOTARY_PROFILE=… scripts/release.sh
set -euo pipefail
cd "$(dirname "$0")/.."
IDENTITY="${LIDRUN_RELEASE_IDENTITY:-Developer ID Application: goldenglow ab (63UWL8724Q)}"
PROFILE="${LIDRUN_NOTARY_PROFILE:-goldenglow-notary}"
APP=dist/Lidrun.app
WORK=.build/release-work
rm -rf "$WORK" && mkdir -p "$WORK"

notarize() {  # notarize <file>
  xcrun notarytool submit "$1" --keychain-profile "$PROFILE" --wait --output-format json > "$WORK/notary.json"
  python3 -c 'import json,sys; r=json.load(open(sys.argv[1])); print("notarization:", r.get("status"), r.get("id")); sys.exit(0 if r.get("status")=="Accepted" else 1)' "$WORK/notary.json" || {
    xcrun notarytool log "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["id"])' "$WORK/notary.json")" --keychain-profile "$PROFILE"; exit 1; }
}

LIDRUN_SIGN_IDENTITY="$IDENTITY" ./scripts/build-app.sh
codesign --verify --deep --strict --verbose=2 "$APP"

# 1. The app itself, then staple the ticket into it and re-zip.
ditto -c -k --keepParent "$APP" "$WORK/submit.zip"
notarize "$WORK/submit.zip"
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"
spctl --assess --type execute --verbose=2 "$APP"
rm -f dist/Lidrun.zip && (cd dist && ditto -c -k --keepParent Lidrun.app Lidrun.zip)

# 2. A disk image with an Applications shortcut, for the download button.
mkdir -p "$WORK/dmg" && ditto "$APP" "$WORK/dmg/Lidrun.app" && ln -s /Applications "$WORK/dmg/Applications"
rm -f dist/Lidrun.dmg
hdiutil create -volname Lidrun -srcfolder "$WORK/dmg" -ov -format UDZO dist/Lidrun.dmg >/dev/null
codesign --timestamp --sign "$IDENTITY" dist/Lidrun.dmg
notarize dist/Lidrun.dmg
xcrun stapler staple dist/Lidrun.dmg
xcrun stapler validate dist/Lidrun.dmg
spctl --assess --type open --context context:primary-signature --verbose=2 dist/Lidrun.dmg
(cd dist && shasum -a 256 Lidrun.zip Lidrun.dmg > SHA256SUMS.txt)
echo "release ready: dist/Lidrun.zip dist/Lidrun.dmg dist/SHA256SUMS.txt"
