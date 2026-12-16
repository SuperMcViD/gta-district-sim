## Iron Bay startup shader/pipeline warm-up module (shader_warmup 1.0.0).
## Godot 4.8 Forward+ on macOS Metal compiles specialized PSOs the first time a unique
## (mesh vertex format, material, instancing mode) is drawn. Shader Baker is export-only,
## and RenderingServer exposes no GDScript precompile API. This module waits until city,
## skyline, photoreal, and ultra_gfx finish startup setup, then renders tiny proxies of
## every unique mesh/material combination directly in front of the active camera for a few
## startup frames so Metal compiles and caches their pipelines before driving begins.
## Inert in headless runs. Disable via module.json ("enabled": false) or --disable-module=shader_warmup.
extends "res://scripts/core/activity_module.gd"

const VERSION: String = "1.0.0"
const MODULE_ID: String = "shader_warmup"
const MANIFEST_PATH: String = "res://modules/shader_warmup/module.json"

var _active: bool = true
var _enabled: bool = true
var _warmup_frames: int = 4
var _max_meshes: int = 96
var _wait_timeout_sec: float = 4.0

var _bind_root: Node = null
var _started: bool = false
var _done: bool = false
var _frames_left: int = 0
var _t0_msec: int = 0
var _pipe_before: int = 0
var _warmed_meshes: int = 0
var _warmed_shaders: int = 0
var _cluster: Node3D = null
var _status: String = "idle"


func _init() -> void:
	module_id = MODULE_ID
	display_name = "Shader Warmup"
	version = VERSION


func _ready() -> void:
	set_physics_process(false)
	set_process_input(false)
	set_process_unhandled_input(false)
	process_mode = Node.PROCESS_MODE_ALWAYS
	var settings: Dictionary = _read_settings()
	_active = bool(settings.get("enabled", true))
	_warmup_frames = clampi(int(settings.get("warmup_frames", 4)), 1, 16)
	_max_meshes = clampi(int(settings.get("max_meshes", 96)), 8, 256)
	_wait_timeout_sec = clampf(float(settings.get("wait_timeout_sec", 4.0)), 0.5, 15.0)
	if not _active:
		_status = "disabled"
		print("ShaderWarmup %s: disabled in module.json" % VERSION)
		set_process(false)
		return
	if DisplayServer.get_name() == "headless":
		_status = "inactive (headless)"
		print("ShaderWarmup %s: inactive (headless run)" % VERSION)
		set_process(false)
		return
	set_process(false)
	get_tree().create_timer(3.5, true).timeout.connect(_self_bind)


func register_world_nodes(root: Node) -> void:
	_bind_root = root
	if not _active or not _enabled or DisplayServer.get_name() == "headless":
		return
	_cleanup_cluster()
	_started = false
	_done = false
	call_deferred("_wait_and_warmup", 0.0)


func _self_bind() -> void:
	if _active and _enabled and not _started and not _done and DisplayServer.get_name() != "headless":
		_wait_and_warmup(0.0)


func set_enabled(enabled: bool) -> void:
	_enabled = enabled
	if not enabled:
		_cleanup_cluster()
		set_process(false)
		_status = "disabled"


func get_hud_summary() -> Dictionary:
	return {
		"module_id": module_id,
		"display_name": display_name,
		"status": _status,
	}


func _exit_tree() -> void:
	_cleanup_cluster()


func _wait_and_warmup(elapsed: float) -> void:
	if not is_inside_tree() or not _active or not _enabled or _started:
		return
	if elapsed >= _wait_timeout_sec or _scene_ready():
		_begin_warmup()
		return
	get_tree().create_timer(0.15, true).timeout.connect(_wait_and_warmup.bind(elapsed + 0.15))


func _scene_ready() -> bool:
	var reg: Node = get_node_or_null("/root/ModuleRegistry")
	if reg == null or not reg.has_method("get_module"):
		return true
	var checks: Array = [
		["visual_fidelity", "_tree_ready"],
		["photoreal", "_applied"],
		["modern_city", "_built"],
		["city_blocks", "_built"],
		["skyline", "_built"],
		["ultra_gfx", "_applied"],
	]
	for item in checks:
		var m: Variant = reg.call("get_module", str(item[0]))
		if m is Node and is_instance_valid(m as Node):
			var node: Node = m as Node
			if "_active" in node and not bool(node.get("_active")):
				continue
			if "_enabled" in node and not bool(node.get("_enabled")):
				continue
			if str(item[1]) in node and not bool(node.get(str(item[1]))):
				return false
	return true


