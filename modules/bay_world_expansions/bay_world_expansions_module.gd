## Iron Bay World Expansions v1.2.0:
##   1. Iron Bay International Airport (South: 310m lighted runway, glass terminal, ATC tower, flyable Executive Jet)
##   2. Fort Iron Military Base (North-East: PBR camo/concrete textures, dual open hangars, HQ bunker, helipad + flyable Gunship,
##      flyable Stealth Jet, 2 drivable Tanks, Humvee, rotating SAM missile batteries, firing range, field hospital, patrolling soldiers)
##   3. Starbay Orbital Starport & Overhead Space Station (North-West: PBR ribbed steel/weld textures, 44m Mega-Bay, 65m Star-Lifter
##      rocket + 75m catch tower + LIVE launch [O], 76m Rotating Orbital Space Station Ring at y=168m, Cryo Tank Farm + animated LOX
##      vapor plumes, Deep Space Dish Array, Recovery Chopper, Press Bleachers, Astronauts & Engineers, drivable 6x6 Cyber-Rover)
##   4. Iron Bay Shipyard & Marina (West Ocean: dry-dock gantry, floating piers, piloteable Super-Yachts & 4 Neon Jet Skis [O])
## Zero Z-fighting elevation ladder: decks y=0.16m, tarmac y=0.24m, markings y=0.30m.
extends "res://scripts/core/activity_module.gd"

const CraftScript = preload("res://modules/bay_world_expansions/water_and_air_craft.gd")
const RigBuilder = preload("res://modules/bay_citizens/citizen_rig_builder.gd")
const VERSION: String = "1.2.0"
const INTERACT_ACTION: String = "world_interact"
const SFX_RATE: int = 22050

const DECK_Y: float = 0.16
const TARMAC_Y: float = 0.24
const MARK_Y: float = 0.30

const LAUNCH_CONSOLE_POS := Vector3(26.0, DECK_Y, -222.0)
const MIL_SUPPLY_POS := Vector3(207.5, DECK_Y, -214.0)

var _root: Node = null
var _holder: Node3D = null
var _player: CharacterBody3D = null
var _police: Node = null
var _bound: bool = false
var _paused: bool = false

var _craft_list: Array[CharacterBody3D] = []
var _active_craft: CharacterBody3D = null
var _radar_dishes: Array[Node3D] = []
var _sam_turrets: Array[Node3D] = []
var _orbital_station: Node3D = null
var _cryo_puffs: Array[Dictionary] = []     # {mesh, base_pos, t, spd}
var _base_crew: Array[Dictionary] = []      # {node, rig, a, b, t, dir, spd, phase}

# Cached procedural PBR textures
var _tex_concrete: ImageTexture = null
var _tex_camo: ImageTexture = null
var _tex_ribbed: ImageTexture = null
var _tex_rocket: ImageTexture = null
var _tex_telemetry: ImageTexture = null

# Starbay Orbital Rocket Live Launch state
var _rocket_node: Node3D = null
var _rocket_flame: MeshInstance3D = null
var _rocket_light: OmniLight3D = null
var _rocket_pad_pos := Vector3(24.0, DECK_Y + 3.2, -272.0)
var _launch_state: String = "idle"
var _launch_t: float = 0.0
var _rocket_vel: float = 0.0

var _near_action: Dictionary = {}
var _sfx: AudioStreamPlayer = null
var _snd_roar: AudioStreamWAV = null
var _hud: CanvasLayer = null
var _prompt_panel: PanelContainer = null
var _prompt_label: Label = null


func _init() -> void:
	module_id = "bay_world_expansions"
	display_name = "Iron Bay World Expansions"
	version = VERSION


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_build_sfx()
	_build_hud()
	print("BayWorldExpansions v%s: module loaded (PBR Starbase + Space Station, Fort Iron Military Base, Airport, Marina)" % VERSION)


func _exit_tree() -> void:
	if is_instance_valid(_sfx):
		_sfx.stop()
		_sfx.stream = null


func register_world_nodes(root: Node) -> void:
	_root = root
	_bound = false
	_active_craft = null
	_craft_list.clear()
	_radar_dishes.clear()
	_sam_turrets.clear()
	_cryo_puffs.clear()
	_base_crew.clear()
	_orbital_station = null
	_launch_state = "idle"
	call_deferred("_bind")


func _bind() -> void:
	if not is_inside_tree() or not is_instance_valid(_root):
		return
	_bound = true
	_find_refs()
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null and bus.has_signal("pause_toggled") and not bus.is_connected("pause_toggled", _on_pause):
		bus.connect("pause_toggled", _on_pause)
	_ensure_procedural_textures()
	_build_all_districts()


func _on_pause(p: bool) -> void:
	_paused = p


func _find_refs() -> void:
	_player = null
	for n in get_tree().get_nodes_in_group("player"):
		if n is CharacterBody3D:
			_player = n as CharacterBody3D
			break
	var reg: Node = get_node_or_null("/root/ModuleRegistry")
	if reg != null and reg.has_method("get_module"):
		_police = reg.call("get_module", "police_v2") as Node


# ======================================================================
# Procedural PBR Surface Textures (Zero External Assets, 100% Crisp!)
# ======================================================================

func _ensure_procedural_textures() -> void:
	if _tex_concrete != null:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 4042

	# 1. Weathered Poured Concrete with Expansion Seams (128x128)
	var ci := Image.create(128, 128, false, Image.FORMAT_RGB8)
	for y in range(128):
		for x in range(128):
			var seam: bool = (x % 64 < 2) or (y % 64 < 2)
			var n: float = rng.randf_range(-0.045, 0.045)
			var b: float = (0.36 if seam else 0.56) + n
			ci.set_pixel(x, y, Color(b, b * 1.01, b * 0.99))
	_tex_concrete = ImageTexture.create_from_image(ci)

	# 2. Tactical Woodland/Olive Camouflage Texture (128x128)
	var cam := Image.create(128, 128, false, Image.FORMAT_RGB8)
	for y in range(128):
		for x in range(128):
			var w1: float = sin(float(x) * 0.09 + sin(float(y) * 0.07) * 1.8)
			var w2: float = cos(float(y) * 0.11 - cos(float(x) * 0.08) * 1.6)
			var v: float = w1 + w2
			var col: Color
			if v < -0.65:
				col = Color(0.14, 0.17, 0.12)
			elif v < 0.25:
				col = Color(0.24, 0.30, 0.20)
			elif v < 0.95:
				col = Color(0.32, 0.35, 0.24)
			else:
				col = Color(0.40, 0.38, 0.28)
			cam.set_pixel(x, y, col)
	_tex_camo = ImageTexture.create_from_image(cam)

	# 3. Corrugated / Ribbed Industrial Steel Siding (64x64)
	var rib := Image.create(64, 64, false, Image.FORMAT_RGB8)
	for y in range(64):
		for x in range(64):
			var stripe: float = 0.22 + 0.10 * sin(float(x) * TAU / 8.0)
			var seam_y: float = -0.06 if (y % 32 == 0) else 0.0
			var v: float = clampf(stripe + seam_y, 0.08, 0.45)
			rib.set_pixel(x, y, Color(v, v * 1.04, v * 1.12))
	_tex_ribbed = ImageTexture.create_from_image(rib)

	# 4. Brushed Stainless Rocket Hull with Ring Welds (64x128)
	var rok := Image.create(64, 128, false, Image.FORMAT_RGB8)
	for y in range(128):
		for x in range(64):
			var weld: bool = (y % 16 == 0)
			var brush: float = rng.randf_range(-0.025, 0.025)
			var v: float = (0.58 if weld else 0.84) + brush
			rok.set_pixel(x, y, Color(v * 0.98, v, v * 1.04))
	_tex_rocket = ImageTexture.create_from_image(rok)

	# 5. Glowing Orbital Telemetry Screen Wall (128x64)
	var tel := Image.create(128, 64, false, Image.FORMAT_RGB8)
	for y in range(64):
		for x in range(128):
			var grid: bool = (x % 16 == 0) or (y % 16 == 0)
			var curve_y: float = 32.0 - 18.0 * sin(float(x) * 0.065)
			var on_curve: bool = absf(float(y) - curve_y) < 1.8
			var bar: bool = (x > 8 and x < 42 and y > 44 and y < 56 and ((x / 4) % 2 == 0))
			if on_curve:
				tel.set_pixel(x, y, Color(0.25, 0.98, 1.0))
			elif bar:
				tel.set_pixel(x, y, Color(0.28, 1.0, 0.52))
			elif grid:
				tel.set_pixel(x, y, Color(0.08, 0.24, 0.34))
			else:
				tel.set_pixel(x, y, Color(0.03, 0.08, 0.14))
	_tex_telemetry = ImageTexture.create_from_image(tel)


