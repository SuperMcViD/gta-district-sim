#!/usr/bin/env python3
from __future__ import annotations

import re
import shutil
from pathlib import Path

ROOT = Path.home() / "gta-district-sim"


def ensure_dirs() -> None:
    for rel in [
        "scripts/core",
        "scripts/player",
        "scripts/ui",
        "scripts/missions",
        "scripts/vehicles",
        "scenes/main",
        "scenes/player",
        "scenes/ui",
        "scenes/vehicles",
        "scenes/world",
        "modules",
        "data/missions",
        "data/vehicles",
        "data/schemas",
        "tools",
    ]:
        (ROOT / rel).mkdir(parents=True, exist_ok=True)


def write_file(rel_path: str, content: str) -> None:
    target = ROOT / rel_path
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(content.lstrip("\n"), encoding="utf-8")
    print(f"[WRITE] {rel_path}")


def inspect_gd_exports(rel_path: str) -> list[tuple[str, str, str]]:
    path = ROOT / rel_path
    if not path.exists():
        return []
    text = path.read_text(encoding="utf-8", errors="replace")
    pattern = re.compile(
        r"^\s*(@export(?:_[a-zA-Z0-9_]+)?(?:\([^)]*\))?)\s+var\s+([a-zA-Z_][a-zA-Z0-9_]*)\s*(?::\s*([a-zA-Z0-9_\[\]]+))?",
        re.MULTILINE,
    )
    return [(m.group(1), m.group(2), m.group(3) or "") for m in pattern.finditer(text)]


def inspect_extends(rel_path: str) -> str:
    path = ROOT / rel_path
    if not path.exists():
        return ""
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        m = re.match(r"^\s*extends\s+([A-Za-z_][A-Za-z0-9_.]*)", line)
        if m:
            return m.group(1)
    return ""


