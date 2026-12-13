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
