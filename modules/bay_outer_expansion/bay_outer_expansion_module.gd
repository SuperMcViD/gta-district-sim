## Iron Bay Outer-District Expansion v1.0.0.
## Plug-in ActivityModule: zero frozen core edits, --disable-module=bay_outer_expansion & F9 safe.
## Delivers all 3 Megamap Outer-District pillars in one modular package:
##   1. 5 Outer-District Missions (Area-52 Black-Box Heist, Interstate 7.5km Cannonball Run,
##      Mega-Harbor Container Sweep, Pinecrest Summit Drop, Palm Isles Smuggler Intercept)
##   2. Megamap Interstate Highway Police Pursuits (3 kinematic road-hugging patrol interceptors,
##      flashing lightbars, dynamic 2*+ highway roadblocks & spike strips, scaled escape bounties)
##   3. 4 Enterable Outer-District Interiors (Area-52 Classified Vault, Pinecrest Alpine Lodge,
##      Palm Isles Lighthouse Suite, South Coast Neon Arcade — enter/interact with [B])
## Hotkey: [=] = Open Outer-District Ops Board (missions, interior warps, Interstate Chase launch).
extends "res://scripts/core/activity_module.gd"

const InteriorsBuilderScript = preload("res://modules/bay_outer_expansion/outer_interiors_builder.gd")
const AirCraftBuilderScript = preload("res://modules/bay_outer_expansion/outer_vehicles_and_air.gd")
const VERSION: String = "1.2.0"
const MANIFEST_PATH: String = "res://modules/bay_outer_expansion/module.json"
const MENU_ACTION: String = "outer_ops_menu"
const DOOR_ACTION: String = "building_interact"
const SFX_RATE: int = 22050

const HIGHWAY_UNIT_COUNT: int = 3
const HIGHWAY_SIGHTLINE_M: float = 78.0
const HIGHWAY_EVADE_SEC: float = 14.0

const CANNONBALL_GATES: Array[Vector3] = [
	Vector3(140.0, 0.3, -460.0),
	Vector3(-560.0, 0.3, -620.0),
	Vector3(-680.0, 0.3, -60.0),
	Vector3(-560.0, 0.3, 640.0),
	Vector3(-325.0, 0.8, 640.0),
	Vector3(140.0, 0.3, 640.0),
	Vector3(740.0, 0.3, 680.0),
	Vector3(780.0, 0.3, -620.0),
]

const PINECREST_DROPS: Array[Vector3] = [
	Vector3(520.0, 0.3, -620.0),
	Vector3(760.0, 0.3, -620.0),
	Vector3(1040.0, 0.3, -620.0),
	Vector3(920.0, 54.5, -830.0),
]

const PALM_GATES: Array[Vector3] = [
	Vector3(-560.0, 0.3, 640.0),
	Vector3(-760.0, 0.8, 580.0),
	Vector3(-940.0, 0.3, 520.0),
	Vector3(-860.0, 0.3, 880.0),
	Vector3(-325.0, 0.8, 640.0),
]

const HARBOR_BEACONS: Array[Vector3] = [
	Vector3(740.0, 0.3, 620.0),
	Vector3(740.0, 0.3, 800.0),
	Vector3(740.0, 0.3, 980.0),
]

const PALM_BOAT_GATES: Array[Vector3] = [
	Vector3(-420.0, 0.8, 820.0),
	Vector3(-680.0, 0.8, 1020.0),
	Vector3(-1020.0, 0.8, 920.0),
	Vector3(-1120.0, 0.8, 520.0),
	Vector3(-760.0, 0.8, 340.0),
	Vector3(-325.0, 0.8, 560.0),
]

const HARBOR_BOAT_GATES: Array[Vector3] = [
	Vector3(1265.0, 0.8, 620.0),
	Vector3(1290.0, 0.8, 940.0),
	Vector3(1060.0, 0.8, 1180.0),
	Vector3(620.0, 0.8, 1140.0),
	Vector3(1220.0, 0.8, 500.0),
]

const SAUCER_PAD_POS := Vector3(-535.0, 0.9, -572.0)
const SKY_HELIPAD_POS := Vector3(110.0, 56.0, -90.0)

const PINECREST_RALLY_GATES: Array[Vector3] = [
	Vector3(560.0, 0.3, -620.0),
	Vector3(860.0, 0.3, -620.0),
	Vector3(1080.0, 0.3, -620.0),
	Vector3(1060.0, 0.3, -980.0),
	Vector3(640.0, 0.3, -960.0),
	Vector3(460.0, 0.3, -620.0),
]

const REDROCK_DUEL_GATES: Array[Vector3] = [
	Vector3(-420.0, 0.3, -620.0),
	Vector3(-720.0, 0.3, -620.0),
	Vector3(-740.0, 0.3, -840.0),
	Vector3(-340.0, 0.3, -840.0),
	Vector3(-240.0, 0.3, -620.0),
	Vector3(-560.0, 0.3, -620.0),
]

const AREA52_STAGE1_POS := Vector3(-560.0, 0.3, -605.0)
const AREA52_EXTRACT_POS := Vector3(-310.0, 0.3, -700.0)
const MT_IRON_SUMMIT_POS := Vector3(920.0, 55.2, -830.0)
const NORTH_INTERSTATE_START := Vector3(140.0, 0.8, -460.0)

var _cfg: Dictionary = {}
var _root: Node = null
var _player: CharacterBody3D = null
var _arsenal: Node = null
var _police: Node = null
var _wanted_controller: Node = null
var _enemy_script: Script = null
var _bound: bool = false
var _paused: bool = false
var _in_vehicle: bool = false
var _rng := RandomNumberGenerator.new()

# Pillar 1: Outer Interiors
var _doors_holder: Node3D = null
var _interiors_holder: Node3D = null
var _entries: Dictionary = {}
var _anim_nodes: Array[Node3D] = []
var _inside_id: String = ""
var _return_pos: Vector3 = Vector3.ZERO
var _near_action: Dictionary = {}
var _transitioning: bool = false
var _ring_t: float = 0.0
var _station_cds: Dictionary = {}      # action_key -> remaining cooldown sec

# Pillar 2: Outer-District Missions
var _mission_holder: Node3D = null
var _active_mission: String = ""       # "", "area52_heist", "cannonball", "harbor_sweep", "pinecrest_drop", "palm_intercept"
var _mission_stage: int = 0
var _mission_timer: float = 0.0
var _mission_enemies: Array[Node3D] = []
var _mission_hostiles_left: int = 0
var _beacon: Node3D = null
var _beacon_ring: MeshInstance3D = null
var _missions_completed: int = 0

# Pillar 3: Megamap Interstate Highway Patrol
var _patrol_holder: Node3D = null
var _patrol_units: Array[Dictionary] = []   # {node, light_r, light_b, vel, flank}
var _roadblock: Node3D = null
var _roadblock_pos: Vector3 = Vector3.ZERO
var _roadblock_active: bool = false
var _roadblock_triggered: bool = false
var _roadblock_cd: float = 0.0
var _wanted_level: int = 0
var _hwy_pursuit_active: bool = false
var _hwy_evade_timer: float = 0.0
var _hwy_bounty_paid: bool = false
var _flash_t: float = 0.0
var _lookup_t: float = 0.0
var _last_actor_pos: Vector3 = Vector3.ZERO
var _est_actor_vel: Vector3 = Vector3.ZERO
var _have_actor_pos: bool = false
var _hwy_escapes: int = 0

# Pillar 4 (v1.1.0): Area-52 Flyable Prototype Saucer & 3*+ Police Air-Support Chopper
var _air_holder: Node3D = null
var _saucer: Dictionary = {}
var _chopper: Dictionary = {}
var _water_races_won: int = 0
var _rival_racers: Array[Dictionary] = []  # {node, gate_idx, spd, finished, flank}
var _rivals_finished: int = 0
var _rival_wins: int = 0

# Audio & HUD
var _sfx: AudioStreamPlayer = null
var _snd_chime: AudioStreamWAV = null
var _snd_siren: AudioStreamWAV = null
var _hud: CanvasLayer = null
var _menu_panel: PanelContainer = null
var _menu_open: bool = false
var _prompt_panel: PanelContainer = null
var _prompt_label: Label = null
var _room_banner: Label = null
var _status_card: PanelContainer = null
var _status_title: Label = null
var _status_body: Label = null
var _pursuit_banner: Label = null
var _fade_rect: ColorRect = null


func _init() -> void:
	module_id = "bay_outer_expansion"
	display_name = "Iron Bay Outer-District Expansion"
	version = VERSION


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_rng.randomize()
	var manifest: Dictionary = _read_json(MANIFEST_PATH)
	_cfg = manifest.get("settings", {})
	if not InputMap.has_action(MENU_ACTION):
		InputMap.add_action(MENU_ACTION)
		var ev := InputEventKey.new()
		ev.keycode = KEY_EQUAL
		InputMap.action_add_event(MENU_ACTION, ev)
	if ResourceLoader.exists("res://modules/street_missions/sm_enemy.gd"):
		_enemy_script = load("res://modules/street_missions/sm_enemy.gd") as Script
	_build_sfx()
	_build_hud()
	print("BayOuterExpansion v%s: module loaded (= = Outer Ops Board, B = 4 Outer Interiors, Highway Patrol active)" % VERSION)


func _exit_tree() -> void:
	if is_instance_valid(_sfx):
		_sfx.stop()
		_sfx.stream = null


func register_world_nodes(root: Node) -> void:
	_root = root
	_bound = false
	_inside_id = ""
	_clear_mission()
	_end_highway_pursuit(false)
	call_deferred("_bind")


func _bind() -> void:
	if not is_inside_tree() or not is_instance_valid(_root):
		return
	_bound = true
	_find_refs()
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null:
		_connect(bus, "pause_toggled", _on_pause)
		_connect(bus, "player_entered_vehicle", func(_v): _in_vehicle = true)
		_connect(bus, "player_exited_vehicle", func(_v): _in_vehicle = false)
		_connect(bus, "wanted_level_changed", _on_wanted_changed)
	_build_outer_interiors()
	_build_highway_patrol_pool()
	_build_saucer_and_chopper()


