#!/bin/bash
# Iron Bay deterministic windowed benchmark runner (Top 100 #5 & #6).
# Usage:
#   bash ~/gta-district-sim/tools/iron_bay_bench.sh              # full scene CSV benchmark
#   bash ~/gta-district-sim/tools/iron_bay_bench.sh --no-trees   # hides rendered city trees (A/B budget test)
#   bash ~/gta-district-sim/tools/iron_bay_bench.sh --route=expanded --traffic=16
#   bash ~/gta-district-sim/tools/iron_bay_bench.sh --sec=8      # custom flight duration
set -u
PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
GODOT_BIN="${GODOT_BIN:-/Applications/Godot.app/Contents/MacOS/Godot}"
if [ ! -x "$GODOT_BIN" ]; then
  echo "Godot not found at $GODOT_BIN (set GODOT_BIN)"
  exit 2
fi
mkdir -p "$PROJECT_DIR/logs"
USER_ARGS=("--bench")
for a in "$@"; do
  case "$a" in
    --no-trees) USER_ARGS+=("--bench-no-trees") ;;
    --route=*) USER_ARGS+=("--bench-route=${a#--route=}") ;;
    --traffic=*) USER_ARGS+=("--bench-traffic=${a#--traffic=}") ;;
    --sec=*) USER_ARGS+=("--bench-sec=${a#--sec=}") ;;
    --out=*) USER_ARGS+=("--bench-out=${a#--out=}") ;;
    *) USER_ARGS+=("$a") ;;
  esac
done
STAMP="$(date +%Y%m%d_%H%M%S)"
LOG="$PROJECT_DIR/logs/bench_run_$STAMP.log"
"$GODOT_BIN" --path "$PROJECT_DIR" -- "${USER_ARGS[@]}" > "$LOG" 2>&1
RC=$?
TERM_LOG="$(bash "$PROJECT_DIR/tools/next_terminal_log.sh" iron_bay_bench 2>/dev/null || true)"
if [ -n "$TERM_LOG" ]; then
  {
    grep -E "BenchKit|BENCH SUMMARY|IronBayBench" "$LOG"
    echo "Log: $LOG"
  } | tee "$TERM_LOG"
  echo "Saved terminal response: $TERM_LOG"
else
  grep -E "BenchKit|BENCH SUMMARY|IronBayBench" "$LOG"
  echo "Log: $LOG"
fi
exit "$RC"
