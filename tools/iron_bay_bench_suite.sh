#!/bin/bash
# Iron Bay benchmark suite (Claude, Dec 13 2026; modes added for BenchKit 1.2.0). Changes no game files.
# Modes:
#   core (default) gate + 10 runs: the 9 earlier runs + the interior route              about 17 min
#   fx             gate + 14 runs: effects-cost bench (fx_control, 9 effects off one at a time,
#                  render scale 0.75, fx_control_end for drift/noise), traffic-0 rerun (lights fix:
#                  expect 0 script errors) and the interior route                       about 24 min
#   pacing         gate + 6 runs: capped 60 FPS frame pacing on the baseline route: game default
#                  V-Sync, --bench-vsync=0/1/2/3, default again for noise (BenchKit 1.3.0) about 10 min
#   fullscreen     gate + 7 runs: the capped pacing check in fullscreen (game default V-Sync,
#                  V-Sync on reference, windowed default for comparison, fullscreen default again
#                  for noise) and the interior route uncapped windowed and fullscreen (it drives
#                  through the city_blocks buildings). Tearing cannot be measured: watch the
#                  fullscreen runs.                                                    about 10 min
#   all            gate + 28 runs: every run of every mode, no duplicates            about 46 min
# Then a PASS/FAIL table (capped runs pass at avg >= 59.5 FPS; any SCRIPT ERROR fails the run),
# in fx/all an effects-cost table against the mean of the two controls, and a STATE.md refresh.
# Report, logs and per-frame CSVs go to the Desktop folder "Terminal response" (or "Terminal
# responses", the name tools/next_terminal_log.sh uses). Close the Godot editor first and leave the
# Mac alone while it runs. Ends with a macOS notification and the Glass sound.
# Usage: bash ~/gta-district-sim/tools/iron_bay_bench_suite.sh [core|fx|pacing|fullscreen|all]
# fullscreen mode added Dec 13 2026 (Claude): engine flag --fullscreen per run (ENGINE_ARGS).
set -u
PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
GODOT_BIN="${GODOT_BIN:-/Applications/Godot.app/Contents/MacOS/Godot}"
FINAL_MSG="Stopped early. See Terminal."
MODE="${1:-core}"
MODE="${MODE#--}"
case "$MODE" in
  core) MINUTES=17 ;;
  fx) MINUTES=24 ;;
  pacing) MINUTES=10 ;;
  fullscreen) MINUTES=10 ;;
  all) MINUTES=46 ;;
  *) echo "Usage: bash $0 [core|fx|pacing|fullscreen|all]"; exit 2 ;;
esac

finish() {
  remove_override
  osascript -e "display notification \"$FINAL_MSG\" with title \"Iron Bay bench suite\"" >/dev/null 2>&1
  afplay /System/Library/Sounds/Glass.aiff >/dev/null 2>&1
}

# override.cfg is written only for the occlusion and Jolt runs and is always removed afterwards.
OVERRIDE="$PROJECT_DIR/override.cfg"
MARK="; created by iron_bay_bench_suite.sh (safe to delete)"
remove_override() {
  if [ -f "$OVERRIDE" ] && head -1 "$OVERRIDE" | grep -qF "$MARK"; then rm -f "$OVERRIDE"; fi
}
trap finish EXIT

if [ ! -x "$GODOT_BIN" ]; then echo "Godot not found at $GODOT_BIN (set GODOT_BIN)"; exit 2; fi
if [ -f "$OVERRIDE" ] && ! head -1 "$OVERRIDE" | grep -qF "$MARK"; then
  echo "STOP: $OVERRIDE exists and was not made by this suite. Move it aside and run again."; exit 3
fi
remove_override

if [ -d "$HOME/Desktop/Terminal response" ]; then BASE="$HOME/Desktop/Terminal response"
else BASE="$HOME/Desktop/Terminal responses"; fi
STAMP="$(date +%Y%m%d_%H%M%S)"
OUT="$BASE/bench_suite_$STAMP"
mkdir -p "$OUT/logs" "$OUT/csv" "$PROJECT_DIR/logs" || { echo "Cannot create $OUT"; exit 2; }
REPORT="$OUT/00_REPORT.txt"
: > "$REPORT"
say() { echo "$*" | tee -a "$REPORT"; }
CUR_PID=""
trap '[ -n "$CUR_PID" ] && kill "$CUR_PID" 2>/dev/null; say "Interrupted."; exit 130' INT TERM HUP