func _connect(src: Node, sig: String, cb: Callable) -> void:
	if src.has_signal(sig) and not src.is_connected(sig, cb):
		src.connect(sig, cb)


func _on_pause(p: bool) -> void:
	_paused = bool(p)
	if _paused and _menu_open:
		_set_menu_open(false)


func _on_wanted_changed(new_level: int, _extra: Variant = null) -> void:
	_wanted_level = int(new_level)


func _find_refs() -> void:
	var tree: SceneTree = get_tree()
	_player = null
	for n in tree.get_nodes_in_group("player"):
		if n is CharacterBody3D:
			_player = n as CharacterBody3D
			break
	_wanted_controller = tree.get_first_node_in_group("wanted_controller")
	if _wanted_controller == null and tree.current_scene != null:
		_wanted_controller = tree.current_scene.find_child("WantedController", true, false)
	var reg: Node = get_node_or_null("/root/ModuleRegistry")
	if reg != null and reg.has_method("get_module"):
		_arsenal = reg.call("get_module", "arsenal") as Node
		_police = reg.call("get_module", "police_v2") as Node


func save_state() -> Dictionary:
	return {
		"outer_missions_completed": _missions_completed,
		"highway_escapes": _hwy_escapes,
		"water_races_won": _water_races_won,
		"rival_race_wins": _rival_wins,
	}


func load_state(data: Dictionary) -> void:
	if data is Dictionary:
		_missions_completed = int(data.get("outer_missions_completed", 0))
		_hwy_escapes = int(data.get("highway_escapes", 0))
		_water_races_won = int(data.get("water_races_won", 0))
		_rival_wins = int(data.get("rival_race_wins", 0))


# ======================================================================
# World Construction: 4 Outer Interiors + 3 Highway Patrol Interceptors
# ======================================================================

func _build_outer_interiors() -> void:
	if is_instance_valid(_doors_holder):
		_doors_holder.queue_free()
	if is_instance_valid(_interiors_holder):
		_interiors_holder.queue_free()
	_entries.clear()
	_anim_nodes.clear()

	_doors_holder = Node3D.new()
	_doors_holder.name = "OuterDistrictDoors"
	_root.add_child(_doors_holder)

	_interiors_holder = Node3D.new()
	_interiors_holder.name = "OuterDistrictInteriors"
	_root.add_child(_interiors_holder)

	var builder: RefCounted = InteriorsBuilderScript.new()
	var base_y: float = float(_cfg.get("interior_base_y", 310.0))
	var res: Dictionary = builder.call("build_all", _doors_holder, _interiors_holder, base_y)
	_entries = res.get("entries", {}) as Dictionary
	var anims: Variant = res.get("anim_nodes", [])
	if anims is Array:
		for a in (anims as Array):
			if a is Node3D:
				_anim_nodes.append(a as Node3D)
	print("BayOuterExpansion v%s: built %d enterable outer-district interiors" % [VERSION, _entries.size()])


func _build_highway_patrol_pool() -> void:
	if is_instance_valid(_patrol_holder):
		_patrol_holder.queue_free()
	_patrol_units.clear()
	_patrol_holder = Node3D.new()
	_patrol_holder.name = "InterstateHighwayPatrol"
	_root.add_child(_patrol_holder)

	var body_dark := _mat(Color(0.03, 0.035, 0.05), 0.18, 0.68)
	body_dark.clearcoat_enabled = true
	body_dark.clearcoat = 1.0
	body_dark.clearcoat_roughness = 0.03
	var body_white := _mat(Color(0.93, 0.94, 0.96), 0.20, 0.22)
	body_white.clearcoat_enabled = true
	body_white.clearcoat = 1.0
	body_white.clearcoat_roughness = 0.04
	var glass_m := _mat(Color(0.03, 0.05, 0.08), 0.06, 0.40)
	var head_m := _emissive(Color(1.0, 0.98, 0.88), 3.4)
	var tail_m := _emissive(Color(1.0, 0.14, 0.12), 2.8)
	var tire_m := _mat(Color(0.05, 0.05, 0.055), 0.92, 0.0)
	var rim_m := _mat(Color(0.20, 0.22, 0.25), 0.24, 0.86)
	var cruiser_ps: PackedScene = load("res://assets/models/vehicles/CarConcept.glb") as PackedScene if ResourceLoader.exists("res://assets/models/vehicles/CarConcept.glb") else null

	for i in range(HIGHWAY_UNIT_COUNT):
		var unit := Node3D.new()
		unit.name = "HighwayInterceptor_%02d" % i
		unit.visible = false
		unit.position = Vector3(0.0, -80.0, 0.0)
		_patrol_holder.add_child(unit)

		_mount_patrol_cruiser_mesh(unit, cruiser_ps, body_dark, body_white, glass_m, head_m, tail_m, tire_m, rim_m)
		_add_box(unit, "PushBar", Vector3(1.52, 0.36, 0.16), Vector3(0.0, 0.50, 2.28), body_dark)

		var red_m := _emissive(Color(1.0, 0.14, 0.16), 5.5)
		var blue_m := _emissive(Color(0.14, 0.45, 1.0), 5.5)
		var lr := _add_box_ret(unit, "LightR", Vector3(0.56, 0.12, 0.24), Vector3(-0.30, 1.44, -0.06), red_m)
		var lb := _add_box_ret(unit, "LightB", Vector3(0.56, 0.12, 0.24), Vector3(0.30, 1.44, -0.06), blue_m)

		var flank: float = -6.5 if i == 0 else (6.5 if i == 1 else 0.0)
		_patrol_units.append({
			"node": unit,
			"light_r": lr,
			"light_b": lb,
			"red_m": red_m,
			"blue_m": blue_m,
			"vel": Vector3.ZERO,
			"flank": flank,
		})

	# Pre-built reusable Highway Roadblock + Spike Strip (hidden until 2*+ outer chase)
	_roadblock = Node3D.new()
	_roadblock.name = "InterstateRoadblock"
	_roadblock.visible = false
	_roadblock.position = Vector3(0.0, -90.0, 0.0)
	_patrol_holder.add_child(_roadblock)

	var cone_m := _emissive(Color(1.0, 0.46, 0.08), 3.0)
	var spike_m := _emissive(Color(1.0, 0.84, 0.14), 3.8)
	for sx in [-5.8, 5.8]:
		var blk := Node3D.new()
		blk.position = Vector3(float(sx), 0.0, 0.0)
		blk.rotation.y = (PI * 0.5 - 0.38) if sx < 0.0 else (-PI * 0.5 + 0.38)
		_roadblock.add_child(blk)
		_mount_patrol_cruiser_mesh(blk, cruiser_ps, body_dark, body_white, glass_m, head_m, tail_m, tire_m, rim_m)
		_add_box(blk, "CruiserBar", Vector3(1.14, 0.12, 0.24), Vector3(0.0, 1.44, -0.06), _emissive(Color(0.18, 0.55, 1.0), 4.5))
	for cx in [-3.2, -1.6, 1.6, 3.2]:
		_add_box(_roadblock, "Cone", Vector3(0.45, 0.85, 0.45), Vector3(float(cx), 0.42, 2.4), cone_m)
	_add_box(_roadblock, "SpikeStrip", Vector3(7.4, 0.12, 0.55), Vector3(0.0, 0.08, 0.0), spike_m)
	var rb_lbl := Label3D.new()
	rb_lbl.text = "INTERSTATE PATROL ROADBLOCK — SPIKE STRIP!"
	rb_lbl.font_size = 44
	rb_lbl.outline_size = 12
	rb_lbl.modulate = Color(1.0, 0.34, 0.24)
	rb_lbl.position = Vector3(0.0, 4.2, 0.0)
	rb_lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	_roadblock.add_child(rb_lbl)


func _mount_patrol_cruiser_mesh(parent: Node3D, cruiser_ps: PackedScene, body_dark: Material, body_white: Material, glass_m: Material, head_m: Material, tail_m: Material, tire_m: Material, rim_m: Material) -> void:
	if cruiser_ps != null:
		var model: Node3D = cruiser_ps.instantiate() as Node3D
		if model != null:
			model.scale = Vector3(0.98, 0.98, 0.98)
			model.position = Vector3(0.0, 0.0, 0.0)
			parent.add_child(model)
			for nd in model.find_children("*", "Node3D", true, false):
				var nd_nm: String = str(nd.name).to_lower()
				if nd_nm.begins_with("wheel") or nd_nm.begins_with("axle"):
					(nd as Node3D).visible = false
			for mi in model.find_children("*", "MeshInstance3D", true, false):
				var m := mi as MeshInstance3D
				var nm: String = m.name.to_lower()
				var in_wheel: bool = false
				var pcur: Node = m.get_parent()
				while pcur != null and pcur != model:
					var pnm: String = str(pcur.name).to_lower()
					if pnm.begins_with("wheel") or pnm.begins_with("axle"):
						in_wheel = true
						break
					pcur = pcur.get_parent()
				if in_wheel or nm.contains("wheel") or nm.contains("tire") or nm.contains("rim") or nm.contains("axle") or nm.begins_with("interior") or nm.begins_with("engine"):
					m.visible = false
					continue
				if nm.contains("glass") or nm.contains("window") or nm.contains("windshield"):
					m.material_override = glass_m
					m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				elif nm.contains("headlight"):
					m.material_override = head_m
				elif nm.contains("taillight") or nm.contains("turnsignal"):
					m.material_override = tail_m
				elif nm.contains("door") or nm.contains("roofpanel"):
					m.material_override = body_white
				else:
					m.material_override = body_dark
				m.visibility_range_end = 260.0
	else:
		_add_box(parent, "Chassis", Vector3(1.94, 0.72, 4.45), Vector3(0.0, 0.60, 0.0), body_dark)
		_add_box(parent, "DoorsWhite", Vector3(1.98, 0.58, 1.95), Vector3(0.0, 0.64, -0.05), body_white)
		_add_box(parent, "Cabin", Vector3(1.68, 0.56, 2.05), Vector3(0.0, 1.16, -0.15), glass_m)

	# 4 properly aligned upright rubber + steel pursuit wheels (cylinder axis along X via Z=90 deg)
	var tire_cyl := CylinderMesh.new()
	tire_cyl.top_radius = 0.36
	tire_cyl.bottom_radius = 0.36
	tire_cyl.height = 0.24
	tire_cyl.radial_segments = 18
	var rim_cyl := CylinderMesh.new()
	rim_cyl.top_radius = 0.22
	rim_cyl.bottom_radius = 0.22
	rim_cyl.height = 0.255
	rim_cyl.radial_segments = 14
	for wpos in [Vector3(-0.88, 0.36, 1.40), Vector3(0.88, 0.36, 1.40), Vector3(-0.88, 0.36, -1.26), Vector3(0.88, 0.36, -1.26)]:
		var tm := MeshInstance3D.new()
		tm.mesh = tire_cyl
		tm.material_override = tire_m
		tm.position = wpos
		tm.rotation_degrees = Vector3(0.0, 0.0, 90.0)
		tm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		tm.visibility_range_end = 220.0
		parent.add_child(tm)
		var rm := MeshInstance3D.new()
		rm.mesh = rim_cyl
		rm.material_override = rim_m
		rm.position = wpos
		rm.rotation_degrees = Vector3(0.0, 0.0, 90.0)
		rm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		rm.visibility_range_end = 220.0
		parent.add_child(rm)


