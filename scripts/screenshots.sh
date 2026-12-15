#!/bin/bash
# Re-shoots docs/screenshots: the real views (panel, settings, welcome) with demo data.
# Needs dist/Lidrun.app (scripts/build-app.sh) so the app icon shows.
set -euo pipefail
cd "$(dirname "$0")/.."
[ -d dist/Lidrun.app ] || ./scripts/build-app.sh
BIN=dist/Lidrun.app/Contents/MacOS/LidrunMenu
OUT=docs/screenshots
mkdir -p "$OUT"

shoot() { # scene file [appearance]
  local wid; wid="$(mktemp)"
  LIDRUN_DEMO_APPEARANCE="${3:-light}" "$BIN" --demo-window "$1" > "$wid" & local pid=$!
  for _ in $(seq 1 30); do [ -s "$wid" ] && break; sleep 0.3; done
  sleep 1.2
  screencapture -x -l "$(head -1 "$wid")" "$OUT/$2.png"
  kill "$pid" 2>/dev/null || true; rm -f "$wid"
  echo "wrote $OUT/$2.png"
}

for scene in working waiting battery idle always; do shoot "$scene" "menu-$scene"; done
shoot working menu-working-dark dark
for page in general agents safety about; do shoot "settings-$page" "settings-$page"; done
shoot welcome welcome
# The README icon, rendered the way macOS 26 draws it.
ICTOOL="$(xcode-select -p)/../Applications/Icon Composer.app/Contents/Executables/ictool"
"$ICTOOL" Resources/lidrun.icon --export-image --output-file docs/icon.png --platform macOS \
  --rendition Default --width 512 --height 512 --scale 2 >/dev/null && echo "wrote docs/icon.png"
