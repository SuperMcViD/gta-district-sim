class_name GameStateMachine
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
	add_to_group("game_state_machine")
	var eb := get_node_or_null("/root/EventBus")
	if eb != null:
		eb.player_entered_vehicle.connect(_on_enter_veh)
		eb.player_exited_vehicle.connect(_on_exit_veh)


func _on_enter_veh(v: Node) -> void:
	if v is Node3D:
		enter_vehicle(v as Node3D)


func _on_exit_veh(_v: Node) -> void:
	exit_vehicle()


func get_state() -> int:
	return current_state


func set_state(s: int) -> void:
	if s != current_state:
		var old := current_state
		current_state = s
		state_changed.emit(old, s)


func transition_to(s: int) -> void:
	set_state(s)


func enter_vehicle(v: Node3D) -> void:
	active_vehicle = v
	current_vehicle = v
	set_state(STATE_IN_VEHICLE)
	vehicle_changed.emit(v)


func exit_vehicle() -> void:
	active_vehicle = null
	current_vehicle = null
	set_state(STATE_ON_FOOT)
	vehicle_changed.emit(null)


func get_active_vehicle() -> Node3D:
	return active_vehicle


func get_current_vehicle() -> Node3D:
	return active_vehicle


func is_in_vehicle() -> bool:
	return active_vehicle != null and is_instance_valid(active_vehicle)


func is_on_foot() -> bool:
	return not is_in_vehicle()
