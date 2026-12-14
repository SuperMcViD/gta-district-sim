# res://modules/ultra_gfx/ultra_gfx_module.gd
## Iron Bay — Ultra Graphics & PBR Polish for Apple M4 Forward+ (toggleable with F8).
## Coexists cleanly with Photoreal (F10), VisualFidelity (F11), ModernCity (F9), and PoliceV2 (F7):
## never swaps Photoreal's Environment resource or moves its DirectionalLight3D basis/color/energy.
## Pass "-- --gfxshot" to capture BEFORE / AFTER comparison PNGs + FPS stats to user://gfxshot/.
extends "res://scripts/core/activity_module.gd"

const VERSION: String = "1.1"
const CFG_PATH: String = "user://ultra_gfx.cfg"
const CONCRETE_NOR_PATH: String = "res://assets/textures/concrete_pavement_02/concrete_pavement_02_nor_gl_2k.jpg"
const CONCRETE_ROUGH_PATH: String = "res://assets/textures/concrete_pavement_02/concrete_pavement_02_rough_2k.jpg"

var _enabled: bool = true
var _bound: bool = false
var _applied: bool = false
var _bind_root: Node = null
var _gfxshot_flag: bool = false

var _sun: DirectionalLight3D = null
var _world_env: WorldEnvironment = null
var _probe_root: Node3D = null
var _probes: Array[ReflectionProbe] = []

var _concrete_nor: Texture2D = null
var _concrete_rough: Texture2D = null

var _orig_sun: Dictionary = {}
var _orig_vp: Dictionary = {}
var _tucked_rigs: Dictionary = {}      # instance_id -> Array[Dictionary] (orig pos/scale)
var _upgraded_mats: Dictionary = {}    # instance_id -> Dictionary (orig props)

var _sync_t: float = 0.0
var _shot_running: bool = false
var _shot_frames: PackedFloat32Array = PackedFloat32Array()
var _recording_fps: bool = false


func _init() -> void:
	module_id = "ultra_gfx"
	display_name = "Ultra Graphics"
	version = VERSION


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_gfxshot_flag = OS.get_cmdline_user_args().has("--gfxshot")
	_load_cfg()
	if ResourceLoader.exists(CONCRETE_NOR_PATH):
		_concrete_nor = load(CONCRETE_NOR_PATH) as Texture2D
	if ResourceLoader.exists(CONCRETE_ROUGH_PATH):
		_concrete_rough = load(CONCRETE_ROUGH_PATH) as Texture2D
	print("UltraGfx v%s: module loaded (enabled=%s, toggle F8, gfxshot=%s)" % [
		VERSION, str(_enabled), str(_gfxshot_flag)])


func register_world_nodes(root):
	_bind_root = root
	call_deferred("_bind_deferred")


func load_state(_data):
	pass


func save_state() -> Dictionary:
	return {"enabled": _enabled}


func set_ultra_enabled(on: bool, persist: bool = true) -> void:
	_enabled = on
	if persist:
		_save_cfg()
	if _enabled:
		_apply_all()
		print("UltraGfx v%s: ON" % VERSION)
	else:
		_restore_all()
		print("UltraGfx v%s: OFF (baseline settings restored)" % VERSION)


func _unhandled_input(event: InputEvent) -> void:
	if not _bound or not (event is InputEventKey):
		return
	var k: InputEventKey = event as InputEventKey
	if not k.pressed or k.echo or k.keycode != KEY_F8:
		return
	get_viewport().set_input_as_handled()
	set_ultra_enabled(not _enabled, true)
	_toast("Ultra Graphics: %s" % ("ON" if _enabled else "OFF"))


func _bind_deferred() -> void:
	if _bound:
		return
	var root: Node = _bind_root if is_instance_valid(_bind_root) else get_tree().current_scene
	if root == null:
		return
	_bound = true
	_sun = _find_sun(root)
	_world_env = _find_world_env(root)

	# Apply as soon as Photoreal, ModernCity, CityBlocks, Skyline, and VisualFidelity finish binding
	# (polling every 0.15s with a 2.8s ceiling so UltraGfx never fires mid-gameplay or mid-benchmark).
	_wait_for_prereqs_and_apply(0.0)