caffeinate -dims -w $$ >/dev/null 2>&1 &

say "IRON BAY BENCH SUITE $STAMP  mode=$MODE  (about $MINUTES minutes; do not use the Mac until the Glass sound)"
say "Godot: $("$GODOT_BIN" --version 2>/dev/null | head -1)"
say "macOS: $(sw_vers -productVersion 2>/dev/null) | chip: $(sysctl -n machdep.cpu.brand_string 2>/dev/null)"
say "Power: $(pmset -g batt 2>/dev/null | head -1)"
say "Display: $(system_profiler SPDisplaysDataType 2>/dev/null | grep -m1 Resolution | sed 's/^ *//')"
say "Git: $(git -C "$PROJECT_DIR" log -1 --oneline 2>/dev/null) | changed paths: $(git -C "$PROJECT_DIR" status --short 2>/dev/null | wc -l | tr -d ' ')"
say "BenchKit $(grep -m1 '"version"' "$PROJECT_DIR/modules/bench_kit/module.json" | tr -d ' ,"')"
if pgrep -x Godot >/dev/null 2>&1; then say "WARNING: Godot is already running (editor?). Close it for clean numbers."; fi

say ""
say "=== STEP 1: headless startup gate (finds script errors; cannot measure the GPU)"
bash "$PROJECT_DIR/tools/iron_bay_gate.sh" 2>&1 | tee -a "$REPORT"
GATE_RC=${PIPESTATUS[0]}
cp "$(ls -t "$PROJECT_DIR"/logs/gate_*.log 2>/dev/null | head -1)" "$OUT/logs/" 2>/dev/null
if [ "$GATE_RC" -ne 0 ]; then
  FINAL_MSG="Gate FAILED. GPU runs skipped."
  say "Gate failed, so the GPU runs were skipped. Send this report to Claude."
  exit 1
fi

RUN_NAMES=()
ENGINE_ARGS=()   # engine flags before "--" (e.g. --fullscreen); set per run group
run_bench() {
  local name="$1" sec="$2" ovr="$3"
  shift 3
  local csv="$PROJECT_DIR/logs/suite_${STAMP}_${name}.csv"
  local log="$OUT/logs/$name.log"
  RUN_NAMES+=("$name")
  remove_override
  if [ -n "$ovr" ]; then printf '%s\n%s\n' "$MARK" "$ovr" > "$OVERRIDE"; fi
  say ""
  say "=== RUN $name | record ${sec}s | engine: ${ENGINE_ARGS[*]:-windowed} | flags: $* | override: $(printf '%s' "${ovr:-none}" | tr '\n' ' ')"
  local t0=$SECONDS
  "$GODOT_BIN" --path "$PROJECT_DIR" ${ENGINE_ARGS[@]+"${ENGINE_ARGS[@]}"} -- --bench --bench-sec="$sec" --bench-out="$csv" "$@" > "$log" 2>&1 &
  local pid=$!
  CUR_PID=$pid
  local limit=$((sec + 180))
  while kill -0 "$pid" 2>/dev/null; do
    if [ $((SECONDS - t0)) -gt "$limit" ]; then
      kill "$pid" 2>/dev/null; sleep 3; kill -9 "$pid" 2>/dev/null
      say "TIMEOUT: stopped after ${limit}s"
      break
    fi
    sleep 2
  done
  wait "$pid" 2>/dev/null
  local rc=$?
  CUR_PID=""
  remove_override
  [ -f "$csv" ] && cp "$csv" "$OUT/csv/$name.csv"
  grep -E "^BenchKit|^BENCH |WARNING: BenchKit|FramePacing" "$log" | tee -a "$REPORT"
  say "exit=$rc wall=$((SECONDS - t0))s script_errors=$(grep -c 'SCRIPT ERROR' "$log") parse_errors=$(grep -c 'Parse Error' "$log")"
  grep -iE "slow frame|hitch|not supported|Jolt|auto-tuned|re-applied|keeps changing" "$log" | grep -v "^BENCH" | sort | uniq -c | sort -rn | head -8 | tee -a "$REPORT"
  sleep 3
}

