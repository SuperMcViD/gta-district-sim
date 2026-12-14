## Iron Bay Building Interiors v1.0.0 (Enterable, Purchasable Cribs & Nightlife Venues).
## Plug-in ActivityModule: zero frozen core edits, --disable-module=building_interiors & F9 safe.
## Reuses purchase/ownership state directly from cribs_module.gd & nightlife_empire_module.gd.
## Press B at any doorway to buy or enter, and B at stations inside (Bed/Rest, Weapon Stash,
## Safe Cash, Venue Upgrade, or Exit Door).
extends "res://scripts/core/activity_module.gd"

const VERSION: String = "1.1.0"
const MANIFEST_PATH: String = "res://modules/building_interiors/module.json"
const INTERACT_ACTION: String = "building_interact"
const INTERIOR_Y: float = 260.0
const SPORTS_PARK_POS := Vector3(-56.0, 0.25, 18.0)

# Curated sidewalk-aligned street entrances for all 3 Cribs + 4 Nightlife Venues (clear of all 7x6 grid roads)
const DOOR_SPOTS: Dictionary = {
	"crib:harbor_loft": {"pos": Vector3(-28.5, 0.0, -28.0), "yaw": -PI * 0.5},
	"crib:bayside_penthouse": {"pos": Vector3(-47.2, 0.0, -74.0), "yaw": PI * 0.5},
	"crib:crown_heights_townhouse": {"pos": Vector3(100.5, 0.0, 18.0), "yaw": PI * 0.5},
	"venue:neon_dock": {"pos": Vector3(-28.5, 0.0, 92.0), "yaw": -PI * 0.5},
	"venue:the_vault": {"pos": Vector3(45.5, 0.0, -48.0), "yaw": -PI * 0.5},
	"venue:bayside_tiki": {"pos": Vector3(-47.2, 0.0, 42.0), "yaw": PI * 0.5},
	"venue:iron_room": {"pos": Vector3(45.5, 0.0, 76.0), "yaw": -PI * 0.5},
}

var _cfg: Dictionary = {}
var _root: Node = null
var _world_holder: Node3D = null
var _interiors_holder: Node3D = null
var _player: CharacterBody3D = null
var _cribs_mod: Node = null
var _nightlife_mod: Node = null
var _arsenal_mod: Node = null
var _police_mod: Node = null
var _built: bool = false
var _paused: bool = false
var _in_vehicle: bool = false

var _entries: Dictionary = {}         # key -> {kind, id, door_pos, door_yaw, ring_mat, sign_lbl, room_origin, spawn_pos, exit_pos, stations}
var _inside_key: String = ""
var _return_pos: Vector3 = Vector3.ZERO
var _near_action: Dictionary = {}     # current prompt target
var _transitioning: bool = false

var _hud: CanvasLayer = null
var _prompt_panel: PanelContainer = null
var _prompt_label: Label = null
var _room_banner: Label = null
var _fade_rect: ColorRect = null
var _club_rigs: Array[Node3D] = []
var _ring_t: float = 0.0


func _init() -> void:
	module_id = "building_interiors"
	display_name = "Building Interiors"
	version = VERSION


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	var manifest: Dictionary = _read_json(MANIFEST_PATH)
	_cfg = manifest.get("settings", {})
	if not InputMap.has_action(INTERACT_ACTION):
		InputMap.add_action(INTERACT_ACTION)
		var ev := InputEventKey.new()
		ev.keycode = KEY_B
		InputMap.action_add_event(INTERACT_ACTION, ev)
	_build_hud()
	print("BuildingInteriors v%s: module loaded (press B at doors/stations)" % VERSION)


func register_world_nodes(root: Node) -> void:
	_root = root
	_built = false
	_inside_key = ""
	call_deferred("_build_deferred")


func _build_deferred() -> void:
	if not is_inside_tree() or not is_instance_valid(_root):
		return
	_find_refs()
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null:
		_connect(bus, "player_entered_vehicle", func(_v): _in_vehicle = true)
		_connect(bus, "player_exited_vehicle", func(_v): _in_vehicle = false)
		_connect(bus, "pause_toggled", func(p): _paused = bool(p))
	_build_world_doors_and_interiors()
	_built = true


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
	var reg: Node = get_node_or_null("/root/ModuleRegistry")
	if reg != null and reg.has_method("get_module"):
		_cribs_mod = reg.call("get_module", "cribs") as Node
		_nightlife_mod = reg.call("get_module", "nightlife_empire") as Node
		_arsenal_mod = reg.call("get_module", "arsenal") as Node
		_police_mod = reg.call("get_module", "police_v2") as Node


