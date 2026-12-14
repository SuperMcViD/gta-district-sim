## Iron Bay First-Person View v1.0.0 (toggle with Q).
## Plug-in ActivityModule: zero frozen core edits, --disable-module=first_person safe.
## Cooperates cleanly with IronBayCameraRig (via set_external_camera_override),
## HeroLook (via Player meta fps_hide_hero), Arsenal v1.4 (fps_mode flag + weapon state),
## StreetMissions (COD-style FPS Zombies), and BaySports (FP Hoops & Gridiron).
extends "res://scripts/core/activity_module.gd"

const VERSION: String = "1.0.0"
const MANIFEST_PATH: String = "res://modules/first_person/module.json"
const TOGGLE_ACTION: String = "fps_toggle"

var _cfg: Dictionary = {}
var _root: Node = null
var _player: CharacterBody3D = null
var _rig: Node = null
var _arsenal: Node = null

var _fps_wanted: bool = false
var _fps_active: bool = false
var _in_vehicle: bool = false
var _paused: bool = false
var _viewmodel_suppressed: bool = false
var _bound: bool = false

var _fp_cam: Camera3D = null
var _vm_root: Node3D = null
var _vm_gun: Node3D = null
var _vm_barrel: MeshInstance3D = null
var _vm_slide: MeshInstance3D = null
var _vm_stock: MeshInstance3D = null
var _vm_last_weapon: String = ""

var _yaw: float = 0.0
var _pitch: float = 0.0
var _bob_t: float = 0.0
var _sway := Vector2.ZERO
var _recoil_kick: float = 0.0
var _hud: CanvasLayer = null
var _badge: Label = null


func _init() -> void:
	module_id = "first_person"
	display_name = "First Person View"
	version = VERSION


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	var manifest: Dictionary = _read_json(MANIFEST_PATH)
	_cfg = manifest.get("settings", {})
	if not InputMap.has_action(TOGGLE_ACTION):
		InputMap.add_action(TOGGLE_ACTION)
		var ev := InputEventKey.new()
		ev.keycode = KEY_Q
		InputMap.action_add_event(TOGGLE_ACTION, ev)
	_build_hud()
	print("FirstPerson v%s: module loaded (toggle Q)" % VERSION)


func register_world_nodes(root: Node) -> void:
	_root = root
	_bound = false
	call_deferred("_bind")


func _bind() -> void:
	if not is_inside_tree():
		return
	_bound = true
	_find_refs()
	_ensure_fp_camera()
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null:
		_connect(bus, "player_entered_vehicle", _on_entered_vehicle)
		_connect(bus, "player_exited_vehicle", _on_exited_vehicle)
		_connect(bus, "pause_toggled", _on_pause_toggled)
	if _fps_wanted and not _in_vehicle:
		_apply_fps(true)


func _connect(src: Node, sig: String, cb: Callable) -> void:
	if src.has_signal(sig) and not src.is_connected(sig, cb):
		src.connect(sig, cb)


func _find_refs() -> void:
	var tree: SceneTree = get_tree()
	_player = null
	for n in tree.get_nodes_in_group("player"):
		if n is CharacterBody3D:
			_player = n as CharacterBody3D
			break
	if _player == null and is_instance_valid(_root):
		_player = _root.find_child("Player", true, false) as CharacterBody3D
	_rig = tree.get_first_node_in_group(&"camera_rig")
	var reg: Node = get_node_or_null("/root/ModuleRegistry")
	if reg != null and reg.has_method("get_module"):
		_arsenal = reg.call("get_module", "arsenal") as Node


func _ensure_fp_camera() -> void:
	if not is_instance_valid(_player):
		return
	var existing: Camera3D = _player.get_node_or_null("IronBayFirstPersonCam") as Camera3D
	if existing != null:
		_fp_cam = existing
		_vm_root = _fp_cam.get_node_or_null("ViewModelRoot") as Node3D
		return
	_fp_cam = Camera3D.new()
	_fp_cam.name = "IronBayFirstPersonCam"
	_fp_cam.near = 0.04
	_fp_cam.far = 1700.0
	_fp_cam.fov = float(_cfg.get("base_fov", 78.0))
	_fp_cam.position = Vector3(0.0, float(_cfg.get("eye_height", 1.64)), 0.0)
	_fp_cam.current = false
	_player.add_child(_fp_cam)
	_build_viewmodel(_fp_cam)


