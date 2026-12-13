class_name TrafficSignal
extends Node3D

@export var signal_id: String = "Signal_Main"
@export var green_sec: float = 14.0
@export var amber_sec: float = 3.0
@export var all_red_sec: float = 1.5

var ns_zones: Array[Area3D] = []
var ew_zones: Array[Area3D] = []
var ns_mats: Dictionary = {}
var ew_mats: Dictionary = {}

var _phase: int = 0
var _timer: float = 0.0

func _ready() -> void:
	_apply_phase()

func _physics_process(dt: float) -> void:
	_timer += dt
	var dur: float = _phase_duration(_phase)
	if _timer >= dur:
		_timer = 0.0
		_phase = (_phase + 1) % 6
		_apply_phase()

func _phase_duration(p: int) -> float:
	if p == 0 or p == 3:
		return green_sec
	if p == 1 or p == 4:
		return amber_sec
	return all_red_sec

func _apply_phase() -> void:
	var ns_is_red: bool = not (_phase == 0)
	var ew_is_red: bool = not (_phase == 3)
	for z in ns_zones:
		z.set("is_red", ns_is_red)
	for z in ew_zones:
		z.set("is_red", ew_is_red)
	_set_lamp_state(ns_mats, _phase == 0, _phase == 1, ns_is_red and not (_phase == 1))
	_set_lamp_state(ew_mats, _phase == 3, _phase == 4, ew_is_red and not (_phase == 4))
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus and bus.has_signal("traffic_signal_changed"):
		bus.emit_signal("traffic_signal_changed", signal_id, _phase)

func _set_lamp_state(mats: Dictionary, is_green: bool, is_amber: bool, is_red: bool) -> void:
	if mats.has("green"):
		(mats["green"] as StandardMaterial3D).emission_energy_multiplier = 4.2 if is_green else 0.15
	if mats.has("amber"):
		(mats["amber"] as StandardMaterial3D).emission_energy_multiplier = 4.2 if is_amber else 0.15
	if mats.has("red"):
		(mats["red"] as StandardMaterial3D).emission_energy_multiplier = 4.2 if is_red else 0.15
