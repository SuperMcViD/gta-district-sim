## Iron Bay Parachute Canopy & Skyline BASE-Jump Trial v1.0.0 (ported from OpenCity basejump.js).
## Press Space mid-air while falling from any skyscraper rooftop, flying car, or the 72m Launch Deck
## to open a steerable 3D Ram-Air Parachute Canopy. Fly through the 5 cyan sky rings for $200 each
## + $2,000 perfect-line bonus!
extends "res://scripts/core/activity_module.gd"

const ConfigScript = preload("res://modules/bay_parachute/parachute_config.gd")
const VERSION: String = "1.0.0"

const LAUNCH_PAD_POS := Vector3(106.0, 72.0, 26.0)
const START_RING_POS := Vector3(95.0, 71.0, 26.0)
const SKY_RINGS: Array = [
	Vector3(76.0, 58.0, 26.0),
	Vector3(52.0, 45.0, 18.0),
	Vector3(24.0, 32.0, 8.0),
	Vector3(-8.0, 20.0, 0.0),
	Vector3(-42.0, 8.0, -4.0),
]

@export var config: Resource = null

var _root: Node = null
var _holder: Node3D = null
var _player: CharacterBody3D = null
var _bound: bool = false
var _paused: bool = false

# Parachute state
var _chute_open: bool = false
var _canopy_node: Node3D = null
var _chute_yaw: float = 0.0

# BASE-Jump trial state
var _trial_active: bool = false
var _ring_idx: int = 0
var _rings_hit: int = 0
var _start_ring_mesh: MeshInstance3D = null
var _sky_ring_meshes: Array[MeshInstance3D] = []

# HUD
var _hud: CanvasLayer = null
var _hint_panel: PanelContainer = null
var _hint_lbl: Label = null


func _init() -> void:
	module_id = "bay_parachute"
	display_name = "Parachute & BASE Jump"
	version = VERSION


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	if config == null:
		config = ConfigScript.new()
	_build_hud()
	print("BayParachute v%s: module loaded (Space mid-air deploys canopy; BASE-Jump Deck at 72m)" % VERSION)


func register_world_nodes(root: Node) -> void:
	_root = root
	_bound = false
	_chute_open = false
	_trial_active = false
	call_deferred("_bind")


func _bind() -> void:
	if not is_inside_tree() or not is_instance_valid(_root):
		return
	_bound = true
	for n in get_tree().get_nodes_in_group("player"):
		if n is CharacterBody3D:
			_player = n as CharacterBody3D
			break
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null and bus.has_signal("pause_toggled") and not bus.is_connected("pause_toggled", _on_pause):
		bus.connect("pause_toggled", _on_pause)
	_build_world_course()


func _on_pause(p: bool) -> void:
	_paused = p


