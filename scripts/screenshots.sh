#!/bin/bash
# Re-shoots docs/screenshots: the real menu panel, shown with demo data in its own window.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product LidrunMenu >/dev/null
OUT=docs/screenshots
mkdir -p "$OUT"
for scene in working waiting battery idle; do
  wid="$(mktemp)"
  .build/release/LidrunMenu --demo-window "$scene" > "$wid" & pid=$!
  for _ in $(seq 1 20); do [ -s "$wid" ] && break; sleep 0.3; done
  sleep 1
  screencapture -x -o -l "$(head -1 "$wid")" "$OUT/menu-$scene.png"
  kill "$pid"; rm -f "$wid"
  echo "wrote $OUT/menu-$scene.png"
done
