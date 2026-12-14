## Iron Bay World Expansions v1.0.0:
##   1. Iron Bay International Airport (South: 300m lighted runway, terminal, ATC tower, flyable Private Jet)
##   2. Fort Iron Military Base (North-East: security walls, watchtowers, hangar, radar dome, stealth jet, tank, supply crate)
##   3. Starbay Orbital Starport (North-West: 65m stainless Star-Lifter rocket, 75m catch tower, cryo tanks, LIVE Launch Console [O])
##   4. Iron Bay Shipyard & Marina (West Ocean: dry-dock gantry, floating piers, piloteable Luxury Super-Yacht & 4 Neon Jet Skis [O])
## Plug-in ActivityModule: zero frozen core edits, --disable-module=bay_world_expansions safe, shadowless for 75+ FPS.
extends "res://scripts/core/activity_module.gd"

const CraftScript = preload("res://modules/bay_world_expansions/water_and_air_craft.gd")
const VERSION: String = "1.0.0"
const INTERACT_ACTION: String = "world_interact"
const SFX_RATE: int = 22050

const LAUNCH_CONSOLE_POS := Vector3(18.0, 0.0, -225.0)
const MIL_SUPPLY_POS := Vector3(198.0, 0.0, -214.0)

var _root: Node = null
var _holder: Node3D = null
var _player: CharacterBody3D = null
var _police: Node = null
var _bound: bool = false
var _paused: bool = false

var _craft_list: Array[CharacterBody3D] = []
var _active_craft: CharacterBody3D = null
var _radar_dishes: Array[Node3D] = []

# Starbay Orbital Rocket Live Launch state
var _rocket_node: Node3D = null
var _rocket_flame: MeshInstance3D = null
var _rocket_light: OmniLight3D = null
var _rocket_pad_pos := Vector3(18.0, 1.2, -268.0)
var _launch_state: String = "idle"      # "idle", "countdown", "ascending", "resetting"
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
	print("BayWorldExpansions v%s: module loaded (Airport, Military Base, Starbay Starport, Yacht Shipyard)" % VERSION)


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
# 1. Airport | 2. Military Base | 3. Starbay Starport | 4. Yacht Shipyard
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
	_build_shipyard_marina()
	print("BayWorldExpansions v%s: built Airport, Fort Iron Military Base, Starbay Starport, and Yacht/JetSki Shipyard" % VERSION)


