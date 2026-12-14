## Iron Bay Shops, Luxury Dealership, Clothing Boutiques, Muscle Beach Gym & City Directory v1.0.0.
## Plug-in ActivityModule: zero frozen core edits, --disable-module=bay_shops safe.
## Hotkey O: Interact at any store/dealership/gym/exotic car, OR open the Iron Bay Directory & GPS Fast-Travel.
## Hotkey P: Toggle Hover-Flight Mode while driving the AeroVolt Sky-Roadster!
extends "res://scripts/core/activity_module.gd"

const AeroVehicleScript = preload("res://modules/bay_shops/aero_vehicle.gd")
const VERSION: String = "1.0.0"
const INTERACT_ACTION: String = "world_interact"
const FLIGHT_ACTION: String = "flight_toggle"
const DESCEND_ACTION: String = "flight_descend"

const ARMORY_CATALOG: Array = [
	{"id": "pistol", "name": "Bay Service Pistol", "price": 450, "kind": "weapon"},
	{"id": "heavy_pistol", "name": "Hand Cannon", "price": 1100, "kind": "weapon"},
	{"id": "shotgun", "name": "Pump Breacher Shotgun", "price": 1200, "kind": "weapon"},
	{"id": "smg", "name": "Harbor SMG", "price": 1500, "kind": "weapon"},
	{"id": "rifle", "name": "Carbine Rifle", "price": 2200, "kind": "weapon"},
	{"id": "auto_shotgun", "name": "Drum Auto-Shotgun", "price": 3200, "kind": "weapon"},
	{"id": "battle_rifle", "name": "Battle Rifle", "price": 3800, "kind": "weapon"},
	{"id": "lmg", "name": "Belt-Fed LMG", "price": 5500, "kind": "weapon"},
	{"id": "sniper", "name": "Heavy Sniper", "price": 6500, "kind": "weapon"},
	{"id": "ray_gun", "name": "Wonder Blaster", "price": 12000, "kind": "weapon"},
	{"id": "armor_light", "name": "Light Kevlar Vest (+50% Armor)", "price": 400, "kind": "armor", "amount": 50.0},
	{"id": "armor_heavy", "name": "Heavy Tactical Armor (+100% Armor)", "price": 750, "kind": "armor", "amount": 100.0},
	{"id": "medkit", "name": "Trauma Medkit (100% Health)", "price": 200, "kind": "heal", "amount": 100.0},
]

const LUXURY_CARS: Array = [
	{"id": "aurelia", "name": "Aurelia V12 Spyder", "price": 3800, "speed": 42.0, "can_fly": false, "color": Color(0.86, 0.10, 0.14), "accent": Color(1.0, 0.80, 0.22)},
	{"id": "valkyrie", "name": "Valkyrie Apex GT", "price": 5500, "speed": 48.0, "can_fly": false, "color": Color(0.10, 0.11, 0.14), "accent": Color(0.98, 0.78, 0.18)},
	{"id": "sovereign", "name": "Sovereign Diamond Coupe", "price": 7200, "speed": 45.0, "can_fly": false, "color": Color(0.95, 0.96, 0.98), "accent": Color(0.24, 0.85, 1.0)},
	{"id": "aerovolt", "name": "AeroVolt Sky-Roadster (FLYING EV!)", "price": 9500, "speed": 50.0, "can_fly": true, "color": Color(0.88, 0.92, 0.97), "accent": Color(0.14, 0.94, 1.0)},
]

const OUTFITS: Array = [
	{"id": "miami_noir", "name": "Miami Noir (Default)", "price": 0, "jacket": Color(0.11, 0.13, 0.17), "tee": Color(0.90, 0.87, 0.81), "pants": Color(0.14, 0.17, 0.24), "shoe": Color(0.15, 0.16, 0.19)},
	{"id": "crown_23", "name": "Crown 23 Purple & Gold", "price": 350, "jacket": Color(0.34, 0.12, 0.56), "tee": Color(0.98, 0.78, 0.14), "pants": Color(0.14, 0.10, 0.22), "shoe": Color(0.96, 0.82, 0.20)},
	{"id": "titletown_gg", "name": "Green & Gold Varsity", "price": 350, "jacket": Color(0.08, 0.34, 0.14), "tee": Color(0.98, 0.80, 0.10), "pants": Color(0.12, 0.16, 0.14), "shoe": Color(0.96, 0.80, 0.16)},
	{"id": "spec_ops", "name": "Tactical Spec-Ops", "price": 600, "jacket": Color(0.06, 0.07, 0.08), "tee": Color(0.16, 0.18, 0.20), "pants": Color(0.08, 0.09, 0.10), "shoe": Color(0.06, 0.06, 0.07)},
	{"id": "white_vice", "name": "White Vice Blazer", "price": 500, "jacket": Color(0.94, 0.94, 0.96), "tee": Color(0.10, 0.86, 0.82), "pants": Color(0.90, 0.90, 0.92), "shoe": Color(0.88, 0.88, 0.90)},
	{"id": "neon_cyber", "name": "Neon Cyber Street", "price": 800, "jacket": Color(0.86, 0.14, 0.58), "tee": Color(0.12, 0.92, 1.0), "pants": Color(0.09, 0.08, 0.16), "shoe": Color(0.14, 0.94, 1.0)},
]