func _build_world_course() -> void:
	if is_instance_valid(_holder):
		_holder.queue_free()
	_sky_ring_meshes.clear()
	_holder = Node3D.new()
	_holder.name = "IronBayBaseJumpWorld"
	_root.add_child(_holder)

	# Elevated Skydeck Launch Platform at 72m (solid deck + safety rails + glowing neon pad)
	var pad := Node3D.new()
	pad.name = "SkylineLaunchPad"
	pad.position = LAUNCH_PAD_POS
	_holder.add_child(pad)

	var sb := StaticBody3D.new()
	sb.collision_layer = 1
	sb.collision_mask = 0
	pad.add_child(sb)

	var steel := _mat(Color(0.18, 0.21, 0.26), 0.40, 0.72)
	var neon_g := _emissive(Color(0.24, 1.0, 0.56), 3.2)
	var neon_c := _emissive(Color(0.22, 0.88, 1.0), 3.4)
	_add_solid_box(pad, sb, "DeckFloor", Vector3(11.0, 0.5, 11.0), Vector3(0.0, -0.25, 0.0), steel)
	# Support mast down to street level so it looks anchored in the skyline
	_add_box(pad, "Mast", Vector3(1.6, 72.0, 1.6), Vector3(4.2, -36.0, 0.0), steel)
	# Safety rails on 3 sides (open on west -X launch edge!)
	_add_solid_box(pad, sb, "RailN", Vector3(11.0, 1.1, 0.2), Vector3(0.0, 0.55, -5.4), steel)
	_add_solid_box(pad, sb, "RailS", Vector3(11.0, 1.1, 0.2), Vector3(0.0, 0.55, 5.4), steel)
	_add_solid_box(pad, sb, "RailE", Vector3(0.2, 1.1, 11.0), Vector3(5.4, 0.55, 0.0), steel)
	_add_box(pad, "LaunchStrip", Vector3(1.2, 0.08, 7.0), Vector3(-4.6, 0.04, 0.0), neon_g)

	var lbl := Label3D.new()
	lbl.text = "SKYLINE BASE-JUMP DECK (72m)\nLEAP WEST -> PRESS [SPACE] FOR PARACHUTE!"
	lbl.font_size = 38
	lbl.outline_size = 10
	lbl.modulate = Color(0.32, 1.0, 0.64)
	lbl.position = Vector3(0.0, 3.2, 0.0)
	lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	pad.add_child(lbl)

	# Green start ring just off the western edge of the launch deck
	_start_ring_mesh = _make_sky_ring("BaseJumpStartRing", START_RING_POS, 4.4, neon_g)
	_holder.add_child(_start_ring_mesh)

	# 5 descending cyan rings (hidden until trial begins)
	for i in range(SKY_RINGS.size()):
		var rm := _make_sky_ring("BaseJumpRing_%d" % i, SKY_RINGS[i] as Vector3, 4.8, neon_c)
		rm.visible = false
		_holder.add_child(rm)
		_sky_ring_meshes.append(rm)

	# Procedural 3D Ram-Air Parachute Canopy (hidden until deployed)
	_canopy_node = Node3D.new()
	_canopy_node.name = "ParachuteCanopy"
	_canopy_node.visible = false
	var wing_mat := _mat(Color(0.96, 0.24, 0.56), 0.35, 0.08)
	var stripe_mat := _emissive(Color(0.22, 0.94, 1.0), 1.8)
	var cord_mat := _mat(Color(0.86, 0.88, 0.92), 0.6, 0.1)
	_add_box(_canopy_node, "WingCenter", Vector3(4.6, 0.22, 1.9), Vector3(0.0, 3.4, 0.0), wing_mat)
	_add_box(_canopy_node, "WingStripe", Vector3(4.7, 0.25, 0.42), Vector3(0.0, 3.42, 0.0), stripe_mat)
	_add_box(_canopy_node, "WingL", Vector3(1.5, 0.20, 1.7), Vector3(-2.85, 3.05, 0.0), wing_mat, Vector3(0.0, 0.0, 0.42))
	_add_box(_canopy_node, "WingR", Vector3(1.5, 0.20, 1.7), Vector3(2.85, 3.05, 0.0), wing_mat, Vector3(0.0, 0.0, -0.42))
	for cx in [-1.8, 1.8]:
		for cz in [-0.65, 0.65]:
			_add_box(_canopy_node, "Cord", Vector3(0.03, 2.5, 0.03), Vector3(float(cx) * 0.55, 2.2, float(cz) * 0.55), cord_mat)
	_holder.add_child(_canopy_node)


func _unhandled_input(event: InputEvent) -> void:
	if not _bound or _paused or not is_instance_valid(_player):
		return
	if ("in_vehicle" in _player) and bool(_player.get("in_vehicle")):
		return
	if event.is_action_pressed("jump"):
		if _chute_open:
			_stow_chute()
			get_viewport().set_input_as_handled()
		elif _can_deploy_chute():
			_deploy_chute()
			get_viewport().set_input_as_handled()


func _can_deploy_chute() -> bool:
	if not is_instance_valid(_player):
		return false
	if _player.is_on_floor():
		return false
	var min_h: float = float(config.get("min_deploy_height_m"))
	return _player.global_position.y >= min_h and _player.velocity.y < -1.8


