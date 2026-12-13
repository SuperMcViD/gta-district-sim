#!/bin/zsh
# Iron Bay launcher (Dec 11 2026): Godot 4.8 headless error check, then play the slice.
# Usage:  zsh ~/gta-district-sim/run_iron_bay.sh          (check + play)
#         zsh ~/gta-district-sim/run_iron_bay.sh --editor (check + open editor, press F5 there)
set -u
PROJECT_DIR="$HOME/gta-district-sim"
GODOT="${GODOT_BIN:-/Applications/Godot.app/Contents/MacOS/Godot}"
mkdir -p "$PROJECT_DIR/logs"
LOG="$PROJECT_DIR/logs/headless_check_$(date +%Y%m%d_%H%M%S).log"

echo "Iron Bay: importing new/changed assets..."
"$GODOT" --headless --path "$PROJECT_DIR" --import > "$PROJECT_DIR/logs/import_last.log" 2>&1
echo "Iron Bay: headless check (300 frames)..."
"$GODOT" --headless --path "$PROJECT_DIR" --quit-after 300 > "$LOG" 2>&1
ERRS=$(grep -iE "SCRIPT ERROR|Parse Error|ERROR" "$LOG")
if [[ -n "$ERRS" ]]; then
  echo "----- errors -----"
  echo "$ERRS"
  echo "------------------"
  echo "Full log: $LOG  (paste the lines above to Claude)"
  printf "Launch anyway? [y/N] "
  read -r ans
  [[ "$ans" == "y" || "$ans" == "Y" ]] || exit 1
else
  echo "Clean: zero errors.  Log: $LOG"
fi

if [[ "${1:-}" == "--editor" ]]; then
  echo "Opening the Godot editor - press F5 to play."
  exec "$GODOT" --editor --path "$PROJECT_DIR"
fi
echo "Launching Iron Bay..."
exec "$GODOT" --path "$PROJECT_DIR"