const FAST_TRAVEL_DESTS: Array = [
	{"name": "Iron Bay Armory (Weapons & Armor)", "pos": Vector3(22.0, 0.3, 14.0)},
	{"name": "Iron Bay Exotics (Luxury + Flying EV)", "pos": Vector3(42.0, 0.3, 16.0)},
	{"name": "Bay Threads (Clothing Boutique)", "pos": Vector3(-24.0, 0.3, 22.0)},
	{"name": "Muscle Beach Outdoor Gym", "pos": Vector3(-56.0, 0.3, 18.0)},
	{"name": "Waterfront Sports (Crown 23 Hoops / Gridiron)", "pos": Vector3(-56.0, 0.3, -10.0)},
	{"name": "Iron Bay International Airport (South)", "pos": Vector3(80.0, 0.3, 232.0)},
	{"name": "Fort Iron Military Base (North-East)", "pos": Vector3(196.0, 0.3, -196.0)},
	{"name": "Starbay Orbital Starport (North-West)", "pos": Vector3(26.0, 0.3, -206.0)},
	{"name": "Iron Bay Yacht Shipyard & Jet Skis (West)", "pos": Vector3(-102.0, 0.3, -55.0)},
	{"name": "Iron Bay Customs (Paint & Turbo Shop)", "pos": Vector3(114.0, 0.3, -32.0)},
	{"name": "Grand Prix Car Racetrack (East)", "pos": Vector3(374.0, 0.3, 66.0)},
	{"name": "Motorcycle Superbike Track (East-South)", "pos": Vector3(374.0, 0.3, 226.0)},
	{"name": "Sky-Ring Air Race Course (Airport Tarmac)", "pos": Vector3(60.0, 0.3, 272.0)},
	{"name": "Skyline BASE-Jump Launch Deck (72m Parachute!)", "pos": Vector3(106.0, 72.4, 26.0)},
	{"name": "10x MEGAMAP: Redrock Canyon & Area-52 Airstrip (NW)", "pos": Vector3(-560.0, 0.5, -600.0)},
	{"name": "10x MEGAMAP: Pinecrest Highlands & Mt. Iron (NE)", "pos": Vector3(760.0, 0.5, -620.0)},
	{"name": "10x MEGAMAP: Mega-Harbor & Container Port (SE)", "pos": Vector3(740.0, 0.5, 680.0)},
	{"name": "10x MEGAMAP: South Coast Suburbs & Neon Pier (S)", "pos": Vector3(140.0, 0.5, 1080.0)},
	{"name": "10x MEGAMAP: Palm Isles Resort & Lighthouse (SW)", "pos": Vector3(-560.0, 0.5, 640.0)},
]

var _root: Node = null
var _holder: Node3D = null
var _player: CharacterBody3D = null
var _arsenal: Node = null
var _police: Node = null
var _bound: bool = false
var _paused: bool = false

var _kiosks: Array[Dictionary] = []        # {kind, name, pos}
var _owned_cars: PackedStringArray = []
var _owned_outfits: PackedStringArray = ["miami_noir"]
var _equipped_outfit: String = "miami_noir"
var _fitness_level: int = 0
var _spawned_cars: Array[CharacterBody3D] = []
var _active_exotic: CharacterBody3D = null
var _near_target: Dictionary = {}

# UI
var _hud: CanvasLayer = null
var _prompt_panel: PanelContainer = null
var _prompt_label: Label = null
var _modal: PanelContainer = null
var _modal_title: Label = null
var _modal_list: VBoxContainer = null
var _modal_open: bool = false


func _init() -> void:
	module_id = "bay_shops"
	display_name = "Iron Bay Shops & Exotics"
	version = VERSION


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_reg_key(INTERACT_ACTION, KEY_O)
	_reg_key(FLIGHT_ACTION, KEY_P)
	_reg_key(DESCEND_ACTION, KEY_I)
	_build_hud()
	print("BayShops v%s: module loaded (O = Shops/Directory, P = Hover-Flight)" % VERSION)


func register_world_nodes(root: Node) -> void:
	_root = root
	_bound = false
	_active_exotic = null
	_spawned_cars.clear()
	call_deferred("_bind")


func _bind() -> void:
	if not is_inside_tree() or not is_instance_valid(_root):
		return
	_bound = true
	_find_refs()
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null and bus.has_signal("pause_toggled") and not bus.is_connected("pause_toggled", _on_pause):
		bus.connect("pause_toggled", _on_pause)
	_build_all_venues()
	call_deferred("_apply_saved_outfit_and_fitness")


