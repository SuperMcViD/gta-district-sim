#!/bin/bash
# Iron Bay Automated Playability, Car-Entry & Mini-Game QA Benchmark Runner.
# Usage:
#   bash ~/gta-district-sim/tools/iron_bay_qa_bench.sh             # headless fast run (~12s)
#   bash ~/gta-district-sim/tools/iron_bay_qa_bench.sh --windowed  # live Metal 4.0 GPU run
set -u
PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
GODOT_BIN="${GODOT_BIN:-/Applications/Godot.app/Contents/MacOS/Godot}"
HEADLESS="--headless"
for a in "$@"; do
  case "$a" in
    --windowed) HEADLESS="" ;;
    *) echo "Unknown arg: $a"; exit 2 ;;
  esac
done
mkdir -p "$PROJECT_DIR/logs"
STAMP="$(date +%Y%m%d_%H%M%S)"
LOG="$PROJECT_DIR/logs/qa_bench_$STAMP.log"
OUT_JSON="$PROJECT_DIR/logs/qa_bench_$STAMP.json"

if [ -n "$HEADLESS" ]; then
  "$GODOT_BIN" --headless --path "$PROJECT_DIR" -- --qa-bench "--qa-out=$OUT_JSON" > "$LOG" 2>&1
else
  "$GODOT_BIN" --path "$PROJECT_DIR" -- --qa-bench "--qa-out=$OUT_JSON" > "$LOG" 2>&1
fi
RC=$?
SCRIPT_ERR=$(grep -c "SCRIPT ERROR" "$LOG" || true)
PARSE_ERR=$(grep -c "Parse Error" "$LOG" || true)
MAT_ERR=$(grep -c 'Parameter "material" is null' "$LOG" || true)
LEAKS=$(grep -c "leaked at exit" "$LOG" || true)

grep -E "^QABENCH " "$LOG"
echo "RUNTIME AUDIT: script_err=$SCRIPT_ERR parse_err=$PARSE_ERR null_mat_err=$MAT_ERR leaks=$LEAKS"
echo "Log:  $LOG"
echo "JSON: $OUT_JSON"
if [ "$RC" -ne 0 ] || [ "$SCRIPT_ERR" -gt 0 ] || [ "$PARSE_ERR" -gt 0 ]; then
  echo "QA BENCH VERDICT: FAIL"
  exit 1
fi
echo "QA BENCH VERDICT: PASS"
exit 0