func _build_airport() -> void:
	var a := Node3D.new()
	a.name = "IronBayAirport"
	_holder.add_child(a)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	a.add_child(body)

	var tarmac := _mat(Color(0.16, 0.17, 0.19), 0.78, 0.0)
	var concrete := _mat(Color(0.58, 0.59, 0.60), 0.85, 0.0)
	var glass := _mat(Color(0.14, 0.28, 0.42), 0.12, 0.65)
	var white := _mat(Color(0.94, 0.95, 0.96), 0.55, 0.0)
	var rwy_light := _emissive(Color(0.32, 0.96, 1.0), 3.6)

	# Full Airport Peninsula Deck (z = 214..318, x = -35..335) cleanly inside the south seawall!
	_add_solid_box(a, body, "AirportDeck", Vector3(370.0, 1.0, 104.0), Vector3(150.0, -0.5, 266.0), concrete)
	_add_box(a, "Runway", Vector3(310.0, 0.06, 24.0), Vector3(155.0, 0.03, 296.0), tarmac)
	# Centerline dashes & threshold bars + runway lights
	var rx: float = 12.0
	while rx < 300.0:
		_add_box(a, "RwyDash", Vector3(8.5, 0.08, 0.6), Vector3(rx, 0.04, 296.0), white)
		_add_box(a, "RwyLightN", Vector3(0.4, 0.35, 0.4), Vector3(rx, 0.18, 283.2), rwy_light)
		_add_box(a, "RwyLightS", Vector3(0.4, 0.35, 0.4), Vector3(rx, 0.18, 308.8), rwy_light)
		rx += 22.0
	# Glass Terminal Building
	_add_solid_box(a, body, "TerminalMain", Vector3(72.0, 11.0, 22.0), Vector3(82.0, 5.5, 240.0), concrete)
	_add_box(a, "TerminalGlass", Vector3(68.0, 7.5, 22.4), Vector3(82.0, 5.8, 240.0), glass)
	_add_box(a, "TerminalRoof", Vector3(76.0, 0.8, 26.0), Vector3(82.0, 11.4, 240.0), white)
	_add_sign(a, "IRON BAY INTERNATIONAL AIRPORT\nFLYABLE PRIVATE JET ON TARMAC [O]", Vector3(82.0, 14.5, 228.0), Color(0.32, 0.94, 1.0), 54)
	# Air Traffic Control Tower + rotating radar dish
	_add_solid_box(a, body, "ATCShaft", Vector3(7.0, 28.0, 7.0), Vector3(144.0, 14.0, 240.0), concrete)
	_add_box(a, "ATCCab", Vector3(11.0, 4.2, 11.0), Vector3(144.0, 29.8, 240.0), glass)
	_add_box(a, "ATCRoof", Vector3(12.2, 0.8, 12.2), Vector3(144.0, 32.3, 240.0), white)
	var radar := Node3D.new()
	radar.position = Vector3(144.0, 34.0, 240.0)
	a.add_child(radar)
	_add_box(radar, "Dish", Vector3(4.2, 1.2, 0.35), Vector3.ZERO, white)
	_radar_dishes.append(radar)
	# Parked Commercial Airliner display
	_build_airliner_display(a, Vector3(198.0, 0.0, 260.0))
	# Flyable Private Jet ready on tarmac!
	_spawn_craft("jet", "Iron Bay Executive Jet", Vector3(44.0, 0.2, 272.0), PI * 0.5, Color(0.98, 0.78, 0.16))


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

	var pad_mat := _mat(Color(0.36, 0.38, 0.35), 0.88, 0.0)
	var olive := _mat(Color(0.24, 0.29, 0.20), 0.72, 0.15)
	var wall_m := _mat(Color(0.46, 0.47, 0.45), 0.85, 0.0)
	var steel := _mat(Color(0.20, 0.22, 0.25), 0.45, 0.70)
	var red_glow := _emissive(Color(1.0, 0.22, 0.18), 3.4)

	# Concrete Military Deck (z = -315..-171, x = 140..338) connected cleanly to x=184/258 north avenues
	_add_solid_box(m, body, "MilDeck", Vector3(198.0, 1.0, 144.0), Vector3(239.0, -0.5, -243.0), pad_mat)
	# Perimeter walls (with gate opening at x=196, z=-185) + 4 guard watchtowers
	_add_solid_box(m, body, "WallN", Vector3(192.0, 4.2, 0.8), Vector3(239.0, 2.1, -310.0), wall_m)
	_add_solid_box(m, body, "WallW", Vector3(0.8, 4.2, 126.0), Vector3(143.0, 2.1, -247.0), wall_m)
	_add_solid_box(m, body, "WallE", Vector3(0.8, 4.2, 126.0), Vector3(335.0, 2.1, -247.0), wall_m)
	_add_solid_box(m, body, "WallSL", Vector3(44.0, 4.2, 0.8), Vector3(165.0, 2.1, -184.0), wall_m)
	_add_solid_box(m, body, "WallSR", Vector3(124.0, 4.2, 0.8), Vector3(273.0, 2.1, -184.0), wall_m)
	_add_box(m, "GateArch", Vector3(26.0, 1.2, 1.4), Vector3(198.0, 6.4, -184.0), steel)
	_add_box(m, "GateAlert", Vector3(24.0, 0.2, 0.2), Vector3(198.0, 5.6, -183.2), red_glow)
	_add_sign(m, "FORT IRON MILITARY BASE\nRESTRICTED AIRFIELD & ARMORY", Vector3(198.0, 8.6, -184.0), Color(1.0, 0.34, 0.24), 52)
	for wx in [146.0, 332.0]:
		for wz in [-307.0, -187.0]:
			_add_box(m, "WatchTower", Vector3(3.6, 11.5, 3.6), Vector3(float(wx), 5.75, float(wz)), wall_m)
			_add_box(m, "WatchBeacon", Vector3(0.8, 0.8, 0.8), Vector3(float(wx), 12.2, float(wz)), red_glow)
	# Aircraft Hangar + Radar Dome
	_add_solid_box(m, body, "Hangar", Vector3(38.0, 12.5, 28.0), Vector3(290.0, 6.25, -268.0), olive)
	var dome := MeshInstance3D.new()
	var sp := SphereMesh.new()
	sp.radius = 7.5
	sp.height = 15.0
	dome.mesh = sp
	dome.material_override = _mat(Color(0.92, 0.93, 0.94), 0.45, 0.1)
	dome.position = Vector3(172.0, 9.0, -284.0)
	dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.add_child(dome)
	_add_box(m, "DomeBase", Vector3(10.0, 6.0, 10.0), Vector3(172.0, 3.0, -284.0), wall_m)
	# Armored Tank + Stealth Fighter Jet displays
	_add_box(m, "TankHull", Vector3(4.0, 1.4, 7.6), Vector3(230.0, 0.9, -225.0), olive)
	_add_box(m, "TankTurret", Vector3(2.8, 1.1, 3.6), Vector3(230.0, 2.1, -225.0), olive)
	_add_box(m, "TankBarrel", Vector3(0.28, 0.28, 5.2), Vector3(230.0, 2.15, -221.0), steel)
	_add_box(m, "StealthJetBody", Vector3(2.2, 1.2, 14.5), Vector3(250.0, 1.6, -262.0), steel)
	_add_box(m, "StealthWings", Vector3(12.5, 0.22, 5.2), Vector3(250.0, 1.4, -264.0), steel)
	# Interactive Military Gear Supply Crate [O]
	_add_box(m, "MilCrate", Vector3(2.0, 1.1, 1.2), MIL_SUPPLY_POS + Vector3(0.0, 0.55, 0.0), olive)
	_add_sign(m, "SPEC-OPS SUPPLY CRATE\nFREE FULL ARMOR & HEALTH [O]", MIL_SUPPLY_POS + Vector3(0.0, 2.6, 0.0), Color(0.28, 0.96, 0.54), 34)