EXP_T8=(--bench-route=expanded --bench-traffic=8 --bench-uncapped)
say ""
say "=== STEP 2: GPU runs (windowed, seed 1337, camera 15 m high at 20 m/s; loops: expanded 1,480 m = 74 s, interior 888 m = 44 s)"
if [ "$MODE" = core ] || [ "$MODE" = all ]; then
  run_bench base_capped_t8            60 "" --bench-route=baseline --bench-traffic=8
  run_bench base_uncapped_t8          60 "" --bench-route=baseline --bench-traffic=8 --bench-uncapped
  run_bench exp_uncapped_t8           75 "" "${EXP_T8[@]}"
  run_bench exp_uncapped_t0           75 "" --bench-route=expanded --bench-traffic=0 --bench-uncapped
  run_bench exp_uncapped_t16          75 "" --bench-route=expanded --bench-traffic=16 --bench-uncapped
  run_bench exp_uncapped_t24          75 "" --bench-route=expanded --bench-traffic=24 --bench-uncapped
  run_bench exp_uncapped_t8_notrees   75 "" "${EXP_T8[@]}" --bench-no-trees
  run_bench exp_uncapped_t8_occlusion 75 $'[rendering]\nocclusion_culling/use_occlusion_culling=true' \
    "${EXP_T8[@]}" --bench-occlusion
  run_bench exp_uncapped_t8_jolt      75 $'[physics]\n3d/physics_engine="Jolt Physics"' "${EXP_T8[@]}"
fi
if [ "$MODE" = fx ]; then
  # Traffic-0 rerun: confirms the vfx_vehicle_lights fix (expect script_errors=0).
  run_bench exp_uncapped_t0           75 "" --bench-route=expanded --bench-traffic=0 --bench-uncapped
fi
if [ "$MODE" != pacing ]; then
  run_bench int_uncapped_t8           45 "" --bench-route=interior --bench-traffic=8 --bench-uncapped
fi
if [ "$MODE" = fullscreen ]; then
  # Same capped pacing runs as pacing mode, in fullscreen, plus one windowed default to compare.
  CAP_BASE=(--bench-route=baseline --bench-traffic=8)
  ENGINE_ARGS=(--fullscreen)
  run_bench cap_fs_default            60 "" "${CAP_BASE[@]}"
  run_bench cap_fs_vsync1             60 "" "${CAP_BASE[@]}" --bench-vsync=1
  ENGINE_ARGS=()
  run_bench cap_win_default           60 "" "${CAP_BASE[@]}"
  ENGINE_ARGS=(--fullscreen)
  run_bench cap_fs_default_end        60 "" "${CAP_BASE[@]}"
  run_bench int_fs_uncapped_t8        45 "" --bench-route=interior --bench-traffic=8 --bench-uncapped
  ENGINE_ARGS=()
fi
if [ "$MODE" = pacing ] || [ "$MODE" = all ]; then
  # Frame pacing under the 60 FPS cap: same route and traffic as base_capped_t8, V-Sync varied.
  CAP_BASE=(--bench-route=baseline --bench-traffic=8)
  run_bench cap_vsync_default         60 "" "${CAP_BASE[@]}"
  for v in 0 1 2 3; do
    run_bench "cap_vsync$v"           60 "" "${CAP_BASE[@]}" --bench-vsync=$v
  done
  run_bench cap_vsync_default_end     60 "" "${CAP_BASE[@]}"
fi
if [ "$MODE" = fx ] || [ "$MODE" = all ]; then
  # Effects-cost bench: each run switches one effect off after the look applies, settles 2 s, records.
  run_bench fx_control                75 "" "${EXP_T8[@]}" --bench-fx-off=none
  for fx in ssr ssao ssil sdfgi fog glow taa shadows_dir shadows_pos; do
    run_bench "fx_$fx"                75 "" "${EXP_T8[@]}" --bench-fx-off=$fx
  done
  run_bench fx_scale075               75 "" "${EXP_T8[@]}" --bench-scale=0.75
  run_bench fx_control_end            75 "" "${EXP_T8[@]}" --bench-fx-off=none
fi