# ======================================================================
# World Doorways + Walkable Furnished Interiors
# ======================================================================

func _build_world_doors_and_interiors() -> void:
	if is_instance_valid(_world_holder):
		_world_holder.queue_free()
	if is_instance_valid(_interiors_holder):
		_interiors_holder.queue_free()
	_entries.clear()
	_club_rigs.clear()

	_world_holder = Node3D.new()
	_world_holder.name = "BuildingInteriorDoors"
	_root.add_child(_world_holder)

	_interiors_holder = Node3D.new()
	_interiors_holder.name = "BuildingInteriorsPocket"
	_root.add_child(_interiors_holder)

	var slot_idx: int = 0
	if is_instance_valid(_cribs_mod) and ("cribs" in _cribs_mod):
		var cdict: Dictionary = _cribs_mod.get("cribs") as Dictionary
		for cid in cdict.keys():
			var key: String = "crib:%s" % str(cid)
			var data: Dictionary = cdict[cid] as Dictionary
			_register_property(key, "crib", str(cid), data, slot_idx)
			slot_idx += 1

	if is_instance_valid(_nightlife_mod) and ("venues" in _nightlife_mod):
		var vdict: Dictionary = _nightlife_mod.get("venues") as Dictionary
		for vid in vdict.keys():
			var key: String = "venue:%s" % str(vid)
			var data: Dictionary = vdict[vid] as Dictionary
			_register_property(key, "venue", str(vid), data, slot_idx)
			slot_idx += 1

	print("BuildingInteriors v%s: built %d enterable properties (3 cribs + 4 venues)" % [VERSION, _entries.size()])