func _pbr_mat(tex: Texture2D, tint: Color, rough: float, metal: float, triplanar_scale: float = 0.08) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = tint
	m.albedo_texture = tex
	m.roughness = rough
	m.metallic = metal
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(triplanar_scale, triplanar_scale, triplanar_scale)
	return m


# ======================================================================
# 1. Airport | 2. Military Base | 3. Starbay Starport + Space Station | 4. Marina
# ======================================================================

func _build_all_districts() -> void:
	if is_instance_valid(_holder):
		_holder.queue_free()
	_holder = Node3D.new()
	_holder.name = "IronBayWorldExpansions"
	_root.add_child(_holder)

	_build_airport()
	_build_military_base()
	_build_starport()
	_build_orbital_space_station()
	_build_shipyard_marina()
	print("BayWorldExpansions v%s: built PBR Starbase + Orbital Space Station, Fort Iron Military Base, Airport & Marina" % VERSION)


func _build_airport() -> void:
	var a := Node3D.new()
	a.name = "IronBayAirport"
	_holder.add_child(a)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	a.add_child(body)

	var tarmac := _mat(Color(0.16, 0.17, 0.19), 0.78, 0.0)
	var concrete := _pbr_mat(_tex_concrete, Color(0.95, 0.96, 0.98), 0.84, 0.0, 0.06)
	var glass := _mat(Color(0.14, 0.28, 0.42), 0.12, 0.65)
	var white := _mat(Color(0.94, 0.95, 0.96), 0.55, 0.0)
	var rwy_light := _emissive(Color(0.32, 0.96, 1.0), 3.6)

	_add_solid_box(a, body, "AirportDeck", Vector3(370.0, 1.16, 102.0), Vector3(150.0, DECK_Y - 0.58, 267.0), concrete)
	_add_box(a, "Runway", Vector3(310.0, 0.08, 24.0), Vector3(155.0, TARMAC_Y - 0.04, 296.0), tarmac)
	var rx: float = 12.0
	while rx < 300.0:
		_add_box(a, "RwyDash", Vector3(8.5, 0.06, 0.7), Vector3(rx, MARK_Y - 0.03, 296.0), white)
		_add_box(a, "RwyLightN", Vector3(0.4, 0.42, 0.4), Vector3(rx, DECK_Y + 0.21, 283.2), rwy_light)
		_add_box(a, "RwyLightS", Vector3(0.4, 0.42, 0.4), Vector3(rx, DECK_Y + 0.21, 308.8), rwy_light)
		rx += 22.0
	_add_solid_box(a, body, "TerminalMain", Vector3(72.0, 11.0, 22.0), Vector3(82.0, DECK_Y + 5.5, 240.0), concrete)
	_add_box(a, "TerminalGlass", Vector3(68.0, 7.2, 22.5), Vector3(82.0, DECK_Y + 5.8, 240.0), glass)
	_add_box(a, "TerminalRoof", Vector3(76.0, 0.8, 26.0), Vector3(82.0, DECK_Y + 11.4, 240.0), white)
	_add_sign(a, "IRON BAY INTERNATIONAL AIRPORT\nFLYABLE PRIVATE JET ON TARMAC [O]", Vector3(82.0, DECK_Y + 14.5, 228.0), Color(0.32, 0.94, 1.0), 54)
	_add_solid_box(a, body, "ATCShaft", Vector3(7.0, 28.0, 7.0), Vector3(144.0, DECK_Y + 14.0, 240.0), concrete)
	_add_box(a, "ATCCab", Vector3(11.0, 4.2, 11.0), Vector3(144.0, DECK_Y + 29.8, 240.0), glass)
	_add_box(a, "ATCRoof", Vector3(12.2, 0.8, 12.2), Vector3(144.0, DECK_Y + 32.3, 240.0), white)
	var radar := Node3D.new()
	radar.position = Vector3(144.0, DECK_Y + 34.0, 240.0)
	a.add_child(radar)
	_add_box(radar, "Dish", Vector3(4.2, 1.2, 0.35), Vector3.ZERO, white)
	_radar_dishes.append(radar)
	_build_airliner_display(a, Vector3(198.0, DECK_Y, 260.0))
	_spawn_craft("jet", "Iron Bay Executive Jet", Vector3(44.0, DECK_Y + 0.15, 272.0), PI * 0.5, Color(0.98, 0.78, 0.16))


func _build_airliner_display(parent: Node3D, pos: Vector3) -> void:
	var n := Node3D.new()
	n.position = pos
	parent.add_child(n)
	var white := _mat(Color(0.95, 0.96, 0.98), 0.22, 0.35)
	var blue := _mat(Color(0.10, 0.36, 0.72), 0.32, 0.40)
	_add_box(n, "Body", Vector3(4.2, 4.4, 34.0), Vector3(0.0, 3.8, 0.0), white)
	_add_box(n, "Wings", Vector3(32.0, 0.45, 5.2), Vector3(0.0, 3.0, -2.0), white)
	_add_box(n, "Tail", Vector3(0.45, 7.5, 5.5), Vector3(0.0, 8.2, -14.5), blue)