func _wait_for_prereqs_and_apply(elapsed: float) -> void:
	if not is_inside_tree() or _applied:
		return
	if elapsed >= 2.8 or _prereq_modules_ready():
		_on_post_bind_ready()
		return
	get_tree().create_timer(0.15, true).timeout.connect(_wait_for_prereqs_and_apply.bind(elapsed + 0.15))


func _prereq_modules_ready() -> bool:
	var reg: Node = get_node_or_null("/root/ModuleRegistry")
	if reg == null or not reg.has_method("get_module"):
		return false
	var checks: Array = [
		["visual_fidelity", "_tree_ready"],
		["photoreal", "_applied"],
		["modern_city", "_built"],
		["city_blocks", "_built"],
		["skyline", "_built"],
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


func _on_post_bind_ready() -> void:
	if not is_inside_tree():
		return
	var root: Node = _bind_root if is_instance_valid(_bind_root) else get_tree().current_scene
	if root == null:
		return
	_sun = _find_sun(root)
	_world_env = _find_world_env(root)

	if _gfxshot_flag and not _shot_running:
		_run_gfxshot_sequence()
		return

	if _enabled:
		_apply_all()


func _process(delta: float) -> void:
	if _recording_fps and delta > 0.0:
		_shot_frames.append(delta)
	if not _bound or not _enabled or not _applied:
		return
	_sync_t += delta
	if _sync_t >= 2.0:
		_sync_t = 0.0
		_polish_active_env_in_place()
		_tuck_floating_vehicle_light_rigs()


# ======================================================================
# Apply / Restore
# ======================================================================

func _apply_all() -> void:
	var root: Node = _bind_root if is_instance_valid(_bind_root) else get_tree().current_scene
	if root == null:
		return
	if not is_instance_valid(_sun):
		_sun = _find_sun(root)
	if not is_instance_valid(_world_env):
		_world_env = _find_world_env(root)

	_apply_render_server_quality()
	_apply_viewport_quality()
	_apply_sun_shadow_cascades()
	_polish_active_env_in_place()
	_ensure_reflection_probes(root)
	var mat_stats: Dictionary = _upgrade_scene_materials(root)
	var rig_count: int = _tuck_floating_vehicle_light_rigs()
	_applied = true

	print("UltraGfx v%s: applied (4K 4-split soft shadows, 16x AF, debanding, 512 sky IBL, %d probes, %d car/foliage/wall mats upgraded, %d light rigs tucked)" % [
		VERSION, _probes.size(), int(mat_stats.get("total", 0)), rig_count])


func _restore_all() -> void:
	_applied = false
	RenderingServer.directional_shadow_atlas_set_size(2048, true)
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_LOW)
	RenderingServer.positional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_LOW)
	RenderingServer.environment_glow_set_use_bicubic_upscale(false)

	var vp: Viewport = get_viewport()
	if vp != null and not _orig_vp.is_empty():
		vp.use_debanding = bool(_orig_vp.get("debanding", false))
		vp.mesh_lod_threshold = float(_orig_vp.get("lod", 1.0))

	if is_instance_valid(_sun) and not _orig_sun.is_empty():
		_sun.directional_shadow_mode = int(_orig_sun["mode"])
		_sun.directional_shadow_blend_splits = bool(_orig_sun["blend"])
		_sun.directional_shadow_split_1 = float(_orig_sun["s1"])
		_sun.directional_shadow_split_2 = float(_orig_sun["s2"])
		_sun.directional_shadow_split_3 = float(_orig_sun["s3"])
		_sun.directional_shadow_max_distance = float(_orig_sun["max_d"])
		_sun.shadow_bias = float(_orig_sun["bias"])
		_sun.shadow_normal_bias = float(_orig_sun["nbias"])
		_sun.shadow_blur = float(_orig_sun["blur"])

	if is_instance_valid(_world_env):
		var cam_attr: CameraAttributes = _world_env.camera_attributes
		if cam_attr is CameraAttributesPractical:
			(cam_attr as CameraAttributesPractical).dof_blur_far_enabled = false

	for p in _probes:
		if is_instance_valid(p):
			p.visible = false

	# Restore tucked vehicle light rigs
	for id in _tucked_rigs.keys():
		var arr: Array = _tucked_rigs[id] as Array
		for item in arr:
			var q: Variant = (item as Dictionary).get("node")
			if is_instance_valid(q) and q is Node3D:
				(q as Node3D).position = (item as Dictionary)["pos"] as Vector3
				(q as Node3D).scale = (item as Dictionary)["scale"] as Vector3
	_tucked_rigs.clear()

	# Restore modified StandardMaterial3D properties
	for id in _upgraded_mats.keys():
		var d: Dictionary = _upgraded_mats[id] as Dictionary
		var mat_ref: Variant = d.get("mat")
		if is_instance_valid(mat_ref) and mat_ref is StandardMaterial3D:
			var m: StandardMaterial3D = mat_ref as StandardMaterial3D
			m.clearcoat_enabled = bool(d["cc_en"])
			m.clearcoat = float(d["cc"])
			m.clearcoat_roughness = float(d["cc_r"])
			m.roughness = float(d["rough"])
			m.metallic = float(d["metal"])
			m.backlight_enabled = bool(d["bl_en"])
			m.backlight = d["bl"] as Color
			m.normal_enabled = bool(d["nor_en"])
			m.normal_texture = d["nor_tex"] as Texture2D
			m.normal_scale = float(d["nor_scale"])
			m.uv1_triplanar = bool(d["tri"])
			m.uv1_world_triplanar = bool(d["wtri"])
			m.uv1_scale = d["uv_scale"] as Vector3
	_upgraded_mats.clear()


