## Arsenal v1.3: upgraded third-person shooting for Iron Bay.
## Extends scripts/core/activity_module.gd, binds in register_world_nodes(root), uses EventBus
## (notify, player_entered/exited_vehicle, pause_toggled) and save_state()/load_state().
## Upgrades in v1.3:
##  - Dynamic 4-bar blooming reticle + smooth ADS zoom + X hitmarker (white hit / gold headshot)
##  - Camera recoil kick + smooth recovery + 3rd-person hero aim-facing while aiming/firing
##  - Headshot 2x critical hits on humanoids (police officers & pedestrians) + spark impact bursts
##  - Layered punchy procedural gun audio (pistol/smg/shotgun/rifle/boom/reload/hit/headshot) on Weapons bus
##  - Sleek tactical weapon HUD with live reload progress bar
## Keys (none of the game's taken keys): left mouse fire, hold V aim, mouse wheel or 1-9 pick,
## T reload, X holster / draw, Y test unlock (all weapons, full ammo; turn off in module.json).
extends "res://scripts/core/activity_module.gd"

const VERSION: String = "1.5"
const MANIFEST_PATH: String = "res://modules/arsenal/module.json"
const DATA_PATH: String = "res://modules/arsenal/arsenal_weapons.json"
const SELF_BIND_DELAY_SEC: float = 3.0
const TRACER_LIFE: float = 0.085
const IMPACT_LIFE: float = 0.28
const BULLET_HOLE_POOL: int = 96
const BULLET_HOLE_LIFE: float = 38.0
const VEH_MAX_HP: float = 160.0
const VEH_SMOKE_POOL: int = 10
const SFX_RATE: int = 22050
const PED_HP: float = 60.0

signal weapon_fired(weapon_id: String)
signal weapon_changed(weapon_id: String)

var _cfg: Dictionary = {}
var _weapons: Dictionary = {}            # id -> data
var _order: PackedStringArray = []       # catalogue order
var _owned: PackedStringArray = []
var _ammo: Dictionary = {}               # id -> {"mag": int, "reserve": int}
var _current: String = ""
var _holstered: bool = false
var _in_vehicle: bool = false
var _paused: bool = false
var _cooldown: float = 0.0
var _reload_left: float = 0.0
var _reload_total: float = 1.0
var _booted: bool = false
var _bound: bool = false
var _bound_by_host: bool = false
var _root: Node = null
var _player: Node3D = null
var _player_rids: Array[RID] = []
var _wanted: Node = null
var _gun: MeshInstance3D = null
var _flash_mesh: MeshInstance3D = null
var _sfx: Array[AudioStreamPlayer] = []
var _sfx_i: int = 0
var _shot_sounds: Dictionary = {}
var _hit_marker_t: float = 0.0
var _hit_marker_crit: bool = false
var _logged: Dictionary = {}
var _aiming: bool = false
var _fov_base: float = 75.0
var _fov_initialized: bool = false
var _aim_face_t: float = 0.0
var _bloom_deg: float = 0.0
var _recoil_pitch: float = 0.0
var _recoil_kick_applied: float = 0.0
var _shake_t: float = 0.0
var _shake_amp: float = 0.0
var _rng := RandomNumberGenerator.new()
var fps_mode: bool = false
var _suppressed_by_minigame: bool = false
var _reticle_screen_pos: Vector2 = Vector2(960.0, 540.0)
var _reticle_pos_init: bool = false
var _aim_world_point: Vector3 = Vector3.ZERO
var _aim_target_kind: int = 0          # 0=none, 1=enemy/human, 2=vehicle
var _aim_target_dist: float = 0.0

var _fx_root: Node3D = null
var _tracers: Array[MeshInstance3D] = []
var _tracer_t: Array[float] = []
var _tracer_i: int = 0
var _impacts: Array[MeshInstance3D] = []
var _impact_t: Array[float] = []
var _impact_i: int = 0
var _impact_mat_spark: StandardMaterial3D = null
var _impact_mat_dust: StandardMaterial3D = null
var _impact_mat_blood: StandardMaterial3D = null
var _holes: Array[Dictionary] = []     # {mi, t, col, local_pos, local_basis}
var _hole_i: int = 0
var _hole_mat_concrete: StandardMaterial3D = null
var _hole_mat_metal: StandardMaterial3D = null
var _hole_mat_scorch: StandardMaterial3D = null
var _veh_fx_pool: Array[Dictionary] = [] # {root, smoke, flame, light, target, stage, t}
var _flash: OmniLight3D = null
var _flash_t: float = 0.0

var _hud: CanvasLayer = null
var _hud_card: PanelContainer = null
var _weapon_label: Label = null
var _ammo_label: Label = null
var _hint_label: Label = null
var _reload_bar: ProgressBar = null
var _reticle_root: Control = null
var _reticle_dot: ColorRect = null
var _reticle_bars: Array[ColorRect] = []   # top, bottom, left, right
var _reticle_range: Label = null
var _muzzle_block_marker: ColorRect = null
var _hit_lines: Array[ColorRect] = []      # 4 diagonal X hitmarker pips
var _cross: Label = null                   # kept for backward compatibility if inspected


func _init() -> void:
	module_id = "arsenal"
	display_name = "Arsenal"
	version = "1.5.0"


func _ready() -> void:
	print("Arsenal v%s: module loaded" % VERSION)
	_boot()


func _exit_tree() -> void:
	for sp in _sfx:
		if is_instance_valid(sp):
			sp.stop()
			sp.stream = null


func register_world_nodes(root):
	_bound_by_host = true
	_boot()
	_root = root
	call_deferred("_bind")


# ======================================================================
# Setup
# ======================================================================

func _boot() -> void:
	if _booted:
		return
	_booted = true
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_rng.randomize()
	var manifest: Dictionary = _read_json(MANIFEST_PATH)
	_cfg = manifest.get("settings", {})
	_register_inputs(manifest.get("input_actions", {}))
	var data: Dictionary = _read_json(DATA_PATH)
	for w in data.get("weapons", []):
		if w is Dictionary and w.has("id"):
			_weapons[str(w["id"])] = w
			_order.append(str(w["id"]))
	if _owned.is_empty():
		for id in _cfg.get("starter_loadout", ["pistol"]):
			_grant(str(id), false)
	if _current == "" and not _owned.is_empty():
		_current = _owned[0]
	_build_fx()
	_build_hud()
	if is_inside_tree():
		get_tree().create_timer(SELF_BIND_DELAY_SEC, false).timeout.connect(_self_bind)


func _self_bind() -> void:
	if not _bound_by_host and not _bound:
		_root = get_tree().current_scene
		_bind()


func _bind() -> void:
	if _root == null or not is_instance_valid(_root):
		_root = get_tree().current_scene
	_bound = true
	_find_player()
	_wanted = get_tree().get_first_node_in_group("wanted_controller")
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null:
		_connect(bus, "player_entered_vehicle", _on_entered_vehicle)
		_connect(bus, "player_exited_vehicle", _on_exited_vehicle)
		_connect(bus, "pause_toggled", _on_pause_toggled)
	print("Arsenal v%s: bound to %s (player %s, %d weapons owned)" % [
		VERSION, _root.name if _root != null else "nothing", "found" if _player != null else "NOT found", _owned.size()])
	_refresh_hud()


func _connect(src: Node, sig: String, cb: Callable) -> void:
	if src.has_signal(sig) and not src.is_connected(sig, cb):
		src.connect(sig, cb)


func _find_player() -> void:
	_player = null
	var tree: SceneTree = get_tree()
	for n in tree.get_nodes_in_group("player"):
		if n is Node3D and not (n is VehicleBody3D):
			_player = n
			break
	if _player == null and _root != null:
		_player = _root.find_child("Player", true, false) as Node3D
	_player_rids.clear()
	if _player == null:
		return
	var stack: Array[Node] = [_player]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is CollisionObject3D:
			_player_rids.append((n as CollisionObject3D).get_rid())
		for c in n.get_children():
			stack.append(c)