field() { grep "^BENCH SUMMARY" "$1" 2>/dev/null | tail -1 | tr ' ' '\n' | awk -F= -v k="$2" '$1==k {print $2}'; }

say ""
say "=== STEP 3: summary. Targets: avg >= 60 FPS (capped runs >= 59.5), 1% low >= 50 FPS, P99 <= 20 ms, VRAM <= 2048 MB, physics <= 3 ms, 0 script errors"
say "$(printf '%-26s %7s %6s %6s %7s %5s %6s %6s %6s %9s %6s %7s %6s %4s %4s %4s  %s' \
  run avgFPS 1%low p99ms maxms hitch gpuMs cpuMs draws prims objs vramMB physMs cars occ err verdict)"
PASSN=0
TOTAL=0
for name in "${RUN_NAMES[@]}"; do
  log="$OUT/logs/$name.log"
  TOTAL=$((TOTAL + 1))
  avg=$(field "$log" avg_fps)
  if [ -z "$avg" ]; then say "$(printf '%-26s NO DATA (see logs/%s.log)' "$name" "$name")"; continue; fi
  low=$(field "$log" low1_fps); p99=$(field "$log" p99_ms); mx=$(field "$log" max_ms)
  hitch=$(field "$log" hitch33); gpu=$(field "$log" gpu_ms); cpu=$(field "$log" cpu_render_ms)
  draws=$(field "$log" draw_calls); prims=$(field "$log" prims); objs=$(field "$log" objects)
  vram=$(field "$log" vram_mb); phys=$(field "$log" physics_ms); cars=$(field "$log" traffic_actual)
  occ=$(field "$log" occluders); unc=$(field "$log" uncapped)
  err=$(grep -c 'SCRIPT ERROR' "$log")
  verdict=$(awk -v a="$avg" -v l="$low" -v p="$p99" -v v="$vram" -v ph="$phys" -v u="$unc" -v e="$err" 'BEGIN {
    r = ""
    min_avg = (u == "false") ? 59.5 : 60
    if (a < min_avg) r = r " avg"
    if (l < 50) r = r " 1%low"
    if (p > 20) r = r " p99"
    if (v > 2048) r = r " vram"
    if (ph > 3) r = r " physics"
    if (e > 0) r = r " errors"
    v = (r == "") ? "PASS" : ("FAIL:" r)
    print v }')
  case "$verdict" in PASS) PASSN=$((PASSN + 1)) ;; esac
  say "$(printf '%-26s %7s %6s %6s %7s %5s %6s %6s %6s %9s %6s %7s %6s %4s %4s %4s  %s' \
    "$name" "$avg" "$low" "$p99" "$mx" "$hitch" "$gpu" "$cpu" "$draws" "$prims" "$objs" "$vram" "$phys" "$cars" "$occ" "$err" "$verdict")"
done
say "Passed $PASSN of $TOTAL runs."
FINAL_MSG="Done ($MODE): $PASSN of $TOTAL runs passed. Report is on the Desktop."

T0_LOG="$OUT/logs/exp_uncapped_t0.log"
if [ -f "$T0_LOG" ]; then
  e0=$(grep -c 'SCRIPT ERROR' "$T0_LOG")
  if [ "$e0" -eq 0 ] && [ -n "$(field "$T0_LOG" avg_fps)" ]; then
    say "Lights fix (vfx_vehicle_lights, traffic 0): CONFIRMED, 0 script errors (was 6,260 per run)."
  else
    say "Lights fix (vfx_vehicle_lights, traffic 0): NOT CONFIRMED, $e0 script errors. See logs/exp_uncapped_t0.log."
  fi
fi
for name in "${RUN_NAMES[@]}"; do
  case "$name" in *uncapped*|fx_*) ;; *) continue ;; esac
  line=$(grep -m1 "^BenchKit: env display" "$OUT/logs/$name.log" 2>/dev/null)
  if [ -n "$line" ]; then say "Display ($name): ${line#BenchKit: env display }"; break; fi
done