func _on_pause(p: bool) -> void:
	_paused = p
	if p and _modal_open:
		_close_modal()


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
		_police = reg.call("get_module", "police_v2") as Node


func save_state() -> Dictionary:
	return {
		"owned_cars": Array(_owned_cars),
		"owned_outfits": Array(_owned_outfits),
		"equipped_outfit": _equipped_outfit,
		"fitness_level": _fitness_level,
	}


func load_state(data: Dictionary) -> void:
	if not (data is Dictionary):
		return
	_owned_cars.clear()
	for c in data.get("owned_cars", []):
		_owned_cars.append(str(c))
	_owned_outfits.clear()
	for o in data.get("owned_outfits", ["miami_noir"]):
		_owned_outfits.append(str(o))
	if not _owned_outfits.has("miami_noir"):
		_owned_outfits.append("miami_noir")
	_equipped_outfit = str(data.get("equipped_outfit", "miami_noir"))
	_fitness_level = clampi(int(data.get("fitness_level", 0)), 0, 5)


# ======================================================================
# 3D Storefronts, Dealership, Clothing Boutiques, Muscle Beach Gym
# ======================================================================

func _build_all_venues() -> void:
	if is_instance_valid(_holder):
		_holder.queue_free()
	_kiosks.clear()
	_holder = Node3D.new()
	_holder.name = "IronBayShopsWorld"
	_root.add_child(_holder)

	# 2 Weapons & Armor Stores
	_build_storefront("armory", "IRON BAY ARMORY\nWEAPONS & ARMOR [O]", Vector3(26.5, 0.0, 14.0), PI * 0.5, Color(1.0, 0.52, 0.14))
	_build_storefront("armory", "WATERFRONT ARMORY\nWEAPONS & ARMOR [O]", Vector3(-28.5, 0.0, -6.0), -PI * 0.5, Color(1.0, 0.52, 0.14))

	# Luxury Car Dealership + Parked Display AeroVolt Sky-Roadster!
	_build_dealership(Vector3(46.0, 0.0, 16.0))

	# 2 Clothing Boutiques
	_build_storefront("clothing", "BAY THREADS\nCLOTHING STORE [O]", Vector3(-28.5, 0.0, 22.0), -PI * 0.5, Color(0.98, 0.28, 0.78))
	_build_storefront("clothing", "MIDTOWN THREADS\nCLOTHING STORE [O]", Vector3(120.5, 0.0, 18.0), -PI * 0.5, Color(0.98, 0.28, 0.78))

	# Outdoor Muscle Beach Gym
	_build_beach_gym(Vector3(-62.0, 0.05, 18.0))
	print("BayShops v%s: built 2 Armories, Exotics Dealership (+ Flying EV), 2 Clothing Stores, and Muscle Beach Gym" % VERSION)


func _build_storefront(kind: String, sign_txt: String, pos: Vector3, yaw: float, accent: Color) -> void:
	var n := Node3D.new()
	n.position = pos
	n.rotation.y = yaw
	_holder.add_child(n)

	var frame_m := _mat(Color(0.12, 0.13, 0.16), 0.36, 0.65)
	var glass_m := _mat(Color(0.10, 0.16, 0.22), 0.10, 0.35)
	glass_m.emission_enabled = true
	glass_m.emission = accent * 0.35
	glass_m.emission_energy_multiplier = 1.2
	var glow_m := _mat(accent, 0.2, 0.0)
	glow_m.emission_enabled = true
	glow_m.emission = accent
	glow_m.emission_energy_multiplier = 3.2

	_add_box(n, "Back", Vector3(4.6, 3.6, 0.4), Vector3(0.0, 1.8, -0.8), frame_m)
	_add_box(n, "Glass", Vector3(4.2, 2.8, 0.12), Vector3(0.0, 1.4, -0.4), glass_m)
	_add_box(n, "Canopy", Vector3(4.8, 0.25, 1.6), Vector3(0.0, 3.4, 0.2), frame_m)
	_add_box(n, "Neon", Vector3(4.7, 0.12, 0.12), Vector3(0.0, 3.55, 0.98), glow_m)
	var ring := _add_ring(n, Vector3(0.0, 0.07, 1.5), 1.05, glow_m)
	ring.name = "ShopRing"

	var lbl := Label3D.new()
	lbl.text = sign_txt
	lbl.font_size = 34
	lbl.outline_size = 10
	lbl.modulate = accent
	lbl.position = Vector3(0.0, 4.25, 0.5)
	lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	n.add_child(lbl)

	var trig: Vector3 = n.global_transform * Vector3(0.0, 0.0, 1.5)
	_kiosks.append({"kind": kind, "name": sign_txt.get_slice("\n", 0), "pos": trig})