func _register_property(key: String, kind: String, prop_id: String, data: Dictionary, slot_idx: int) -> void:
	var spot: Dictionary = DOOR_SPOTS.get(key, {})
	var pos: Vector3 = Vector3.ZERO
	var yaw: float = 0.0
	if not spot.is_empty():
		pos = spot["pos"] as Vector3
		yaw = float(spot["yaw"])
	else:
		var arr: Array = data.get("position", [0.0, 0.0, 0.0]) as Array
		pos = Vector3(float(arr[0]), 0.0, float(arr[2]))

	var owned: bool = bool(data.get("owned", false))
	var pname: String = str(data.get("name", prop_id))
	var is_crib: bool = (kind == "crib")
	var accent: Color = Color(0.24, 0.96, 0.62) if owned else (Color(1.0, 0.78, 0.22) if is_crib else Color(1.0, 0.28, 0.78))

	# Exterior street-level doorway portal + awning + neon sign + pulsing ground ring
	var door_node := Node3D.new()
	door_node.name = "Door_%s" % prop_id
	door_node.position = pos
	door_node.rotation.y = yaw
	_world_holder.add_child(door_node)

	var frame_mat := _mat(Color(0.14, 0.15, 0.18), 0.38, 0.65)
	var glass_mat := _mat(Color(0.10, 0.18, 0.26), 0.12, 0.35)
	glass_mat.emission_enabled = true
	glass_mat.emission = accent * 0.45
	glass_mat.emission_energy_multiplier = 1.2
	var awning_mat := _mat(Color(0.16, 0.08, 0.18) if not is_crib else Color(0.08, 0.18, 0.16), 0.55, 0.15)
	var ring_mat := _mat(Color.BLACK, 0.3, 0.0)
	ring_mat.emission_enabled = true
	ring_mat.emission = accent
	ring_mat.emission_energy_multiplier = 3.2

	# Archway kiosk frame
	_add_box(door_node, "PostL", Vector3(0.22, 3.0, 0.28), Vector3(-1.15, 1.5, 0.0), frame_mat)
	_add_box(door_node, "PostR", Vector3(0.22, 3.0, 0.28), Vector3(1.15, 1.5, 0.0), frame_mat)
	_add_box(door_node, "Header", Vector3(2.65, 0.45, 0.36), Vector3(0.0, 3.1, 0.0), frame_mat)
	_add_box(door_node, "Awning", Vector3(2.85, 0.14, 1.35), Vector3(0.0, 2.95, 0.62), awning_mat, Vector3(0.16, 0.0, 0.0))
	_add_box(door_node, "DoorLeaf", Vector3(2.05, 2.75, 0.12), Vector3(0.0, 1.38, -0.05), glass_mat)
	_add_box(door_node, "NeonStrip", Vector3(2.55, 0.08, 0.08), Vector3(0.0, 3.35, 0.18), ring_mat)

	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.95
	tm.outer_radius = 1.12
	tm.rings = 28
	tm.ring_segments = 6
	ring.mesh = tm
	ring.material_override = ring_mat
	ring.position = Vector3(0.0, 0.07, 1.35)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	door_node.add_child(ring)

	var sign_lbl := Label3D.new()
	sign_lbl.text = "%s\n%s" % [pname.to_upper(), "ENTER [B]" if owned else ("FOR SALE $%d [B]" % int(data.get("cost", 0)))]
	sign_lbl.font_size = 34
	sign_lbl.outline_size = 10
	sign_lbl.modulate = accent
	sign_lbl.position = Vector3(0.0, 3.85, 0.25)
	sign_lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	door_node.add_child(sign_lbl)

	# Build dedicated walkable 3D interior room in sky pocket (y = 260, spaced 36 m on X)
	var base_y: float = float(_cfg.get("interior_base_y", INTERIOR_Y))
	var room_origin := Vector3(-120.0 + float(slot_idx) * 36.0, base_y, -120.0)
	var room_info: Dictionary = _build_interior_room(prop_id, pname, is_crib, accent, room_origin)

	var entry_trigger: Vector3 = door_node.global_transform * Vector3(0.0, 0.0, 1.35)
	_entries[key] = {
		"key": key,
		"kind": kind,
		"id": prop_id,
		"name": pname,
		"door_pos": entry_trigger,
		"door_exit_pos": door_node.global_transform * Vector3(0.0, 0.15, 2.2),
		"door_yaw": yaw,
		"ring_mat": ring_mat,
		"sign_lbl": sign_lbl,
		"room_origin": room_origin,
		"spawn_pos": room_info["spawn_pos"],
		"stations": room_info["stations"],
	}