if [ "$MODE" = fx ] || [ "$MODE" = all ]; then
  say ""
  say "=== STEP 3b: effects cost (expanded route, uncapped, traffic 8). Baseline = mean of fx_control and fx_control_end."
  CL1="$OUT/logs/fx_control.log"; CL2="$OUT/logs/fx_control_end.log"
  c1=$(field "$CL1" gpu_ms); c2=$(field "$CL2" gpu_ms); f1=$(field "$CL1" avg_fps); f2=$(field "$CL2" avg_fps)
  if [ -z "$c1" ] || [ -z "$c2" ] || [ -z "$f1" ] || [ -z "$f2" ]; then
    say "A control run has no data, so there is no cost table."
  else
    read -r CG CF NG NF <<< "$(awk -v a="$c1" -v b="$c2" -v x="$f1" -v y="$f2" 'BEGIN {
      printf "%.3f %.2f %.3f %.2f\n", (a + b) / 2, (x + y) / 2, (a > b ? a - b : b - a), (x > y ? x - y : y - x) }')"
    say "Control: GPU $CG ms, $CF FPS. Noise floor (control vs control_end): GPU $NG ms, $NF FPS; smaller savings count as no change."
    say "$(printf '%-12s %-24s %7s %8s %7s %7s %7s  %s' effect was_on gpuMs savedMs saved% avgFPS dFPS note)"
    TMPF="$OUT/logs/.fx_cost.tmp"
    : > "$TMPF"
    for name in "${RUN_NAMES[@]}"; do
      case "$name" in fx_control|fx_control_end) continue ;; fx_*) ;; *) continue ;; esac
      log="$OUT/logs/$name.log"
      g=$(field "$log" gpu_ms); f=$(field "$log" avg_fps)
      if [ -z "$g" ] || [ -z "$f" ]; then printf '%s|%-12s NO DATA (see logs/%s.log)\n' "-999" "${name#fx_}" "$name" >> "$TMPF"; continue; fi
      awk -v n="${name#fx_}" -v w="$(field "$log" fx_was_on)" -v g="$g" -v f="$f" -v cg="$CG" -v cf="$CF" -v ng="$NG" \
        -v r="$(field "$log" fx_reasserts)" -v e="$(grep -c 'SCRIPT ERROR' "$log")" 'BEGIN {
        d = cg - g; pct = (cg > 0) ? 100 * d / cg : 0; df = f - cf; note = ""
        if (index(w, ":0") > 0) note = note " already-off:nothing-measured"
        if (r + 0 > 0) note = note " re-asserted:" r
        if (d <= ng && d >= -ng) note = note " within-noise"
        if (e + 0 > 0) note = note " script-errors:" e
        printf "%.3f|%-12s %-24s %7.2f %+8.2f %6.1f%% %7.2f %+7.2f %s\n", d, n, w, g, d, pct, f, df, note }' >> "$TMPF"
    done
    sort -t'|' -k1,1 -g -r "$TMPF" | cut -d'|' -f2- | while IFS= read -r row; do say "$row"; done
    rm -f "$TMPF"
  fi
fi

if [ "$MODE" = pacing ] || [ "$MODE" = fullscreen ] || [ "$MODE" = all ]; then
  say ""
  say "=== STEP 3c: frame pacing under the 60 FPS cap (baseline route, traffic 8). V-Sync: 0 off, 1 on, 2 adaptive, 3 mailbox."
  say "sdMs = frame-time std dev, jitMs = mean change between frames, onTgt% = frames within 1 ms of 16.67 ms; higher onTgt% and lower jitMs pace better."
  say "$(printf '%-22s %5s %5s %7s %6s %6s %7s %6s %6s %6s %5s %5s  %s' run vsReq vsAct avgFPS 1%low p99ms maxms sdMs jitMs onTgt% reas stuck window)"
  for name in "${RUN_NAMES[@]}"; do
    case "$name" in cap_*) ;; *) continue ;; esac
    log="$OUT/logs/$name.log"
    if [ -z "$(field "$log" avg_fps)" ]; then say "$(printf '%-22s NO DATA (see logs/%s.log)' "$name" "$name")"; continue; fi
    say "$(printf '%-22s %5s %5s %7s %6s %6s %7s %6s %6s %6s %5s %5s  %s' "$name" "$(field "$log" vsync_req)" "$(field "$log" vsync)" \
      "$(field "$log" avg_fps)" "$(field "$log" low1_fps)" "$(field "$log" p99_ms)" "$(field "$log" max_ms)" "$(field "$log" sd_ms)" \
      "$(field "$log" jitter_ms)" "$(field "$log" on_target_pct)" "$(field "$log" vsync_reasserts)" "$(field "$log" vsync_stuck)" \
      "$(grep -m1 '^BenchKit: env display' "$log" | grep -oE 'window=[0-9x]+' | cut -d= -f2)")"
  done
  best=""
  for name in "${RUN_NAMES[@]}"; do
    case "$name" in cap_*) ;; *) continue ;; esac
    o=$(field "$OUT/logs/$name.log" on_target_pct); j=$(field "$OUT/logs/$name.log" jitter_ms)
    [ -n "$o" ] && best="$best$o $j $name"$'\n'
  done
  top=$(printf '%s' "$best" | sort -k1,1gr -k2,2g | head -1)
  [ -n "$top" ] && say "Most frames on target: ${top##* } (${top%% *}% within 1 ms of 16.67 ms). Compare with cap_vsync_default and cap_vsync_default_end for noise."
