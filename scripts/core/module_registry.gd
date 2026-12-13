extends Node

const MODULES_DIR := "res://modules"
const ActivityModuleScript := preload("res://scripts/core/activity_module.gd")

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
	if not (instance is ActivityModuleScript):
		push_warning("ModuleRegistry: %s does not extend ActivityModule" % script_path)
		if instance is Node:
			(instance as Node).free()
		return

	var mod := instance as Node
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
		(mod as Node).initialize(world_root)


func get_module(module_id: String) -> Node:
	return _modules.get(module_id, null) as Node


func get_all_modules() -> Array[Node]:
	var result: Array[Node] = []
	for mod in _modules.values():
		result.append(mod as Node)
	return result


func collect_module_states() -> Dictionary:
	var out: Dictionary = {}
	for mod_id in _modules.keys():
		var mod := _modules[mod_id] as Node
		out[mod_id] = mod.save_state()
	return out


func apply_module_states(states: Dictionary) -> void:
	for mod_id in states.keys():
		if _modules.has(mod_id) and typeof(states[mod_id]) == TYPE_DICTIONARY:
			(_modules[mod_id] as Node).load_state(states[mod_id])


func _on_day_passed(day_index: int) -> void:
	for mod in _modules.values():
		(mod as Node).on_day_passed(day_index)