# ======================================================================
# Input
# ======================================================================

func _unhandled_input(event: InputEvent) -> void:
	if not _bound or _paused:
		return
	if event.is_action_pressed(MENU_ACTION):
		if not _near_action.is_empty() and not InputMap.has_action(DOOR_ACTION):
			_execute_near_action()
		else:
			_set_menu_open(not _menu_open)
		get_viewport().set_input_as_handled()
		return
	if InputMap.has_action(DOOR_ACTION) and event.is_action_pressed(DOOR_ACTION):
		if bool(_saucer.get("occupied", false)):
			_exit_saucer()
			get_viewport().set_input_as_handled()
			return
		if not _in_vehicle and not _transitioning and not _near_action.is_empty():
			_execute_near_action()
			get_viewport().set_input_as_handled()


# ======================================================================
# Per-Frame Update
# ======================================================================

func _process(delta: float) -> void:
	if not _bound or _paused:
		return

	_ring_t += delta
	for k in _station_cds.keys():
		_station_cds[k] = maxf(0.0, float(_station_cds[k]) - delta)

	# Animate pulsing outer doors & interior centerpiece props
	var pulse: float = 2.4 + 1.0 * sin(_ring_t * 3.0)
	for ent in _entries.values():
		var rm: StandardMaterial3D = ent["ring_mat"] as StandardMaterial3D
		if rm != null:
			rm.emission_energy_multiplier = pulse
	for an in _anim_nodes:
		if is_instance_valid(an):
			an.rotation.y += delta * 1.15

	_tick_interiors_proximity()
	_tick_saucer(delta)
	_tick_mission(delta)
	_tick_highway_patrol(delta)
	_tick_police_chopper(delta)


# ======================================================================
# Pillar 1: Outer-District Interiors Logic
# ======================================================================

func _tick_interiors_proximity() -> void:
	if is_instance_valid(_room_banner):
		_room_banner.visible = not _inside_id.is_empty()
	if not is_instance_valid(_player) or _in_vehicle or _transitioning:
		_near_action = {}
		_set_prompt("")
		return

	var ppos: Vector3 = _player.global_position
	var radius: float = float(_cfg.get("interact_radius_m", 3.8))
	_near_action = {}

	if not _inside_id.is_empty():
		var ent: Dictionary = _entries.get(_inside_id, {}) as Dictionary
		if not ent.is_empty():
			var best_d: float = radius
			for st in ent["stations"]:
				var sp: Vector3 = st["pos"] as Vector3
				var dist: float = Vector2(ppos.x - sp.x, ppos.z - sp.z).length()
				if dist < best_d:
					best_d = dist
					_near_action = {"mode": "station", "entry": ent, "station": st}
			if not _near_action.is_empty():
				var st_d: Dictionary = _near_action["station"] as Dictionary
				_set_prompt(str(st_d.get("label", "[B] Interact")))
			else:
				_set_prompt("")
		return

	var best_door_d: float = radius
	for ent in _entries.values():
		var dp: Vector3 = ent["door_pos"] as Vector3
		var dist: float = Vector2(ppos.x - dp.x, ppos.z - dp.z).length()
		if absf(ppos.y - dp.y) < 4.5 and dist < best_door_d:
			best_door_d = dist
			_near_action = {"mode": "door", "entry": ent}
	if _near_action.is_empty() and _saucer.has("root") and not bool(_saucer.get("occupied", false)):
		var snode: Node3D = _saucer["root"] as Node3D
		if is_instance_valid(snode) and ppos.distance_to(snode.global_position) < 6.0:
			_near_action = {"mode": "saucer"}
	if not _near_action.is_empty():
		var mode: String = str(_near_action.get("mode", ""))
		var key_hint: String = "B" if InputMap.has_action(DOOR_ACTION) else "="
		if mode == "saucer":
			_set_prompt("[%s]  Pilot Area-52 Prototype Saucer (WASD + Space/I + Shift)" % key_hint)
		else:
			var e: Dictionary = _near_action["entry"] as Dictionary
			_set_prompt("[%s]  Enter %s (%s)" % [key_hint, str(e["name"]), str(e["district"])])
	else:
		_set_prompt("")


func _execute_near_action() -> void:
	var mode: String = str(_near_action.get("mode", ""))
	if mode == "saucer":
		pilot_area52_saucer()
		return
	var ent: Dictionary = _near_action.get("entry", {}) as Dictionary
	if ent.is_empty():
		return
	if mode == "door":
		_enter_outer_interior(ent)
	elif mode == "station":
		var st: Dictionary = _near_action["station"] as Dictionary
		_run_station_action(ent, str(st.get("action", "")))


func _enter_outer_interior(ent: Dictionary) -> void:
	_return_pos = ent["door_exit_pos"] as Vector3
	_inside_id = str(ent["id"])
	if is_instance_valid(_room_banner):
		_room_banner.text = "%s  —  %s" % [str(ent["name"]).to_upper(), str(ent["subtitle"])]
	_play_sfx(_snd_chime)
	_teleport_with_fade(ent["spawn_pos"] as Vector3, "Entered %s" % str(ent["name"]))


func _exit_outer_interior(ent: Dictionary) -> void:
	var dst: Vector3 = _return_pos if _return_pos.length_squared() > 0.1 else (ent["door_exit_pos"] as Vector3)
	_inside_id = ""
	_teleport_with_fade(dst, "Exited %s" % str(ent["name"]))


func warp_to_outer_interior(oid: String) -> void:
	_set_menu_open(false)
	var ent: Dictionary = _entries.get(oid, {}) as Dictionary
	if ent.is_empty():
		return
	_ensure_on_foot()
	_enter_outer_interior(ent)


func _run_station_action(ent: Dictionary, act: String) -> void:
	match act:
		"exit":
			_exit_outer_interior(ent)
		"vault_intel":
			if float(_station_cds.get("vault_intel", 0.0)) > 0.0:
				_notify("Intel link cooling down (%ds left)." % int(ceil(float(_station_cds["vault_intel"]))))
				return
			_station_cds["vault_intel"] = 90.0
			_award_cash(1200)
			_play_sfx(_snd_chime)
			_notify("AREA-52 CLASSIFIED INTEL UPLOADED! +$1,200", 3.6)
		"vault_armory":
			if is_instance_valid(_arsenal) and _arsenal.has_method("refill_ammo"):
				_arsenal.call("refill_ammo")
			if is_instance_valid(_police):
				if _police.has_method("heal_player"):
					_police.call("heal_player", 100.0)
				if _police.has_method("add_armor"):
					_police.call("add_armor", 100.0)
			_play_sfx(_snd_chime)
			_notify("PROTOTYPE ARMORY: 100% Tactical Armor + Max Weapon Ammo!", 3.2)
		"lodge_rest":
			if is_instance_valid(_police) and _police.has_method("heal_player"):
				_police.call("heal_player", 100.0)
			_clear_wanted()
			_play_sfx(_snd_chime)
			_notify("PINECREST HEARTH: Rested to 100% HP & cleared Wanted heat!", 3.2)
		"refill_ammo":
			if is_instance_valid(_arsenal) and _arsenal.has_method("refill_ammo"):
				_arsenal.call("refill_ammo")
			_play_sfx(_snd_chime)
			_notify("ALPINE LOCKER: All weapon ammo refilled!", 2.8)
		"warp_summit":
			_inside_id = ""
			_teleport_with_fade(MT_IRON_SUMMIT_POS, "Fast-Traveled to Mt. Iron Observatory Peak (54m)!")
		"spa_rest":
			if is_instance_valid(_police):
				if _police.has_method("heal_player"):
					_police.call("heal_player", 100.0)
				if _police.has_method("add_armor"):
					_police.call("add_armor", 50.0)
			_play_sfx(_snd_chime)
			_notify("PALM ISLES SPA: Restored 100% HP + 50% Armor!", 3.0)
		"beacon_bonus":
			if float(_station_cds.get("beacon_bonus", 0.0)) > 0.0:
				_notify("Beacon capacitor charging (%ds left)." % int(ceil(float(_station_cds["beacon_bonus"]))))
				return
			_station_cds["beacon_bonus"] = 60.0
			_award_cash(500)
			_play_sfx(_snd_chime)
			_notify("HARBOR BEACON OVERDRIVE: Maritime guidance bonus +$500!", 3.2)
		"arcade_jackpot":
			if float(_station_cds.get("arcade_jackpot", 0.0)) > 0.0:
				_notify("Cabinet resetting high-score board (%ds left)." % int(ceil(float(_station_cds["arcade_jackpot"]))))
				return
			_station_cds["arcade_jackpot"] = 45.0
			var prize: int = _rng.randi_range(350, 900)
			_award_cash(prize)
			_play_sfx(_snd_chime)
			_notify("NEON ARCADE HIGH SCORE! Jackpot payout +$%d!" % prize, 3.2)
		"energy_bar":
			if is_instance_valid(_police) and _police.has_method("heal_player"):
				_police.call("heal_player", 100.0)
			_clear_wanted()
			_play_sfx(_snd_chime)
			_notify("NEON SURGE BAR: Full 100% Health & heat cooled off!", 3.0)