func _build_starport() -> void:
	var s := Node3D.new()
	s.name = "StarbayOrbitalStarport"
	_holder.add_child(s)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	s.add_child(body)

	var concrete := _mat(Color(0.54, 0.56, 0.58), 0.85, 0.0)
	var chrome := _mat(Color(0.84, 0.87, 0.92), 0.16, 0.92)
	var dark_tile := _mat(Color(0.10, 0.11, 0.13), 0.45, 0.55)
	var steel := _mat(Color(0.24, 0.26, 0.30), 0.42, 0.78)
	var cyan_glow := _emissive(Color(0.18, 0.92, 1.0), 3.4)
	var flame_m := _emissive(Color(1.0, 0.55, 0.12), 8.0)

	# Starport Launch Cape Deck (z = -318..-172, x = -46..115) cleanly inside the north seawall
	_add_solid_box(s, body, "StarportDeck", Vector3(161.0, 1.0, 146.0), Vector3(34.5, -0.5, -245.0), concrete)
	_add_solid_box(s, body, "LaunchMount", Vector3(20.0, 3.2, 20.0), Vector3(18.0, 1.6, -268.0), steel)
	# 75m Orbital Catch-Arm Launch Tower
	_add_solid_box(s, body, "LaunchTower", Vector3(8.5, 75.0, 8.5), Vector3(4.0, 37.5, -268.0), steel)
	_add_box(s, "CatchArmL", Vector3(12.5, 1.6, 1.2), Vector3(13.5, 58.0, -264.5), steel)
	_add_box(s, "CatchArmR", Vector3(12.5, 1.6, 1.2), Vector3(13.5, 58.0, -271.5), steel)
	_add_box(s, "TowerBeacon", Vector3(1.2, 1.2, 1.2), Vector3(4.0, 76.0, -268.0), _emissive(Color(1.0, 0.15, 0.12), 5.0))
	# 4 White Cryo Propellant Tanks
	var tank_m := _mat(Color(0.94, 0.95, 0.97), 0.35, 0.25)
	for tx in [-28.0, -14.0, 56.0, 70.0]:
		var tmi := MeshInstance3D.new()
		var tsp := SphereMesh.new()
		tsp.radius = 5.0
		tsp.height = 10.0
		tmi.mesh = tsp
		tmi.material_override = tank_m
		tmi.position = Vector3(float(tx), 6.2, -288.0)
		tmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		s.add_child(tmi)
	# Mission Control Building
	_add_solid_box(s, body, "MissionControl", Vector3(28.0, 9.0, 16.0), Vector3(68.0, 4.5, -220.0), dark_tile)
	_add_box(s, "MControlWindow", Vector3(24.0, 4.0, 0.3), Vector3(68.0, 5.2, -211.9), cyan_glow)
	_add_sign(s, "STARBAY ORBITAL STARPORT\nLAUNCH CONSOLE AHEAD [O]", Vector3(68.0, 12.2, -212.0), Color(0.24, 0.94, 1.0), 50)

	# 65m Stainless-Steel Reusable Orbital Rocket (Super-Booster + Upper Ship!)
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
	b_mi.position = Vector3(0.0, 21.0, 0.0)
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
	s_mi.position = Vector3(0.0, 52.5, 0.0)
	s_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rocket_node.add_child(s_mi)
	# Aero fins & dark heat-shield belly stripe
	_add_box(_rocket_node, "FinL", Vector3(3.2, 6.0, 0.45), Vector3(-5.0, 43.0, 0.0), dark_tile)
	_add_box(_rocket_node, "FinR", Vector3(3.2, 6.0, 0.45), Vector3(5.0, 43.0, 0.0), dark_tile)
	_add_box(_rocket_node, "HeatShield", Vector3(4.0, 24.0, 0.4), Vector3(0.0, 48.0, 4.05), dark_tile)
	# Thruster flame cone (hidden until launch!)
	_rocket_flame = MeshInstance3D.new()
	var fc := CylinderMesh.new()
	fc.top_radius = 3.8
	fc.bottom_radius = 0.6
	fc.height = 24.0
	_rocket_flame.mesh = fc
	_rocket_flame.material_override = flame_m
	_rocket_flame.position = Vector3(0.0, -10.0, 0.0)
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
	_add_box(s, "ConsoleGlow", Vector3(2.0, 0.4, 0.2), LAUNCH_CONSOLE_POS + Vector3(0.0, 1.45, 0.55), cyan_glow)
	_add_sign(s, "ORBITAL LAUNCH CONSOLE\nPRESS [O] TO LAUNCH STAR-LIFTER!", LAUNCH_CONSOLE_POS + Vector3(0.0, 3.0, 0.0), Color(1.0, 0.76, 0.18), 38)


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

	# Main waterfront boardwalk + 3 floating piers extending out into the ocean (-X)
	_add_solid_box(sh, body, "MarinaBoardwalk", Vector3(18.0, 0.8, 120.0), Vector3(-102.0, -0.2, -72.0), wood)
	for pz in [-112.0, -72.0, -32.0]:
		_add_solid_box(sh, body, "Pier_%d" % int(pz), Vector3(46.0, 0.5, 5.5), Vector3(-134.0, -0.35, float(pz)), wood)
		_add_box(sh, "PierLight", Vector3(0.4, 1.6, 0.4), Vector3(-156.0, 0.7, float(pz)), dock_glow)
	# Shipyard Dry-Dock Crane Arch
	_add_box(sh, "CraneLegL", Vector3(1.6, 18.0, 1.6), Vector3(-118.0, 9.0, -124.0), steel)
	_add_box(sh, "CraneLegR", Vector3(1.6, 18.0, 1.6), Vector3(-118.0, 9.0, -98.0), steel)
	_add_box(sh, "CraneBeam", Vector3(2.2, 2.0, 29.0), Vector3(-118.0, 18.2, -111.0), steel)
	_add_sign(sh, "IRON BAY SHIPYARD & MARINA\nBOARD LUXURY YACHTS & JET SKIS [O]", Vector3(-106.0, 5.8, -55.0), Color(0.22, 0.94, 1.0), 46)

	# Piloteable Luxury Super-Yachts & 4 Neon Jet Skis docked along the piers!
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
# Per-Frame & Interactions (Rocket Launch, Jet/Yacht/JetSki, Mil Supply)
# ======================================================================

func _process(delta: float) -> void:
	if not _bound or _paused:
		return
	for d in _radar_dishes:
		if is_instance_valid(d):
			d.rotation.y += delta * 1.1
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
	if ppos.distance_to(LAUNCH_CONSOLE_POS) < 4.0:
		_near_action = {"kind": "launch"}
	elif ppos.distance_to(MIL_SUPPLY_POS) < 3.6:
		_near_action = {"kind": "mil_supply"}
	else:
		var best_d: float = 9.5
		for c in _craft_list:
			if not is_instance_valid(c):
				continue
			var max_r: float = 11.5 if str(c.get("craft_kind")) == "yacht" else (7.5 if str(c.get("craft_kind")) == "jet" else 4.8)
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
				_set_prompt("[O]  Pilot %s" % str(c.get("display_name")))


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
			_notify("LIFTOFF! STAR-LIFTER HEADING FOR ORBIT OVER IRON BAY!", 4.5)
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
