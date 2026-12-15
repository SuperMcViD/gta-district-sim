## Iron Bay Waterfront Sports v1.0.0 — 100% Original IP-Safe First-Person Sports Mini-Games.
##   1. Crown 23 Hoops: First-person coastal basketball shootout (purple & gold court, charge-arc meter,
##      glass backboard physics, 2pt/3pt scoring, Hot Streak multiplier, cash rewards).
##   2. Green & Gold Gridiron: First-person QB target drive & field goal drill (green & gold turf field,
##      moving receiver rings, spinning spiral football physics, Touchdowns & Field Goals).
## Hotkeys: J = Bay Sports Menu (quick jump to courts / exit), N = Start at court kiosk, Hold/Release LMB = Shoot/Throw.
extends "res://scripts/core/activity_module.gd"

const VERSION: String = "1.1.0"
const MANIFEST_PATH: String = "res://modules/bay_sports/module.json"
const MENU_ACTION: String = "sports_menu"
const INTERACT_ACTION: String = "sports_interact"
const SFX_RATE: int = 22050
const HOOPS_BONUS_SPOTS: Array[Vector3] = [
	Vector3(0.0, 0.0, -1.2),
	Vector3(-5.2, 0.0, -3.2),
	Vector3(5.2, 0.0, -3.2),
	Vector3(-6.0, 0.0, -7.8),
	Vector3(6.0, 0.0, -7.8),
]

# Clean beachfront park pads west of the x=-38 Coast Road (clear of all roads, buildings, and m01 causeway)
const HOOPS_ORIGIN := Vector3(-68.0, 0.05, -14.0)
const GRIDIRON_ORIGIN := Vector3(-74.0, 0.05, 58.0)

var _cfg: Dictionary = {}
var _root: Node = null
var _holder: Node3D = null
var _player: CharacterBody3D = null
var _arsenal: Node = null
var _fps_mod: Node = null
var _bound: bool = false
var _paused: bool = false
var _rng := RandomNumberGenerator.new()

# Active mini-game state
var _mode: String = ""                 # "", "hoops", "gridiron"
var _time_left: float = 0.0
var _score: int = 0
var _streak: int = 0
var _hoops_best: int = 0
var _gridiron_best: int = 0
var _charging: bool = false
var _charge: float = 0.0
var _charge_dir: float = 1.0
var _was_fps_before: bool = false
var _near_kiosk: String = ""

# 3D world references
var _hoop_rim_pos: Vector3 = Vector3.ZERO
var _hoop_board_z: float = 0.0
var _hoop_rim_mat: StandardMaterial3D = null
var _hoop_spot_ring: MeshInstance3D = null
var _hoop_spot_idx: int = 0
var _hoops_board_lbl: Label3D = null
var _grid_board_lbl: Label3D = null
var _goal_mat: StandardMaterial3D = null
var _goal_flash_t: float = 0.0
var _targets: Array[Dictionary] = []   # {node, base_pos, amp_x, speed, phase, radius, pts, label, hit_cd}
var _goalpost_pos: Vector3 = Vector3.ZERO

# Active projectile balls (pooled, lightweight kinematic gravity simulation)
var _balls: Array[Dictionary] = []     # {node, vel, spin, t, kind, scored, start_dist}
var _hand_ball: MeshInstance3D = null
var _hand_ball_mat_bball: StandardMaterial3D = null
var _hand_ball_mat_fball: StandardMaterial3D = null

# Audio
var _sfx: AudioStreamPlayer = null
var _snd_swish: AudioStreamWAV = null
var _snd_horn: AudioStreamWAV = null
var _snd_throw: AudioStreamWAV = null

# HUD
var _hud: CanvasLayer = null
var _menu_panel: PanelContainer = null
var _menu_open: bool = false
var _score_card: PanelContainer = null
var _score_title: Label = null
var _score_body: Label = null
var _meter_panel: PanelContainer = null
var _meter_bar: ProgressBar = null
var _meter_label: Label = null
var _kiosk_panel: PanelContainer = null
var _kiosk_label: Label = null


func _init() -> void:
	module_id = "bay_sports"
	display_name = "Iron Bay Waterfront Sports"
	version = VERSION


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_rng.randomize()
	var manifest: Dictionary = _read_json(MANIFEST_PATH)
	_cfg = manifest.get("settings", {})
	_register_key(MENU_ACTION, KEY_J)
	_register_key(INTERACT_ACTION, KEY_N)
	_build_sfx()
	_build_hud()
	print("BaySports v%s: module loaded (J = Sports Menu, N = Play at Court)" % VERSION)


func _exit_tree() -> void:
	if is_instance_valid(_sfx):
		_sfx.stop()
		_sfx.stream = null


func register_world_nodes(root: Node) -> void:
	_root = root
	_bound = false
	_end_minigame(false)
	call_deferred("_bind")


func _bind() -> void:
	if not is_inside_tree() or not is_instance_valid(_root):
		return
	_bound = true
	_find_refs()
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null and bus.has_signal("pause_toggled") and not bus.is_connected("pause_toggled", _on_pause):
		bus.connect("pause_toggled", _on_pause)
	_build_sports_complex()


func _on_pause(p: bool) -> void:
	_paused = p
	if p and _menu_open:
		_set_menu_open(false)


func _find_refs() -> void:
	var tree: SceneTree = get_tree()
	_player = null
	for n in tree.get_nodes_in_group("player"):
		if n is CharacterBody3D:
			_player = n as CharacterBody3D
			break
	var reg: Node = get_node_or_null("/root/ModuleRegistry")
	if reg != null and reg.has_method("get_module"):
		_arsenal = reg.call("get_module", "arsenal") as Node
		_fps_mod = reg.call("get_module", "first_person") as Node


func save_state() -> Dictionary:
	return {"hoops_best": _hoops_best, "gridiron_best": _gridiron_best}


func load_state(data: Dictionary) -> void:
	if data is Dictionary:
		_hoops_best = int(data.get("hoops_best", 0))
		_gridiron_best = int(data.get("gridiron_best", 0))


# ======================================================================
# 3D Waterfront Sports Complex (Crown 23 Hoops + Green & Gold Gridiron)
# ======================================================================

