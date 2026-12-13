## Visual Fidelity v1.8 (Claude, 2026-12-12) — drop-in graphics module for Iron Bay.
## v1.1: fitted to the real project (scripts/core/activity_module.gd, register_world_nodes(root),
## EventBus.notify / player_entered_vehicle / pause_toggled, SaveManager.state, and the existing
## scripts/world/iron_bay_beautifier.gd, whose WorldEnvironment and sun it takes over and restores).
## v1.3: module.json in the registry's format; the beautifier's L key now switches between this
## neo-noir dusk (beautifier dusk) and the beautifier's own Golden Sunset; preset also read from
## the GraphicsQualityManager node when it exposes one.
## Neo-noir coastal dusk: low warm sun over the bay, teal sky, purple harbour haze, wet asphalt with
## puddles that mirror neon, HDR neon bloom, vehicle head/tail/brake lights with haze beams.
## Preset: SaveManager "gs_preset" / a game_settings node if present (polled), else GPU detection.
## No core edits and no new autoloads: works through EventBus, SaveManager, node groups and names.
## Keys: F11 before/after compare, H headlights, [ and ] render scale.
# (no class_name: an older install left "VisualFidelity" in Godot's class cache, which blocked loading)
extends "res://scripts/core/activity_module.gd"

signal fidelity_applied(preset: String)
signal enhancements_toggled(enabled: bool)
signal auto_tuned(step: String, preset: String)

const Presets = preload("res://modules/visual_fidelity/vfx_presets.gd")
const UpgraderScript = preload("res://modules/visual_fidelity/vfx_material_upgrader.gd")
const LightsScript = preload("res://modules/visual_fidelity/vfx_vehicle_lights.gd")
const WET_SHADER_PATH: String = "res://modules/visual_fidelity/shaders/vfx_wet_asphalt.gdshader"
const BEAM_SHADER_PATH: String = "res://modules/visual_fidelity/shaders/vfx_light_beam.gdshader"
const MANIFEST_PATH: String = "res://modules/visual_fidelity/module.json"
const SELF_BIND_DELAY_SEC: float = 3.0

const SAVE_KEY_GS_PRESET: String = "gs_preset"   # owned by game_settings
const SAVE_KEY_ENABLED: String = "vfx_enabled"
const SAVE_KEY_SCALE: String = "vfx_render_scale"
const SAVE_KEY_HEADLIGHTS: String = "vfx_headlights"

const NEON_POOL: int = 12
const PROBE_POOL: int = 6
const VEHICLE_POOL: int = 8
const NEON_SIGN_WORDS: PackedStringArray = ["OPEN 24H", "NOODLES", "MOTEL", "IRON BAY", "DINER", "GARAGE", "HARBOR BAR", "ARCADE"]

var _cfg: Dictionary = {}
var _look: Dictionary = {}
var _preset_id: String = "medium"
var _overrides: Dictionary = {}
var _enabled: bool = true
var _user_scale: float = -1.0
var _cinematic: bool = false
var _mood: Dictionary = {}
var _weather_rain: float = 0.0
var _weather_wet: float = 0.7
var _forward_plus: bool = true
var _tree_ready: bool = false

var _scene_root: Node = null
var _world_env: WorldEnvironment = null
var _own_world_env: WorldEnvironment = null
var _orig_env: Environment = null
var _orig_cam_attr: CameraAttributes = null
var _env: Environment = null
var _cam_attr: CameraAttributesPractical = null
var _sun: DirectionalLight3D = null
var _own_sun: DirectionalLight3D = null
var _sun_orig: Dictionary = {}
var _vp_orig: Dictionary = {}

var _upgrader: Node = null
var _lights: Node = null
var _wet_shader: Shader = null
var _beam_shader: Shader = null

var _neon_emitters: Array[Dictionary] = []   # {id, center, color}
var _neon_omnis: Array[OmniLight3D] = []
var _neon_target: Array[float] = []
var _neon_anchor_done: Dictionary = {}
var _probes: Array[ReflectionProbe] = []
var _rain: GPUParticles3D = null
var _rain_mat: ParticleProcessMaterial = null

var _toast_layer: CanvasLayer = null
var _toast_label: Label = null
var _toast_time: float = 0.0
var _scene_watch: Timer = null
var _last_scene_id: int = 0

var _tick: float = 0.0
var _guard_frames: int = 0
var _guard_time: float = 0.0
var _guard_settle: float = 6.0
var _guard_step: int = 0
var _connections: Array[Dictionary] = []
var _mood_tween: Tween = null
var _booted: bool = false
var _bind_root: Node = null
var _bound_by_host: bool = false
var _paused: bool = false
var _poll_t: float = 0.0
var _beautifier: Node = null
var _beautifier_dusk: bool = true
var _qm: Node = null                 # GraphicsQualityManager, found once per bind (no per-tick tree search)
var _qm_searched: bool = false
var _rs_sig: String = ""             # last RenderingServer quality settings sent
var _retake_times: Array[float] = [] # when the scene watch had to re-apply our look
var _retake_paused: bool = false     # another script keeps changing the environment: stop fighting it
var _hitch_count: int = 0
var _hitch_worst: float = 0.0
var _hitch_window: float = 0.0
var _apply_count_window: int = 0


# ======================================================================
# Lifecycle
# ======================================================================

func _init() -> void:
	module_id = "visual_fidelity"
	display_name = "Visual Fidelity"


func _ready() -> void:
	print("VisualFidelity v1.8: module loaded")
	_boot(_load_manifest())


## Called by the world loader on every bind_world(), like mission_flow. If nothing calls it within
## SELF_BIND_DELAY_SEC (or the module runs standalone), it binds to the current scene by itself.
func register_world_nodes(root):
	_bound_by_host = true
	if not _booted:
		_boot(_load_manifest())
	if _tree_ready:
		_unbind_scene()
	_tree_ready = false
	_bind_root = root
	call_deferred("_on_tree_ready")