func _begin_warmup() -> void:
	var root: Node = _bind_root if is_instance_valid(_bind_root) else get_tree().current_scene
	if root == null:
		return
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		return
	_started = true
	_t0_msec = Time.get_ticks_msec()
	_pipe_before = _read_pipeline_compilations()

	var shader_entries: Array[Dictionary] = []
	var std_entries: Array[Dictionary] = []
	var seen_keys: Dictionary = {}
	var seen_shaders: Dictionary = {}
	_collect_targets(root, shader_entries, std_entries, seen_keys, seen_shaders)

	var entries: Array[Dictionary] = []
	for e in shader_entries:
		entries.append(e)
	for e in std_entries:
		if entries.size() >= _max_meshes:
			break
		entries.append(e)

	if entries.is_empty():
		_done = true
		_status = "empty"
		return

	_cluster = Node3D.new()
	_cluster.name = "ShaderWarmupCluster"
	root.add_child(_cluster)

	var cols: int = maxi(1, int(ceil(sqrt(float(entries.size())))))
	var idx: int = 0
	for entry in entries:
		var mesh: Mesh = entry["mesh"] as Mesh
		if mesh == null:
			continue
		var aabb: AABB = mesh.get_aabb()
		var max_dim: float = maxf(maxf(aabb.size.x, aabb.size.y), maxf(aabb.size.z, 0.05))
		var s: float = clampf(0.018 / max_dim, 0.00005, 0.05)
		var col: int = idx % cols
		var row: int = idx / cols
		var offset := Vector3((float(col) - float(cols) * 0.5) * 0.025, (float(row) - float(cols) * 0.5) * 0.025, 0.0)
		if bool(entry["instanced"]):
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = bool(entry["mm_colors"])
			mm.use_custom_data = bool(entry["mm_custom"])
			mm.mesh = mesh
			mm.instance_count = 1
			mm.set_instance_transform(0, Transform3D(Basis.from_scale(Vector3(s, s, s)), offset - aabb.get_center() * s))
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.cast_shadow = int(entry["cast_shadow"]) as GeometryInstance3D.ShadowCastingSetting
			mmi.extra_cull_margin = 16384.0
			if entry["override"] != null:
				mmi.material_override = entry["override"] as Material
			_cluster.add_child(mmi)
		else:
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			mi.position = offset - aabb.get_center() * s
			mi.scale = Vector3(s, s, s)
			mi.cast_shadow = int(entry["cast_shadow"]) as GeometryInstance3D.ShadowCastingSetting
			mi.extra_cull_margin = 16384.0
			if entry["override"] != null:
				mi.material_override = entry["override"] as Material
			var surf_mats: Array = entry["surf_mats"] as Array
			for si in range(mini(surf_mats.size(), mesh.get_surface_count())):
				if surf_mats[si] != null:
					mi.set_surface_override_material(si, surf_mats[si] as Material)
			_cluster.add_child(mi)
		idx += 1

	_warmed_meshes = idx
	_warmed_shaders = seen_shaders.size()
	_frames_left = _warmup_frames
	_position_cluster(cam)
	_status = "warming %d" % _warmed_meshes
	set_process(true)


func _process(_delta: float) -> void:
	if _done or not is_instance_valid(_cluster):
		set_process(false)
		return
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam != null:
		_position_cluster(cam)
	_frames_left -= 1
	if _frames_left <= 0:
		_finish_warmup()


func _position_cluster(cam: Camera3D) -> void:
	if not is_instance_valid(_cluster):
		return
	var xf: Transform3D = cam.global_transform
	_cluster.global_transform = Transform3D(xf.basis, xf.origin - xf.basis.z * 2.0)


func _finish_warmup() -> void:
	_cleanup_cluster()
	_done = true
	set_process(false)
	var dt_ms: int = Time.get_ticks_msec() - _t0_msec
	var pipe_after: int = _read_pipeline_compilations()
	_status = "warmed %d (%d ms)" % [_warmed_meshes, dt_ms]
	print("ShaderWarmup %s: warmed %d mesh/mat combos (%d custom shaders) over %d frames in %d ms (pipe_comp %d -> %d)" % [
		VERSION, _warmed_meshes, _warmed_shaders, _warmup_frames, dt_ms, _pipe_before, pipe_after])


func _cleanup_cluster() -> void:
	if is_instance_valid(_cluster):
		_cluster.queue_free()
	_cluster = null


func _collect_targets(node: Node, shader_entries: Array[Dictionary], std_entries: Array[Dictionary], seen_keys: Dictionary, seen_shaders: Dictionary) -> void:
	if node == _cluster:
		return
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh != null:
			_record_mesh_instance(mi, shader_entries, std_entries, seen_keys, seen_shaders)
	elif node is MultiMeshInstance3D:
		var mmi: MultiMeshInstance3D = node as MultiMeshInstance3D
		if mmi.multimesh != null and mmi.multimesh.mesh != null:
			_record_multimesh_instance(mmi, shader_entries, std_entries, seen_keys, seen_shaders)
	for c in node.get_children():
		_collect_targets(c, shader_entries, std_entries, seen_keys, seen_shaders)


