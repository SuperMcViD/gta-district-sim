#!/bin/bash
# Computes the next sequentially numbered .txt path in ~/Desktop/Terminal responses/.
# Usage: OUT_FILE="$(bash ~/gta-district-sim/tools/next_terminal_log.sh [tag])"
set -u
TAG="${1:-terminal_response}"
OUT_DIR="$HOME/Desktop/Terminal responses"
mkdir -p "$OUT_DIR" 2>/dev/null || exit 1
MAX_NUM=0
shopt -s nullglob
for f in "$OUT_DIR"/[0-9][0-9][0-9]_*.txt; do
  base="$(basename "$f")"
  num="${base%%_*}"
  num=$((10#$num))
  if (( num > MAX_NUM )); then
    MAX_NUM=$num
  fi
done
NEXT_NUM=$(printf "%03d" $((MAX_NUM + 1)))
STAMP="$(date +%Y-%m-%d_%H%M%S)"
echo "$OUT_DIR/${NEXT_NUM}_${TAG}_${STAMP}.txt"