# ======================================================================
# Pillar 2: 5 Outer-District Missions
# ======================================================================

func start_area52_heist() -> void:
	_begin_mission("area52_heist", 210.0)
	_ensure_on_foot_at(Vector3(-560.0, 0.5, -535.0))
	if is_instance_valid(_arsenal) and _arsenal.has_method("refill_ammo"):
		_arsenal.call("refill_ammo")
	_mission_stage = 0
	var guard_spots: Array[Vector3] = [
		Vector3(-585.0, 0.4, -595.0), Vector3(-535.0, 0.4, -595.0),
		Vector3(-575.0, 0.4, -620.0), Vector3(-545.0, 0.4, -620.0),
		Vector3(-560.0, 0.4, -638.0), Vector3(-520.0, 0.4, -610.0),
	]
	_spawn_mission_hostiles(guard_spots)
	_build_beacon(Color(0.16, 0.94, 1.0))
	_move_beacon(AREA52_STAGE1_POS)
	_notify("AREA-52 BLACK-BOX HEIST: Neutralize %d Black-Ops guards, grab Flight Recorder & extract to Solar Tower (+$3,500)!" % _mission_hostiles_left, 5.0)


func start_cannonball_run() -> void:
	_begin_mission("cannonball", 240.0)
	var actor: Node3D = _active_actor()
	if actor != null and not _is_outer_zone(actor.global_position):
		_move_actor_to(NORTH_INTERSTATE_START)
	_mission_stage = 0
	_build_beacon(Color(1.0, 0.78, 0.18))
	_move_beacon(CANNONBALL_GATES[0])
	_notify("INTERSTATE 7.5KM CANNONBALL RUN: Hit all %d Megamap checkpoints in 4:00 (+$4,000)!" % CANNONBALL_GATES.size(), 4.8)


func start_harbor_sweep() -> void:
	_begin_mission("harbor_sweep", 195.0)
	_ensure_on_foot_at(Vector3(740.0, 0.5, 575.0))
	if is_instance_valid(_arsenal) and _arsenal.has_method("refill_ammo"):
		_arsenal.call("refill_ammo")
	_mission_stage = 0
	var spots: Array[Vector3] = [
		Vector3(730.0, 0.4, 625.0), Vector3(752.0, 0.4, 635.0),
		Vector3(734.0, 0.4, 710.0), Vector3(750.0, 0.4, 795.0),
		Vector3(740.0, 0.4, 860.0),
	]
	_spawn_mission_hostiles(spots)
	_build_beacon(Color(1.0, 0.36, 0.18))
	_move_beacon(HARBOR_BEACONS[0])
	_notify("MEGA-HARBOR CONTAINER SWEEP: Clear %d smugglers & tag all 3 Contraband Quays (+$3,000)!" % _mission_hostiles_left, 4.8)


func start_pinecrest_drop() -> void:
	_begin_mission("pinecrest_drop", 180.0)
	var actor: Node3D = _active_actor()
	if actor != null and actor.global_position.distance_to(PINECREST_DROPS[0]) > 420.0:
		_move_actor_to(Vector3(460.0, 0.8, -620.0))
	_mission_stage = 0
	_build_beacon(Color(0.32, 1.0, 0.52))
	_move_beacon(PINECREST_DROPS[0])
	_notify("PINECREST SUMMIT DROP: Hit all %d highland supply beacons up to Mt. Iron Peak (+$2,800)!" % PINECREST_DROPS.size(), 4.5)


func start_palm_intercept() -> void:
	_begin_mission("palm_intercept", 165.0)
	var actor: Node3D = _active_actor()
	if actor != null and actor.global_position.distance_to(PALM_GATES[0]) > 420.0:
		_move_actor_to(Vector3(-480.0, 0.8, 640.0))
	_mission_stage = 0
	_build_beacon(Color(0.18, 0.94, 1.0))
	_move_beacon(PALM_GATES[0])
	_notify("PALM ISLES SMUGGLER INTERCEPT: Dash through all %d island gates (+$3,200)!" % PALM_GATES.size(), 4.5)


func abort_outer_mission() -> void:
	var was: String = _active_mission
	_clear_mission()
	_set_menu_open(false)
	if not was.is_empty():
		_notify("Outer-District mission aborted — back to Free Roam.")


func _begin_mission(id: String, time_sec: float) -> void:
	_set_menu_open(false)
	_clear_mission()
	_find_refs()
	_inside_id = ""
	if not is_instance_valid(_root):
		return
	_active_mission = id
	_mission_timer = time_sec
	_mission_holder = Node3D.new()
	_mission_holder.name = "OuterMissionRuntime"
	_root.add_child(_mission_holder)
	_play_sfx(_snd_chime)


func _clear_mission() -> void:
	_active_mission = ""
	_mission_stage = 0
	_mission_enemies.clear()
	_mission_hostiles_left = 0
	_rival_racers.clear()
	_rivals_finished = 0
	_beacon = null
	_beacon_ring = null
	if is_instance_valid(_mission_holder):
		_mission_holder.queue_free()
		_mission_holder = null
	if is_instance_valid(_status_card):
		_status_card.visible = false


func _spawn_mission_hostiles(spots: Array[Vector3]) -> void:
	_mission_enemies.clear()
	_mission_hostiles_left = 0
	if _enemy_script == null or not is_instance_valid(_mission_holder) or not is_instance_valid(_player):
		return
	for sp in spots:
		var en: CharacterBody3D = _enemy_script.new() as CharacterBody3D
		en.position = sp
		_mission_holder.add_child(en)
		en.call("setup", "syndicate", 1.15, _player)
		en.connect("eliminated", _on_mission_hostile_down)
		en.connect("attacked_player", _on_mission_hostile_hit)
		_mission_enemies.append(en)
		_mission_hostiles_left += 1


func _on_mission_hostile_down(_enemy: Node3D, _is_zombie: bool, _pos: Vector3) -> void:
	_mission_hostiles_left = maxi(0, _mission_hostiles_left - 1)
	if _active_mission == "area52_heist" and _mission_stage == 0 and _mission_hostiles_left == 0:
		_mission_stage = 1
		_move_beacon(AREA52_EXTRACT_POS)
		_play_sfx(_snd_chime)
		_notify("BLACK BOX SECURED! Extract to the Redrock Solar Tower beacon!", 4.2)


func _on_mission_hostile_hit(damage: float) -> void:
	if is_instance_valid(_police) and _police.has_method("_damage_player"):
		_police.call("_damage_player", damage)
		if _police.has_method("get_player_hp") and float(_police.call("get_player_hp")) <= 1.0:
			_notify("OUTER MISSION FAILED — Downed in combat.", 4.0)
			_clear_mission()


func _tick_mission(delta: float) -> void:
	if _active_mission.is_empty():
		if is_instance_valid(_status_card):
			_status_card.visible = false
		return

	if is_instance_valid(_status_card):
		_status_card.visible = true
	if is_instance_valid(_beacon_ring):
		_beacon_ring.rotation.y = _ring_t * 2.0

	_mission_timer -= delta
	if _mission_timer <= 0.0:
		_notify("OUTER MISSION FAILED — Time expired!", 3.6)
		_clear_mission()
		return

	var actor: Node3D = _active_actor()
	if actor == null:
		return

	match _active_mission:
		"cannonball":
			_tick_gate_chain(actor, CANNONBALL_GATES, 4000, "INTERSTATE CANNONBALL RUN", 15.0)
		"pinecrest_drop":
			_tick_gate_chain(actor, PINECREST_DROPS, 2800, "PINECREST SUMMIT DROP", 14.0)
		"palm_intercept":
			_tick_gate_chain(actor, PALM_GATES, 3200, "PALM ISLES INTERCEPT", 14.0)
		"palm_boat_race":
			_tick_gate_chain(actor, PALM_BOAT_GATES, 3400, "PALM ISLES COASTAL WATER RACE", 20.0)
		"harbor_boat_race":
			_tick_gate_chain(actor, HARBOR_BOAT_GATES, 3200, "MEGA-HARBOR QUAY WATER CIRCUIT", 20.0)
		"pinecrest_rally":
			_tick_rival_race(delta, actor, PINECREST_RALLY_GATES, 3800, "PINECREST ALPINE RALLY")
		"redrock_duel":
			_tick_rival_race(delta, actor, REDROCK_DUEL_GATES, 4200, "REDROCK DESERT DUEL")
		"area52_heist":
			if _mission_stage == 0:
				_status_title.text = "AREA-52 BLACK-BOX HEIST — STAGE 1/2"
				_status_body.text = "HOSTILES LEFT: %d  |  TIME: %d:%02d  |  [=] Ops" % [_mission_hostiles_left, int(_mission_timer) / 60, int(_mission_timer) % 60]
				if _mission_hostiles_left <= 0:
					_mission_stage = 1
					_move_beacon(AREA52_EXTRACT_POS)
			else:
				var d: float = Vector2(actor.global_position.x - AREA52_EXTRACT_POS.x, actor.global_position.z - AREA52_EXTRACT_POS.z).length()
				_status_title.text = "AREA-52 HEIST — EXTRACT TO SOLAR TOWER"
				_status_body.text = "DISTANCE: %d m  |  TIME: %d:%02d  |  [=] Ops" % [int(round(d)), int(_mission_timer) / 60, int(_mission_timer) % 60]
				if d <= 14.0:
					_complete_mission("AREA-52 BLACK-BOX HEIST", 3500)
		"harbor_sweep":
			var target: Vector3 = HARBOR_BEACONS[clampi(_mission_stage, 0, HARBOR_BEACONS.size() - 1)]
			var dist: float = Vector2(actor.global_position.x - target.x, actor.global_position.z - target.z).length()
			if dist <= 13.0 and _mission_stage < HARBOR_BEACONS.size():
				_mission_stage += 1
				_play_sfx(_snd_chime)
				if _mission_stage < HARBOR_BEACONS.size():
					_move_beacon(HARBOR_BEACONS[_mission_stage])
					_notify("Contraband Quay %d/%d tagged!" % [_mission_stage, HARBOR_BEACONS.size()], 2.0)
				else:
					if is_instance_valid(_beacon):
						_beacon.visible = false
					_notify("All 3 Quays tagged! Finish remaining smugglers (%d left)." % _mission_hostiles_left, 2.8)
			if _mission_stage >= HARBOR_BEACONS.size() and _mission_hostiles_left <= 0:
				_complete_mission("MEGA-HARBOR CONTAINER SWEEP", 3000)
				return
			_status_title.text = "MEGA-HARBOR SWEEP — QUAYS %d/%d" % [mini(_mission_stage, HARBOR_BEACONS.size()), HARBOR_BEACONS.size()]
			_status_body.text = "SMUGGLERS: %d  |  DIST: %d m  |  TIME: %d:%02d" % [_mission_hostiles_left, int(round(dist)), int(_mission_timer) / 60, int(_mission_timer) % 60]


