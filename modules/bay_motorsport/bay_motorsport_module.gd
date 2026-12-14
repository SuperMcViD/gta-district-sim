## Iron Bay Motorsport v1.0.0 — 3 Dedicated Racetracks (Car Grand Prix, Motorcycle Superbike Circuit, & Plane Sky-Ring Air Race).
## Plug-in ActivityModule: zero frozen core edits, --disable-module=bay_motorsport safe.
extends "res://scripts/core/activity_module.gd"

const RaceCraftScript = preload("res://modules/bay_motorsport/race_craft.gd")
const VERSION: String = "1.0.0"
const INTERACT_ACTION: String = "world_interact"

# 1. Grand Prix Car Circuit (East Peninsula x = 365..525, z = -140..120)
const CAR_GATES: Array[Vector3] = [
	Vector3(388.0, 0.2, 60.0), Vector3(388.0, 0.2, -95.0),
	Vector3(445.0, 0.2, -120.0), Vector3(506.0, 0.2, -95.0),
	Vector3(506.0, 0.2, 10.0), Vector3(455.0, 0.2, 42.0),
	Vector3(506.0, 0.2, 95.0), Vector3(430.0, 0.2, 108.0),
]

# 2. Motorcycle Superbike & Jump Track (East-South Peninsula x = 365..515, z = 155..285)
const MOTO_GATES: Array[Vector3] = [
	Vector3(388.0, 0.2, 220.0), Vector3(388.0, 0.2, 172.0),
	Vector3(445.0, 0.2, 172.0), Vector3(498.0, 0.2, 188.0),
	Vector3(498.0, 0.2, 266.0), Vector3(440.0, 0.2, 272.0),
]

# 3. Plane / Flying EV Sky-Ring Air Race Course (High-altitude aerial rings over Iron Bay!)
const AIR_GATES: Array[Vector3] = [
	Vector3(160.0, 42.0, 296.0), Vector3(320.0, 68.0, 220.0),
	Vector3(340.0, 88.0, 40.0), Vector3(240.0, 105.0, -140.0),
	Vector3(24.0, 96.0, -250.0), Vector3(-110.0, 74.0, -90.0),
	Vector3(-90.0, 58.0, 120.0), Vector3(40.0, 44.0, 260.0),
]

const CAR_KIOSK := Vector3(374.0, 0.0, 60.0)
const MOTO_KIOSK := Vector3(374.0, 0.0, 220.0)
const AIR_KIOSK := Vector3(64.0, 0.0, 272.0)

var _root: Node = null
var _holder: Node3D = null
var _player: CharacterBody3D = null
var _bound: bool = false
var _paused: bool = false

var _craft_list: Array[CharacterBody3D] = []
var _active_craft: CharacterBody3D = null
var _near_action: Dictionary = {}

# Active race state
var _race_mode: String = ""            # "", "car", "moto", "air"
var _race_gates: Array[Vector3] = []
var _race_gate_idx: int = 0
var _race_lap: int = 1
var _race_laps_total: int = 2
var _race_time: float = 0.0
var _race_reward: int = 0
var _active_ring: MeshInstance3D = null
var _best_times: Dictionary = {}

var _hud: CanvasLayer = null
var _prompt_panel: PanelContainer = null
var _prompt_label: Label = null
var _race_card: PanelContainer = null
var _race_title: Label = null
var _race_body: Label = null


func _init() -> void:
	module_id = "bay_motorsport"
	display_name = "Iron Bay Motorsport"
	version = VERSION


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_build_hud()
	print("BayMotorsport v%s: module loaded (Car Grand Prix, Motorcycle Track, Sky-Ring Air Race)" % VERSION)


func register_world_nodes(root: Node) -> void:
	_root = root
	_bound = false
	_active_craft = null
	_craft_list.clear()
	_race_mode = ""
	call_deferred("_bind")


func _bind() -> void:
	if not is_inside_tree() or not is_instance_valid(_root):
		return
	_bound = true
	_player = null
	for n in get_tree().get_nodes_in_group("player"):
		if n is CharacterBody3D:
			_player = n as CharacterBody3D
			break
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null and bus.has_signal("pause_toggled") and not bus.is_connected("pause_toggled", _on_pause):
		bus.connect("pause_toggled", _on_pause)
	_build_racetracks()


func _on_pause(p: bool) -> void:
	_paused = p


func save_state() -> Dictionary:
	return {"best_times": _best_times.duplicate(true)}


