## Iron Bay Photoreal P0 (Claude, 2026-12-13): light, sky and fog fix.
## Phase P0 + P1 of the photorealism handoff in one drop-in module. No core or other-module files edited.
##   - Audit: prints who owns the WorldEnvironment and sun, the values it changes, loaded modules,
##     sky images on disk, and whether F10 is free.
##   - Look: real sky photo (HDRI) for sky, ambient light and reflections; sun placed on the photo's sun;
##     AgX tone mapping with proper white and contrast; light neutral fog; no purple haze, no colour grade.
##   - Exposure is calibrated once per look from the screen, so an unknown sky brightness still lands right.
##   - Look check: run with "-- --lookcheck" to log screen brightness stats and save PNGs, then a 60 s FPS soak.
## Keys: F10 photoreal on/off (off = exactly what was there before), Shift+F10 Day / Sunset / Night.
## Works next to visual_fidelity: its wet roads, car lights, neon and quality auto-tune stay on; only the
## environment, sky and sun belong to this module while F10 is on.
extends "res://scripts/core/activity_module.gd"

const VERSION: String = "P0.1"
const Looks = preload("res://modules/photoreal/pr_looks.gd")
const Check = preload("res://modules/photoreal/pr_look_check.gd")
const CFG_PATH: String = "user://photoreal.cfg"
const SELF_BIND_DELAY_SEC: float = 4.0
const VFX_WAIT_SEC: float = 8.0
const CALIBRATE_STEPS: int = 3
const SOAK_SEC: float = 60.0

var _enabled: bool = true
var _look_id: String = "day"
var _bind_root: Node = null
var _bound: bool = false
var _binding: bool = false
var _wait_t: float = 0.0

var _vfx: Node = null
var _beautifier: Node = null
var _world_env: WorldEnvironment = null
var _own_world_env: WorldEnvironment = null
var _sun: DirectionalLight3D = null

var _env: Environment = null
var _cam: CameraAttributesPractical = null
var _sky_mat: PanoramaSkyMaterial = null
var _orig: Dictionary = {}        # what was there before we applied (restored by F10 off)
var _applied: bool = false

var _sky_cache: Dictionary = {}   # file name -> {"tex": Texture2D, "info": Dictionary}
var _exposure: Dictionary = {}    # look id -> calibrated exposure (this session)
var _sun_basis: Basis = Basis.IDENTITY
var _sun_energy: float = 0.0
var _sun_color: Color = Color.WHITE

var _watch_t: float = 0.0
var _retakes: Array[float] = []
var _retake_paused: bool = false
var _busy: bool = false           # calibration or look check running
var _overlay_ref: Node = null     # TestRunKit controls card, found lazily
var _intro_ref: Node = null       # IntroVideo overlay layer, found lazily
var _lookcheck: bool = false
var _lookspots_dir: String = ""
var _soak: bool = false
var _soak_t: float = 0.0
var _soak_frames: PackedFloat32Array = PackedFloat32Array()
var _drawn: bool = false


func _init() -> void:
	module_id = "photoreal"
	display_name = "Photoreal"


func _ready() -> void:
	print("Photoreal %s: module loaded" % VERSION)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_lookcheck = OS.get_cmdline_user_args().has("--lookcheck")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--lookspots="):
			_lookspots_dir = arg.substr("--lookspots=".length()).strip_edges()
	_load_cfg()
	get_tree().create_timer(SELF_BIND_DELAY_SEC, true).timeout.connect(_request_bind)


## Called by the world loader on every bind_world().
func register_world_nodes(root):
	_bind_root = root
	if _bound:
		_unbind()
	call_deferred("_request_bind")


## Public API: switch to a named look (e.g. "day", "sunset", "night") without saving to disk unless persist is true.
func set_look(look_id: String, persist: bool = false) -> void:
	_enabled = true
	_look_id = look_id
	if _bound:
		_apply_look(false)
	if persist:
		_save_cfg()


func _request_bind() -> void:
	if _bound or _binding:
		return
	_binding = true
	_wait_t = 0.0


func _exit_tree() -> void:
	if _bound:
		_unbind()


# ======================================================================
# Per frame
# ======================================================================

func _process(delta: float) -> void:
	if _binding:
		_wait_t += delta
		var vfx: Node = _find_vfx()
		var vfx_ready: bool = vfx == null or bool(vfx.get("_tree_ready"))
		if (vfx_ready and _wait_t > 0.5) or _wait_t > VFX_WAIT_SEC:
			_binding = false
			_bind()
		return
	if not _bound:
		return
	if _soak:
		_soak_frames.append(delta)
		_soak_t += delta
		if _soak_t >= SOAK_SEC:
			_finish_soak()
	_watch_t += delta
	if _watch_t >= 1.0:
		_watch_t = 0.0
		_watch()


func _unhandled_input(event: InputEvent) -> void:
	if not _bound or not (event is InputEventKey):
		return
	var k: InputEventKey = event as InputEventKey
	if not k.pressed or k.echo or k.keycode != KEY_F10:
		return
	get_viewport().set_input_as_handled()
	if _busy:
		_toast("Photoreal: one moment, measuring the screen")
		return
	if k.shift_pressed:
		var i: int = Looks.ORDER.find(_look_id)
		_look_id = Looks.ORDER[(i + 1) % Looks.ORDER.size()]
		_save_cfg()
		if not _enabled:
			_enabled = true
		_apply_look(true)
	else:
		_enabled = not _enabled
		_save_cfg()
		if _enabled:
			_apply_look(true)
		else:
			_restore()
			_toast("Photoreal: OFF (original look)")
			print("Photoreal %s: OFF, original environment restored" % VERSION)