func _build_dealership(pos: Vector3) -> void:
	var n := Node3D.new()
	n.position = pos
	n.rotation.y = -PI * 0.5
	_holder.add_child(n)

	var deck_m := _mat(Color(0.14, 0.15, 0.19), 0.22, 0.45)
	var gold_m := _mat(Color(1.0, 0.80, 0.22), 0.25, 0.65)
	gold_m.emission_enabled = true
	gold_m.emission = Color(1.0, 0.78, 0.20)
	gold_m.emission_energy_multiplier = 2.6
	var cyan_m := _mat(Color(0.14, 0.94, 1.0), 0.2, 0.0)
	cyan_m.emission_enabled = true
	cyan_m.emission = Color(0.14, 0.94, 1.0)
	cyan_m.emission_energy_multiplier = 3.2

	_add_box(n, "ShowroomFloor", Vector3(8.5, 0.16, 6.2), Vector3(0.0, 0.08, 0.0), deck_m)
	_add_box(n, "ShowroomRoof", Vector3(8.6, 0.28, 6.4), Vector3(0.0, 4.2, 0.0), deck_m)
	_add_box(n, "RoofNeon", Vector3(8.7, 0.14, 0.14), Vector3(0.0, 4.22, 3.2), cyan_m)
	for sx in [-4.0, 4.0]:
		for sz in [-2.8, 2.8]:
			_add_box(n, "Pillar", Vector3(0.24, 4.1, 0.24), Vector3(float(sx), 2.05, float(sz)), gold_m)
	_add_ring(n, Vector3(0.0, 0.18, 2.8), 1.2, gold_m)

	var lbl := Label3D.new()
	lbl.text = "IRON BAY EXOTICS\nLUXURY CARS & FLYING EV [O]"
	lbl.font_size = 38
	lbl.outline_size = 10
	lbl.modulate = Color(0.24, 0.94, 1.0)
	lbl.position = Vector3(0.0, 5.0, 2.2)
	lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	n.add_child(lbl)

	var trig: Vector3 = n.global_transform * Vector3(0.0, 0.0, 2.8)
	_kiosks.append({"kind": "dealership", "name": "Iron Bay Exotics", "pos": trig})

	# Pre-spawn a gleaming AeroVolt Sky-Roadster right on the curb so Richard sees & can inspect it immediately!
	_spawn_exotic_car(LUXURY_CARS[3] as Dictionary, Vector3(41.5, 0.25, 25.0), 0.0)


func _build_beach_gym(origin: Vector3) -> void:
	var g := Node3D.new()
	g.name = "MuscleBeachGym"
	g.position = origin
	_holder.add_child(g)

	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	g.add_child(body)

	var wood := _mat(Color(0.42, 0.28, 0.16), 0.78, 0.0)
	var steel := _mat(Color(0.58, 0.62, 0.68), 0.26, 0.85)
	var iron := _mat(Color(0.12, 0.13, 0.15), 0.48, 0.72)
	var red_pad := _mat(Color(0.76, 0.14, 0.16), 0.62, 0.05)
	var neon := _mat(Color(1.0, 0.78, 0.18), 0.2, 0.0)
	neon.emission_enabled = true
	neon.emission = Color(1.0, 0.72, 0.12)
	neon.emission_energy_multiplier = 3.2

	# Boardwalk gym platform
	_add_solid_box(g, body, "GymDeck", Vector3(12.0, 0.45, 11.0), Vector3(0.0, -0.22, 0.0), wood)
	# Archway sign
	_add_box(g, "ArchL", Vector3(0.24, 3.8, 0.24), Vector3(-4.8, 1.9, -4.8), steel)
	_add_box(g, "ArchR", Vector3(0.24, 3.8, 0.24), Vector3(4.8, 1.9, -4.8), steel)
	_add_box(g, "ArchTop", Vector3(9.8, 0.36, 0.30), Vector3(0.0, 3.8, -4.8), neon)
	# 2 Bench Press Racks with chrome barbells & weight plates
	for bx in [-2.8, 2.8]:
		_add_box(g, "BenchPad", Vector3(0.55, 0.14, 1.6), Vector3(float(bx), 0.55, -1.2), red_pad)
		_add_box(g, "BenchLeg", Vector3(0.45, 0.50, 0.9), Vector3(float(bx), 0.25, -1.2), iron)
		_add_box(g, "RackL", Vector3(0.10, 1.35, 0.10), Vector3(float(bx) - 0.6, 0.68, -1.8), steel)
		_add_box(g, "RackR", Vector3(0.10, 1.35, 0.10), Vector3(float(bx) + 0.6, 0.68, -1.8), steel)
		_add_box(g, "Barbell", Vector3(2.2, 0.06, 0.06), Vector3(float(bx), 1.25, -1.8), steel)
		_add_box(g, "PlateL", Vector3(0.14, 0.48, 0.48), Vector3(float(bx) - 0.95, 1.25, -1.8), iron)
		_add_box(g, "PlateR", Vector3(0.14, 0.48, 0.48), Vector3(float(bx) + 0.95, 1.25, -1.8), iron)
	# Pull-Up Bar Rig + Heavy Punching Bag
	_add_box(g, "PullL", Vector3(0.14, 2.7, 0.14), Vector3(-2.6, 1.35, 2.6), steel)
	_add_box(g, "PullR", Vector3(0.14, 2.7, 0.14), Vector3(0.2, 1.35, 2.6), steel)
	_add_box(g, "PullBar", Vector3(2.9, 0.08, 0.08), Vector3(-1.2, 2.65, 2.6), steel)
	_add_box(g, "BagPost", Vector3(0.16, 2.8, 0.16), Vector3(3.2, 1.4, 2.6), iron)
	_add_box(g, "BagArm", Vector3(0.95, 0.12, 0.12), Vector3(2.75, 2.72, 2.6), iron)
	_add_box(g, "PunchBag", Vector3(0.42, 1.25, 0.42), Vector3(2.35, 1.75, 2.6), red_pad)

	_add_ring(g, Vector3(0.0, 0.05, 0.4), 1.15, neon)
	var lbl := Label3D.new()
	lbl.text = "MUSCLE BEACH GYM\nPRESS [O] TO WORK OUT (+SPEED & HP)"
	lbl.font_size = 34
	lbl.outline_size = 10
	lbl.modulate = Color(1.0, 0.84, 0.22)
	lbl.position = Vector3(0.0, 4.5, -4.6)
	lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	g.add_child(lbl)

	_kiosks.append({"kind": "gym", "name": "Muscle Beach Gym", "pos": origin + Vector3(0.0, 0.0, 0.4)})
	_clear_gym_palms(origin)