func _build_sports_complex() -> void:
	if is_instance_valid(_holder):
		_holder.queue_free()
	_targets.clear()
	_balls.clear()

	_holder = Node3D.new()
	_holder.name = "IronBaySportsComplex"
	_root.add_child(_holder)

	_hand_ball_mat_bball = _mat(Color(0.88, 0.36, 0.08), 0.62, 0.0)
	_hand_ball_mat_fball = _mat(Color(0.42, 0.20, 0.08), 0.55, 0.05)

	_build_hoops_court()
	_build_gridiron_field()
	_build_sports_bots()
	_clear_overlapping_beach_trees()
	print("BaySports v%s: built Crown 23 Hoops & Green & Gold Gridiron (+ animated bots) at Waterfront Park" % VERSION)


func _build_sports_bots() -> void:
	# Lightweight animated athletes jogging routes on Hoops & Gridiron (0 physics cost, shadowless!)
	var bots_specs: Array = [
		{"name": "HoopsDefenderBot", "base": HOOPS_ORIGIN + Vector3(0.0, 0.02, -5.6), "amp": 3.4, "spd": 1.6, "jersey": Color(0.36, 0.12, 0.58), "trim": Color(0.98, 0.78, 0.14)},
		{"name": "GridironReceiverBot", "base": GRIDIRON_ORIGIN + Vector3(0.0, 0.02, -8.5), "amp": 6.2, "spd": 1.35, "jersey": Color(0.06, 0.36, 0.14), "trim": Color(0.98, 0.80, 0.12)},
	]
	for bs in bots_specs:
		var d: Dictionary = bs as Dictionary
		var bot := Node3D.new()
		bot.name = str(d["name"])
		bot.position = d["base"] as Vector3
		var jmat := _mat(d["jersey"] as Color, 0.55, 0.08)
		var tmat := _mat(d["trim"] as Color, 0.45, 0.18)
		var skin := _mat(Color(0.62, 0.44, 0.32), 0.70, 0.0)
		_add_box(bot, "Torso", Vector3(0.50, 0.72, 0.28), Vector3(0.0, 1.18, 0.0), jmat)
		_add_box(bot, "JerseyStripe", Vector3(0.52, 0.14, 0.30), Vector3(0.0, 1.30, 0.0), tmat)
		_add_box(bot, "Head", Vector3(0.28, 0.30, 0.28), Vector3(0.0, 1.72, 0.0), skin)
		_add_box(bot, "LegL", Vector3(0.18, 0.76, 0.20), Vector3(-0.14, 0.40, 0.0), tmat)
		_add_box(bot, "LegR", Vector3(0.18, 0.76, 0.20), Vector3(0.14, 0.40, 0.0), tmat)
		_add_box(bot, "ArmL", Vector3(0.14, 0.58, 0.16), Vector3(-0.34, 1.18, 0.0), skin)
		_add_box(bot, "ArmR", Vector3(0.14, 0.58, 0.16), Vector3(0.34, 1.18, 0.0), skin)
		_holder.add_child(bot)
		_targets.append({"node": bot, "base_pos": d["base"] as Vector3, "amp_x": float(d["amp"]), "speed": float(d["spd"]), "phase": 0.8, "hit_cd": 999.0, "is_decor": true})


func _clear_overlapping_beach_trees() -> void:
	if not is_instance_valid(_root):
		return
	var hoops_rect := Rect2(HOOPS_ORIGIN.x - 10.5, HOOPS_ORIGIN.z - 13.0, 21.0, 26.0)
	var grid_rect := Rect2(GRIDIRON_ORIGIN.x - 13.5, GRIDIRON_ORIGIN.z - 24.0, 27.0, 48.0)
	var cleared: int = 0
	var palms: MultiMeshInstance3D = _root.find_child("IronBayPalms", true, false) as MultiMeshInstance3D
	if palms != null and palms.multimesh != null:
		var mm: MultiMesh = palms.multimesh
		var base_xf: Transform3D = palms.global_transform
		for i in range(mm.instance_count):
			var t: Transform3D = mm.get_instance_transform(i)
			var wp: Vector3 = base_xf * t.origin
			var p2 := Vector2(wp.x, wp.z)
			if hoops_rect.has_point(p2) or grid_rect.has_point(p2):
				mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3(0.0, -50.0, 0.0)))
				cleared += 1
	var pcols: StaticBody3D = _root.find_child("PalmColliders", true, false) as StaticBody3D
	if pcols != null:
		for c in pcols.get_children():
			if c is CollisionShape3D:
				var cs: CollisionShape3D = c as CollisionShape3D
				var wp: Vector3 = pcols.global_transform * cs.position
				var p2 := Vector2(wp.x, wp.z)
				if hoops_rect.has_point(p2) or grid_rect.has_point(p2):
					cs.disabled = true
	for n in _root.find_children("*Tree*", "Node3D", true, false):
		var n3: Node3D = n as Node3D
		if n3 == null or _holder.is_ancestor_of(n3):
			continue
		var p2 := Vector2(n3.global_position.x, n3.global_position.z)
		if hoops_rect.has_point(p2) or grid_rect.has_point(p2):
			n3.visible = false
			cleared += 1
	if cleared > 0:
		print("BaySports v%s: cleared %d overlapping beach trees from courts" % [VERSION, cleared])