func _tick_gate_chain(actor: Node3D, gates: Array[Vector3], reward: int, title: String, hit_radius: float) -> void:
	var tgt: Vector3 = gates[_mission_stage]
	var dist: float = Vector2(actor.global_position.x - tgt.x, actor.global_position.z - tgt.z).length()
	if dist <= hit_radius:
		_mission_stage += 1
		_play_sfx(_snd_chime)
		if _mission_stage >= gates.size():
			_complete_mission(title, reward)
			return
		_move_beacon(gates[_mission_stage])
		_notify("%s: Gate %d/%d cleared!" % [title, _mission_stage, gates.size()], 1.8)
	_status_title.text = "%s — GATE %d/%d" % [title, _mission_stage + 1, gates.size()]
	_status_body.text = "DIST: %d m  |  TIME: %d:%02d  |  [=] Outer Ops" % [int(round(dist)), int(_mission_timer) / 60, int(_mission_timer) % 60]


func _complete_mission(title: String, reward: int) -> void:
	_missions_completed += 1
	if _active_mission == "palm_boat_race" or _active_mission == "harbor_boat_race":
		_water_races_won += 1
	_award_cash(reward)
	_play_sfx(_snd_chime)
	_notify("%s COMPLETE! +$%d (Outer Ops cleared: %d)" % [title, reward, _missions_completed], 4.8)
	_clear_mission()


# ======================================================================
# Pillar 4 (v1.1.0): Area-52 Prototype Saucer, 3*+ Police Chopper & Water Races
# ======================================================================

func _build_saucer_and_chopper() -> void:
	if is_instance_valid(_air_holder):
		_air_holder.queue_free()
	_air_holder = Node3D.new()
	_air_holder.name = "OuterAirAndSaucer"
	_root.add_child(_air_holder)
	var b: RefCounted = AirCraftBuilderScript.new()
	_saucer = b.call("build_saucer", _air_holder, SAUCER_PAD_POS) as Dictionary
	_chopper = b.call("build_police_chopper", _air_holder) as Dictionary
	b.call("build_sky_helipad", _air_holder, SKY_HELIPAD_POS)
	print("BayOuterExpansion v%s: built Area-52 Prototype Saucer + 3*+ Police Chopper + Skyline Helipad" % VERSION)


func pilot_area52_saucer() -> void:
	_set_menu_open(false)
	_find_refs()
	if not is_instance_valid(_player) or not _saucer.has("root"):
		return
	var snode: Node3D = _saucer["root"] as Node3D
	if not is_instance_valid(snode):
		return
	_inside_id = ""
	_ensure_on_foot()
	# Summon saucer right beside player if far away
	if _player.global_position.distance_to(snode.global_position) > 25.0:
		snode.global_position = _player.global_position + Vector3(0.0, 2.2, 0.0)
	_saucer["occupied"] = true
	_saucer["vel"] = Vector3.ZERO
	_saucer["yaw"] = _player.rotation.y
	if is_instance_valid(_saucer.get("label")):
		(_saucer["label"] as Label3D).visible = false
	_play_sfx(_snd_chime)
	_notify("AREA-52 PROTOTYPE SAUCER ONLINE! WASD Move | Shift Mach-Boost | Space Up | I Down | B Exit", 4.5)


func _exit_saucer() -> void:
	if not bool(_saucer.get("occupied", false)):
		return
	_saucer["occupied"] = false
	_saucer["vel"] = Vector3.ZERO
	if is_instance_valid(_saucer.get("label")):
		(_saucer["label"] as Label3D).visible = true
	if is_instance_valid(_player) and is_instance_valid(_saucer.get("root")):
		var sp: Vector3 = (_saucer["root"] as Node3D).global_position
		_player.global_position = Vector3(sp.x + 4.8, maxf(0.4, _sample_ground_y(sp, sp.y)), sp.z)
		_player.velocity = Vector3.ZERO
		_player.reset_physics_interpolation()
	_notify("Exited Area-52 Prototype Saucer.")


func _tick_saucer(delta: float) -> void:
	if not _saucer.has("root"):
		return
	var snode: Node3D = _saucer["root"] as Node3D
	if not is_instance_valid(snode):
		return
	var rim: Node3D = _saucer["rim"] as Node3D
	if is_instance_valid(rim):
		rim.rotation.y += delta * (4.5 if bool(_saucer["occupied"]) else 1.2)
	if not bool(_saucer["occupied"]):
		return
	if not is_instance_valid(_player):
		_saucer["occupied"] = false
		return

	var fwd_in: float = float(Input.is_action_pressed("move_forward")) - float(Input.is_action_pressed("move_back"))
	var turn_in: float = float(Input.is_action_pressed("move_left")) - float(Input.is_action_pressed("move_right"))
	var up_in: float = float(Input.is_action_pressed("jump")) - float(Input.is_action_pressed("flight_descend"))
	var boost: bool = Input.is_action_pressed("sprint") or Input.is_action_pressed("nitro")

	var yaw: float = float(_saucer["yaw"]) + turn_in * delta * 2.1
	_saucer["yaw"] = yaw
	var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var top_spd: float = 105.0 if boost else 58.0
	var want_v: Vector3 = fwd * (fwd_in * top_spd) + Vector3(0.0, up_in * (36.0 if boost else 22.0), 0.0)
	var cur_v: Vector3 = (_saucer["vel"] as Vector3).lerp(want_v, clampf(delta * 4.5, 0.0, 1.0))
	_saucer["vel"] = cur_v

	var nxt: Vector3 = snode.global_position + cur_v * delta
	nxt.y = clampf(nxt.y, 1.2, 240.0)
	snode.global_position = nxt
	snode.rotation.y = yaw
	# Keep player riding cleanly inside canopy so camera & checkpoints follow seamlessly
	_player.global_position = nxt + Vector3(0.0, 0.65, 0.0)
	_player.velocity = Vector3.ZERO
	_player.reset_physics_interpolation()


func _tick_police_chopper(delta: float) -> void:
	if not _chopper.has("root"):
		return
	var croot: Node3D = _chopper["root"] as Node3D
	if not is_instance_valid(croot):
		return
	var actor: Node3D = _active_actor()
	var want_air: bool = (_wanted_level >= 3 and actor != null and _inside_id.is_empty())
	if not want_air:
		if bool(_chopper["active"]):
			_chopper["active"] = false
			croot.visible = false
			croot.position = Vector3(0.0, -90.0, 0.0)
		return

	if not bool(_chopper["active"]):
		_chopper["active"] = true
		croot.visible = true
		croot.global_position = actor.global_position + Vector3(45.0, 36.0, 45.0)
		_notify("AIR SUPPORT DISPATCHED: Police Pursuit Chopper tracking with searchlight (3*+)!", 3.6)

	(_chopper["main_rotor"] as Node3D).rotation.y += delta * 26.0
	(_chopper["tail_rotor"] as Node3D).rotation.x += delta * 34.0
	var red_on: bool = sin(_ring_t * 10.0) >= 0.0
	(_chopper["red_m"] as StandardMaterial3D).emission_energy_multiplier = 6.0 if red_on else 0.4
	(_chopper["blue_m"] as StandardMaterial3D).emission_energy_multiplier = 0.4 if red_on else 6.0

	var ang: float = float(_chopper["angle"]) + delta * 0.52
	_chopper["angle"] = ang
	var apos: Vector3 = actor.global_position
	var goal := Vector3(apos.x + cos(ang) * 32.0, maxf(34.0, apos.y + 30.0), apos.z + sin(ang) * 32.0)
	croot.global_position = croot.global_position.lerp(goal, clampf(delta * 2.2, 0.0, 1.0))
	var to_t: Vector3 = apos - croot.global_position
	var flat_yaw: float = atan2(to_t.x, to_t.z)
	croot.rotation.y = lerp_angle(croot.rotation.y, flat_yaw, clampf(delta * 3.5, 0.0, 1.0))


func start_palm_boat_race() -> void:
	_begin_mission("palm_boat_race", 185.0)
	_move_actor_to(Vector3(-390.0, 2.2, 760.0))
	pilot_area52_saucer()
	_mission_stage = 0
	_build_beacon(Color(0.14, 0.96, 1.0))
	_move_beacon(PALM_BOAT_GATES[0])
	_notify("PALM ISLES COASTAL WATER RACE: Skim all %d ocean buoy gates (+$3,400)!" % PALM_BOAT_GATES.size(), 4.6)


func start_harbor_boat_race() -> void:
	_begin_mission("harbor_boat_race", 170.0)
	_move_actor_to(Vector3(1240.0, 2.2, 540.0))
	pilot_area52_saucer()
	_mission_stage = 0
	_build_beacon(Color(1.0, 0.56, 0.14))
	_move_beacon(HARBOR_BOAT_GATES[0])
	_notify("MEGA-HARBOR QUAY WATER CIRCUIT: Hit all %d container-ship buoys (+$3,200)!" % HARBOR_BOAT_GATES.size(), 4.6)


func warp_sky_helipad() -> void:
	_set_menu_open(false)
	_inside_id = ""
	_ensure_on_foot()
	_teleport_with_fade(SKY_HELIPAD_POS + Vector3(0.0, 0.5, 4.0), "Warped to Skyline Rooftop Helipad (56m)! Press [=] for Saucer or Space mid-air to BASE-Jump!")