func load_state(data: Dictionary) -> void:
	if data is Dictionary and data.has("best_times") and data["best_times"] is Dictionary:
		_best_times = (data["best_times"] as Dictionary).duplicate(true)


# ======================================================================
# 3 Dedicated Racetracks + Parked Race Cars & Superbikes
# ======================================================================

func _build_racetracks() -> void:
	if is_instance_valid(_holder):
		_holder.queue_free()
	_holder = Node3D.new()
	_holder.name = "IronBayMotorsportTracks"
	_root.add_child(_holder)

	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	_holder.add_child(body)

	var grass := _mat(Color(0.16, 0.34, 0.16), 0.90, 0.0)
	var asphalt := _mat(Color(0.14, 0.15, 0.17), 0.72, 0.0)
	var curb_red := _mat(Color(0.88, 0.12, 0.12), 0.65, 0.0)
	var curb_w := _mat(Color(0.95, 0.96, 0.96), 0.65, 0.0)
	var steel := _mat(Color(0.22, 0.24, 0.28), 0.40, 0.72)
	var gold_m := _emissive(Color(1.0, 0.80, 0.16), 3.4)
	var cyan_m := _emissive(Color(0.14, 0.94, 1.0), 3.4)
	var pink_m := _emissive(Color(1.0, 0.24, 0.76), 3.4)

	# 1. GRAND PRIX CAR CIRCUIT PENINSULA (x = 345..540, z = -150..135)
	_add_solid_box(_holder, body, "GPDeck", Vector3(195.0, 1.0, 285.0), Vector3(442.5, -0.5, -7.5), grass)
	_build_track_loop(_holder, CAR_GATES, 15.0, asphalt, curb_red, curb_w)
	# Start/Finish Overhead Gantry
	_add_box(_holder, "GantryL", Vector3(0.8, 7.5, 0.8), Vector3(379.0, 3.75, 60.0), steel)
	_add_box(_holder, "GantryR", Vector3(0.8, 7.5, 0.8), Vector3(397.0, 3.75, 60.0), steel)
	_add_box(_holder, "GantryTop", Vector3(19.0, 1.4, 1.4), Vector3(388.0, 7.4, 60.0), steel)
	_add_box(_holder, "GantryNeon", Vector3(18.0, 0.2, 1.5), Vector3(388.0, 6.7, 60.0), gold_m)
	_add_sign(_holder, "IRON BAY GRAND PRIX\nCAR RACETRACK [O] START (2 LAPS, +$2,500)", CAR_KIOSK + Vector3(0.0, 3.6, 0.0), Color(1.0, 0.82, 0.22), 42)
	_add_ring(_holder, CAR_KIOSK + Vector3(0.0, 0.12, 0.0), 1.4, gold_m)
	# 2 Parked Apex GT-R Race Cars ready to drive!
	_spawn_race_craft("racecar", "Apex GT-R Crimson", Vector3(384.0, 0.25, 72.0), PI, Color(0.88, 0.08, 0.12), Color(0.98, 0.98, 0.98))
	_spawn_race_craft("racecar", "Apex GT-R Electric Cyan", Vector3(392.0, 0.25, 72.0), PI, Color(0.08, 0.78, 0.95), Color(0.08, 0.09, 0.12))

	# 2. MOTORCYCLE SUPERBIKE & JUMP TRACK PENINSULA (x = 345..530, z = 148..300)
	_add_solid_box(_holder, body, "MotoDeck", Vector3(185.0, 1.0, 152.0), Vector3(437.5, -0.5, 224.0), grass)
	_build_track_loop(_holder, MOTO_GATES, 12.0, asphalt, pink_m, curb_w)
	# 2 Smooth Moto Launch Jump Ramps
	for ramp_pos in [Vector3(445.0, 0.65, 172.0), Vector3(440.0, 0.65, 272.0)]:
		var rmi := MeshInstance3D.new()
		var rbm := BoxMesh.new()
		rbm.size = Vector3(10.0, 0.35, 7.5)
		rmi.mesh = rbm
		rmi.material_override = steel
		rmi.position = ramp_pos
		rmi.rotation.z = 0.16
		rmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_holder.add_child(rmi)
		var rcs := CollisionShape3D.new()
		var rbs := BoxShape3D.new()
		rbs.size = rbm.size
		rcs.shape = rbs
		rcs.position = ramp_pos
		rcs.rotation.z = 0.16
		body.add_child(rcs)
	_add_sign(_holder, "IRON BAY MOTO CIRCUIT\nMOTORCYCLE TRACK [O] START (+$2,200)", MOTO_KIOSK + Vector3(0.0, 3.6, 0.0), Color(1.0, 0.32, 0.78), 42)
	_add_ring(_holder, MOTO_KIOSK + Vector3(0.0, 0.12, 0.0), 1.4, pink_m)
	# 3 Parked Superbikes ready to ride!
	_spawn_race_craft("motorcycle", "Viper RS-1000 Crimson", Vector3(384.0, 0.25, 232.0), PI, Color(0.90, 0.10, 0.14), Color(1.0, 0.80, 0.16))
	_spawn_race_craft("motorcycle", "Viper RS-1000 Cyber Cyan", Vector3(388.0, 0.25, 232.0), PI, Color(0.10, 0.12, 0.16), Color(0.12, 0.96, 1.0))
	_spawn_race_craft("motorcycle", "Viper RS-1000 Gold", Vector3(392.0, 0.25, 232.0), PI, Color(0.96, 0.76, 0.14), Color(0.32, 0.12, 0.56))

	# 3. SKY-RING AIR RACE COURSE (Visible glowing aerial hoops + Airport Start Kiosk)
	_add_sign(_holder, "IRON BAY SKY-RING AIR RACE\nPRESS [O] TO START (FLY JET OR AERO-EV, +$3,000)", AIR_KIOSK + Vector3(0.0, 3.8, 0.0), Color(0.16, 0.94, 1.0), 38)
	_add_ring(_holder, AIR_KIOSK + Vector3(0.0, 0.12, 0.0), 1.5, cyan_m)
	for ag in AIR_GATES:
		var sr := MeshInstance3D.new()
		var stm := TorusMesh.new()
		stm.inner_radius = 15.5
		stm.outer_radius = 17.0
		stm.rings = 24
		stm.ring_segments = 6
		sr.mesh = stm
		sr.material_override = cyan_m
		sr.position = ag
		sr.rotation.x = PI * 0.5
		sr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_holder.add_child(sr)

	# Dynamic gold active-checkpoint beacon ring
	_active_ring = MeshInstance3D.new()
	var atm := TorusMesh.new()
	atm.inner_radius = 6.2
	atm.outer_radius = 7.2
	atm.rings = 28
	atm.ring_segments = 6
	_active_ring.mesh = atm
	_active_ring.material_override = gold_m
	_active_ring.visible = false
	_active_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_holder.add_child(_active_ring)

	print("BayMotorsport v%s: built Car Grand Prix, Motorcycle Circuit, Sky-Ring Air Race, 2 GT-Rs & 3 Superbikes" % VERSION)