func _apply_render_server_quality() -> void:
	RenderingServer.directional_shadow_atlas_set_size(4096, true)
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_HIGH)
	RenderingServer.positional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM)
	RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_MEDIUM, false, 0.5, 2, 50.0, 300.0)
	RenderingServer.environment_set_ssil_quality(RenderingServer.ENV_SSIL_QUALITY_MEDIUM, true, 0.5, 4, 50.0, 300.0)
	RenderingServer.environment_glow_set_use_bicubic_upscale(true)


func _apply_viewport_quality() -> void:
	var vp: Viewport = get_viewport()
	if vp == null:
		return
	if _orig_vp.is_empty():
		_orig_vp = {
			"debanding": vp.use_debanding,
			"lod": vp.mesh_lod_threshold,
		}
	vp.use_debanding = true
	if "anisotropic_filtering_level" in vp:
		vp.set("anisotropic_filtering_level", 4)  # 4 = 16x anisotropy
	vp.mesh_lod_threshold = 0.85


func _apply_sun_shadow_cascades() -> void:
	if not is_instance_valid(_sun):
		return
	if _orig_sun.is_empty():
		_orig_sun = {
			"mode": _sun.directional_shadow_mode,
			"blend": _sun.directional_shadow_blend_splits,
			"s1": _sun.directional_shadow_split_1,
			"s2": _sun.directional_shadow_split_2,
			"s3": _sun.directional_shadow_split_3,
			"max_d": _sun.directional_shadow_max_distance,
			"bias": _sun.shadow_bias,
			"nbias": _sun.shadow_normal_bias,
			"blur": _sun.shadow_blur,
		}
	# Touch ONLY shadow cascade parameters (never basis, color, energy, sky_mode, visible)
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	_sun.directional_shadow_blend_splits = true
	_sun.directional_shadow_split_1 = 0.06
	_sun.directional_shadow_split_2 = 0.16
	_sun.directional_shadow_split_3 = 0.42
	_sun.directional_shadow_max_distance = 180.0
	_sun.shadow_bias = 0.03
	_sun.shadow_normal_bias = 1.2
	_sun.shadow_blur = 1.15