func _deploy_chute() -> void:
	_chute_open = true
	var cam: Camera3D = get_viewport().get_camera_3d()
	_chute_yaw = cam.global_rotation.y if cam != null else _player.rotation.y
	if is_instance_valid(_canopy_node):
		_canopy_node.visible = true
	var eb: Node = get_node_or_null("/root/EventBus")
	if eb != null and eb.has_method("notify"):
		eb.call("notify", "PARACHUTE DEPLOYED! Steer with W/A/S/D | Space to cut away", 2.8)


func _stow_chute() -> void:
	_chute_open = false
	if is_instance_valid(_canopy_node):
		_canopy_node.visible = false


func _physics_process(delta: float) -> void:
	if not _bound or _paused or not is_instance_valid(_player):
		return
	var in_veh: bool = ("in_vehicle" in _player) and bool(_player.get("in_vehicle"))
	if in_veh:
		if _chute_open:
			_stow_chute()
		_set_hint("")
		return

	# Parachute glide physics
	if _chute_open:
		if _player.is_on_floor() or _player.global_position.y <= 0.55:
			_stow_chute()
			if _trial_active:
				_finish_trial()
		else:
			var turn: float = 0.0
			if Input.is_action_pressed("move_left"):
				turn += 1.0
			if Input.is_action_pressed("move_right"):
				turn -= 1.0
			_chute_yaw += turn * 1.85 * delta
			var pitch_fwd: float = 1.0
			if Input.is_action_pressed("move_forward"):
				pitch_fwd = 1.35
			elif Input.is_action_pressed("move_back"):
				pitch_fwd = 0.45
			var fwd := Vector3(-sin(_chute_yaw), 0.0, -cos(_chute_yaw))
			var spd: float = float(config.get("canopy_glide_speed")) * pitch_fwd
			_player.velocity.x = lerpf(_player.velocity.x, fwd.x * spd, delta * 5.0)
			_player.velocity.z = lerpf(_player.velocity.z, fwd.z * spd, delta * 5.0)
			var sink: float = float(config.get("canopy_sink_speed")) * (1.25 if pitch_fwd > 1.1 else 0.85)
			_player.velocity.y = maxf(_player.velocity.y, -sink)
			if is_instance_valid(_canopy_node):
				_canopy_node.global_position = _player.global_position + Vector3(0.0, 0.25, 0.0)
				_canopy_node.rotation = Vector3(0.12 if pitch_fwd > 1.1 else -0.05, _chute_yaw, -turn * 0.28)
			_set_hint("PARACHUTE GLIDE  |  ALT: %dm  |  W/A/S/D Steer  |  [SPACE] Cut Away" % int(maxf(0.0, _player.global_position.y)))
	elif _can_deploy_chute():
		_set_hint("FREEFALL (%dm)  —  PRESS [SPACE] TO DEPLOY PARACHUTE!" % int(_player.global_position.y))
	else:
		_set_hint("")

	# BASE-Jump Sky-Ring Trial check
	_step_basejump(delta)


func _step_basejump(delta: float) -> void:
	if is_instance_valid(_start_ring_mesh):
		_start_ring_mesh.rotate_x(delta * 0.9)
		_start_ring_mesh.visible = not _trial_active
	var ppos: Vector3 = _player.global_position
	var cap_r: float = float(config.get("ring_capture_radius"))

	if not _trial_active:
		if ppos.distance_to(START_RING_POS) < cap_r:
			_trial_active = true
			_ring_idx = 0
			_rings_hit = 0
			for rm in _sky_ring_meshes:
				if is_instance_valid(rm):
					rm.visible = true
			var eb: Node = get_node_or_null("/root/EventBus")
			if eb != null and eb.has_method("notify"):
				eb.call("notify", "BASE JUMP STARTED! Hit all 5 cyan rings ($200 each + $2,000 perfect line)!", 3.6)
		return

	# Check current ring (and allow skipping if player drops below it)
	for i in range(_ring_idx, SKY_RINGS.size()):
		var rp: Vector3 = SKY_RINGS[i] as Vector3
		if ppos.distance_to(rp) < cap_r:
			_rings_hit += 1
			_ring_idx = i + 1
			if i < _sky_ring_meshes.size() and is_instance_valid(_sky_ring_meshes[i]):
				_sky_ring_meshes[i].visible = false
			var pay: int = int(config.get("ring_reward_cash"))
			var sm: Node = get_node_or_null("/root/SaveManager")
			if sm != null and sm.has_method("add_cash"):
				sm.call("add_cash", pay)
			var eb: Node = get_node_or_null("/root/EventBus")
			if eb != null and eb.has_method("notify"):
				eb.call("notify", "SKY RING %d/%d! +$%d" % [_rings_hit, SKY_RINGS.size(), pay], 2.0)
			if _ring_idx >= SKY_RINGS.size():
				_finish_trial()
			return

	if _player.is_on_floor() and _player.global_position.y < 10.0:
		_finish_trial()