def write_core_scripts() -> str:
    write_file(
        "scripts/core/event_bus.gd",
        '''
extends Node

signal cash_changed(new_total: int, delta: int)
signal wanted_level_changed(level: int, heat: float)
signal mission_started(mission_id: String, title: String)
signal mission_objective_updated(mission_id: String, objective_text: String)
signal mission_completed(mission_id: String, reward: int)
signal mission_failed(mission_id: String, reason: String)
signal day_passed(day_index: int)
signal player_entered_vehicle(vehicle: Node)
signal player_exited_vehicle(vehicle: Node)
signal vehicle_prompt_changed(visible: bool, prompt_text: String)
signal notification_posted(message: String, duration: float)
signal activity_registered(module_id: String, display_name: String)
signal activity_started(module_id: String, activity_name: String)
signal activity_completed(module_id: String, activity_name: String, reward: int)
signal venue_purchased(venue_id: String, cost: int)
signal venue_upgraded(venue_id: String, new_tier: int)
signal safe_collected(venue_id: String, amount: int)
signal pause_toggled(is_paused: bool)


func notify(message: String, duration: float = 3.5) -> void:
	notification_posted.emit(message, duration)
''',
    )

    write_file(
        "scripts/core/save_manager.gd",
        '''
extends Node

const SAVE_PATH := "user://iron_bay_save.json"
const SAVE_TMP_PATH := "user://iron_bay_save.json.tmp"
const SCHEMA_VERSION := 1

var state: Dictionary = {}


func _ready() -> void:
	_reset_defaults()
	if FileAccess.file_exists(SAVE_PATH):
		load_game()


func _reset_defaults() -> void:
	state = {
		"schema_version": SCHEMA_VERSION,
		"player_name": "Richard McLean",
		"cash": 2500,
		"day": 1,
		"wanted_level": 0,
		"active_mission_id": "",
		"completed_missions": [],
		"player_position": [0.0, 1.0, 0.0],
		"modules": {},
	}


func get_cash() -> int:
	return int(state.get("cash", 0))


func add_cash(amount: int) -> int:
	if amount == 0:
		return get_cash()
	var updated := maxi(0, get_cash() + amount)
	state["cash"] = updated
	var eb := get_node_or_null("/root/EventBus")
	if eb != null:
		eb.cash_changed.emit(updated, amount)
	return updated


func spend_cash(amount: int) -> bool:
	if amount < 0 or get_cash() < amount:
		return false
	add_cash(-amount)
	return true


func get_day() -> int:
	return int(state.get("day", 1))


func advance_day() -> int:
	var next_day := get_day() + 1
	state["day"] = next_day
	var eb := get_node_or_null("/root/EventBus")
	if eb != null:
		eb.day_passed.emit(next_day)
	save_game()
	return next_day


func mark_mission_completed(mission_id: String) -> void:
	var completed: Array = state.get("completed_missions", [])
	if not completed.has(mission_id):
		completed.append(mission_id)
		state["completed_missions"] = completed


func get_module_state(module_id: String, default_value: Dictionary = {}) -> Dictionary:
	var modules_dict: Dictionary = state.get("modules", {})
	if modules_dict.has(module_id) and typeof(modules_dict[module_id]) == TYPE_DICTIONARY:
		return modules_dict[module_id]
	return default_value.duplicate(true)


func set_module_state(module_id: String, module_data: Dictionary) -> void:
	if not state.has("modules") or typeof(state["modules"]) != TYPE_DICTIONARY:
		state["modules"] = {}
	state["modules"][module_id] = module_data.duplicate(true)


func save_game() -> bool:
	var registry := get_node_or_null("/root/ModuleRegistry")
	if registry != null and registry.has_method("collect_module_states"):
		var collected: Dictionary = registry.collect_module_states()
		for mod_id in collected.keys():
			set_module_state(str(mod_id), collected[mod_id])

	var payload := JSON.stringify(state, "\t")
	var file := FileAccess.open(SAVE_TMP_PATH, FileAccess.WRITE)
	if file == null:
		push_warning("SaveManager: unable to open %s for writing." % SAVE_TMP_PATH)
		return false
	file.store_string(payload)
	file.flush()
	file.close()

	var abs_tmp := ProjectSettings.globalize_path(SAVE_TMP_PATH)
	var abs_dst := ProjectSettings.globalize_path(SAVE_PATH)
	var err := DirAccess.rename_absolute(abs_tmp, abs_dst)
	if err != OK:
		var fallback := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
		if fallback == null:
			return false
		fallback.store_string(payload)
		fallback.close()
	return true


func load_game() -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		return false
	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		return false
	var raw := file.get_as_text()
	file.close()

	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		return false

	_reset_defaults()
	for key in (parsed as Dictionary).keys():
		state[key] = (parsed as Dictionary)[key]

	var registry := get_node_or_null("/root/ModuleRegistry")
	if registry != null and registry.has_method("apply_module_states"):
		registry.apply_module_states(state.get("modules", {}))

	var eb := get_node_or_null("/root/EventBus")
	if eb != null:
		eb.cash_changed.emit(get_cash(), 0)
	return true
''',
    )

    write_file(
        "scripts/core/activity_module.gd",
        '''
class_name ActivityModule
extends Node

@export var module_id: String = ""
@export var display_name: String = ""
@export var version: String = "1.0.0"

var world_root: Node = null


func initialize(root: Node) -> void:
	world_root = root
	register_world_nodes(root)


func register_world_nodes(_root: Node) -> void:
	pass


func on_day_passed(_day_index: int) -> void:
	pass


func get_hud_summary() -> Dictionary:
	return {
		"module_id": module_id,
		"display_name": display_name,
		"status": "ready",
	}


func save_state() -> Dictionary:
	return {}


func load_state(_data: Dictionary) -> void:
	pass
''',
    )

    write_file(
        "scripts/core/module_registry.gd",
        '''
extends Node

const MODULES_DIR := "res://modules"

var _modules: Dictionary = {}
var _world_root: Node = null


func _ready() -> void:
	var eb := get_node_or_null("/root/EventBus")
	if eb != null and eb.has_signal("day_passed"):
		eb.day_passed.connect(_on_day_passed)
	discover_and_load_modules()


func discover_and_load_modules() -> void:
	if not DirAccess.dir_exists_absolute(MODULES_DIR):
		return
	var root_dir := DirAccess.open(MODULES_DIR)
	if root_dir == null:
		return

	var folders: PackedStringArray = []
	root_dir.list_dir_begin()
	var entry := root_dir.get_next()
	while entry != "":
		if root_dir.current_is_dir() and not entry.begins_with("."):
			folders.append(entry)
		entry = root_dir.get_next()
	root_dir.list_dir_end()
	folders.sort()

	for folder in folders:
		var folder_path := "%s/%s" % [MODULES_DIR, folder]
		var sub_dir := DirAccess.open(folder_path)
		if sub_dir == null:
			continue
		sub_dir.list_dir_begin()
		var file_name := sub_dir.get_next()
		while file_name != "":
			if not sub_dir.current_is_dir() and file_name.ends_with("_module.gd"):
				_load_module_script("%s/%s" % [folder_path, file_name])
			file_name = sub_dir.get_next()
		sub_dir.list_dir_end()


func _load_module_script(script_path: String) -> void:
	var script_res := load(script_path)
	if script_res == null or not (script_res is GDScript):
		push_warning("ModuleRegistry: failed to load %s" % script_path)
		return
	var instance: Variant = (script_res as GDScript).new()
	if not (instance is ActivityModule):
		push_warning("ModuleRegistry: %s does not extend ActivityModule" % script_path)
		if instance is Node:
			(instance as Node).free()
		return

	var mod := instance as ActivityModule
	if mod.module_id.is_empty():
		mod.module_id = script_path.get_file().get_basename().replace("_module", "")
	if mod.display_name.is_empty():
		mod.display_name = mod.module_id.capitalize()
	if _modules.has(mod.module_id):
		mod.free()
		return

	mod.name = mod.module_id
	add_child(mod)
	_modules[mod.module_id] = mod

	var sm := get_node_or_null("/root/SaveManager")
	if sm != null and sm.has_method("get_module_state"):
		var saved: Dictionary = sm.get_module_state(mod.module_id, {})
		if not saved.is_empty():
			mod.load_state(saved)

	var eb := get_node_or_null("/root/EventBus")
	if eb != null:
		eb.activity_registered.emit(mod.module_id, mod.display_name)


func bind_world(world_root: Node) -> void:
	_world_root = world_root
	for mod in _modules.values():
		(mod as ActivityModule).initialize(world_root)


func get_module(module_id: String) -> ActivityModule:
	return _modules.get(module_id, null) as ActivityModule


func get_all_modules() -> Array[ActivityModule]:
	var result: Array[ActivityModule] = []
	for mod in _modules.values():
		result.append(mod as ActivityModule)
	return result


func collect_module_states() -> Dictionary:
	var out: Dictionary = {}
	for mod_id in _modules.keys():
		var mod := _modules[mod_id] as ActivityModule
		out[mod_id] = mod.save_state()
	return out


func apply_module_states(states: Dictionary) -> void:
	for mod_id in states.keys():
		if _modules.has(mod_id) and typeof(states[mod_id]) == TYPE_DICTIONARY:
			(_modules[mod_id] as ActivityModule).load_state(states[mod_id])


func _on_day_passed(day_index: int) -> void:
	for mod in _modules.values():
		(mod as ActivityModule).on_day_passed(day_index)
''',
    )

    write_file(
        "scripts/core/wanted_controller.gd",
        '''
extends Node

@export var max_wanted_level: int = 5
@export var heat_per_star: float = 100.0
@export var decay_delay_seconds: float = 12.0
@export var decay_rate_per_second: float = 14.0

var heat: float = 0.0
var wanted_level: int = 0
var _time_since_crime: float = 0.0


func _ready() -> void:
	add_to_group("wanted_controller")
	var sm := get_node_or_null("/root/SaveManager")
	if sm != null:
		wanted_level = clampi(int(sm.state.get("wanted_level", 0)), 0, max_wanted_level)
		heat = float(wanted_level) * heat_per_star
	_emit_wanted()


func _process(delta: float) -> void:
	if heat <= 0.0:
		return
	_time_since_crime += delta
	if _time_since_crime < decay_delay_seconds:
		return
	heat = maxf(0.0, heat - decay_rate_per_second * delta)
	var new_level := clampi(int(ceil(heat / heat_per_star)), 0, max_wanted_level)
	if new_level != wanted_level:
		wanted_level = new_level
		_sync_save_and_emit()


func add_heat(amount: float) -> void:
	if amount <= 0.0:
		return
	_time_since_crime = 0.0
	heat = minf(heat + amount, float(max_wanted_level) * heat_per_star)
	var new_level := clampi(int(ceil(heat / heat_per_star)), 0, max_wanted_level)
	if new_level != wanted_level:
		wanted_level = new_level
	_sync_save_and_emit()


func set_wanted_level(level: int) -> void:
	_time_since_crime = 0.0
	wanted_level = clampi(level, 0, max_wanted_level)
	heat = float(wanted_level) * heat_per_star
	_sync_save_and_emit()


func clear_wanted() -> void:
	heat = 0.0
	wanted_level = 0
	_time_since_crime = 0.0
	_sync_save_and_emit()


func _sync_save_and_emit() -> void:
	var sm := get_node_or_null("/root/SaveManager")
	if sm != null:
		sm.state["wanted_level"] = wanted_level
	_emit_wanted()


func _emit_wanted() -> void:
	var eb := get_node_or_null("/root/EventBus")
	if eb != null:
		eb.wanted_level_changed.emit(wanted_level, heat)
''',
    )

    write_file(
        "scripts/player/player_controller.gd",
        '''
extends CharacterBody3D

@export var walk_speed: float = 5.5
@export var sprint_speed: float = 9.5
@export var jump_velocity: float = 5.4
@export var rotation_speed: float = 10.0
@export var mouse_sensitivity: float = 0.0028
@export var interact_distance: float = 4.6
@export var max_exit_speed_mps: float = 2.5

var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)
var in_vehicle: bool = false
var current_vehicle: Node3D = null
var _nearby_vehicle: Node3D = null
var _last_prompt_visible: bool = false
var _last_prompt_text: String = ""
var _yaw: float = 0.0
var _pitch: float = -0.22

@onready var camera_pivot: Node3D = get_node_or_null("CameraPivot") as Node3D
@onready var player_camera: Camera3D = get_node_or_null("CameraPivot/SpringArm3D/Camera3D") as Camera3D
@onready var visual_mesh: Node3D = get_node_or_null("Visual") as Node3D
@onready var body_collider: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D


func _ready() -> void:
	add_to_group("player")
	collision_layer = 2
	collision_mask = 3
	if player_camera != null:
		player_camera.current = true
	var registry := get_node_or_null("/root/ModuleRegistry")
	if registry != null and registry.has_method("bind_world"):
		var world_root := get_parent()
		if world_root != null:
			registry.call_deferred("bind_world", world_root)


func _unhandled_input(event: InputEvent) -> void:
	if get_tree().paused:
		return

	if event is InputEventMouseMotion and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		var mm := event as InputEventMouseMotion
		_yaw -= mm.relative.x * mouse_sensitivity
		_pitch = clampf(_pitch - mm.relative.y * mouse_sensitivity, -1.05, 0.45)
		if camera_pivot != null:
			camera_pivot.rotation = Vector3(_pitch, _yaw, 0.0)

	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		if (event as InputEventMouseButton).button_index == MOUSE_BUTTON_RIGHT:
			if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
				Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
			else:
				Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

	if _action_just_pressed("interact_vehicle"):
		if in_vehicle:
			_try_exit_vehicle()
		elif _nearby_vehicle != null:
			_enter_vehicle(_nearby_vehicle)


func _physics_process(delta: float) -> void:
	if in_vehicle:
		if is_instance_valid(current_vehicle):
			global_position = current_vehicle.global_position + Vector3(0.0, 0.5, 0.0)
			_update_prompt(true, "Press F / E to exit %s" % current_vehicle.name)
		else:
			_force_exit_cleanup()
		return

	_scan_nearby_vehicle()

	if not is_on_floor():
		velocity.y -= gravity * delta
	elif _action_just_pressed("jump"):
		velocity.y = jump_velocity

	var input_vec := Vector2(
		_axis("move_left", "move_right"),
		_axis("move_forward", "move_back")
	)
	var move_dir := Vector3.ZERO
	if input_vec.length_squared() > 0.001:
		var cam_basis := Basis(Vector3.UP, _yaw)
		move_dir = (cam_basis * Vector3(input_vec.x, 0.0, input_vec.y)).normalized()

	var target_speed := sprint_speed if _action_pressed("sprint") else walk_speed
	if move_dir != Vector3.ZERO:
		velocity.x = move_dir.x * target_speed
		velocity.z = move_dir.z * target_speed
		if visual_mesh != null:
			var target_angle := atan2(move_dir.x, move_dir.z)
			visual_mesh.rotation.y = lerp_angle(visual_mesh.rotation.y, target_angle, rotation_speed * delta)
	else:
		velocity.x = move_toward(velocity.x, 0.0, target_speed * 8.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, target_speed * 8.0 * delta)

	move_and_slide()


func _scan_nearby_vehicle() -> void:
	var best: Node3D = null
	var best_dist := interact_distance
	for node in get_tree().get_nodes_in_group("vehicles"):
		if not (node is Node3D):
			continue
		var v := node as Node3D
		var d := global_position.distance_to(v.global_position)
		if d <= best_dist:
			best_dist = d
			best = v
	_nearby_vehicle = best
	if _nearby_vehicle != null:
		_update_prompt(true, "Press F / E to enter %s" % _nearby_vehicle.name)
	else:
		_update_prompt(false, "")


func _enter_vehicle(vehicle: Node3D) -> void:
	in_vehicle = true
	current_vehicle = vehicle
	velocity = Vector3.ZERO
	if visual_mesh != null:
		visual_mesh.visible = false
	if body_collider != null:
		body_collider.disabled = true

	vehicle.add_to_group("player_vehicle")
	if vehicle.has_method("set_player_controlled"):
		vehicle.call("set_player_controlled", true)
	elif vehicle.has_method("set_active"):
		vehicle.call("set_active", true)
	elif "is_player_controlled" in vehicle:
		vehicle.set("is_player_controlled", true)

	var veh_cam := vehicle.get_node_or_null("VehicleCamera") as Camera3D
	if veh_cam != null:
		veh_cam.current = true
	elif player_camera != null:
		player_camera.current = true

	var eb := get_node_or_null("/root/EventBus")
	if eb != null:
		eb.player_entered_vehicle.emit(vehicle)


func _try_exit_vehicle() -> void:
	if not is_instance_valid(current_vehicle):
		_force_exit_cleanup()
		return

	var speed := 0.0
	if current_vehicle is RigidBody3D:
		speed = (current_vehicle as RigidBody3D).linear_velocity.length()
	if speed > max_exit_speed_mps:
		var eb := get_node_or_null("/root/EventBus")
		if eb != null:
			eb.notify("Slow down below 2.5 m/s to exit vehicle.", 2.0)
		return

	var exited := current_vehicle
	var exit_pos := exited.global_position + (-exited.global_transform.basis.x * 2.3) + Vector3(0.0, 0.7, 0.0)
	_release_vehicle(exited)
	global_position = exit_pos
	_force_exit_cleanup()

	var eb2 := get_node_or_null("/root/EventBus")
	if eb2 != null:
		eb2.player_exited_vehicle.emit(exited)


func _release_vehicle(vehicle: Node3D) -> void:
	if not is_instance_valid(vehicle):
		return
	if vehicle.is_in_group("player_vehicle"):
		vehicle.remove_from_group("player_vehicle")
	if vehicle.has_method("set_player_controlled"):
		vehicle.call("set_player_controlled", false)
	elif vehicle.has_method("set_active"):
		vehicle.call("set_active", false)
	elif "is_player_controlled" in vehicle:
		vehicle.set("is_player_controlled", false)
	if vehicle.has_method("apply_parked_state"):
		vehicle.call("apply_parked_state")


func _force_exit_cleanup() -> void:
	in_vehicle = false
	current_vehicle = null
	if visual_mesh != null:
		visual_mesh.visible = true
	if body_collider != null:
		body_collider.disabled = false
	if player_camera != null:
		player_camera.current = true
	_update_prompt(false, "")


func _update_prompt(is_visible: bool, text: String) -> void:
	if is_visible == _last_prompt_visible and text == _last_prompt_text:
		return
	_last_prompt_visible = is_visible
	_last_prompt_text = text
	var eb := get_node_or_null("/root/EventBus")
	if eb != null:
		eb.vehicle_prompt_changed.emit(is_visible, text)


func _action_pressed(action_name: String) -> bool:
	return InputMap.has_action(action_name) and Input.is_action_pressed(action_name)


func _action_just_pressed(action_name: String) -> bool:
	return InputMap.has_action(action_name) and Input.is_action_just_pressed(action_name)


func _axis(neg_action: String, pos_action: String) -> float:
	var val := 0.0
	if _action_pressed(neg_action):
		val -= 1.0
	if _action_pressed(pos_action):
		val += 1.0
	return val
''',
    )

    write_file(
        "scripts/ui/hud_controller.gd",
        '''
extends CanvasLayer

@onready var cash_label: Label = get_node_or_null("Root/TopBar/CashLabel") as Label
@onready var day_label: Label = get_node_or_null("Root/TopBar/DayLabel") as Label
@onready var wanted_label: Label = get_node_or_null("Root/TopBar/WantedLabel") as Label
@onready var mission_label: Label = get_node_or_null("Root/MissionPanel/MissionLabel") as Label
@onready var speed_label: Label = get_node_or_null("Root/BottomRight/SpeedLabel") as Label
@onready var prompt_label: Label = get_node_or_null("Root/BottomCenter/PromptLabel") as Label
@onready var toast_label: Label = get_node_or_null("Root/ToastLabel") as Label
@onready var pause_panel: Control = get_node_or_null("Root/PauseOverlay") as Control
@onready var resume_btn: Button = get_node_or_null("Root/PauseOverlay/Center/Panel/VBox/ResumeButton") as Button
@onready var save_btn: Button = get_node_or_null("Root/PauseOverlay/Center/Panel/VBox/SaveButton") as Button
@onready var load_btn: Button = get_node_or_null("Root/PauseOverlay/Center/Panel/VBox/LoadButton") as Button
@onready var next_day_btn: Button = get_node_or_null("Root/PauseOverlay/Center/Panel/VBox/NextDayButton") as Button
@onready var quit_btn: Button = get_node_or_null("Root/PauseOverlay/Center/Panel/VBox/QuitButton") as Button

var _active_vehicle: Node3D = null
var _toast_timer: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("hud")
	if pause_panel != null:
		pause_panel.visible = false
	if toast_label != null:
		toast_label.visible = false
	if prompt_label != null:
		prompt_label.visible = false

	_wire_buttons()
	_wire_event_bus()
	_refresh_initial_state()


func _wire_buttons() -> void:
	if resume_btn != null:
		resume_btn.pressed.connect(func(): set_paused(false))
	if save_btn != null:
		save_btn.pressed.connect(_on_save_pressed)
	if load_btn != null:
		load_btn.pressed.connect(_on_load_pressed)
	if next_day_btn != null:
		next_day_btn.pressed.connect(_on_next_day_pressed)
	if quit_btn != null:
		quit_btn.pressed.connect(func(): get_tree().quit())


func _wire_event_bus() -> void:
	var eb := get_node_or_null("/root/EventBus")
	if eb == null:
		return
	eb.cash_changed.connect(_on_cash_changed)
	eb.wanted_level_changed.connect(_on_wanted_changed)
	eb.mission_started.connect(_on_mission_started)
	eb.mission_objective_updated.connect(_on_mission_objective_updated)
	eb.mission_completed.connect(_on_mission_completed)
	eb.mission_failed.connect(_on_mission_failed)
	eb.day_passed.connect(_on_day_passed)
	eb.player_entered_vehicle.connect(_on_player_entered_vehicle)
	eb.player_exited_vehicle.connect(_on_player_exited_vehicle)
	eb.vehicle_prompt_changed.connect(_on_vehicle_prompt_changed)
	eb.notification_posted.connect(_on_notification_posted)


func _refresh_initial_state() -> void:
	var sm := get_node_or_null("/root/SaveManager")
	if sm != null:
		_on_cash_changed(sm.get_cash(), 0)
		_on_day_passed(sm.get_day())
		_on_wanted_changed(int(sm.state.get("wanted_level", 0)), 0.0)
	if mission_label != null:
		mission_label.text = "Iron Bay — Free Roam (Drive to Coastal Drop or Dockside Pickup)"


func _unhandled_input(event: InputEvent) -> void:
	if InputMap.has_action("pause") and event.is_action_pressed("pause"):
		set_paused(not get_tree().paused)
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0 and toast_label != null:
			toast_label.visible = false

	if speed_label != null:
		if is_instance_valid(_active_vehicle) and _active_vehicle is RigidBody3D:
			var kmh := (_active_vehicle as RigidBody3D).linear_velocity.length() * 3.6
			speed_label.text = "%d km/h  |  %s" % [int(round(kmh)), _active_vehicle.name]
		else:
			speed_label.text = "ON FOOT  |  RMB: Camera"


func set_paused(paused: bool) -> void:
	get_tree().paused = paused
	if pause_panel != null:
		pause_panel.visible = paused
	if paused:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	var eb := get_node_or_null("/root/EventBus")
	if eb != null:
		eb.pause_toggled.emit(paused)


func _on_save_pressed() -> void:
	var sm := get_node_or_null("/root/SaveManager")
	if sm != null and sm.save_game():
		_on_notification_posted("Game saved to iron_bay_save.json", 3.0)


func _on_load_pressed() -> void:
	var sm := get_node_or_null("/root/SaveManager")
	if sm != null and sm.load_game():
		_refresh_initial_state()
		_on_notification_posted("Save file loaded.", 3.0)


func _on_next_day_pressed() -> void:
	var sm := get_node_or_null("/root/SaveManager")
	if sm != null:
		var d: int = sm.advance_day()
		_on_notification_posted("Advanced to Day %d." % d, 3.0)


func _on_cash_changed(new_total: int, _delta: int) -> void:
	if cash_label != null:
		cash_label.text = "$%d" % new_total


func _on_day_passed(day_index: int) -> void:
	if day_label != null:
		day_label.text = "DAY %d" % day_index


func _on_wanted_changed(level: int, _heat: float) -> void:
	if wanted_label == null:
		return
	if level <= 0:
		wanted_label.text = "WANTED: CLEAR"
	else:
		wanted_label.text = "WANTED: %s" % "*".repeat(clampi(level, 1, 5))


func _on_mission_started(_mission_id: String, title: String) -> void:
	if mission_label != null:
		mission_label.text = "MISSION: %s" % title


func _on_mission_objective_updated(_mission_id: String, objective_text: String) -> void:
	if mission_label != null:
		mission_label.text = "OBJECTIVE: %s" % objective_text


func _on_mission_completed(mission_id: String, reward: int) -> void:
	if mission_label != null:
		mission_label.text = "COMPLETED: %s (+$%d)" % [mission_id, reward]
	_on_notification_posted("Mission Complete: %s (+$%d)" % [mission_id, reward], 4.0)


func _on_mission_failed(mission_id: String, reason: String) -> void:
	if mission_label != null:
		mission_label.text = "FAILED: %s — %s" % [mission_id, reason]


func _on_player_entered_vehicle(vehicle: Node) -> void:
	_active_vehicle = vehicle as Node3D


func _on_player_exited_vehicle(_vehicle: Node) -> void:
	_active_vehicle = null


func _on_vehicle_prompt_changed(is_visible: bool, prompt_text: String) -> void:
	if prompt_label != null:
		prompt_label.visible = is_visible
		prompt_label.text = prompt_text


func _on_notification_posted(message: String, duration: float) -> void:
	if toast_label != null:
		toast_label.text = message
		toast_label.visible = true
		_toast_timer = maxf(duration, 1.5)
''',
    )

    dl_extends = inspect_extends("scripts/core/data_loader.gd")
    if dl_extends in ("", "Node"):
        print(f"[INFO] data_loader.gd extends '{dl_extends or 'Node'}' — direct autoload.")
        return "res://scripts/core/data_loader.gd"

    print(f"[INFO] data_loader.gd extends '{dl_extends}' — wrapping with Node autoload.")
    write_file(
        "scripts/core/data_loader_autoload.gd",
        '''
extends Node

const DataLoaderScript := preload("res://scripts/core/data_loader.gd")
var _impl: Variant = null


func _ready() -> void:
	_impl = DataLoaderScript.new()


func load_json(path: String) -> Variant:
	if _impl != null and _impl.has_method("load_json"):
		return _impl.call("load_json", path)
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var text := f.get_as_text()
	f.close()
	return JSON.parse_string(text)


func get_impl() -> Variant:
	return _impl
''',
    )
    return "res://scripts/core/data_loader_autoload.gd"