func start_pinecrest_rally() -> void:
	_begin_mission("pinecrest_rally", 210.0)
	var start_p := Vector3(440.0, 0.8, -620.0)
	if _active_actor() != null and _active_actor().global_position.distance_to(start_p) > 280.0:
		_move_actor_to(start_p)
	_mission_stage = 0
	_spawn_ai_rivals(start_p, Vector3(1.0, 0.0, 0.0), 29.0)
	_build_beacon(Color(1.0, 0.62, 0.14))
	_move_beacon(PINECREST_RALLY_GATES[0])
	_notify("PINECREST ALPINE RALLY: Beat 2 AI Rivals across %d highland gates (1st: +$3,800)!" % PINECREST_RALLY_GATES.size(), 4.8)


func start_redrock_duel() -> void:
	_begin_mission("redrock_duel", 210.0)
	var start_p := Vector3(-560.0, 0.8, -620.0)
	if _active_actor() != null and _active_actor().global_position.distance_to(start_p) > 280.0:
		_move_actor_to(start_p)
	_mission_stage = 0
	_spawn_ai_rivals(start_p, Vector3(1.0, 0.0, 0.0), 33.0)
	_build_beacon(Color(1.0, 0.24, 0.58))
	_move_beacon(REDROCK_DUEL_GATES[0])
	_notify("REDROCK DESERT DUEL: Outrun 2 AI Turbo Rivals across %d desert gates (1st: +$4,200)!" % REDROCK_DUEL_GATES.size(), 4.8)


func _spawn_ai_rivals(start_p: Vector3, fwd: Vector3, base_spd: float) -> void:
	_rival_racers.clear()
	_rivals_finished = 0
	if not is_instance_valid(_mission_holder):
		return
	var b: RefCounted = AirCraftBuilderScript.new()
	var cols: Array = [Color(1.0, 0.42, 0.10), Color(0.14, 0.90, 1.0)]
	var side: Vector3 = fwd.cross(Vector3.UP).normalized()
	for i in range(2):
		var flank: float = -4.5 if i == 0 else 4.5
		var nd: Node3D = b.call("build_rival_racer", _mission_holder, i, cols[i] as Color) as Node3D
		nd.position = start_p + side * flank + fwd * 6.0
		nd.position.y = _sample_ground_y(nd.position, start_p.y)
		_rival_racers.append({
			"node": nd,
			"gate_idx": 0,
			"spd": base_spd + float(i) * 3.2,
			"finished": false,
			"flank": flank,
		})


func _tick_rival_race(delta: float, actor: Node3D, gates: Array[Vector3], first_prize: int, title: String) -> void:
	var p_ahead: int = 1
	var p_tgt: Vector3 = gates[_mission_stage]
	var p_dist: float = Vector2(actor.global_position.x - p_tgt.x, actor.global_position.z - p_tgt.z).length()

	for rv in _rival_racers:
		var nd: Node3D = rv["node"] as Node3D
		if not is_instance_valid(nd) or bool(rv["finished"]):
			if bool(rv["finished"]):
				p_ahead += 1
			continue
		var gi: int = int(rv["gate_idx"])
		var gt: Vector3 = gates[gi]
		var to_g: Vector3 = gt - nd.global_position
		var flat := Vector3(to_g.x, 0.0, to_g.z)
		var gdist: float = flat.length()
		if gdist <= 10.0:
			gi += 1
			rv["gate_idx"] = gi
			if gi >= gates.size():
				rv["finished"] = true
				_rivals_finished += 1
				p_ahead += 1
				continue
		else:
			var dir: Vector3 = flat / maxf(0.01, gdist)
			# Subtle rubber-band so races stay exciting without unfair warping
			var spd: float = float(rv["spd"])
			if gi < _mission_stage:
				spd *= 1.18
			elif gi > _mission_stage:
				spd *= 0.88
			var nxt: Vector3 = nd.global_position + dir * spd * delta
			nxt.y = _sample_ground_y(nxt, gt.y)
			nd.global_position = nxt
			nd.rotation.y = lerp_angle(nd.rotation.y, atan2(dir.x, dir.z), clampf(delta * 6.0, 0.0, 1.0))
		if gi > _mission_stage or (gi == _mission_stage and gdist < p_dist):
			p_ahead += 1

	if p_dist <= 15.0:
		_mission_stage += 1
		_play_sfx(_snd_chime)
		if _mission_stage >= gates.size():
			var place: int = clampi(1 + _rivals_finished, 1, 3)
			var prize: int = first_prize if place == 1 else (first_prize / 2 if place == 2 else first_prize / 4)
			if place == 1:
				_rival_wins += 1
			var ord_s: String = "1ST" if place == 1 else ("2ND" if place == 2 else "3RD")
			_complete_mission("%s (%s PLACE)" % [title, ord_s], prize)
			return
		_move_beacon(gates[_mission_stage])
		_notify("%s: Gate %d/%d (Pos %d/3)!" % [title, _mission_stage, gates.size(), p_ahead], 1.8)

	var pos_s: String = "1ST" if p_ahead == 1 else ("2ND" if p_ahead == 2 else "3RD")
	_status_title.text = "%s — %s / 3  |  GATE %d/%d" % [title, pos_s, _mission_stage + 1, gates.size()]
	_status_body.text = "DIST: %d m  |  TIME: %d:%02d  |  [=] Outer Ops" % [int(round(p_dist)), int(_mission_timer) / 60, int(_mission_timer) % 60]


func _build_beacon(col: Color) -> void:
	if not is_instance_valid(_mission_holder):
		return
	_beacon = Node3D.new()
	_beacon.name = "OuterMissionBeacon"
	_mission_holder.add_child(_beacon)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(col.r, col.g, col.b, 0.36)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = 2.6
	var pillar := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.6
	cm.bottom_radius = 2.4
	cm.height = 64.0
	cm.radial_segments = 16
	pillar.mesh = cm
	pillar.material_override = m
	pillar.position = Vector3(0.0, 32.0, 0.0)
	pillar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beacon.add_child(pillar)
	_beacon_ring = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 5.4
	tm.outer_radius = 6.0
	tm.rings = 28
	tm.ring_segments = 6
	_beacon_ring.mesh = tm
	_beacon_ring.material_override = m
	_beacon_ring.position = Vector3(0.0, 0.35, 0.0)
	_beacon_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beacon.add_child(_beacon_ring)


func _move_beacon(pos: Vector3) -> void:
	if is_instance_valid(_beacon):
		_beacon.visible = true
		_beacon.global_position = pos


# ======================================================================
# Pillar 3: Megamap Interstate Highway Police Pursuits
# ======================================================================

func launch_highway_chase() -> void:
	_set_menu_open(false)
	_find_refs()
	_inside_id = ""
	var actor: Node3D = _active_actor()
	if actor != null and not _is_outer_zone(actor.global_position):
		_move_actor_to(NORTH_INTERSTATE_START)
	_set_wanted_level(3)
	_play_sfx(_snd_siren)
	_notify("INTERSTATE PATROL DISPATCHED (3*)! Outrun the Highway Interceptors & dodge spike strips!", 4.5)


func _tick_highway_patrol(delta: float) -> void:
	_lookup_t -= delta
	if _lookup_t <= 0.0:
		_lookup_t = 0.5
		if not is_instance_valid(_wanted_controller) or not is_instance_valid(_player):
			_find_refs()
		_read_wanted_level()

	var actor: Node3D = _active_actor()
	if actor == null or not _inside_id.is_empty():
		if _hwy_pursuit_active:
			_end_highway_pursuit(false)
		return

	var apos: Vector3 = actor.global_position
	if _have_actor_pos and delta > 0.001:
		var dv: Vector3 = (apos - _last_actor_pos) / delta
		if dv.length() < 90.0:
			_est_actor_vel = _est_actor_vel.lerp(dv, clampf(delta * 5.0, 0.0, 1.0))
	_last_actor_pos = apos
	_have_actor_pos = true

	var in_outer: bool = _is_outer_zone(apos)
	if _wanted_level <= 0 or not in_outer:
		if _hwy_pursuit_active:
			_end_highway_pursuit(false)
		return

	if not _hwy_pursuit_active:
		_start_highway_pursuit(apos)

	# Flash red/blue lightbars cleanly
	_flash_t += delta * 9.0
	var red_on: bool = sin(_flash_t) >= 0.0
	var active_units: int = clampi(_wanted_level, 1, HIGHWAY_UNIT_COUNT)
	var any_visual: bool = false
	var fwd_dir: Vector3 = _est_actor_vel if _est_actor_vel.length() > 3.0 else -actor.global_transform.basis.z
	fwd_dir.y = 0.0
	if fwd_dir.length_squared() < 0.01:
		fwd_dir = Vector3.FORWARD
	fwd_dir = fwd_dir.normalized()
	var side_dir: Vector3 = fwd_dir.cross(Vector3.UP).normalized()

	for i in range(_patrol_units.size()):
		var u: Dictionary = _patrol_units[i]
		var nd: Node3D = u["node"] as Node3D
		if not is_instance_valid(nd):
			continue
		if i >= active_units:
			nd.visible = false
			continue
		if not nd.visible:
			_deploy_highway_unit(u, apos, fwd_dir, side_dir)

		var rm: StandardMaterial3D = u["red_m"] as StandardMaterial3D
		var bm: StandardMaterial3D = u["blue_m"] as StandardMaterial3D
		rm.emission_energy_multiplier = 6.0 if red_on else 0.4
		bm.emission_energy_multiplier = 0.4 if red_on else 6.0

		var aim_pos: Vector3 = apos + side_dir * float(u["flank"]) - fwd_dir * (8.0 + float(i) * 6.0)
		var to_aim: Vector3 = aim_pos - nd.global_position
		var flat := Vector3(to_aim.x, 0.0, to_aim.z)
		var dist: float = Vector2(apos.x - nd.global_position.x, apos.z - nd.global_position.z).length()

		if dist > 230.0:
			_deploy_highway_unit(u, apos, fwd_dir, side_dir)
			continue
		if dist <= HIGHWAY_SIGHTLINE_M:
			any_visual = true

		var max_spd: float = 28.0 + float(_wanted_level) * 3.8
		var dir: Vector3 = flat.normalized() if flat.length_squared() > 0.04 else fwd_dir
		var want_spd: float = minf(max_spd, maxf(10.0, flat.length() * 1.65))
		var cur_v: Vector3 = u["vel"] as Vector3
		cur_v = cur_v.lerp(dir * want_spd, clampf(delta * 3.5, 0.0, 1.0))
		u["vel"] = cur_v

		var next_p: Vector3 = nd.global_position + cur_v * delta
		next_p.y = _sample_ground_y(next_p, apos.y)
		nd.global_position = next_p
		if cur_v.length_squared() > 0.25:
			var want_yaw: float = atan2(cur_v.x, cur_v.z)
			nd.rotation.y = lerp_angle(nd.rotation.y, want_yaw, clampf(delta * 6.0, 0.0, 1.0))

	# Dynamic 2*+ Highway Roadblock + Spike Strip
	_tick_roadblock(delta, actor, apos, fwd_dir)

	if any_visual:
		_hwy_evade_timer = HIGHWAY_EVADE_SEC
		_set_pursuit_banner("INTERSTATE PATROL (%d*) — %d HIGHWAY INTERCEPTORS IN PURSUIT!" % [_wanted_level, active_units], Color(1.0, 0.28, 0.34))
	else:
		_hwy_evade_timer -= delta
		_set_pursuit_banner("HIGHWAY PURSUIT EVADING (%d*) — %.1fs" % [_wanted_level, maxf(0.0, _hwy_evade_timer)], Color(0.24, 0.94, 1.0))
		if _hwy_evade_timer <= 0.0:
			_end_highway_pursuit(true)