func _polish_active_env_in_place() -> void:
	## Modifies quality parameters on Photoreal/VFX's active Environment without swapping the object.
	if not is_instance_valid(_world_env):
		return
	var env: Environment = _world_env.environment
	if env != null:
		# Guard against startup welcome-card miscalibration blowing daytime exposure up to 4.0!
		if env.tonemap_exposure > 1.85:
			env.tonemap_exposure = 1.15
		if env.sky != null and env.sky.radiance_size != Sky.RADIANCE_SIZE_512:
			env.sky.radiance_size = Sky.RADIANCE_SIZE_512
		if env.ssao_enabled:
			env.ssao_radius = 1.15
			env.ssao_intensity = 1.65
			env.ssao_power = 1.80
			env.ssao_detail = 0.65
			env.ssao_horizon = 0.06
		if env.ssil_enabled:
			env.ssil_radius = 3.5
			env.ssil_intensity = 0.85
		if env.ssr_enabled:
			env.ssr_max_steps = 64
			env.ssr_depth_tolerance = 0.18

	var cam_attr: CameraAttributes = _world_env.camera_attributes
	if cam_attr is CameraAttributesPractical:
		# Keep skyline crisp at 60 FPS (far DOF blurred distant towers and cost ~4 FPS)
		(cam_attr as CameraAttributesPractical).dof_blur_far_enabled = false


func _ensure_reflection_probes(root: Node) -> void:
	if _probe_root != null and is_instance_valid(_probe_root):
		for p in _probes:
			if is_instance_valid(p):
				p.visible = true
		return

	_probe_root = Node3D.new()
	_probe_root.name = "UltraGfxReflectionProbes"
	root.add_child(_probe_root)

	# 4 box-projected static probes (UPDATE_ONCE = 0 ms/frame after initial bake)
	var specs: Array = [
		["Probe_Plaza", Vector3(-65.0, 14.0, 175.0), Vector3(130.0, 45.0, 130.0)],
		["Probe_Midtown", Vector3(25.0, 16.0, 55.0), Vector3(160.0, 55.0, 160.0)],
		["Probe_Downtown", Vector3(95.0, 20.0, 15.0), Vector3(150.0, 65.0, 170.0)],
		["Probe_CoastNorth", Vector3(-25.0, 14.0, -45.0), Vector3(140.0, 50.0, 160.0)],
	]
	for sp in specs:
		var pr := ReflectionProbe.new()
		pr.name = str(sp[0])
		pr.position = sp[1] as Vector3
		pr.size = sp[2] as Vector3
		pr.update_mode = ReflectionProbe.UPDATE_ONCE
		pr.box_projection = true
		pr.interior = false
		pr.enable_shadows = false
		pr.blend_distance = 22.0
		pr.intensity = 0.72
		pr.max_distance = 180.0
		pr.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
		_probe_root.add_child(pr)
		_probes.append(pr)


func _upgrade_scene_materials(root: Node) -> Dictionary:
	var counts: Dictionary = {"cars": 0, "foliage": 0, "walls": 0, "total": 0}
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if not (n is MeshInstance3D):
			continue
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi.is_in_group("vfx_skip") or mi.mesh == null:
			continue

		var path_low: String = (str(mi.get_path()) + "/" + mi.name).to_lower()
		var is_vehicle: bool = _is_under_vehicle(mi)
		var is_foliage: bool = (
			path_low.contains("palm") or path_low.contains("tree")
			or path_low.contains("frond") or path_low.contains("leaf")
			or path_low.contains("foliage") or path_low.contains("bush")
		)
		var is_building: bool = (
			path_low.contains("building") or path_low.contains("tower")
			or path_low.contains("wall") or path_low.contains("block")
			or path_low.contains("concrete")
		)

		var mats: Array[StandardMaterial3D] = _collect_standard_materials(mi)
		for m in mats:
			var mid: int = m.get_instance_id()
			if _upgraded_mats.has(mid):
				continue
			if is_vehicle:
				_save_mat_orig(m)
				_upgrade_vehicle_mat(m, path_low)
				counts["cars"] = int(counts["cars"]) + 1
				counts["total"] = int(counts["total"]) + 1
			elif is_foliage:
				var col: Color = m.albedo_color
				if col.g > col.r * 0.92 or path_low.contains("leaf") or path_low.contains("frond"):
					_save_mat_orig(m)
					m.backlight_enabled = true
					m.backlight = Color(0.32, 0.42, 0.16)
					m.roughness = maxf(m.roughness, 0.70)
					counts["foliage"] = int(counts["foliage"]) + 1
					counts["total"] = int(counts["total"]) + 1
			elif is_building and _concrete_nor != null:
				# Give untextured flat concrete slabs subtle 2K triplanar normal detail
				if m.normal_texture == null and m.albedo_texture == null and not m.emission_enabled and m.metallic < 0.35:
					_save_mat_orig(m)
					m.normal_enabled = true
					m.normal_texture = _concrete_nor
					m.normal_scale = 0.65
					m.uv1_triplanar = true
					m.uv1_world_triplanar = true
					m.uv1_scale = Vector3(0.16, 0.16, 0.16)
					m.roughness = clampf(m.roughness, 0.72, 0.92)
					counts["walls"] = int(counts["walls"]) + 1
					counts["total"] = int(counts["total"]) + 1
	return counts