func _build_viewmodel(cam: Camera3D) -> void:
	_vm_root = Node3D.new()
	_vm_root.name = "ViewModelRoot"
	_vm_root.position = Vector3(0.22, -0.22, -0.44)
	_vm_root.visible = false
	cam.add_child(_vm_root)

	_vm_gun = Node3D.new()
	_vm_gun.name = "GunPivot"
	_vm_root.add_child(_vm_gun)

	var gunmetal := _mat(Color(0.10, 0.11, 0.13), 0.34, 0.80)
	var steel := _mat(Color(0.32, 0.35, 0.40), 0.24, 0.88)
	var grip_mat := _mat(Color(0.14, 0.12, 0.10), 0.78, 0.05)
	var sleeve := _mat(Color(0.11, 0.13, 0.17), 0.48, 0.08)
	var skin := _mat(Color(0.76, 0.56, 0.44), 0.58, 0.0)
	var sight_glow := _mat(Color(0.20, 1.0, 0.55), 0.2, 0.0)
	sight_glow.emission_enabled = true
	sight_glow.emission = Color(0.18, 1.0, 0.52)
	sight_glow.emission_energy_multiplier = 2.4

	# Right forearm + hand gripping weapon
	_add_box(_vm_gun, "Sleeve", Vector3(0.095, 0.095, 0.34), Vector3(0.04, -0.14, 0.24), sleeve, Vector3(0.18, -0.10, 0.0))
	_add_box(_vm_gun, "Hand", Vector3(0.072, 0.078, 0.10), Vector3(0.01, -0.065, 0.06), skin)

	# Weapon body (dynamically resized per weapon class)
	_vm_slide = _add_box(_vm_gun, "Slide", Vector3(0.050, 0.062, 0.32), Vector3(0.0, 0.015, -0.06), gunmetal)
	_vm_barrel = _add_box(_vm_gun, "Barrel", Vector3(0.026, 0.026, 0.22), Vector3(0.0, 0.022, -0.25), steel)
	_vm_stock = _add_box(_vm_gun, "Stock", Vector3(0.044, 0.085, 0.22), Vector3(0.0, -0.01, 0.16), grip_mat)
	_add_box(_vm_gun, "Grip", Vector3(0.040, 0.11, 0.055), Vector3(0.0, -0.055, 0.04), grip_mat, Vector3(0.24, 0.0, 0.0))
	_add_box(_vm_gun, "FrontSight", Vector3(0.010, 0.016, 0.014), Vector3(0.0, 0.052, -0.20), sight_glow)
	_add_box(_vm_gun, "RearSightL", Vector3(0.008, 0.014, 0.014), Vector3(-0.014, 0.050, 0.07), steel)
	_add_box(_vm_gun, "RearSightR", Vector3(0.008, 0.014, 0.014), Vector3(0.014, 0.050, 0.07), steel)


func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.name = "FirstPersonHUD"
	_hud.layer = 7
	add_child(_hud)
	_badge = Label.new()
	_badge.text = "FIRST-PERSON [Q]  |  RMB: Mouse Look"
	_badge.anchor_left = 0.5
	_badge.anchor_right = 0.5
	_badge.anchor_top = 0.0
	_badge.anchor_bottom = 0.0
	_badge.offset_left = -160.0
	_badge.offset_right = 160.0
	_badge.offset_top = 48.0
	_badge.offset_bottom = 70.0
	_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_badge.add_theme_font_size_override("font_size", 12)
	_badge.add_theme_color_override("font_color", Color(0.70, 0.94, 1.0, 0.88))
	_badge.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.85))
	_badge.add_theme_constant_override("outline_size", 3)
	_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_badge.visible = false
	_hud.add_child(_badge)


# ======================================================================
# Public API (used by street_missions & bay_sports)
# ======================================================================

func set_fps_enabled(on: bool, silent: bool = false) -> void:
	_fps_wanted = on
	if _in_vehicle:
		return
	_apply_fps(on)
	if not silent:
		_notify("First-Person View: %s [Q]" % ("ON" if on else "OFF"))


func is_fps_enabled() -> bool:
	return _fps_active


func set_viewmodel_hidden(hidden: bool) -> void:
	_viewmodel_suppressed = hidden
	if is_instance_valid(_vm_root) and hidden:
		_vm_root.visible = false


