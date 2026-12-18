#!/usr/bin/env zsh
set -euo pipefail
OUT_DIR="$HOME/gta-district-sim/benchmarks/$(date +%Y%m%d_%H%M%S)"
mkdir -p "$OUT_DIR"

GODOT_BIN="${GODOT_BIN:-/Applications/Godot.app/Contents/MacOS/Godot}"
PROJECT_DIR="$HOME/gta-district-sim"

{
  echo "timestamp=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  sysctl -n machdep.cpu.brand_string hw.memsize 2>/dev/null || true
  vm_stat | head -n 10
} > "$OUT_DIR/host_baseline.txt"

if [[ -x "$GODOT_BIN" ]]; then
  /usr/bin/time -l "$GODOT_BIN" --headless --path "$PROJECT_DIR" --quit > "$OUT_DIR/godot_headless.log" 2>&1 || true
else
  echo "Set GODOT_BIN to your Godot 4 CLI binary path." > "$OUT_DIR/godot_headless.log"
fi

ls -lh "$OUT_DIR"
afplay /System/Library/Sounds/Glass.aiff 2>/dev/null || true
osascript -e 'display notification "Iron Bay benchmark finished." with title "Iron Bay"' 2>/dev/null || true
