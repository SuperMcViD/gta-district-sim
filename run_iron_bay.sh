#!/bin/zsh
# Iron Bay launcher (Dec 11 2026): Godot 4.8 headless error check, then play the slice.
# Usage:  zsh ~/gta-district-sim/run_iron_bay.sh          (check + play)
#         zsh ~/gta-district-sim/run_iron_bay.sh --editor (check + open editor, press F5 there)
set -u
PROJECT_DIR="$HOME/gta-district-sim"
GODOT="${GODOT_BIN:-/Applications/Godot.app/Contents/MacOS/Godot}"
mkdir -p "$PROJECT_DIR/logs"
LOG="$PROJECT_DIR/logs/headless_check_$(date +%Y%m%d_%H%M%S).log"
TERM_LOG="$(bash "$PROJECT_DIR/tools/next_terminal_log.sh" iron_bay_run 2>/dev/null || true)"

log_line() {
  if [[ -n "$TERM_LOG" ]]; then
    printf "%s\n" "$1" | tee -a "$TERM_LOG"
  else
    printf "%s\n" "$1"
  fi
}

log_line "Iron Bay: importing new/changed assets..."
"$GODOT" --headless --path "$PROJECT_DIR" --import > "$PROJECT_DIR/logs/import_last.log" 2>&1
log_line "Iron Bay: headless check (300 frames)..."
"$GODOT" --headless --path "$PROJECT_DIR" --quit-after 300 > "$LOG" 2>&1
ERRS=$(grep -iE "SCRIPT ERROR|Parse Error|ERROR" "$LOG")
if [[ -n "$ERRS" ]]; then
  log_line "----- errors -----"
  log_line "$ERRS"
  log_line "------------------"
  log_line "Full log: $LOG  (paste the lines above to Claude)"
  printf "Launch anyway? [y/N] "
  read -r ans
  [[ "$ans" == "y" || "$ans" == "Y" ]] || exit 1
else
  log_line "Clean: zero errors.  Log: $LOG"
fi

if [[ "${1:-}" == "--editor" ]]; then
  log_line "Opening the Godot editor - press F5 to play."
  exec "$GODOT" --editor --path "$PROJECT_DIR"
fi
log_line "Launching Iron Bay..."
if [[ -n "$TERM_LOG" ]]; then
  "$GODOT" --path "$PROJECT_DIR" 2>&1 | tee -a "$TERM_LOG"
  RC=${pipestatus[1]:-${PIPESTATUS[0]:-0}}
  echo "Saved terminal response: $TERM_LOG"
  exit "$RC"
else
  exec "$GODOT" --path "$PROJECT_DIR"
fi
