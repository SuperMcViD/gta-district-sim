#!/usr/bin/env zsh
setopt no_nomatch

PROJECT_DIR="${1:-$HOME/gta-district-sim}"
REPORT_FILE="/tmp/iron_bay_audit_report.txt"

run_audit() {
  echo "=== BEGIN IRON BAY MAC AUDIT ==="
  echo "Date: $(date '+%Y-%m-%d %H:%M:%S %Z')"
  echo "Host: $(uname -m) | macOS $(sw_vers -productVersion 2>/dev/null || echo 'unknown') (Build $(sw_vers -buildVersion 2>/dev/null || echo 'unknown'))"
  MEM_BYTES=$(sysctl -n hw.memsize 2>/dev/null || echo 0)
  if [[ "$MEM_BYTES" -gt 0 ]]; then
    echo "RAM: $(( MEM_BYTES / 1073741824 )) GB unified"
  fi
  echo "Project Dir: $PROJECT_DIR"
  echo ""

  echo "--- 1. TOOLCHAIN & GODOT 4 ---"
  GODOT_BIN=""
  for candidate in \
    "/Applications/Godot.app/Contents/MacOS/Godot" \
    "/Applications/Godot_mono.app/Contents/MacOS/Godot" \
    "$HOME/Applications/Godot.app/Contents/MacOS/Godot" \
    "$(command -v godot 2>/dev/null)" \
    "$(command -v godot4 2>/dev/null)"
  do
    if [[ -n "$candidate" && -x "$candidate" ]]; then
      GODOT_BIN="$candidate"
      break
    fi
  done

  if [[ -n "$GODOT_BIN" ]]; then
    GODOT_VER=$("$GODOT_BIN" --version 2>/dev/null | head -n 1)
    echo "Godot: FOUND -> $GODOT_BIN"
    echo "Godot Version: ${GODOT_VER:-unknown}"
  else
    echo "Godot: MISSING (install with: brew install --cask godot)"
  fi

  if command -v brew >/dev/null 2>&1; then
    echo "Homebrew: FOUND ($(brew --version | head -n 1))"
  else
    echo "Homebrew: MISSING"
  fi

  if command -v python3 >/dev/null 2>&1; then
    echo "Python3: FOUND ($(python3 --version 2>&1))"
  else
    echo "Python3: MISSING (needed for Phase 2)"
  fi

  TEMPLATES_DIR="$HOME/Library/Application Support/Godot/export_templates"
  if [[ -d "$TEMPLATES_DIR" ]]; then
    TEMPLATES_LIST=$(ls -1 "$TEMPLATES_DIR" 2>/dev/null | tr '\n' ' ')
    echo "Export Templates: ${TEMPLATES_LIST:-none installed}"
  else
    echo "Export Templates: MISSING ($TEMPLATES_DIR)"
  fi
  echo ""

  echo "--- 2. PROJECT DIRECTORY INVENTORY ---"
  if [[ ! -d "$PROJECT_DIR" ]]; then
    echo "ERROR: Directory $PROJECT_DIR does not exist."
    echo "=== END IRON BAY MAC AUDIT ==="
    return 1
  fi

  for item in project.godot export_presets.cfg scripts scenes data modules autoloads assets; do
    TARGET="$PROJECT_DIR/$item"
    if [[ -f "$TARGET" ]]; then
      echo "[FILE] $item ($(wc -l < "$TARGET" | tr -d ' ') lines)"
    elif [[ -d "$TARGET" ]]; then
      COUNT=$(find "$TARGET" -maxdepth 6 -type f ! -name '*.uid' ! -name '*.import' ! -name '.DS_Store' 2>/dev/null | wc -l | tr -d ' ')
      echo "[DIR]  $item/ ($COUNT files)"
    else
      echo "[MISS] $item"
    fi
  done
  echo ""

  echo "--- 3. KEY FILES TREE (scripts, scenes, data, modules, autoloads) ---"
  for dir in autoloads modules scripts scenes data; do
    if [[ -d "$PROJECT_DIR/$dir" ]]; then
      echo "[$dir/]"
      (cd "$PROJECT_DIR" && find "$dir" -maxdepth 4 -type f \( -name '*.gd' -o -name '*.tscn' -o -name '*.tres' -o -name '*.json' \) 2>/dev/null | sort | sed 's/^/  /')
    fi
  done
  echo ""

  echo "--- 4. CORE & EXPANSION MODULE CHECK ---"
  for pattern in \
    "EventBus" "SaveManager" "ModuleRegistry" "ActivityModule" \
    "hud_minimal.tscn" "menu_pause_controller.gd" "district_audio_controller.gd" \
    "vehicle_controller.gd" "wanted_controller.gd" "npc_pedestrian_pool.gd" \
    "traffic_pool_manager.gd" "mission_runner.gd" \
    "m01_coastal_drop.json" "m02_dockside_pickup.json" "m03_harbor_getaway.json" \
    "nightlife_empire" "cribs" "nightlife_crew" "lan_freeroam"
  do
    MATCH=$(cd "$PROJECT_DIR" && find . -maxdepth 5 ! -path './.godot/*' ! -path './.git/*' -iname "*${pattern}*" 2>/dev/null | head -n 3 | tr '\n' ' ')
    if [[ -n "$MATCH" ]]; then
      echo "  OK   $pattern -> $MATCH"
    else
      echo "  MISS $pattern"
    fi
  done
  echo ""

  echo "--- 5. PROJECT.GODOT & EXPORT_PRESETS AUDIT ---"
  if [[ -f "$PROJECT_DIR/project.godot" ]]; then
    if command -v python3 >/dev/null 2>&1; then
      python3 - "$PROJECT_DIR/project.godot" "$PROJECT_DIR/export_presets.cfg" <<'PYEOF'
import re, sys, os

proj_path, export_path = sys.argv[1], sys.argv[2]
with open(proj_path, "r", encoding="utf-8", errors="replace") as f:
    text = f.read()

sections = {}
cur = "_root"
sections[cur] = []
for line in text.splitlines():
    m = re.match(r"^\s*\[([^\]]+)\]\s*$", line)
    if m:
        cur = m.group(1).strip()
        sections.setdefault(cur, [])
    else:
        sections.setdefault(cur, []).append(line)

def kv_lines(sec):
    out = []
    for l in sections.get(sec, []):
        s = l.strip()
        if s and not s.startswith(";"):
            out.append(s)
    return out

print("Config/App:")
for l in kv_lines("application"):
    if any(k in l for k in ("config/name", "run/main_scene", "config/features", "run/max_fps")):
        print("  " + l)

print("Autoloads:")
autoloads = kv_lines("autoload")
if autoloads:
    for l in autoloads:
        print("  " + l)
else:
    print("  (none)")
for req in ("EventBus", "SaveManager", "ModuleRegistry"):
    found = any(l.startswith(req + "=") for l in autoloads)
    print(f"  Check {req}: {'OK' if found else 'MISSING'}")

print("Rendering / Metal:")
rend = kv_lines("rendering")
if rend:
    for l in rend:
        if any(k in l for k in ("renderer", "driver", "metal", "msaa", "shadow", "vram", "occlusion")):
            print("  " + l)
else:
    print("  (defaults only)")

print("Physics:")
phys = kv_lines("physics")
if phys:
    for l in phys:
        print("  " + l)
else:
    print("  (defaults only)")

print("Input Actions:")
inputs = [l.split("=", 1)[0].strip() for l in kv_lines("input") if "=" in l]
print("  Found (" + str(len(inputs)) + "): " + (", ".join(inputs) if inputs else "(none)"))
for req in ("interact_vehicle", "move_forward", "move_back", "move_left", "move_right", "sprint", "jump", "pause"):
    print(f"  Check {req}: {'OK' if req in inputs else 'MISSING'}")

print("Export Presets (export_presets.cfg):")
if os.path.isfile(export_path):
    with open(export_path, "r", encoding="utf-8", errors="replace") as ef:
        et = ef.read()
    names = re.findall(r'^name="([^"]+)"', et, flags=re.M)
    platforms = re.findall(r'^platform="([^"]+)"', et, flags=re.M)
    filters = re.findall(r'^include_filter="([^"]*)"', et, flags=re.M)
    print("  Presets: " + (", ".join(f"{n} [{p}]" for n, p in zip(names, platforms)) if names else "(none)"))
    print("  include_filter values: " + (", ".join(repr(x) for x in filters) if filters else "(none)"))
    print("  *.json filter present: " + ("OK" if any("*.json" in x for x in filters) else "MISSING"))
else:
    print("  MISSING export_presets.cfg")
PYEOF
    else
      echo "  (python3 not available; showing raw [autoload] and [rendering] lines)"
      grep -E '^\[autoload\]|^\[rendering\]|^\[physics\]|EventBus|SaveManager|ModuleRegistry|interact_vehicle|rendering_method|driver\.macos' "$PROJECT_DIR/project.godot" || true
    fi
  else
    echo "  MISSING project.godot"
  fi

  echo "=== END IRON BAY MAC AUDIT ==="
}

run_audit | tee "$REPORT_FILE"
if command -v pbcopy >/dev/null 2>&1; then
  pbcopy < "$REPORT_FILE"
  echo ""
  echo "Saved to $REPORT_FILE and copied to clipboard (press Cmd+V to paste back)."
fi