func _build_fx() -> void:
	_fx_root = Node3D.new()
	_fx_root.name = "ArsenalFX"
	_fx_root.top_level = true
	add_child(_fx_root)

	var tracer_mat := StandardMaterial3D.new()
	tracer_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tracer_mat.albedo_color = Color(1.0, 0.92, 0.56, 0.92)
	tracer_mat.emission_enabled = true
	tracer_mat.emission = Color(1.0, 0.82, 0.35)
	tracer_mat.emission_energy_multiplier = 3.2
	tracer_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var tracer_mesh := BoxMesh.new()
	tracer_mesh.size = Vector3(0.036, 0.036, 1.0)
	tracer_mesh.material = tracer_mat
	for i in range(int(_cfg.get("tracer_pool", 36))):
		var m := MeshInstance3D.new()
		m.mesh = tracer_mesh
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.visible = false
		_fx_root.add_child(m)
		_tracers.append(m)
		_tracer_t.append(0.0)

	_impact_mat_spark = StandardMaterial3D.new()
	_impact_mat_spark.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_impact_mat_spark.albedo_color = Color(1.0, 0.78, 0.34)
	_impact_mat_spark.emission_enabled = true
	_impact_mat_spark.emission = Color(1.0, 0.58, 0.16)
	_impact_mat_spark.emission_energy_multiplier = 3.8

	_impact_mat_dust = StandardMaterial3D.new()
	_impact_mat_dust.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_impact_mat_dust.albedo_color = Color(0.76, 0.74, 0.70, 0.85)
	_impact_mat_dust.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	_impact_mat_blood = StandardMaterial3D.new()
	_impact_mat_blood.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_impact_mat_blood.albedo_color = Color(0.75, 0.06, 0.05, 0.90)
	_impact_mat_blood.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	var imp_mesh := SphereMesh.new()
	imp_mesh.radius = 0.095
	imp_mesh.height = 0.19
	imp_mesh.radial_segments = 8
	imp_mesh.rings = 4
	imp_mesh.material = _impact_mat_spark
	for i in range(int(_cfg.get("impact_pool", 40))):
		var m := MeshInstance3D.new()
		m.mesh = imp_mesh
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.visible = false
		_fx_root.add_child(m)
		_impacts.append(m)
		_impact_t.append(0.0)

	_build_bullet_hole_pool()
	_build_vehicle_damage_pool()

	_flash = OmniLight3D.new()
	_flash.light_color = Color(1.0, 0.76, 0.38)
	_flash.omni_range = 5.0
	_flash.light_energy = 0.0
	_flash.shadow_enabled = false
	_flash.visible = false
	_fx_root.add_child(_flash)

	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.albedo_color = Color(1.0, 0.86, 0.42)
	fm.emission_enabled = true
	fm.emission = Color(1.0, 0.76, 0.28)
	fm.emission_energy_multiplier = 4.5
	var fs := SphereMesh.new()
	fs.radius = 0.13
	fs.height = 0.26
	fs.radial_segments = 8
	fs.rings = 4
	fs.material = fm
	_flash_mesh = MeshInstance3D.new()
	_flash_mesh.mesh = fs
	_flash_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flash_mesh.visible = false
	_fx_root.add_child(_flash_mesh)

	# Keep _gun as MeshInstance3D for full HeroLook v1.1 compatibility.
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.08, 0.08, 0.09)
	gm.metallic = 0.6
	gm.roughness = 0.45
	var gb := BoxMesh.new()
	gb.size = Vector3(0.07, 0.11, 0.5)
	gb.material = gm
	_gun = MeshInstance3D.new()
	_gun.mesh = gb
	_gun.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_gun.visible = false
	_fx_root.add_child(_gun)
	_build_sfx()


## Layered procedural firearm & feedback audio routed onto the Weapons bus.
func _build_sfx() -> void:
	_shot_sounds["pistol"] = _make_layered_shot(0.20, 22.0, 0.52, 1.05, 175.0, 52.0, 0.48)
	_shot_sounds["smg"] = _make_layered_shot(0.14, 30.0, 0.64, 0.92, 220.0, 75.0, 0.36)
	_shot_sounds["shotgun"] = _make_layered_shot(0.38, 11.5, 0.28, 1.45, 130.0, 36.0, 0.72)
	_shot_sounds["rifle"] = _make_layered_shot(0.26, 17.0, 0.46, 1.25, 160.0, 48.0, 0.56)
	_shot_sounds["heavy"] = _make_layered_shot(0.36, 12.0, 0.32, 1.45, 120.0, 34.0, 0.68)
	_shot_sounds["boom"] = _make_layered_shot(0.75, 5.2, 0.14, 2.4, 95.0, 24.0, 0.85)
	_shot_sounds["empty"] = _make_tone_click(0.045, 1250.0, 95.0, 0.30)
	_shot_sounds["reload"] = _make_tone_click(0.09, 640.0, 42.0, 0.42)
	_shot_sounds["hit"] = _make_tone_click(0.055, 1480.0, 58.0, 0.38)
	_shot_sounds["headshot"] = _make_tone_click(0.11, 2280.0, 28.0, 0.52)

	var weapons_bus_ok: bool = AudioServer.get_bus_index(&"Weapons") >= 0
	for i in range(8):
		var sp := AudioStreamPlayer.new()
		sp.volume_db = -4.0
		if weapons_bus_ok:
			sp.bus = &"Weapons"
		add_child(sp)
		_sfx.append(sp)


func _make_layered_shot(duration: float, decay: float, lowpass: float, gain: float, f_start: float, f_end: float, punch: float) -> AudioStreamWAV:
	var n: int = int(SFX_RATE * duration)
	var data := PackedByteArray()
	data.resize(n * 2)
	var prev: float = 0.0
	var phase: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SFX_RATE)
		var env: float = exp(-t * decay)
		var snap: float = exp(-t * 95.0)
		var noise: float = _rng.randf_range(-1.0, 1.0)
		prev = lerpf(prev, noise, lowpass)
		var freq: float = lerpf(f_end, f_start, exp(-t * 28.0))
		phase += TAU * freq / float(SFX_RATE)
		var thump: float = sin(phase) * exp(-t * (decay * 1.15)) * punch
		var sample: float = (prev * env + noise * snap * 0.65 + thump) * gain
		var v: float = clampf(tanh(sample), -1.0, 1.0)
		data.encode_s16(i * 2, int(v * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SFX_RATE
	wav.stereo = false
	wav.data = data
	return wav


func _make_tone_click(duration: float, freq: float, decay: float, gain: float) -> AudioStreamWAV:
	var n: int = int(SFX_RATE * duration)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in range(n):
		var t: float = float(i) / float(SFX_RATE)
		var env: float = exp(-t * decay)
		var s: float = (sin(TAU * freq * t) * 0.75 + sin(TAU * freq * 1.5 * t) * 0.25) * env * gain
		data.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SFX_RATE
	wav.stereo = false
	wav.data = data
	return wav


func _play(kind: String, pitch_jitter: float = 0.08) -> void:
	if _sfx.is_empty() or not _shot_sounds.has(kind):
		return
	var sp: AudioStreamPlayer = _sfx[_sfx_i]
	_sfx_i = (_sfx_i + 1) % _sfx.size()
	sp.stream = _shot_sounds[kind]
	sp.pitch_scale = _rng.randf_range(1.0 - pitch_jitter, 1.0 + pitch_jitter)
	sp.play()


func _sound_kind(w: Dictionary) -> String:
	if float(w["splash"]) > 0.0:
		return "boom"
	if int(w["pellets"]) > 1:
		return "shotgun"
	var wid: String = str(w.get("id", ""))
	if wid == "smg" or wid == "pdw" or wid == "minigun":
		return "smg"
	if wid == "rifle" or wid == "battle_rifle" or wid == "lmg":
		return "rifle"
	if float(w["dmg"]) >= 50.0:
		return "heavy"
	return "pistol"


func _weapon_recoil(w: Dictionary) -> float:
	if float(w["splash"]) > 0.0:
		return 3.4
	if int(w["pellets"]) > 1:
		return 2.8
	if float(w["dmg"]) >= 70.0:
		return 2.6
	if float(w["rpm"]) >= 650.0:
		return 0.72
	return 1.25


## Where the gun's barrel ends: right hand, a little ahead of the player, so tracers show from behind.
func _muzzle_point(cam: Camera3D, aim_dir: Vector3) -> Vector3:
	if fps_mode and cam != null:
		return cam.global_position + cam.global_transform.basis.x * 0.16 - cam.global_transform.basis.y * 0.12 + aim_dir * 0.55
	if _player == null:
		return cam.global_position + aim_dir * 1.5
	var right: Vector3 = cam.global_transform.basis.x
	return _player.global_position + Vector3(0, 1.32, 0) + right * 0.36 + aim_dir * 0.78


func _log_once(key: String, line: String) -> void:
	if _logged.has(key):
		return
	_logged[key] = true
	print("Arsenal v%s: %s" % [VERSION, line])


func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.name = "ArsenalHUD"
	_hud.layer = 6
	add_child(_hud)

	# Bottom-right sleek tactical weapon card
	_hud_card = PanelContainer.new()
	_hud_card.name = "WeaponCard"
	_hud_card.anchor_left = 1.0
	_hud_card.anchor_right = 1.0
	_hud_card.anchor_top = 1.0
	_hud_card.anchor_bottom = 1.0
	_hud_card.offset_left = -310.0
	_hud_card.offset_right = -20.0
	_hud_card.offset_top = -166.0
	_hud_card.offset_bottom = -62.0
	_hud_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card_style := StyleBoxFlat.new()
	card_style.bg_color = Color(0.04, 0.05, 0.08, 0.72)
	card_style.border_color = Color(0.95, 0.74, 0.32, 0.60)
	card_style.set_border_width_all(1)
	card_style.set_corner_radius_all(6)
	card_style.content_margin_left = 14.0
	card_style.content_margin_right = 14.0
	card_style.content_margin_top = 8.0
	card_style.content_margin_bottom = 8.0
	_hud_card.add_theme_stylebox_override("panel", card_style)
	_hud.add_child(_hud_card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 3)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_card.add_child(vbox)

	_weapon_label = Label.new()
	_weapon_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_weapon_label.add_theme_font_size_override("font_size", 15)
	_weapon_label.add_theme_color_override("font_color", Color(0.95, 0.78, 0.40))
	_weapon_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_weapon_label)

	_ammo_label = Label.new()
	_ammo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_ammo_label.add_theme_font_size_override("font_size", 24)
	_ammo_label.add_theme_color_override("font_color", Color(0.98, 0.98, 1.0))
	_ammo_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_ammo_label.add_theme_constant_override("outline_size", 5)
	_ammo_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_ammo_label)

	_reload_bar = ProgressBar.new()
	_reload_bar.custom_minimum_size = Vector2(0.0, 7.0)
	_reload_bar.show_percentage = false
	_reload_bar.min_value = 0.0
	_reload_bar.max_value = 1.0
	_reload_bar.value = 0.0
	_reload_bar.visible = false
	_reload_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rb_bg := StyleBoxFlat.new()
	rb_bg.bg_color = Color(0.14, 0.16, 0.20, 0.85)
	rb_bg.set_corner_radius_all(3)
	var rb_fill := StyleBoxFlat.new()
	rb_fill.bg_color = Color(0.96, 0.72, 0.24, 0.95)
	rb_fill.set_corner_radius_all(3)
	_reload_bar.add_theme_stylebox_override("background", rb_bg)
	_reload_bar.add_theme_stylebox_override("fill", rb_fill)
	vbox.add_child(_reload_bar)

	_hint_label = Label.new()
	_hint_label.text = "LMB Fire | V Aim | T Reload | 1-9 / Wheel"
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_hint_label.add_theme_font_size_override("font_size", 11)
	_hint_label.add_theme_color_override("font_color", Color(0.75, 0.79, 0.86, 0.82))
	_hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_hint_label)

	# Dynamic 4-bar tactical crosshair + X hitmarker + range + obstruction marker
	_reticle_root = Control.new()
	_reticle_root.name = "DynamicCrosshair"
	_reticle_root.anchor_left = 0.0
	_reticle_root.anchor_top = 0.0
	_reticle_root.anchor_right = 0.0
	_reticle_root.anchor_bottom = 0.0
	_reticle_root.position = Vector2(960.0, 540.0)
	_reticle_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_reticle_root)

	_reticle_dot = ColorRect.new()
	_reticle_dot.color = Color(1.0, 1.0, 1.0, 0.94)
	_reticle_dot.size = Vector2(2.5, 2.5)
	_reticle_dot.position = Vector2(-1.25, -1.25)
	_reticle_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reticle_root.add_child(_reticle_dot)

	for i in range(4):
		var bar := ColorRect.new()
		bar.color = Color(0.98, 0.99, 1.0, 0.90)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_reticle_root.add_child(bar)
		_reticle_bars.append(bar)

	_reticle_range = Label.new()
	_reticle_range.text = ""
	_reticle_range.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_reticle_range.position = Vector2(-34.0, 22.0)
	_reticle_range.size = Vector2(68.0, 18.0)
	_reticle_range.add_theme_font_size_override("font_size", 11)
	_reticle_range.add_theme_color_override("font_color", Color(0.96, 0.98, 1.0, 0.85))
	_reticle_range.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.85))
	_reticle_range.add_theme_constant_override("outline_size", 3)
	_reticle_range.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reticle_root.add_child(_reticle_range)

	# Subtle amber diamond showing where the 3rd-person muzzle actually hits when blocked by close cover
	_muzzle_block_marker = ColorRect.new()
	_muzzle_block_marker.color = Color(1.0, 0.72, 0.18, 0.85)
	_muzzle_block_marker.size = Vector2(7.0, 7.0)
	_muzzle_block_marker.pivot_offset = Vector2(3.5, 3.5)
	_muzzle_block_marker.rotation_degrees = 45.0
	_muzzle_block_marker.visible = false
	_muzzle_block_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_muzzle_block_marker)

	var hit_angles: Array[float] = [45.0, 135.0, 225.0, 315.0]
	for deg in hit_angles:
		var hbar := ColorRect.new()
		hbar.color = Color(1.0, 1.0, 1.0, 0.0)
		hbar.size = Vector2(10.0, 2.5)
		hbar.pivot_offset = Vector2(0.0, 1.25)
		hbar.rotation_degrees = deg
		hbar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_reticle_root.add_child(hbar)
		_hit_lines.append(hbar)

	# Hidden compatibility label
	_cross = Label.new()
	_cross.visible = false
	_hud.add_child(_cross)
	_update_reticle_layout(10.0)


