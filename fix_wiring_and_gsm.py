import re
from pathlib import Path

ROOT = Path.home() / "gta-district-sim"

mr_path = ROOT / "scripts/missions/mission_runner.gd"
mr_txt = mr_path.read_text(encoding="utf-8", errors="replace")
print("--- mission_runner.gd GameStateMachine refs ---")
for i, ln in enumerate(mr_txt.splitlines(), 1):
    if "GameStateMachine" in ln or "state_machine" in ln:
        print(f"  L{i:03d}: {ln}")

nested = {}
for m in re.finditer(r"\bGameStateMachine\.([A-Za-z_]\w*)\.([A-Za-z_]\w*)", mr_txt):
    nested.setdefault(m.group(1), set()).add(m.group(2))
direct = {
    m.group(1)
    for m in re.finditer(r"\bGameStateMachine\.([A-Za-z_]\w*)(?!\.)", mr_txt)
    if m.group(1) not in nested
}
calls = {m.group(1) for m in re.finditer(r"\b_?state_machine\.([A-Za-z_]\w*)\s*\(", mr_txt)}

defaults = {"ON_FOOT", "IN_VEHICLE", "DRIVING", "PAUSED", "MISSION_ACTIVE", "MENU"}
enum_lines = []
if nested:
    for ename, vals in sorted(nested.items()):
        merged = sorted(vals | (defaults if ename == "State" else set()))
        enum_lines.append(f"enum {ename} {{ {', '.join(merged)} }}")
    if "State" not in nested:
        enum_lines.append(f"enum State {{ {', '.join(sorted(defaults))} }}")
else:
    enum_lines.append(f"enum State {{ {', '.join(sorted(defaults | direct))} }}")
    for idx, mem in enumerate(sorted(direct)):
        enum_lines.append(f"const {mem} := {idx}")

known = {
    "get_state", "set_state", "transition_to", "enter_vehicle",
    "exit_vehicle", "get_active_vehicle", "get_current_vehicle",
    "is_in_vehicle", "is_on_foot",
}
extra_blocks = []
for c in sorted(calls - known):
    if "vehicle" in c.lower():
        extra_blocks.append(f"func {c}(_a = null) -> Node3D:\n\treturn active_vehicle\n")
    else:
        extra_blocks.append(f"func {c}(_a = null) -> Variant:\n\treturn current_state\n")
extras = "\n".join(extra_blocks)

gsm = f"""class_name GameStateMachine
extends Node

signal state_changed(old_state: int, new_state: int)
signal vehicle_changed(vehicle: Node3D)

{chr(10).join(enum_lines)}

var current_state: int = State.ON_FOOT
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
\tset_state(State.IN_VEHICLE)
\tvehicle_changed.emit(v)

func exit_vehicle() -> void:
\tactive_vehicle = null
\tcurrent_vehicle = null
\tset_state(State.ON_FOOT)
\tvehicle_changed.emit(null)

func get_active_vehicle() -> Node3D:
\treturn active_vehicle

func get_current_vehicle() -> Node3D:
\treturn active_vehicle

func is_in_vehicle() -> bool:
\treturn active_vehicle != null and is_instance_valid(active_vehicle)

func is_on_foot() -> bool:
\treturn not is_in_vehicle()

{extras}
"""
(ROOT / "scripts/core/game_state_machine.gd").write_text(gsm, encoding="utf-8")
print("[WRITE] scripts/core/game_state_machine.gd")

reg_path = ROOT / "scripts/core/module_registry.gd"
reg = reg_path.read_text(encoding="utf-8")
if "ActivityModuleScript" not in reg:
    reg = reg.replace(
        'const MODULES_DIR := "res://modules"',
        'const MODULES_DIR := "res://modules"\nconst ActivityModuleScript := preload("res://scripts/core/activity_module.gd")',
    )
    reg = reg.replace("is ActivityModule", "is ActivityModuleScript")
    reg = reg.replace("as ActivityModule", "as Node")
    reg = reg.replace("-> ActivityModule:", "-> Node:")
    reg = reg.replace("Array[ActivityModule]", "Array[Node]")
    reg_path.write_text(reg, encoding="utf-8")
    print("[PATCH] scripts/core/module_registry.gd")

for mf in (ROOT / "modules").glob("*/*_module.gd"):
    t = mf.read_text(encoding="utf-8")
    if t.startswith("extends ActivityModule"):
        mf.write_text(
            t.replace("extends ActivityModule", 'extends "res://scripts/core/activity_module.gd"', 1),
            encoding="utf-8",
        )
        print(f"[PATCH] {mf.relative_to(ROOT)}")

pg = ROOT / "project.godot"
pg_lines = [l for l in pg.read_text(encoding="utf-8").splitlines() if not l.strip().startswith("DataLoader=")]
pg.write_text("\n".join(pg_lines) + "\n", encoding="utf-8")
print("[PATCH] Removed DataLoader autoload from project.godot")

scn_path = ROOT / "scenes/main/vertical_slice_world.tscn"
scn = scn_path.read_text(encoding="utf-8")
if 'id="6_dataloader"' not in scn:
    scn = scn.replace(
        'id="5_hud"]',
        'id="5_hud"]\n[ext_resource type="Script" path="res://scripts/core/data_loader.gd" id="6_dataloader"]\n[ext_resource type="Script" path="res://scripts/core/game_state_machine.gd" id="7_gsm"]',
    )
scn = scn.replace('name="Vehicles" type="Node3D"', 'name="VehiclesRoot" type="Node3D"')
scn = scn.replace('parent="Vehicles"', 'parent="VehiclesRoot"')
scn = scn.replace('parent="Vehicles/', 'parent="VehiclesRoot/')

for veh in ("SedanSport01", "PickupUtility01"):
    pat = rf'(\[node name="{veh}"[^\]]+\]\n(?:[^\[]*\n)*?)'
    m = re.search(pat, scn)
    if m and "data_loader_path" not in m.group(1):
        scn = scn[:m.end(1)] + 'data_loader_path = NodePath("../../Systems/DataLoader")\n' + scn[m.end(1):]

if 'name="DataLoader"' not in scn:
    scn = scn.replace(
        '[node name="Systems" type="Node" parent="."]',
        '[node name="Systems" type="Node" parent="."]\n\n[node name="DataLoader" type="Node" parent="Systems"]\nscript = ExtResource("6_dataloader")\n\n[node name="StateMachine" type="Node" parent="Systems"]\nscript = ExtResource("7_gsm")',
    )

mr_block = (
    '[node name="MissionRunner" type="Node" parent="Systems"]\n'
    'script = ExtResource("4_mission")\n'
    'auto_start_mission_id = "m01_coastal_drop"\n'
    'data_loader_path = NodePath("../DataLoader")\n'
    'state_machine_path = NodePath("../StateMachine")\n'
    'player_path = NodePath("../../Player")\n'
    'vehicles_root_path = NodePath("../../VehiclesRoot")\n'
)
scn = re.sub(
    r'\[node name="MissionRunner" type="Node" parent="Systems"\][\s\S]*?(?=\n\[node name="UI")',
    mr_block,
    scn,
)

steps = len(re.findall(r"^\[ext_resource ", scn, re.M)) + len(re.findall(r"^\[sub_resource ", scn, re.M)) + 1
scn = re.sub(r"load_steps=\d+", f"load_steps={steps}", scn, count=1)
scn_path.write_text(scn, encoding="utf-8")
print("[PATCH] scenes/main/vertical_slice_world.tscn wired.")