func _build_military_base() -> void:
	var m := Node3D.new()
	m.name = "FortIronMilitaryBase"
	_holder.add_child(m)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	m.add_child(body)

	var pad_mat := _pbr_mat(_tex_concrete, Color(0.76, 0.78, 0.74), 0.86, 0.0, 0.07)
	var tarmac := _mat(Color(0.16, 0.17, 0.19), 0.82, 0.0)
	var camo_m := _pbr_mat(_tex_camo, Color(1.0, 1.0, 1.0), 0.74, 0.12, 0.12)
	var olive_dark := _mat(Color(0.16, 0.20, 0.14), 0.74, 0.18)
	var wall_m := _pbr_mat(_tex_concrete, Color(0.84, 0.85, 0.82), 0.85, 0.0, 0.12)
	var steel := _pbr_mat(_tex_ribbed, Color(0.82, 0.86, 0.90), 0.42, 0.72, 0.25)
	var sand := _mat(Color(0.66, 0.58, 0.42), 0.90, 0.0)
	var glass := _mat(Color(0.10, 0.18, 0.26), 0.10, 0.68)
	var yellow := _mat(Color(0.96, 0.78, 0.14), 0.48, 0.0)
	var white := _mat(Color(0.94, 0.95, 0.96), 0.55, 0.0)
	var red_m := _mat(Color(0.86, 0.14, 0.14), 0.50, 0.0)
	var red_glow := _emissive(Color(1.0, 0.22, 0.18), 3.4)
	var green_glow := _emissive(Color(0.24, 1.0, 0.46), 3.2)
	var warm_lamp := _emissive(Color(1.0, 0.92, 0.74), 4.0)

	# PBR Concrete Base Deck at DECK_Y = 0.16m (Zero Z-fighting!)
	_add_solid_box(m, body, "MilDeck", Vector3(198.0, 1.16, 142.0), Vector3(239.0, DECK_Y - 0.58, -244.0), pad_mat)
	# Internal Base Roads, Tactical Runway Strip & Helipad Apron at TARMAC_Y = 0.24m
	_add_box(m, "BaseMainAve", Vector3(14.0, 0.08, 120.0), Vector3(198.0, TARMAC_Y - 0.04, -242.0), tarmac)
	_add_box(m, "BaseCrossRoad", Vector3(142.0, 0.08, 12.0), Vector3(244.0, TARMAC_Y - 0.04, -252.0), tarmac)
	_add_box(m, "HelipadApron", Vector3(24.0, 0.08, 24.0), Vector3(228.0, TARMAC_Y - 0.04, -280.0), tarmac)
	_add_box(m, "JetApron", Vector3(36.0, 0.08, 30.0), Vector3(262.0, TARMAC_Y - 0.04, -278.0), tarmac)
	# Crisp Helipad 'H' + Avenue Dashes at MARK_Y = 0.30m
	_add_box(m, "HeliH_L", Vector3(1.2, 0.06, 10.0), Vector3(224.5, MARK_Y - 0.03, -280.0), yellow)
	_add_box(m, "HeliH_R", Vector3(1.2, 0.06, 10.0), Vector3(231.5, MARK_Y - 0.03, -280.0), yellow)
	_add_box(m, "HeliH_Bar", Vector3(6.2, 0.06, 1.2), Vector3(228.0, MARK_Y - 0.03, -280.0), yellow)
	for rz in [-290.0, -270.0, -234.0, -214.0, -196.0]:
		_add_box(m, "AveDash", Vector3(0.55, 0.06, 6.5), Vector3(198.0, MARK_Y - 0.03, float(rz)), yellow)
	for hx in [217.0, 239.0]:
		for hz in [-291.0, -269.0]:
			_add_box(m, "HeliStrobe", Vector3(0.55, 0.35, 0.55), Vector3(float(hx), TARMAC_Y + 0.18, float(hz)), green_glow)

	# Non-overlapping Perimeter Walls + Security Gatehouse + Flagpole
	_add_solid_box(m, body, "WallN", Vector3(190.4, 4.4, 0.9), Vector3(239.0, DECK_Y + 2.2, -310.0), wall_m)
	_add_solid_box(m, body, "WallW", Vector3(0.9, 4.4, 125.0), Vector3(143.3, DECK_Y + 2.2, -247.0), wall_m)
	_add_solid_box(m, body, "WallE", Vector3(0.9, 4.4, 125.0), Vector3(334.7, DECK_Y + 2.2, -247.0), wall_m)
	_add_solid_box(m, body, "WallSL", Vector3(41.0, 4.4, 0.9), Vector3(164.5, DECK_Y + 2.2, -184.0), wall_m)
	_add_solid_box(m, body, "WallSR", Vector3(121.0, 4.4, 0.9), Vector3(273.5, DECK_Y + 2.2, -184.0), wall_m)
	_add_solid_box(m, body, "GatePillarL", Vector3(2.0, 7.2, 2.0), Vector3(186.0, DECK_Y + 3.6, -184.0), wall_m)
	_add_solid_box(m, body, "GatePillarR", Vector3(2.0, 7.2, 2.0), Vector3(212.0, DECK_Y + 3.6, -184.0), wall_m)
	_add_box(m, "GateArch", Vector3(28.0, 1.4, 2.2), Vector3(199.0, DECK_Y + 7.2, -184.0), steel)
	_add_box(m, "GateAlert", Vector3(24.0, 0.25, 0.25), Vector3(199.0, DECK_Y + 6.4, -182.7), red_glow)
	_add_solid_box(m, body, "GuardBooth", Vector3(4.2, 3.2, 4.2), Vector3(183.0, DECK_Y + 1.6, -190.0), camo_m)
	_add_box(m, "GuardGlass", Vector3(4.48, 1.2, 3.2), Vector3(183.0, DECK_Y + 2.1, -190.0), glass)
	_add_sign(m, "FORT IRON MILITARY BASE\nSTEALTH JET • GUNSHIP • TANKS • SAM DEFENSE [O]", Vector3(199.0, DECK_Y + 9.6, -184.0), Color(1.0, 0.36, 0.24), 52)

	# Tall Base Flagpole outside HQ
	_add_box(m, "FlagPole", Vector3(0.24, 18.0, 0.24), Vector3(186.0, DECK_Y + 9.0, -236.0), steel)
	_add_box(m, "FlagBanner", Vector3(4.2, 2.2, 0.10), Vector3(188.2, DECK_Y + 16.5, -236.0), yellow)
	_add_box(m, "FlagStripe", Vector3(4.25, 0.75, 0.14), Vector3(188.2, DECK_Y + 16.5, -236.0), olive_dark)

	# 4 Corner Guard Watchtowers
	for wx in [147.0, 331.0]:
		for wz in [-306.0, -188.0]:
			_add_solid_box(m, body, "TowerBase", Vector3(3.6, 8.5, 3.6), Vector3(float(wx), DECK_Y + 4.25, float(wz)), wall_m)
			_add_box(m, "TowerCab", Vector3(4.8, 3.0, 4.8), Vector3(float(wx), DECK_Y + 10.0, float(wz)), camo_m)
			_add_box(m, "TowerGlass", Vector3(5.05, 1.2, 5.05), Vector3(float(wx), DECK_Y + 10.2, float(wz)), glass)
			_add_box(m, "TowerRoof", Vector3(5.4, 0.5, 5.4), Vector3(float(wx), DECK_Y + 11.75, float(wz)), steel)
			_add_box(m, "TowerBeacon", Vector3(0.8, 0.8, 0.8), Vector3(float(wx), DECK_Y + 12.4, float(wz)), red_glow)

	# Dual Open-Front Camo Aircraft & Armor Hangars (East side)
	for hz in [-280.0, -234.0]:
		_build_open_hangar(m, Vector3(304.0, DECK_Y, float(hz)), camo_m, olive_dark, steel, warm_lamp)

	# HQ Command Bunker, Barracks, & Field Medical Tent (West & South-East)
	_add_solid_box(m, body, "HQBunker", Vector3(26.0, 8.5, 34.0), Vector3(166.0, DECK_Y + 4.25, -234.0), wall_m)
	_add_box(m, "HQTrim", Vector3(26.4, 1.0, 34.4), Vector3(166.0, DECK_Y + 8.6, -234.0), olive_dark)
	_add_box(m, "HQCommandDeck", Vector3(14.0, 3.6, 18.0), Vector3(168.0, DECK_Y + 10.8, -234.0), camo_m)
	_add_box(m, "HQGlass", Vector3(14.3, 1.8, 16.0), Vector3(168.0, DECK_Y + 11.0, -234.0), glass)
	_add_solid_box(m, body, "Barracks", Vector3(24.0, 6.2, 16.0), Vector3(166.0, DECK_Y + 3.1, -202.0), camo_m)
	_add_box(m, "BarracksRoof", Vector3(25.2, 0.6, 17.2), Vector3(166.0, DECK_Y + 6.5, -202.0), steel)
	# Field Medical Tent (olive tent with crisp white/red cross emblem)
	_add_solid_box(m, body, "MedTent", Vector3(14.0, 4.4, 9.0), Vector3(270.0, DECK_Y + 2.2, -198.0), camo_m)
	_add_box(m, "MedWhite", Vector3(3.2, 2.4, 0.25), Vector3(270.0, DECK_Y + 2.5, -193.3), white)
	_add_box(m, "MedCrossV", Vector3(0.65, 1.8, 0.34), Vector3(270.0, DECK_Y + 2.5, -193.22), red_m)
	_add_box(m, "MedCrossH", Vector3(1.8, 0.65, 0.34), Vector3(270.0, DECK_Y + 2.5, -193.22), red_m)

	# Tactical Firing Range & Obstacle Training Yard (South-East x = 294..326, z = -208..-192)
	_add_solid_box(m, body, "RangeBerm", Vector3(30.0, 3.2, 2.4), Vector3(308.0, DECK_Y + 1.6, -192.0), sand)
	for tx in [296.0, 302.0, 308.0, 314.0, 320.0]:
		_add_box(m, "TargetPost", Vector3(0.22, 2.0, 0.22), Vector3(float(tx), DECK_Y + 1.0, -195.0), steel)
		_add_box(m, "TargetBoard", Vector3(1.2, 1.5, 0.14), Vector3(float(tx), DECK_Y + 1.8, -195.0), white)
		_add_box(m, "TargetBull", Vector3(0.55, 0.55, 0.20), Vector3(float(tx), DECK_Y + 1.85, -195.0), red_m)

	# Geodesic Radome + Rotating Long-Range Radar + 2 Rotating SAM Missile Defense Turrets!
	_add_solid_box(m, body, "DomeBase", Vector3(11.0, 6.5, 11.0), Vector3(168.0, DECK_Y + 3.25, -286.0), wall_m)
	var dome := MeshInstance3D.new()
	var sp := SphereMesh.new()
	sp.radius = 7.4
	sp.height = 14.8
	dome.mesh = sp
	dome.material_override = _mat(Color(0.92, 0.93, 0.94), 0.42, 0.12)
	dome.position = Vector3(168.0, DECK_Y + 10.5, -286.0)
	dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.add_child(dome)
	_add_box(m, "RadarTowerMast", Vector3(1.8, 16.0, 1.8), Vector3(190.0, DECK_Y + 8.0, -296.0), steel)
	var mil_radar := Node3D.new()
	mil_radar.position = Vector3(190.0, DECK_Y + 17.2, -296.0)
	m.add_child(mil_radar)
	_add_box(mil_radar, "RadarDish", Vector3(6.8, 2.2, 0.45), Vector3.ZERO, white)
	_add_box(mil_radar, "RadarTip", Vector3(0.5, 0.5, 0.5), Vector3(0.0, 1.5, 0.0), red_glow)
	_radar_dishes.append(mil_radar)

	for sam_p in [Vector3(212.0, DECK_Y, -301.0), Vector3(294.0, DECK_Y, -302.0)]:
		_build_sam_battery(m, body, sam_p as Vector3, camo_m, steel, red_glow)

	# Military Fuel Tank Farm + Hazard Stripes + Ammo Crate Stacks + Jersey Barriers + Floodlight Masts
	for fx in [248.0, 258.0, 268.0]:
		var fmi := MeshInstance3D.new()
		var fc := CylinderMesh.new()
		fc.top_radius = 3.2
		fc.bottom_radius = 3.2
		fc.height = 7.5
		fc.radial_segments = 18
		fmi.mesh = fc
		fmi.material_override = camo_m
		fmi.position = Vector3(float(fx), DECK_Y + 3.75, -301.0)
		fmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.add_child(fmi)
		_add_box(m, "FuelHazard", Vector3(6.6, 0.55, 0.55), Vector3(float(fx), DECK_Y + 4.0, -297.7), yellow)
	for jz in [-196.0, -206.0, -216.0, -226.0]:
		_add_solid_box(m, body, "BarrierL", Vector3(0.8, 1.1, 4.5), Vector3(190.0, DECK_Y + 0.55, float(jz)), wall_m)
		_add_solid_box(m, body, "BarrierR", Vector3(0.8, 1.1, 4.5), Vector3(206.0, DECK_Y + 0.55, float(jz)), wall_m)
	_add_solid_box(m, body, "Sandbags", Vector3(5.5, 1.1, 1.4), Vector3(208.0, DECK_Y + 0.55, -210.0), sand)
	for ax in [214.0, 217.5, 221.0, 224.5]:
		_add_solid_box(m, body, "AmmoCrate", Vector3(2.4, 1.4, 1.6), Vector3(float(ax), DECK_Y + 0.7, -202.0), olive_dark)
	for fl in [Vector2(182.0, -264.0), Vector2(214.0, -264.0), Vector2(246.0, -242.0), Vector2(280.0, -242.0), Vector2(246.0, -296.0), Vector2(282.0, -296.0)]:
		_build_floodlight_mast(m, Vector3(fl.x, DECK_Y, fl.y), steel, warm_lamp)

	# Interactive Spec-Ops Supply Crate [O]
	_add_solid_box(m, body, "MilCrate", Vector3(2.2, 1.2, 1.4), MIL_SUPPLY_POS + Vector3(0.0, 0.6, 0.0), camo_m)
	_add_box(m, "MilCrateGlow", Vector3(2.0, 0.16, 1.2), MIL_SUPPLY_POS + Vector3(0.0, 1.28, 0.0), green_glow)
	_add_sign(m, "SPEC-OPS SUPPLY CRATE\nFREE 100% ARMOR & HEALTH [O]", MIL_SUPPLY_POS + Vector3(0.0, 2.8, 0.0), Color(0.28, 0.96, 0.54), 34)

	# 5 PLAYABLE MILITARY VEHICLES parked across Fort Iron! (All piloteable with [O])
	_spawn_craft("stealth_jet", "Nighthawk Stealth Fighter Jet", Vector3(262.0, TARMAC_Y + 0.15, -278.0), 0.0, Color(0.18, 0.92, 1.0))
	_spawn_craft("chopper", "Valkyrie Tactical Gunship", Vector3(228.0, TARMAC_Y + 0.15, -280.0), 0.0, Color(0.24, 1.0, 0.45))
	_spawn_craft("tank", "Ironclad Main Battle Tank #1", Vector3(230.0, DECK_Y + 0.15, -222.0), 0.0, Color(1.0, 0.78, 0.22))
	_spawn_craft("tank", "Ironclad Main Battle Tank #2", Vector3(296.0, DECK_Y + 0.15, -234.0), -PI * 0.5, Color(1.0, 0.52, 0.14))
	_spawn_craft("humvee", "Fort Iron Tactical 4x4", Vector3(214.0, DECK_Y + 0.15, -222.0), 0.0, Color(1.0, 0.92, 0.68))

	# 8 Sculpted Articulated Military Guards & Officers patrolling Fort Iron!
	var mil_routes: Array = [
		[Vector3(186.0, DECK_Y, -196.0), Vector3(186.0, DECK_Y, -242.0), "mil_soldier"],
		[Vector3(212.0, DECK_Y, -244.0), Vector3(268.0, DECK_Y, -244.0), "mil_soldier"],
		[Vector3(244.0, DECK_Y, -214.0), Vector3(282.0, DECK_Y, -214.0), "mil_officer"],
		[Vector3(182.0, DECK_Y, -258.0), Vector3(220.0, DECK_Y, -258.0), "mil_soldier"],
		[Vector3(280.0, DECK_Y, -288.0), Vector3(280.0, DECK_Y, -256.0), "mil_soldier"],
		[Vector3(260.0, DECK_Y, -206.0), Vector3(292.0, DECK_Y, -206.0), "mil_officer"],
	]
	for i in range(mil_routes.size()):
		var r: Array = mil_routes[i] as Array
		_spawn_base_person(m, i + 40, str(r[2]), r[0] as Vector3, r[1] as Vector3)