def write_hud_scene() -> None:
    write_file(
        "scenes/ui/hud_minimal.tscn",
        '''
[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://scripts/ui/hud_controller.gd" id="1_hud"]

[node name="HUDMinimal" type="CanvasLayer"]
script = ExtResource("1_hud")

[node name="Root" type="Control" parent="."]
layout_mode = 3
anchors_preset = 15
anchor_right = 1.0
anchor_bottom = 1.0
grow_horizontal = 2
grow_vertical = 2
mouse_filter = 2

[node name="TopBar" type="HBoxContainer" parent="Root"]
layout_mode = 1
anchors_preset = 10
anchor_right = 1.0
offset_left = 20.0
offset_top = 16.0
offset_right = -20.0
offset_bottom = 52.0
grow_horizontal = 2
theme_override_constants/separation = 24

[node name="CashLabel" type="Label" parent="Root/TopBar"]
layout_mode = 2
theme_override_font_sizes/font_size = 22
text = "$2500"

[node name="DayLabel" type="Label" parent="Root/TopBar"]
layout_mode = 2
theme_override_font_sizes/font_size = 20
text = "DAY 1"

[node name="WantedLabel" type="Label" parent="Root/TopBar"]
layout_mode = 2
theme_override_font_sizes/font_size = 20
text = "WANTED: CLEAR"

[node name="MissionPanel" type="PanelContainer" parent="Root"]
layout_mode = 1
offset_left = 20.0
offset_top = 62.0
offset_right = 560.0
offset_bottom = 104.0

[node name="MissionLabel" type="Label" parent="Root/MissionPanel"]
layout_mode = 2
theme_override_font_sizes/font_size = 16
text = "Iron Bay — Free Roam"

[node name="ToastLabel" type="Label" parent="Root"]
visible = false
layout_mode = 1
anchors_preset = 5
anchor_left = 0.5
anchor_right = 0.5
offset_left = -260.0
offset_top = 116.0
offset_right = 260.0
offset_bottom = 152.0
grow_horizontal = 2
theme_override_font_sizes/font_size = 18
horizontal_alignment = 1
text = ""

[node name="BottomCenter" type="CenterContainer" parent="Root"]
layout_mode = 1
anchors_preset = 7
anchor_left = 0.5
anchor_top = 1.0
anchor_right = 0.5
anchor_bottom = 1.0
offset_left = -240.0
offset_top = -84.0
offset_right = 240.0
offset_bottom = -36.0
grow_horizontal = 2
grow_vertical = 0

[node name="PromptLabel" type="Label" parent="Root/BottomCenter"]
visible = false
layout_mode = 2
theme_override_font_sizes/font_size = 20
text = "Press F / E to enter vehicle"

[node name="BottomRight" type="PanelContainer" parent="Root"]
layout_mode = 1
anchors_preset = 3
anchor_left = 1.0
anchor_top = 1.0
anchor_right = 1.0
anchor_bottom = 1.0
offset_left = -290.0
offset_top = -64.0
offset_right = -20.0
offset_bottom = -20.0
grow_horizontal = 0
grow_vertical = 0

[node name="SpeedLabel" type="Label" parent="Root/BottomRight"]
layout_mode = 2
theme_override_font_sizes/font_size = 18
horizontal_alignment = 2
text = "ON FOOT"

[node name="PauseOverlay" type="ColorRect" parent="Root"]
visible = false
layout_mode = 1
anchors_preset = 15
anchor_right = 1.0
anchor_bottom = 1.0
grow_horizontal = 2
grow_vertical = 2
color = Color(0.04, 0.06, 0.1, 0.72)

[node name="Center" type="CenterContainer" parent="Root/PauseOverlay"]
layout_mode = 1
anchors_preset = 15
anchor_right = 1.0
anchor_bottom = 1.0
grow_horizontal = 2
grow_vertical = 2

[node name="Panel" type="PanelContainer" parent="Root/PauseOverlay/Center"]
custom_minimum_size = Vector2(320, 0)
layout_mode = 2

[node name="VBox" type="VBoxContainer" parent="Root/PauseOverlay/Center/Panel"]
layout_mode = 2
theme_override_constants/separation = 12

[node name="Title" type="Label" parent="Root/PauseOverlay/Center/Panel/VBox"]
layout_mode = 2
theme_override_font_sizes/font_size = 24
horizontal_alignment = 1
text = "IRON BAY — PAUSED"

[node name="ResumeButton" type="Button" parent="Root/PauseOverlay/Center/Panel/VBox"]
layout_mode = 2
text = "Resume"

[node name="SaveButton" type="Button" parent="Root/PauseOverlay/Center/Panel/VBox"]
layout_mode = 2
text = "Save Game"

[node name="LoadButton" type="Button" parent="Root/PauseOverlay/Center/Panel/VBox"]
layout_mode = 2
text = "Load Game"

[node name="NextDayButton" type="Button" parent="Root/PauseOverlay/Center/Panel/VBox"]
layout_mode = 2
text = "Advance Day (+1)"

[node name="QuitButton" type="Button" parent="Root/PauseOverlay/Center/Panel/VBox"]
layout_mode = 2
text = "Quit"
''',
    )