# ======================================================================
# Public API (other modules: shops, missions, police_v2)
# ======================================================================

func set_suppressed_by_minigame(suppressed: bool) -> void:
	_suppressed_by_minigame = suppressed
	if suppressed:
		_set_aim(false)


func get_current_weapon_id() -> String:
	return _current


func get_recoil_kick() -> float:
	return _recoil_pitch


func is_aiming() -> bool:
	return _aiming


func is_holstered() -> bool:
	return _holstered


func is_reloading() -> bool:
	return _reload_left > 0.0


func grant_weapon(weapon_id: String) -> bool:
	return _grant(weapon_id, true)


func has_weapon(weapon_id: String) -> bool:
	return _owned.has(weapon_id)


func get_weapon_catalogue() -> Array:
	var out: Array = []
	for id in _order:
		out.append(_weapons[id].duplicate())
	return out


func refill_ammo() -> void:
	for id in _owned:
		_ammo[id] = {"mag": int(_weapons[id]["mag"]), "reserve": int(_weapons[id]["reserve"])}
	_refresh_hud()


func add_ammo_bonus(mag_mult: float = 1.0) -> void:
	if _current == "" or not _weapons.has(_current):
		return
	var w: Dictionary = _weapons[_current]
	var a: Dictionary = _ammo.get(_current, {"mag": 0, "reserve": 0})
	var bonus: int = maxi(1, int(round(float(w["mag"]) * mag_mult)))
	a["reserve"] = int(a.get("reserve", 0)) + bonus
	_ammo[_current] = a
	_refresh_hud()


func _grant(weapon_id: String, announce: bool) -> bool:
	if not _weapons.has(weapon_id) or _owned.has(weapon_id):
		return false
	_owned.append(weapon_id)
	var w: Dictionary = _weapons[weapon_id]
	_ammo[weapon_id] = {"mag": int(w["mag"]), "reserve": int(w["reserve"])}
	if _current.is_empty():
		_current = weapon_id
		_holstered = false
		weapon_changed.emit(_current)
	_refresh_hud()
	if announce:
		_notify("New weapon: %s" % str(w["name"]))
	return true


func purchase_weapon(weapon_id: String, price_override: int = -1) -> bool:
	if not _weapons.has(weapon_id):
		return false
	var w: Dictionary = _weapons[weapon_id]
	var cost: int = price_override if price_override >= 0 else int(w.get("price", 0))
	var sm: Node = get_node_or_null("/root/SaveManager")
	if _owned.has(weapon_id):
		var ammo_cost: int = maxi(100, int(cost / 10))
		if sm != null and sm.has_method("spend_cash") and not bool(sm.call("spend_cash", ammo_cost)):
			_notify("Need $%d for %s ammo." % [ammo_cost, str(w["name"])])
			return false
		_ammo[weapon_id] = {"mag": int(w["mag"]), "reserve": int(w["reserve"])}
		_select(weapon_id)
		if sm != null and sm.has_method("save_game"):
			sm.call("save_game")
		_notify("Refilled %s ammo (-$%d)" % [str(w["name"]), ammo_cost])
		return true
	if cost > 0 and sm != null and sm.has_method("spend_cash") and not bool(sm.call("spend_cash", cost)):
		_notify("Need $%d to buy %s." % [cost, str(w["name"])])
		return false
	_grant(weapon_id, false)
	_select(weapon_id)
	if sm != null and sm.has_method("save_game"):
		sm.call("save_game")
	_notify("Purchased %s (-$%d)!" % [str(w["name"]), cost])
	return true


func get_owned_weapons() -> PackedStringArray:
	return _owned.duplicate()


# ======================================================================
# ActivityModule hooks
# ======================================================================

func get_hud_summary() -> Dictionary:
	if _current == "":
		return {}
	var a: Dictionary = _ammo.get(_current, {})
	return {"weapon": str(_weapons[_current]["name"]), "mag": int(a.get("mag", 0)), "reserve": int(a.get("reserve", 0))}


func save_state() -> Dictionary:
	return {"shop_era": true, "owned": Array(_owned), "ammo": _ammo.duplicate(true), "current": _current, "holstered": _holstered}


func load_state(data):
	if not (data is Dictionary) or (data as Dictionary).is_empty():
		return
	if not bool((data as Dictionary).get("shop_era", false)):
		# Pre-Armory saves had free starter weapons; start unarmed so the player buys what they want.
		_owned.clear()
		_ammo.clear()
		_current = ""
		_refresh_hud()
		return
	var owned: Array = data.get("owned", [])
	_owned.clear()
	for id in owned:
		if _weapons.has(str(id)):
			_owned.append(str(id))
	var saved_ammo: Dictionary = data.get("ammo", {})
	for id in _owned:
		var w: Dictionary = _weapons[id]
		var a: Dictionary = saved_ammo.get(id, {})
		_ammo[id] = {"mag": clampi(int(a.get("mag", w["mag"])), 0, int(w["mag"])), "reserve": maxi(0, int(a.get("reserve", w["reserve"])))}
	_current = str(data.get("current", ""))
	if not _owned.has(_current):
		_current = _owned[0] if not _owned.is_empty() else ""
	_holstered = bool(data.get("holstered", false))
	_refresh_hud()