func _upgrade_vehicle_mat(m: StandardMaterial3D, path_low: String) -> void:
	if m.emission_enabled:
		return
	var mname: String = (m.resource_name + " " + path_low).to_lower()
	if mname.contains("tire") or mname.contains("tyre") or mname.contains("rubber"):
		m.roughness = 0.88
		m.metallic = 0.0
		m.clearcoat_enabled = false
		return
	if mname.contains("glass") or mname.contains("window") or mname.contains("windshield"):
		m.roughness = 0.05
		m.metallic = 0.20
		m.clearcoat_enabled = true
		m.clearcoat = 1.0
		m.clearcoat_roughness = 0.03
		return
	if mname.contains("chrome") or mname.contains("rim") or mname.contains("metal"):
		m.metallic = 0.90
		m.roughness = 0.18
		return
	# Atlas-textured stylized trucks (e.g. Kenney colormap.png): gentle clearcoat without turning tires chrome
	if m.albedo_texture != null and (m.albedo_texture.resource_path.to_lower().contains("colormap") or path_low.contains("truck") or path_low.contains("pickup")):
		m.clearcoat_enabled = true
		m.clearcoat = 0.45
		m.clearcoat_roughness = 0.14
		m.roughness = clampf(m.roughness, 0.42, 0.62)
		m.metallic = minf(m.metallic, 0.12)
		return
	# Automotive multi-layer clearcoat paint (CarConcept / Hero Sedans / Police)
	m.clearcoat_enabled = true
	m.clearcoat = 1.0
	m.clearcoat_roughness = 0.04
	m.roughness = clampf(m.roughness, 0.22, 0.36)
	m.metallic = maxf(m.metallic, 0.45)


func _tuck_floating_vehicle_light_rigs() -> int:
	## Tucks VisualFidelity's floating AABB-corner headlight/taillight quads flush onto curved car noses.
	if not is_inside_tree():
		return 0
	var count: int = 0
	var vehicles: Array[Node] = get_tree().get_nodes_in_group("vehicles")
	for v in vehicles:
		if not (v is Node3D) or not is_instance_valid(v):
			continue
		var rig: Node3D = (v as Node3D).get_node_or_null("VfxLightRig") as Node3D
		if rig == null:
			continue
		var rid: int = rig.get_instance_id()
		if _tucked_rigs.has(rid):
			continue
		var saved: Array = []
		for ch in rig.get_children():
			if ch is MeshInstance3D:
				var q: MeshInstance3D = ch as MeshInstance3D
				saved.append({"node": q, "pos": q.position, "scale": q.scale})
				# Pull tapered sports-car light quads inward and slightly slimmer so they sit flush on bodywork
				var is_concept: bool = v.name.to_lower().contains("concept") or v.name.to_lower().contains("sedan")
				if is_concept:
					q.position = Vector3(q.position.x * 0.68, q.position.y * 0.96, q.position.z * 0.87)
					q.scale = Vector3(0.55, 0.50, 0.55)
				else:
					q.position = Vector3(q.position.x * 0.86, q.position.y, q.position.z * 0.96)
					q.scale = Vector3(0.75, 0.70, 0.75)
		_tucked_rigs[rid] = saved
		count += 1
	return count