# ======================================================================
# Bind / audit
# ======================================================================

func _bind() -> void:
	var tree: SceneTree = get_tree()
	var root: Node = _bind_root if is_instance_valid(_bind_root) else tree.current_scene
	if root == null:
		push_warning("Photoreal %s: no scene to bind to" % VERSION)
		return
	_vfx = _find_vfx()
	_beautifier = _find_by_script(root, "iron_bay_beautifier.gd")
	_world_env = null
	if _vfx != null:
		var we: Variant = _vfx.get("_world_env")
		if we is WorldEnvironment and is_instance_valid(we):
			_world_env = we as WorldEnvironment
		var s: Variant = _vfx.get("_sun")
		if s is DirectionalLight3D and is_instance_valid(s):
			_sun = s as DirectionalLight3D
	if _world_env == null:
		_world_env = _find_class(root, "WorldEnvironment") as WorldEnvironment
	if _world_env == null:
		if _own_world_env == null:
			_own_world_env = WorldEnvironment.new()
			_own_world_env.name = "PhotorealWorldEnvironment"
			add_child(_own_world_env)
		_world_env = _own_world_env
	if _sun == null:
		_sun = _find_sun(root)
	_bound = true
	_audit(root)
	if _vfx != null and _vfx.has_signal("fidelity_applied") and not _vfx.is_connected("fidelity_applied", _on_vfx_applied):
		_vfx.connect("fidelity_applied", _on_vfx_applied)
	print("Photoreal %s: bound to %s (visual_fidelity %s, sun %s)" % [VERSION, root.name,
		"found" if _vfx != null else "not found", _sun.name if _sun != null else "none"])
	if not _lookspots_dir.is_empty():
		_run_look_spots()
	elif _lookcheck:
		_run_look_check()
	elif _enabled:
		_apply_look(true)


func _unbind() -> void:
	_restore()
	if is_instance_valid(_vfx) and _vfx.is_connected("fidelity_applied", _on_vfx_applied):
		_vfx.disconnect("fidelity_applied", _on_vfx_applied)
	_bound = false
	_vfx = null
	_beautifier = null
	_world_env = null
	_sun = null


func _audit(root: Node) -> void:
	var p: String = "Photoreal %s AUDIT:" % VERSION
	print("%s WorldEnvironment = %s" % [p, str(_world_env.get_path()) if _world_env.is_inside_tree() else _world_env.name])
	var e: Environment = _world_env.environment
	if e != null:
		var sky_kind: String = "none"
		if e.sky != null and e.sky.sky_material != null:
			sky_kind = e.sky.sky_material.get_class()
		print("%s env tonemap_mode=%d exposure=%.2f white=%.2f agx_white=%.2f agx_contrast=%.2f sky=%s ambient=%.2f" % [
			p, e.tonemap_mode, e.tonemap_exposure, e.tonemap_white, e.tonemap_agx_white, e.tonemap_agx_contrast, sky_kind, e.ambient_light_energy])
		print("%s env fog=%s density=%.4f height_density=%.3f aerial=%.2f volfog=%s/%.4f glow=%s blend=%d intensity=%.2f threshold=%.2f adjust=%s" % [
			p, str(e.fog_enabled), e.fog_density, e.fog_height_density, e.fog_aerial_perspective,
			str(e.volumetric_fog_enabled), e.volumetric_fog_density, str(e.glow_enabled), e.glow_blend_mode,
			e.glow_intensity, e.glow_hdr_threshold, str(e.adjustment_enabled)])
		print("%s env ssao=%s ssil=%s ssr=%s sdfgi=%s" % [p, str(e.ssao_enabled), str(e.ssil_enabled), str(e.ssr_enabled), str(e.sdfgi_enabled)])
	else:
		print("%s env = none" % p)
	if _sun != null:
		print("%s sun %s energy=%.2f pitch=%.1f sky_mode=%d shadow_max=%.0f" % [p, _sun.name, _sun.light_energy,
			rad_to_deg(_sun.global_transform.basis.get_euler().x) if _sun.is_inside_tree() else 0.0,
			_sun.sky_mode, _sun.directional_shadow_max_distance])
	var mods: PackedStringArray = PackedStringArray()
	var reg: Node = get_node_or_null("/root/ModuleRegistry")
	if reg != null and reg.has_method("get_all_modules"):
		for m in reg.call("get_all_modules"):
			if m is Node:
				mods.append(str((m as Node).name))
	print("%s modules: %s" % [p, ", ".join(mods)])
	var f10_users: PackedStringArray = PackedStringArray()
	for action in InputMap.get_actions():
		for ev in InputMap.action_get_events(action):
			if ev is InputEventKey:
				var ke: InputEventKey = ev as InputEventKey
				if ke.keycode == KEY_F10 or ke.physical_keycode == KEY_F10:
					f10_users.append(str(action))
	print("%s F10 bound to: %s" % [p, "nothing (free)" if f10_users.is_empty() else ", ".join(f10_users)])
	var files: PackedStringArray = PackedStringArray()
	var d: DirAccess = DirAccess.open(Looks.HDRI_DIR)
	if d != null:
		for f in d.get_files():
			if f.get_extension().to_lower() in ["hdr", "exr"]:
				files.append(f)
	print("%s sky images in %s: %s" % [p, Looks.HDRI_DIR, ", ".join(files) if not files.is_empty() else "none"])
	for id in Looks.ORDER:
		var look: Dictionary = Looks.LOOKS[id]
		var want: String = str((look["hdri"] as Array)[0])
		print("%s look %s wants %s: %s" % [p, id, want, "OK" if FileAccess.file_exists(Looks.HDRI_DIR + want) else "MISSING (falls back to the next image on the list)"])