# ======================================================================
# Input and per-frame
# ======================================================================

func _unhandled_input(event: InputEvent) -> void:
	if not _bound or _paused or _in_vehicle or _suppressed_by_minigame:
		return
	if event.is_action_pressed("arsenal_next"):
		_cycle(1)
	elif event.is_action_pressed("arsenal_prev"):
		_cycle(-1)
	elif event.is_action_pressed("arsenal_reload"):
		_start_reload()
	elif event.is_action_pressed("arsenal_holster"):
		_holstered = not _holstered
		_set_aim(false)
		_notify("Weapon holstered" if _holstered else "Weapon drawn: %s" % _weapon_name())
		_refresh_hud()
	elif event.is_action_pressed("arsenal_test_unlock") and bool(_cfg.get("allow_test_unlock_key", true)):
		for id in _order:
			_grant(id, false)
		refill_ammo()
		_notify("Test unlock: all %d weapons, full ammo" % _owned.size())
	elif event is InputEventKey and event.pressed and not event.echo:
		var k: int = (event as InputEventKey).keycode
		if k >= KEY_1 and k <= KEY_9:
			var idx: int = k - KEY_1
			if idx < _owned.size():
				_select(_owned[idx])
	elif event.is_action_pressed("arsenal_fire"):
		if _holstered:
			_log_once("holstered", "fire pressed while holstered (press X or a number key to draw)")
			_notify("Weapon is holstered: press X or 1-9 to draw")
		elif _current != "":
			_try_fire()
			get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	_tick_fx(delta)
	if not _bound:
		return
	if _current == "":
		if is_instance_valid(_reticle_root):
			_reticle_root.visible = false
		if is_instance_valid(_muzzle_block_marker):
			_muzzle_block_marker.visible = false
		if is_instance_valid(_hud_card):
			_hud_card.visible = not _in_vehicle and not _suppressed_by_minigame
		_pose_gun(false)
		return
	if _player != null and not is_instance_valid(_player):
		_find_player()
	_cooldown = maxf(0.0, _cooldown - delta)
	_bloom_deg = move_toward(_bloom_deg, 0.0, delta * (7.5 if _aiming else 5.2))
	_aim_face_t = maxf(0.0, _aim_face_t - delta)

	if _reload_left > 0.0:
		_reload_left -= delta
		if is_instance_valid(_reload_bar):
			_reload_bar.visible = true
			_reload_bar.value = clampf(1.0 - (_reload_left / maxf(_reload_total, 0.05)), 0.0, 1.0)
		if _reload_left <= 0.0:
			_finish_reload()
	elif is_instance_valid(_reload_bar):
		_reload_bar.visible = false

	var armed: bool = not _in_vehicle and not _holstered and not _paused and not _suppressed_by_minigame
	if is_instance_valid(_reticle_root):
		_reticle_root.visible = armed and bool(_cfg.get("show_crosshair", true))
	if is_instance_valid(_muzzle_block_marker) and not armed:
		_muzzle_block_marker.visible = false
	if is_instance_valid(_hud_card):
		_hud_card.visible = not _in_vehicle and not _suppressed_by_minigame

	_tick_recoil_and_fov(delta, armed)
	_tick_hitmarker_and_reticle(delta, armed)
	_pose_gun(armed)

	if not armed:
		_set_aim(false)
		return

	_set_aim(Input.is_action_pressed("arsenal_aim"))
	if _aiming or _aim_face_t > 0.0:
		_face_hero_to_aim(delta)

	# Automatic weapons keep firing while trigger is held.
	if float(_weapons[_current]["rpm"]) >= 400.0 and Input.is_action_pressed("arsenal_fire") and not _mouse_over_ui():
		_try_fire()


func _face_hero_to_aim(delta: float) -> void:
	if not is_instance_valid(_player) or fps_mode:
		return
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		return
	var hero: Node3D = _player.get_node_or_null("IronBayHeroVisual") as Node3D
	if hero == null:
		hero = _player.get_node_or_null("Visual") as Node3D
	if hero == null:
		return
	var fwd: Vector3 = (_aim_world_point - _player.global_position) if _aim_world_point.length_squared() > 0.01 else (-cam.global_transform.basis.z)
	fwd.y = 0.0
	if fwd.length_squared() < 0.001:
		return
	var target_yaw: float = atan2(fwd.x, fwd.z)
	hero.rotation.y = lerp_angle(hero.rotation.y, target_yaw, clampf(delta * 16.0, 0.0, 1.0))


func _tick_recoil_and_fov(delta: float, armed: bool) -> void:
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		return
	if not _fov_initialized:
		_fov_base = cam.fov
		_fov_initialized = true
	var want_fov: float = maxf(32.0, _fov_base - float(_cfg.get("aim_fov_drop", 15.0))) if (armed and _aiming) else _fov_base
	if absf(cam.fov - want_fov) > 0.02:
		cam.fov = lerpf(cam.fov, want_fov, clampf(delta * 14.0, 0.0, 1.0))

	# Smooth recoil recovery on player camera pivot pitch (without clobbering mouse look)
	var recover_target: float = 0.0
	var new_recoil: float = move_toward(_recoil_pitch, recover_target, delta * 6.5)
	var recoil_delta: float = new_recoil - _recoil_kick_applied
	_recoil_pitch = new_recoil
	_recoil_kick_applied = new_recoil
	if is_instance_valid(_player) and absf(recoil_delta) > 0.0001:
		var pivot: Node3D = _player.get_node_or_null("CameraPivot") as Node3D
		if pivot != null:
			pivot.rotation.x = clampf(pivot.rotation.x + deg_to_rad(recoil_delta), -1.05, 0.55)

	if _shake_t > 0.0:
		_shake_t = maxf(0.0, _shake_t - delta)
		cam.h_offset = _rng.randf_range(-1.0, 1.0) * _shake_amp * (_shake_t / 0.12)
		cam.v_offset = _rng.randf_range(-1.0, 1.0) * _shake_amp * (_shake_t / 0.12)
	elif absf(cam.h_offset) > 0.0001 or absf(cam.v_offset) > 0.0001:
		cam.h_offset = move_toward(cam.h_offset, 0.0, delta * 2.0)
		cam.v_offset = move_toward(cam.v_offset, 0.0, delta * 2.0)


func _tick_hitmarker_and_reticle(delta: float, armed: bool) -> void:
	if not armed or not is_instance_valid(_reticle_root):
		if is_instance_valid(_muzzle_block_marker):
			_muzzle_block_marker.visible = false
		return
	var vp: Viewport = get_viewport()
	if vp == null:
		return
	var vp_size: Vector2 = vp.get_visible_rect().size
	var center: Vector2 = vp_size * 0.5
	var captured: bool = Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED
	var want_pos: Vector2 = center
	if not captured:
		want_pos = vp.get_mouse_position().clamp(Vector2(16.0, 16.0), vp_size - Vector2(16.0, 16.0))
	else:
		# Subtle live recoil lift on the center reticle so firing feels tactile
		want_pos = center + Vector2(0.0, -_recoil_pitch * 2.2)
	if not _reticle_pos_init:
		_reticle_screen_pos = want_pos
		_reticle_pos_init = true
	else:
		var follow_spd: float = 34.0 if not captured else 24.0
		_reticle_screen_pos = _reticle_screen_pos.lerp(want_pos, clampf(delta * follow_spd, 0.0, 1.0))
	_reticle_root.position = _reticle_screen_pos

	# Live 3D aim probe from the reticle's actual screen position
	_aim_target_kind = 0
	_aim_target_dist = 0.0
	var cam: Camera3D = vp.get_camera_3d()
	var w: Dictionary = _weapons.get(_current, {})
	var max_rng: float = float(w.get("range", 120.0))
	var show_block: bool = false
	if cam != null:
		var ray_orig: Vector3 = cam.project_ray_origin(_reticle_screen_pos)
		var ray_dir: Vector3 = cam.project_ray_normal(_reticle_screen_pos)
		var start_along: float = 0.0
		if _player != null and not fps_mode:
			start_along = maxf(0.0, (_player.global_position - ray_orig).dot(ray_dir))
		var from: Vector3 = ray_orig + ray_dir * start_along
		var to: Vector3 = from + ray_dir * max_rng
		var space: PhysicsDirectSpaceState3D = cam.get_world_3d().direct_space_state
		var q := PhysicsRayQueryParameters3D.create(from, to)
		q.exclude = _player_rids
		q.collide_with_areas = false
		var hit: Dictionary = space.intersect_ray(q)
		if not hit.is_empty():
			_aim_world_point = hit["position"] as Vector3
			_aim_target_dist = from.distance_to(_aim_world_point)
			_aim_target_kind = _classify_aim_target(hit["collider"])
		else:
			_aim_world_point = to
		# 3rd-person muzzle obstruction check (shows amber diamond when close cover blocks the barrel)
		if not fps_mode and _player != null and is_instance_valid(_muzzle_block_marker):
			var muz: Vector3 = _muzzle_point(cam, ray_dir)
			var mq := PhysicsRayQueryParameters3D.create(muz, _aim_world_point)
			mq.exclude = _player_rids
			mq.collide_with_areas = false
			var mhit: Dictionary = space.intersect_ray(mq)
			if not mhit.is_empty():
				var mpos: Vector3 = mhit["position"] as Vector3
				if mpos.distance_to(_aim_world_point) > 1.8 and not cam.is_position_behind(mpos):
					var proj: Vector2 = cam.unproject_position(mpos)
					_muzzle_block_marker.position = proj - Vector2(3.5, 3.5)
					show_block = true
	if is_instance_valid(_muzzle_block_marker):
		_muzzle_block_marker.visible = show_block

	var base_spread: float = float(w.get("spread", 1.2))
	var move_add: float = 0.0
	if is_instance_valid(_player) and _player is CharacterBody3D:
		move_add = minf(2.5, (_player as CharacterBody3D).velocity.length() * 0.22)
	var eff_deg: float = (base_spread + _bloom_deg + move_add) * (0.45 if _aiming else 1.0)
	var gap_px: float = clampf(5.0 + eff_deg * 4.2, 4.0, 42.0)
	_update_reticle_layout(gap_px)

	var ret_col: Color = Color(0.98, 0.99, 1.0, 0.90)
	if _reload_left > 0.0:
		ret_col = Color(0.95, 0.65, 0.25, 0.70)
	elif _aim_target_kind == 1:
		ret_col = Color(1.0, 0.24, 0.22, 0.98)
	elif _aim_target_kind == 2:
		ret_col = Color(1.0, 0.78, 0.24, 0.96)
	elif _aiming:
		ret_col = Color(0.95, 0.88, 0.50, 0.96)
	for bar in _reticle_bars:
		bar.color = ret_col
	if is_instance_valid(_reticle_dot):
		_reticle_dot.color = ret_col
	if is_instance_valid(_reticle_range):
		if _aim_target_dist > 0.5 and (_aiming or _aim_target_kind > 0):
			_reticle_range.text = "%dm" % int(round(_aim_target_dist))
			_reticle_range.add_theme_color_override("font_color", ret_col)
		else:
			_reticle_range.text = ""

	if _hit_marker_t > 0.0:
		_hit_marker_t = maxf(0.0, _hit_marker_t - delta)
		var alpha: float = clampf(_hit_marker_t / 0.16, 0.0, 1.0)
		var hcol: Color = Color(1.0, 0.24, 0.18, alpha) if _hit_marker_crit else Color(1.0, 1.0, 1.0, alpha)
		var dist: float = 7.0 if _hit_marker_crit else 5.0
		var dirs: Array[Vector2] = [Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1), Vector2(1, -1)]
		for i in range(mini(_hit_lines.size(), 4)):
			var hl: ColorRect = _hit_lines[i]
			hl.color = hcol
			hl.size = Vector2(12.0 if _hit_marker_crit else 9.0, 2.8 if _hit_marker_crit else 2.2)
			hl.position = dirs[i].normalized() * dist
	else:
		for hl in _hit_lines:
			hl.color.a = 0.0


