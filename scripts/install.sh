#!/bin/bash
# Builds and installs lidrun for the current user.
#   - /Applications/Lidrun.app (menu bar app, starts at login)
#   - ~/.local/bin/lidrun (CLI link)
#   - background service (LaunchAgent com.lidrun.daemon)
#   - hooks for Claude Code and Codex (configs backed up first)
# The lid-closed helper needs your admin password, so it is a separate step: lidrun helper install
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/build-app.sh
DEST=/Applications/Lidrun.app
CLI="$DEST/Contents/Resources/bin/lidrun"
pkill -f "$DEST/Contents/MacOS/LidrunMenu" 2>/dev/null || true
rm -rf "$DEST"
cp -R dist/Lidrun.app "$DEST"
mkdir -p "$HOME/.local/bin"
ln -sf "$CLI" "$HOME/.local/bin/lidrun"
"$CLI" daemon install
"$CLI" install
"$CLI" menu install
# A running helper keeps the old binary; refresh it if it is installed.
if [ -f /Library/LaunchDaemons/com.lidrun.helper.plist ]; then
  echo "helper is installed; refreshing it (admin prompt)"
  "$CLI" helper install
fi
echo
echo "lidrun installed. Restart running Claude Code and Codex sessions so they load the hooks."
[ -f /Library/LaunchDaemons/com.lidrun.helper.plist ] || echo "For lid-closed mode run: lidrun helper install"