# ======================================================================
# Apply / restore
# ======================================================================

## Builds the environment for the current look, takes the environment and sun, then calibrates exposure.
func _apply_look(announce: bool) -> void:
	if not _bound or not is_instance_valid(_world_env):
		return
	var look: Dictionary = Looks.LOOKS[_look_id]
	var sky: Dictionary = {} if str(look.get("sky_type", "hdri")) == "physical" else _get_sky(look)
	_build_env(look, sky)
	_plan_sun(look, sky)
	_take()
	if announce:
		_toast("Photoreal: %s" % str(look["label"]))
	var sky_desc: String = "PhysicalSky" if str(look.get("sky_type", "hdri")) == "physical" else str(sky.get("file", "none"))
	var sky_mult: float = _sky_mat.energy_multiplier if _sky_mat != null else float((look.get("physical_sky", {}) as Dictionary).get("energy_multiplier", 1.0))
	print("Photoreal %s: look %s, sky %s (mean %.3f -> x%.2f), sun elev %.1f deg energy %.2f, exposure %.2f" % [
		VERSION, _look_id, sky_desc, float(sky.get("sky_mean", 0.0)), sky_mult,
		rad_to_deg(asin(clampf(_sun_basis.z.y, -1.0, 1.0))), _sun_energy, _env.tonemap_exposure])
	if not _exposure.has(_look_id) and not _busy:
		_calibrate()


func _build_env(look: Dictionary, sky: Dictionary) -> void:
	var src: Environment = _orig.get("env", null) as Environment
	if src == null and is_instance_valid(_world_env):
		src = _world_env.environment
	var e := Environment.new()
	# Sky photo for background, ambient light and reflections.
	e.background_mode = Environment.BG_SKY
	var s := Sky.new()
	s.radiance_size = Sky.RADIANCE_SIZE_256
	_sky_mat = null
	if str(look.get("sky_type", "hdri")) == "physical":
		var pm := PhysicalSkyMaterial.new()
		var pcfg: Dictionary = look.get("physical_sky", {}) as Dictionary
		pm.rayleigh_coefficient = float(pcfg.get("rayleigh_coefficient", 1.6))
		pm.rayleigh_color = pcfg.get("rayleigh_color", Color(0.24, 0.45, 0.78)) as Color
		pm.mie_coefficient = float(pcfg.get("mie_coefficient", 0.004))
		pm.mie_eccentricity = float(pcfg.get("mie_eccentricity", 0.78))
		pm.mie_color = pcfg.get("mie_color", Color(0.82, 0.88, 0.96)) as Color
		pm.turbidity = float(pcfg.get("turbidity", 7.5))
		pm.sun_disk_scale = float(pcfg.get("sun_disk_scale", 1.0))
		pm.ground_color = pcfg.get("ground_color", Color(0.16, 0.19, 0.23)) as Color
		pm.energy_multiplier = float(pcfg.get("energy_multiplier", 0.72))
		s.sky_material = pm
	elif sky.has("tex"):
		_sky_mat = PanoramaSkyMaterial.new()
		_sky_mat.panorama = sky["tex"] as Texture2D
		var mean: float = maxf(float(sky.get("sky_mean", 1.0)), 0.0001)
		_sky_mat.energy_multiplier = clampf(float(look["sky_mean"]) / mean, 0.05, 20.0)
		s.sky_material = _sky_mat
	elif src != null and src.sky != null:
		s = src.sky
	e.sky = s
	e.sky_rotation = Vector3.ZERO
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_sky_contribution = 1.0
	e.ambient_light_energy = float(look.get("ambient_energy", 1.0))
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	# Tone mapping: AgX with its own white and contrast (tonemap_white does nothing under AgX).
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	e.tonemap_exposure = float(_exposure.get(_look_id, look["exposure"]))
	e.tonemap_agx_white = float(look["agx_white"])
	e.tonemap_agx_contrast = float(look["agx_contrast"])
	e.adjustment_enabled = false
	# Glow only for surfaces brighter than white (lamps, windows, neon), not a haze over everything.
	e.glow_enabled = true
	e.glow_normalized = true
	e.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	e.glow_intensity = float(look["glow_intensity"])
	e.glow_strength = 1.0
	e.glow_bloom = 0.0
	e.glow_hdr_threshold = float(look["glow_threshold"])
	e.glow_hdr_scale = 2.0
	# Light, neutral distance fog coloured from the sky photo's horizon. No height fog, no volumetric fog.
	e.fog_enabled = true
	e.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	e.fog_density = float(look["fog_density"])
	e.fog_aerial_perspective = float(look["fog_aerial"])
	e.fog_sky_affect = float(look["fog_sky_affect"])
	e.fog_height_density = 0.0
	e.fog_sun_scatter = 0.0
	var hc: Color = look.get("horizon_color", sky.get("horizon_color", Color(0.78, 0.82, 0.88))) as Color
	e.fog_light_color = hc.lerp(Color(hc.get_luminance(), hc.get_luminance(), hc.get_luminance()), 0.25)
	e.fog_light_energy = float(look["fog_energy"])
	e.volumetric_fog_enabled = false
	# Screen effects: on/off follows visual_fidelity's quality preset and auto-tune, so FPS stays guarded.
	e.ssao_enabled = src.ssao_enabled if src != null else true
	e.ssao_radius = 1.0
	e.ssao_intensity = 1.2
	e.ssil_enabled = src.ssil_enabled if src != null else false
	e.ssr_enabled = src.ssr_enabled if src != null else true
	e.ssr_max_steps = 48
	e.ssr_depth_tolerance = 0.2
	e.ssr_fade_in = 0.15
	e.ssr_fade_out = 2.0
	e.sdfgi_enabled = src.sdfgi_enabled if src != null else false
	_env = e
	if _cam == null:
		_cam = CameraAttributesPractical.new()
	_apply_p6_auto_exposure(not _busy)