func _update_reticle_layout(gap: float) -> void:
	if _reticle_bars.size() < 4:
		return
	var len_px: float = 8.0 if _aiming else 10.0
	var thk: float = 2.0
	# Top
	_reticle_bars[0].size = Vector2(thk, len_px)
	_reticle_bars[0].position = Vector2(-thk * 0.5, -(gap + len_px))
	# Bottom
	_reticle_bars[1].size = Vector2(thk, len_px)
	_reticle_bars[1].position = Vector2(-thk * 0.5, gap)
	# Left
	_reticle_bars[2].size = Vector2(len_px, thk)
	_reticle_bars[2].position = Vector2(-(gap + len_px), -thk * 0.5)
	# Right
	_reticle_bars[3].size = Vector2(len_px, thk)
	_reticle_bars[3].position = Vector2(gap, -thk * 0.5)


func _pose_gun(armed: bool) -> void:
	if _gun == null:
		return
	var cam: Camera3D = get_viewport().get_camera_3d()
	_gun.visible = armed and not fps_mode and cam != null and _player != null
	if not _gun.visible:
		return
	var aim_dir: Vector3 = -cam.global_transform.basis.z
	var tip: Vector3 = _muzzle_point(cam, aim_dir)
	var length: float = clampf(0.3 + float(_weapons[_current]["range"]) / 900.0, 0.3, 1.0)
	_gun.scale = Vector3(1.0, 1.0, length / 0.5)
	var centre: Vector3 = tip - aim_dir * (length * 0.5)
	var up: Vector3 = Vector3.UP if absf(aim_dir.dot(Vector3.UP)) < 0.99 else Vector3.FORWARD
	_gun.global_transform = Transform3D(Basis.looking_at(aim_dir, up), centre)
	_gun.scale = Vector3(1.0, 1.0, length / 0.5)


## True while the mouse is over a menu or button (e.g. the TAB Empire menu), so clicks go to the menu.
func _mouse_over_ui() -> bool:
	var vp: Viewport = get_viewport()
	if vp == null or not vp.has_method("gui_get_hovered_control"):
		return false
	var c: Control = vp.call("gui_get_hovered_control") as Control
	return c != null and c.mouse_filter != Control.MOUSE_FILTER_IGNORE and c.is_visible_in_tree()


func _cycle(step: int) -> void:
	if _owned.is_empty():
		return
	var i: int = _owned.find(_current)
	_select(_owned[(i + step + _owned.size()) % _owned.size()])


func _select(weapon_id: String) -> void:
	if weapon_id == _current and not _holstered:
		return
	_current = weapon_id
	_holstered = false
	_reload_left = 0.0
	_cooldown = 0.22
	_bloom_deg = 0.0
	weapon_changed.emit(_current)
	_refresh_hud()


func _start_reload() -> void:
	if _current == "" or _reload_left > 0.0:
		return
	var a: Dictionary = _ammo[_current]
	var w: Dictionary = _weapons[_current]
	if int(a["mag"]) >= int(w["mag"]) or int(a["reserve"]) <= 0:
		return
	_reload_total = clampf(0.85 + float(w["mag"]) * 0.008, 0.85, 2.4)
	_reload_left = _reload_total
	_play("reload", 0.05)
	_refresh_hud()


func _finish_reload() -> void:
	var a: Dictionary = _ammo[_current]
	var need: int = int(_weapons[_current]["mag"]) - int(a["mag"])
	var take: int = mini(need, int(a["reserve"]))
	a["mag"] = int(a["mag"]) + take
	a["reserve"] = int(a["reserve"]) - take
	_play("reload", 0.04)
	_refresh_hud()


# ======================================================================
# Firing
# ======================================================================

func _try_fire() -> void:
	if _cooldown > 0.0 or _reload_left > 0.0 or _in_vehicle or _paused:
		return
	var a: Dictionary = _ammo[_current]
	if int(a["mag"]) <= 0:
		_play("empty", 0.04)
		_start_reload()
		return
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		_log_once("nocam", "fire blocked: no active camera")
		return
	var w: Dictionary = _weapons[_current]
	a["mag"] = int(a["mag"]) - 1
	_cooldown = 60.0 / maxf(1.0, float(w["rpm"]))
	_aim_face_t = 0.65

	var space: PhysicsDirectSpaceState3D = cam.get_world_3d().direct_space_state
	var cam_pos: Vector3 = cam.project_ray_origin(_reticle_screen_pos)
	var aim_dir: Vector3 = cam.project_ray_normal(_reticle_screen_pos)
	var muzzle: Vector3 = _muzzle_point(cam, aim_dir)
	var start_along: float = 0.0
	if _player != null and not fps_mode:
		start_along = maxf(0.0, (_player.global_position - cam_pos).dot(aim_dir))
	var spread: float = (float(w["spread"]) + _bloom_deg) * (0.45 if _aiming else 1.0)
	var pellets: int = maxi(1, int(w["pellets"]))
	var any_hit: bool = false
	var any_crit: bool = false

	for p in range(pellets):
		var dir: Vector3 = _spread_dir(aim_dir, cam, spread)
		var from: Vector3 = cam_pos + dir * start_along
		var to: Vector3 = from + dir * float(w["range"])
		var q := PhysicsRayQueryParameters3D.create(from, to)
		q.exclude = _player_rids
		q.collide_with_areas = false
		var hit: Dictionary = space.intersect_ray(q)
		var end: Vector3 = to
		if not hit.is_empty():
			end = hit["position"]
			var hit_normal: Vector3 = hit.get("normal", Vector3.UP) as Vector3
			var hit_col: Object = hit["collider"]
			var surf_kind: int = _surface_kind_of(hit_col)
			_spawn_impact(end, hit_normal, surf_kind)
			if surf_kind != 2 and float(w["splash"]) <= 0.0:
				_spawn_bullet_hole(end, hit_normal, hit_col, surf_kind == 1)
			if float(w["splash"]) <= 0.0:
				var res: int = _apply_hit(hit_col, float(w["dmg"]), dir, end)
				if res > 0:
					any_hit = true
				if res >= 2:
					any_crit = true
		if float(w["splash"]) > 0.0 and not hit.is_empty():
			_explode(space, end, float(w["splash"]), float(w["dmg"]))
		_spawn_tracer(muzzle, end)

	if any_crit:
		_trigger_hitmarker(true)
		_play("headshot", 0.04)
	elif any_hit:
		_trigger_hitmarker(false)
		_play("hit", 0.05)

	# Recoil kick + dynamic bloom + subtle camera punch
	var kick: float = _weapon_recoil(w) * (0.50 if _aiming else 1.0)
	_recoil_pitch = minf(_recoil_pitch + kick, 6.5)
	_bloom_deg = minf(_bloom_deg + kick * 0.85, 5.5)
	_shake_t = 0.12
	_shake_amp = clampf(kick * 0.018, 0.012, 0.065)

	_muzzle_flash(muzzle)
	_play(_sound_kind(w), 0.07)
	_log_once("first_shot", "first shot fired (%s)" % _weapon_name())
	weapon_fired.emit(_current)
	if int(a["mag"]) <= 0:
		_start_reload()
	_refresh_hud()