func _build_hoops_court() -> void:
	var c := Node3D.new()
	c.name = "Crown23HoopsCourt"
	c.position = HOOPS_ORIGIN
	_holder.add_child(c)

	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	c.add_child(body)

	var court_blue := _mat(Color(0.16, 0.22, 0.34), 0.72, 0.0)
	var purple := _mat(Color(0.32, 0.12, 0.52), 0.66, 0.05)
	var gold := _mat(Color(0.96, 0.76, 0.14), 0.45, 0.20)
	var line_white := _mat(Color(0.95, 0.96, 0.98), 0.60, 0.0)
	var steel := _mat(Color(0.20, 0.22, 0.25), 0.38, 0.75)
	var glass := _mat(Color(0.75, 0.88, 0.98, 0.38), 0.08, 0.20)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_hoop_rim_mat = _mat(Color(0.96, 0.32, 0.06), 0.35, 0.45)
	_hoop_rim_mat.emission_enabled = true
	_hoop_rim_mat.emission = Color(1.0, 0.40, 0.08)
	_hoop_rim_mat.emission_energy_multiplier = 0.6

	# Court slab + purple/gold key + lines
	_add_solid_box(c, body, "CourtDeck", Vector3(16.0, 0.5, 22.0), Vector3(0.0, -0.25, 0.0), court_blue)
	_add_box(c, "PurpleBorder", Vector3(16.8, 0.46, 22.8), Vector3(0.0, -0.26, 0.0), purple)
	_add_box(c, "PaintedKey", Vector3(4.8, 0.03, 5.8), Vector3(0.0, 0.02, -7.2), purple)
	_add_box(c, "GoldKeyTrim", Vector3(5.1, 0.025, 6.1), Vector3(0.0, 0.015, -7.2), gold)
	_add_box(c, "CenterCircle", Vector3(3.4, 0.03, 3.4), Vector3(0.0, 0.02, 2.5), gold)
	# Sidelines & baseline
	_add_box(c, "LineW", Vector3(0.14, 0.03, 21.0), Vector3(-7.4, 0.025, 0.0), line_white)
	_add_box(c, "LineE", Vector3(0.14, 0.03, 21.0), Vector3(7.4, 0.025, 0.0), line_white)
	_add_box(c, "LineN", Vector3(14.9, 0.03, 0.14), Vector3(0.0, 0.025, -10.5), line_white)
	_add_box(c, "LineS", Vector3(14.9, 0.03, 0.14), Vector3(0.0, 0.025, 10.5), line_white)
	# 3-point arc bar & bold 23 center court emblem
	_add_box(c, "ThreePtLine", Vector3(9.6, 0.03, 0.16), Vector3(0.0, 0.025, -1.8), gold)
	var c23 := Label3D.new()
	c23.text = "23"
	c23.font_size = 110
	c23.outline_size = 12
	c23.modulate = Color(0.32, 0.12, 0.56)
	c23.rotation.x = -PI * 0.5
	c23.position = Vector3(0.0, 0.05, 2.5)
	c.add_child(c23)

	# 4 corner stadium floodlight towers
	_add_floodlights(c, Vector2(8.0, 10.8), Color(1.0, 0.94, 0.80))

	# Glowing 3-Point Contest Bonus Spot Ring
	var spot_mat := _mat(Color.BLACK, 0.2, 0.0)
	spot_mat.emission_enabled = true
	spot_mat.emission = Color(1.0, 0.84, 0.16)
	spot_mat.emission_energy_multiplier = 3.5
	_hoop_spot_ring = MeshInstance3D.new()
	var stm := TorusMesh.new()
	stm.inner_radius = 0.90
	stm.outer_radius = 1.08
	stm.rings = 24
	stm.ring_segments = 6
	_hoop_spot_ring.mesh = stm
	_hoop_spot_ring.material_override = spot_mat
	_hoop_spot_ring.position = HOOPS_BONUS_SPOTS[0] + Vector3(0.0, 0.07, 0.0)
	_hoop_spot_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	c.add_child(_hoop_spot_ring)

	# Stanchion + Glass Backboard + Rim + Net at north end (z = -9.6)
	_add_solid_box(c, body, "StanchionPost", Vector3(0.28, 3.8, 0.28), Vector3(0.0, 1.9, -10.4), steel)
	_add_box(c, "StanchionArm", Vector3(0.24, 0.24, 1.35), Vector3(0.0, 3.35, -9.8), steel)
	_add_box(c, "Backboard", Vector3(1.95, 1.25, 0.08), Vector3(0.0, 3.45, -9.15), glass)
	_add_box(c, "BoardFrameTop", Vector3(2.02, 0.07, 0.10), Vector3(0.0, 4.08, -9.15), gold)
	_add_box(c, "BoardFrameBot", Vector3(2.02, 0.07, 0.10), Vector3(0.0, 2.82, -9.15), gold)
	_add_box(c, "ShooterSq", Vector3(0.62, 0.46, 0.09), Vector3(0.0, 3.25, -9.12), gold)

	var rim := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.24
	tm.outer_radius = 0.28
	tm.rings = 24
	tm.ring_segments = 8
	rim.mesh = tm
	rim.material_override = _hoop_rim_mat
	rim.position = Vector3(0.0, 3.05, -8.72)
	rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	c.add_child(rim)

	var net := MeshInstance3D.new()
	var nm := CylinderMesh.new()
	nm.top_radius = 0.25
	nm.bottom_radius = 0.15
	nm.height = 0.46
	nm.cap_top = false
	nm.cap_bottom = false
	net.mesh = nm
	var net_mat := _mat(Color(0.96, 0.96, 0.98, 0.72), 0.8, 0.0)
	net_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	net_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	net.material_override = net_mat
	net.position = Vector3(0.0, 2.80, -8.72)
	net.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	c.add_child(net)

	_hoop_rim_pos = HOOPS_ORIGIN + Vector3(0.0, 3.05, -8.72)
	_hoop_board_z = HOOPS_ORIGIN.z - 9.10

	# Live 3D Jumbotron Scoreboard above the backboard
	_add_box(c, "JumbotronFrame", Vector3(4.8, 1.35, 0.24), Vector3(0.0, 5.15, -10.35), _mat(Color(0.06, 0.06, 0.10), 0.4, 0.5))
	_add_box(c, "JumbotronTrim", Vector3(4.92, 0.10, 0.28), Vector3(0.0, 5.82, -10.35), gold)
	_hoops_board_lbl = Label3D.new()
	_hoops_board_lbl.text = "CROWN 23 HOOPS\nBEST: %d  |  PRESS [N] TO SHOOT" % _hoops_best
	_hoops_board_lbl.font_size = 38
	_hoops_board_lbl.outline_size = 10
	_hoops_board_lbl.modulate = Color(1.0, 0.86, 0.24)
	_hoops_board_lbl.position = Vector3(0.0, 5.15, -10.18)
	c.add_child(_hoops_board_lbl)