def build_export_property_lines(
    exports: list[tuple[str, str, str]],
    mapping: dict[str, str],
) -> str:
    lines: list[str] = []
    for _ann, var_name, type_hint in exports:
        key = var_name.lower()
        for pattern_key, value_literal in mapping.items():
            if key == pattern_key or pattern_key in key:
                if type_hint == "NodePath" and not value_literal.startswith("NodePath("):
                    continue
                if type_hint == "String" and not value_literal.startswith('"'):
                    continue
                lines.append(f"{var_name} = {value_literal}")
                break
    return ("\n".join(lines) + "\n") if lines else ""


def write_vertical_slice_world_scene() -> None:
    mr_exports = inspect_gd_exports("scripts/missions/mission_runner.gd")
    vc_exports = inspect_gd_exports("scripts/vehicles/vehicle_controller.gd")
    vc_extends = inspect_extends("scripts/vehicles/vehicle_controller.gd")

    print(f"[INSPECT] mission_runner.gd exports: {mr_exports or 'none detected'}")
    print(f"[INSPECT] vehicle_controller.gd extends='{vc_extends or 'unknown'}' exports: {vc_exports or 'none detected'}")

    vehicle_node_type = "VehicleBody3D"
    if vc_extends in ("CharacterBody3D", "RigidBody3D", "VehicleBody3D", "Node3D"):
        vehicle_node_type = vc_extends

    mr_mapping = {
        "player_path": 'NodePath("../../Player")',
        "player_node_path": 'NodePath("../../Player")',
        "player": 'NodePath("../../Player")',
        "hud_path": 'NodePath("../../UI/HUDMinimal")',
        "hud": 'NodePath("../../UI/HUDMinimal")',
        "coastal_drop": 'NodePath("../../MissionZones/CoastalDropZone")',
        "drop_zone": 'NodePath("../../MissionZones/CoastalDropZone")',
        "dockside_pickup": 'NodePath("../../MissionZones/DocksidePickupZone")',
        "pickup_zone": 'NodePath("../../MissionZones/DocksidePickupZone")',
        "vehicle_path": 'NodePath("../../Vehicles/SedanSport01")',
        "starting_mission": '"res://data/missions/m01_coastal_drop.json"',
        "mission_path": '"res://data/missions/m01_coastal_drop.json"',
        "initial_mission_id": '"m01_coastal_drop"',
    }
    mr_props = build_export_property_lines(mr_exports, mr_mapping)

    sedan_mapping = {
        "config_path": '"res://data/vehicles/sedan_sport_01.json"',
        "vehicle_data_path": '"res://data/vehicles/sedan_sport_01.json"',
        "data_path": '"res://data/vehicles/sedan_sport_01.json"',
        "vehicle_id": '"sedan_sport_01"',
        "camera_path": 'NodePath("VehicleCamera")',
    }
    pickup_mapping = {
        "config_path": '"res://data/vehicles/pickup_utility_01.json"',
        "vehicle_data_path": '"res://data/vehicles/pickup_utility_01.json"',
        "data_path": '"res://data/vehicles/pickup_utility_01.json"',
        "vehicle_id": '"pickup_utility_01"',
        "camera_path": 'NodePath("VehicleCamera")',
    }
    sedan_props = build_export_property_lines(vc_exports, sedan_mapping)
    pickup_props = build_export_property_lines(vc_exports, pickup_mapping)

    def wheel_block(parent_name: str, is_vehicle_body: bool) -> str:
        if not is_vehicle_body:
            return ""
        return f'''
[node name="WheelFL" type="VehicleWheel3D" parent="Vehicles/{parent_name}"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, -0.95, 0.38, 1.45)
use_as_steering = true
wheel_radius = 0.38
wheel_rest_length = 0.18
suspension_stiffness = 38.0
damping_compression = 0.85
damping_relaxation = 0.9

[node name="WheelFR" type="VehicleWheel3D" parent="Vehicles/{parent_name}"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0.95, 0.38, 1.45)
use_as_steering = true
wheel_radius = 0.38
wheel_rest_length = 0.18
suspension_stiffness = 38.0
damping_compression = 0.85
damping_relaxation = 0.9

[node name="WheelRL" type="VehicleWheel3D" parent="Vehicles/{parent_name}"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, -0.95, 0.38, -1.45)
use_as_traction = true
wheel_radius = 0.38
wheel_rest_length = 0.18
suspension_stiffness = 38.0
damping_compression = 0.85
damping_relaxation = 0.9

[node name="WheelRR" type="VehicleWheel3D" parent="Vehicles/{parent_name}"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0.95, 0.38, -1.45)
use_as_traction = true
wheel_radius = 0.38
wheel_rest_length = 0.18
suspension_stiffness = 38.0
damping_compression = 0.85
damping_relaxation = 0.9
'''

    is_vb = vehicle_node_type == "VehicleBody3D"

    scene_body = f'''
[ext_resource type="Script" path="res://scripts/player/player_controller.gd" id="1_player"]
[ext_resource type="Script" path="res://scripts/vehicles/vehicle_controller.gd" id="2_vehicle"]
[ext_resource type="Script" path="res://scripts/core/wanted_controller.gd" id="3_wanted"]
[ext_resource type="Script" path="res://scripts/missions/mission_runner.gd" id="4_mission"]
[ext_resource type="PackedScene" path="res://scenes/ui/hud_minimal.tscn" id="5_hud"]

[sub_resource type="ProceduralSkyMaterial" id="SkyMat_1"]
sky_top_color = Color(0.16, 0.36, 0.62, 1)
sky_horizon_color = Color(0.68, 0.78, 0.88, 1)
ground_bottom_color = Color(0.14, 0.16, 0.18, 1)

[sub_resource type="Sky" id="Sky_1"]
sky_material = SubResource("SkyMat_1")

[sub_resource type="Environment" id="Env_1"]
background_mode = 2
sky = SubResource("Sky_1")
tonemap_mode = 2
glow_enabled = false

[sub_resource type="BoxShape3D" id="GroundShape_1"]
size = Vector3(640, 2, 640)

[sub_resource type="BoxMesh" id="GroundMesh_1"]
size = Vector3(640, 2, 640)

[sub_resource type="StandardMaterial3D" id="MatAsphalt_1"]
albedo_color = Color(0.2, 0.22, 0.25, 1)
roughness = 0.9

[sub_resource type="StandardMaterial3D" id="MatRoad_1"]
albedo_color = Color(0.12, 0.13, 0.15, 1)
roughness = 0.85

[sub_resource type="StandardMaterial3D" id="MatWater_1"]
albedo_color = Color(0.06, 0.28, 0.44, 1)
roughness = 0.22

[sub_resource type="StandardMaterial3D" id="MatConcrete_1"]
albedo_color = Color(0.54, 0.56, 0.58, 1)
roughness = 0.85

[sub_resource type="StandardMaterial3D" id="MatSedan_1"]
albedo_color = Color(0.84, 0.16, 0.18, 1)
metallic = 0.35
roughness = 0.35

[sub_resource type="StandardMaterial3D" id="MatPickup_1"]
albedo_color = Color(0.14, 0.42, 0.76, 1)
metallic = 0.25
roughness = 0.45

[sub_resource type="StandardMaterial3D" id="MatPlayer_1"]
albedo_color = Color(0.92, 0.74, 0.24, 1)
roughness = 0.6

[sub_resource type="StandardMaterial3D" id="MatZoneCoastal_1"]
transparency = 1
albedo_color = Color(0.15, 0.88, 0.48, 0.38)
emission_enabled = true
emission = Color(0.15, 0.88, 0.48, 1)
emission_energy_multiplier = 1.2

[sub_resource type="StandardMaterial3D" id="MatZoneDock_1"]
transparency = 1
albedo_color = Color(0.22, 0.65, 1.0, 0.38)
emission_enabled = true
emission = Color(0.22, 0.65, 1.0, 1)
emission_energy_multiplier = 1.2

[sub_resource type="CapsuleShape3D" id="PlayerShape_1"]
radius = 0.42
height = 1.78

[sub_resource type="CapsuleMesh" id="PlayerMesh_1"]
radius = 0.4
height = 1.75

[sub_resource type="BoxShape3D" id="SedanShape_1"]
size = Vector3(2.0, 1.15, 4.4)

[sub_resource type="BoxMesh" id="SedanMesh_1"]
size = Vector3(2.0, 1.15, 4.4)

[sub_resource type="BoxShape3D" id="PickupShape_1"]
size = Vector3(2.15, 1.4, 5.0)

[sub_resource type="BoxMesh" id="PickupMesh_1"]
size = Vector3(2.15, 1.4, 5.0)

[sub_resource type="CylinderShape3D" id="ZoneShape_1"]
height = 4.0
radius = 6.5

[sub_resource type="CylinderMesh" id="ZoneMesh_1"]
top_radius = 6.2
bottom_radius = 6.2
height = 3.2

[sub_resource type="BoxMesh" id="RoadNS_1"]
size = Vector3(14, 0.08, 460)

[sub_resource type="BoxMesh" id="RoadEW_1"]
size = Vector3(320, 0.08, 14)

[sub_resource type="BoxMesh" id="WaterMesh_1"]
size = Vector3(260, 0.5, 640)

[sub_resource type="BoxShape3D" id="TowerShape_1"]
size = Vector3(24, 28, 24)

[sub_resource type="BoxMesh" id="TowerMesh_1"]
size = Vector3(24, 28, 24)

[sub_resource type="BoxShape3D" id="WarehouseShape_1"]
size = Vector3(34, 11, 20)

[sub_resource type="BoxMesh" id="WarehouseMesh_1"]
size = Vector3(34, 11, 20)

[node name="VerticalSliceWorld" type="Node3D"]

[node name="WorldEnvironment" type="WorldEnvironment" parent="."]
environment = SubResource("Env_1")

[node name="DirectionalLight3D" type="DirectionalLight3D" parent="."]
transform = Transform3D(0.866025, -0.353553, 0.353553, 0, 0.707107, 0.707107, -0.5, -0.612372, 0.612372, 0, 48, 0)
shadow_enabled = true
directional_shadow_max_distance = 180.0

[node name="District" type="Node3D" parent="."]

[node name="Ground" type="StaticBody3D" parent="District"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, -1, 0)
collision_layer = 1
collision_mask = 1

[node name="CollisionShape3D" type="CollisionShape3D" parent="District/Ground"]
shape = SubResource("GroundShape_1")

[node name="MeshInstance3D" type="MeshInstance3D" parent="District/Ground"]
mesh = SubResource("GroundMesh_1")
surface_material_override/0 = SubResource("MatAsphalt_1")

[node name="RoadNorthSouth" type="MeshInstance3D" parent="District"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0.05, 20)
mesh = SubResource("RoadNS_1")
surface_material_override/0 = SubResource("MatRoad_1")

[node name="RoadEastWest" type="MeshInstance3D" parent="District"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0.06, 0)
mesh = SubResource("RoadEW_1")
surface_material_override/0 = SubResource("MatRoad_1")

[node name="IronBayWater" type="MeshInstance3D" parent="District"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, -240, -0.3, 40)
mesh = SubResource("WaterMesh_1")
surface_material_override/0 = SubResource("MatWater_1")

[node name="BlockoutTowerNorth" type="StaticBody3D" parent="District"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 32, 14, -40)
collision_layer = 1
collision_mask = 1

[node name="CollisionShape3D" type="CollisionShape3D" parent="District/BlockoutTowerNorth"]
shape = SubResource("TowerShape_1")

[node name="MeshInstance3D" type="MeshInstance3D" parent="District/BlockoutTowerNorth"]
mesh = SubResource("TowerMesh_1")
surface_material_override/0 = SubResource("MatConcrete_1")

[node name="BlockoutTowerSouth" type="StaticBody3D" parent="District"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 36, 14, 58)
collision_layer = 1
collision_mask = 1

[node name="CollisionShape3D" type="CollisionShape3D" parent="District/BlockoutTowerSouth"]
shape = SubResource("TowerShape_1")

[node name="MeshInstance3D" type="MeshInstance3D" parent="District/BlockoutTowerSouth"]
mesh = SubResource("TowerMesh_1")
surface_material_override/0 = SubResource("MatConcrete_1")

[node name="HarborWarehouse" type="StaticBody3D" parent="District"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, -48, 5.5, 140)
collision_layer = 1
collision_mask = 1

[node name="CollisionShape3D" type="CollisionShape3D" parent="District/HarborWarehouse"]
shape = SubResource("WarehouseShape_1")

[node name="MeshInstance3D" type="MeshInstance3D" parent="District/HarborWarehouse"]
mesh = SubResource("WarehouseMesh_1")
surface_material_override/0 = SubResource("MatConcrete_1")

[node name="DockWarehouse" type="StaticBody3D" parent="District"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 74, 5.5, -110)
collision_layer = 1
collision_mask = 1

[node name="CollisionShape3D" type="CollisionShape3D" parent="District/DockWarehouse"]
shape = SubResource("WarehouseShape_1")

[node name="MeshInstance3D" type="MeshInstance3D" parent="District/DockWarehouse"]
mesh = SubResource("WarehouseMesh_1")
surface_material_override/0 = SubResource("MatConcrete_1")

[node name="Player" type="CharacterBody3D" parent="." groups=["player"]]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 1, 0)
collision_layer = 2
collision_mask = 3
script = ExtResource("1_player")

[node name="CollisionShape3D" type="CollisionShape3D" parent="Player"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0.9, 0)
shape = SubResource("PlayerShape_1")

[node name="Visual" type="MeshInstance3D" parent="Player"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0.9, 0)
mesh = SubResource("PlayerMesh_1")
surface_material_override/0 = SubResource("MatPlayer_1")

[node name="CameraPivot" type="Node3D" parent="Player"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 1.65, 0)

[node name="SpringArm3D" type="SpringArm3D" parent="Player/CameraPivot"]
spring_length = 6.0
collision_mask = 1

[node name="Camera3D" type="Camera3D" parent="Player/CameraPivot/SpringArm3D"]
current = true
fov = 72.0

[node name="Vehicles" type="Node3D" parent="."]

[node name="SedanSport01" type="{vehicle_node_type}" parent="Vehicles" groups=["vehicles"]]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 8, 1, 6)
collision_layer = 1
collision_mask = 1
script = ExtResource("2_vehicle")
{sedan_props}
[node name="CollisionShape3D" type="CollisionShape3D" parent="Vehicles/SedanSport01"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0.8, 0)
shape = SubResource("SedanShape_1")

[node name="ChassisMesh" type="MeshInstance3D" parent="Vehicles/SedanSport01"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0.8, 0)
mesh = SubResource("SedanMesh_1")
surface_material_override/0 = SubResource("MatSedan_1")

[node name="VehicleCamera" type="Camera3D" parent="Vehicles/SedanSport01"]
transform = Transform3D(-1, 0, 0, 0, 0.978148, 0.207912, 0, 0.207912, -0.978148, 0, 3.2, -7.2)
fov = 75.0
{wheel_block("SedanSport01", is_vb)}
[node name="PickupUtility01" type="{vehicle_node_type}" parent="Vehicles" groups=["vehicles"]]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, -8, 1, 10)
collision_layer = 1
collision_mask = 1
script = ExtResource("2_vehicle")
{pickup_props}
[node name="CollisionShape3D" type="CollisionShape3D" parent="Vehicles/PickupUtility01"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0.9, 0)
shape = SubResource("PickupShape_1")

[node name="ChassisMesh" type="MeshInstance3D" parent="Vehicles/PickupUtility01"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0.9, 0)
mesh = SubResource("PickupMesh_1")
surface_material_override/0 = SubResource("MatPickup_1")

[node name="VehicleCamera" type="Camera3D" parent="Vehicles/PickupUtility01"]
transform = Transform3D(-1, 0, 0, 0, 0.978148, 0.207912, 0, 0.207912, -0.978148, 0, 3.5, -7.8)
fov = 75.0
{wheel_block("PickupUtility01", is_vb)}
[node name="MissionZones" type="Node3D" parent="."]

[node name="CoastalDropZone" type="Area3D" parent="MissionZones" groups=["mission_zones"]]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, -85, 0.5, 190)
collision_layer = 1
collision_mask = 3

[node name="CollisionShape3D" type="CollisionShape3D" parent="MissionZones/CoastalDropZone"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 1.5, 0)
shape = SubResource("ZoneShape_1")

[node name="BeaconMesh" type="MeshInstance3D" parent="MissionZones/CoastalDropZone"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 1.5, 0)
mesh = SubResource("ZoneMesh_1")
surface_material_override/0 = SubResource("MatZoneCoastal_1")

[node name="DocksidePickupZone" type="Area3D" parent="MissionZones" groups=["mission_zones"]]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 45, 0.5, -120)
collision_layer = 1
collision_mask = 3

[node name="CollisionShape3D" type="CollisionShape3D" parent="MissionZones/DocksidePickupZone"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 1.5, 0)
shape = SubResource("ZoneShape_1")

[node name="BeaconMesh" type="MeshInstance3D" parent="MissionZones/DocksidePickupZone"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 1.5, 0)
mesh = SubResource("ZoneMesh_1")
surface_material_override/0 = SubResource("MatZoneDock_1")

[node name="Systems" type="Node" parent="."]

[node name="WantedController" type="Node" parent="Systems"]
script = ExtResource("3_wanted")

[node name="MissionRunner" type="Node" parent="Systems"]
script = ExtResource("4_mission")
{mr_props}
[node name="UI" type="Node" parent="."]

[node name="HUDMinimal" parent="UI" instance=ExtResource("5_hud")]
'''

    ext_count = len(re.findall(r"^\[ext_resource ", scene_body, re.MULTILINE))
    sub_count = len(re.findall(r"^\[sub_resource ", scene_body, re.MULTILINE))
    load_steps = ext_count + sub_count + 1
    header = f"[gd_scene load_steps={load_steps} format=3]\n\n"
    write_file("scenes/main/vertical_slice_world.tscn", header + scene_body.lstrip("\n"))