func _build_sam_battery(parent: Node3D, body: StaticBody3D, pos: Vector3, camo_m: Material, steel: Material, glow: Material) -> void:
	_add_solid_box(parent, body, "SAMBase", Vector3(5.6, 1.8, 5.6), pos + Vector3(0.0, 0.9, 0.0), camo_m)
	var tur := Node3D.new()
	tur.position = pos + Vector3(0.0, 2.2, 0.0)
	parent.add_child(tur)
	_add_box(tur, "PodA", Vector3(0.9, 0.9, 4.8), Vector3(-0.9, 1.1, 0.4), steel, Vector3(-0.48, 0.0, 0.0))
	_add_box(tur, "PodB", Vector3(0.9, 0.9, 4.8), Vector3(0.9, 1.1, 0.4), steel, Vector3(-0.48, 0.0, 0.0))
	_add_box(tur, "SAMRadar", Vector3(1.6, 1.0, 0.35), Vector3(0.0, 2.4, -0.6), glow)
	_sam_turrets.append(tur)


func _build_open_hangar(parent: Node3D, pos: Vector3, wall_m: Material, trim_m: Material, steel: Material, lamp: Material) -> void:
	var h := Node3D.new()
	h.position = pos
	parent.add_child(h)
	var hb := StaticBody3D.new()
	hb.collision_layer = 1
	hb.collision_mask = 0
	h.add_child(hb)
	_add_solid_box(h, hb, "BackWall", Vector3(1.2, 12.0, 32.0), Vector3(18.0, 6.0, 0.0), wall_m)
	_add_solid_box(h, hb, "SideN", Vector3(34.0, 12.0, 1.2), Vector3(0.4, 6.0, -15.4), wall_m)
	_add_solid_box(h, hb, "SideS", Vector3(34.0, 12.0, 1.2), Vector3(0.4, 6.0, 15.4), wall_m)
	_add_solid_box(h, hb, "Roof", Vector3(37.5, 1.2, 33.4), Vector3(0.4, 12.6, 0.0), trim_m)
	_add_box(h, "RoofRib1", Vector3(37.8, 0.5, 1.0), Vector3(0.4, 13.45, -10.0), steel)
	_add_box(h, "RoofRib2", Vector3(37.8, 0.5, 1.0), Vector3(0.4, 13.45, 0.0), steel)
	_add_box(h, "RoofRib3", Vector3(37.8, 0.5, 1.0), Vector3(0.4, 13.45, 10.0), steel)
	_add_box(h, "InteriorLightA", Vector3(24.0, 0.25, 1.2), Vector3(0.0, 11.7, -5.0), lamp)
	_add_box(h, "InteriorLightB", Vector3(24.0, 0.25, 1.2), Vector3(0.0, 11.7, 5.0), lamp)