func _start_highway_pursuit(apos: Vector3) -> void:
	_hwy_pursuit_active = true
	_hwy_bounty_paid = false
	_hwy_evade_timer = HIGHWAY_EVADE_SEC
	_roadblock_cd = 6.0
	var fwd := Vector3.FORWARD
	var side := Vector3.RIGHT
	var active_units: int = clampi(_wanted_level, 1, HIGHWAY_UNIT_COUNT)
	for i in range(_patrol_units.size()):
		if i < active_units:
			_deploy_highway_unit(_patrol_units[i], apos, fwd, side)
		else:
			var nd: Node3D = _patrol_units[i]["node"] as Node3D
			if is_instance_valid(nd):
				nd.visible = false
	_play_sfx(_snd_siren)


func _deploy_highway_unit(u: Dictionary, apos: Vector3, fwd: Vector3, side: Vector3) -> void:
	var nd: Node3D = u["node"] as Node3D
	if not is_instance_valid(nd):
		return
	var flank: float = float(u["flank"])
	var sp: Vector3 = apos - fwd * _rng.randf_range(58.0, 92.0) + side * flank
	sp.y = _sample_ground_y(sp, apos.y)
	nd.global_position = sp
	nd.rotation.y = atan2(fwd.x, fwd.z)
	nd.visible = true
	u["vel"] = fwd * 18.0


func _tick_roadblock(delta: float, actor: Node3D, apos: Vector3, fwd: Vector3) -> void:
	if not is_instance_valid(_roadblock):
		return
	_roadblock_cd = maxf(0.0, _roadblock_cd - delta)
	if _wanted_level < 2:
		_roadblock.visible = false
		_roadblock_active = false
		return

	if not _roadblock_active and _roadblock_cd <= 0.0 and _est_actor_vel.length() > 8.0:
		var cand: Vector3 = apos + fwd * 140.0
		cand.y = _sample_ground_y(cand, apos.y)
		if absf(cand.y - apos.y) < 3.0 and _is_outer_zone(cand):
			_roadblock_pos = cand
			_roadblock.global_position = cand
			_roadblock.rotation.y = atan2(fwd.x, fwd.z)
			_roadblock.visible = true
			_roadblock_active = true
			_roadblock_triggered = false
			_notify("DISPATCH ALERT: Interstate Patrol Roadblock & Spike Strip 140m ahead!", 3.2)

	if _roadblock_active:
		var d: float = Vector2(apos.x - _roadblock_pos.x, apos.z - _roadblock_pos.z).length()
		if not _roadblock_triggered and d < 4.4:
			_roadblock_triggered = true
			if actor is RigidBody3D:
				(actor as RigidBody3D).linear_velocity *= 0.42
			elif actor is CharacterBody3D:
				(actor as CharacterBody3D).velocity *= 0.45
			_play_sfx(_snd_siren)
			_notify("SPIKE STRIP HIT! Tires shredded — brief slowdown!", 2.8)
		elif d > 195.0:
			_roadblock.visible = false
			_roadblock_active = false
			_roadblock_cd = 12.0


func _end_highway_pursuit(escaped: bool) -> void:
	_hwy_pursuit_active = false
	for u in _patrol_units:
		var nd: Node3D = u["node"] as Node3D
		if is_instance_valid(nd):
			nd.visible = false
			nd.position = Vector3(0.0, -80.0, 0.0)
	if is_instance_valid(_roadblock):
		_roadblock.visible = false
		_roadblock.position = Vector3(0.0, -90.0, 0.0)
	_roadblock_active = false

	if escaped and not _hwy_bounty_paid:
		_hwy_bounty_paid = true
		_hwy_escapes += 1
		var bounty: int = maxi(1, _wanted_level) * 750
		_award_cash(bounty)
		_clear_wanted()
		_play_sfx(_snd_chime)
		_set_pursuit_banner("INTERSTATE PATROL EVADED! HIGHWAY BOUNTY +$%d" % bounty, Color(0.26, 1.0, 0.50))
		var tw: Tween = create_tween()
		tw.tween_interval(2.6)
		tw.tween_callback(func():
			if not _hwy_pursuit_active and is_instance_valid(_pursuit_banner):
				_pursuit_banner.visible = false)
	elif is_instance_valid(_pursuit_banner):
		_pursuit_banner.visible = false


func _sample_ground_y(pos: Vector3, ref_y: float) -> float:
	if not is_instance_valid(_root) or not (_root is Node3D):
		return maxf(0.25, ref_y)
	var space: PhysicsDirectSpaceState3D = (_root as Node3D).get_world_3d().direct_space_state
	if space == null:
		return maxf(0.25, ref_y)
	var q := PhysicsRayQueryParameters3D.create(Vector3(pos.x, ref_y + 18.0, pos.z), Vector3(pos.x, ref_y - 12.0, pos.z), 1)
	var hit: Dictionary = space.intersect_ray(q)
	if hit.is_empty():
		return maxf(0.25, ref_y)
	return float((hit["position"] as Vector3).y) + 0.04


# ======================================================================
# Helpers, Teleport, Audio & HUD
# ======================================================================

func _is_outer_zone(p: Vector3) -> bool:
	var th: float = float(_cfg.get("outer_zone_threshold_m", 360.0))
	return absf(p.x) > th or absf(p.z) > th


func _active_actor() -> Node3D:
	if is_instance_valid(_player) and ("in_vehicle" in _player) and bool(_player.get("in_vehicle")) and ("current_vehicle" in _player):
		var cv: Variant = _player.get("current_vehicle")
		if is_instance_valid(cv) and cv is Node3D:
			return cv as Node3D
	var v: Node3D = get_tree().get_first_node_in_group("player_vehicle") as Node3D
	if v != null:
		return v
	return _player


func _move_actor_to(pos: Vector3) -> void:
	var actor: Node3D = _active_actor()
	if not is_instance_valid(actor):
		return
	actor.global_position = pos
	if actor is RigidBody3D:
		(actor as RigidBody3D).linear_velocity = Vector3.ZERO
		(actor as RigidBody3D).angular_velocity = Vector3.ZERO
	elif actor is CharacterBody3D:
		(actor as CharacterBody3D).velocity = Vector3.ZERO
	actor.reset_physics_interpolation()


func _ensure_on_foot() -> void:
	if is_instance_valid(_player) and ("in_vehicle" in _player) and bool(_player.get("in_vehicle")):
		var prev_v: Variant = _player.get("current_vehicle") if ("current_vehicle" in _player) else null
		if is_instance_valid(prev_v) and _player.has_method("_release_vehicle"):
			_player.call("_release_vehicle", prev_v)
		if _player.has_method("_force_exit_cleanup"):
			_player.call("_force_exit_cleanup")
		var eb: Node = get_node_or_null("/root/EventBus")
		if eb != null and eb.has_signal("player_exited_vehicle"):
			eb.emit_signal("player_exited_vehicle", prev_v)


func _ensure_on_foot_at(pos: Vector3) -> void:
	_ensure_on_foot()
	if is_instance_valid(_player):
		_player.global_position = pos
		_player.velocity = Vector3.ZERO
		_player.reset_physics_interpolation()


func _teleport_with_fade(dst: Vector3, toast_msg: String) -> void:
	if not is_instance_valid(_player):
		return
	_transitioning = true
	if is_instance_valid(_fade_rect):
		var tw: Tween = create_tween()
		tw.tween_property(_fade_rect, "color:a", 1.0, 0.14)
		await tw.finished
	if is_instance_valid(_player):
		_player.global_position = dst
		_player.velocity = Vector3.ZERO
		_player.reset_physics_interpolation()
	_notify(toast_msg)
	if is_instance_valid(_fade_rect):
		var tw2: Tween = create_tween()
		tw2.tween_property(_fade_rect, "color:a", 0.0, 0.18)
		await tw2.finished
	_transitioning = false


func _read_wanted_level() -> void:
	if not is_instance_valid(_wanted_controller):
		return
	if _wanted_controller.has_method("get_wanted_level"):
		_wanted_level = int(_wanted_controller.call("get_wanted_level"))
	elif "wanted_level" in _wanted_controller:
		_wanted_level = int(_wanted_controller.get("wanted_level"))


func _set_wanted_level(stars: int) -> void:
	_wanted_level = stars
	if is_instance_valid(_wanted_controller):
		if _wanted_controller.has_method("set_wanted_level"):
			_wanted_controller.call("set_wanted_level", stars)
		elif "wanted_level" in _wanted_controller:
			_wanted_controller.set("wanted_level", stars)
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null and bus.has_signal("wanted_level_changed"):
		bus.emit_signal("wanted_level_changed", stars)