## Photoreal P6: gently clamped auto-exposure for smooth indoor / shaded alley transitions
## (~1.1 EV total range so sky never blows out and night never crushes).
func _apply_p6_auto_exposure(enable: bool) -> void:
	if _cam == null:
		return
	_cam.auto_exposure_enabled = enable
	_cam.auto_exposure_scale = 0.40
	_cam.auto_exposure_speed = 0.65
	if _look_id == "night":
		_cam.auto_exposure_min_sensitivity = 600.0
		_cam.auto_exposure_max_sensitivity = 1150.0
	else:
		_cam.auto_exposure_min_sensitivity = 520.0
		_cam.auto_exposure_max_sensitivity = 1080.0


## Places the sun on the sky photo's bright spot, clamped to the look's elevation band.
func _plan_sun(look: Dictionary, sky: Dictionary) -> void:
	var dir: Vector3 = Vector3.ZERO
	var col: Color = look.get("sun_color", Color(1.0, 0.95, 0.88)) as Color
	if bool(sky.get("ok", false)) and float(sky.get("sun_ratio", 0.0)) > 6.0:
		dir = sky["sun_dir"]
		col = sky["sun_color"]
	if dir == Vector3.ZERO:
		var p: float = deg_to_rad(float(look["sun_default_pitch"]))
		var yaw: float = deg_to_rad(float(look.get("sun_default_yaw", -115.0)))
		dir = Basis.from_euler(Vector3(p, yaw, 0.0)).z
	var flat := Vector3(dir.x, 0.0, dir.z)
	if flat.length() < 0.01:
		flat = Vector3(0.0, 0.0, 1.0)
	flat = flat.normalized()
	var elev: float = clampf(rad_to_deg(asin(clampf(dir.y, -1.0, 1.0))), float(look["sun_min_elev"]), float(look["sun_max_elev"]))
	var er: float = deg_to_rad(elev)
	dir = (flat * cos(er) + Vector3.UP * sin(er)).normalized()
	# A DirectionalLight3D shines along its -Z axis, so +Z points at the sun.
	_sun_basis = Basis.looking_at(-dir, Vector3.UP)
	_sun_color = col.lerp(Color.WHITE, float(look["sun_white_mix"]))
	_sun_energy = float(look["sun_energy"])


## Puts our environment, camera attributes and sun in place. Saves the originals the first time.
func _take() -> void:
	if not is_instance_valid(_world_env):
		return
	if not _applied:
		_orig = {"env": _world_env.environment, "cam": _world_env.camera_attributes}
		if is_instance_valid(_sun):
			_orig["sun"] = _sun_state()
		_orig["lamps"] = _lamp_state()
		_applied = true
	if is_instance_valid(_vfx):
		_vfx.set("_retake_paused", true)   # visual_fidelity stops re-applying its own environment while we own it
	_world_env.environment = _env
	_world_env.camera_attributes = _cam
	_apply_sun()
	_apply_lamps()


func _apply_sun() -> void:
	if not is_instance_valid(_sun) or not _sun.is_inside_tree():
		return
	var look: Dictionary = Looks.LOOKS[_look_id]
	var xf: Transform3D = _sun.global_transform
	xf.basis = _sun_basis
	_sun.global_transform = xf
	_sun.light_color = _sun_color
	_sun.light_energy = _sun_energy
	_sun.light_angular_distance = 0.5
	_sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_AND_SKY if str(look.get("sky_type", "hdri")) == "physical" else DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	_sun.visible = bool(look["sun_visible"])


func _apply_lamps() -> void:
	var want: bool = bool(Looks.LOOKS[_look_id]["street_lamps"])
	for lamp in _lamps():
		if want:
			lamp.visible = true
		elif lamp.visible:
			lamp.visible = false