func _load_manifest() -> Dictionary:
	var f: FileAccess = FileAccess.open(MANIFEST_PATH, FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	return parsed if parsed is Dictionary else {}


func _boot(config: Dictionary) -> void:
	if _booted:
		return
	_booted = true
	process_mode = Node.PROCESS_MODE_ALWAYS
	_cfg = config.get("settings", {})
	_look = Presets.LOOK_NEO_NOIR_DUSK
	_register_inputs(config.get("input_actions", {}))
	_forward_plus = _detect_forward_plus()

	_wet_shader = load(WET_SHADER_PATH) as Shader
	_beam_shader = load(BEAM_SHADER_PATH) as Shader

	var groups := PackedStringArray()
	for g in _cfg.get("vehicle_groups", ["drivable_vehicle", "enterable_vehicle", "player_vehicle"]):
		groups.append(str(g))

	_upgrader = UpgraderScript.new()
	_upgrader.name = "VfxMaterialUpgrader"
	add_child(_upgrader)
	_upgrader.call("setup", _look, _wet_shader, int(_cfg.get("upgrade_budget_usec", 1500)), groups, self)
	_upgrader.set("distance_cull", bool(_cfg.get("distance_cull", true)))
	_upgrader.connect("neon_found", _on_neon_found)

	_lights = LightsScript.new()
	_lights.name = "VfxVehicleLights"
	add_child(_lights)
	_lights.call("setup", _look, groups, str(_cfg.get("vehicle_forward_axis", "-z")), _beam_shader, VEHICLE_POOL)

	_build_neon_pool()
	_build_probe_pool()
	_build_rain()
	_build_toast()
	_build_scene_watch()

	if is_inside_tree():
		get_tree().create_timer(SELF_BIND_DELAY_SEC, true).timeout.connect(_self_bind)


func _self_bind() -> void:
	if not _bound_by_host and not _tree_ready:
		_on_tree_ready()


func _exit_tree() -> void:
	_teardown()


func _on_tree_ready() -> void:
	if _tree_ready:
		return
	if not is_inside_tree():
		if not tree_entered.is_connected(_on_tree_ready):
			tree_entered.connect(_on_tree_ready, CONNECT_ONE_SHOT | CONNECT_DEFERRED)
		return
	_tree_ready = true
	if not _connections.is_empty():
		_disconnect_signals()
	_enabled = bool(_sm_get(SAVE_KEY_ENABLED, true))
	_user_scale = float(_sm_get(SAVE_KEY_SCALE, -1.0))
	var st_tree: SceneTree = get_tree()
	_scene_root = _bind_root if is_instance_valid(_bind_root) else (st_tree.current_scene if st_tree != null else null)
	_preset_id = _initial_preset()
	_set_weather_id(str(_cfg.get("default_weather", "after_rain")), false)
	_connect_signals()
	_bind_scene()
	if not bool(_sm_get(SAVE_KEY_HEADLIGHTS, true)):
		_lights.call("toggle_headlights")
	if not get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.connect(_on_node_added)
	_scene_watch.start()


func _teardown() -> void:
	if not _tree_ready:
		return
	_tree_ready = false
	if is_instance_valid(_scene_watch):
		_scene_watch.stop()
	var tree: SceneTree = get_tree()
	if tree != null and tree.node_added.is_connected(_on_node_added):
		tree.node_added.disconnect(_on_node_added)
	_disconnect_signals()
	_unbind_scene()


# ======================================================================
# Public API
# ======================================================================

func apply_preset(preset_id: String) -> void:
	var id: String = preset_id.to_lower()
	if not Presets.PRESETS.has(id):
		id = "medium"
	if id != _preset_id:
		_overrides.clear()
		_guard_step = 0
	_preset_id = id
	_apply_all()


func get_preset() -> String:
	return _preset_id


func set_enhancements_enabled(on: bool, persist: bool = true) -> void:
	_enabled = on
	if persist:
		_sm_set(SAVE_KEY_ENABLED, on)
	_apply_all()
	enhancements_toggled.emit(on)


func toggle_compare() -> void:
	set_enhancements_enabled(not _enabled)
	_toast("VISUAL FIDELITY: %s   [F11]" % ("ON" if _enabled else "OFF (original look)"))


## rain and wetness are 0..1. Use set_weather_id("rain") for named presets.
func set_weather(rain: float, wetness: float) -> void:
	_weather_rain = clampf(rain, 0.0, 1.0)
	_weather_wet = clampf(wetness, 0.0, 1.0)
	_apply_weather()


func set_weather_id(weather_id: String) -> void:
	_set_weather_id(weather_id, true)


func set_render_scale(scale: float) -> void:
	_user_scale = clampf(scale, 0.5, 1.0)
	_sm_set(SAVE_KEY_SCALE, _user_scale)
	_apply_viewport()
	_toast("Render scale: %d%%" % int(round(_user_scale * 100.0)))


func reset_render_scale() -> void:
	_user_scale = -1.0
	_sm_set(SAVE_KEY_SCALE, -1.0)
	_apply_viewport()


func set_cinematic(on: bool) -> void:
	_cinematic = on
	if not on:
		_mood.clear()
	_apply_all()


func register_vehicle(node: Node3D) -> void:
	_lights.call("register_vehicle", node)


func register_neon(node: Node3D, color: Color) -> void:
	_neon_emitters.append({"id": node.get_instance_id(), "center": Vector3.ZERO, "color": color})


func rescan_scene() -> void:
	_unbind_scene()
	_bind_scene()


func get_status() -> Dictionary:
	var eff: Dictionary = _effective()
	return {
		"preset": _preset_id,
		"enabled": _enabled,
		"cinematic": _cinematic,
		"forward_plus": _forward_plus,
		"auto_tuned": _overrides.duplicate(),
		"render_scale": _current_scale(eff),
		"weather": {"rain": _weather_rain, "wetness": _weather_wet},
		"materials": _upgrader.get("stats"),
		"vehicles": _lights.call("vehicle_count"),
		"neon_emitters": _neon_emitters.size(),
		"own_environment": _own_world_env != null,
		"own_sun": _own_sun != null
	}


# ======================================================================
# Scene binding
# ======================================================================

func _bind_scene() -> void:
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	_scene_root = _bind_root if is_instance_valid(_bind_root) else tree.current_scene
	if _scene_root == null:
		_scene_root = get_parent()
	_last_scene_id = _scene_root.get_instance_id() if _scene_root != null else 0
	_guard_settle = 6.0

	_beautifier = _find_beautifier(_scene_root)
	if _beautifier != null and "_is_dusk" in _beautifier:
		# Start in the beautifier's dusk state (street lamps and neon on), then layer our look on top.
		_beautifier.set("_is_dusk", true)
		if _beautifier.has_method("_apply_lighting_preset"):
			_beautifier.call("_apply_lighting_preset", true)
	_beautifier_dusk = true
	_world_env = _find_first(_scene_root, "WorldEnvironment") as WorldEnvironment
	_sun = _find_sun(_scene_root)
	_env = _build_environment()
	_cam_attr = _build_camera_attributes()

	if _world_env != null and _world_env != _own_world_env:
		_orig_env = _world_env.environment
		_orig_cam_attr = _world_env.camera_attributes
	else:
		if _own_world_env == null:
			_own_world_env = WorldEnvironment.new()
			_own_world_env.name = "VfxWorldEnvironment"
			add_child(_own_world_env)
		_world_env = _own_world_env
		_orig_env = null
		_orig_cam_attr = null

	if _sun == null and bool(_cfg.get("override_sun", true)):
		_own_sun = DirectionalLight3D.new()
		_own_sun.name = "VfxSun"
		_own_sun.shadow_enabled = true
		add_child(_own_sun)
		_sun = _own_sun
	if _sun != null and _sun != _own_sun:
		_sun_orig = {
			"basis": _sun.global_transform.basis,
			"light_color": _sun.light_color,
			"light_energy": _sun.light_energy,
			"light_angular_distance": _sun.light_angular_distance,
			"light_volumetric_fog_energy": _sun.light_volumetric_fog_energy,
			"shadow_max_distance": _sun.directional_shadow_max_distance,
			"shadow_mode": _sun.directional_shadow_mode
		}

	var vp: Viewport = get_viewport()
	if vp != null:
		_vp_orig = {
			"scaling_3d_mode": vp.scaling_3d_mode,
			"scaling_3d_scale": vp.scaling_3d_scale,
			"use_taa": vp.use_taa,
			"screen_space_aa": vp.screen_space_aa,
			"msaa_3d": vp.msaa_3d
		}

	_upgrader.call("scan", _scene_root)
	_lights.call("rescan_now")
	_register_existing_vehicles(_scene_root)
	_dress_neon_anchors()
	_place_probes()
	_qm = null
	_qm_searched = false
	_rs_sig = ""
	_retake_times.clear()
	_retake_paused = false
	print("VisualFidelity v1.8: bound to %s (beautifier %s, preset %s)" % [
		_scene_root.name if _scene_root != null else "nothing",
		"found" if _beautifier != null else "not found", _preset_id])
	_apply_all()


func _unbind_scene() -> void:
	if is_instance_valid(_upgrader):
		_upgrader.call("restore_all")
	if is_instance_valid(_lights):
		_lights.call("clear")
	_restore_world()
	_neon_emitters.clear()
	_neon_anchor_done.clear()
	for o in _neon_omnis:
		o.visible = false
	for p in _probes:
		p.visible = false
	if is_instance_valid(_rain):
		_rain.emitting = false


func _restore_world() -> void:
	if is_instance_valid(_world_env) and _world_env != _own_world_env:
		_world_env.environment = _orig_env
		_world_env.camera_attributes = _orig_cam_attr
	if is_instance_valid(_own_world_env):
		_own_world_env.environment = null
		_own_world_env.camera_attributes = null
	if is_instance_valid(_sun) and _sun != _own_sun and not _sun_orig.is_empty():
		if _sun.is_inside_tree():
			var xf: Transform3D = _sun.global_transform
			xf.basis = _sun_orig["basis"]
			_sun.global_transform = xf
		_sun.light_color = _sun_orig["light_color"]
		_sun.light_energy = _sun_orig["light_energy"]
		_sun.light_angular_distance = _sun_orig["light_angular_distance"]
		_sun.light_volumetric_fog_energy = _sun_orig["light_volumetric_fog_energy"]
		if _sun_orig.has("shadow_max_distance"):
			_sun.directional_shadow_max_distance = float(_sun_orig["shadow_max_distance"])
			_sun.directional_shadow_mode = int(_sun_orig["shadow_mode"])
	if is_instance_valid(_own_sun):
		_own_sun.visible = false
	var vp: Viewport = get_viewport()
	if vp != null and not _vp_orig.is_empty():
		vp.scaling_3d_mode = _vp_orig["scaling_3d_mode"]
		vp.scaling_3d_scale = _vp_orig["scaling_3d_scale"]
		vp.use_taa = _vp_orig["use_taa"]
		vp.screen_space_aa = _vp_orig["screen_space_aa"]
		vp.msaa_3d = _vp_orig["msaa_3d"]


# ======================================================================
# Apply
# ======================================================================

func _effective() -> Dictionary:
	var eff: Dictionary = Presets.preset(_preset_id).duplicate(true)
	if _preset_id == "high" and not bool(_cfg.get("high_sdfgi", true)):
		eff["sdfgi"] = false
	if _cinematic and _preset_id != "low":
		eff["volumetric_fog"] = true
		eff["ssr_steps"] = maxi(int(eff["ssr_steps"]), 48)
		eff["ssr"] = true
	for k in _overrides:
		eff[k] = _overrides[k]
	if not _forward_plus:
		for k in ["ssao", "ssil", "ssr", "volumetric_fog", "sdfgi", "taa"]:
			eff[k] = false
		eff["scaling"] = "native"
		eff["render_scale"] = 1.0
	return eff


func _apply_all() -> void:
	if not _tree_ready:
		return
	var eff: Dictionary = _effective()
	if _enabled and is_instance_valid(_beautifier) and not _beautifier_dusk:
		return
	_apply_count_window += 1
	if not _enabled:
		_upgrader.call("set_enabled", false)
		_lights.call("set_enabled", false)
		_restore_world()
		for o in _neon_omnis:
			o.visible = false
		for p in _probes:
			p.visible = false
		_rain.emitting = false
		return

	if is_instance_valid(_world_env):
		_world_env.environment = _env
		_world_env.camera_attributes = _cam_attr if bool(eff["auto_exposure"]) else _orig_cam_attr
	if is_instance_valid(_own_sun):
		_own_sun.visible = true
	_apply_environment(eff)
	_apply_sun()
	_apply_viewport()
	_upgrader.call("set_enabled", true)
	_upgrader.call("set_puddle_quality", int(eff["puddle_quality"]))
	_lights.call("set_enabled", true)
	_lights.call("configure", int(eff["lit_vehicles"]), bool(eff["beams"]), int(eff["shadowed_spots"]))
	for i in range(_probes.size()):
		_probes[i].visible = bool(eff["reflection_probes"]) and bool(_probes[i].get_meta("vfx_used", false))
	_rain.amount = maxi(1, int(eff["rain_particles"]))
	_apply_weather()
	fidelity_applied.emit(_preset_id)


func _apply_environment(eff: Dictionary) -> void:
	var e: Environment = _env
	var mood_exp: float = float(_mood.get("exposure_mult", 1.0))
	var mood_glow: float = float(_mood.get("glow_mult", 1.0))
	var mood_fog: float = float(_mood.get("fog_mult", 1.0))
	var mood_con: float = float(_mood.get("contrast_add", 0.0))

	e.tonemap_exposure = float(_look["exposure"]) * mood_exp
	e.ambient_light_energy = float(_look["ambient_energy"])
	e.glow_hdr_threshold = float(_look["glow_threshold"])
	e.fog_light_color = _look["fog_color"]
	e.fog_sun_scatter = float(_look["fog_sun_scatter"])
	e.glow_enabled = bool(eff["glow"])
	e.glow_intensity = float(_look["glow_intensity"]) * mood_glow * (1.1 if _cinematic else 1.0)
	var levels: Array = eff["glow_levels"]
	for i in range(mini(7, levels.size())):
		e.set_glow_level(i, float(levels[i]))
	e.fog_density = float(_look["fog_density"]) * mood_fog
	e.adjustment_contrast = float(_look["contrast"]) + mood_con

	e.ssao_enabled = bool(eff["ssao"])
	e.ssil_enabled = bool(eff["ssil"])
	e.ssr_enabled = bool(eff["ssr"])
	e.ssr_max_steps = maxi(8, int(eff["ssr_steps"]))
	e.sdfgi_enabled = bool(eff["sdfgi"])
	e.volumetric_fog_enabled = bool(eff["volumetric_fog"])
	e.volumetric_fog_density = float(_look["volfog_density"]) * mood_fog

	var sig: String = "%s|%s|%s" % [eff["ssao_half"], eff["volfog_size"], eff["volfog_depth"]]
	if _forward_plus and sig != _rs_sig:
		_rs_sig = sig
		RenderingServer.environment_set_ssao_quality(
			RenderingServer.ENV_SSAO_QUALITY_MEDIUM if not bool(eff["ssao_half"]) else RenderingServer.ENV_SSAO_QUALITY_LOW,
			bool(eff["ssao_half"]), 0.5, 2, 50.0, 300.0)
		RenderingServer.environment_set_ssil_quality(RenderingServer.ENV_SSIL_QUALITY_LOW, true, 0.5, 2, 50.0, 300.0)
		RenderingServer.environment_set_volumetric_fog_volume_size(int(eff["volfog_size"]), int(eff["volfog_depth"]))
		RenderingServer.environment_set_volumetric_fog_filter_active(true)
		RenderingServer.environment_set_sdfgi_ray_count(RenderingServer.ENV_SDFGI_RAY_COUNT_32)
		RenderingServer.environment_set_sdfgi_frames_to_converge(RenderingServer.ENV_SDFGI_CONVERGE_IN_15_FRAMES)


func _apply_sun() -> void:
	if not is_instance_valid(_sun) or not _sun.is_inside_tree() or not bool(_cfg.get("override_sun", true)):
		return
	var xf: Transform3D = _sun.global_transform
	xf.basis = Basis.from_euler(Vector3(deg_to_rad(float(_look["sun_pitch_deg"])), deg_to_rad(float(_look["sun_yaw_deg"])), 0.0))
	_sun.global_transform = xf
	_sun.light_color = _look["sun_color"]
	_sun.light_energy = float(_look["sun_energy"])
	_sun.light_angular_distance = float(_look["sun_angular_size"])
	_sun.light_volumetric_fog_energy = 1.4
	_sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_AND_SKY
	# v1.8: the sun's shadow map re-draws the city once per split. Shorter range = far fewer draw calls.
	if bool(_cfg.get("trim_sun_shadows", true)):
		var far_m: float = 140.0 if _preset_id == "high" else 110.0
		if not is_equal_approx(_sun.directional_shadow_max_distance, far_m):
			_sun.directional_shadow_max_distance = far_m
		var want_mode: int = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if _preset_id == "high" else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		if _sun.directional_shadow_mode != want_mode:
			_sun.directional_shadow_mode = want_mode


func _apply_viewport() -> void:
	var vp: Viewport = get_viewport()
	if vp == null or not _enabled:
		return
	var eff: Dictionary = _effective()
	var mode: String = str(eff["scaling"])
	var rs: float = _current_scale(eff)
	if mode == "native" and rs < 0.99:
		mode = "fsr2"
	# Each viewport setter can rebuild render buffers, so only touch what actually differs.
	var want_mode: int = Viewport.SCALING_3D_MODE_BILINEAR
	var want_scale: float = 1.0
	var want_taa: bool = bool(eff["taa"])
	var want_sharp: float = vp.fsr_sharpness
	match mode:
		"fsr2":
			want_mode = _scaling_const("SCALING_3D_MODE_FSR2", Viewport.SCALING_3D_MODE_FSR)
			want_scale = rs
			want_sharp = 0.35
			want_taa = false
		"fsr1":
			want_mode = Viewport.SCALING_3D_MODE_FSR
			want_scale = rs
			want_sharp = 0.3
			want_taa = false
	if vp.scaling_3d_mode != want_mode:
		vp.scaling_3d_mode = want_mode
	if not is_equal_approx(vp.scaling_3d_scale, want_scale):
		vp.scaling_3d_scale = want_scale
	if not is_equal_approx(vp.fsr_sharpness, want_sharp):
		vp.fsr_sharpness = want_sharp
	if vp.use_taa != want_taa:
		vp.use_taa = want_taa
	var want_aa: int = Viewport.SCREEN_SPACE_AA_FXAA if bool(eff["fxaa"]) else Viewport.SCREEN_SPACE_AA_DISABLED
	if vp.screen_space_aa != want_aa:
		vp.screen_space_aa = want_aa
	if bool(eff["force_msaa_off"]) and vp.msaa_3d != Viewport.MSAA_DISABLED:
		vp.msaa_3d = Viewport.MSAA_DISABLED
	if not vp.use_debanding:
		vp.use_debanding = true


func _current_scale(eff: Dictionary) -> float:
	var base: float = _user_scale if _user_scale > 0.0 else float(eff["render_scale"])
	if _overrides.has("render_scale"):
		base = minf(base, float(_overrides["render_scale"]))
	return clampf(base, 0.5, 1.0)


func _apply_weather() -> void:
	var rain: float = maxf(_weather_rain, float(_mood.get("rain", 0.0)))
	_upgrader.call("set_weather", rain, maxf(_weather_wet, rain))
	if is_instance_valid(_rain):
		_rain.emitting = _enabled and rain > 0.05
		if "amount_ratio" in _rain:
			_rain.set("amount_ratio", clampf(rain, 0.05, 1.0))


func _set_weather_id(weather_id: String, apply: bool) -> void:
	var w: Dictionary = Presets.WEATHER.get(weather_id.to_lower(), Presets.WEATHER["after_rain"])
	_weather_rain = float(w["rain"])
	_weather_wet = float(w["wetness"])
	if apply:
		_apply_weather()


# ======================================================================
# Builders
# ======================================================================

func _build_environment() -> Environment:
	var e := Environment.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = _look["sky_top"]
	sky_mat.sky_horizon_color = _look["sky_horizon"]
	sky_mat.sky_curve = float(_look["sky_curve"])
	sky_mat.sky_energy_multiplier = float(_look["sky_energy"])
	sky_mat.ground_horizon_color = _look["ground_horizon"]
	sky_mat.ground_bottom_color = _look["ground_bottom"]
	sky_mat.sun_angle_max = 12.0
	sky_mat.sun_curve = 0.08
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	e.background_mode = Environment.BG_SKY
	e.sky = sky

	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_energy = float(_look["ambient_energy"])
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY

	e.tonemap_mode = _tonemap_const()
	e.tonemap_white = float(_look["white"])
	if ClassDB.class_has_integer_constant("Environment", "TONE_MAPPER_AGX") and int(e.tonemap_mode) == ClassDB.class_get_integer_constant("Environment", "TONE_MAPPER_AGX"):
		e.tonemap_agx_white = float(_look.get("agx_white", 10.0))
		e.tonemap_agx_contrast = float(_look.get("agx_contrast", 1.45))
	e.tonemap_exposure = float(_look["exposure"])

	e.glow_enabled = true
	e.glow_normalized = false
	e.glow_strength = float(_look["glow_strength"])
	e.glow_bloom = float(_look["glow_bloom"])
	e.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	e.glow_hdr_threshold = float(_look["glow_threshold"])
	e.glow_hdr_scale = float(_look["glow_hdr_scale"])
	e.glow_hdr_luminance_cap = 16.0

	e.fog_enabled = true
	e.fog_light_color = _look["fog_color"]
	e.fog_light_energy = float(_look["fog_energy"])
	e.fog_sun_scatter = float(_look["fog_sun_scatter"])
	e.fog_density = float(_look["fog_density"])
	e.fog_aerial_perspective = float(_look["fog_aerial"])
	e.fog_sky_affect = float(_look["fog_sky_affect"])
	e.fog_height = float(_look["fog_height"])
	e.fog_height_density = float(_look["fog_height_density"])

	e.volumetric_fog_density = float(_look["volfog_density"])
	e.volumetric_fog_albedo = _look["volfog_albedo"]
	e.volumetric_fog_emission = _look["volfog_emission"]
	e.volumetric_fog_anisotropy = float(_look["volfog_anisotropy"])
	e.volumetric_fog_length = float(_look["volfog_length"])
	e.volumetric_fog_sky_affect = 0.25
	e.volumetric_fog_temporal_reprojection_enabled = true

	e.ssao_radius = 1.2
	e.ssao_intensity = 1.6
	e.ssao_power = 1.6
	e.ssil_radius = 5.0
	e.ssil_intensity = 0.8
	e.ssr_fade_in = 0.15
	e.ssr_fade_out = 2.0
	e.ssr_depth_tolerance = 0.25

	e.sdfgi_cascades = 4
	e.sdfgi_min_cell_size = 0.2
	e.sdfgi_use_occlusion = true
	e.sdfgi_read_sky_light = true
	e.sdfgi_energy = 0.9

	e.adjustment_enabled = true
	e.adjustment_brightness = float(_look["brightness"])
	e.adjustment_contrast = float(_look["contrast"])
	e.adjustment_saturation = float(_look["saturation"])
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	grad.colors = PackedColorArray([_look["grade_shadows"], _look["grade_mids"], _look["grade_highs"]])
	var grad_tex := GradientTexture1D.new()
	grad_tex.gradient = grad
	grad_tex.width = 256
	grad_tex.use_hdr = false
	e.adjustment_color_correction = grad_tex
	return e


func _build_camera_attributes() -> CameraAttributesPractical:
	var ca := CameraAttributesPractical.new()
	ca.auto_exposure_enabled = true
	ca.auto_exposure_scale = 0.3
	ca.auto_exposure_speed = 0.6
	# Clamped so the image does not swing hard under bridges and overpasses.
	# v1.8: lower ceiling so a dark dusk street is not brightened into a washed-out haze.
	ca.auto_exposure_min_sensitivity = 100.0
	ca.auto_exposure_max_sensitivity = 220.0
	return ca


func _build_neon_pool() -> void:
	var root := Node3D.new()
	root.name = "VfxNeonLightPool"
	root.top_level = true
	add_child(root)
	for i in range(NEON_POOL):
		var o := OmniLight3D.new()
		o.name = "VfxNeon%d" % i
		o.omni_range = 7.5
		o.omni_attenuation = 1.4
		o.light_energy = 0.0
		o.light_specular = 0.9
		o.light_volumetric_fog_energy = 0.6
		o.shadow_enabled = false
		o.distance_fade_enabled = true
		o.distance_fade_begin = 55.0
		o.distance_fade_length = 15.0
		o.visible = false
		o.top_level = true
		root.add_child(o)
		_neon_omnis.append(o)
		_neon_target.append(0.0)


func _build_probe_pool() -> void:
	for i in range(PROBE_POOL):
		var p := ReflectionProbe.new()
		p.name = "VfxProbe%d" % i
		p.update_mode = ReflectionProbe.UPDATE_ONCE
		p.intensity = 1.0
		p.max_distance = 300.0
		p.enable_shadows = false
		p.interior = false
		p.ambient_mode = ReflectionProbe.AMBIENT_ENVIRONMENT
		p.visible = false
		p.top_level = true
		add_child(p)
		_probes.append(p)


func _build_rain() -> void:
	_rain = GPUParticles3D.new()
	_rain.name = "VfxRain"
	_rain.amount = 1200
	_rain.lifetime = 1.1
	_rain.fixed_fps = 30
	_rain.local_coords = false
	_rain.emitting = false
	_rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rain.visibility_aabb = AABB(Vector3(-32, -32, -32), Vector3(64, 64, 64))
	_rain.top_level = true
	_rain_mat = ParticleProcessMaterial.new()
	_rain_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_rain_mat.emission_box_extents = Vector3(24, 1, 24)
	_rain_mat.direction = Vector3(0.08, -1, 0.03)
	_rain_mat.spread = 3.0
	_rain_mat.initial_velocity_min = 18.0
	_rain_mat.initial_velocity_max = 22.0
	_rain_mat.gravity = Vector3(0, -9.8, 0)
	_rain.process_material = _rain_mat
	var q := QuadMesh.new()
	q.size = Vector2(0.015, 0.55)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.72, 0.8, 0.95, 0.28)
	m.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	m.billboard_keep_scale = true
	q.material = m
	_rain.draw_pass_1 = q
	add_child(_rain)