func _build_starport() -> void:
	var s := Node3D.new()
	s.name = "StarbayOrbitalStarport"
	_holder.add_child(s)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	s.add_child(body)

	var concrete := _pbr_mat(_tex_concrete, Color(0.92, 0.94, 0.96), 0.85, 0.0, 0.07)
	var tarmac := _mat(Color(0.16, 0.17, 0.19), 0.80, 0.0)
	var chrome := _pbr_mat(_tex_rocket, Color(0.94, 0.96, 1.0), 0.18, 0.90, 0.14)
	var ribbed := _pbr_mat(_tex_ribbed, Color(0.84, 0.88, 0.94), 0.44, 0.72, 0.18)
	var dark_tile := _mat(Color(0.10, 0.11, 0.14), 0.45, 0.55)
	var steel := _mat(Color(0.24, 0.26, 0.30), 0.42, 0.78)
	var tank_m := _mat(Color(0.94, 0.96, 0.98), 0.30, 0.25)
	var glass := _mat(Color(0.12, 0.24, 0.38), 0.08, 0.72)
	var orange := _mat(Color(0.95, 0.44, 0.10), 0.40, 0.35)
	var yellow := _mat(Color(0.96, 0.78, 0.14), 0.48, 0.0)
	var cyan_glow := _emissive(Color(0.18, 0.92, 1.0), 3.4)
	var red_glow := _emissive(Color(1.0, 0.16, 0.12), 4.6)
	var flame_m := _emissive(Color(1.0, 0.55, 0.12), 8.0)
	var warm_lamp := _emissive(Color(0.92, 0.96, 1.0), 4.2)
	var tel_mat := StandardMaterial3D.new()
	tel_mat.albedo_texture = _tex_telemetry
	tel_mat.emission_enabled = true
	tel_mat.emission_texture = _tex_telemetry
	tel_mat.emission_energy_multiplier = 2.4
	tel_mat.roughness = 0.25

	# Concrete Starport Launch Cape Deck at DECK_Y = 0.16m
	_add_solid_box(s, body, "StarportDeck", Vector3(162.0, 1.16, 144.0), Vector3(34.0, DECK_Y - 0.58, -246.0), concrete)
	# Internal Crawler Rollout Tarmac & Crew Recovery Helipad at TARMAC_Y = 0.24m
	_add_box(s, "RolloutRoad", Vector3(14.0, 0.08, 126.0), Vector3(26.0, TARMAC_Y - 0.04, -242.0), tarmac)
	_add_box(s, "PadRingApron", Vector3(54.0, 0.08, 54.0), Vector3(24.0, TARMAC_Y - 0.04, -272.0), tarmac)
	_add_box(s, "MegaBayApron", Vector3(44.0, 0.08, 14.0), Vector3(-2.0, TARMAC_Y - 0.04, -222.0), tarmac)
	_add_box(s, "RecoveryPad", Vector3(20.0, 0.08, 20.0), Vector3(-20.0, TARMAC_Y - 0.04, -194.0), tarmac)
	# Markings cleanly at MARK_Y = 0.30m
	_add_box(s, "PadLineS", Vector3(50.0, 0.06, 0.8), Vector3(24.0, MARK_Y - 0.03, -246.5), yellow)
	_add_box(s, "PadLineN", Vector3(50.0, 0.06, 0.8), Vector3(24.0, MARK_Y - 0.03, -297.5), yellow)
	_add_box(s, "RoadStripe", Vector3(0.6, 0.06, 62.0), Vector3(26.0, MARK_Y - 0.03, -210.0), yellow)
	_add_box(s, "RecH_L", Vector3(0.9, 0.06, 7.5), Vector3(-22.5, MARK_Y - 0.03, -194.0), cyan_glow)
	_add_box(s, "RecH_R", Vector3(0.9, 0.06, 7.5), Vector3(-17.5, MARK_Y - 0.03, -194.0), cyan_glow)
	_add_box(s, "RecH_M", Vector3(4.5, 0.06, 0.9), Vector3(-20.0, MARK_Y - 0.03, -194.0), cyan_glow)

	# Starbay Security Entry Gatehouse & Archway
	_add_solid_box(s, body, "StarGateL", Vector3(2.2, 7.5, 2.2), Vector3(15.0, DECK_Y + 3.75, -182.0), ribbed)
	_add_solid_box(s, body, "StarGateR", Vector3(2.2, 7.5, 2.2), Vector3(37.0, DECK_Y + 3.75, -182.0), ribbed)
	_add_box(s, "StarGateBeam", Vector3(25.0, 1.4, 2.4), Vector3(26.0, DECK_Y + 7.6, -182.0), dark_tile)
	_add_box(s, "StarGateNeon", Vector3(22.0, 0.26, 0.26), Vector3(26.0, DECK_Y + 7.6, -180.65), cyan_glow)
	_add_sign(s, "STARBAY ORBITAL STARPORT\nMEGA-BAY • ORBITAL STATION OVERHEAD • LIVE LAUNCH [O]", Vector3(26.0, DECK_Y + 10.2, -182.0), Color(0.24, 0.94, 1.0), 50)

	# 44m PBR Ribbed Steel ORBITAL ASSEMBLY MEGA-BAY
	var mb := Node3D.new()
	mb.position = Vector3(-24.0, DECK_Y, -222.0)
	s.add_child(mb)
	var mbb := StaticBody3D.new()
	mbb.collision_layer = 1
	mbb.collision_mask = 0
	mb.add_child(mbb)
	_add_solid_box(mb, mbb, "MegaBack", Vector3(1.6, 44.0, 30.0), Vector3(-13.2, 22.0, 0.0), ribbed)
	_add_solid_box(mb, mbb, "MegaNorth", Vector3(26.0, 44.0, 1.6), Vector3(0.4, 22.0, -14.2), ribbed)
	_add_solid_box(mb, mbb, "MegaSouth", Vector3(26.0, 44.0, 1.6), Vector3(0.4, 22.0, 14.2), ribbed)
	_add_solid_box(mb, mbb, "MegaRoof", Vector3(29.0, 1.8, 31.0), Vector3(0.4, 44.9, 0.0), dark_tile)
	_add_box(mb, "MegaStripe", Vector3(0.35, 42.0, 1.2), Vector3(13.5, 21.0, -14.2), cyan_glow)
	_add_box(mb, "MegaStripe2", Vector3(0.35, 42.0, 1.2), Vector3(13.5, 21.0, 14.2), cyan_glow)
	_add_box(mb, "GantryCrane", Vector3(6.0, 1.8, 26.0), Vector3(2.0, 39.0, 0.0), orange)
	var b2 := MeshInstance3D.new()
	var b2c := CylinderMesh.new()
	b2c.top_radius = 3.6
	b2c.bottom_radius = 3.6
	b2c.height = 31.0
	b2c.radial_segments = 20
	b2.mesh = b2c
	b2.material_override = chrome
	b2.position = Vector3(1.0, 16.0, 0.0)
	b2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mb.add_child(b2)
	_add_sign(s, "ORBITAL ASSEMBLY MEGA-BAY", Vector3(-10.0, DECK_Y + 47.5, -222.0), Color(0.24, 0.94, 1.0), 44)

	# Second Starship Upper Stage on Heavy Tracked Crawler Transporter
	var cr := Node3D.new()
	cr.position = Vector3(-16.0, TARMAC_Y, -268.0)
	s.add_child(cr)
	var crb := StaticBody3D.new()
	crb.collision_layer = 1
	crb.collision_mask = 0
	cr.add_child(crb)
	_add_solid_box(cr, crb, "CrawlerDeck", Vector3(12.0, 1.8, 12.0), Vector3(0.0, 1.4, 0.0), orange)
	for cx in [-4.8, 4.8]:
		_add_box(cr, "CrawlerTrack", Vector3(2.2, 1.4, 12.8), Vector3(float(cx), 0.7, 0.0), dark_tile)
	var st2 := MeshInstance3D.new()
	var st2c := CylinderMesh.new()
	st2c.top_radius = 0.25
	st2c.bottom_radius = 3.8
	st2c.height = 22.0
	st2c.radial_segments = 20
	st2.mesh = st2c
	st2.material_override = chrome
	st2.position = Vector3(0.0, 13.4, 0.0)
	st2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cr.add_child(st2)

	# Orbital Launch Mount + 75m Ribbed Catch-Arm Launch Tower
	_add_solid_box(s, body, "LaunchMount", Vector3(20.0, 3.2, 20.0), Vector3(24.0, DECK_Y + 1.6, -272.0), steel)
	_add_box(s, "FlameTrench", Vector3(12.0, 1.8, 22.0), Vector3(24.0, DECK_Y + 1.1, -272.0), dark_tile)
	_add_solid_box(s, body, "LaunchTower", Vector3(8.5, 75.0, 8.5), Vector3(9.5, DECK_Y + 37.5, -272.0), ribbed)
	for ty in [14.0, 28.0, 42.0, 56.0, 70.0]:
		_add_box(s, "TowerRing", Vector3(9.2, 0.9, 9.2), Vector3(9.5, DECK_Y + float(ty), -272.0), dark_tile)
	_add_box(s, "CatchArmL", Vector3(13.0, 1.6, 1.2), Vector3(19.0, DECK_Y + 58.0, -268.5), orange)
	_add_box(s, "CatchArmR", Vector3(13.0, 1.6, 1.2), Vector3(19.0, DECK_Y + 58.0, -275.5), orange)
	_add_box(s, "TowerBeacon", Vector3(1.2, 1.2, 1.2), Vector3(9.5, DECK_Y + 76.0, -272.0), red_glow)

	# Cryogenic Propellant Tank Farm + Animated Rising LOX Steam Plumes!
	var vapor_m := _mat(Color(0.92, 0.96, 1.0, 0.42), 0.9, 0.0)
	vapor_m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	for tx in [64.0, 74.0, 84.0, 94.0]:
		var vt := MeshInstance3D.new()
		var vc := CylinderMesh.new()
		vc.top_radius = 2.8
		vc.bottom_radius = 2.8
		vc.height = 18.0
		vc.radial_segments = 18
		vt.mesh = vc
		vt.material_override = tank_m
		vt.position = Vector3(float(tx), DECK_Y + 9.0, -296.0)
		vt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		s.add_child(vt)
		_add_box(s, "CryoBand", Vector3(5.8, 0.6, 0.4), Vector3(float(tx), DECK_Y + 13.5, -293.0), cyan_glow)
	for sx in [-30.0, -18.0, 68.0, 84.0]:
		var tmi := MeshInstance3D.new()
		var tsp := SphereMesh.new()
		tsp.radius = 4.8
		tsp.height = 9.6
		tmi.mesh = tsp
		tmi.material_override = tank_m
		tmi.position = Vector3(float(sx), DECK_Y + 6.4, -304.0 if float(sx) < 0.0 else -278.0)
		tmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		s.add_child(tmi)
	_add_box(s, "CryoPipeBridge", Vector3(36.0, 1.2, 2.0), Vector3(51.0, DECK_Y + 4.4, -278.0), steel)
	_add_box(s, "CryoPipeGlow", Vector3(34.0, 0.35, 2.3), Vector3(51.0, DECK_Y + 4.4, -278.0), cyan_glow)
	# 6 Animated Rising Cryo Vapor Puffs
	for pi in range(6):
		var pm := MeshInstance3D.new()
		var psp := SphereMesh.new()
		psp.radius = 1.8
		psp.height = 3.2
		psp.radial_segments = 10
		psp.rings = 6
		pm.mesh = psp
		pm.material_override = vapor_m
		pm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var bp := Vector3(34.0 if pi < 3 else 74.0, DECK_Y + 4.5, -272.0 if pi < 3 else -292.0)
		pm.position = bp
		s.add_child(pm)
		_cryo_puffs.append({"mesh": pm, "base": bp, "t": float(pi) * 0.33, "spd": 0.42})

	# Deep Space Parabolic Tracking Dish Array (3 large tracking dishes along East apron!)
	for dz in [-254.0, -242.0]:
		_add_box(s, "DishPed", Vector3(2.4, 5.0, 2.4), Vector3(100.0, DECK_Y + 2.5, float(dz)), steel)
		var dnode := Node3D.new()
		dnode.position = Vector3(100.0, DECK_Y + 6.2, float(dz))
		s.add_child(dnode)
		_add_box(dnode, "DishBowl", Vector3(6.5, 4.5, 0.55), Vector3.ZERO, tank_m, Vector3(-0.55, 0.0, 0.0))
		_add_box(dnode, "DishFeed", Vector3(0.25, 0.25, 2.8), Vector3(0.0, 1.2, 1.2), cyan_glow)
		_radar_dishes.append(dnode)

	# 2-Story Mission Control with Glowing Telemetry Billboard Wall + Press Viewing Bleachers!
	_add_solid_box(s, body, "MissionControl", Vector3(32.0, 10.0, 18.0), Vector3(76.0, DECK_Y + 5.0, -220.0), dark_tile)
	_add_box(s, "MControlWindow", Vector3(28.0, 4.4, 0.4), Vector3(76.0, DECK_Y + 5.6, -210.8), glass)
	_add_box(s, "TelemetryScreen", Vector3(22.0, 5.2, 0.35), Vector3(76.0, DECK_Y + 5.5, -229.2), tel_mat)
	_add_box(s, "MControlRoof", Vector3(32.8, 0.5, 18.8), Vector3(76.0, DECK_Y + 10.25, -220.0), steel)
	_add_box(s, "MControlFasciaS", Vector3(32.4, 0.28, 0.25), Vector3(76.0, DECK_Y + 9.85, -210.75), cyan_glow)
	_add_box(s, "MControlFasciaW", Vector3(0.25, 0.28, 18.4), Vector3(59.75, DECK_Y + 9.85, -220.0), cyan_glow)
	var sat := Node3D.new()
	sat.position = Vector3(76.0, DECK_Y + 13.0, -220.0)
	s.add_child(sat)
	_add_box(sat, "SatDish", Vector3(5.2, 2.0, 0.4), Vector3.ZERO, tank_m)
	_radar_dishes.append(sat)
	# Spectator Press Bleachers facing Launch Pad
	for tier in range(3):
		_add_solid_box(s, body, "Bleacher_%d" % tier, Vector3(16.0, 0.9, 2.2), Vector3(46.0, DECK_Y + 0.45 + float(tier) * 0.9, -196.0 + float(tier) * 2.1), steel)

	for fl in [Vector2(-4.0, -246.0), Vector2(52.0, -246.0), Vector2(-4.0, -298.0), Vector2(52.0, -298.0), Vector2(52.0, -216.0), Vector2(-2.0, -196.0)]:
		_build_floodlight_mast(s, Vector3(fl.x, DECK_Y, fl.y), steel, warm_lamp)

	# 65m Stainless-Steel Star-Lifter Rocket (with PBR weld-ring texture + hot-staging collar + grid fins!)
	_rocket_node = Node3D.new()
	_rocket_node.name = "StarLifterOrbitalRocket"
	_rocket_node.position = _rocket_pad_pos
	s.add_child(_rocket_node)
	var b_mi := MeshInstance3D.new()
	var b_cyl := CylinderMesh.new()
	b_cyl.top_radius = 4.2
	b_cyl.bottom_radius = 4.2
	b_cyl.height = 38.0
	b_cyl.radial_segments = 24
	b_mi.mesh = b_cyl
	b_mi.material_override = chrome
	b_mi.position = Vector3(0.0, 19.0, 0.0)
	b_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rocket_node.add_child(b_mi)
	var s_mi := MeshInstance3D.new()
	var s_cyl := CylinderMesh.new()
	s_cyl.top_radius = 0.25
	s_cyl.bottom_radius = 4.2
	s_cyl.height = 25.0
	s_cyl.radial_segments = 24
	s_mi.mesh = s_cyl
	s_mi.material_override = chrome
	s_mi.position = Vector3(0.0, 50.5, 0.0)
	s_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rocket_node.add_child(s_mi)
	_add_box(_rocket_node, "FinL", Vector3(3.2, 6.0, 0.45), Vector3(-5.0, 41.0, 0.0), dark_tile)
	_add_box(_rocket_node, "FinR", Vector3(3.2, 6.0, 0.45), Vector3(5.0, 41.0, 0.0), dark_tile)
	var ring_mi := MeshInstance3D.new()
	var ring_c := CylinderMesh.new()
	ring_c.top_radius = 4.32
	ring_c.bottom_radius = 4.32
	ring_c.height = 2.4
	ring_c.radial_segments = 24
	ring_mi.mesh = ring_c
	ring_mi.material_override = dark_tile
	ring_mi.position = Vector3(0.0, 38.0, 0.0)
	ring_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rocket_node.add_child(ring_mi)
	_add_box(_rocket_node, "GridFinL", Vector3(2.4, 1.4, 0.35), Vector3(-5.1, 35.5, 0.0), dark_tile)
	_add_box(_rocket_node, "GridFinR", Vector3(2.4, 1.4, 0.35), Vector3(5.1, 35.5, 0.0), dark_tile)
	_rocket_flame = MeshInstance3D.new()
	var fc := CylinderMesh.new()
	fc.top_radius = 3.8
	fc.bottom_radius = 0.6
	fc.height = 24.0
	_rocket_flame.mesh = fc
	_rocket_flame.material_override = flame_m
	_rocket_flame.position = Vector3(0.0, -12.0, 0.0)
	_rocket_flame.visible = false
	_rocket_flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rocket_node.add_child(_rocket_flame)
	_rocket_light = OmniLight3D.new()
	_rocket_light.light_color = Color(1.0, 0.58, 0.16)
	_rocket_light.omni_range = 65.0
	_rocket_light.light_energy = 10.0
	_rocket_light.shadow_enabled = false
	_rocket_light.visible = false
	_rocket_node.add_child(_rocket_light)

	# Interactive Launch Console [O]
	_add_solid_box(s, body, "LaunchConsole", Vector3(2.4, 1.4, 1.2), LAUNCH_CONSOLE_POS + Vector3(0.0, 0.7, 0.0), dark_tile)
	_add_box(s, "ConsoleGlow", Vector3(2.0, 0.4, 0.25), LAUNCH_CONSOLE_POS + Vector3(0.0, 1.45, 0.65), cyan_glow)
	_add_sign(s, "ORBITAL LAUNCH CONSOLE\nPRESS [O] TO LAUNCH STAR-LIFTER!", LAUNCH_CONSOLE_POS + Vector3(0.0, 3.0, 0.0), Color(1.0, 0.76, 0.18), 38)

	# Playable Starbase Vehicles: 6x6 Cyber-Rover + Crew Recovery Helicopter!
	_spawn_craft("rover", "Starbay 6x6 Cyber-Rover", Vector3(46.0, DECK_Y + 0.15, -214.0), 0.0, Color(0.18, 0.94, 1.0))
	_spawn_craft("chopper", "Starbay Crew Recovery Chopper", Vector3(-20.0, TARMAC_Y + 0.15, -194.0), PI * 0.5, Color(0.18, 0.92, 1.0))

	# 6 Sculpted Astronauts (gold visors!) & Orange-Vest Space Engineers working around Starbase!
	var space_routes: Array = [
		[Vector3(38.0, DECK_Y, -220.0), Vector3(58.0, DECK_Y, -220.0), "astronaut"],
		[Vector3(16.0, DECK_Y, -228.0), Vector3(16.0, DECK_Y, -244.0), "astronaut"],
		[Vector3(-6.0, DECK_Y, -220.0), Vector3(14.0, DECK_Y, -220.0), "space_engineer"],
		[Vector3(46.0, DECK_Y, -234.0), Vector3(72.0, DECK_Y, -234.0), "space_engineer"],
		[Vector3(24.0, DECK_Y, -206.0), Vector3(44.0, DECK_Y, -206.0), "astronaut"],
		[Vector3(60.0, DECK_Y, -262.0), Vector3(82.0, DECK_Y, -262.0), "space_engineer"],
	]
	for i in range(space_routes.size()):
		var r: Array = space_routes[i] as Array
		_spawn_base_person(s, i + 60, str(r[2]), r[0] as Vector3, r[1] as Vector3)