func _record_mesh_instance(mi: MeshInstance3D, shader_entries: Array[Dictionary], std_entries: Array[Dictionary], seen_keys: Dictionary, seen_shaders: Dictionary) -> void:
	var mesh: Mesh = mi.mesh
	var sc: int = mesh.get_surface_count()
	if sc <= 0:
		return
	var mat_ids: PackedStringArray = PackedStringArray()
	var surf_mats: Array = []
	var has_shader: bool = false
	var ovr: Material = mi.material_override
	if ovr != null:
		mat_ids.append(str(ovr.get_instance_id()))
		if ovr is ShaderMaterial:
			has_shader = true
			var sh: Shader = (ovr as ShaderMaterial).shader
			if sh != null:
				seen_shaders[sh.get_instance_id()] = true
	else:
		for si in range(sc):
			var sm: Material = mi.get_surface_override_material(si)
			surf_mats.append(sm)
			var eff: Material = sm if sm != null else mesh.surface_get_material(si)
			if eff == null:
				return
			mat_ids.append(str(eff.get_instance_id()))
			if eff is ShaderMaterial:
				has_shader = true
				var sh2: Shader = (eff as ShaderMaterial).shader
				if sh2 != null:
					seen_shaders[sh2.get_instance_id()] = true
	var fmt: int = 0
	if mesh is ArrayMesh:
		fmt = int((mesh as ArrayMesh).surface_get_format(0))
	var key: String = "M|%d|%d|%s" % [fmt, int(mi.cast_shadow), ",".join(mat_ids)]
	if seen_keys.has(key):
		return
	seen_keys[key] = true
	var entry: Dictionary = {
		"instanced": false,
		"mesh": mesh,
		"override": ovr,
		"surf_mats": surf_mats,
		"cast_shadow": int(mi.cast_shadow),
		"mm_colors": false,
		"mm_custom": false,
	}
	if has_shader:
		shader_entries.append(entry)
	else:
		std_entries.append(entry)


func _record_multimesh_instance(mmi: MultiMeshInstance3D, shader_entries: Array[Dictionary], std_entries: Array[Dictionary], seen_keys: Dictionary, seen_shaders: Dictionary) -> void:
	var mm: MultiMesh = mmi.multimesh
	var mesh: Mesh = mm.mesh
	if mesh.get_surface_count() <= 0:
		return
	var ovr: Material = mmi.material_override
	var eff: Material = ovr if ovr != null else mesh.surface_get_material(0)
	if eff == null:
		return
	for si in range(mesh.get_surface_count()):
		if ovr == null and mesh.surface_get_material(si) == null:
			return
	var has_shader: bool = false
	var mat_id: String = str(eff.get_instance_id())
	if eff is ShaderMaterial:
		has_shader = true
		var sh: Shader = (eff as ShaderMaterial).shader
		if sh != null:
			seen_shaders[sh.get_instance_id()] = true
	var key: String = "MM|%d|%d|%d|%s" % [int(mm.use_colors), int(mm.use_custom_data), int(mmi.cast_shadow), mat_id]
	if seen_keys.has(key):
		return
	seen_keys[key] = true
	var entry: Dictionary = {
		"instanced": true,
		"mesh": mesh,
		"override": ovr,
		"surf_mats": [],
		"cast_shadow": int(mmi.cast_shadow),
		"mm_colors": mm.use_colors,
		"mm_custom": mm.use_custom_data,
	}
	if has_shader:
		shader_entries.append(entry)
	else:
		std_entries.append(entry)


func _read_pipeline_compilations() -> int:
	var total: int = 0
	for name_key in [
		"PIPELINE_COMPILATIONS_CANVAS",
		"PIPELINE_COMPILATIONS_MESH",
		"PIPELINE_COMPILATIONS_SURFACE",
		"PIPELINE_COMPILATIONS_DRAW",
		"PIPELINE_COMPILATIONS_SPECIALIZATION",
	]:
		if Performance.has_method("get_monitor"):
			var idx: Variant = _monitor_id(name_key)
			if idx != null:
				total += int(Performance.get_monitor(int(idx) as Performance.Monitor))
	return total


func _monitor_id(name_key: String) -> Variant:
	match name_key:
		"PIPELINE_COMPILATIONS_CANVAS": return Performance.PIPELINE_COMPILATIONS_CANVAS
		"PIPELINE_COMPILATIONS_MESH": return Performance.PIPELINE_COMPILATIONS_MESH
		"PIPELINE_COMPILATIONS_SURFACE": return Performance.PIPELINE_COMPILATIONS_SURFACE
		"PIPELINE_COMPILATIONS_DRAW": return Performance.PIPELINE_COMPILATIONS_DRAW
		"PIPELINE_COMPILATIONS_SPECIALIZATION": return Performance.PIPELINE_COMPILATIONS_SPECIALIZATION
	return null


func _read_settings() -> Dictionary:
	var registry: Node = get_node_or_null("/root/ModuleRegistry")
	var manifest: Dictionary = {}
	if registry != null and registry.has_method("get_manifest"):
		var m: Variant = registry.call("get_manifest", MODULE_ID)
		if m is Dictionary:
			manifest = m as Dictionary
	if manifest.is_empty() and FileAccess.file_exists(MANIFEST_PATH):
		var f: FileAccess = FileAccess.open(MANIFEST_PATH, FileAccess.READ)
		if f != null:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				manifest = parsed as Dictionary
	var settings: Variant = manifest.get("settings", {})
	return settings as Dictionary if settings is Dictionary else {}