func get_fps_camera() -> Camera3D:
	return _fp_cam


# ======================================================================
# Input & per-frame sync
# ======================================================================

func _unhandled_input(event: InputEvent) -> void:
	if not _bound or _paused:
		return
	if event.is_action_pressed(TOGGLE_ACTION):
		if _in_vehicle:
			_notify("Exit vehicle to switch First-Person View")
		else:
			set_fps_enabled(not _fps_active)
		get_viewport().set_input_as_handled()
		return
	if _fps_active and event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
			_yaw -= mm.relative.x * 0.0028
			_pitch = clampf(_pitch - mm.relative.y * 0.0028, deg_to_rad(-80.0), deg_to_rad(78.0))
			_sway.x = clampf(_sway.x - mm.relative.x * 0.0005, -0.045, 0.045)
			_sway.y = clampf(_sway.y + mm.relative.y * 0.0005, -0.035, 0.035)


func _process(delta: float) -> void:
	if not _bound:
		return
	if not is_instance_valid(_player):
		_find_refs()
		_ensure_fp_camera()
		return
	if not _fps_active or _in_vehicle:
		return
	if not is_instance_valid(_fp_cam):
		_ensure_fp_camera()
		return
	if not _fp_cam.current:
		_fp_cam.current = true
	# Keep rig.yaw synced so test_run_kit / player_controller WASD follows our exact FPS facing
	if is_instance_valid(_rig):
		var ynode: Variant = _rig.get("yaw")
		if is_instance_valid(ynode) and ynode is Node3D:
			(ynode as Node3D).rotation.y = _yaw
	_player.set("_yaw", _yaw)

	var recoil_deg: float = 0.0
	var aiming: bool = false
	var holstered: bool = false
	var reloading: bool = false
	var wid: String = ""
	if is_instance_valid(_arsenal):
		if _arsenal.has_method("get_recoil_kick"):
			recoil_deg = float(_arsenal.call("get_recoil_kick"))
		if _arsenal.has_method("is_aiming"):
			aiming = bool(_arsenal.call("is_aiming"))
		if _arsenal.has_method("is_holstered"):
			holstered = bool(_arsenal.call("is_holstered"))
		if _arsenal.has_method("is_reloading"):
			reloading = bool(_arsenal.call("is_reloading"))
		if _arsenal.has_method("get_current_weapon_id"):
			wid = str(_arsenal.call("get_current_weapon_id"))

	var spd: float = Vector2(_player.velocity.x, _player.velocity.z).length()
	var head_bob: float = 0.0
	if spd > 0.6 and _player.is_on_floor():
		_bob_t += delta * (9.5 if spd > 6.5 else 6.8)
		head_bob = sin(_bob_t) * (0.042 if spd > 6.5 else 0.024)
	else:
		_bob_t = 0.0
	_fp_cam.position = Vector3(0.0, float(_cfg.get("eye_height", 1.64)) + head_bob, 0.0)
	_fp_cam.rotation = Vector3(clampf(_pitch + deg_to_rad(recoil_deg * 0.6), deg_to_rad(-82.0), deg_to_rad(80.0)), _yaw, 0.0)

	var want_fov: float = float(_cfg.get("ads_fov", 58.0)) if aiming else float(_cfg.get("base_fov", 78.0))
	_fp_cam.fov = lerpf(_fp_cam.fov, want_fov, clampf(delta * 14.0, 0.0, 1.0))

	# Viewmodel animation
	if is_instance_valid(_vm_root):
		var show_vm: bool = not _viewmodel_suppressed and not holstered and not wid.is_empty()
		_vm_root.visible = show_vm
		if show_vm:
			if wid != _vm_last_weapon:
				_apply_weapon_silhouette(wid)
			_sway = _sway.lerp(Vector2.ZERO, clampf(delta * 10.0, 0.0, 1.0))
			_recoil_kick = lerpf(_recoil_kick, recoil_deg * 0.015, clampf(delta * 18.0, 0.0, 1.0))
			var base_pos: Vector3 = Vector3(0.0, -0.095, -0.34) if aiming else Vector3(0.22, -0.21, -0.42)
			var bob_x: float = cos(_bob_t * 0.5) * 0.012 * clampf(spd / 6.0, 0.0, 1.0)
			var bob_y: float = absf(sin(_bob_t * 0.5)) * 0.014 * clampf(spd / 6.0, 0.0, 1.0)
			var rel_drop: float = -0.18 if reloading else 0.0
			var target_pos: Vector3 = base_pos + Vector3(_sway.x + bob_x, _sway.y - bob_y + rel_drop, _recoil_kick)
			_vm_root.position = _vm_root.position.lerp(target_pos, clampf(delta * 16.0, 0.0, 1.0))
			if is_instance_valid(_vm_gun):
				var pitch_kick: float = clampf(_recoil_kick * 2.2, 0.0, 0.25) + (-0.45 if reloading else 0.0)
				_vm_gun.rotation.x = lerpf(_vm_gun.rotation.x, pitch_kick, clampf(delta * 16.0, 0.0, 1.0))