func _trigger_hitmarker(crit: bool) -> void:
	_hit_marker_t = 0.22 if crit else 0.15
	_hit_marker_crit = crit


func _spread_dir(fwd: Vector3, cam: Camera3D, deg: float) -> Vector3:
	if deg <= 0.0:
		return fwd
	var r: float = deg_to_rad(deg) * sqrt(_rng.randf())
	var ang: float = _rng.randf() * TAU
	var right: Vector3 = cam.global_transform.basis.x
	var up: Vector3 = cam.global_transform.basis.y
	return (fwd + right * tan(r) * cos(ang) + up * tan(r) * sin(ang)).normalized()


func _explode(space: PhysicsDirectSpaceState3D, at: Vector3, radius: float, dmg: float) -> void:
	var shape := SphereShape3D.new()
	shape.radius = radius
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.transform = Transform3D(Basis.IDENTITY, at)
	q.exclude = _player_rids
	var seen: Dictionary = {}
	for r in space.intersect_shape(q, 24):
		var col: Object = r.get("collider")
		if col == null or not (col is Node3D) or seen.has(col.get_instance_id()):
			continue
		seen[col.get_instance_id()] = true
		var n3: Node3D = col as Node3D
		var falloff: float = clampf(1.0 - n3.global_position.distance_to(at) / radius, 0.2, 1.0)
		_apply_hit(col, dmg * falloff, (n3.global_position - at).normalized(), n3.global_position)
	_flash.global_position = at + Vector3(0, 1.0, 0)
	_flash.omni_range = radius * 1.6
	_flash.light_energy = 7.0
	_flash.visible = true
	_flash_t = 0.26
	_spawn_scorch_mark(at)
	for i in range(8):
		_spawn_impact(at + Vector3(_rng.randf_range(-1, 1), _rng.randf_range(0, 1.5), _rng.randf_range(-1, 1)) * radius * 0.32, Vector3.UP, 1)


## Returns 0 = no damageable hit, 1 = body/vehicle hit, 2 = headshot / critical hit.
func _apply_hit(collider: Object, dmg: float, dir: Vector3, at: Vector3) -> int:
	if collider == null or not (collider is Node):
		return 0
	var n: Node = collider as Node
	var target: Node = n
	for i in range(5):
		if target == null:
			break
		if target == _player or (target.is_in_group("player") and not (target is VehicleBody3D)):
			return 0
		if target.has_method("take_damage"):
			var is_headshot: bool = _is_headshot_on(target, at)
			var final_dmg: float = dmg * (2.0 if is_headshot else 1.0)
			target.call("take_damage", final_dmg, _player if _player != null else self)
			_log_once("first_hit", "first hit on %s" % target.name)
			var heat: float = 45.0 if target.is_in_group("police") else 18.0
			_report_crime(target, heat)
			return 2 if is_headshot else 1
		for m in ["apply_damage", "damage", "hit"]:
			if target.has_method(m):
				target.call(m, dmg)
				_report_crime(target, 25.0 if target.is_in_group("police") else 12.0)
				return 1
		target = target.get_parent()
	if n is RigidBody3D:
		(n as RigidBody3D).apply_impulse(dir * dmg * 0.10, at - (n as RigidBody3D).global_position)
		_damage_vehicle_if_applicable(n as RigidBody3D, dmg, at)
		_report_crime(n, 25.0 if n.is_in_group("police") else 10.0)
		return 1
	var ped: Node = _pedestrian_of(n)
	if ped != null:
		var is_headshot: bool = _is_headshot_on(ped, at)
		var final_dmg: float = dmg * (2.0 if is_headshot else 1.0)
		_log_once("first_ped", "first hit on pedestrian %s" % ped.name)
		var hp: float = float(ped.get_meta("arsenal_hp", PED_HP)) - final_dmg
		ped.set_meta("arsenal_hp", hp)
		_report_crime(ped, 22.0)
		if hp <= 0.0 and bool(_cfg.get("hide_pedestrian_when_downed", true)) and ped is Node3D:
			(ped as Node3D).visible = false
			ped.process_mode = Node.PROCESS_MODE_DISABLED
			if ped is CollisionObject3D:
				(ped as CollisionObject3D).collision_layer = 0
		return 2 if is_headshot else 1
	return 0


func _is_headshot_on(target: Node, hit_pos: Vector3) -> bool:
	if not (target is Node3D):
		return false
	var is_human: bool = target.is_in_group("police_officer") or target.is_in_group("pedestrian") or target.is_in_group("pedestrians") or target.is_in_group("npc") or target.is_in_group("zombie") or target.is_in_group("hostile_npc")
	if not is_human:
		return false
	var rel_y: float = hit_pos.y - (target as Node3D).global_position.y
	return rel_y >= 1.35 and rel_y <= 2.25


func _pedestrian_of(n: Node) -> Node:
	var cur: Node = n
	for i in range(4):
		if cur == null:
			return null
		for g in ["pedestrian", "pedestrians", "npc", "civilian"]:
			if cur.is_in_group(g):
				return cur
		var sc: Script = cur.get_script() as Script
		if sc != null:
			var nm: String = (str(sc.get_global_name()) + " " + sc.resource_path.get_file()).to_lower()
			if nm.contains("pedestrian") or nm.contains("civilian") or nm.contains("npc"):
				return cur
		cur = cur.get_parent()
	return null


func _report_crime(_target: Node, heat_amount: float = 15.0) -> void:
	if not bool(_cfg.get("raise_wanted_on_hit", true)):
		return
	if _wanted == null or not is_instance_valid(_wanted):
		_wanted = get_tree().get_first_node_in_group("wanted_controller")
	if _wanted == null:
		return
	for m in ["add_heat", "add_wanted_heat", "report_crime", "raise_wanted"]:
		if _wanted.has_method(m):
			var argc: int = 1
			for info in _wanted.get_method_list():
				if str(info["name"]) == m:
					argc = (info["args"] as Array).size()
					break
			if argc == 0:
				_wanted.call(m)
			else:
				_wanted.call(m, heat_amount)
			return


# ======================================================================
# Effects (pooled, no allocations while firing)
# ======================================================================

func _spawn_tracer(from: Vector3, to: Vector3) -> void:
	if _tracers.is_empty():
		return
	var length: float = from.distance_to(to)
	if length < 0.3:
		return
	var m: MeshInstance3D = _tracers[_tracer_i]
	_tracer_t[_tracer_i] = TRACER_LIFE
	_tracer_i = (_tracer_i + 1) % _tracers.size()
	var mid: Vector3 = (from + to) * 0.5
	var up: Vector3 = Vector3.UP if absf((to - from).normalized().dot(Vector3.UP)) < 0.99 else Vector3.FORWARD
	m.global_transform = Transform3D(Basis.looking_at(to - from, up), mid)
	m.scale = Vector3(1.0, 1.0, length)
	m.visible = true


func _spawn_impact(at: Vector3, normal: Vector3 = Vector3.UP, surf_kind: int = 0) -> void:
	if _impacts.is_empty():
		return
	var mat: StandardMaterial3D = _impact_mat_dust
	if surf_kind == 1:
		mat = _impact_mat_spark
	elif surf_kind == 2:
		mat = _impact_mat_blood
	var count: int = 3 if surf_kind >= 1 else 2
	for k in range(count):
		var m: MeshInstance3D = _impacts[_impact_i]
		_impact_t[_impact_i] = IMPACT_LIFE * (1.0 if k == 0 else 0.65)
		_impact_i = (_impact_i + 1) % _impacts.size()
		var jitter: Vector3 = Vector3.ZERO if k == 0 else (normal * 0.14 + Vector3(_rng.randf_range(-0.16, 0.16), _rng.randf_range(0.02, 0.20), _rng.randf_range(-0.16, 0.16)))
		m.material_override = mat
		m.global_position = at + jitter
		m.scale = Vector3.ONE * (1.1 if k == 0 else 0.55)
		m.visible = true


