from pathlib import Path

ROOT = Path.home() / "gta-district-sim"

# 1. Fix Variant type inference on line 141 of nightlife_empire_module.gd
ne_path = ROOT / "modules/nightlife_empire/nightlife_empire_module.gd"
ne_txt = ne_path.read_text(encoding="utf-8")
if "var crew_mod :=" in ne_txt:
    ne_txt = ne_txt.replace("var crew_mod :=", "var crew_mod: Node =")
    ne_path.write_text(ne_txt, encoding="utf-8")
    print("[FIX] modules/nightlife_empire/nightlife_empire_module.gd (explicit Node type)")

# 2. Align GameStateMachine.STATE_IN_VEHICLE / STATE_ON_FOOT values with enter_vehicle/exit_vehicle
gsm_code = """class_name GameStateMachine
extends Node

signal state_changed(old_state: int, new_state: int)
signal vehicle_changed(vehicle: Node3D)

const STATE_ON_FOOT := 0
const STATE_IN_VEHICLE := 1
const STATE_PAUSED := 2
const STATE_MENU := 3

enum State { ON_FOOT = 0, IN_VEHICLE = 1, PAUSED = 2, MENU = 3 }

var current_state: int = STATE_ON_FOOT
var active_vehicle: Node3D = null
var current_vehicle: Node3D = null


func _ready() -> void:
\tadd_to_group("game_state_machine")
\tvar eb := get_node_or_null("/root/EventBus")
\tif eb != null:
\t\teb.player_entered_vehicle.connect(_on_enter_veh)
\t\teb.player_exited_vehicle.connect(_on_exit_veh)


func _on_enter_veh(v: Node) -> void:
\tif v is Node3D:
\t\tenter_vehicle(v as Node3D)


func _on_exit_veh(_v: Node) -> void:
\texit_vehicle()


func get_state() -> int:
\treturn current_state


func set_state(s: int) -> void:
\tif s != current_state:
\t\tvar old := current_state
\t\tcurrent_state = s
\t\tstate_changed.emit(old, s)


func transition_to(s: int) -> void:
\tset_state(s)


func enter_vehicle(v: Node3D) -> void:
\tactive_vehicle = v
\tcurrent_vehicle = v
\tset_state(STATE_IN_VEHICLE)
\tvehicle_changed.emit(v)


func exit_vehicle() -> void:
\tactive_vehicle = null
\tcurrent_vehicle = null
\tset_state(STATE_ON_FOOT)
\tvehicle_changed.emit(null)


func get_active_vehicle() -> Node3D:
\treturn active_vehicle


func get_current_vehicle() -> Node3D:
\treturn active_vehicle


func is_in_vehicle() -> bool:
\treturn active_vehicle != null and is_instance_valid(active_vehicle)


func is_on_foot() -> bool:
\treturn not is_in_vehicle()
"""
(ROOT / "scripts/core/game_state_machine.gd").write_text(gsm_code, encoding="utf-8")
print("[FIX] scripts/core/game_state_machine.gd (STATE_IN_VEHICLE aligned)")

# 3. Create cross-platform export_presets.cfg (macOS IronBay.app + Windows IronBay.exe)
presets = """[preset.0]

name="macOS"
platform="macOS"
runnable=true
advanced_options=false
dedicated_server=false
custom_features=""
export_filter="all_resources"
include_filter="*.json"
exclude_filter=""
export_path="build/macos/IronBay.app"
patches=PackedStringArray()
encryption_include_filters=""
encryption_exclude_filters=""
seed=0
encrypt_pck=false
encrypt_directory=false
script_export_mode=2

[preset.0.options]

binary_format/architecture="universal"
application/bundle_identifier="com.ironbay.gtadistrictsim"
application/short_version="1.0.0"
application/version="1.0.0"
codesign/codesign=1
notarization/notarization=0

[preset.1]

name="Windows Desktop"
platform="Windows Desktop"
runnable=true
advanced_options=false
dedicated_server=false
custom_features=""
export_filter="all_resources"
include_filter="*.json"
exclude_filter=""
export_path="build/windows/IronBay.exe"
patches=PackedStringArray()
encryption_include_filters=""
encryption_exclude_filters=""
seed=0
encrypt_pck=false
encrypt_directory=false
script_export_mode=2

[preset.1.options]

binary_format/architecture="x86_64"
binary_format/embed_pck=true
"""
(ROOT / "export_presets.cfg").write_text(presets, encoding="utf-8")
(ROOT / "build/macos").mkdir(parents=True, exist_ok=True)
(ROOT / "build/windows").mkdir(parents=True, exist_ok=True)
print("[WRITE] export_presets.cfg (macOS + Windows with *.json filter & embed_pck)")

# 4. Create Batch 3 verify_and_build_mac.sh
build_sh = """#!/bin/zsh
setopt NO_BANG_HIST NO_MONITOR
set -uo pipefail
PROJECT_DIR="$HOME/gta-district-sim"
cd "$PROJECT_DIR"
source "$PROJECT_DIR/tools/progress_ui.zsh"

run_with_heartbeat 25 "Running prelint_iron_bay.py" 25 python3 "$PROJECT_DIR/tools/prelint_iron_bay.py"
run_with_heartbeat 55 "Running Godot 4.8 headless verification" 45 /Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PROJECT_DIR" --quit-after 30

TMPL_DIR="$HOME/Library/Application Support/Godot/export_templates/4.8.stable"
if [[ -d "$TMPL_DIR" ]]; then
  mkdir -p "$PROJECT_DIR/build/macos"
  run_with_heartbeat 85 "Exporting standalone IronBay.app" 120 /Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PROJECT_DIR" --export-release "macOS" "$PROJECT_DIR/build/macos/IronBay.app"
  echo "Built: $PROJECT_DIR/build/macos/IronBay.app"
else
  draw_bar 85 "Export templates for 4.8.stable not installed yet (skipping .app export)"
  echo "  To enable IronBay.app export: open Godot -> Editor -> Manage Export Templates -> Download and Install, then run ./verify_and_build_mac.sh"
fi

notify_all_done "Iron Bay" "Verification and build check are 100 percent complete."
"""
sh_path = ROOT / "verify_and_build_mac.sh"
sh_path.write_text(build_sh, encoding="utf-8")
sh_path.chmod(0o755)
print("[WRITE] verify_and_build_mac.sh")