## Gives back exactly what was there before photoreal took over.
func _restore() -> void:
	if not _applied:
		return
	_applied = false
	if is_instance_valid(_world_env):
		_world_env.environment = _orig.get("env", null) as Environment
		_world_env.camera_attributes = _orig.get("cam", null) as CameraAttributes
	if is_instance_valid(_sun) and _orig.has("sun"):
		var s: Dictionary = _orig["sun"]
		if _sun.is_inside_tree():
			var xf: Transform3D = _sun.global_transform
			xf.basis = s["basis"]
			_sun.global_transform = xf
		_sun.light_color = s["color"]
		_sun.light_energy = s["energy"]
		_sun.light_angular_distance = s["angular"]
		_sun.sky_mode = s["sky_mode"]
		_sun.visible = s["visible"]
	var lamps: Array[Light3D] = _lamps()
	var vis: Array = _orig.get("lamps", [])
	for i in range(mini(lamps.size(), vis.size())):
		lamps[i].visible = bool(vis[i])
	if is_instance_valid(_vfx):
		_vfx.set("_retake_paused", false)
		if bool(_vfx.get("_tree_ready")) and _vfx.has_method("_apply_all"):
			_vfx.call("_apply_all")


func _sun_state() -> Dictionary:
	return {
		"basis": _sun.global_transform.basis if _sun.is_inside_tree() else _sun.transform.basis,
		"color": _sun.light_color,
		"energy": _sun.light_energy,
		"angular": _sun.light_angular_distance,
		"sky_mode": _sun.sky_mode,
		"visible": _sun.visible,
	}


func _lamps() -> Array[Light3D]:
	var out: Array[Light3D] = []
	if not is_instance_valid(_beautifier):
		return out
	var arr: Variant = _beautifier.get("_dusk_lights")
	if arr is Array:
		for l in arr:
			if l is Light3D and is_instance_valid(l):
				out.append(l as Light3D)
	return out


func _lamp_state() -> Array:
	var out: Array = []
	for l in _lamps():
		out.append(l.visible)
	return out


## visual_fidelity re-applied its look (quality change, auto-tune, cutscene): keep its new effect
## settings, put our environment and sun back.
func _on_vfx_applied(_preset: String) -> void:
	if not (_enabled and _applied):
		return
	call_deferred("_reapply_after_vfx")


func _reapply_after_vfx() -> void:
	if not (_enabled and _applied) or not is_instance_valid(_world_env):
		return
	var we: Environment = _world_env.environment
	if we != null and we != _env:
		_orig["env"] = we
		_env.ssao_enabled = we.ssao_enabled
		_env.ssil_enabled = we.ssil_enabled
		_env.ssr_enabled = we.ssr_enabled
		_env.sdfgi_enabled = we.sdfgi_enabled
	_take()


## Once a second: if something else swapped the environment or moved the sun, take it back,
## but stop after 4 times in 10 s so two scripts never fight every frame.
func _watch() -> void:
	if not (_enabled and _applied) or _retake_paused or _busy:
		return
	var lost: bool = not is_instance_valid(_world_env) or _world_env.environment != _env or _world_env.camera_attributes != _cam
	if not lost and is_instance_valid(_sun):
		var want_sky_mode: int = DirectionalLight3D.SKY_MODE_LIGHT_AND_SKY if str(Looks.LOOKS[_look_id].get("sky_type", "hdri")) == "physical" else DirectionalLight3D.SKY_MODE_LIGHT_ONLY
		lost = not is_equal_approx(_sun.light_energy, _sun_energy) or _sun.sky_mode != want_sky_mode
	if not lost and _env != null:
		lost = _env.tonemap_mode != Environment.TONE_MAPPER_AGX or not is_equal_approx(_env.fog_density, float(Looks.LOOKS[_look_id]["fog_density"]))
		if lost:
			var lcfg: Dictionary = Looks.LOOKS[_look_id]
			var sinfo: Dictionary = {} if str(lcfg.get("sky_type", "hdri")) == "physical" else _get_sky(lcfg)
			_build_env(lcfg, sinfo)
	if not lost:
		return
	var now: float = Time.get_ticks_msec() / 1000.0
	_retakes.append(now)
	while not _retakes.is_empty() and now - _retakes[0] > 10.0:
		_retakes.pop_front()
	if _retakes.size() >= 4:
		_retake_paused = true
		push_warning("Photoreal %s: another script keeps changing the environment or sun; no longer taking it back." % VERSION)
		return
	print("Photoreal %s: environment or sun changed by another script, look re-applied" % VERSION)
	if is_instance_valid(_world_env) and _world_env.environment != _env and _world_env.environment != null:
		_orig["env"] = _world_env.environment
	_take()


# ======================================================================
# Sky images
# ======================================================================

