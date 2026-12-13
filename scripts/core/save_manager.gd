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

	var payload := JSON.stringify(state, "	")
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