func _build_gridiron_field() -> void:
	var f := Node3D.new()
	f.name = "GreenGoldGridironField"
	f.position = GRIDIRON_ORIGIN
	_holder.add_child(f)

	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	f.add_child(body)

	var turf := _mat(Color(0.11, 0.38, 0.14), 0.86, 0.0)
	var deep_green := _mat(Color(0.06, 0.28, 0.12), 0.80, 0.0)
	var gold := _mat(Color(0.98, 0.78, 0.10), 0.42, 0.22)
	gold.emission_enabled = true
	gold.emission = Color(1.0, 0.78, 0.12)
	gold.emission_energy_multiplier = 0.25
	_goal_mat = gold
	var line_w := _mat(Color(0.96, 0.97, 0.95), 0.65, 0.0)

	# Full turf pad + Green & Gold endzone
	_add_solid_box(f, body, "TurfDeck", Vector3(22.0, 0.5, 44.0), Vector3(0.0, -0.25, 0.0), turf)
	_add_box(f, "NorthEndzone", Vector3(20.6, 0.03, 7.0), Vector3(0.0, 0.02, -18.0), deep_green)
	_add_box(f, "EndzoneStripeN", Vector3(20.6, 0.035, 0.45), Vector3(0.0, 0.025, -14.5), gold)
	_add_box(f, "SidelineW", Vector3(0.20, 0.03, 42.0), Vector3(-10.3, 0.025, 0.0), line_w)
	_add_box(f, "SidelineE", Vector3(0.20, 0.03, 42.0), Vector3(10.3, 0.025, 0.0), line_w)
	for yz in [-8.0, -2.0, 4.0, 10.0, 16.0]:
		_add_box(f, "YardLine_%d" % int(yz), Vector3(20.4, 0.03, 0.16), Vector3(0.0, 0.025, float(yz)), line_w)
	# Midfield Gold G emblem + Endzone BAY GOLD text + 4 Stadium Floodlights
	var g_lbl := Label3D.new()
	g_lbl.text = "G"
	g_lbl.font_size = 150
	g_lbl.outline_size = 14
	g_lbl.modulate = Color(1.0, 0.82, 0.12)
	g_lbl.rotation.x = -PI * 0.5
	g_lbl.position = Vector3(0.0, 0.05, 4.0)
	f.add_child(g_lbl)
	var ez_lbl := Label3D.new()
	ez_lbl.text = "BAY  GOLD"
	ez_lbl.font_size = 95
	ez_lbl.outline_size = 12
	ez_lbl.modulate = Color(1.0, 0.84, 0.16)
	ez_lbl.rotation.x = -PI * 0.5
	ez_lbl.position = Vector3(0.0, 0.05, -18.0)
	f.add_child(ez_lbl)
	_add_floodlights(f, Vector2(10.8, 20.5), Color(0.96, 1.0, 0.94))

	# Classic Yellow Field Goal Uprights at north back of endzone (z = -20.5)
	_add_box(f, "GoalBase", Vector3(0.26, 3.1, 0.26), Vector3(0.0, 1.55, -20.8), gold)
	_add_box(f, "GoalCrossbar", Vector3(5.8, 0.20, 0.20), Vector3(0.0, 3.1, -20.5), gold)
	_add_box(f, "UprightL", Vector3(0.18, 6.5, 0.18), Vector3(-2.85, 6.35, -20.5), gold)
	_add_box(f, "UprightR", Vector3(0.18, 6.5, 0.18), Vector3(2.85, 6.35, -20.5), gold)
	_goalpost_pos = GRIDIRON_ORIGIN + Vector3(0.0, 5.2, -20.5)

	# 3 Animated Moving Receiver Target Rings (Slant +3, Post +4, Endzone TD +6)
	var specs: Array = [
		{"z": 1.0, "amp": 5.5, "spd": 1.45, "r": 1.55, "pts": 3, "col": Color(0.25, 1.0, 0.52), "lbl": "SLANT +3"},
		{"z": -7.5, "amp": 6.8, "spd": 1.85, "r": 1.45, "pts": 4, "col": Color(1.0, 0.82, 0.14), "lbl": "DEEP POST +4"},
		{"z": -16.5, "amp": 7.4, "spd": 2.15, "r": 1.50, "pts": 6, "col": Color(0.18, 0.92, 0.38), "lbl": "TOUCHDOWN +6"},
	]
	for idx in range(specs.size()):
		var sp: Dictionary = specs[idx]
		var tnode := Node3D.new()
		var base := GRIDIRON_ORIGIN + Vector3(0.0, 2.0, float(sp["z"]))
		_holder.add_child(tnode)
		tnode.global_position = base
		var tm := TorusMesh.new()
		tm.inner_radius = float(sp["r"]) - 0.18
		tm.outer_radius = float(sp["r"])
		tm.rings = 28
		tm.ring_segments = 8
		var rmat := _mat(Color.BLACK, 0.25, 0.0)
		rmat.emission_enabled = true
		rmat.emission = sp["col"] as Color
		rmat.emission_energy_multiplier = 3.2
		var rmi := MeshInstance3D.new()
		rmi.mesh = tm
		rmi.rotation.x = PI * 0.5
		rmi.material_override = rmat
		rmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		tnode.add_child(rmi)
		var tlbl := Label3D.new()
		tlbl.text = str(sp["lbl"])
		tlbl.font_size = 28
		tlbl.outline_size = 8
		tlbl.modulate = sp["col"] as Color
		tlbl.position = Vector3(0.0, float(sp["r"]) + 0.55, 0.0)
		tlbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		tnode.add_child(tlbl)
		_targets.append({
			"node": tnode, "base_pos": base, "amp_x": float(sp["amp"]), "speed": float(sp["spd"]),
			"phase": float(idx) * 1.9, "radius": float(sp["r"]) + 0.35, "pts": int(sp["pts"]),
			"label": str(sp["lbl"]), "hit_cd": 0.0,
		})

	# Live 3D Stadium Scoreboard behind the north goalposts
	_add_box(f, "GridBoardFrame", Vector3(6.4, 1.65, 0.28), Vector3(0.0, 8.2, -21.4), _mat(Color(0.04, 0.10, 0.06), 0.4, 0.5))
	_add_box(f, "GridBoardTrim", Vector3(6.52, 0.12, 0.32), Vector3(0.0, 9.02, -21.4), gold)
	_grid_board_lbl = Label3D.new()
	_grid_board_lbl.text = "GREEN & GOLD GRIDIRON\nBEST: %d  |  PRESS [N] FOR QB DRILL" % _gridiron_best
	_grid_board_lbl.font_size = 42
	_grid_board_lbl.outline_size = 10
	_grid_board_lbl.modulate = Color(1.0, 0.86, 0.18)
	_grid_board_lbl.position = Vector3(0.0, 8.2, -21.2)
	f.add_child(_grid_board_lbl)


func _add_floodlights(parent: Node3D, half_ext: Vector2, light_col: Color) -> void:
	var pole_mat := _mat(Color(0.18, 0.20, 0.22), 0.42, 0.72)
	var lamp_mat := _mat(light_col, 0.2, 0.0)
	lamp_mat.emission_enabled = true
	lamp_mat.emission = light_col
	lamp_mat.emission_energy_multiplier = 3.8
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var px: float = sx * half_ext.x
			var pz: float = sz * half_ext.y
			_add_box(parent, "FloodPole", Vector3(0.22, 8.2, 0.22), Vector3(px, 4.1, pz), pole_mat)
			_add_box(parent, "FloodHead", Vector3(1.15, 0.38, 0.45), Vector3(px - sx * 0.3, 8.25, pz), lamp_mat)


# ======================================================================
# Start / Stop Mini-Games
# ======================================================================