func _build_track_loop(parent: Node3D, pts: Array[Vector3], width: float, road_m: Material, c1: Material, c2: Material) -> void:
	for i in range(pts.size()):
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[(i + 1) % pts.size()]
		var d: Vector3 = b - a
		var length: float = Vector2(d.x, d.z).length()
		if length < 1.0:
			continue
		var mid: Vector3 = (a + b) * 0.5
		var yaw: float = atan2(d.x, d.z)
		var seg := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(width, 0.08, length + width * 0.65)
		seg.mesh = bm
		seg.material_override = road_m
		seg.position = Vector3(mid.x, 0.04, mid.z)
		seg.rotation.y = yaw
		seg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(seg)
		# Red/White apex curb markers at each corner
		var cm := MeshInstance3D.new()
		var cbm := BoxMesh.new()
		cbm.size = Vector3(width + 1.8, 0.14, 1.4)
		cm.mesh = cbm
		cm.material_override = c1 if i % 2 == 0 else c2
		cm.position = Vector3(a.x, 0.07, a.z)
		cm.rotation.y = yaw
		cm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(cm)


func _spawn_race_craft(kind: String, title: String, pos: Vector3, yaw: float, col: Color, acc: Color) -> void:
	var c: CharacterBody3D = RaceCraftScript.new() as CharacterBody3D
	c.position = pos
	_holder.add_child(c)
	c.call("setup", kind, title, col, acc, yaw)
	_craft_list.append(c)


# ======================================================================
# Race Logic & Input
# ======================================================================

