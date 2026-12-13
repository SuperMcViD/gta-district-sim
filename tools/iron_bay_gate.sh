#!/bin/bash
# Iron Bay startup gate (upgrade item 5).
# Runs the game headless and FAILS (exit 1) on any SCRIPT ERROR or Parse Error.
# No prompts, so AI patches can be checked the same way every time.
#
# Usage:  bash ~/gta-district-sim/tools/iron_bay_gate.sh            300 frames
#         bash ~/gta-district-sim/tools/iron_bay_gate.sh 1800       longer run (lets traffic reach signals)
#         bash ~/gta-district-sim/tools/iron_bay_gate.sh --import   re-import assets first
# Headless runs use a dummy renderer: they find script errors, not FPS or visual problems.
set -u
PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
GODOT_BIN="${GODOT_BIN:-/Applications/Godot.app/Contents/MacOS/Godot}"
DO_IMPORT=0
FRAMES=300
for a in "$@"; do
  case "$a" in
    --import) DO_IMPORT=1 ;;
    ''|*[!0-9]*) echo "Unknown argument: $a"; exit 2 ;;
    *) FRAMES="$a" ;;
  esac
done
if [ ! -x "$GODOT_BIN" ]; then
  echo "Godot not found at $GODOT_BIN (set GODOT_BIN)"; exit 2
fi
mkdir -p "$PROJECT_DIR/logs"
STAMP="$(date +%Y%m%d_%H%M%S)"
LOG="$PROJECT_DIR/logs/gate_$STAMP.log"
if [ "$DO_IMPORT" = 1 ]; then
  "$GODOT_BIN" --headless --path "$PROJECT_DIR" --import > "$PROJECT_DIR/logs/gate_import_$STAMP.log" 2>&1
fi
"$GODOT_BIN" --headless --path "$PROJECT_DIR" --quit-after "$FRAMES" > "$LOG" 2>&1
SCRIPT_N=$(grep -c "SCRIPT ERROR" "$LOG")
PARSE_N=$(grep -c "Parse Error" "$LOG")
echo "Iron Bay gate: $FRAMES frames | SCRIPT ERROR: $SCRIPT_N | Parse Error: $PARSE_N"
echo "Log: $LOG"
if [ "$SCRIPT_N" -gt 0 ] || [ "$PARSE_N" -gt 0 ]; then
  echo "Error sites (count, file:line):"
  grep -A2 "SCRIPT ERROR" "$LOG" | grep -oE "res://[^ )]+:[0-9]+" | sort | uniq -c | sort -rn | head -10
  echo "FAIL"
  exit 1
fi
echo "PASS"
exit 0