func _clear_gym_palms(origin: Vector3) -> void:
	if not is_instance_valid(_root):
		return
	var r := Rect2(origin.x - 8.0, origin.z - 8.0, 16.0, 16.0)
	var palms: MultiMeshInstance3D = _root.find_child("IronBayPalms", true, false) as MultiMeshInstance3D
	if palms != null and palms.multimesh != null:
		var mm: MultiMesh = palms.multimesh
		var base_xf: Transform3D = palms.global_transform
		for i in range(mm.instance_count):
			var wp: Vector3 = base_xf * mm.get_instance_transform(i).origin
			if r.has_point(Vector2(wp.x, wp.z)):
				mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3(0.0, -50.0, 0.0)))
	var pcols: StaticBody3D = _root.find_child("PalmColliders", true, false) as StaticBody3D
	if pcols != null:
		for c in pcols.get_children():
			if c is CollisionShape3D:
				var wp: Vector3 = pcols.global_transform * (c as CollisionShape3D).position
				if r.has_point(Vector2(wp.x, wp.z)):
					(c as CollisionShape3D).disabled = true


# ======================================================================
# Interaction & Modals
# ======================================================================

func _process(_delta: float) -> void:
	if not _bound or _paused or not is_instance_valid(_player):
		return
	if is_instance_valid(_active_exotic) and _active_exotic.call("is_occupied"):
		_set_prompt("")
		return
	_active_exotic = null

	if _modal_open or (("in_vehicle" in _player) and bool(_player.get("in_vehicle"))):
		_set_prompt("")
		_near_target = {}
		return

	var ppos: Vector3 = _player.global_position
	_near_target = {}
	var best_d: float = 3.8
	# Check exotic cars first
	for car in _spawned_cars:
		if not is_instance_valid(car):
			continue
		var d: float = ppos.distance_to(car.global_position)
		if d < best_d:
			best_d = d
			_near_target = {"kind": "car", "car": car, "name": str(car.get("display_name"))}
	# Check stores & gym
	for k in _kiosks:
		var kp: Vector3 = k["pos"] as Vector3
		var d: float = Vector2(ppos.x - kp.x, ppos.z - kp.z).length()
		if absf(ppos.y - kp.y) < 4.0 and d < best_d:
			best_d = d
			_near_target = k

	if _near_target.is_empty():
		_set_prompt("")
	elif str(_near_target["kind"]) == "car":
		_set_prompt("[O]  Drive / Fly %s" % str(_near_target["name"]))
	elif str(_near_target["kind"]) == "gym":
		_set_prompt("[O]  Work Out at Muscle Beach (Fitness Lv %d/5)" % _fitness_level)
	else:
		_set_prompt("[O]  Open %s" % str(_near_target["name"]))