func _start_race(mode: String) -> void:
	_race_mode = mode
	_race_gate_idx = 0
	_race_lap = 1
	_race_time = 0.0
	match mode:
		"car":
			_race_gates = CAR_GATES
			_race_laps_total = 2
			_race_reward = 2500
		"moto":
			_race_gates = MOTO_GATES
			_race_laps_total = 2
			_race_reward = 2200
		"air":
			_race_gates = AIR_GATES
			_race_laps_total = 1
			_race_reward = 3000
	_update_active_ring()
	_notify("%s RACE STARTED! Hit every golden checkpoint!" % mode.to_upper())


func _update_active_ring() -> void:
	if not is_instance_valid(_active_ring) or _race_gates.is_empty():
		return
	var g: Vector3 = _race_gates[_race_gate_idx]
	_active_ring.visible = true
	if _race_mode == "air":
		_active_ring.position = g
		_active_ring.rotation.x = PI * 0.5
		_active_ring.scale = Vector3.ONE * 2.4
	else:
		_active_ring.position = Vector3(g.x, 0.25, g.z)
		_active_ring.rotation.x = 0.0
		_active_ring.scale = Vector3.ONE


func _process(delta: float) -> void:
	if not _bound or _paused:
		return
	if not _race_mode.is_empty():
		_tick_race(delta)
	elif is_instance_valid(_race_card):
		_race_card.visible = false

	if not is_instance_valid(_player):
		return
	if is_instance_valid(_active_craft) and bool(_active_craft.call("is_occupied")):
		_set_prompt("")
		return
	_active_craft = null

	var actor: Node3D = _active_actor()
	if actor == null:
		return
	var apos: Vector3 = actor.global_position
	_near_action = {}
	if apos.distance_to(CAR_KIOSK) < 5.5:
		_near_action = {"kind": "race", "mode": "car", "label": "Start Car Grand Prix (2 Laps, +$2,500)"}
	elif apos.distance_to(MOTO_KIOSK) < 5.5:
		_near_action = {"kind": "race", "mode": "moto", "label": "Start Motorcycle Track Race (2 Laps, +$2,200)"}
	elif apos.distance_to(AIR_KIOSK) < 6.5:
		_near_action = {"kind": "race", "mode": "air", "label": "Start Sky-Ring Air Race (8 Rings, +$3,000)"}
	elif not (("in_vehicle" in _player) and bool(_player.get("in_vehicle"))):
		var best_d: float = 4.2
		for c in _craft_list:
			if is_instance_valid(c):
				var d: float = _player.global_position.distance_to(c.global_position)
				if d < best_d:
					best_d = d
					_near_action = {"kind": "craft", "craft": c, "label": "Ride / Drive %s" % str(c.get("display_name"))}

	if _near_action.is_empty():
		if _player.has_meta("world_interact_claimed") and str(_player.get_meta("world_interact_owner", "")) == "motorsport":
			_player.set_meta("world_interact_claimed", false)
		_set_prompt("")
	else:
		_player.set_meta("world_interact_claimed", true)
		_player.set_meta("world_interact_owner", "motorsport")
		_set_prompt("[O]  %s" % str(_near_action["label"]))


func _tick_race(delta: float) -> void:
	_race_time += delta
	var actor: Node3D = _active_actor()
	if actor == null:
		return
	var tgt: Vector3 = _race_gates[_race_gate_idx]
	var hit_r: float = 20.0 if _race_mode == "air" else 11.5
	var dist: float = actor.global_position.distance_to(tgt) if _race_mode == "air" else Vector2(actor.global_position.x - tgt.x, actor.global_position.z - tgt.z).length()
	if dist <= hit_r:
		_race_gate_idx += 1
		if _race_gate_idx >= _race_gates.size():
			_race_gate_idx = 0
			_race_lap += 1
			if _race_lap > _race_laps_total:
				_finish_race()
				return
			_notify("LAP %d / %d!" % [_race_lap, _race_laps_total])
		_update_active_ring()
	if is_instance_valid(_race_card):
		_race_card.visible = true
		var title_s: String = "GRAND PRIX" if _race_mode == "car" else ("MOTO CIRCUIT" if _race_mode == "moto" else "SKY-RING AIR RACE")
		_race_title.text = "%s  —  LAP %d/%d  |  GATE %d/%d" % [title_s, _race_lap, _race_laps_total, _race_gate_idx + 1, _race_gates.size()]
		var alt_s: String = "  |  ALT %dm" % int(round(tgt.y)) if _race_mode == "air" else ""
		_race_body.text = "TIME: %.1fs  |  NEXT: %dm%s" % [_race_time, int(round(dist)), alt_s]