# ======================================================================
# --gfxshot: Automated BEFORE / AFTER Metal Screenshot & FPS Benchmark
# ======================================================================

func _run_gfxshot_sequence() -> void:
	_shot_running = true
	var out_dir: String = OS.get_user_data_dir() + "/gfxshot"
	DirAccess.make_dir_recursive_absolute(out_dir)

	# Dismiss TestRunKit welcome overlay card if visible so BEFORE/AFTER shots are unobstructed
	var trk: Node = _get_module("test_run_kit")
	if trk != null:
		for ch in trk.get_children():
			if ch is CanvasLayer:
				(ch as CanvasLayer).visible = false
	await _wait_frames(15)

	var hero_mod: Node = _get_module("hero_look")

	# 1. BEFORE capture (UltraGfx OFF + HeroLook OFF)
	set_ultra_enabled(false, false)
	if hero_mod != null and hero_mod.has_method("set_hero_look_enabled"):
		hero_mod.call("set_hero_look_enabled", false)
	await _wait_frames(35)
	var before_stats: Dictionary = await _measure_fps_window(4.0)
	var before_path: String = out_dir + "/01_before_day.png"
	await _save_viewport_png(before_path)
	print("GFXSHOT phase=BEFORE_DAY fps=%.1f low1=%.1f draws=%.0f prims=%.0f vram_mb=%.0f file=%s" % [
		float(before_stats["fps"]), float(before_stats["low1"]),
		float(before_stats["draws"]), float(before_stats["prims"]),
		float(before_stats["vram"]), before_path])

	# 2. AFTER capture (UltraGfx ON + HeroLook ON)
	set_ultra_enabled(true, false)
	if hero_mod != null and hero_mod.has_method("set_hero_look_enabled"):
		hero_mod.call("set_hero_look_enabled", true)
	await _wait_frames(45)
	var after_stats: Dictionary = await _measure_fps_window(4.0)
	var after_path: String = out_dir + "/02_after_day.png"
	await _save_viewport_png(after_path)
	print("GFXSHOT phase=AFTER_DAY fps=%.1f low1=%.1f draws=%.0f prims=%.0f vram_mb=%.0f file=%s" % [
		float(after_stats["fps"]), float(after_stats["low1"]),
		float(after_stats["draws"]), float(after_stats["prims"]),
		float(after_stats["vram"]), after_path])

	# 3. Close-up hero + sports car view (slightly rotated camera to inspect character & car paint)
	var cam_rig: Node = get_tree().get_first_node_in_group(&"camera_rig")
	if is_instance_valid(cam_rig) and "yaw" in cam_rig:
		var yn: Variant = cam_rig.get("yaw")
		if yn is Node3D and is_instance_valid(yn):
			(yn as Node3D).rotate_y(deg_to_rad(145.0))
	await _wait_frames(30)
	var hero_path: String = out_dir + "/03_after_hero_front.png"
	await _save_viewport_png(hero_path)
	print("GFXSHOT phase=AFTER_HERO_FRONT file=%s" % hero_path)

	# 4. Sunset look with UltraGfx ON (if Photoreal is loaded)
	var pr_mod: Node = _get_module("photoreal")
	if pr_mod != null and pr_mod.has_method("_apply_look"):
		pr_mod.set("_look_id", "sunset")
		pr_mod.call("_apply_look", false)
		await _wait_frames(45)
		_polish_active_env_in_place()
		await _wait_frames(20)
		var sunset_path: String = out_dir + "/04_after_sunset.png"
		await _save_viewport_png(sunset_path)
		print("GFXSHOT phase=AFTER_SUNSET file=%s" % sunset_path)
		# Restore day look so user config stays clean
		pr_mod.set("_look_id", "day")
		pr_mod.call("_apply_look", false)

	print("UltraGfx v%s: GFXSHOT COMPLETE -> %s" % [VERSION, out_dir])
	get_tree().quit(0)


func _wait_frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame


func _measure_fps_window(sec: float) -> Dictionary:
	_shot_frames.clear()
	_recording_fps = true
	await get_tree().create_timer(sec, true).timeout
	_recording_fps = false
	var n: int = _shot_frames.size()
	var fps: float = 0.0
	var low1: float = 0.0
	if n >= 5:
		var tot: float = 0.0
		for d in _shot_frames:
			tot += d
		fps = float(n) / maxf(tot, 0.001)
		var s: PackedFloat32Array = _shot_frames.duplicate()
		s.sort()
		low1 = 1.0 / maxf(s[mini(n - 1, int(float(n) * 0.99))], 0.0001)
	return {
		"fps": fps,
		"low1": low1,
		"draws": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		"prims": Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		"vram": Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
	}


func _save_viewport_png(path: String) -> void:
	await RenderingServer.frame_post_draw
	var vp: Viewport = get_viewport()
	if vp == null:
		return
	var tex: ViewportTexture = vp.get_texture()
	if tex == null:
		return
	var img: Image = tex.get_image()
	if img != null and not img.is_empty():
		img.save_png(path)


# ======================================================================
# Helpers
# ======================================================================

func _save_mat_orig(m: StandardMaterial3D) -> void:
	_upgraded_mats[m.get_instance_id()] = {
		"mat": m,
		"cc_en": m.clearcoat_enabled,
		"cc": m.clearcoat,
		"cc_r": m.clearcoat_roughness,
		"rough": m.roughness,
		"metal": m.metallic,
		"bl_en": m.backlight_enabled,
		"bl": m.backlight,
		"nor_en": m.normal_enabled,
		"nor_tex": m.normal_texture,
		"nor_scale": m.normal_scale,
		"tri": m.uv1_triplanar,
		"wtri": m.uv1_world_triplanar,
		"uv_scale": m.uv1_scale,
	}


func _collect_standard_materials(mi: MeshInstance3D) -> Array[StandardMaterial3D]:
	var out: Array[StandardMaterial3D] = []
	if mi.material_override is StandardMaterial3D:
		out.append(mi.material_override as StandardMaterial3D)
		return out
	var surf_cnt: int = mi.mesh.get_surface_count()
	for i in range(surf_cnt):
		var sm: Material = mi.get_surface_override_material(i)
		if sm == null:
			sm = mi.mesh.surface_get_material(i)
		if sm is StandardMaterial3D:
			out.append(sm as StandardMaterial3D)
	return out


func _is_under_vehicle(n: Node) -> bool:
	var cur: Node = n
	for _i in range(6):
		if cur == null:
			return false
		if cur is VehicleBody3D or cur.is_in_group("vehicles") or cur.is_in_group("police"):
			return true
		cur = cur.get_parent()
	return false


func _find_sun(root: Node) -> DirectionalLight3D:
	var any_d: DirectionalLight3D = null
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is DirectionalLight3D:
			var d: DirectionalLight3D = n as DirectionalLight3D
			if d.shadow_enabled:
				return d
			if any_d == null:
				any_d = d
		for c in n.get_children():
			stack.append(c)
	return any_d


func _find_world_env(root: Node) -> WorldEnvironment:
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is WorldEnvironment:
			return n as WorldEnvironment
		for c in n.get_children():
			stack.append(c)
	return null


func _get_module(mod_id: String) -> Node:
	var reg: Node = get_node_or_null("/root/ModuleRegistry")
	if reg != null and reg.has_method("get_module"):
		var m: Variant = reg.call("get_module", mod_id)
		if m is Node and is_instance_valid(m):
			return m as Node
	return null


func _toast(text: String) -> void:
	var eb: Node = get_node_or_null("/root/EventBus")
	if eb != null and eb.has_method("notify"):
		eb.call("notify", text, 2.5)


func _load_cfg() -> void:
	var cf := ConfigFile.new()
	if cf.load(CFG_PATH) != OK:
		_enabled = true
		return
	_enabled = bool(cf.get_value("ultra_gfx", "enabled", true))


func _save_cfg() -> void:
	var cf := ConfigFile.new()
	cf.set_value("ultra_gfx", "enabled", _enabled)
	cf.save(CFG_PATH)