func start_hoops() -> void:
	_begin_minigame("hoops", HOOPS_ORIGIN + Vector3(0.0, 0.25, -0.4), "CROWN 23 HOOPS: Aim at rim, Hold & Release LMB to shoot! (Green zone = Swish)")


func start_gridiron() -> void:
	_begin_minigame("gridiron", GRIDIRON_ORIGIN + Vector3(0.0, 0.25, 13.0), "GREEN & GOLD GRIDIRON: Hold & Release LMB to throw spirals to receivers or split uprights!")


func _begin_minigame(which: String, spawn_pos: Vector3, intro_msg: String) -> void:
	_set_menu_open(false)
	_find_refs()
	if not is_instance_valid(_player):
		return
	if ("in_vehicle" in _player) and bool(_player.get("in_vehicle")):
		var prev_v: Variant = _player.get("current_vehicle") if ("current_vehicle" in _player) else null
		if is_instance_valid(prev_v) and _player.has_method("_release_vehicle"):
			_player.call("_release_vehicle", prev_v)
		if _player.has_method("_force_exit_cleanup"):
			_player.call("_force_exit_cleanup")
		var eb: Node = get_node_or_null("/root/EventBus")
		if eb != null and eb.has_signal("player_exited_vehicle"):
			eb.emit_signal("player_exited_vehicle", prev_v)
	_player.global_position = spawn_pos
	_player.velocity = Vector3.ZERO
	_player.reset_physics_interpolation()

	_mode = which
	_time_left = float(_cfg.get("round_seconds", 60.0))
	_score = 0
	_streak = 0
	_charging = false
	_charge = 0.0
	_charge_dir = 1.0

	if is_instance_valid(_arsenal) and _arsenal.has_method("set_suppressed_by_minigame"):
		_arsenal.call("set_suppressed_by_minigame", true)
	if is_instance_valid(_fps_mod):
		if _fps_mod.has_method("is_fps_enabled"):
			_was_fps_before = bool(_fps_mod.call("is_fps_enabled"))
		if _fps_mod.has_method("set_fps_enabled"):
			_fps_mod.call("set_fps_enabled", true, true)
		if _fps_mod.has_method("set_viewmodel_hidden"):
			_fps_mod.call("set_viewmodel_hidden", true)
		_attach_hand_ball(which)
	_notify(intro_msg, 4.5)


func _end_minigame(award: bool) -> void:
	var finished_mode: String = _mode
	var final_score: int = _score
	_mode = ""
	_charging = false
	_charge = 0.0
	if is_instance_valid(_hand_ball):
		_hand_ball.visible = false
	if is_instance_valid(_arsenal) and _arsenal.has_method("set_suppressed_by_minigame"):
		_arsenal.call("set_suppressed_by_minigame", false)
	if is_instance_valid(_fps_mod):
		if _fps_mod.has_method("set_viewmodel_hidden"):
			_fps_mod.call("set_viewmodel_hidden", false)
		if not _was_fps_before and _fps_mod.has_method("set_fps_enabled"):
			_fps_mod.call("set_fps_enabled", false, true)
	if award and not finished_mode.is_empty():
		_play_sfx(_snd_horn)
		var payout: int = final_score * (50 if finished_mode == "hoops" else 60)
		if finished_mode == "hoops":
			_hoops_best = maxi(_hoops_best, final_score)
		else:
			_gridiron_best = maxi(_gridiron_best, final_score)
		var sm: Node = get_node_or_null("/root/SaveManager")
		if sm != null and sm.has_method("add_cash"):
			if payout > 0:
				sm.call("add_cash", payout)
			if sm.has_method("save_game"):
				sm.call("save_game")
		var label: String = "CROWN 23 HOOPS" if finished_mode == "hoops" else "GREEN & GOLD GRIDIRON"
		_notify("%s FINAL SCORE: %d pts  (+$%d)!" % [label, final_score, payout], 4.8)


func _attach_hand_ball(which: String) -> void:
	if not is_instance_valid(_fps_mod) or not _fps_mod.has_method("get_fps_camera"):
		return
	var cam: Camera3D = _fps_mod.call("get_fps_camera") as Camera3D
	if cam == null:
		return
	if not is_instance_valid(_hand_ball):
		_hand_ball = MeshInstance3D.new()
		_hand_ball.name = "SportsHandBall"
		_hand_ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cam.add_child(_hand_ball)
	var sp := SphereMesh.new()
	sp.radius = 0.125 if which == "hoops" else 0.095
	sp.height = 0.25 if which == "hoops" else 0.19
	sp.radial_segments = 14
	sp.rings = 8
	_hand_ball.mesh = sp
	_hand_ball.scale = Vector3.ONE if which == "hoops" else Vector3(0.85, 0.85, 1.45)
	_hand_ball.material_override = _hand_ball_mat_bball if which == "hoops" else _hand_ball_mat_fball
	_hand_ball.position = Vector3(0.24, -0.22, -0.45)
	_hand_ball.visible = true


# ======================================================================
# Input & Physics Tick
# ======================================================================