## Loads the first sky image of the look that exists, straight from disk (no editor import needed),
## and measures it once. Returns {} when no image is found (the original sky is kept).
func _get_sky(look: Dictionary) -> Dictionary:
	for f in look["hdri"]:
		var file: String = str(f)
		if _sky_cache.has(file):
			return _sky_cache[file]
		var res_path: String = Looks.HDRI_DIR + file
		if not FileAccess.file_exists(res_path):
			continue
		var img: Image = Image.load_from_file(ProjectSettings.globalize_path(res_path))
		if img == null or img.is_empty():
			push_warning("Photoreal %s: could not read %s" % [VERSION, res_path])
			continue
		var t0: int = Time.get_ticks_msec()
		if img.get_format() == Image.FORMAT_RGBE9995:
			img.convert(Image.FORMAT_RGBH)
		var info: Dictionary = Check.analyze_sky(img)
		info["tex"] = ImageTexture.create_from_image(img)
		info["file"] = file
		_sky_cache[file] = info
		print("Photoreal %s: sky %s %dx%d read in %d ms (mean %.3f, sun spot x%.0f brighter, sun elev %.1f deg)" % [
			VERSION, file, img.get_width(), img.get_height(), Time.get_ticks_msec() - t0, float(info.get("sky_mean", 0.0)),
			float(info.get("sun_ratio", 0.0)), rad_to_deg(asin(clampf((info.get("sun_dir", Vector3.UP) as Vector3).y, -1.0, 1.0)))])
		return info
	push_warning("Photoreal %s: no sky image found for look %s; keeping the current sky" % [VERSION, _look_id])
	return {}


# ======================================================================
# Exposure calibration, look check, FPS soak
# ======================================================================

## Waits real seconds, frame by frame. Unlike a timer it ignores pause, time scale and slow motion.
func _wait_real(sec: float) -> void:
	var until: int = Time.get_ticks_msec() + int(sec * 1000.0)
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame


func _mark_drawn() -> void:
	_drawn = true


## Reads the screen after the next drawn frame; if no frame is drawn within 1.5 s
## (window hidden or minimised) it reads whatever is on screen instead of waiting forever.
func _grab() -> Dictionary:
	_drawn = false
	if not RenderingServer.frame_post_draw.is_connected(_mark_drawn):
		RenderingServer.frame_post_draw.connect(_mark_drawn, CONNECT_ONE_SHOT)
	var until: int = Time.get_ticks_msec() + 1500
	while not _drawn and Time.get_ticks_msec() < until:
		await get_tree().process_frame
	if not _drawn:
		print("Photoreal %s: no frame drawn in 1.5 s (is the game window hidden?), reading the screen anyway" % VERSION)
		if RenderingServer.frame_post_draw.is_connected(_mark_drawn):
			RenderingServer.frame_post_draw.disconnect(_mark_drawn)
	var img: Image = get_viewport().get_texture().get_image()
	var st: Dictionary = Check.measure(img)
	st["image"] = img
	return st


## True while TestRunKit's full-screen controls card or IntroVideo splash is showing.
func _overlay_blocking() -> bool:
	if not is_instance_valid(_overlay_ref):
		_overlay_ref = get_tree().root.find_child("ControlsCard", true, false)
	if not is_instance_valid(_intro_ref):
		_intro_ref = get_tree().root.find_child("IntroVideoLayer", true, false)
	var card_on: bool = _overlay_ref is CanvasLayer and (_overlay_ref as CanvasLayer).visible
	var intro_on: bool = _intro_ref is CanvasLayer and (_intro_ref as CanvasLayer).visible
	return card_on or intro_on


## Nudges exposure until the median screen brightness is near the look's target (max 3 steps).
func _calibrate() -> void:
	_busy = true
	_apply_p6_auto_exposure(false)
	var look: Dictionary = Looks.LOOKS[_look_id]
	var target: float = float(look["target_p50"])
	var id: String = _look_id
	var last_p50: float = -1.0
	var clamped: bool = false
	var min_exp: float = 0.50 if id == "night" else 0.78
	var max_exp: float = 1.45 if id == "night" else 1.35
	for i in range(CALIBRATE_STEPS):
		await _wait_real(1.0)
		# Measuring the dark controls card at boot set daytime exposure to 4.0.
		# Wait until it closes, then give the uncovered scene half a second to settle.
		if _overlay_blocking():
			while _overlay_blocking():
				await _wait_real(0.25)
			await _wait_real(0.5)
		if not (_enabled and _applied) or id != _look_id:
			_busy = false
			return
		var st: Dictionary = await _grab()
		if not bool(st.get("ok", false)):
			break
		var p50: float = float(st["p50"])
		last_p50 = p50
		if absf(p50 - target) < 0.04:
			break
		var k: float = clampf(pow(target / maxf(p50, 0.01), 2.2), 0.5, 2.0)
		var raw_exp: float = _env.tonemap_exposure * k
		var next_exp: float = clampf(raw_exp, min_exp, max_exp)
		clamped = not is_equal_approx(raw_exp, next_exp)
		_env.tonemap_exposure = next_exp
	_exposure[id] = _env.tonemap_exposure
	var clamp_tag: String = " [CLAMPED %.2f..%.2f]" % [min_exp, max_exp] if clamped else ""
	print("Photoreal %s: exposure for %s calibrated to %.2f (p50=%.3f, target=%.2f)%s" % [VERSION, id, _env.tonemap_exposure, last_p50, target, clamp_tag])
	_apply_p6_auto_exposure(true)
	_busy = false


