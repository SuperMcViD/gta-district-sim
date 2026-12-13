class_name MissionRunner
extends Node

signal mission_started(mission_data: Dictionary)
signal objective_updated(objective: Dictionary, step_index: int, total_steps: int, remaining_sec: float)
signal mission_completed(mission_data: Dictionary)
signal mission_failed(mission_data: Dictionary, reason: String)

@export var auto_start_mission_id: String = "m01_coastal_drop"
@export var data_loader_path: NodePath
@export var state_machine_path: NodePath
@export var player_path: NodePath
@export var vehicles_root_path: NodePath

var _loader: DataLoader
var _state_machine: GameStateMachine
var _player: Node3D
var _vehicles_root: Node

var _active_mission: Dictionary = {}
var _objectives: Array = []
var _current_index: int = -1
var _time_remaining: float = -1.0
var _is_running: bool = false


func _ready() -> void:
	_loader = get_node_or_null(data_loader_path) as DataLoader
	_state_machine = get_node_or_null(state_machine_path) as GameStateMachine
	_player = get_node_or_null(player_path) as Node3D
	_vehicles_root = get_node_or_null(vehicles_root_path)

	if _loader != null and not auto_start_mission_id.is_empty():
		start_mission(auto_start_mission_id)


func start_mission(mission_id: String) -> bool:
	if _loader == null:
		push_warning("MissionRunner: DataLoader not assigned.")
		return false

	var spec := _loader.get_mission(mission_id)
	if spec.is_empty():
		push_warning("MissionRunner: mission not found: " + mission_id)
		return false

	var raw_objs: Variant = spec.get("objectives", [])
	if typeof(raw_objs) != TYPE_ARRAY or raw_objs.is_empty():
		push_warning("MissionRunner: mission has no objectives: " + mission_id)
		return false

	_active_mission = spec
	_objectives = raw_objs
	_current_index = 0
	_is_running = true

	if spec.has("time_limit_sec") and spec["time_limit_sec"] != null:
		_time_remaining = float(spec["time_limit_sec"])
	else:
		_time_remaining = -1.0

	mission_started.emit(_active_mission)
	_emit_current_objective()
	return true


func _physics_process(delta: float) -> void:
	if not _is_running or _current_index < 0 or _current_index >= _objectives.size():
		return

	if _time_remaining > 0.0:
		_time_remaining = maxf(_time_remaining - delta, 0.0)
		if is_zero_approx(_time_remaining):
			_fail("Time expired")
			return

	var obj: Dictionary = _objectives[_current_index]
	var obj_type := String(obj.get("type", ""))
	var target_pos := DataLoader.arr_to_vec3(obj.get("target_pos", [0, 0, 0]))
	var radius_m := float(obj.get("radius_m", 5.0))
	var req_veh_id := String(obj.get("required_vehicle_id", ""))

	var completed := false
	match obj_type:
		"reach_point":
			completed = _check_reach_point(target_pos, radius_m)
		"enter_vehicle":
			completed = _check_enter_vehicle(req_veh_id)
		"deliver_vehicle":
			completed = _check_deliver_vehicle(target_pos, radius_m, req_veh_id)
		"evade_heat":
			completed = _check_evade_heat()
		_:
			push_warning("MissionRunner: unsupported objective type: " + obj_type)

	_emit_current_objective()

	if completed:
		_advance_objective()


func _check_reach_point(target_pos: Vector3, radius_m: float) -> bool:
	var actor := _get_active_actor()
	if actor == null:
		return false
	return actor.global_position.distance_to(target_pos) <= radius_m


func _check_enter_vehicle(required_vehicle_id: String) -> bool:
	if _state_machine == null or _state_machine.current_state != GameStateMachine.STATE_IN_VEHICLE:
		return false
	var veh := _state_machine.active_vehicle
	if veh == null:
		return false
	if required_vehicle_id.is_empty():
		return true
	return veh.vehicle_id == required_vehicle_id


func _check_deliver_vehicle(target_pos: Vector3, radius_m: float, required_vehicle_id: String) -> bool:
	if _state_machine == null or _state_machine.current_state != GameStateMachine.STATE_IN_VEHICLE:
		return false
	var veh := _state_machine.active_vehicle
	if veh == null:
		return false
	if not required_vehicle_id.is_empty() and veh.vehicle_id != required_vehicle_id:
		return false
	return veh.global_position.distance_to(target_pos) <= radius_m


func _check_evade_heat() -> bool:
	return true


func _get_active_actor() -> Node3D:
	if _state_machine != null and _state_machine.current_state == GameStateMachine.STATE_IN_VEHICLE:
		return _state_machine.active_vehicle
	return _player


func _emit_current_objective() -> void:
	if _current_index < 0 or _current_index >= _objectives.size():
		return
	objective_updated.emit(
		_objectives[_current_index],
		_current_index + 1,
		_objectives.size(),
		_time_remaining
	)


func _advance_objective() -> void:
	var current_obj: Dictionary = _objectives[_current_index]
	var next_id: Variant = current_obj.get("next_step_id", null)

	if next_id == null or String(next_id).is_empty():
		_is_running = false
		mission_completed.emit(_active_mission)
		return

	var found_idx := -1
	for i in range(_objectives.size()):
		if String(_objectives[i].get("step_id", "")) == String(next_id):
			found_idx = i
			break

	if found_idx == -1:
		_fail("Invalid next_step_id: " + String(next_id))
		return

	_current_index = found_idx
	_emit_current_objective()


func _fail(reason: String) -> void:
	_is_running = false
	mission_failed.emit(_active_mission, reason)
