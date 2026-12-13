extends Node

const MODULES_DIR := "res://modules"
const ActivityModuleScript := preload("res://scripts/core/activity_module.gd")

var _modules: Dictionary = {}
var _manifests: Dictionary = {}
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

	var cli_disabled: Dictionary = {}
	var cli_enabled: Dictionary = {}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--disable-module="):
			cli_disabled[a.get_slice("=", 1)] = true
		elif a.begins_with("--enable-module="):
			cli_enabled[a.get_slice("=", 1)] = true

	# Collect candidate descriptors from module.json (fallback to *_module.gd scan).
	var candidates: Dictionary = {}
	for folder in folders:
		var folder_path := "%s/%s" % [MODULES_DIR, folder]
		var manifest: Dictionary = _read_manifest("%s/module.json" % folder_path)
		var mod_id: String = str(manifest.get("id", folder))
		var enabled_def: bool = bool(manifest.get("enabled_by_default", true))
		if cli_disabled.has(mod_id):
			print("ModuleRegistry: skipping %s (--disable-module)" % mod_id)
			continue
		if not enabled_def and not cli_enabled.has(mod_id):
			print("ModuleRegistry: skipping %s (enabled_by_default=false)" % mod_id)
			continue
		var script_path: String = _resolve_entry_script(folder_path, manifest)
		if script_path.is_empty():
			continue
		var deps: PackedStringArray = PackedStringArray()
		var raw_deps: Variant = manifest.get("dependencies", manifest.get("depends_on", []))
		if raw_deps is Array:
			for d in (raw_deps as Array):
				deps.append(str(d))
		candidates[mod_id] = {
			"id": mod_id,
			"script_path": script_path,
			"manifest": manifest,
			"deps": deps,
		}

	var ordered_ids: PackedStringArray = _topo_sort(candidates)
	for mod_id in ordered_ids:
		var item: Dictionary = candidates[mod_id] as Dictionary
		_manifests[mod_id] = item["manifest"] as Dictionary
		_load_module_script(str(item["script_path"]))


func _read_manifest(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	return parsed as Dictionary if parsed is Dictionary else {}


func _resolve_entry_script(folder_path: String, manifest: Dictionary) -> String:
	var es: String = str(manifest.get("entry_script", ""))
	if not es.is_empty():
		var full_es: String = es if es.begins_with("res://") else "%s/%s" % [folder_path, es]
		if ResourceLoader.exists(full_es):
			return full_es
	var en: String = str(manifest.get("entry", ""))
	if not en.is_empty():
		var full_en: String = en if en.begins_with("res://") else "%s/%s" % [folder_path, en]
		if ResourceLoader.exists(full_en):
			return full_en
	var sub_dir := DirAccess.open(folder_path)
	if sub_dir == null:
		return ""
	sub_dir.list_dir_begin()
	var file_name := sub_dir.get_next()
	var found: String = ""
	while file_name != "":
		if not sub_dir.current_is_dir() and file_name.ends_with("_module.gd"):
			found = "%s/%s" % [folder_path, file_name]
			break
		file_name = sub_dir.get_next()
	sub_dir.list_dir_end()
	return found


func _topo_sort(candidates: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	var state: Dictionary = {}   # 0/absent=unvisited, 1=visiting, 2=done
	var keys: Array = candidates.keys()
	keys.sort()
	for k in keys:
		_topo_visit(str(k), candidates, state, out)
	return out


func _topo_visit(id: String, candidates: Dictionary, state: Dictionary, out: PackedStringArray) -> void:
	var st: int = int(state.get(id, 0))
	if st == 2 or st == 1 or not candidates.has(id):
		return
	state[id] = 1
	var deps: PackedStringArray = (candidates[id] as Dictionary)["deps"] as PackedStringArray
	for d in deps:
		if candidates.has(d):
			_topo_visit(d, candidates, state, out)
	state[id] = 2
	out.append(id)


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


func get_manifest(module_id: String) -> Dictionary:
	return _manifests.get(module_id, {}) as Dictionary


func set_module_enabled(module_id: String, enabled: bool) -> bool:
	var mod: Node = get_module(module_id)
	if mod == null:
		return false
	if mod.has_method("set_enabled"):
		mod.call("set_enabled", enabled)
	else:
		mod.process_mode = Node.PROCESS_MODE_INHERIT if enabled else Node.PROCESS_MODE_DISABLED
	return true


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