func _finish_race() -> void:
	var mode: String = _race_mode
	var final_t: float = _race_time
	var reward: int = _race_reward
	_race_mode = ""
	if is_instance_valid(_active_ring):
		_active_ring.visible = false
	var prev_best: float = float(_best_times.get(mode, 9999.0))
	if final_t < prev_best:
		_best_times[mode] = final_t
	var sm: Node = get_node_or_null("/root/SaveManager")
	if sm != null and sm.has_method("add_cash"):
		sm.call("add_cash", reward)
		sm.call("save_game")
	_notify("%s RACE FINISHED in %.1fs! +$%d!" % [mode.to_upper(), final_t, reward])


func _unhandled_input(event: InputEvent) -> void:
	if not _bound or _paused:
		return
	if InputMap.has_action(INTERACT_ACTION) and event.is_action_pressed(INTERACT_ACTION):
		if is_instance_valid(_active_craft) and bool(_active_craft.call("is_occupied")):
			_active_craft.call("dismount")
			_active_craft = null
			get_viewport().set_input_as_handled()
			return
		if _near_action.is_empty():
			return
		if str(_near_action["kind"]) == "race":
			_start_race(str(_near_action["mode"]))
		elif str(_near_action["kind"]) == "craft":
			var c: CharacterBody3D = _near_action["craft"] as CharacterBody3D
			if is_instance_valid(c) and is_instance_valid(_player):
				c.call("board", _player)
				_active_craft = c
		get_viewport().set_input_as_handled()


func _active_actor() -> Node3D:
	var v: Node3D = get_tree().get_first_node_in_group("player_vehicle") as Node3D
	return v if v != null else _player


func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.name = "BayMotorsportHUD"
	_hud.layer = 19
	add_child(_hud)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.06, 0.11, 0.88)
	sb.border_color = Color(1.0, 0.80, 0.18, 0.90)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 14.0
	sb.content_margin_right = 14.0
	sb.content_margin_top = 6.0
	sb.content_margin_bottom = 6.0

	_prompt_panel = PanelContainer.new()
	_prompt_panel.anchor_left = 0.5
	_prompt_panel.anchor_right = 0.5
	_prompt_panel.anchor_top = 1.0
	_prompt_panel.anchor_bottom = 1.0
	_prompt_panel.offset_left = -255.0
	_prompt_panel.offset_right = 255.0
	_prompt_panel.offset_top = -172.0
	_prompt_panel.offset_bottom = -132.0
	_prompt_panel.visible = false
	_prompt_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt_panel.add_theme_stylebox_override("panel", sb)
	_hud.add_child(_prompt_panel)
	_prompt_label = Label.new()
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_label.add_theme_font_size_override("font_size", 15)
	_prompt_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt_panel.add_child(_prompt_label)

	_race_card = PanelContainer.new()
	_race_card.anchor_left = 1.0
	_race_card.anchor_right = 1.0
	_race_card.offset_left = -430.0
	_race_card.offset_right = -20.0
	_race_card.offset_top = 64.0
	_race_card.offset_bottom = 126.0
	_race_card.visible = false
	_race_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_race_card.add_theme_stylebox_override("panel", sb)
	_hud.add_child(_race_card)
	var vb := VBoxContainer.new()
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_race_card.add_child(vb)
	_race_title = Label.new()
	_race_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_race_title.add_theme_font_size_override("font_size", 15)
	_race_title.add_theme_color_override("font_color", Color(1.0, 0.84, 0.24))
	_race_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(_race_title)
	_race_body = Label.new()
	_race_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_race_body.add_theme_font_size_override("font_size", 13)
	_race_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(_race_body)


func _set_prompt(txt: String) -> void:
	if not is_instance_valid(_prompt_panel):
		return
	_prompt_panel.visible = not txt.is_empty()
	if not txt.is_empty():
		_prompt_label.text = txt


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


func _add_ring(parent: Node3D, pos: Vector3, r: float, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = r - 0.16
	tm.outer_radius = r
	tm.rings = 24
	tm.ring_segments = 6
	mi.mesh = tm
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


func _add_sign(parent: Node3D, txt: String, pos: Vector3, col: Color, fsize: int) -> void:
	var lbl := Label3D.new()
	lbl.text = txt
	lbl.font_size = fsize
	lbl.outline_size = 12
	lbl.modulate = col
	lbl.position = pos
	lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	parent.add_child(lbl)


func _notify(msg: String) -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null and bus.has_method("notify"):
		bus.call("notify", msg, 3.2)