func _run_look_check() -> void:
	_busy = true
	_toast("Photoreal look check: hold still about 30 seconds")
	print("Photoreal %s: LOOKCHECK start (hold still, keep the game window in front)" % VERSION)
	var dir: String = OS.get_user_data_dir() + "/lookcheck"
	DirAccess.make_dir_recursive_absolute(dir)
	await _wait_real(3.0)
	print("Photoreal %s: LOOKCHECK step baseline" % VERSION)
	# Baseline: the current look, before photoreal touches anything.
	_report("baseline", await _grab(), {}, dir)
	var keep: String = _look_id
	_enabled = true
	for id in Looks.ORDER:
		print("Photoreal %s: LOOKCHECK step %s" % [VERSION, id])
		_look_id = id
		_busy = false
		_apply_look(false)
		await _wait_real(0.5)
		var until: int = Time.get_ticks_msec() + 12000
		while _busy and Time.get_ticks_msec() < until:
			await _wait_real(0.25)
		_busy = true
		await _wait_real(1.0)
		_report(id, await _grab(), Looks.LOOKS[id]["thresholds"], dir)
	_look_id = keep
	_busy = false
	_apply_look(true)
	print("Photoreal %s: LOOKCHECK done, PNGs in %s" % [VERSION, dir])
	_toast("Look check done. Drive around for 60 seconds.")
	_soak = true
	_soak_t = 0.0
	_soak_frames.clear()


## Deterministic Metal screenshot capture at fixed camera spots for before/after look tuning.
## Invoked via "-- --lookspots=<dir>"; does nothing during normal gameplay.
func _run_look_spots() -> void:
	_busy = true
	var out_dir: String = _lookspots_dir
	if not out_dir.begins_with("/"):
		out_dir = ProjectSettings.globalize_path("res://" + out_dir)
	DirAccess.make_dir_recursive_absolute(out_dir)
	print("Photoreal %s: LOOKSPOTS start -> %s" % [VERSION, out_dir])
	# Wait for CityBlocks, Skyline, UltraGfx, and ShaderWarmup to finish building.
	var reg: Node = get_node_or_null("/root/ModuleRegistry")
	var wait_until: int = Time.get_ticks_msec() + 8000
	while Time.get_ticks_msec() < wait_until:
		var ready_all: bool = true
		if reg != null and reg.has_method("get_module"):
			for pair in [["modern_city", "_built"], ["city_blocks", "_built"], ["skyline", "_built"], ["ultra_gfx", "_applied"], ["shader_warmup", "_done"]]:
				var m: Variant = reg.call("get_module", str(pair[0]))
				if m is Node and is_instance_valid(m as Node):
					var mn: Node = m as Node
					if "_active" in mn and not bool(mn.get("_active")):
						continue
					if str(pair[1]) in mn and not bool(mn.get(str(pair[1]))):
						ready_all = false
						break
		if ready_all:
			break
		await _wait_real(0.2)
	# Dismiss blocking welcome/intro overlays so the 3D viewport is unobstructed.
	for cname in ["ControlsCard", "IntroVideoLayer"]:
		var ov: Node = get_tree().root.find_child(cname, true, false)
		if ov is CanvasLayer:
			(ov as CanvasLayer).visible = false
	var spot_cam := Camera3D.new()
	spot_cam.name = "PhotorealLookSpotsCamera"
	spot_cam.fov = 62.0
	spot_cam.near = 0.2
	spot_cam.far = 2200.0
	var root: Node = _bind_root if is_instance_valid(_bind_root) else get_tree().current_scene
	root.add_child(spot_cam)
	for rig in get_tree().get_nodes_in_group(&"camera_rig"):
		if rig != null and rig.has_method("set_external_camera_override"):
			rig.call("set_external_camera_override", true)
	spot_cam.make_current()
	await _wait_real(0.2)
	var spots: Array = [
		{"name": "aerial_sw_day", "look": "day", "pos": Vector3(-90.0, 110.0, 220.0), "target": Vector3(190.0, 20.0, 20.0)},
		{"name": "street_x258_sunset", "look": "sunset", "pos": Vector3(258.0, 3.0, 82.0), "target": Vector3(258.0, 12.0, -30.0)},
		{"name": "street_x258_closeup_sunset", "look": "sunset", "pos": Vector3(254.0, 2.4, 46.0), "target": Vector3(270.0, 9.5, 10.0)},
		{"name": "street_x258_day", "look": "day", "pos": Vector3(258.0, 3.0, 82.0), "target": Vector3(258.0, 12.0, -30.0)},
		{"name": "street_x258_night", "look": "night", "pos": Vector3(258.0, 3.0, 82.0), "target": Vector3(258.0, 12.0, -30.0)},
		{"name": "starbase_day", "look": "day", "pos": Vector3(34.0, 28.0, -162.0), "target": Vector3(24.0, 24.0, -264.0)},
		{"name": "milbase_day", "look": "day", "pos": Vector3(204.0, 26.0, -162.0), "target": Vector3(246.0, 6.0, -266.0)},
		{"name": "megamap_aerial_day", "look": "day", "pos": Vector3(-1100.0, 420.0, 1150.0), "target": Vector3(100.0, 10.0, -100.0)},
		{"name": "citizens_day", "look": "day", "pos": Vector3(-43.0, 2.2, 8.0), "target": Vector3(-49.0, 1.2, -10.0)},
	]
	_enabled = true
	var active_look: String = ""
	for sp in spots:
		var sname: String = str(sp["name"])
		var lid: String = str(sp["look"])
		for rig in get_tree().get_nodes_in_group(&"camera_rig"):
			if rig != null and rig.has_method("set_external_camera_override"):
				rig.call("set_external_camera_override", true)
		spot_cam.global_position = sp["pos"] as Vector3
		spot_cam.look_at(sp["target"] as Vector3, Vector3.UP)
		spot_cam.make_current()
		if lid != active_look:
			active_look = lid
			_look_id = lid
			_exposure.erase(lid)
			_busy = false
			_apply_look(false)
			await _wait_real(0.4)
			var cal_until: int = Time.get_ticks_msec() + 10000
			while _busy and Time.get_ticks_msec() < cal_until:
				await _wait_real(0.2)
			_busy = true
		for rig in get_tree().get_nodes_in_group(&"camera_rig"):
			if rig != null and rig.has_method("set_external_camera_override"):
				rig.call("set_external_camera_override", true)
		spot_cam.global_position = sp["pos"] as Vector3
		spot_cam.look_at(sp["target"] as Vector3, Vector3.UP)
		spot_cam.make_current()
		await _wait_real(0.6)
		var st: Dictionary = await _grab()
		var th: Dictionary = Looks.LOOKS[lid]["thresholds"]
		var f: PackedStringArray = Check.failures(st, th)
		var verdict: String = "PASS" if f.is_empty() else "FAIL(%s)" % ",".join(f)
		print("LOOKSPOTS spot=%s look=%s p5=%.3f p50=%.3f p95=%.3f sat=%.3f cast=%.3f exposure=%.2f %s" % [
			sname, lid, float(st.get("p5", 0.0)), float(st.get("p50", 0.0)), float(st.get("p95", 0.0)),
			float(st.get("sat", 0.0)), float(st.get("cast", 0.0)), _env.tonemap_exposure if _env != null else 0.0, verdict])
		var img: Image = st.get("image", null) as Image
		if img != null:
			img.save_png("%s/%s.png" % [out_dir, sname])
	print("Photoreal %s: LOOKSPOTS done -> %s" % [VERSION, out_dir])
	get_tree().quit(0)