func _build_toast() -> void:
	_toast_layer = CanvasLayer.new()
	_toast_layer.name = "VfxToastLayer"
	_toast_layer.layer = 93
	_toast_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_toast_layer)
	_toast_label = Label.new()
	_toast_label.anchor_left = 1.0
	_toast_label.anchor_right = 1.0
	_toast_label.anchor_top = 1.0
	_toast_label.anchor_bottom = 1.0
	_toast_label.offset_left = -560.0
	_toast_label.offset_right = -24.0
	_toast_label.offset_top = -64.0
	_toast_label.offset_bottom = -24.0
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_toast_label.add_theme_font_size_override("font_size", 20)
	_toast_label.add_theme_color_override("font_color", Color(0.22, 0.91, 1.0))
	_toast_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_toast_label.add_theme_constant_override("outline_size", 6)
	_toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_label.modulate.a = 0.0
	_toast_layer.add_child(_toast_label)


func _build_scene_watch() -> void:
	_scene_watch = Timer.new()
	_scene_watch.name = "VfxSceneWatch"
	_scene_watch.wait_time = 0.5
	_scene_watch.process_mode = Node.PROCESS_MODE_ALWAYS
	_scene_watch.timeout.connect(_on_scene_watch)
	add_child(_scene_watch)


# ======================================================================
# Neon signs, neon lights and reflection probes
# ======================================================================

