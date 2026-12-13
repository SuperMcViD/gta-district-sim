#!/bin/zsh

draw_bar() {
  local pct="$1"
  local label="$2"
  local filled=$(( pct / 5 ))
  local empty=$(( 20 - filled ))
  local bar_fill=""
  local bar_empty=""
  local i
  for ((i=0; i<filled; i++)); do bar_fill="${bar_fill}#"; done
  for ((i=0; i<empty; i++)); do bar_empty="${bar_empty}-"; done
  printf "\n[%s%s] %3d%%  %s\n" "$bar_fill" "$bar_empty" "$pct" "$label"
}

run_with_heartbeat() {
  local pct="$1"
  local label="$2"
  local max_sec="$3"
  shift 3

  draw_bar "$pct" "$label"

  local logfile
  logfile=$(mktemp /tmp/ironbay_step.XXXXXX)
  ("$@") >"$logfile" 2>&1 &
  local pid=$!

  local frames=('|' '/' '-' '\')
  local elapsed=0
  local timed_out=0

  while kill -0 "$pid" 2>/dev/null; do
    local frame="${frames[$(( (elapsed % 4) + 1 ))]}"
    printf "\r  [%s] Working... %ds elapsed (please wait)   " "$frame" "$elapsed"
    sleep 1
    elapsed=$((elapsed + 1))
    if (( elapsed >= max_sec )); then
      kill -TERM "$pid" 2>/dev/null || true
      sleep 1
      kill -KILL "$pid" 2>/dev/null || true
      timed_out=1
      break
    fi
  done

  wait "$pid" 2>/dev/null
  local rc=$?

  if (( timed_out == 1 )); then
    printf "\r  [!] Timed out after %ds (stopped safely)          \n" "$elapsed"
    rc=124
  elif (( rc == 0 )); then
    printf "\r  [OK] Step finished in %ds                         \n" "$elapsed"
  else
    printf "\r  [WARN] Step finished with exit code %d in %ds     \n" "$rc" "$elapsed"
  fi

  if [[ -s "$logfile" ]]; then
    sed 's/^/    /' "$logfile"
  fi
  rm -f "$logfile"
  return "$rc"
}

notify_all_done() {
  local title="${1:-Iron Bay}"
  local msg="${2:-Terminal task is 100% complete!}"
  draw_bar 100 "ALL DONE!"
  echo ""
  echo "============================================================"
  echo "  100% COMPLETE — TERMINAL IS FINISHED!"
  echo "  You can now copy the output above and paste it back."
  echo "============================================================"
  afplay /System/Library/Sounds/Glass.aiff >/dev/null 2>&1 || true
  osascript -e "display notification \"$msg\" with title \"$title\"" >/dev/null 2>&1 || true
  say "Iron Bay is 100 percent complete." >/dev/null 2>&1 &
}