func _build_bullet_hole_pool() -> void:
	var hole_tex: ImageTexture = _make_bullet_hole_texture(false)
	var scorch_tex: ImageTexture = _make_bullet_hole_texture(true)

	_hole_mat_concrete = StandardMaterial3D.new()
	_hole_mat_concrete.albedo_texture = hole_tex
	_hole_mat_concrete.albedo_color = Color(0.86, 0.84, 0.80, 0.96)
	_hole_mat_concrete.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_hole_mat_concrete.roughness = 0.92
	_hole_mat_concrete.cull_mode = BaseMaterial3D.CULL_DISABLED

	_hole_mat_metal = StandardMaterial3D.new()
	_hole_mat_metal.albedo_texture = hole_tex
	_hole_mat_metal.albedo_color = Color(0.95, 0.96, 1.0, 0.96)
	_hole_mat_metal.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_hole_mat_metal.metallic = 0.72
	_hole_mat_metal.roughness = 0.35
	_hole_mat_metal.cull_mode = BaseMaterial3D.CULL_DISABLED

	_hole_mat_scorch = StandardMaterial3D.new()
	_hole_mat_scorch.albedo_texture = scorch_tex
	_hole_mat_scorch.albedo_color = Color(0.18, 0.16, 0.14, 0.92)
	_hole_mat_scorch.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_hole_mat_scorch.roughness = 0.96
	_hole_mat_scorch.cull_mode = BaseMaterial3D.CULL_DISABLED

	var qm := QuadMesh.new()
	qm.size = Vector2(0.16, 0.16)
	for i in range(BULLET_HOLE_POOL):
		var mi := MeshInstance3D.new()
		mi.mesh = qm
		mi.material_override = _hole_mat_concrete
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		_fx_root.add_child(mi)
		_holes.append({"mi": mi, "t": 0.0, "col": null, "local_pos": Vector3.ZERO, "local_basis": Basis.IDENTITY, "scale": 1.0})


func _make_bullet_hole_texture(is_scorch: bool) -> ImageTexture:
	var sz: int = 64
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var half: float = float(sz) * 0.5
	for y in range(sz):
		for x in range(sz):
			var dx: float = (float(x) + 0.5 - half) / half
			var dy: float = (float(y) + 0.5 - half) / half
			var r: float = sqrt(dx * dx + dy * dy)
			var ang: float = atan2(dy, dx)
			var jag: float = 0.07 * sin(ang * 7.0 + 0.4) + 0.05 * cos(ang * 13.0 - 0.8)
			var rr: float = r + jag
			var col := Color(0.0, 0.0, 0.0, 0.0)
			if is_scorch:
				if rr < 0.95:
					var a: float = clampf(pow(1.0 - rr / 0.95, 1.5), 0.0, 0.92)
					col = Color(0.06, 0.05, 0.04, a)
			else:
				if rr < 0.34:
					col = Color(0.03, 0.03, 0.035, 0.98)
				elif rr < 0.54:
					var t: float = (rr - 0.34) / 0.20
					var rim: float = lerpf(0.14, 0.58, t)
					col = Color(rim, rim * 0.98, rim * 0.95, 0.90)
				elif rr < 0.88:
					var ray_crack: float = pow(absf(sin(ang * 5.0 + 0.2)), 14.0)
					var fade: float = clampf(1.0 - (rr - 0.54) / 0.34, 0.0, 1.0)
					var alpha: float = clampf(fade * (0.28 + 0.55 * ray_crack), 0.0, 0.82)
					col = Color(0.28, 0.27, 0.26, alpha)
			img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)


func _spawn_bullet_hole(at: Vector3, normal: Vector3, collider: Object, is_metal: bool) -> void:
	if _holes.is_empty():
		return
	var nrm: Vector3 = normal.normalized()
	if nrm.length_squared() < 0.5:
		nrm = Vector3.UP
	var entry: Dictionary = _holes[_hole_i]
	_hole_i = (_hole_i + 1) % _holes.size()
	var mi: MeshInstance3D = entry["mi"] as MeshInstance3D
	var up_ref: Vector3 = Vector3.UP if absf(nrm.dot(Vector3.UP)) < 0.96 else Vector3.FORWARD
	var b: Basis = Basis.looking_at(-nrm, up_ref)
	b = b.rotated(nrm, _rng.randf() * TAU)
	var sc: float = _rng.randf_range(0.75, 1.25)
	var pos: Vector3 = at + nrm * 0.014
	mi.material_override = _hole_mat_metal if is_metal else _hole_mat_concrete
	mi.global_transform = Transform3D(b.scaled(Vector3.ONE * sc), pos)
	mi.visible = true
	entry["t"] = BULLET_HOLE_LIFE
	entry["scale"] = sc
	if collider is RigidBody3D:
		var rb: RigidBody3D = collider as RigidBody3D
		entry["col"] = rb
		entry["local_pos"] = rb.global_transform.affine_inverse() * pos
		entry["local_basis"] = rb.global_transform.basis.inverse() * b
	else:
		entry["col"] = null


func _spawn_scorch_mark(at: Vector3) -> void:
	if _holes.is_empty():
		return
	var entry: Dictionary = _holes[_hole_i]
	_hole_i = (_hole_i + 1) % _holes.size()
	var mi: MeshInstance3D = entry["mi"] as MeshInstance3D
	var b: Basis = Basis.looking_at(Vector3.DOWN, Vector3.FORWARD).rotated(Vector3.UP, _rng.randf() * TAU)
	var sc: float = 11.0
	mi.material_override = _hole_mat_scorch
	mi.global_transform = Transform3D(b.scaled(Vector3.ONE * sc), Vector3(at.x, maxf(at.y, 0.05) + 0.025, at.z))
	mi.visible = true
	entry["t"] = BULLET_HOLE_LIFE * 1.4
	entry["col"] = null
	entry["scale"] = sc


func _build_vehicle_damage_pool() -> void:
	var smoke_mat := StandardMaterial3D.new()
	smoke_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smoke_mat.albedo_color = Color(0.14, 0.14, 0.16, 0.62)
	smoke_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var flame_mat := StandardMaterial3D.new()
	flame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flame_mat.albedo_color = Color(1.0, 0.45, 0.08, 0.88)
	flame_mat.emission_enabled = true
	flame_mat.emission = Color(1.0, 0.36, 0.05)
	flame_mat.emission_energy_multiplier = 4.2
	flame_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var sm_mesh := SphereMesh.new()
	sm_mesh.radius = 0.55
	sm_mesh.height = 1.10
	sm_mesh.radial_segments = 8
	sm_mesh.rings = 4
	sm_mesh.material = smoke_mat
	var fl_mesh := SphereMesh.new()
	fl_mesh.radius = 0.38
	fl_mesh.height = 0.85
	fl_mesh.radial_segments = 8
	fl_mesh.rings = 4
	fl_mesh.material = flame_mat
	for i in range(VEH_SMOKE_POOL):
		var root := Node3D.new()
		root.visible = false
		var sm := MeshInstance3D.new()
		sm.mesh = sm_mesh
		sm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(sm)
		var fl := MeshInstance3D.new()
		fl.mesh = fl_mesh
		fl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fl.visible = false
		root.add_child(fl)
		var lt := OmniLight3D.new()
		lt.light_color = Color(1.0, 0.42, 0.10)
		lt.omni_range = 7.5
		lt.light_energy = 2.6
		lt.shadow_enabled = false
		lt.visible = false
		root.add_child(lt)
		_fx_root.add_child(root)
		_veh_fx_pool.append({"root": root, "smoke": sm, "flame": fl, "light": lt, "target": null, "stage": 0, "t": 0.0})


func _damage_vehicle_if_applicable(rb: RigidBody3D, dmg: float, at: Vector3) -> void:
	var is_veh: bool = (rb is VehicleBody3D) or rb.is_in_group("vehicles") or rb.has_method("spawn_on")
	if not is_veh:
		return
	var hp: float = float(rb.get_meta("arsenal_veh_hp", VEH_MAX_HP))
	if hp <= 0.0:
		return
	hp -= dmg
	rb.set_meta("arsenal_veh_hp", hp)
	var ratio: float = hp / VEH_MAX_HP
	if hp <= 0.0:
		_assign_vehicle_fx(rb, 2)
		rb.apply_central_impulse(Vector3(_rng.randf_range(-1.0, 1.0), 1.8, _rng.randf_range(-1.0, 1.0)) * rb.mass * 2.2)
		_play("boom", 0.06)
		_spawn_scorch_mark(rb.global_position)
		_flash.global_position = rb.global_position + Vector3(0.0, 1.4, 0.0)
		_flash.omni_range = 12.0
		_flash.light_energy = 8.0
		_flash.visible = true
		_flash_t = 0.30
		for i in range(6):
			_spawn_impact(at + Vector3(_rng.randf_range(-1.2, 1.2), _rng.randf_range(0.1, 1.4), _rng.randf_range(-1.2, 1.2)), Vector3.UP, 1)
		_notify("Vehicle destroyed!")
	elif ratio <= 0.30:
		_assign_vehicle_fx(rb, 2)
	elif ratio <= 0.65:
		_assign_vehicle_fx(rb, 1)


func _assign_vehicle_fx(rb: RigidBody3D, stage: int) -> void:
	var slot: Dictionary = {}
	for s in _veh_fx_pool:
		if s["target"] == rb:
			slot = s
			break
	if slot.is_empty():
		for s in _veh_fx_pool:
			if s["target"] == null or not is_instance_valid(s["target"]):
				slot = s
				break
	if slot.is_empty() and not _veh_fx_pool.is_empty():
		slot = _veh_fx_pool[0]
	if slot.is_empty():
		return
	slot["target"] = rb
	slot["stage"] = stage
	slot["t"] = 22.0
	(slot["root"] as Node3D).visible = true
	(slot["flame"] as Node3D).visible = stage >= 2
	(slot["light"] as Node3D).visible = stage >= 2