func _finish_trial() -> void:
	_trial_active = false
	for rm in _sky_ring_meshes:
		if is_instance_valid(rm):
			rm.visible = false
	var eb: Node = get_node_or_null("/root/EventBus")
	if _rings_hit >= SKY_RINGS.size():
		var bonus: int = int(config.get("perfect_bonus_cash"))
		var sm: Node = get_node_or_null("/root/SaveManager")
		if sm != null and sm.has_method("add_cash"):
			sm.call("add_cash", bonus)
		if eb != null and eb.has_method("notify"):
			eb.call("notify", "PERFECT BASE-JUMP LINE! %d/%d Rings — +$%d BONUS!" % [_rings_hit, SKY_RINGS.size(), bonus], 4.5)
	elif _rings_hit > 0:
		if eb != null and eb.has_method("notify"):
			eb.call("notify", "BASE Jump Touchdown! Caught %d/%d sky rings." % [_rings_hit, SKY_RINGS.size()], 3.2)


func _set_hint(txt: String) -> void:
	if not is_instance_valid(_hint_panel) or not is_instance_valid(_hint_lbl):
		return
	_hint_panel.visible = txt != ""
	_hint_lbl.text = txt


func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.name = "BayParachuteHUD"
	_hud.layer = 19
	add_child(_hud)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.08, 0.12, 0.88)
	sb.border_color = Color(0.24, 1.0, 0.62, 0.88)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 14.0
	sb.content_margin_right = 14.0
	sb.content_margin_top = 6.0
	sb.content_margin_bottom = 6.0
	_hint_panel = PanelContainer.new()
	_hint_panel.anchor_left = 0.5
	_hint_panel.anchor_right = 0.5
	_hint_panel.anchor_top = 1.0
	_hint_panel.anchor_bottom = 1.0
	_hint_panel.offset_left = -255.0
	_hint_panel.offset_right = 255.0
	_hint_panel.offset_top = -170.0
	_hint_panel.offset_bottom = -134.0
	_hint_panel.visible = false
	_hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_panel.add_theme_stylebox_override("panel", sb)
	_hud.add_child(_hint_panel)
	_hint_lbl = Label.new()
	_hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_lbl.add_theme_font_size_override("font_size", 14)
	_hint_lbl.add_theme_color_override("font_color", Color(0.45, 1.0, 0.72))
	_hint_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_panel.add_child(_hint_lbl)


func _make_sky_ring(nm: String, pos: Vector3, rad: float, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = nm
	var tm := TorusMesh.new()
	tm.inner_radius = rad - 0.32
	tm.outer_radius = rad
	tm.rings = 22
	tm.ring_segments = 8
	mi.mesh = tm
	mi.material_override = mat
	mi.position = pos
	mi.rotation.z = PI * 0.5
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _mat(col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	return m


func _emissive(col: Color, energy: float) -> StandardMaterial3D:
	var m := _mat(col, 0.2, 0.0)
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	return m


func _add_box(parent: Node3D, nm: String, sz: Vector3, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> void:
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


func _add_solid_box(parent: Node3D, body: StaticBody3D, nm: String, sz: Vector3, pos: Vector3, mat: Material) -> void:
	_add_box(parent, nm, sz, pos, mat)
	var c := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = sz
	c.shape = bs
	c.position = pos
	body.add_child(c)