func _unhandled_input(event: InputEvent) -> void:
	if not _bound or _paused:
		return
	if event.is_action_pressed(FLIGHT_ACTION):
		if is_instance_valid(_active_exotic) and _active_exotic.call("is_occupied"):
			_active_exotic.call("toggle_flight")
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(INTERACT_ACTION):
		if _modal_open:
			_close_modal()
			get_viewport().set_input_as_handled()
			return
		if is_instance_valid(_active_exotic) and _active_exotic.call("is_occupied"):
			_active_exotic.call("exit_car")
			_active_exotic = null
			get_viewport().set_input_as_handled()
			return
		if not _near_target.is_empty():
			_activate_target(_near_target)
			get_viewport().set_input_as_handled()
			return
		# If another landmark/ladder module didn't claim O, open the Iron Bay City Directory & Fast-Travel GPS!
		if _player != null and not (("in_vehicle" in _player) and bool(_player.get("in_vehicle"))):
			if not _player.has_meta("world_interact_claimed") or not bool(_player.get_meta("world_interact_claimed")):
				_open_directory_modal()
				get_viewport().set_input_as_handled()


func _activate_target(tgt: Dictionary) -> void:
	var kind: String = str(tgt["kind"])
	match kind:
		"car":
			var car: CharacterBody3D = tgt["car"] as CharacterBody3D
			if is_instance_valid(car) and is_instance_valid(_player):
				car.call("enter_car", _player)
				_active_exotic = car
		"armory":
			_open_armory_modal()
		"dealership":
			_open_dealership_modal()
		"clothing":
			_open_clothing_modal()
		"gym":
			_do_gym_workout()


func _open_armory_modal() -> void:
	_prepare_modal("IRON BAY ARMORY — WEAPONS & ARMOR ($%d)" % _cash())
	for item in ARMORY_CATALOG:
		var d: Dictionary = item as Dictionary
		var label: String = "%s — $%d" % [str(d["name"]), int(d["price"])]
		if str(d["kind"]) == "weapon" and is_instance_valid(_arsenal) and _arsenal.has_method("has_weapon") and bool(_arsenal.call("has_weapon", str(d["id"]))):
			label = "%s [OWNED — Refill Ammo $%d]" % [str(d["name"]), maxi(100, int(d["price"]) / 10)]
		_add_modal_btn(label, func():
			_buy_armory_item(d)
			_open_armory_modal())
	_add_modal_btn("Close [O]", _close_modal)


func _buy_armory_item(d: Dictionary) -> void:
	var kind: String = str(d["kind"])
	var price: int = int(d["price"])
	if kind == "weapon":
		if is_instance_valid(_arsenal) and _arsenal.has_method("purchase_weapon"):
			_arsenal.call("purchase_weapon", str(d["id"]), price)
		return
	var sm: Node = get_node_or_null("/root/SaveManager")
	if sm == null or not bool(sm.call("spend_cash", price)):
		_notify("Need $%d for %s." % [price, str(d["name"])])
		return
	if kind == "armor" and is_instance_valid(_police) and _police.has_method("add_armor"):
		_police.call("add_armor", float(d["amount"]))
		_notify("Equipped %s!" % str(d["name"]))
	elif kind == "heal" and is_instance_valid(_police) and _police.has_method("heal_player"):
		_police.call("heal_player", float(d["amount"]))
		_notify("Health restored to 100%!")
	sm.call("save_game")


func _open_dealership_modal() -> void:
	_prepare_modal("IRON BAY EXOTICS SHOWROOM ($%d)" % _cash())
	for c in LUXURY_CARS:
		var spec: Dictionary = c as Dictionary
		var cid: String = str(spec["id"])
		var owned: bool = _owned_cars.has(cid)
		var txt: String = "%s  —  %s" % [str(spec["name"]), "SPAWN OWNED" if owned else ("BUY $%d" % int(spec["price"]))]
		_add_modal_btn(txt, func(): _buy_or_spawn_car(spec, false))
	_add_modal_btn("FREE TEST FLIGHT: AeroVolt Sky-Roadster (Press P to Fly!)", func():
		_buy_or_spawn_car(LUXURY_CARS[3] as Dictionary, true))
	_add_modal_btn("Close [O]", _close_modal)


func _buy_or_spawn_car(spec: Dictionary, free_test: bool) -> void:
	var cid: String = str(spec["id"])
	if not free_test and not _owned_cars.has(cid):
		var sm: Node = get_node_or_null("/root/SaveManager")
		var price: int = int(spec["price"])
		if sm == null or not bool(sm.call("spend_cash", price)):
			_notify("Need $%d for %s (or click FREE TEST FLIGHT!)." % [price, str(spec["name"])])
			return
		_owned_cars.append(cid)
		sm.call("save_game")
		_notify("Purchased %s!" % str(spec["name"]))
	_close_modal()
	var spawn_p: Vector3 = Vector3(41.5, 0.3, 18.0)
	if is_instance_valid(_player):
		spawn_p = _player.global_position + Vector3(-3.5, 0.3, 2.5)
	var car: CharacterBody3D = _spawn_exotic_car(spec, spawn_p, 0.0)
	if car != null and is_instance_valid(_player):
		car.call("enter_car", _player)
		_active_exotic = car