## 76m Rotating Orbital Space Station hovering in low orbit above Starbay (flyable-to at y=168m!)
func _build_orbital_space_station() -> void:
	_orbital_station = Node3D.new()
	_orbital_station.name = "IronBayOrbitalSpaceStation"
	_orbital_station.position = Vector3(24.0, 168.0, -272.0)
	_holder.add_child(_orbital_station)

	var hull := _mat(Color(0.92, 0.94, 0.98), 0.22, 0.65)
	var solar := _mat(Color(0.08, 0.22, 0.52), 0.14, 0.85)
	var gold := _mat(Color(0.94, 0.72, 0.16), 0.18, 0.90)
	var cyan := _emissive(Color(0.18, 0.94, 1.0), 4.2)
	var red := _emissive(Color(1.0, 0.20, 0.16), 4.8)

	# Outer centrifuge habitat ring (TorusMesh 38m radius)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 34.0
	tm.outer_radius = 39.0
	tm.rings = 36
	tm.ring_segments = 12
	ring.mesh = tm
	ring.material_override = hull
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_orbital_station.add_child(ring)

	# Glowing cyan rim ring + 4 radial spokes + central zero-G docking hub
	var glow_ring := MeshInstance3D.new()
	var gm := TorusMesh.new()
	gm.inner_radius = 38.8
	gm.outer_radius = 39.6
	gm.rings = 36
	gm.ring_segments = 6
	glow_ring.mesh = gm
	glow_ring.material_override = cyan
	glow_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_orbital_station.add_child(glow_ring)

	_add_box(_orbital_station, "SpokeX", Vector3(74.0, 2.6, 2.6), Vector3.ZERO, hull)
	_add_box(_orbital_station, "SpokeZ", Vector3(2.6, 2.6, 74.0), Vector3.ZERO, hull)
	var hub := MeshInstance3D.new()
	var hc := CylinderMesh.new()
	hc.top_radius = 7.0
	hc.bottom_radius = 7.0
	hc.height = 24.0
	hc.radial_segments = 20
	hub.mesh = hc
	hub.material_override = gold
	hub.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_orbital_station.add_child(hub)

	# Twin massive Photovoltaic Solar Wing Arrays + docking strobes
	_add_box(_orbital_station, "SolarWingL", Vector3(38.0, 0.4, 12.0), Vector3(-58.0, 0.0, 0.0), solar)
	_add_box(_orbital_station, "SolarWingR", Vector3(38.0, 0.4, 12.0), Vector3(58.0, 0.0, 0.0), solar)
	_add_box(_orbital_station, "DockBeaconTop", Vector3(2.4, 2.4, 2.4), Vector3(0.0, 14.0, 0.0), red)
	_add_box(_orbital_station, "DockBeaconBot", Vector3(3.2, 1.0, 3.2), Vector3(0.0, -13.0, 0.0), cyan)
	_add_sign(_orbital_station, "IRON BAY ORBITAL SPACE STATION (ALT 168m)", Vector3(0.0, 20.0, 0.0), Color(0.24, 0.96, 1.0), 64)