func _unhandled_input(event: InputEvent) -> void:
	if not _bound or _paused:
		return
	if event.is_action_pressed(MENU_ACTION):
		_set_menu_open(not _menu_open)
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(INTERACT_ACTION) and _mode.is_empty() and not _near_kiosk.is_empty():
		if _near_kiosk == "hoops":
			start_hoops()
		else:
			start_gridiron()
		get_viewport().set_input_as_handled()
		return
	if not _mode.is_empty() and not _menu_open and event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_charging = true
				_charge = 0.0
				_charge_dir = 1.0
			elif _charging:
				_charging = false
				_launch_sports_ball(_charge)
				_charge = 0.0
			get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not _bound or _paused:
		return
	var now_s: float = float(Time.get_ticks_msec()) * 0.001
	# Animate receiver target rings continuously so the field looks alive even when driving by!
	for tgt in _targets:
		var nd: Node3D = tgt["node"] as Node3D
		if is_instance_valid(nd):
			var base: Vector3 = tgt["base_pos"] as Vector3
			var xoff: float = sin(now_s * float(tgt["speed"]) + float(tgt["phase"])) * float(tgt["amp_x"])
			nd.global_position = Vector3(base.x + xoff, base.y, base.z)
			tgt["hit_cd"] = maxf(0.0, float(tgt["hit_cd"]) - delta)

	_tick_balls(delta)
	if _goal_flash_t > 0.0:
		_goal_flash_t = maxf(0.0, _goal_flash_t - delta)
		if _goal_mat != null:
			_goal_mat.emission_energy_multiplier = 0.25 + 3.5 * _goal_flash_t

	if _mode.is_empty():
		if is_instance_valid(_score_card):
			_score_card.visible = false
		if is_instance_valid(_meter_panel):
			_meter_panel.visible = false
		_check_nearby_kiosk()
		return

	if is_instance_valid(_kiosk_panel):
		_kiosk_panel.visible = false
	if is_instance_valid(_score_card):
		_score_card.visible = true
	if is_instance_valid(_meter_panel):
		_meter_panel.visible = true

	_time_left -= delta
	if _time_left <= 0.0:
		_end_minigame(true)
		return

	if _charging:
		_charge += delta * 1.45 * _charge_dir
		if _charge >= 1.0:
			_charge = 1.0
			_charge_dir = -1.0
		elif _charge <= 0.0:
			_charge = 0.0
			_charge_dir = 1.0
	if is_instance_valid(_meter_bar):
		_meter_bar.value = _charge * 100.0
	if is_instance_valid(_meter_label):
		if _mode == "hoops":
			_meter_label.text = "SHOT POWER (Sweet Spot 55-75%) — Hold/Release LMB"
		else:
			_meter_label.text = "SPIRAL THROW POWER — Hold/Release LMB"
	if is_instance_valid(_hand_ball):
		_hand_ball.position = Vector3(0.24, -0.22 + _charge * 0.10, -0.45 + _charge * 0.06)
		_hand_ball.rotation.z += delta * (6.0 if _charging else 1.2)

	if _mode == "hoops":
		var streak_txt: String = "  |  HOT STREAK x2!" if _streak >= 3 else ("  |  STREAK: %d" % _streak)
		_score_title.text = "CROWN 23 HOOPS  —  %d PTS%s" % [_score, streak_txt]
		_score_body.text = "TIME: %ds  |  BEST: %d  |  Shoot from GOLD RING for +2!" % [int(ceil(_time_left)), _hoops_best]
		if is_instance_valid(_hoops_board_lbl):
			_hoops_board_lbl.text = "CROWN 23 HOOPS\nSCORE: %d   |   TIME: %ds   |   STREAK: %d" % [_score, int(ceil(_time_left)), _streak]
	else:
		_score_title.text = "GREEN & GOLD GRIDIRON  —  %d PTS" % _score
		_score_body.text = "TIME: %ds  |  BEST: %d  |  [J] Sports Menu / Exit" % [int(ceil(_time_left)), _gridiron_best]
		if is_instance_valid(_grid_board_lbl):
			_grid_board_lbl.text = "GREEN & GOLD GRIDIRON\nSCORE: %d   |   TIME: %ds   |   BEST: %d" % [_score, int(ceil(_time_left)), _gridiron_best]


func _check_nearby_kiosk() -> void:
	_near_kiosk = ""
	if not is_instance_valid(_player) or not is_instance_valid(_kiosk_panel):
		return
	var ppos: Vector3 = _player.global_position
	var dh: float = Vector2(ppos.x - HOOPS_ORIGIN.x, ppos.z - HOOPS_ORIGIN.z).length()
	var dg: float = Vector2(ppos.x - GRIDIRON_ORIGIN.x, ppos.z - GRIDIRON_ORIGIN.z).length()
	if dh < 11.0:
		_near_kiosk = "hoops"
		_kiosk_label.text = "[N]  Play CROWN 23 HOOPS (60s First-Person Shootout)"
		_kiosk_panel.visible = true
	elif dg < 18.0:
		_near_kiosk = "gridiron"
		_kiosk_label.text = "[N]  Play GREEN & GOLD GRIDIRON (60s First-Person QB Drill)"
		_kiosk_panel.visible = true
	else:
		_kiosk_panel.visible = false


func _launch_sports_ball(power: float) -> void:
	if not is_instance_valid(_holder):
		return
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		return
	_play_sfx(_snd_throw)
	var dir: Vector3 = -cam.global_transform.basis.z
	var start: Vector3 = cam.global_position + dir * 0.65 + Vector3(0.0, -0.1, 0.0)
	var mesh_inst := MeshInstance3D.new()
	var sp := SphereMesh.new()
	sp.radius = 0.14 if _mode == "hoops" else 0.11
	sp.height = 0.28 if _mode == "hoops" else 0.22
	sp.radial_segments = 12
	sp.rings = 6
	mesh_inst.mesh = sp
	mesh_inst.scale = Vector3.ONE if _mode == "hoops" else Vector3(0.82, 0.82, 1.50)
	mesh_inst.material_override = _hand_ball_mat_bball if _mode == "hoops" else _hand_ball_mat_fball
	mesh_inst.global_position = start
	mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_holder.add_child(mesh_inst)

	var vel: Vector3
	var start_dist: float = 0.0
	if _mode == "hoops":
		# Gentle skill-assisted basketball arc so hitting the 55-75% sweet spot while aimed at the hoop feels awesome!
		var to_rim: Vector3 = _hoop_rim_pos - start
		start_dist = Vector2(to_rim.x, to_rim.z).length()
		var base_spd: float = lerpf(7.5, 14.5, clampf(power, 0.08, 1.0))
		var aim_vec: Vector3 = (dir + Vector3(0.0, 0.36, 0.0)).normalized()
		# Blend subtle arc assist toward rim when player is aimed near rim & close to sweet spot
		var sweet_err: float = absf(power - 0.65)
		var rim_dir: Vector3 = (to_rim + Vector3(0.0, 2.2 + start_dist * 0.24, 0.0)).normalized()
		if dir.dot(to_rim.normalized()) > 0.78 and sweet_err < 0.22:
			var assist: float = clampf(1.0 - sweet_err / 0.22, 0.0, 0.68)
			var ideal_spd: float = clampf(sqrt(maxf(start_dist, 2.0) * 11.2), 7.8, 13.8)
			vel = aim_vec.lerp(rim_dir, assist).normalized() * lerpf(base_spd, ideal_spd, assist)
		else:
			vel = aim_vec * base_spd
	else:
		# Tight spiral football throw
		var spd: float = lerpf(16.0, 34.0, clampf(power, 0.12, 1.0))
		vel = (dir + Vector3(0.0, 0.16, 0.0)).normalized() * spd

	_balls.append({"node": mesh_inst, "vel": vel, "t": 4.2, "kind": _mode, "scored": false, "start_dist": start_dist})