func _build_interior_room(prop_id: String, pname: String, is_crib: bool, accent: Color, origin: Vector3) -> Dictionary:
	var room := Node3D.new()
	room.name = "Interior_%s" % prop_id
	room.position = origin
	_interiors_holder.add_child(room)

	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	room.add_child(body)

	var w: float = 12.0 if is_crib else 14.0
	var d: float = 10.0 if is_crib else 12.0
	var h: float = 3.8 if is_crib else 4.4

	var floor_mat := _mat(Color(0.32, 0.22, 0.14) if is_crib else Color(0.09, 0.09, 0.12), 0.42 if is_crib else 0.22, 0.05 if is_crib else 0.25)
	var wall_mat := _mat(Color(0.84, 0.80, 0.74) if is_crib else Color(0.12, 0.10, 0.16), 0.78, 0.0)
	var ceil_mat := _mat(Color(0.90, 0.88, 0.85) if is_crib else Color(0.07, 0.06, 0.10), 0.85, 0.0)
	var wood_mat := _mat(Color(0.24, 0.15, 0.10), 0.55, 0.05)
	var fabric_mat := _mat(Color(0.18, 0.24, 0.34) if is_crib else Color(0.45, 0.10, 0.28), 0.85, 0.0)
	var metal_mat := _mat(Color(0.55, 0.58, 0.62), 0.28, 0.82)
	var neon_mat := _mat(Color.BLACK, 0.2, 0.0)
	neon_mat.emission_enabled = true
	neon_mat.emission = accent
	neon_mat.emission_energy_multiplier = 3.0

	# Shell geometry + collision (floor, ceiling, 4 walls)
	_add_solid_box(room, body, "Floor", Vector3(w, 0.4, d), Vector3(0.0, -0.2, 0.0), floor_mat)
	_add_solid_box(room, body, "Ceiling", Vector3(w, 0.3, d), Vector3(0.0, h + 0.15, 0.0), ceil_mat)
	_add_solid_box(room, body, "WallN", Vector3(w, h, 0.35), Vector3(0.0, h * 0.5, -d * 0.5), wall_mat)
	_add_solid_box(room, body, "WallS", Vector3(w, h, 0.35), Vector3(0.0, h * 0.5, d * 0.5), wall_mat)
	_add_solid_box(room, body, "WallW", Vector3(0.35, h, d), Vector3(-w * 0.5, h * 0.5, 0.0), wall_mat)
	_add_solid_box(room, body, "WallE", Vector3(0.35, h, d), Vector3(w * 0.5, h * 0.5, 0.0), wall_mat)

	# Interior warm/club lights (2 shadowless OmniLight3Ds for clean 60 FPS)
	for lx in [-w * 0.24, w * 0.24]:
		var lt := OmniLight3D.new()
		lt.position = Vector3(lx, h - 0.55, 0.0)
		lt.light_color = Color(1.0, 0.92, 0.80) if is_crib else accent.lerp(Color.WHITE, 0.35)
		lt.light_energy = 2.6 if is_crib else 3.2
		lt.omni_range = 16.0
		lt.shadow_enabled = false
		room.add_child(lt)

	# Exit door on south wall (+Z)
	var exit_door_mat := _mat(Color(0.22, 0.14, 0.10), 0.5, 0.1)
	_add_box(room, "ExitDoor", Vector3(1.6, 2.5, 0.14), Vector3(0.0, 1.25, d * 0.5 - 0.22), exit_door_mat)
	_add_box(room, "ExitSign", Vector3(1.1, 0.24, 0.08), Vector3(0.0, 2.75, d * 0.5 - 0.24), neon_mat)

	var stations: Array[Dictionary] = []
	stations.append({"action": "exit", "label": "Exit %s to Street [B]" % pname, "pos": origin + Vector3(0.0, 0.0, d * 0.5 - 1.1)})

	if is_crib:
		# Panoramic coastal window panel on north wall
		var win_mat := _mat(Color(0.18, 0.44, 0.68), 0.1, 0.2)
		win_mat.emission_enabled = true
		win_mat.emission = Color(0.28, 0.56, 0.82)
		win_mat.emission_energy_multiplier = 1.1
		_add_box(room, "WindowView", Vector3(5.6, 2.1, 0.08), Vector3(0.0, 2.0, -d * 0.5 + 0.22), win_mat)
		# Rug + Sofa + Coffee Table + TV
		_add_box(room, "Rug", Vector3(4.2, 0.03, 3.0), Vector3(-2.4, 0.02, 0.4), _mat(Color(0.52, 0.46, 0.40), 0.92, 0.0))
		_add_solid_box(room, body, "Sofa", Vector3(2.8, 0.85, 1.0), Vector3(-2.4, 0.42, -0.6), fabric_mat)
		_add_solid_box(room, body, "CoffeeTable", Vector3(1.6, 0.45, 0.8), Vector3(-2.4, 0.22, 0.8), wood_mat)
		_add_box(room, "BigTV", Vector3(2.2, 1.2, 0.10), Vector3(-2.4, 1.7, -d * 0.5 + 0.28), _mat(Color(0.05, 0.06, 0.08), 0.15, 0.4))
		# Bed (Rest & Heal station)
		_add_solid_box(room, body, "BedBase", Vector3(2.3, 0.55, 2.6), Vector3(3.4, 0.28, -2.5), wood_mat)
		_add_box(room, "Mattress", Vector3(2.15, 0.28, 2.45), Vector3(3.4, 0.68, -2.5), _mat(Color(0.92, 0.90, 0.86), 0.85, 0.0))
		_add_box(room, "Pillow", Vector3(1.7, 0.18, 0.55), Vector3(3.4, 0.86, -3.3), fabric_mat)
		_add_station_marker(room, Vector3(2.0, 0.0, -2.5), Color(0.25, 0.95, 0.58), "REST & HEAL [B]")
		stations.append({"action": "rest", "label": "Rest at %s (Advance Day + Full Health) [B]" % pname, "pos": origin + Vector3(2.0, 0.0, -2.5)})
		# Weapon Stash (Refill Ammo station)
		_add_solid_box(room, body, "WeaponCrate", Vector3(1.8, 0.85, 0.8), Vector3(-4.5, 0.42, -3.2), metal_mat)
		_add_box(room, "CrateGlow", Vector3(1.6, 0.08, 0.6), Vector3(-4.5, 0.88, -3.2), neon_mat)
		_add_station_marker(room, Vector3(-3.6, 0.0, -2.6), Color(1.0, 0.78, 0.22), "WEAPON STASH [B]")
		stations.append({"action": "ammo", "label": "Refill All Weapon Ammo [B]", "pos": origin + Vector3(-3.6, 0.0, -2.6)})
		# Framed wall art + Waterfront Sports Fast-Travel Desk
		_add_box(room, "ArtFrame", Vector3(2.2, 1.1, 0.08), Vector3(w * 0.5 - 0.22, 2.0, 1.2), neon_mat)
		_add_solid_box(room, body, "TravelDesk", Vector3(0.9, 0.9, 1.4), Vector3(w * 0.5 - 0.8, 0.45, 2.4), wood_mat)
		_add_station_marker(room, Vector3(w * 0.5 - 1.8, 0.0, 2.4), Color(0.28, 0.88, 1.0), "SPORTS PARK WARP [B]")
		stations.append({"action": "warp_sports", "label": "Fast-Travel to Waterfront Sports Park [B]", "pos": origin + Vector3(w * 0.5 - 1.8, 0.0, 2.4)})
	else:
		# Neon dancefloor center + animated overhead light rig
		var dance_mat := _mat(Color(0.10, 0.04, 0.16), 0.18, 0.4)
		dance_mat.emission_enabled = true
		dance_mat.emission = accent * 0.65
		dance_mat.emission_energy_multiplier = 1.6
		_add_box(room, "DanceFloor", Vector3(5.6, 0.04, 5.2), Vector3(0.0, 0.02, 0.5), dance_mat)
		var rig := Node3D.new()
		rig.position = Vector3(0.0, h - 0.45, 0.5)
		room.add_child(rig)
		_add_box(rig, "LightTruss", Vector3(3.8, 0.12, 0.12), Vector3.ZERO, metal_mat)
		var cyan_m := _mat(Color(0.2, 0.95, 1.0), 0.2, 0.0)
		cyan_m.emission_enabled = true
		cyan_m.emission = Color(0.2, 0.95, 1.0)
		cyan_m.emission_energy_multiplier = 4.2
		_add_box(rig, "SpinBeamL", Vector3(0.42, 0.18, 0.24), Vector3(-1.6, -0.14, 0.0), neon_mat)
		_add_box(rig, "SpinBeamR", Vector3(0.42, 0.18, 0.24), Vector3(1.6, -0.14, 0.0), cyan_m)
		_club_rigs.append(rig)
		# DJ Booth + DJ Figure on north wall
		_add_solid_box(room, body, "DJStage", Vector3(4.8, 0.45, 2.2), Vector3(0.0, 0.22, -4.4), wood_mat)
		_add_solid_box(room, body, "DJDesk", Vector3(2.8, 1.05, 0.85), Vector3(0.0, 0.95, -3.8), metal_mat)
		_add_box(room, "DJNeon", Vector3(2.6, 0.18, 0.10), Vector3(0.0, 1.48, -3.35), neon_mat)
		_add_box(room, "DJTorso", Vector3(0.45, 0.62, 0.26), Vector3(0.0, 1.42, -4.45), fabric_mat)
		_add_box(room, "DJHead", Vector3(0.24, 0.24, 0.24), Vector3(0.0, 1.90, -4.45), _mat(Color(0.74, 0.56, 0.44), 0.6, 0.0))
		# Bar counter + barstools on west wall
		_add_solid_box(room, body, "BarCounter", Vector3(1.1, 1.1, 6.2), Vector3(-5.2, 0.55, 0.2), wood_mat)
		_add_box(room, "BarTop", Vector3(1.25, 0.08, 6.4), Vector3(-5.2, 1.12, 0.2), neon_mat)
		for sz in [-2.0, -0.5, 1.0, 2.5]:
			_add_box(room, "StoolSeat", Vector3(0.42, 0.10, 0.42), Vector3(-4.15, 0.72, float(sz)), fabric_mat)
			_add_box(room, "StoolLeg", Vector3(0.09, 0.70, 0.09), Vector3(-4.15, 0.35, float(sz)), metal_mat)
		# Wall Safe (Collect Cash) on east wall
		_add_solid_box(room, body, "WallSafe", Vector3(0.9, 1.25, 0.9), Vector3(5.8, 0.62, -2.2), metal_mat)
		_add_station_marker(room, Vector3(4.8, 0.0, -2.2), Color(0.24, 0.96, 0.52), "VENUE SAFE [B]")
		stations.append({"action": "safe", "label": "Collect Safe Cash [B]", "pos": origin + Vector3(4.8, 0.0, -2.2)})
		# Upgrade Terminal on east wall
		_add_solid_box(room, body, "UpgradeDesk", Vector3(0.9, 1.1, 1.3), Vector3(5.8, 0.55, 1.8), fabric_mat)
		_add_station_marker(room, Vector3(4.8, 0.0, 1.8), Color(0.28, 0.86, 1.0), "UPGRADE VENUE [B]")
		stations.append({"action": "upgrade", "label": "Upgrade Venue Tier [B]", "pos": origin + Vector3(4.8, 0.0, 1.8)})

	return {"spawn_pos": origin + Vector3(0.0, 0.2, d * 0.5 - 2.2), "stations": stations}


