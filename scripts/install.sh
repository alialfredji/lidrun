#!/bin/bash
# Builds lidrun from source and installs it for the current user:
#   /Applications/Lidrun.app, background service, hooks, ~/.local/bin/lidrun, open at login.
# The lid-closed helper needs your admin password: it is refreshed only if already installed.
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/build-app.sh
DEST=/Applications/Lidrun.app
CLI="$DEST/Contents/Resources/bin/lidrun"
pkill -x LidrunMenu 2>/dev/null || true
rm -rf "$DEST"
ditto dist/Lidrun.app "$DEST"
"$CLI" setup
if [ -f /Library/LaunchDaemons/com.lidrun.helper.plist ]; then
  echo "helper is installed; refreshing it (admin prompt)"
  "$CLI" helper install
else
  echo "For lid-closed mode: open lidrun and click Install in the welcome window, or run: lidrun helper install"
fi
