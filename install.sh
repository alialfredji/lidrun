#!/bin/bash
# lidrun installer. Run:
#   curl -fsSL https://raw.githubusercontent.com/alialfredji/lidrun/main/install.sh | bash
#
# What it does:
#   1. downloads the latest Lidrun.zip from GitHub Releases
#   2. puts Lidrun.app in /Applications
#   3. opens it; the welcome window sets up the rest (one click, one password prompt)
set -euo pipefail

REPO="alialfredji/lidrun"
URL="${LIDRUN_ZIP_URL:-https://github.com/$REPO/releases/latest/download/Lidrun.zip}"
DEST="/Applications/Lidrun.app"

[ "$(uname -s)" = "Darwin" ] || { echo "lidrun only runs on macOS"; exit 1; }
MAJOR="$(sw_vers -productVersion | cut -d. -f1)"
[ "$MAJOR" -ge 14 ] || { echo "lidrun needs macOS 14 (Sonoma) or newer"; exit 1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "Downloading lidrun..."
curl -fL --progress-bar "$URL" -o "$TMP/Lidrun.zip"
ditto -x -k "$TMP/Lidrun.zip" "$TMP"
[ -d "$TMP/Lidrun.app" ] || { echo "download looks broken: no Lidrun.app inside"; exit 1; }

# Stop a running copy before replacing it.
pkill -x LidrunMenu 2>/dev/null || true

echo "Installing to $DEST..."
if [ -w /Applications ]; then
  rm -rf "$DEST" && ditto "$TMP/Lidrun.app" "$DEST"
else
  sudo rm -rf "$DEST" && sudo ditto "$TMP/Lidrun.app" "$DEST"
fi
xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true

CLI="$DEST/Contents/Resources/bin/lidrun"
# Already set up before? Then this is an update: refresh the service and hooks quietly.
if [ -f "$HOME/Library/LaunchAgents/com.lidrun.daemon.plist" ]; then
  echo "Updating..."
  "$CLI" setup >/dev/null
  if [ -f /Library/LaunchDaemons/com.lidrun.helper.plist ]; then
    echo "The lid-closed helper has an update. Open lidrun Settings > General to install it (asks for your password)."
  fi
fi

open "$DEST"
echo
echo "lidrun $("$CLI" version | awk '{print $2}') is installed. Look for the laptop icon in your menu bar."