def _key_event(physical_keycode: int) -> str:
    return (
        'Object(InputEventKey,"resource_local_to_scene":false,"resource_name":"",'
        '"device":-1,"window_id":0,"alt_pressed":false,"shift_pressed":false,'
        '"ctrl_pressed":false,"meta_pressed":false,"pressed":false,"keycode":0,'
        f'"physical_keycode":{physical_keycode},"key_label":0,"unicode":0,'
        '"location":0,"echo":false,"script":null)'
    )


def _input_action_value(keycodes: list[int]) -> str:
    events = ", ".join(_key_event(code) for code in keycodes)
    return f'{{"deadzone": 0.5, "events": [{events}]}}'


def patch_project_godot(data_loader_res_path: str) -> None:
    pg_path = ROOT / "project.godot"
    if not pg_path.exists():
        pg_path.write_text('config_version=5\n\n[application]\nconfig/name="GTA District Sim"\n', encoding="utf-8")

    bak_path = ROOT / "project.godot.bak"
    if not bak_path.exists():
        shutil.copy2(pg_path, bak_path)
        print("[BACKUP] project.godot -> project.godot.bak")

    raw_lines = pg_path.read_text(encoding="utf-8").splitlines()
    sections: list[tuple[str, list[str]]] = []
    cur_sec = "__HEADER__"
    cur_lines: list[str] = []
    for line in raw_lines:
        m = re.match(r"^\s*\[([^\]]+)\]\s*$", line)
        if m:
            sections.append((cur_sec, cur_lines))
            cur_sec = m.group(1).strip()
            cur_lines = []
        else:
            cur_lines.append(line)
    sections.append((cur_sec, cur_lines))

    sec_map: dict[str, list[str]] = {}
    sec_order: list[str] = []
    for sec_name, lines in sections:
        if sec_name not in sec_map:
            sec_order.append(sec_name)
            sec_map[sec_name] = list(lines)
        else:
            sec_map[sec_name].extend(lines)

    def set_kv(section: str, key: str, value: str, overwrite: bool = True) -> None:
        if section not in sec_map:
            sec_order.append(section)
            sec_map[section] = []
        lines = sec_map[section]
        prefix = f"{key}="
        for idx, line in enumerate(lines):
            if line.strip().startswith(prefix):
                if overwrite:
                    lines[idx] = f"{key}={value}"
                return
        insert_at = len(lines)
        while insert_at > 0 and lines[insert_at - 1].strip() == "":
            insert_at -= 1
        lines.insert(insert_at, f"{key}={value}")

    set_kv("application", "run/main_scene", '"res://scenes/main/vertical_slice_world.tscn"', True)
    set_kv("application", "run/max_fps", "60", True)
    set_kv("autoload", "EventBus", '"*res://scripts/core/event_bus.gd"', True)
    set_kv("autoload", "SaveManager", '"*res://scripts/core/save_manager.gd"', True)
    set_kv("autoload", "DataLoader", f'"*{data_loader_res_path}"', True)
    set_kv("autoload", "ModuleRegistry", '"*res://scripts/core/module_registry.gd"', True)

    required_inputs = {
        "move_forward": [87, 4194320],
        "move_back": [83, 4194322],
        "move_left": [65, 4194319],
        "move_right": [68, 4194321],
        "jump": [32],
        "sprint": [4194325],
        "interact_vehicle": [70, 69],
        "brake": [32, 83],
        "pause": [4194305],
    }
    for action_name, codes in required_inputs.items():
        set_kv("input", action_name, _input_action_value(codes), overwrite=False)

    set_kv("physics", "common/physics_ticks_per_second", "30", True)
    set_kv("physics", "common/physics_interpolation", "true", True)
    set_kv("rendering", "rendering_device/driver.macos", '"metal"', True)
    set_kv("rendering", "anti_aliasing/quality/msaa_3d", "1", True)
    set_kv("rendering", "lights_and_shadows/directional_shadow/size", "2048", True)

    out_lines: list[str] = []
    for sec_name in sec_order:
        lines = sec_map[sec_name]
        while lines and lines[-1].strip() == "":
            lines.pop()
        if sec_name != "__HEADER__":
            if out_lines:
                out_lines.append("")
            out_lines.append(f"[{sec_name}]")
        out_lines.extend(lines)
    out_lines.append("")
    pg_path.write_text("\n".join(out_lines), encoding="utf-8")
    print("[PATCH] project.godot updated cleanly.")


def main() -> int:
    ensure_dirs()
    dl_res = write_core_scripts()
    write_hud_scene()
    write_vertical_slice_world_scene()
    patch_project_godot(dl_res)
    print("[OK] Batch 1 complete.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