func _clear_wanted() -> void:
	_wanted_level = 0
	if is_instance_valid(_wanted_controller):
		if _wanted_controller.has_method("clear_wanted"):
			_wanted_controller.call("clear_wanted")
		elif _wanted_controller.has_method("set_wanted_level"):
			_wanted_controller.call("set_wanted_level", 0)
		elif "wanted_level" in _wanted_controller:
			_wanted_controller.set("wanted_level", 0)


func _award_cash(amount: int) -> void:
	var sm: Node = get_node_or_null("/root/SaveManager")
	if sm != null and sm.has_method("add_cash"):
		sm.call("add_cash", amount)
		if sm.has_method("save_game"):
			sm.call("save_game")


func _build_sfx() -> void:
	_snd_chime = _make_tone(0.24, 520.0, 880.0, 0.30)
	_snd_siren = _make_tone(0.42, 620.0, 920.0, 0.28)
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
		var s: float = sin(ph) * sin(PI * u) * gain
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
	_hud.name = "OuterExpansionHUD"
	_hud.layer = 15
	add_child(_hud)

	# Prompt Pill (bottom-center, matching building_interiors style)
	_prompt_panel = PanelContainer.new()
	_prompt_panel.anchor_left = 0.5
	_prompt_panel.anchor_right = 0.5
	_prompt_panel.anchor_top = 1.0
	_prompt_panel.anchor_bottom = 1.0
	_prompt_panel.offset_left = -250.0
	_prompt_panel.offset_right = 250.0
	_prompt_panel.offset_top = -126.0
	_prompt_panel.offset_bottom = -86.0
	_prompt_panel.visible = false
	_prompt_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.07, 0.12, 0.86)
	sb.border_color = Color(0.18, 0.92, 1.0, 0.88)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 14.0
	sb.content_margin_right = 14.0
	sb.content_margin_top = 6.0
	sb.content_margin_bottom = 6.0
	_prompt_panel.add_theme_stylebox_override("panel", sb)
	_hud.add_child(_prompt_panel)

	_prompt_label = Label.new()
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_label.add_theme_font_size_override("font_size", 16)
	_prompt_label.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0))
	_prompt_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt_panel.add_child(_prompt_label)

	# Room Banner (top-center)
	_room_banner = Label.new()
	_room_banner.anchor_left = 0.5
	_room_banner.anchor_right = 0.5
	_room_banner.offset_left = -260.0
	_room_banner.offset_right = 260.0
	_room_banner.offset_top = 74.0
	_room_banner.offset_bottom = 98.0
	_room_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_room_banner.add_theme_font_size_override("font_size", 15)
	_room_banner.add_theme_color_override("font_color", Color(0.24, 0.94, 1.0, 0.95))
	_room_banner.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	_room_banner.add_theme_constant_override("outline_size", 4)
	_room_banner.visible = false
	_room_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_room_banner)

	# Highway Patrol Banner (top-center, below room banner)
	_pursuit_banner = Label.new()
	_pursuit_banner.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_pursuit_banner.offset_top = 114.0
	_pursuit_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pursuit_banner.add_theme_font_size_override("font_size", 19)
	_pursuit_banner.add_theme_color_override("font_outline_color", Color.BLACK)
	_pursuit_banner.add_theme_constant_override("outline_size", 4)
	_pursuit_banner.visible = false
	_pursuit_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_pursuit_banner)

	# Top-right Outer Mission Status Card
	_status_card = PanelContainer.new()
	_status_card.anchor_left = 1.0
	_status_card.anchor_right = 1.0
	_status_card.anchor_top = 0.0
	_status_card.anchor_bottom = 0.0
	_status_card.offset_left = -450.0
	_status_card.offset_right = -20.0
	_status_card.offset_top = 136.0
	_status_card.offset_bottom = 198.0
	_status_card.visible = false
	_status_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status_card.add_theme_stylebox_override("panel", sb)
	_hud.add_child(_status_card)

	var svb := VBoxContainer.new()
	svb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status_card.add_child(svb)
	_status_title = Label.new()
	_status_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status_title.add_theme_font_size_override("font_size", 14)
	_status_title.add_theme_color_override("font_color", Color(0.24, 0.94, 1.0))
	_status_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	svb.add_child(_status_title)
	_status_body = Label.new()
	_status_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status_body.add_theme_font_size_override("font_size", 12)
	_status_body.add_theme_color_override("font_color", Color(0.94, 0.96, 1.0))
	_status_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	svb.add_child(_status_body)

	# Centered Outer-District Ops Board [Y]
	_menu_panel = PanelContainer.new()
	_menu_panel.set_anchors_preset(Control.PRESET_CENTER)
	_menu_panel.offset_left = -290.0
	_menu_panel.offset_right = 290.0
	_menu_panel.offset_top = -275.0
	_menu_panel.offset_bottom = 275.0
	_menu_panel.visible = false
	var msb := StyleBoxFlat.new()
	msb.bg_color = Color(0.04, 0.06, 0.11, 0.95)
	msb.border_color = Color(0.18, 0.90, 1.0, 0.92)
	msb.set_border_width_all(2)
	msb.set_corner_radius_all(10)
	msb.content_margin_left = 18.0
	msb.content_margin_right = 18.0
	msb.content_margin_top = 14.0
	msb.content_margin_bottom = 14.0
	_menu_panel.add_theme_stylebox_override("panel", msb)
	_hud.add_child(_menu_panel)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_menu_panel.add_child(scroll)

	var mvb := VBoxContainer.new()
	mvb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mvb.add_theme_constant_override("separation", 7)
	scroll.add_child(mvb)

	var hdr := Label.new()
	hdr.text = "10x MEGAMAP OUTER-DISTRICT OPS  [=]"
	hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hdr.add_theme_font_size_override("font_size", 19)
	hdr.add_theme_color_override("font_color", Color(0.22, 0.94, 1.0))
	mvb.add_child(hdr)

	var sub := Label.new()
	sub.text = "Outer Missions  |  Interstate Highway Patrol  |  4 Enterable Interiors [B]"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", Color(0.76, 0.84, 0.92))
	mvb.add_child(sub)

	_add_btn(mvb, "MISSION: Area-52 Black-Box Heist (Redrock Combat + Extract, +$3,500)", start_area52_heist)
	_add_btn(mvb, "MISSION: Interstate 7.5km Cannonball Run (8-Gate Megamap Loop, +$4,000)", start_cannonball_run)
	_add_btn(mvb, "MISSION: Mega-Harbor Container Sweep (Port Combat + 3 Quays, +$3,000)", start_harbor_sweep)
	_add_btn(mvb, "MISSION: Pinecrest Summit Drop (4-Stop Alpine Peak Run, +$2,800)", start_pinecrest_drop)
	_add_btn(mvb, "MISSION: Palm Isles Smuggler Intercept (5-Gate Archipelago Dash, +$3,200)", start_palm_intercept)
	_add_btn(mvb, "WATER RACE: Palm Isles Coastal Buoy Sprint (6 Ocean Gates, +$3,400)", start_palm_boat_race)
	_add_btn(mvb, "WATER RACE: Mega-Harbor Container Quay Circuit (5 Ship Gates, +$3,200)", start_harbor_boat_race)
	_add_btn(mvb, "AI RIVAL RACE: Pinecrest Alpine Rally vs 2 AI Rivals (1st: +$3,800)", start_pinecrest_rally)
	_add_btn(mvb, "AI RIVAL RACE: Redrock Desert Duel vs 2 AI Rivals (1st: +$4,200)", start_redrock_duel)
	_add_btn(mvb, "SKY-GARAGE: Warp to Skyline Rooftop Helipad (56m Saucer/BASE Launch)", warp_sky_helipad)
	_add_btn(mvb, "CRAFT: Pilot Area-52 Prototype Saucer (Hover-UFO: WASD + Space/I + Shift)", pilot_area52_saucer)
	_add_btn(mvb, "PURSUIT: Launch 3* Interstate Chase + Police Air-Support Chopper!", launch_highway_chase)
	_add_btn(mvb, "INTERIOR: Enter Area-52 Classified Vault (Redrock Canyon)", func(): warp_to_outer_interior("area52_vault"))
	_add_btn(mvb, "INTERIOR: Enter Pinecrest Alpine Lodge (Mt. Iron Summit Warp)", func(): warp_to_outer_interior("pinecrest_lodge"))
	_add_btn(mvb, "INTERIOR: Enter Palm Isles Lighthouse Suite (Spa & Beacon)", func(): warp_to_outer_interior("palm_lighthouse"))
	_add_btn(mvb, "INTERIOR: Enter South Coast Neon Arcade (Jackpot & Energy Bar)", func(): warp_to_outer_interior("pier_arcade"))
	_add_btn(mvb, "Abort Current Outer Mission", abort_outer_mission)
	_add_btn(mvb, "Close [=]", func(): _set_menu_open(false))

	_fade_rect = ColorRect.new()
	_fade_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade_rect.color = Color(0.0, 0.0, 0.0, 0.0)
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_fade_rect)


func _add_btn(parent: VBoxContainer, label: String, cb: Callable) -> void:
	var btn := Button.new()
	btn.text = label
	btn.custom_minimum_size = Vector2(0.0, 34.0)
	btn.pressed.connect(cb)
	parent.add_child(btn)


func _set_menu_open(open: bool) -> void:
	_menu_open = open
	if is_instance_valid(_menu_panel):
		_menu_panel.visible = open
	if open and DisplayServer.get_name() != "headless":
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func _set_prompt(txt: String) -> void:
	if not is_instance_valid(_prompt_panel):
		return
	_prompt_panel.visible = not txt.is_empty()
	if not txt.is_empty():
		_prompt_label.text = txt


func _set_pursuit_banner(txt: String, col: Color) -> void:
	if not is_instance_valid(_pursuit_banner):
		return
	_pursuit_banner.text = txt
	_pursuit_banner.add_theme_color_override("font_color", col)
	_pursuit_banner.visible = true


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
	_add_box_ret(parent, nm, sz, pos, mat)


func _add_box_ret(parent: Node3D, nm: String, sz: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = nm
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _notify(msg: String, dur: float = 3.2) -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null and bus.has_method("notify"):
		bus.call("notify", msg, dur)


func _read_json(path: String) -> Dictionary:
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	return parsed as Dictionary if parsed is Dictionary else {}