func _spawn_base_person(parent: Node3D, seed_i: int, role: String, a: Vector3, b: Vector3) -> void:
	var nd := Node3D.new()
	nd.name = "BaseCrew_%s_%d" % [role, seed_i]
	nd.position = a.lerp(b, 0.35)
	var rig: Node3D = RigBuilder.build_citizen(seed_i, role)
	nd.add_child(rig)
	parent.add_child(nd)
	_base_crew.append({"node": nd, "rig": rig, "a": a, "b": b, "t": 0.35, "dir": 1.0, "spd": 1.45, "phase": float(seed_i) * 0.7})


func _build_floodlight_mast(parent: Node3D, pos: Vector3, steel: Material, lamp: Material) -> void:
	_add_box(parent, "MastPole", Vector3(0.45, 16.0, 0.45), pos + Vector3(0.0, 8.0, 0.0), steel)
	_add_box(parent, "MastBar", Vector3(3.2, 0.55, 0.65), pos + Vector3(0.0, 16.2, 0.0), steel)
	_add_box(parent, "MastLamp", Vector3(2.8, 0.35, 0.80), pos + Vector3(0.0, 16.0, 0.0), lamp)


func _build_shipyard_marina() -> void:
	var sh := Node3D.new()
	sh.name = "IronBayShipyardMarina"
	_holder.add_child(sh)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	sh.add_child(body)

	var wood := _mat(Color(0.46, 0.32, 0.19), 0.78, 0.0)
	var steel := _mat(Color(0.18, 0.48, 0.82), 0.45, 0.62)
	var dock_glow := _emissive(Color(0.16, 0.90, 1.0), 3.0)

	_add_solid_box(sh, body, "MarinaBoardwalk", Vector3(18.0, 0.8, 120.0), Vector3(-102.0, -0.2, -72.0), wood)
	for pz in [-112.0, -72.0, -32.0]:
		_add_solid_box(sh, body, "Pier_%d" % int(pz), Vector3(46.0, 0.5, 5.5), Vector3(-134.0, -0.35, float(pz)), wood)
		_add_box(sh, "PierLight", Vector3(0.4, 1.6, 0.4), Vector3(-156.0, 0.7, float(pz)), dock_glow)
	_add_box(sh, "CraneLegL", Vector3(1.6, 18.0, 1.6), Vector3(-118.0, 9.0, -124.0), steel)
	_add_box(sh, "CraneLegR", Vector3(1.6, 18.0, 1.6), Vector3(-118.0, 9.0, -98.0), steel)
	_add_box(sh, "CraneBeam", Vector3(2.2, 2.0, 29.0), Vector3(-118.0, 18.2, -111.0), steel)
	_add_sign(sh, "IRON BAY SHIPYARD & MARINA\nBOARD LUXURY YACHTS & JET SKIS [O]", Vector3(-106.0, 5.8, -55.0), Color(0.22, 0.94, 1.0), 46)

	_spawn_craft("yacht", "Iron Bay Sovereign Yacht", Vector3(-148.0, -0.52, -92.0), -PI * 0.5, Color(0.14, 0.88, 1.0))
	_spawn_craft("yacht", "Gold Coast Mega-Yacht", Vector3(-148.0, -0.52, -130.0), -PI * 0.5, Color(1.0, 0.78, 0.18))
	_spawn_craft("jetski", "Cyan Wave Jet Ski", Vector3(-124.0, -0.52, -64.0), -PI * 0.5, Color(0.12, 0.96, 1.0))
	_spawn_craft("jetski", "Neon Pink Jet Ski", Vector3(-132.0, -0.52, -64.0), -PI * 0.5, Color(1.0, 0.24, 0.78))
	_spawn_craft("jetski", "Gold Rush Jet Ski", Vector3(-124.0, -0.52, -40.0), -PI * 0.5, Color(1.0, 0.82, 0.14))
	_spawn_craft("jetski", "Emerald Bay Jet Ski", Vector3(-132.0, -0.52, -40.0), -PI * 0.5, Color(0.18, 0.96, 0.45))


func _spawn_craft(kind: String, title: String, pos: Vector3, yaw: float, accent: Color) -> void:
	var c: CharacterBody3D = CraftScript.new() as CharacterBody3D
	c.position = pos
	_holder.add_child(c)
	c.call("setup", kind, title, accent, yaw)
	_craft_list.append(c)


# ======================================================================
# Per-Frame Animations & Interactions
# ======================================================================