func _tick_balls(delta: float) -> void:
	var kept: Array[Dictionary] = []
	for b in _balls:
		var nd: MeshInstance3D = b["node"] as MeshInstance3D
		var t: float = float(b["t"]) - delta
		b["t"] = t
		if t <= 0.0 or not is_instance_valid(nd):
			if is_instance_valid(nd):
				nd.queue_free()
			continue
		var vel: Vector3 = b["vel"] as Vector3
		var prev_pos: Vector3 = nd.global_position
		vel.y -= 9.8 * delta
		var pos: Vector3 = prev_pos + vel * delta
		if pos.y < 0.16:
			pos.y = 0.16
			vel.y = absf(vel.y) * 0.52
			vel.x *= 0.80
			vel.z *= 0.80

		if str(b["kind"]) == "hoops":
			# Backboard bounce
			if pos.z <= _hoop_board_z and prev_pos.z > _hoop_board_z and absf(pos.x - _hoop_rim_pos.x) < 1.05 and pos.y > 2.75 and pos.y < 4.15:
				pos.z = _hoop_board_z + 0.05
				vel.z = absf(vel.z) * 0.55
			# Rim swish detection (falling downward through rim plane)
			if not bool(b["scored"]) and prev_pos.y >= _hoop_rim_pos.y and pos.y < _hoop_rim_pos.y:
				var rim_d: float = Vector2(pos.x - _hoop_rim_pos.x, pos.z - _hoop_rim_pos.z).length()
				if rim_d <= 0.46:
					b["scored"] = true
					_on_hoop_scored(float(b["start_dist"]) >= 6.8)
		else:
			# Receiver target ring hits
			if not bool(b["scored"]):
				for tgt in _targets:
					if bool(tgt.get("is_decor", false)) or float(tgt["hit_cd"]) > 0.0:
						continue
					var tnd: Node3D = tgt["node"] as Node3D
					if is_instance_valid(tnd) and pos.distance_to(tnd.global_position) <= float(tgt["radius"]):
						b["scored"] = true
						tgt["hit_cd"] = 0.45
						var pts: int = int(tgt["pts"])
						_score += pts
						if pts >= 6:
							_goal_flash_t = 1.0
						_play_sfx(_snd_swish)
						_notify("%s!  (+%d pts)" % [str(tgt["label"]), pts], 1.6)
						break
			# Field Goal upright check
			if not bool(b["scored"]) and prev_pos.z > _goalpost_pos.z and pos.z <= _goalpost_pos.z:
				if absf(pos.x - _goalpost_pos.x) <= 2.8 and pos.y >= 3.15 and pos.y <= 9.6:
					b["scored"] = true
					_score += 3
					_goal_flash_t = 1.0
					_play_sfx(_snd_horn)
					_notify("FIELD GOAL IS GOOD!  (+3 pts)", 2.0)

		nd.global_position = pos
		if str(b["kind"]) == "gridiron" and vel.length_squared() > 1.0:
			nd.look_at(pos + vel, Vector3.UP)
			nd.rotate_object_local(Vector3.FORWARD, delta * 18.0)
		else:
			nd.rotation.x += delta * 8.0
		b["vel"] = vel
		kept.append(b)
	_balls = kept


func _on_hoop_scored(is_three: bool) -> void:
	_streak += 1
	var mult: int = 2 if _streak >= 3 else 1
	var spot_bonus: int = 0
	if is_instance_valid(_player) and is_instance_valid(_hoop_spot_ring):
		var sp_world: Vector3 = _hoop_spot_ring.global_position
		if Vector2(_player.global_position.x - sp_world.x, _player.global_position.z - sp_world.z).length() <= 1.8:
			spot_bonus = 2
			_hoop_spot_idx = (_hoop_spot_idx + 1) % HOOPS_BONUS_SPOTS.size()
			_hoop_spot_ring.position = HOOPS_BONUS_SPOTS[_hoop_spot_idx] + Vector3(0.0, 0.07, 0.0)
	var pts: int = ((3 if is_three else 2) + spot_bonus) * mult
	_score += pts
	_play_sfx(_snd_swish)
	if _hoop_rim_mat != null:
		_hoop_rim_mat.emission_energy_multiplier = 4.5 if _streak >= 3 else 2.2
	var tag: String = "FROM DOWNTOWN! +3" if is_three else "SWISH! +2"
	if spot_bonus > 0:
		tag += " +2 SPOT BONUS!"
	if mult > 1:
		tag += " x2 HOT STREAK!"
	_notify(tag, 1.8)


# ======================================================================
# Audio & HUD
# ======================================================================

func _build_sfx() -> void:
	_snd_swish = _make_tone(0.18, 880.0, 1320.0, 0.35)
	_snd_horn = _make_tone(0.45, 220.0, 224.0, 0.42)
	_snd_throw = _make_tone(0.10, 320.0, 180.0, 0.25)
	_sfx = AudioStreamPlayer.new()
	if AudioServer.get_bus_index(&"UI") >= 0:
		_sfx.bus = &"UI"
	add_child(_sfx)


func _make_tone(dur: float, f0: float, f1: float, gain: float) -> AudioStreamWAV:
	var n: int = int(SFX_RATE * dur)
	var data := PackedByteArray()
	data.resize(n * 2)
	var ph: float = 0.0
	for i in range(n):
		var u: float = float(i) / float(maxi(1, n))
		var freq: float = lerpf(f0, f1, u)
		ph += TAU * freq / float(SFX_RATE)
		var env: float = sin(PI * u) * gain
		var s: float = (sin(ph) * 0.7 + sin(ph * 1.5) * 0.3) * env
		data.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = SFX_RATE
	w.data = data
	return w


func _play_sfx(stream: AudioStreamWAV) -> void:
	if is_instance_valid(_sfx) and stream != null and DisplayServer.get_name() != "headless":
		_sfx.stream = stream
		_sfx.play()