func _add_station_marker(parent: Node3D, local_pos: Vector3, col: Color, title: String) -> void:
	var m := _mat(Color.BLACK, 0.3, 0.0)
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = 2.6
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.55
	tm.outer_radius = 0.68
	tm.rings = 20
	tm.ring_segments = 6
	ring.mesh = tm
	ring.material_override = m
	ring.position = local_pos + Vector3(0.0, 0.05, 0.0)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(ring)
	var lbl := Label3D.new()
	lbl.text = title
	lbl.font_size = 26
	lbl.outline_size = 8
	lbl.modulate = col
	lbl.position = local_pos + Vector3(0.0, 1.75, 0.0)
	lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	parent.add_child(lbl)


# ======================================================================
# Interaction loop
# ======================================================================

func _process(delta: float) -> void:
	if not _built or _paused or not is_instance_valid(_player):
		return
	_ring_t += delta
	var pulse: float = 2.4 + 1.1 * sin(_ring_t * 3.0)
	for e in _entries.values():
		var rm: StandardMaterial3D = e["ring_mat"] as StandardMaterial3D
		if rm != null:
			rm.emission_energy_multiplier = pulse
	for rig in _club_rigs:
		if is_instance_valid(rig):
			rig.rotation.y = _ring_t * 1.4
	if is_instance_valid(_room_banner):
		_room_banner.visible = not _inside_key.is_empty()

	if _in_vehicle or _transitioning:
		_set_prompt("")
		_near_action = {}
		return

	var ppos: Vector3 = _player.global_position
	var radius: float = float(_cfg.get("interact_radius_m", 3.4))
	_near_action = {}

	if not _inside_key.is_empty():
		var ent: Dictionary = _entries.get(_inside_key, {})
		if not ent.is_empty():
			var best_d: float = radius
			for st in ent["stations"]:
				var sp: Vector3 = st["pos"] as Vector3
				var dist: float = Vector2(ppos.x - sp.x, ppos.z - sp.z).length()
				if dist < best_d:
					best_d = dist
					_near_action = {"mode": "station", "entry": ent, "station": st}
			if not _near_action.is_empty():
				_set_prompt(_format_station_prompt(ent, _near_action["station"] as Dictionary))
			else:
				_set_prompt("")
		return

	# Outside: scan street doorways
	var best_door_d: float = radius
	for e in _entries.values():
		var dp: Vector3 = e["door_pos"] as Vector3
		var dist: float = Vector2(ppos.x - dp.x, ppos.z - dp.z).length()
		if absf(ppos.y - dp.y) < 4.0 and dist < best_door_d:
			best_door_d = dist
			_near_action = {"mode": "door", "entry": e}
	if not _near_action.is_empty():
		_set_prompt(_format_door_prompt(_near_action["entry"] as Dictionary))
	else:
		_set_prompt("")