func _process(delta: float) -> void:
	if not _bound or _paused:
		return
	for d in _radar_dishes:
		if is_instance_valid(d):
			d.rotation.y += delta * 1.1
	var now_s: float = float(Time.get_ticks_msec()) * 0.001
	for st in _sam_turrets:
		if is_instance_valid(st):
			st.rotation.y = sin(now_s * 0.55) * 1.15
	if is_instance_valid(_orbital_station):
		_orbital_station.rotation.y += delta * 0.18
	for puff in _cryo_puffs:
		var pm: MeshInstance3D = puff["mesh"] as MeshInstance3D
		if not is_instance_valid(pm):
			continue
		var t: float = fmod(float(puff["t"]) + delta * float(puff["spd"]), 1.0)
		puff["t"] = t
		var bp: Vector3 = puff["base"] as Vector3
		pm.position = bp + Vector3(sin(t * TAU) * 1.2, t * 14.0, cos(t * TAU) * 0.8)
		var scl: float = 0.55 + t * 1.65
		pm.scale = Vector3(scl, scl, scl)
	for cr in _base_crew:
		var nd: Node3D = cr["node"] as Node3D
		var rig: Node3D = cr["rig"] as Node3D
		if not is_instance_valid(nd) or not is_instance_valid(rig):
			continue
		var a: Vector3 = cr["a"] as Vector3
		var b: Vector3 = cr["b"] as Vector3
		var seg: float = maxf(1.0, a.distance_to(b))
		var dir: float = float(cr["dir"])
		var spd: float = float(cr["spd"])
		var t: float = float(cr["t"]) + dir * (spd / seg) * delta
		if t >= 1.0:
			t = 1.0
			dir = -1.0
		elif t <= 0.0:
			t = 0.0
			dir = 1.0
		cr["t"] = t
		cr["dir"] = dir
		nd.position = a.lerp(b, t)
		var mv: Vector3 = (b - a) * dir
		if mv.length_squared() > 0.001:
			nd.rotation.y = atan2(mv.x, mv.z)
		var ph: float = float(cr["phase"]) + delta * spd * 4.4
		cr["phase"] = ph
		RigBuilder.animate_stride(rig, ph, 0.95)

	_tick_rocket(delta)

	if not is_instance_valid(_player):
		return
	if is_instance_valid(_active_craft) and bool(_active_craft.call("is_occupied")):
		_set_prompt("")
		return
	_active_craft = null

	if ("in_vehicle" in _player) and bool(_player.get("in_vehicle")):
		_near_action = {}
		_set_prompt("")
		return

	var ppos: Vector3 = _player.global_position
	_near_action = {}
	if ppos.distance_to(LAUNCH_CONSOLE_POS) < 4.5:
		_near_action = {"kind": "launch"}
	elif ppos.distance_to(MIL_SUPPLY_POS) < 3.8:
		_near_action = {"kind": "mil_supply"}
	else:
		var best_d: float = 11.5
		for c in _craft_list:
			if not is_instance_valid(c):
				continue
			var ck: String = str(c.get("craft_kind"))
			var max_r: float = 11.5 if ck == "yacht" else (8.5 if ck in ["jet", "stealth_jet", "chopper"] else 5.8)
			var dist: float = ppos.distance_to(c.global_position)
			if dist < max_r and dist < best_d:
				best_d = dist
				_near_action = {"kind": "craft", "craft": c}

	if _near_action.is_empty():
		if _player.has_meta("world_interact_claimed") and str(_player.get_meta("world_interact_owner", "")) == "expansions":
			_player.set_meta("world_interact_claimed", false)
		_set_prompt("")
	else:
		_player.set_meta("world_interact_claimed", true)
		_player.set_meta("world_interact_owner", "expansions")
		match str(_near_action["kind"]):
			"launch":
				_set_prompt("[O]  LAUNCH STAR-LIFTER ORBITAL ROCKET!" if _launch_state == "idle" else "LAUNCH SEQUENCE IN PROGRESS...")
			"mil_supply":
				_set_prompt("[O]  Claim Spec-Ops Armor (100%) & Health (100%)")
			"craft":
				var c: CharacterBody3D = _near_action["craft"] as CharacterBody3D
				var verb: String = "Drive" if str(c.get("craft_kind")) in ["tank", "humvee", "rover"] else "Pilot"
				_set_prompt("[O]  %s %s" % [verb, str(c.get("display_name"))])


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
		match str(_near_action["kind"]):
			"launch":
				if _launch_state == "idle":
					_launch_state = "countdown"
					_launch_t = 4.0
					_rocket_vel = 0.0
					_notify("STARBAY CONTROL: T-MINUS 4... 3... 2... 1... IGNITION!", 4.2)
			"mil_supply":
				if is_instance_valid(_police):
					if _police.has_method("add_armor"):
						_police.call("add_armor", 100.0)
					if _police.has_method("heal_player"):
						_police.call("heal_player", 100.0)
				_notify("FORT IRON SPEC-OPS GEAR: 100% Armor & 100% Health!")
			"craft":
				var c: CharacterBody3D = _near_action["craft"] as CharacterBody3D
				if is_instance_valid(c) and is_instance_valid(_player):
					c.call("board", _player)
					_active_craft = c
		get_viewport().set_input_as_handled()


func _tick_rocket(delta: float) -> void:
	if _launch_state == "idle" or not is_instance_valid(_rocket_node):
		return
	if _launch_state == "countdown":
		_launch_t -= delta
		if _launch_t <= 1.2 and is_instance_valid(_rocket_flame):
			_rocket_flame.visible = true
			_rocket_light.visible = true
		if _launch_t <= 0.0:
			_launch_state = "ascending"
			_launch_t = 14.0
			if is_instance_valid(_sfx) and _snd_roar != null and DisplayServer.get_name() != "headless":
				_sfx.stream = _snd_roar
				_sfx.play()
			_notify("LIFTOFF! STAR-LIFTER HEADING FOR IRON BAY ORBITAL SPACE STATION!", 4.5)
	elif _launch_state == "ascending":
		_launch_t -= delta
		_rocket_vel = minf(_rocket_vel + 14.0 * delta, 120.0)
		_rocket_node.position.y += _rocket_vel * delta
		if is_instance_valid(_rocket_flame):
			_rocket_flame.scale = Vector3(1.0 + randf() * 0.25, 1.0 + randf() * 0.5, 1.0 + randf() * 0.25)
		if _launch_t <= 0.0:
			_rocket_node.position = _rocket_pad_pos
			_rocket_flame.visible = false
			_rocket_light.visible = false
			_launch_state = "idle"
			_notify("Star-Lifter booster recovered & reset on Starbay Pad!", 3.0)


# ======================================================================
# Audio, HUD & Geometry Helpers
# ======================================================================

func _build_sfx() -> void:
	var dur: float = 3.5
	var n: int = int(SFX_RATE * dur)
	var data := PackedByteArray()
	data.resize(n * 2)
	var prev: float = 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	for i in range(n):
		var u: float = float(i) / float(maxi(1, n))
		var noise: float = rng.randf_range(-1.0, 1.0)
		prev = lerpf(prev, noise, 0.14)
		var env: float = sin(PI * clampf(u, 0.0, 1.0)) * 0.55
		data.encode_s16(i * 2, int(clampf(prev * env, -1.0, 1.0) * 32767.0))
	_snd_roar = AudioStreamWAV.new()
	_snd_roar.format = AudioStreamWAV.FORMAT_16_BITS
	_snd_roar.mix_rate = SFX_RATE
	_snd_roar.data = data
	_sfx = AudioStreamPlayer.new()
	if AudioServer.get_bus_index(&"Ambience") >= 0:
		_sfx.bus = &"Ambience"
	add_child(_sfx)


func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.name = "BayWorldExpansionsHUD"
	_hud.layer = 19
	add_child(_hud)
	_prompt_panel = PanelContainer.new()
	_prompt_panel.anchor_left = 0.5
	_prompt_panel.anchor_right = 0.5
	_prompt_panel.anchor_top = 1.0
	_prompt_panel.anchor_bottom = 1.0
	_prompt_panel.offset_left = -265.0
	_prompt_panel.offset_right = 265.0
	_prompt_panel.offset_top = -172.0
	_prompt_panel.offset_bottom = -132.0
	_prompt_panel.visible = false
	_prompt_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.07, 0.12, 0.90)
	sb.border_color = Color(0.24, 0.92, 1.0, 0.92)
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
	_prompt_label.add_theme_font_size_override("font_size", 15)
	_prompt_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt_panel.add_child(_prompt_label)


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
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = sz
	cs.shape = bs
	cs.position = pos
	body.add_child(cs)


func _add_sign(parent: Node3D, txt: String, pos: Vector3, col: Color, fsize: int) -> void:
	var lbl := Label3D.new()
	lbl.text = txt
	lbl.font_size = fsize
	lbl.outline_size = 12
	lbl.modulate = col
	lbl.position = pos
	lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	parent.add_child(lbl)


func _notify(msg: String, dur: float = 3.2) -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null and bus.has_method("notify"):
		bus.call("notify", msg, dur)