fi

if [ "$MODE" = fullscreen ]; then
  say ""
  say "=== STEP 3d: fullscreen vs windowed"
  for name in cap_fs_default cap_win_default int_fs_uncapped_t8 int_uncapped_t8; do
    log="$OUT/logs/$name.log"
    [ -f "$log" ] || continue
    line=$(grep -m1 "^BenchKit: env display" "$log" 2>/dev/null)
    say "$(printf '%-20s %s' "$name" "$(printf '%s' "$line" | grep -oE '(refresh_hz|vsync_actual|screen|screen_scale|window|render_px)=[^ ]+' | tr '\n' ' ')")"
  done
  fsl="$OUT/logs/int_fs_uncapped_t8.log"; wnl="$OUT/logs/int_uncapped_t8.log"
  if [ -n "$(field "$fsl" avg_fps)" ] && [ -n "$(field "$wnl" avg_fps)" ]; then
    say "Interior route uncapped: windowed $(field "$wnl" avg_fps) FPS / GPU $(field "$wnl" gpu_ms) ms, fullscreen $(field "$fsl" avg_fps) FPS / GPU $(field "$fsl" gpu_ms) ms (1% low $(field "$wnl" low1_fps) vs $(field "$fsl" low1_fps))."
  fi
  say "FramePacing lines (fullscreen runs):"
  for name in cap_fs_default cap_fs_default_end; do
    grep -m3 "FramePacing" "$OUT/logs/$name.log" 2>/dev/null | while IFS= read -r l; do say "  $name: $l"; done
  done
  say "REPORTED references (windowed, before skyline and city_blocks): pacing suite 20261213_174247 default 75.9% / 74.0% on target, jitter 1.66 / 1.73 ms;"
  say "  fx suite 20261213_165318 interior route uncapped 78.75 FPS avg, 1% low 61.4."
  say "Tearing is not measurable by the bench (macOS screen capture shows the composited image). If you watched the fullscreen runs, tell Claude whether you saw tearing."
fi

# Results section (STEP 3, 3b and 3c) goes into the project too, so write_state.py can quote it in STATE.md.
{ echo "Bench suite $STAMP mode=$MODE (full report and logs: $OUT)"; sed -n '/^=== STEP 3:/,$p' "$REPORT"; } \
  > "$PROJECT_DIR/logs/bench_suite_$STAMP.txt"

say ""
say "=== STEP 4: refresh STATE.md (tools/write_state.py)"
if python3 "$PROJECT_DIR/tools/write_state.py" > "$OUT/logs/write_state.log" 2>&1; then
  cp "$PROJECT_DIR/STATE.md" "$OUT/STATE.md" 2>/dev/null
  say "STATE.md refreshed and copied."
else
  say "write_state.py failed (see logs/write_state.log)."
fi

NEXT=0
for f in "$BASE"/[0-9][0-9][0-9]_*.txt; do
  [ -e "$f" ] || continue
  b="$(basename "$f")"; n=$((10#${b%%_*}))
  [ "$n" -gt "$NEXT" ] && NEXT=$n
done
NUMBERED="$BASE/$(printf '%03d' $((NEXT + 1)))_bench_suite_$STAMP.txt"
say ""
say "Folder: $OUT"
say "Report copy: $NUMBERED"
cp "$REPORT" "$NUMBERED"
exit 0