func _unhandled_input(event: InputEvent) -> void:
	if not _built or _paused or _in_vehicle or _transitioning:
		return
	if event.is_action_pressed(INTERACT_ACTION) and not _near_action.is_empty():
		_execute_near_action()
		get_viewport().set_input_as_handled()


func _execute_near_action() -> void:
	var mode: String = str(_near_action.get("mode", ""))
	var ent: Dictionary = _near_action["entry"] as Dictionary
	if mode == "door":
		var prop: Dictionary = _get_live_prop(ent)
		if bool(prop.get("owned", false)):
			_enter_building(ent)
		else:
			_try_buy_property(ent, prop)
	elif mode == "station":
		var st: Dictionary = _near_action["station"] as Dictionary
		var act: String = str(st.get("action", ""))
		match act:
			"exit":
				_exit_building(ent)
			"rest":
				if is_instance_valid(_cribs_mod) and _cribs_mod.has_method("rest_at_crib"):
					_cribs_mod.call("rest_at_crib", str(ent["id"]))
				if is_instance_valid(_police_mod) and _police_mod.has_method("heal_player"):
					_police_mod.call("heal_player", 100.0)
			"ammo":
				if is_instance_valid(_arsenal_mod) and _arsenal_mod.has_method("refill_ammo"):
					_arsenal_mod.call("refill_ammo")
					_notify("Arsenal ammo refilled at %s!" % str(ent["name"]))
			"warp_sports":
				_inside_key = ""
				_teleport_with_fade(SPORTS_PARK_POS, "Fast-Traveled to Iron Bay Waterfront Sports Park! [J] / [N]")
			"safe":
				if is_instance_valid(_nightlife_mod) and _nightlife_mod.has_method("collect_safe"):
					var got: int = int(_nightlife_mod.call("collect_safe", str(ent["id"])))
					if got <= 0:
						_notify("Safe is empty — rest at a crib to advance the day for income.")
			"upgrade":
				if is_instance_valid(_nightlife_mod) and _nightlife_mod.has_method("upgrade_venue"):
					if not bool(_nightlife_mod.call("upgrade_venue", str(ent["id"]))):
						_notify("Cannot upgrade right now (max tier or insufficient cash).")