func _spawn_exotic_car(spec: Dictionary, pos: Vector3, yaw: float) -> CharacterBody3D:
	if not is_instance_valid(_holder):
		return null
	if _spawned_cars.size() >= 5:
		var old: CharacterBody3D = _spawned_cars.pop_front()
		if is_instance_valid(old) and not bool(old.call("is_occupied")):
			old.queue_free()
	var car: CharacterBody3D = AeroVehicleScript.new() as CharacterBody3D
	car.position = pos
	_holder.add_child(car)
	car.call("setup", spec, yaw)
	_spawned_cars.append(car)
	return car


func _open_clothing_modal() -> void:
	_prepare_modal("BAY THREADS BOUTIQUE ($%d)" % _cash())
	for o in OUTFITS:
		var spec: Dictionary = o as Dictionary
		var oid: String = str(spec["id"])
		var tag: String = "EQUIPPED" if oid == _equipped_outfit else ("EQUIP" if _owned_outfits.has(oid) else ("BUY $%d" % int(spec["price"])))
		_add_modal_btn("%s  [%s]" % [str(spec["name"]), tag], func():
			_buy_or_equip_outfit(spec)
			_open_clothing_modal())
	_add_modal_btn("Close [O]", _close_modal)


func _buy_or_equip_outfit(spec: Dictionary) -> void:
	var oid: String = str(spec["id"])
	if not _owned_outfits.has(oid):
		var sm: Node = get_node_or_null("/root/SaveManager")
		var price: int = int(spec["price"])
		if price > 0 and (sm == null or not bool(sm.call("spend_cash", price))):
			_notify("Need $%d for %s." % [price, str(spec["name"])])
			return
		_owned_outfits.append(oid)
	_equipped_outfit = oid
	_apply_outfit_to_hero(spec)
	var sm2: Node = get_node_or_null("/root/SaveManager")
	if sm2 != null and sm2.has_method("save_game"):
		sm2.call("save_game")
	_notify("Equipped outfit: %s!" % str(spec["name"]))


func _apply_saved_outfit_and_fitness() -> void:
	for o in OUTFITS:
		if str((o as Dictionary)["id"]) == _equipped_outfit:
			_apply_outfit_to_hero(o as Dictionary)
			break
	_apply_fitness_speed()


func _apply_outfit_to_hero(spec: Dictionary) -> void:
	if not is_instance_valid(_player):
		return
	var hero: Node3D = _player.get_node_or_null("IronBayHeroVisual") as Node3D
	if hero == null:
		return
	var jacket_col: Color = spec["jacket"] as Color
	var tee_col: Color = spec["tee"] as Color
	var pants_col: Color = spec["pants"] as Color
	var shoe_col: Color = spec["shoe"] as Color
	for n in hero.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi == null:
			continue
		var nm: String = str(mi.name)
		var target_c: Variant = null
		if nm in ["JacketTorso", "Shoulders", "ShoulderCap", "UpperSleeve"]:
			target_c = jacket_col
		elif nm in ["TeeFront"]:
			target_c = tee_col
		elif nm in ["Pelvis", "Thigh", "Knee", "Shin"]:
			target_c = pants_col
		elif nm in ["SneakerUpper", "SneakerStripe"]:
			target_c = shoe_col
		if target_c != null:
			var m := StandardMaterial3D.new()
			m.albedo_color = target_c as Color
			m.roughness = 0.55
			mi.material_override = m


func _do_gym_workout() -> void:
	if _fitness_level < 5:
		_fitness_level += 1
	_apply_fitness_speed()
	if is_instance_valid(_police) and _police.has_method("heal_player"):
		_police.call("heal_player", 100.0)
	var sm: Node = get_node_or_null("/root/SaveManager")
	if sm != null and sm.has_method("save_game"):
		sm.call("save_game")
	_notify("MUSCLE BEACH WORKOUT COMPLETE! Fitness Lv %d/5 (Sprint %.1f m/s) + 100%% HP!" % [_fitness_level, 9.5 + float(_fitness_level) * 0.9], 3.5)


func _apply_fitness_speed() -> void:
	if is_instance_valid(_player) and "sprint_speed" in _player:
		_player.set("sprint_speed", 9.5 + float(_fitness_level) * 0.9)
		_player.set("jump_velocity", 5.4 + float(_fitness_level) * 0.25)