func _apply_weapon_silhouette(wid: String) -> void:
	_vm_last_weapon = wid
	if not is_instance_valid(_vm_slide):
		return
	var is_long: bool = wid in ["rifle", "battle_rifle", "shotgun", "lmg", "sniper", "rpg"]
	var is_smg: bool = wid in ["smg", "pdw"]
	if is_long:
		_vm_slide.scale = Vector3(1.05, 1.10, 1.55)
		_vm_barrel.scale = Vector3(1.15, 1.15, 1.85)
		_vm_barrel.position.z = -0.40
		_vm_stock.visible = true
	elif is_smg:
		_vm_slide.scale = Vector3(1.0, 1.05, 1.15)
		_vm_barrel.scale = Vector3(1.0, 1.0, 1.15)
		_vm_barrel.position.z = -0.28
		_vm_stock.visible = true
	else:
		_vm_slide.scale = Vector3(0.92, 0.92, 0.85)
		_vm_barrel.scale = Vector3(0.85, 0.85, 0.72)
		_vm_barrel.position.z = -0.20
		_vm_stock.visible = false


func _apply_fps(on: bool) -> void:
	if not is_instance_valid(_player):
		_find_refs()
		_ensure_fp_camera()
	if not is_instance_valid(_player) or not is_instance_valid(_fp_cam):
		return
	_fps_active = on
	if is_instance_valid(_rig) and _rig.has_method("set_external_camera_override"):
		if on:
			var yn: Variant = _rig.get("yaw")
			var pn: Variant = _rig.get("pitch")
			if is_instance_valid(yn) and yn is Node3D:
				_yaw = (yn as Node3D).rotation.y
			if is_instance_valid(pn) and pn is Node3D:
				_pitch = clampf((pn as Node3D).rotation.x, deg_to_rad(-65.0), deg_to_rad(65.0))
		_rig.call("set_external_camera_override", on)
	_fp_cam.current = on
	if not on and is_instance_valid(_rig):
		var rcam: Variant = _rig.get("cam")
		if is_instance_valid(rcam) and rcam is Camera3D:
			(rcam as Camera3D).current = true
	_player.set_meta("fps_hide_hero", on)
	var hero: Node3D = _player.get_node_or_null("IronBayHeroVisual") as Node3D
	if hero != null:
		hero.visible = not on and not _in_vehicle
	if is_instance_valid(_arsenal) and "fps_mode" in _arsenal:
		_arsenal.set("fps_mode", on)
	if is_instance_valid(_vm_root) and not on:
		_vm_root.visible = false
	if is_instance_valid(_badge):
		_badge.visible = on
	if on and bool(_cfg.get("auto_capture_mouse", true)) and DisplayServer.get_name() != "headless":
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func _on_entered_vehicle(_vehicle: Node) -> void:
	_in_vehicle = true
	if _fps_active:
		_apply_fps(false)


func _on_exited_vehicle(_vehicle: Node) -> void:
	_in_vehicle = false
	if _fps_wanted:
		call_deferred("_apply_fps", true)


func _on_pause_toggled(is_paused: bool) -> void:
	_paused = is_paused


func _mat(col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	return m


func _add_box(parent: Node3D, nm: String, sz: Vector3, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = nm
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _notify(msg: String) -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null and bus.has_method("notify"):
		bus.call("notify", msg, 2.6)


func _read_json(path: String) -> Dictionary:
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	return parsed as Dictionary if parsed is Dictionary else {}