func _try_buy_property(ent: Dictionary, prop: Dictionary) -> void:
	var ok: bool = false
	if str(ent["kind"]) == "crib" and is_instance_valid(_cribs_mod):
		ok = bool(_cribs_mod.call("purchase_crib", str(ent["id"])))
	elif str(ent["kind"]) == "venue" and is_instance_valid(_nightlife_mod):
		ok = bool(_nightlife_mod.call("purchase_venue", str(ent["id"])))
	if ok:
		_refresh_door_visual(ent, true)
	else:
		var cost: int = int(prop.get("cost", 0))
		_notify("Not enough cash for %s ($%d required)." % [str(ent["name"]), cost])


func _refresh_door_visual(ent: Dictionary, owned: bool) -> void:
	var col: Color = Color(0.24, 0.96, 0.62) if owned else Color(1.0, 0.78, 0.22)
	var rm: StandardMaterial3D = ent["ring_mat"] as StandardMaterial3D
	if rm != null:
		rm.emission = col
	var lbl: Label3D = ent["sign_lbl"] as Label3D
	if is_instance_valid(lbl):
		lbl.text = "%s\nENTER [B]" % str(ent["name"]).to_upper()
		lbl.modulate = col


func _enter_building(ent: Dictionary) -> void:
	_return_pos = ent["door_exit_pos"] as Vector3
	_inside_key = str(ent["key"])
	if is_instance_valid(_room_banner):
		var prop: Dictionary = _get_live_prop(ent)
		var sub: String = "OWNED CRIB" if str(ent["kind"]) == "crib" else ("TIER %d NIGHTCLUB" % int(prop.get("tier", 1)))
		_room_banner.text = "%s  —  %s" % [str(ent["name"]).to_upper(), sub]
	_teleport_with_fade(ent["spawn_pos"] as Vector3, "Entered %s" % str(ent["name"]))