func _open_directory_modal() -> void:
	_prepare_modal("IRON BAY DIRECTORY, VALET & FAST-TRAVEL  [O]")
	# Personal Valet Delivery (ported GTA/OpenCity valet delivery right beside the player!)
	_add_modal_btn("CALL VALET: Deliver AeroVolt Sky-Roadster Here (Free)", func():
		_close_modal()
		_valet_deliver_exotic(LUXURY_CARS[3] as Dictionary))
	for car_spec in LUXURY_CARS:
		var cs: Dictionary = car_spec as Dictionary
		var cid: String = str(cs["id"])
		if _owned_cars.has(cid) and cid != "aerovolt":
			_add_modal_btn("CALL VALET: Deliver My %s Here" % str(cs["name"]), func():
				_close_modal()
				_valet_deliver_exotic(cs))
	for dest in FAST_TRAVEL_DESTS:
		var d: Dictionary = dest as Dictionary
		_add_modal_btn("Go to: %s" % str(d["name"]), func():
			_close_modal()
			if is_instance_valid(_player):
				_player.global_position = d["pos"] as Vector3
				_player.velocity = Vector3.ZERO
				_player.reset_physics_interpolation()
				_notify("Arrived at %s!" % str(d["name"])))
	_add_modal_btn("Close [O]", _close_modal)


func _valet_deliver_exotic(spec: Dictionary) -> void:
	if not is_instance_valid(_player):
		return
	var yaw: float = _player.rotation.y
	var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var spawn_p: Vector3 = _player.global_position + fwd * 6.0
	spawn_p.y = maxf(0.25, _player.global_position.y + 0.25)
	_spawn_exotic_car(spec, spawn_p, yaw + PI * 0.5)
	_notify("VALET DELIVERED: %s parked right in front of you! Press [O] to drive/fly." % str(spec["name"]), 3.8)


# ======================================================================
# HUD & Geometry Helpers
# ======================================================================

func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.name = "BayShopsHUD"
	_hud.layer = 18
	add_child(_hud)

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.07, 0.11, 0.92)
	sb.border_color = Color(0.24, 0.92, 1.0, 0.88)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 16.0
	sb.content_margin_right = 16.0
	sb.content_margin_top = 10.0
	sb.content_margin_bottom = 10.0

	_prompt_panel = PanelContainer.new()
	_prompt_panel.anchor_left = 0.5
	_prompt_panel.anchor_right = 0.5
	_prompt_panel.anchor_top = 1.0
	_prompt_panel.anchor_bottom = 1.0
	_prompt_panel.offset_left = -245.0
	_prompt_panel.offset_right = 245.0
	_prompt_panel.offset_top = -126.0
	_prompt_panel.offset_bottom = -86.0
	_prompt_panel.visible = false
	_prompt_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt_panel.add_theme_stylebox_override("panel", sb)
	_hud.add_child(_prompt_panel)
	_prompt_label = Label.new()
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_label.add_theme_font_size_override("font_size", 15)
	_prompt_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt_panel.add_child(_prompt_label)

	_modal = PanelContainer.new()
	_modal.set_anchors_preset(Control.PRESET_CENTER)
	_modal.offset_left = -280.0
	_modal.offset_right = 280.0
	_modal.offset_top = -260.0
	_modal.offset_bottom = 260.0
	_modal.visible = false
	_modal.add_theme_stylebox_override("panel", sb)
	_hud.add_child(_modal)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 8)
	_modal.add_child(outer)
	_modal_title = Label.new()
	_modal_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_modal_title.add_theme_font_size_override("font_size", 19)
	_modal_title.add_theme_color_override("font_color", Color(0.98, 0.84, 0.28))
	outer.add_child(_modal_title)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(scroll)
	_modal_list = VBoxContainer.new()
	_modal_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_modal_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_modal_list)


func _prepare_modal(title: String) -> void:
	_modal_title.text = title
	for c in _modal_list.get_children():
		c.queue_free()
	_modal.visible = true
	_modal_open = true
	if DisplayServer.get_name() != "headless":
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func _add_modal_btn(txt: String, cb: Callable) -> void:
	var btn := Button.new()
	btn.text = txt
	btn.custom_minimum_size = Vector2(0.0, 34.0)
	btn.pressed.connect(cb)
	_modal_list.add_child(btn)


func _close_modal() -> void:
	_modal_open = false
	if is_instance_valid(_modal):
		_modal.visible = false


func _set_prompt(txt: String) -> void:
	if not is_instance_valid(_prompt_panel):
		return
	_prompt_panel.visible = not txt.is_empty()
	if not txt.is_empty():
		_prompt_label.text = txt


func _cash() -> int:
	var sm: Node = get_node_or_null("/root/SaveManager")
	return int(sm.call("get_cash")) if sm != null and sm.has_method("get_cash") else 0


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


func _add_ring(parent: Node3D, pos: Vector3, radius: float, mat: Material) -> MeshInstance3D:
	var r := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = radius - 0.14
	tm.outer_radius = radius
	tm.rings = 24
	tm.ring_segments = 6
	r.mesh = tm
	r.material_override = mat
	r.position = pos
	r.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(r)
	return r


func _reg_key(act: String, kc: Key) -> void:
	if not InputMap.has_action(act):
		InputMap.add_action(act)
		var ev := InputEventKey.new()
		ev.keycode = kc
		InputMap.action_add_event(act, ev)


func _notify(msg: String, dur: float = 3.2) -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null and bus.has_method("notify"):
		bus.call("notify", msg, dur)
