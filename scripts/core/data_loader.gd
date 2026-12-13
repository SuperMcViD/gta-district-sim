class_name DataLoader
extends Node

const MISSIONS_DIR := "res://data/missions"
const VEHICLES_DIR := "res://data/vehicles"

var missions: Dictionary = {}
var vehicles: Dictionary = {}


func _ready() -> void:
	reload_all()


func reload_all() -> void:
	missions.clear()
	vehicles.clear()
	_load_missions()
	_load_vehicles()


func _load_missions() -> void:
	var dir := DirAccess.open(MISSIONS_DIR)
	if dir == null:
		push_warning("DataLoader: missions directory not found: " + MISSIONS_DIR)
		return
	dir.list_dir_begin()
	var file_name := dir.get_next()
	while file_name != "":
		if not dir.current_is_dir() and file_name.ends_with(".json"):
			var parsed := _read_json_dict(MISSIONS_DIR.path_join(file_name))
			if not parsed.is_empty() and parsed.has("mission_id"):
				missions[String(parsed["mission_id"])] = parsed
		file_name = dir.get_next()


func _load_vehicles() -> void:
	var dir := DirAccess.open(VEHICLES_DIR)
	if dir == null:
		push_warning("DataLoader: vehicles directory not found: " + VEHICLES_DIR)
		return
	dir.list_dir_begin()
	var file_name := dir.get_next()
	while file_name != "":
		if not dir.current_is_dir() and file_name.ends_with(".json"):
			var parsed := _read_json_dict(VEHICLES_DIR.path_join(file_name))
			if not parsed.is_empty() and parsed.has("vehicle_id"):
				vehicles[String(parsed["vehicle_id"])] = parsed
		file_name = dir.get_next()


func _read_json_dict(res_path: String) -> Dictionary:
	if not FileAccess.file_exists(res_path):
		push_warning("DataLoader: file missing: " + res_path)
		return {}
	var text := FileAccess.get_file_as_string(res_path)
	var json := JSON.new()
	var err := json.parse(text)
	if err != OK:
		push_error("DataLoader: JSON parse error in %s at line %d: %s" % [
			res_path, json.get_error_line(), json.get_error_message()
		])
		return {}
	if typeof(json.data) != TYPE_DICTIONARY:
		push_error("DataLoader: root JSON must be an object in " + res_path)
		return {}
	return json.data


func get_mission(mission_id: String) -> Dictionary:
	return missions.get(mission_id, {})


func get_vehicle(vehicle_id: String) -> Dictionary:
	return vehicles.get(vehicle_id, {})


static func arr_to_vec3(arr: Variant, fallback: Vector3 = Vector3.ZERO) -> Vector3:
	if typeof(arr) != TYPE_ARRAY or arr.size() != 3:
		return fallback
	return Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