func _exit_building(ent: Dictionary) -> void:
	var dst: Vector3 = _return_pos if _return_pos.length_squared() > 0.1 else (ent["door_exit_pos"] as Vector3)
	_inside_key = ""
	_teleport_with_fade(dst, "Exited %s" % str(ent["name"]))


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


func _get_live_prop(ent: Dictionary) -> Dictionary:
	var id: String = str(ent["id"])
	if str(ent["kind"]) == "crib" and is_instance_valid(_cribs_mod):
		var d: Dictionary = _cribs_mod.get("cribs") as Dictionary
		return d.get(id, {}) as Dictionary
	if str(ent["kind"]) == "venue" and is_instance_valid(_nightlife_mod):
		var d2: Dictionary = _nightlife_mod.get("venues") as Dictionary
		return d2.get(id, {}) as Dictionary
	return {}


func _format_door_prompt(ent: Dictionary) -> String:
	var prop: Dictionary = _get_live_prop(ent)
	var pname: String = str(ent["name"])
	if bool(prop.get("owned", false)):
		return "[B]  Enter %s" % pname
	var cost: int = int(prop.get("cost", 0))
	if str(ent["kind"]) == "venue":
		return "[B]  Buy %s — $%d  (Income $%d/day)" % [pname, cost, int(prop.get("base_daily_income", 0))]
	return "[B]  Buy Crib: %s — $%d" % [pname, cost]


func _format_station_prompt(ent: Dictionary, st: Dictionary) -> String:
	var act: String = str(st.get("action", ""))
	if act == "safe":
		var prop: Dictionary = _get_live_prop(ent)
		return "[B]  Collect Safe Cash ($%d available)" % int(prop.get("safe_cash", 0))
	if act == "upgrade":
		var prop: Dictionary = _get_live_prop(ent)
		var tier: int = int(prop.get("tier", 1))
		var mx: int = int(prop.get("max_tier", 3))
		if tier >= mx:
			return "%s is MAX Tier %d" % [str(ent["name"]), mx]
		var up_cost: int = int(prop.get("cost", 0)) * tier / 2
		return "[B]  Upgrade %s to Tier %d ($%d)" % [str(ent["name"]), tier + 1, up_cost]
	return str(st.get("label", "[B] Interact"))


# ======================================================================
# HUD & Geometry helpers
# ======================================================================

func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.name = "BuildingInteriorsHUD"
	_hud.layer = 14
	add_child(_hud)

	_prompt_panel = PanelContainer.new()
	_prompt_panel.anchor_left = 0.5
	_prompt_panel.anchor_right = 0.5
	_prompt_panel.anchor_top = 1.0
	_prompt_panel.anchor_bottom = 1.0
	_prompt_panel.offset_left = -240.0
	_prompt_panel.offset_right = 240.0
	_prompt_panel.offset_top = -126.0
	_prompt_panel.offset_bottom = -86.0
	_prompt_panel.visible = false
	_prompt_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.07, 0.11, 0.84)
	sb.border_color = Color(0.28, 0.92, 0.64, 0.85)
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

	_room_banner = Label.new()
	_room_banner.anchor_left = 0.5
	_room_banner.anchor_right = 0.5
	_room_banner.offset_left = -220.0
	_room_banner.offset_right = 220.0
	_room_banner.offset_top = 74.0
	_room_banner.offset_bottom = 98.0
	_room_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_room_banner.add_theme_font_size_override("font_size", 15)
	_room_banner.add_theme_color_override("font_color", Color(0.95, 0.88, 0.52, 0.94))
	_room_banner.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	_room_banner.add_theme_constant_override("outline_size", 4)
	_room_banner.visible = false
	_room_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_room_banner)

	_fade_rect = ColorRect.new()
	_fade_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade_rect.color = Color(0.0, 0.0, 0.0, 0.0)
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_fade_rect)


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


func _add_solid_box(parent: Node3D, body: StaticBody3D, nm: String, sz: Vector3, pos: Vector3, mat: Material) -> void:
	_add_box(parent, nm, sz, pos, mat)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = sz
	cs.shape = bs
	cs.position = pos
	body.add_child(cs)


func _notify(msg: String) -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null and bus.has_method("notify"):
		bus.call("notify", msg, 3.0)


func _read_json(path: String) -> Dictionary:
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	return parsed as Dictionary if parsed is Dictionary else {}