func _dress_neon_anchors() -> void:
	if _scene_root == null:
		return
	var anchors: Array[Node] = []
	for n in get_tree().get_nodes_in_group("vfx_neon_anchor"):
		anchors.append(n)
	var stack: Array[Node] = [_scene_root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Node3D and str(n.name).to_lower().begins_with("vfx_neon") and not anchors.has(n):
			anchors.append(n)
		for c in n.get_children():
			stack.append(c)
	var pal: Array = _look["neon_palette"]
	var i: int = 0
	for a in anchors:
		var id: int = a.get_instance_id()
		if _neon_anchor_done.has(id) or not (a is Node3D):
			continue
		_neon_anchor_done[id] = true
		var text: String = str(a.get_meta("vfx_text", NEON_SIGN_WORDS[i % NEON_SIGN_WORDS.size()]))
		var col: Color = pal[i % pal.size()]
		var meta_col: Variant = a.get_meta("vfx_color") if a.has_meta("vfx_color") else null
		if meta_col is Color:
			col = meta_col
		_make_neon_sign(a as Node3D, text, col)
		i += 1


func _make_neon_sign(anchor: Node3D, text: String, col: Color) -> void:
	var sign_root := Node3D.new()
	sign_root.name = "VfxNeonSign"
	sign_root.add_to_group("vfx_skip")
	anchor.add_child(sign_root)
	var energy: float = float(_look["neon_energy"])
	var label := Label3D.new()
	label.text = text
	label.font_size = 96
	label.pixel_size = 0.006
	label.outline_size = 0
	label.shaded = false
	label.double_sided = true
	label.modulate = Color(col.r * energy * 0.6, col.g * energy * 0.6, col.b * energy * 0.6, 1.0)
	label.add_to_group("vfx_skip")
	sign_root.add_child(label)
	# Neon tube frame around the words.
	var w: float = maxf(1.2, float(text.length()) * 96.0 * 0.006 * 0.62) + 0.5
	var h: float = 96.0 * 0.006 + 0.45
	var tube_mat := StandardMaterial3D.new()
	tube_mat.albedo_color = col
	tube_mat.emission_enabled = true
	tube_mat.emission = col
	tube_mat.emission_energy_multiplier = energy
	var t: float = 0.045
	for spec in [[Vector3(0, h * 0.5, 0), Vector3(w, t, t)], [Vector3(0, -h * 0.5, 0), Vector3(w, t, t)], [Vector3(-w * 0.5, 0, 0), Vector3(t, h, t)], [Vector3(w * 0.5, 0, 0), Vector3(t, h, t)]]:
		var box := BoxMesh.new()
		box.size = spec[1]
		var mi := MeshInstance3D.new()
		mi.mesh = box
		mi.material_override = tube_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = spec[0]
		mi.add_to_group("vfx_skip")
		sign_root.add_child(mi)
	_neon_emitters.append({"id": sign_root.get_instance_id(), "center": Vector3(0, 0, 0.4), "color": col})


func _on_neon_found(mesh_id: int, local_center: Vector3, color: Color) -> void:
	_neon_emitters.append({"id": mesh_id, "center": local_center, "color": color})


func _update_neon_pool(eff: Dictionary) -> void:
	var cam: Camera3D = get_viewport().get_camera_3d() if get_viewport() != null else null
	var limit: int = mini(int(eff["neon_lights"]), _neon_omnis.size())
	if cam == null or limit <= 0 or _neon_emitters.is_empty():
		for i in range(_neon_target.size()):
			_neon_target[i] = 0.0
		return
	var cam_pos: Vector3 = cam.global_position
	var ranked: Array = []
	var dead: Array[int] = []
	for idx in range(_neon_emitters.size()):
		var em: Dictionary = _neon_emitters[idx]
		var obj: Object = instance_from_id(int(em["id"]))
		if not (obj is Node3D) or not is_instance_valid(obj):
			dead.append(idx)
			continue
		var n3: Node3D = obj as Node3D
		if not n3.is_visible_in_tree():
			continue
		var wp: Vector3 = n3.global_transform * (em["center"] as Vector3)
		var d: float = wp.distance_squared_to(cam_pos)
		if d < 3600.0:
			ranked.append([d, wp, em["color"]])
	dead.reverse()
	for idx in dead:
		_neon_emitters.remove_at(idx)
	ranked.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	for i in range(_neon_omnis.size()):
		var o: OmniLight3D = _neon_omnis[i]
		if i < limit and i < ranked.size():
			var c: Color = ranked[i][2]
			if not o.visible or o.global_position.distance_squared_to(ranked[i][1]) > 0.25:
				o.light_energy = 0.0
			o.global_position = ranked[i][1]
			o.light_color = c
			o.visible = true
			_neon_target[i] = 1.7
		else:
			_neon_target[i] = 0.0


func _fade_neon(delta: float) -> void:
	for i in range(_neon_omnis.size()):
		var o: OmniLight3D = _neon_omnis[i]
		if not o.visible:
			continue
		o.light_energy = move_toward(o.light_energy, _neon_target[i] if _enabled else 0.0, delta * 4.0)
		if o.light_energy <= 0.001 and _neon_target[i] <= 0.0:
			o.visible = false


func _place_probes() -> void:
	for p in _probes:
		p.set_meta("vfx_used", false)
	var anchors: Array[Node] = get_tree().get_nodes_in_group("vfx_probe_anchor")
	var i: int = 0
	for a in anchors:
		if i >= _probes.size() or not (a is Node3D):
			continue
		var p: ReflectionProbe = _probes[i]
		var sz: Variant = a.get_meta("vfx_size", Vector3(40, 24, 40))
		p.size = sz if sz is Vector3 else Vector3(40, 24, 40)
		p.box_projection = true
		p.global_position = (a as Node3D).global_position
		p.set_meta("vfx_used", true)
		i += 1
	if i == 0:
		# No anchors placed: one wide probe around where the camera starts, so puddles mirror the dusk sky.
		var cam: Camera3D = get_viewport().get_camera_3d() if get_viewport() != null else null
		var p0: ReflectionProbe = _probes[0]
		p0.size = Vector3(240, 70, 240)
		p0.box_projection = false
		p0.global_position = (cam.global_position if cam != null else Vector3.ZERO) + Vector3(0, 6, 0)
		p0.set_meta("vfx_used", true)


# ======================================================================
# Per-frame
# ======================================================================

func _process(delta: float) -> void:
	if not _tree_ready:
		return
	_log_hitches(delta)
	if _toast_time > 0.0:
		_toast_time -= delta
		_toast_label.modulate.a = clampf(_toast_time / 0.5, 0.0, 1.0)
	if not _enabled:
		return
	var eff: Dictionary = _effective()
	_fade_neon(delta)
	_tick += delta
	if _tick >= 0.1:
		_tick = 0.0
		_update_neon_pool(eff)
	if is_instance_valid(_rain) and _rain.emitting:
		var cam: Camera3D = get_viewport().get_camera_3d()
		if cam != null:
			_rain.global_position = cam.global_position + Vector3(0, 12, 0) - cam.global_transform.basis.z * 8.0
	_adaptive_guard(delta)


## Prints one line every 10 s when frames took over 50 ms, so the run log shows if and when the game hitches,
## and whether this module re-applied its look in that window.
func _log_hitches(delta: float) -> void:
	if not bool(_cfg.get("log_hitches", true)):
		return
	var tree: SceneTree = get_tree()
	if tree == null or tree.paused:
		return
	_hitch_window += delta
	if delta > 0.05:
		_hitch_count += 1
		_hitch_worst = maxf(_hitch_worst, delta)
	if _hitch_window < 10.0:
		return
	if _hitch_count > 0:
		print("VisualFidelity v1.8: %d slow frames in 10 s (worst %d ms, %.0f FPS now, look re-applied %d times)" % [
			_hitch_count, int(_hitch_worst * 1000.0), Engine.get_frames_per_second(), _apply_count_window])
	_hitch_window = 0.0
	_hitch_count = 0
	_hitch_worst = 0.0
	_apply_count_window = 0


func _adaptive_guard(delta: float) -> void:
	if not bool(_cfg.get("adaptive_guard", true)) or _cinematic:
		return
	var tree: SceneTree = get_tree()
	if tree == null or tree.paused or _paused:
		return
	if Engine.max_fps > 0 and Engine.max_fps < 58:
		return
	if _guard_settle > 0.0:
		_guard_settle -= delta
		_guard_frames = 0
		_guard_time = 0.0
		return
	_guard_frames += 1
	_guard_time += delta
	if _guard_time < 5.0:
		return
	var avg: float = float(_guard_frames) / _guard_time
	_guard_frames = 0
	_guard_time = 0.0
	if avg >= float(_cfg.get("adaptive_min_fps", 55.0)):
		return
	var ladder: Array = Presets.STEP_DOWN.get(_preset_id, [])
	if _guard_step >= ladder.size():
		return
	var step: String = str(ladder[_guard_step])
	_guard_step += 1
	match step:
		"ssr_half":
			_overrides["ssr_steps"] = maxi(8, int(Presets.preset(_preset_id)["ssr_steps"]) / 2)
		"render_scale":
			var cur: float = _current_scale(_effective())
			_overrides["render_scale"] = maxf(0.67, cur - 0.1)
			if _user_scale > 0.0:
				_user_scale = float(_overrides["render_scale"])
		_:
			_overrides[step] = false
	_guard_settle = 6.0
	_apply_all()
	auto_tuned.emit(step, _preset_id)
	print("VisualFidelity: average %.1f FPS on %s, auto-tuned: %s" % [avg, _preset_id, step])
	_toast("Auto-tuned for 60 FPS: %s off" % step.replace("_", " "))


# ======================================================================
# Input
# ======================================================================

func _unhandled_input(event: InputEvent) -> void:
	if not _tree_ready:
		return
	if event.is_action_pressed("vfx_compare"):
		get_viewport().set_input_as_handled()
		toggle_compare()
	elif event.is_action_pressed("vfx_headlights"):
		get_viewport().set_input_as_handled()
		var on: bool = bool(_lights.call("toggle_headlights"))
		_sm_set(SAVE_KEY_HEADLIGHTS, on)
		_toast("Headlights: %s" % ("ON" if on else "OFF"))
	elif event.is_action_pressed("vfx_scale_down"):
		get_viewport().set_input_as_handled()
		set_render_scale(_current_scale(_effective()) - 0.05)
	elif event.is_action_pressed("vfx_scale_up"):
		get_viewport().set_input_as_handled()
		set_render_scale(_current_scale(_effective()) + 0.05)


func _register_inputs(actions: Dictionary) -> void:
	for action_key in actions:
		var action_name: String = str(action_key)
		if InputMap.has_action(action_name):
			continue
		InputMap.add_action(action_name)
		var kc: Key = OS.find_keycode_from_string(str(actions[action_key]))
		if kc != KEY_NONE:
			var ev := InputEventKey.new()
			ev.keycode = kc
			InputMap.action_add_event(action_name, ev)


# ======================================================================
# Signals in (EventBus, game_settings, cutscene_player)
# ======================================================================

func _connect_signals() -> void:
	var eb: Node = get_node_or_null("/root/EventBus")
	if eb != null:
		_try_connect(eb, "graphics_preset_changed", _on_graphics_preset_changed, 2)
		_try_connect(eb, "weather_changed", _on_weather_changed, 2)
		_try_connect(eb, "time_of_day_changed", _on_time_of_day_changed, 1)
		_try_connect(eb, "player_entered_vehicle", _on_player_entered_vehicle, 1)
		_try_connect(eb, "player_exited_vehicle", _on_player_exited_vehicle, 1)
		_try_connect(eb, "pause_toggled", _on_pause_toggled, 1)
	# cutscene_player is a sibling under ModuleRegistry; prefer its own signals, else EventBus.
	var csp: Node = get_parent().get_node_or_null("cutscene_player") if get_parent() != null else null
	if csp == null and get_tree().root != null:
		csp = get_tree().root.find_child("cutscene_player", true, false)
	var src: Node = csp if (csp != null and csp.has_signal("cutscene_started")) else eb
	if src != null:
		_try_connect(src, "cutscene_started", _on_cutscene_started, 1)
		_try_connect(src, "cutscene_finished", _on_cutscene_finished, 1)
		_try_connect(src, "cutscene_shot_changed", _on_cutscene_shot_changed, 4)


func _try_connect(src: Node, sig: String, cb: Callable, expected_args: int) -> void:
	if not src.has_signal(sig):
		return
	for s in src.get_signal_list():
		if str(s.get("name", "")) == sig:
			var n: int = (s.get("args", []) as Array).size()
			if n != expected_args and n != 0:
				push_warning("VisualFidelity: %s has %d args, expected %d; not connected." % [sig, n, expected_args])
				return
	if not src.is_connected(sig, cb):
		src.connect(sig, cb)
		_connections.append({"src": src, "sig": sig, "cb": cb})


func _disconnect_signals() -> void:
	for c in _connections:
		var src: Node = c["src"] as Node
		if is_instance_valid(src) and src.is_connected(str(c["sig"]), c["cb"]):
			src.disconnect(str(c["sig"]), c["cb"])
	_connections.clear()


func _on_player_entered_vehicle(vehicle: Node) -> void:
	_lights.call("set_player_vehicle", vehicle)


func _on_player_exited_vehicle(_vehicle: Node) -> void:
	_lights.call("set_player_vehicle", null)


func _on_pause_toggled(is_paused: bool) -> void:
	_paused = is_paused
	_guard_settle = 6.0


func _on_graphics_preset_changed(preset_id: String, _preset_data: Dictionary) -> void:
	apply_preset(preset_id)


func _on_weather_changed(weather_id: String, _grip: float) -> void:
	_set_weather_id(weather_id, true)


func _on_time_of_day_changed(hour_24: float) -> void:
	if not bool(_cfg.get("follow_time_of_day", false)) or not is_instance_valid(_sun):
		return
	var elev: float = sin((hour_24 - 6.0) / 12.0 * PI) * 55.0
	var xf: Transform3D = _sun.global_transform
	xf.basis = Basis.from_euler(Vector3(deg_to_rad(-maxf(elev, 2.0)), deg_to_rad(float(_look["sun_yaw_deg"])), 0.0))
	_sun.global_transform = xf
	_sun.light_energy = float(_look["sun_energy"]) * clampf((elev + 4.0) / 10.0, 0.0, 1.0)


func _on_cutscene_started(_id: String) -> void:
	set_cinematic(true)


func _on_cutscene_finished(_id: String) -> void:
	set_cinematic(false)
	_apply_weather()


func _on_cutscene_shot_changed(_id: String, _n: int, lighting: String, _sfx_music: String) -> void:
	var low: String = lighting.to_lower()
	var mood: Dictionary = {}
	for key in Presets.MOODS:
		if low.contains(str(key)):
			var mods: Dictionary = Presets.MOODS[key]
			for m in mods:
				if str(m).ends_with("_mult"):
					mood[m] = float(mood.get(m, 1.0)) * float(mods[m])
				else:
					mood[m] = float(mood.get(m, 0.0)) + float(mods[m])
	_mood = mood
	if not _enabled or _env == null:
		return
	if _mood_tween != null and _mood_tween.is_valid():
		_mood_tween.kill()
	_mood_tween = create_tween().set_parallel(true)
	_mood_tween.tween_property(_env, "tonemap_exposure", float(_look["exposure"]) * float(_mood.get("exposure_mult", 1.0)), 0.6)
	_mood_tween.tween_property(_env, "glow_intensity", float(_look["glow_intensity"]) * float(_mood.get("glow_mult", 1.0)) * 1.1, 0.6)
	_mood_tween.tween_property(_env, "fog_density", float(_look["fog_density"]) * float(_mood.get("fog_mult", 1.0)), 0.6)
	_mood_tween.tween_property(_env, "adjustment_contrast", float(_look["contrast"]) + float(_mood.get("contrast_add", 0.0)), 0.6)
	_apply_weather()


# ======================================================================
# Scene changes and late nodes
# ======================================================================

func _on_scene_watch() -> void:
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	if _bound_by_host:
		if _scene_root != null and not is_instance_valid(_scene_root):
			_scene_root = null
	elif tree.current_scene != null and tree.current_scene.get_instance_id() != _last_scene_id:
		rescan_scene()
		return
	_poll_preset()
	if not (_enabled and _tree_ready):
		return
	if _sun != null and not is_instance_valid(_sun):
		rescan_scene()
		return
	# Beautifier L key: dusk = this module's look, Golden Sunset = the beautifier's own lighting.
	if is_instance_valid(_beautifier) and "_is_dusk" in _beautifier:
		var dusk: bool = bool(_beautifier.get("_is_dusk"))
		if dusk != _beautifier_dusk:
			_beautifier_dusk = dusk
			if dusk:
				_apply_all()
			else:
				_restore_world()
				if _beautifier.has_method("_apply_lighting_preset"):
					_beautifier.call("_apply_lighting_preset", false)
			return
		if not dusk:
			return
	# Anything that swapped or re-tuned the environment while our look is on: take the look back.
	if _retake_paused:
		return
	if is_instance_valid(_world_env) and (_world_env.environment != _env or not is_equal_approx(_env.ambient_light_energy, float(_look["ambient_energy"]))):
		var now: float = Time.get_ticks_msec() / 1000.0
		_retake_times.append(now)
		while not _retake_times.is_empty() and now - _retake_times[0] > 10.0:
			_retake_times.pop_front()
		if _retake_times.size() >= 4:
			_retake_paused = true
			push_warning("VisualFidelity v1.8: another script keeps changing the WorldEnvironment; no longer re-applying the look to avoid stutter.")
			return
		_apply_all()


func _poll_preset() -> void:
	var p: String = _external_preset()
	if p != "" and p != _preset_id:
		apply_preset(p)


## Preset from game settings: SaveManager "gs_preset", then the beautifier's GraphicsQualityManager.
func _external_preset() -> String:
	var saved: String = str(_sm_get(SAVE_KEY_GS_PRESET, "")).to_lower()
	if Presets.PRESETS.has(saved):
		return saved
	if not _qm_searched or (_qm != null and not is_instance_valid(_qm)):
		_qm_searched = true
		_qm = _scene_root.find_child("GraphicsQualityManager", true, false) if is_instance_valid(_scene_root) else null
	var qm: Node = _qm
	if qm == null:
		return ""
	for prop in ["current_preset", "preset", "current_quality", "quality", "quality_level", "level"]:
		if prop in qm:
			return _map_quality(qm.get(prop))
	return ""


func _map_quality(v: Variant) -> String:
	if typeof(v) == TYPE_INT:
		return ["low", "medium", "high", "high", "low"][clampi(int(v), 0, 4)]
	var t: String = str(v).to_lower()
	if t.contains("laptop") or t.contains("low") or t.contains("potato"):
		return "low"
	if t.contains("ultra") or t.contains("high") or t.contains("epic"):
		return "high"
	if t.contains("med") or t.contains("balanced"):
		return "medium"
	return ""


func _register_existing_vehicles(root: Node) -> void:
	if root == null:
		return
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if _is_vehicle(n):
			_lights.call("register_vehicle", n)
			continue
		for c in n.get_children():
			stack.append(c)


func _is_vehicle(n: Node) -> bool:
	if n is VehicleBody3D:
		return true
	var sc: Script = n.get_script() as Script
	return sc != null and sc.get_global_name() == &"TrafficCar"


func _on_node_added(node: Node) -> void:
	if _scene_root == null or not _scene_root.is_ancestor_of(node) or is_ancestor_of(node):
		return
	if node is MeshInstance3D:
		_upgrader.call("enqueue", node)
	elif _is_vehicle(node):
		_lights.call("register_vehicle", node)


# ======================================================================
# Helpers
# ======================================================================

func _initial_preset() -> String:
	var ext: String = _external_preset() if _scene_root != null else ""
	if ext != "":
		return ext
	var saved: String = str(_sm_get(SAVE_KEY_GS_PRESET, "")).to_lower()
	if Presets.PRESETS.has(saved):
		return saved
	var gs: Node = get_parent().get_node_or_null("game_settings") if get_parent() != null else null
	if gs != null and gs.has_method("get_preset"):
		var p: String = str(gs.call("get_preset"))
		if Presets.PRESETS.has(p):
			return p
	var cfg_def: String = str(_cfg.get("default_preset", "auto")).to_lower()
	if Presets.PRESETS.has(cfg_def):
		return cfg_def
	var gpu: String = RenderingServer.get_video_adapter_name().to_lower()
	if gpu.contains("apple") or gpu.contains("m4") or gpu.contains("rtx"):
		return "high"
	return "medium"


func _detect_forward_plus() -> bool:
	var method: String = ""
	if RenderingServer.has_method("get_current_rendering_method"):
		method = str(RenderingServer.call("get_current_rendering_method"))
	if method == "":
		method = str(ProjectSettings.get_setting("rendering/renderer/rendering_method", "forward_plus"))
	return method == "forward_plus" or method == "dummy"


func _tonemap_const() -> int:
	if ClassDB.class_has_integer_constant("Environment", "TONE_MAPPER_AGX"):
		return ClassDB.class_get_integer_constant("Environment", "TONE_MAPPER_AGX")
	return Environment.TONE_MAPPER_ACES


func _scaling_const(name_: String, fallback: int) -> int:
	if ClassDB.class_has_integer_constant("Viewport", name_):
		return ClassDB.class_get_integer_constant("Viewport", name_)
	return fallback


func _find_first(root: Node, cls: String) -> Node:
	if root == null:
		return null
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n.is_class(cls) and not is_ancestor_of(n):
			return n
		for c in n.get_children():
			stack.append(c)
	return null


func _find_beautifier(root: Node) -> Node:
	if root == null:
		return null
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		var sc: Script = n.get_script() as Script
		if sc != null and sc.resource_path.get_file() == "iron_bay_beautifier.gd":
			return n
		for c in n.get_children():
			stack.append(c)
	return null


func _find_sun(root: Node) -> DirectionalLight3D:
	# The world's one shadowed DirectionalLight3D; fall back to any DirectionalLight3D.
	if root == null:
		return null
	var any: DirectionalLight3D = null
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is DirectionalLight3D and not is_ancestor_of(n):
			var d: DirectionalLight3D = n as DirectionalLight3D
			if d.shadow_enabled:
				return d
			if any == null:
				any = d
		for c in n.get_children():
			stack.append(c)
	return any


func _toast(text: String) -> void:
	if not bool(_cfg.get("show_status_toast", true)):
		return
	var eb: Node = get_node_or_null("/root/EventBus")
	if eb != null and eb.has_method("notify"):
		eb.call("notify", text, 2.5)
		return
	if not is_instance_valid(_toast_label):
		return
	_toast_label.text = text
	_toast_label.modulate.a = 1.0
	_toast_time = 2.5


func _emit(sig_name: String, args: Array = []) -> void:
	var eb: Node = get_node_or_null("/root/EventBus")
	if eb != null and eb.has_signal(sig_name):
		eb.callv("emit_signal", [sig_name] + args)


func _sm_get(key: String, default_val: Variant) -> Variant:
	var sm: Node = get_node_or_null("/root/SaveManager")
	if sm == null:
		return default_val
	if sm.has_method("get_value"):
		return sm.call("get_value", key, default_val)
	var st: Variant = sm.get("state")
	if typeof(st) == TYPE_DICTIONARY:
		return (st as Dictionary).get(key, default_val)
	return default_val


func _sm_set(key: String, val: Variant) -> void:
	var sm: Node = get_node_or_null("/root/SaveManager")
	if sm == null:
		return
	if sm.has_method("set_value"):
		sm.call("set_value", key, val)
		return
	var st: Variant = sm.get("state")
	if typeof(st) == TYPE_DICTIONARY:
		(st as Dictionary)[key] = val