func _classify_aim_target(collider: Object) -> int:
	if collider == null or not (collider is Node):
		return 0
	var cur: Node = collider as Node
	for i in range(4):
		if cur == null:
			break
		if cur == _player:
			return 0
		if cur.is_in_group("zombie") or cur.is_in_group("hostile_npc") or cur.is_in_group("police_officer") or cur.is_in_group("pedestrian") or cur.is_in_group("pedestrians") or cur.is_in_group("npc"):
			return 1
		if cur is VehicleBody3D or cur.is_in_group("vehicles") or cur.has_method("spawn_on"):
			return 2
		cur = cur.get_parent()
	return 0


## Returns 0 = concrete/world, 1 = metal/vehicle/prop, 2 = living humanoid/zombie
func _surface_kind_of(collider: Object) -> int:
	var tk: int = _classify_aim_target(collider)
	if tk == 1:
		return 2
	if tk == 2:
		return 1
	if collider is RigidBody3D:
		return 1
	return 0


func _muzzle_flash(at: Vector3) -> void:
	if _flash_t > 0.1:
		return
	_flash.global_position = at
	_flash.omni_range = 5.0
	_flash.light_energy = 3.2
	_flash.visible = true
	_flash_t = 0.055
	_flash_mesh.global_position = at
	_flash_mesh.scale = Vector3.ONE * _rng.randf_range(0.85, 1.35)
	_flash_mesh.visible = true


func _tick_fx(delta: float) -> void:
	for i in range(_tracers.size()):
		if _tracer_t[i] > 0.0:
			_tracer_t[i] -= delta
			if _tracer_t[i] <= 0.0:
				_tracers[i].visible = false
	for i in range(_impacts.size()):
		if _impact_t[i] > 0.0:
			_impact_t[i] -= delta
			var frac: float = clampf(_impact_t[i] / IMPACT_LIFE, 0.0, 1.0)
			_impacts[i].scale = Vector3.ONE * maxf(0.15, frac)
			if _impact_t[i] <= 0.0:
				_impacts[i].visible = false
	if _flash_t > 0.0:
		_flash_t -= delta
		if _flash_t <= 0.0:
			_flash.visible = false
			_flash_mesh.visible = false
	for h in _holes:
		var t: float = float(h["t"])
		if t <= 0.0:
			continue
		t -= delta
		h["t"] = t
		var mi: MeshInstance3D = h["mi"] as MeshInstance3D
		if t <= 0.0:
			mi.visible = false
			h["col"] = null
			continue
		var col: Variant = h["col"]
		if col != null:
			if is_instance_valid(col) and col is Node3D:
				var n3: Node3D = col as Node3D
				var sc: float = float(h["scale"])
				var wp: Vector3 = n3.global_transform * (h["local_pos"] as Vector3)
				var wb: Basis = (n3.global_transform.basis * (h["local_basis"] as Basis)).scaled(Vector3.ONE * sc)
				mi.global_transform = Transform3D(wb, wp)
			else:
				mi.visible = false
				h["t"] = 0.0
				h["col"] = null
	var now_s: float = float(Time.get_ticks_msec()) * 0.001
	for s in _veh_fx_pool:
		var tgt: Variant = s["target"]
		if tgt == null:
			continue
		var st: float = float(s["t"]) - delta
		s["t"] = st
		if st <= 0.0 or not is_instance_valid(tgt) or not (tgt is Node3D):
			(s["root"] as Node3D).visible = false
			s["target"] = null
			continue
		var car: Node3D = tgt as Node3D
		var hood: Vector3 = car.global_position + (-car.global_transform.basis.z * 1.45) + Vector3(0.0, 0.95, 0.0)
		var root: Node3D = s["root"] as Node3D
		root.global_position = hood
		var sm: MeshInstance3D = s["smoke"] as MeshInstance3D
		var bob: float = fmod(now_s * 1.8, 1.0)
		sm.position = Vector3(sin(now_s * 3.0) * 0.15, 0.3 + bob * 1.4, cos(now_s * 2.5) * 0.15)
		sm.scale = Vector3.ONE * (0.65 + bob * 0.85)
		if int(s["stage"]) >= 2:
			var fl: MeshInstance3D = s["flame"] as MeshInstance3D
			var flk: float = 0.85 + 0.25 * sin(now_s * 22.0)
			fl.position = Vector3(0.0, 0.22 + 0.1 * sin(now_s * 17.0), 0.0)
			fl.scale = Vector3(flk, 1.0 + 0.35 * sin(now_s * 19.0), flk)
			(s["light"] as OmniLight3D).light_energy = 2.0 + 1.4 * absf(sin(now_s * 18.0))


# ======================================================================
# Aim, HUD, helpers
# ======================================================================

func _set_aim(on: bool) -> void:
	_aiming = on


func _refresh_hud() -> void:
	if _ammo_label == null:
		return
	if _current == "":
		if _weapon_label != null:
			_weapon_label.text = "UNARMED"
		_ammo_label.text = "Bay Armory [O]"
		return
	if _holstered:
		if _weapon_label != null:
			_weapon_label.text = "HOLSTERED"
		_ammo_label.text = "Press X or 1-9"
		return
	var a: Dictionary = _ammo.get(_current, {})
	if _weapon_label != null:
		_weapon_label.text = _weapon_name().to_upper()
	if _reload_left > 0.0:
		_ammo_label.text = "RELOADING..."
	else:
		_ammo_label.text = "%d  /  %d" % [int(a.get("mag", 0)), int(a.get("reserve", 0))]


func _weapon_name() -> String:
	return str(_weapons[_current]["name"]) if _weapons.has(_current) else ""


func _notify(msg: String) -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null and bus.has_method("notify"):
		bus.call("notify", msg, 2.5)
	else:
		print("Arsenal: " + msg)


func _on_entered_vehicle(_vehicle: Node) -> void:
	_in_vehicle = true
	_set_aim(false)
	_reload_left = 0.0


func _on_exited_vehicle(_vehicle: Node) -> void:
	_in_vehicle = false
	if _player == null or not is_instance_valid(_player):
		_find_player()


func _on_pause_toggled(is_paused: bool) -> void:
	_paused = is_paused
	if is_paused:
		_set_aim(false)


func _read_json(path: String) -> Dictionary:
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_warning("Arsenal: missing " + path)
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	return parsed if parsed is Dictionary else {}


## Each action takes one name or a list: a key name ("T"), MOUSE_LEFT / MOUSE_RIGHT / MOUSE_WHEEL_UP /
## MOUSE_WHEEL_DOWN, or an Xbox-layout pad input: JOY_RT, JOY_LT, JOY_RB, JOY_LB, JOY_A, JOY_B, JOY_X,
## JOY_Y, JOY_DPAD_UP, JOY_DPAD_DOWN, JOY_DPAD_LEFT, JOY_DPAD_RIGHT.
func _register_inputs(actions: Dictionary) -> void:
	var mouse: Dictionary = {
		"MOUSE_LEFT": MOUSE_BUTTON_LEFT, "MOUSE_RIGHT": MOUSE_BUTTON_RIGHT,
		"MOUSE_WHEEL_UP": MOUSE_BUTTON_WHEEL_UP, "MOUSE_WHEEL_DOWN": MOUSE_BUTTON_WHEEL_DOWN}
	var joy_buttons: Dictionary = {
		"JOY_A": JOY_BUTTON_A, "JOY_B": JOY_BUTTON_B, "JOY_X": JOY_BUTTON_X, "JOY_Y": JOY_BUTTON_Y,
		"JOY_LB": JOY_BUTTON_LEFT_SHOULDER, "JOY_RB": JOY_BUTTON_RIGHT_SHOULDER,
		"JOY_DPAD_UP": JOY_BUTTON_DPAD_UP, "JOY_DPAD_DOWN": JOY_BUTTON_DPAD_DOWN,
		"JOY_DPAD_LEFT": JOY_BUTTON_DPAD_LEFT, "JOY_DPAD_RIGHT": JOY_BUTTON_DPAD_RIGHT}
	var joy_axes: Dictionary = {"JOY_RT": JOY_AXIS_TRIGGER_RIGHT, "JOY_LT": JOY_AXIS_TRIGGER_LEFT}
	for action_key in actions:
		var action_name: String = str(action_key)
		if InputMap.has_action(action_name):
			continue
		InputMap.add_action(action_name, 0.4)
		var specs: Array = actions[action_key] if actions[action_key] is Array else [actions[action_key]]
		for spec_v in specs:
			var spec: String = str(spec_v)
			if mouse.has(spec):
				var mb := InputEventMouseButton.new()
				mb.button_index = mouse[spec]
				InputMap.action_add_event(action_name, mb)
			elif joy_buttons.has(spec):
				var jb := InputEventJoypadButton.new()
				jb.device = -1
				jb.button_index = joy_buttons[spec]
				InputMap.action_add_event(action_name, jb)
			elif joy_axes.has(spec):
				var jm := InputEventJoypadMotion.new()
				jm.device = -1
				jm.axis = joy_axes[spec]
				jm.axis_value = 1.0
				InputMap.action_add_event(action_name, jm)
			else:
				var kc: Key = OS.find_keycode_from_string(spec)
				if kc != KEY_NONE:
					var ev := InputEventKey.new()
					ev.keycode = kc
					InputMap.action_add_event(action_name, ev)