func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.name = "BaySportsHUD"
	_hud.layer = 17
	add_child(_hud)

	# Scoreboard card (top-right)
	_score_card = PanelContainer.new()
	_score_card.anchor_left = 1.0
	_score_card.anchor_right = 1.0
	_score_card.offset_left = -410.0
	_score_card.offset_right = -20.0
	_score_card.offset_top = 64.0
	_score_card.offset_bottom = 128.0
	_score_card.visible = false
	_score_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ssb := StyleBoxFlat.new()
	ssb.bg_color = Color(0.05, 0.08, 0.06, 0.86)
	ssb.border_color = Color(0.98, 0.78, 0.16, 0.90)
	ssb.set_border_width_all(2)
	ssb.set_corner_radius_all(6)
	ssb.content_margin_left = 12.0
	ssb.content_margin_right = 12.0
	ssb.content_margin_top = 6.0
	ssb.content_margin_bottom = 6.0
	_score_card.add_theme_stylebox_override("panel", ssb)
	_hud.add_child(_score_card)
	var svb := VBoxContainer.new()
	svb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_score_card.add_child(svb)
	_score_title = Label.new()
	_score_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_score_title.add_theme_font_size_override("font_size", 16)
	_score_title.add_theme_color_override("font_color", Color(1.0, 0.84, 0.24))
	_score_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	svb.add_child(_score_title)
	_score_body = Label.new()
	_score_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_score_body.add_theme_font_size_override("font_size", 12)
	_score_body.add_theme_color_override("font_color", Color(0.92, 0.96, 0.94))
	_score_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	svb.add_child(_score_body)

	# Bottom-center Shot / Throw Power Meter
	_meter_panel = PanelContainer.new()
	_meter_panel.anchor_left = 0.5
	_meter_panel.anchor_right = 0.5
	_meter_panel.anchor_top = 1.0
	_meter_panel.anchor_bottom = 1.0
	_meter_panel.offset_left = -210.0
	_meter_panel.offset_right = 210.0
	_meter_panel.offset_top = -112.0
	_meter_panel.offset_bottom = -58.0
	_meter_panel.visible = false
	_meter_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_meter_panel.add_theme_stylebox_override("panel", ssb)
	_hud.add_child(_meter_panel)
	var mvb := VBoxContainer.new()
	mvb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_meter_panel.add_child(mvb)
	_meter_label = Label.new()
	_meter_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_meter_label.add_theme_font_size_override("font_size", 12)
	_meter_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mvb.add_child(_meter_label)
	_meter_bar = ProgressBar.new()
	_meter_bar.custom_minimum_size = Vector2(0.0, 14.0)
	_meter_bar.show_percentage = false
	_meter_bar.min_value = 0.0
	_meter_bar.max_value = 100.0
	_meter_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mvb.add_child(_meter_bar)
	# Visual green sweet-spot bracket (55%-75%) overlaid on the meter bar
	var sweet := ColorRect.new()
	sweet.color = Color(0.20, 0.98, 0.45, 0.38)
	sweet.anchor_left = 0.55
	sweet.anchor_right = 0.75
	sweet.anchor_top = 0.0
	sweet.anchor_bottom = 1.0
	sweet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_meter_bar.add_child(sweet)

	# Kiosk nearby prompt
	_kiosk_panel = PanelContainer.new()
	_kiosk_panel.anchor_left = 0.5
	_kiosk_panel.anchor_right = 0.5
	_kiosk_panel.anchor_top = 1.0
	_kiosk_panel.anchor_bottom = 1.0
	_kiosk_panel.offset_left = -260.0
	_kiosk_panel.offset_right = 260.0
	_kiosk_panel.offset_top = -172.0
	_kiosk_panel.offset_bottom = -132.0
	_kiosk_panel.visible = false
	_kiosk_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_kiosk_panel.add_theme_stylebox_override("panel", ssb)
	_hud.add_child(_kiosk_panel)
	_kiosk_label = Label.new()
	_kiosk_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_kiosk_label.add_theme_font_size_override("font_size", 15)
	_kiosk_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_kiosk_panel.add_child(_kiosk_label)

	# Bay Sports Menu [J]
	_menu_panel = PanelContainer.new()
	_menu_panel.set_anchors_preset(Control.PRESET_CENTER)
	_menu_panel.offset_left = -255.0
	_menu_panel.offset_right = 255.0
	_menu_panel.offset_top = -165.0
	_menu_panel.offset_bottom = 165.0
	_menu_panel.visible = false
	var msb := StyleBoxFlat.new()
	msb.bg_color = Color(0.05, 0.08, 0.09, 0.94)
	msb.border_color = Color(0.98, 0.78, 0.16, 0.92)
	msb.set_border_width_all(2)
	msb.set_corner_radius_all(10)
	msb.content_margin_left = 20.0
	msb.content_margin_right = 20.0
	msb.content_margin_top = 16.0
	msb.content_margin_bottom = 16.0
	_menu_panel.add_theme_stylebox_override("panel", msb)
	_hud.add_child(_menu_panel)
	var bvb := VBoxContainer.new()
	bvb.add_theme_constant_override("separation", 10)
	_menu_panel.add_child(bvb)
	var hdr := Label.new()
	hdr.text = "IRON BAY WATERFRONT SPORTS  [J]"
	hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hdr.add_theme_font_size_override("font_size", 20)
	hdr.add_theme_color_override("font_color", Color(1.0, 0.84, 0.22))
	bvb.add_child(hdr)
	var sub := Label.new()
	sub.text = "First-Person Mini-Games — Hold & Release LMB to Shoot / Throw!"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 12)
	bvb.add_child(sub)
	_add_btn(bvb, "CROWN 23 HOOPS  (Purple & Gold 60s Shootout — $50/pt)", start_hoops)
	_add_btn(bvb, "GREEN & GOLD GRIDIRON  (60s QB Target & Field Goal — $60/pt)", start_gridiron)
	_add_btn(bvb, "Exit Current Mini-Game / Return to Free Roam", func(): _end_minigame(false); _set_menu_open(false))
	_add_btn(bvb, "Close [J]", func(): _set_menu_open(false))


func _add_btn(parent: VBoxContainer, txt: String, cb: Callable) -> void:
	var btn := Button.new()
	btn.text = txt
	btn.custom_minimum_size = Vector2(0.0, 40.0)
	btn.pressed.connect(cb)
	parent.add_child(btn)


func _set_menu_open(open: bool) -> void:
	_menu_open = open
	if is_instance_valid(_menu_panel):
		_menu_panel.visible = open
	if open and DisplayServer.get_name() != "headless":
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func _mat(col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	return m


func _add_box(parent: Node3D, nm: String, sz: Vector3, pos: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.name = nm
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


func _add_solid_box(parent: Node3D, body: StaticBody3D, nm: String, sz: Vector3, pos: Vector3, mat: Material) -> void:
	_add_box(parent, nm, sz, pos, mat)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = sz
	cs.shape = bs
	cs.position = pos
	body.add_child(cs)


func _register_key(action_name: String, kc: Key) -> void:
	if not InputMap.has_action(action_name):
		InputMap.add_action(action_name)
		var ev := InputEventKey.new()
		ev.keycode = kc
		InputMap.action_add_event(action_name, ev)


func _notify(msg: String, dur: float = 3.0) -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null and bus.has_method("notify"):
		bus.call("notify", msg, dur)


func _read_json(path: String) -> Dictionary:
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	return parsed as Dictionary if parsed is Dictionary else {}