func _report(id: String, st: Dictionary, th: Dictionary, dir: String) -> void:
	var fps: float = Engine.get_frames_per_second()
	var draws: float = Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	var prims: float = Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	if not bool(st.get("ok", false)):
		print("LOOKCHECK bookmark=player_view look=%s no image captured" % id)
		return
	var verdict: String = "BASELINE"
	if not th.is_empty():
		var f: PackedStringArray = Check.failures(st, th)
		verdict = "PASS" if f.is_empty() else "FAIL(%s)" % ",".join(f)
	print("LOOKCHECK bookmark=player_view look=%s p5=%.3f p50=%.3f p95=%.3f sat=%.3f cast=%.3f exposure=%.2f fps=%.0f draws=%.0f prims=%.0f %s" % [
		id, float(st["p5"]), float(st["p50"]), float(st["p95"]), float(st["sat"]), float(st["cast"]),
		_env.tonemap_exposure if (_env != null and id != "baseline") else 0.0, fps, draws, prims, verdict])
	var img: Image = st.get("image", null) as Image
	if img != null:
		img.save_png("%s/photoreal_p0_%s.png" % [dir, id])


func _finish_soak() -> void:
	_soak = false
	var n: int = _soak_frames.size()
	if n < 10:
		return
	var total: float = 0.0
	for d in _soak_frames:
		total += d
	var sorted: PackedFloat32Array = _soak_frames.duplicate()
	sorted.sort()
	var worst1: float = sorted[mini(n - 1, int(n * 0.99))]
	print("Photoreal %s SOAK: %d s, look %s, average %.1f FPS, 1%% low %.1f FPS, draws %.0f, prims %.0f, video memory %.0f MB" % [
		VERSION, int(SOAK_SEC), _look_id, float(n) / total, 1.0 / maxf(worst1, 0.0001),
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0])
	_toast("FPS test done. You can quit and send the log.")


# ======================================================================
# Helpers
# ======================================================================

func _find_vfx() -> Node:
	var reg: Node = get_node_or_null("/root/ModuleRegistry")
	if reg != null and reg.has_method("get_module"):
		var m: Variant = reg.call("get_module", "visual_fidelity")
		if m is Node and is_instance_valid(m):
			return m as Node
	return null


func _find_by_script(root: Node, file: String) -> Node:
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		var sc: Script = n.get_script() as Script
		if sc != null and sc.resource_path.get_file() == file:
			return n
		for c in n.get_children():
			stack.append(c)
	return null


func _find_class(root: Node, cls: String) -> Node:
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n.is_class(cls) and not is_ancestor_of(n):
			return n
		for c in n.get_children():
			stack.append(c)
	return null


func _find_sun(root: Node) -> DirectionalLight3D:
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
	var eb: Node = get_node_or_null("/root/EventBus")
	if eb != null and eb.has_method("notify"):
		eb.call("notify", text, 2.5)


func _load_cfg() -> void:
	var cf := ConfigFile.new()
	if cf.load(CFG_PATH) != OK:
		return
	_enabled = bool(cf.get_value("photoreal", "enabled", true))
	var l: String = str(cf.get_value("photoreal", "look", "day"))
	if Looks.LOOKS.has(l):
		_look_id = l


func _save_cfg() -> void:
	var cf := ConfigFile.new()
	cf.set_value("photoreal", "enabled", _enabled)
	cf.set_value("photoreal", "look", _look_id)
	cf.save(CFG_PATH)
