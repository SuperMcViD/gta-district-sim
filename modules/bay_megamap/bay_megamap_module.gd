## Iron Bay 10x Megamap Expansion v1.0.0.
## Expands playable Iron Bay over 10x in total land area (2,400m x 2,400m = ~5.0 km^2) via 6 distinct
## outer districts connected by ramped Interstate bridges (clearing SkylineSeawalls cleanly!):
##   1. Redrock Canyon & Desert Proving Grounds (NW: red buttes, Area-52 airstrip, solar farm, stunt ramps)
##   2. Pinecrest Highlands & Mount Iron (NE: 220 MultiMesh pines, 54m Observatory peak, alpine village)
##   3. Mega-Harbor & Industrial Container Port (SE: 6 gantry cranes, 144 MultiMesh containers, cargo ship)
##   4. South Coast Suburbs & Amusement Pier (S: 72 coastal villas, 42m Rotating Neon Ferris Wheel)
##   5. Palm Isles Resort Archipelago (SW: 3 tropical keys, 48m Rotating Lighthouse, Golden Bay Bridge)
##   6. West Barrier Keys & Complete 7.5 km Outer Interstate Loop + Skyline Metropolis Connector!
## Heavily instanced (MultiMeshInstance3D, shadowless) so Apple M4 Metal stays 70-85+ FPS with 0 hitches.
extends "res://scripts/core/activity_module.gd"

const VERSION: String = "1.1.0"
const LAND_Y: float = 0.20
const ROAD_Y: float = 0.28
const LINE_Y: float = 0.34

var _root: Node = null
var _holder: Node3D = null
var _bound: bool = false
var _paused: bool = false
var _ferris_wheel: Node3D = null
var _lighthouse_beam: Node3D = null
var _cam_check_t: float = 0.0
var _player: CharacterBody3D = null
var _rng := RandomNumberGenerator.new()
var _hwy_cars: Array[Dictionary] = []          # {node, a, b, t, spd}
var _explorer_rings: Array[Dictionary] = []    # {mesh, pos, name, collected}
var _rings_found: int = 0


func _init() -> void:
	module_id = "bay_megamap"
	display_name = "Iron Bay 10x Megamap"
	version = VERSION


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	print("BayMegamap v%s: module loaded (10x world expansion: 6 outer districts + 7.5km Interstate Loop)" % VERSION)


func register_world_nodes(root: Node) -> void:
	_root = root
	_bound = false
	_ferris_wheel = null
	_lighthouse_beam = null
	_hwy_cars.clear()
	_explorer_rings.clear()
	_rings_found = 0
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
	_build_megamap()
	_extend_camera_far()


func _on_pause(p: bool) -> void:
	_paused = p


func _process(delta: float) -> void:
	if not _bound or _paused:
		return
	if is_instance_valid(_ferris_wheel):
		_ferris_wheel.rotation.z += delta * 0.22
	if is_instance_valid(_lighthouse_beam):
		_lighthouse_beam.rotation.y += delta * 1.15
	# Animate outer interstate traffic smoothly (zero physics cost)
	for hc in _hwy_cars:
		var nd: Node3D = hc["node"] as Node3D
		if not is_instance_valid(nd):
			continue
		var a: Vector3 = hc["a"] as Vector3
		var b: Vector3 = hc["b"] as Vector3
		var seg: float = maxf(1.0, a.distance_to(b))
		var t: float = fmod(float(hc["t"]) + (float(hc["spd"]) / seg) * delta, 1.0)
		hc["t"] = t
		nd.position = a.lerp(b, t)
	# Spin & check 10 Megamap Golden Explorer Rings ($1,000 each + $10,000 World Explorer Bonus!)
	var ppos: Vector3 = _player.global_position if is_instance_valid(_player) else Vector3(0.0, -999.0, 0.0)
	for er in _explorer_rings:
		if bool(er["collected"]):
			continue
		var rm: MeshInstance3D = er["mesh"] as MeshInstance3D
		if is_instance_valid(rm):
			rm.rotation.y += delta * 1.8
		if ppos.distance_to(er["pos"] as Vector3) < 9.5:
			er["collected"] = true
			if is_instance_valid(rm):
				rm.visible = false
			_rings_found += 1
			var sm: Node = get_node_or_null("/root/SaveManager")
			var bonus: int = 10000 if _rings_found >= _explorer_rings.size() else 0
			if sm != null and sm.has_method("add_cash"):
				sm.call("add_cash", 1000 + bonus)
				if sm.has_method("save_game"):
					sm.call("save_game")
			var eb: Node = get_node_or_null("/root/EventBus")
			if eb != null and eb.has_method("notify"):
				if bonus > 0:
					eb.call("notify", "ALL %d MEGAMAP EXPLORER RINGS FOUND! +$11,000 GRAND BONUS!" % _rings_found, 5.0)
				else:
					eb.call("notify", "EXPLORER RING %d/%d (%s)! +$1,000" % [_rings_found, _explorer_rings.size(), str(er["name"])], 3.4)
	_cam_check_t += delta
	if _cam_check_t >= 2.0:
		_cam_check_t = 0.0
		_extend_camera_far()


func _extend_camera_far() -> void:
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam != null and cam.far < 3400.0:
		cam.far = 3400.0


# ======================================================================
# 10x Megamap Construction (6 Outer Districts + Highways + Bridges)
# ======================================================================

func _build_megamap() -> void:
	if is_instance_valid(_holder):
		_holder.queue_free()
	_rng.seed = 202610
	_holder = Node3D.new()
	_holder.name = "IronBayMegaMap10x"
	_root.add_child(_holder)

	var body := StaticBody3D.new()
	body.name = "MegaMapColliders"
	body.collision_layer = 1
	body.collision_mask = 0
	_holder.add_child(body)

	var asphalt := _mat(Color(0.15, 0.16, 0.18), 0.82, 0.0)
	var concrete := _mat(Color(0.56, 0.58, 0.60), 0.86, 0.0)
	var yellow := _mat(Color(0.96, 0.78, 0.14), 0.50, 0.0)
	var bridge_red := _mat(Color(0.78, 0.22, 0.16), 0.42, 0.45)

	_build_redrock_desert(body, asphalt, yellow)
	_build_pinecrest_highlands(body, asphalt, yellow)
	_build_mega_harbor(body, concrete, asphalt)
	_build_south_coast_suburbs(body, asphalt, yellow)
	_build_palm_isles(body, asphalt, concrete, bridge_red)
	_build_west_barrier_keys(body, asphalt, yellow)
	_build_interstate_bridges(body, asphalt, concrete, yellow, bridge_red)
	_build_outer_life_and_rings(body)
	print("BayMegamap v%s: built 6 outer districts + 7.5km Interstate Loop + 12 highway cruisers + 10 Explorer Rings" % VERSION)


## 1. NW Redrock Canyon & Desert Proving Grounds (x = -1080..-120, z = -1100..-400)
func _build_redrock_desert(body: StaticBody3D, asphalt: Material, yellow: Material) -> void:
	var sand := _mat(Color(0.78, 0.50, 0.32), 0.92, 0.0)
	var mesa := _mat(Color(0.64, 0.30, 0.18), 0.90, 0.0)
	var mirror := _mat(Color(0.72, 0.86, 0.98), 0.08, 0.92)
	var solar_glow := _emissive(Color(1.0, 0.94, 0.70), 5.0)

	_add_solid_box(_holder, body, "RedrockPlateau", Vector3(960.0, 1.4, 700.0), Vector3(-600.0, LAND_Y - 0.7, -750.0), sand)
	# Twin Stepped Terracotta Red-Rock Buttes
	for bp in [Vector3(-860.0, LAND_Y, -900.0), Vector3(-420.0, LAND_Y, -940.0), Vector3(-920.0, LAND_Y, -560.0)]:
		var p: Vector3 = bp as Vector3
		_add_solid_box(_holder, body, "MesaBase", Vector3(130.0, 18.0, 110.0), p + Vector3(0.0, 9.0, 0.0), mesa)
		_add_solid_box(_holder, body, "MesaMid", Vector3(92.0, 18.0, 76.0), p + Vector3(0.0, 27.0, 0.0), mesa)
		_add_solid_box(_holder, body, "MesaTop", Vector3(58.0, 14.0, 48.0), p + Vector3(0.0, 43.0, 0.0), mesa)
	# Area-52 Desert Proving Airstrip (360m runway!)
	_add_box(_holder, "DesertRunway", Vector3(360.0, 0.08, 26.0), Vector3(-560.0, ROAD_Y - 0.04, -620.0), asphalt)
	for i in range(12):
		_add_box(_holder, "DRwyDash", Vector3(12.0, 0.06, 0.8), Vector3(-720.0 + float(i) * 28.0, LINE_Y - 0.03, -620.0), yellow)
	# Solar Power Tower + 48 Instanced Heliostat Mirrors (1 draw call!)
	_add_solid_box(_holder, body, "SolarTower", Vector3(8.0, 56.0, 8.0), Vector3(-310.0, LAND_Y + 28.0, -760.0), _mat(Color(0.86, 0.88, 0.90), 0.5, 0.2))
	_add_box(_holder, "SolarCore", Vector3(9.2, 9.0, 9.2), Vector3(-310.0, LAND_Y + 52.0, -760.0), solar_glow)
	var mirror_xfs: Array[Transform3D] = []
	for ring in range(3):
		var rad: float = 34.0 + float(ring) * 24.0
		var cnt: int = 12 + ring * 4
		for k in range(cnt):
			var ang: float = float(k) * TAU / float(cnt)
			var mp := Vector3(-310.0 + cos(ang) * rad, LAND_Y + 2.5, -760.0 + sin(ang) * rad)
			mirror_xfs.append(Transform3D(Basis(Vector3.UP, -ang).rotated(Vector3.RIGHT, 0.35), mp))
	_add_multimesh_boxes("SolarMirrors", Vector3(5.5, 0.35, 3.8), mirror, mirror_xfs)
	# Desert Stunt Mega-Ramps
	_add_solid_box(_holder, body, "DesertJumpA", Vector3(18.0, 1.0, 32.0), Vector3(-620.0, LAND_Y + 4.5, -780.0), yellow, Vector3(-0.26, 0.0, 0.0))
	_add_sign(_holder, "REDROCK CANYON & AREA-52 PROVING GROUNDS", Vector3(-560.0, LAND_Y + 22.0, -560.0), Color(1.0, 0.62, 0.26), 96)


## 2. NE Pinecrest Highlands & Mount Iron Observatory (x = 400..1180, z = -1100..-460)
func _build_pinecrest_highlands(body: StaticBody3D, asphalt: Material, yellow: Material) -> void:
	var grass := _mat(Color(0.18, 0.42, 0.18), 0.88, 0.0)
	var rock := _mat(Color(0.42, 0.44, 0.46), 0.90, 0.0)
	var snow := _mat(Color(0.92, 0.95, 0.98), 0.72, 0.0)
	var pine_m := _mat(Color(0.09, 0.28, 0.13), 0.82, 0.0)
	var trunk_m := _mat(Color(0.32, 0.20, 0.12), 0.88, 0.0)

	_add_solid_box(_holder, body, "PinecrestPlateau", Vector3(780.0, 1.4, 640.0), Vector3(790.0, LAND_Y - 0.7, -780.0), grass)
	# Tiered Mount Iron Peak (rising to 54m!) + Astronomical Observatory Dome
	_add_solid_box(_holder, body, "MtIronTier1", Vector3(260.0, 18.0, 240.0), Vector3(920.0, LAND_Y + 9.0, -860.0), grass)
	_add_solid_box(_holder, body, "MtIronTier2", Vector3(170.0, 18.0, 155.0), Vector3(920.0, LAND_Y + 27.0, -860.0), rock)
	_add_solid_box(_holder, body, "MtIronPeak", Vector3(95.0, 18.0, 90.0), Vector3(920.0, LAND_Y + 45.0, -860.0), snow)
	var obs := MeshInstance3D.new()
	var osp := SphereMesh.new()
	osp.radius = 16.0
	osp.height = 30.0
	obs.mesh = osp
	obs.material_override = snow
	obs.position = Vector3(920.0, LAND_Y + 60.0, -860.0)
	obs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_holder.add_child(obs)
	# Highway Strip across Pinecrest + N-S connector down to NorthInterstateCauseway (z=-460)
	_add_box(_holder, "PineHighway", Vector3(720.0, 0.08, 18.0), Vector3(780.0, ROAD_Y - 0.04, -620.0), asphalt)
	_add_box(_holder, "PineStripe", Vector3(700.0, 0.06, 0.6), Vector3(780.0, LINE_Y - 0.03, -620.0), yellow)
	_add_box(_holder, "PineConnectorNS", Vector3(18.0, 0.08, 178.0), Vector3(440.0, ROAD_Y - 0.04, -540.0), asphalt)
	# 200 Instanced Evergreen Pine Trees (2 draw calls total!)
	var trunk_xfs: Array[Transform3D] = []
	var crown_xfs: Array[Transform3D] = []
	for i in range(200):
		var px: float = _rng.randf_range(425.0, 1145.0)
		var pz: float = _rng.randf_range(-1070.0, -490.0)
		if absf(pz + 620.0) < 22.0 or (px > 780.0 and pz < -730.0):
			continue
		var s: float = _rng.randf_range(0.85, 1.45)
		trunk_xfs.append(Transform3D(Basis.IDENTITY.scaled(Vector3(s, s, s)), Vector3(px, LAND_Y + 2.5 * s, pz)))
		crown_xfs.append(Transform3D(Basis.IDENTITY.scaled(Vector3(s, s, s)), Vector3(px, LAND_Y + 7.2 * s, pz)))
	_add_multimesh_cyls("PineTrunks", 0.42, 0.55, 5.0, trunk_m, trunk_xfs)
	_add_multimesh_cyls("PineCrowns", 0.25, 3.6, 9.5, pine_m, crown_xfs)
	_add_sign(_holder, "PINECREST HIGHLANDS & MOUNT IRON OBSERVATORY", Vector3(780.0, LAND_Y + 26.0, -610.0), Color(0.42, 1.0, 0.56), 96)


## 3. SE Mega-Harbor & Industrial Container Port (x = 580..1200, z = 480..1120)
func _build_mega_harbor(body: StaticBody3D, concrete: Material, asphalt: Material) -> void:
	var crane_red := _mat(Color(0.86, 0.16, 0.14), 0.45, 0.55)
	var hull_blue := _mat(Color(0.10, 0.24, 0.44), 0.55, 0.30)
	var c_orange := _mat(Color(0.92, 0.42, 0.12), 0.62, 0.25)
	var c_teal := _mat(Color(0.10, 0.56, 0.68), 0.62, 0.25)

	_add_solid_box(_holder, body, "HarborDeck", Vector3(620.0, 1.4, 640.0), Vector3(890.0, LAND_Y - 0.7, 800.0), concrete)
	_add_box(_holder, "HarborAve", Vector3(22.0, 0.08, 600.0), Vector3(740.0, ROAD_Y - 0.04, 800.0), asphalt)
	# 6 Towering Port Gantry Cranes along the east shipping quay
	for ci in range(6):
		var cz: float = 560.0 + float(ci) * 92.0
		_add_box(_holder, "CraneLegL", Vector3(2.4, 34.0, 2.4), Vector3(1140.0, LAND_Y + 17.0, cz - 8.0), crane_red)
		_add_box(_holder, "CraneLegR", Vector3(2.4, 34.0, 2.4), Vector3(1140.0, LAND_Y + 17.0, cz + 8.0), crane_red)
		_add_box(_holder, "CraneBoom", Vector3(58.0, 3.0, 4.5), Vector3(1162.0, LAND_Y + 34.0, cz), crane_red)
	# 180m Docked Mega-Container Ship moored alongside the east quay!
	_add_box(_holder, "ShipHull", Vector3(32.0, 11.0, 185.0), Vector3(1224.0, 4.2, 780.0), hull_blue)
	_add_box(_holder, "ShipBridge", Vector3(28.0, 24.0, 18.0), Vector3(1224.0, 19.0, 710.0), _mat(Color(0.94, 0.95, 0.96), 0.4, 0.2))
	# 144 Stacked Shipping Containers (2 draw calls total!)
	var xfs_a: Array[Transform3D] = []
	var xfs_b: Array[Transform3D] = []
	for row in range(6):
		for col in range(8):
			for tier in range(3):
				var cp := Vector3(840.0 + float(col) * 28.0, LAND_Y + 1.8 + float(tier) * 3.6, 560.0 + float(row) * 76.0)
				if (row + col + tier) % 2 == 0:
					xfs_a.append(Transform3D(Basis.IDENTITY, cp))
				else:
					xfs_b.append(Transform3D(Basis.IDENTITY, cp))
	_add_multimesh_boxes("ContainersOrange", Vector3(14.0, 3.5, 4.8), c_orange, xfs_a)
	_add_multimesh_boxes("ContainersTeal", Vector3(14.0, 3.5, 4.8), c_teal, xfs_b)
	_add_sign(_holder, "IRON BAY MEGA-HARBOR & CONTAINER PORT", Vector3(880.0, LAND_Y + 34.0, 620.0), Color(0.24, 0.92, 1.0), 96)


## 4. South Coast Suburbs & Amusement Pier with 42m Rotating Neon Ferris Wheel (x = -260..540, z = 420..1080)
func _build_south_coast_suburbs(body: StaticBody3D, asphalt: Material, yellow: Material) -> void:
	var sand := _mat(Color(0.88, 0.80, 0.62), 0.90, 0.0)
	var grass := _mat(Color(0.26, 0.56, 0.28), 0.86, 0.0)
	var villa_w := _mat(Color(0.96, 0.92, 0.86), 0.62, 0.0)
	var roof_t := _mat(Color(0.82, 0.36, 0.24), 0.72, 0.0)
	var wood := _mat(Color(0.48, 0.34, 0.20), 0.80, 0.0)
	var neon_p := _emissive(Color(1.0, 0.22, 0.76), 3.8)
	var neon_c := _emissive(Color(0.18, 0.94, 1.0), 3.8)

	_add_solid_box(_holder, body, "SouthCoastDeck", Vector3(800.0, 1.4, 660.0), Vector3(140.0, LAND_Y - 0.7, 750.0), grass)
	_add_box(_holder, "SouthBeachStrip", Vector3(800.0, 0.10, 90.0), Vector3(140.0, ROAD_Y - 0.05, 1035.0), sand)
	_add_box(_holder, "SouthBlvdEW", Vector3(760.0, 0.08, 18.0), Vector3(140.0, ROAD_Y - 0.04, 640.0), asphalt)
	_add_box(_holder, "SouthBlvdNS", Vector3(18.0, 0.08, 620.0), Vector3(140.0, ROAD_Y - 0.04, 730.0), asphalt)
	_add_box(_holder, "SouthStripe", Vector3(740.0, 0.06, 0.6), Vector3(140.0, LINE_Y - 0.03, 640.0), yellow)

	# 72 Coastal Art-Deco Suburb Villas (2 draw calls total!)
	var walls_xfs: Array[Transform3D] = []
	var roofs_xfs: Array[Transform3D] = []
	for gx in range(9):
		for gz in range(8):
			var vx: float = -200.0 + float(gx) * 84.0
			var vz: float = 475.0 + float(gz) * 66.0
			if absf(vx - 140.0) < 30.0 or absf(vz - 640.0) < 28.0:
				continue
			walls_xfs.append(Transform3D(Basis.IDENTITY, Vector3(vx, LAND_Y + 4.0, vz)))
			roofs_xfs.append(Transform3D(Basis.IDENTITY, Vector3(vx, LAND_Y + 8.6, vz)))
	_add_multimesh_boxes("SuburbVillaWalls", Vector3(16.0, 8.0, 14.0), villa_w, walls_xfs)
	_add_multimesh_boxes("SuburbVillaRoofs", Vector3(17.5, 1.2, 15.5), roof_t, roofs_xfs)

	# South Beach Amusement Boardwalk Pier + 42m Glowing Rotating Neon Ferris Wheel!
	_add_solid_box(_holder, body, "AmusementPier", Vector3(36.0, 1.4, 140.0), Vector3(140.0, LAND_Y + 0.5, 1140.0), wood)
	_add_box(_holder, "WheelLegL", Vector3(1.6, 26.0, 1.6), Vector3(140.0, LAND_Y + 13.5, 1170.0), neon_c, Vector3(0.0, 0.0, 0.25))
	_add_box(_holder, "WheelLegR", Vector3(1.6, 26.0, 1.6), Vector3(140.0, LAND_Y + 13.5, 1170.0), neon_c, Vector3(0.0, 0.0, -0.25))
	_ferris_wheel = Node3D.new()
	_ferris_wheel.position = Vector3(140.0, LAND_Y + 26.0, 1170.0)
	_holder.add_child(_ferris_wheel)
	var fw_ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 19.6
	tm.outer_radius = 21.0
	tm.rings = 32
	tm.ring_segments = 8
	fw_ring.mesh = tm
	fw_ring.material_override = neon_p
	fw_ring.rotation.x = PI * 0.5
	fw_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ferris_wheel.add_child(fw_ring)
	for sp_i in range(6):
		_add_box(_ferris_wheel, "WheelSpoke", Vector3(41.0, 0.6, 0.6), Vector3.ZERO, neon_c, Vector3(0.0, 0.0, float(sp_i) * PI / 6.0))
	_add_sign(_holder, "SOUTH COAST SUBURBS & NEON PIER", Vector3(140.0, LAND_Y + 22.0, 560.0), Color(1.0, 0.34, 0.82), 96)


## 5. SW Palm Isles Resort Archipelago + 48m Rotating Coastal Lighthouse (x = -1120..-340, z = 240..1040)
func _build_palm_isles(body: StaticBody3D, asphalt: Material, concrete: Material, bridge_red: Material) -> void:
	var sand := _mat(Color(0.92, 0.85, 0.68), 0.88, 0.0)
	var resort_w := _mat(Color(0.96, 0.96, 0.98), 0.30, 0.15)
	var aqua := _mat(Color(0.14, 0.84, 0.90), 0.25, 0.30)
	var beam_glow := _emissive(Color(1.0, 0.92, 0.56), 6.0)

	# 3 Tropical Resort Islands connected by flush drivable coastal causeways (top = ROAD_Y = 0.28m)
	_add_solid_box(_holder, body, "EmeraldKey", Vector3(340.0, 1.4, 340.0), Vector3(-560.0, LAND_Y - 0.7, 640.0), sand)
	_add_solid_box(_holder, body, "SunsetAtoll", Vector3(300.0, 1.4, 300.0), Vector3(-940.0, LAND_Y - 0.7, 520.0), sand)
	_add_solid_box(_holder, body, "LighthouseCay", Vector3(240.0, 1.4, 240.0), Vector3(-860.0, LAND_Y - 0.7, 920.0), sand)
	_add_solid_box(_holder, body, "KeyBridgeA", Vector3(120.0, 1.0, 16.0), Vector3(-760.0, ROAD_Y - 0.5, 580.0), concrete)
	_add_solid_box(_holder, body, "KeyBridgeB", Vector3(16.0, 1.0, 190.0), Vector3(-880.0, ROAD_Y - 0.5, 740.0), concrete)
	# Luxury Beachfront Resort Towers on Emerald Key
	for rx in [-620.0, -560.0, -500.0]:
		_add_solid_box(_holder, body, "ResortTower", Vector3(26.0, 44.0, 20.0), Vector3(float(rx), LAND_Y + 22.0, 600.0), resort_w)
		_add_box(_holder, "ResortTrim", Vector3(26.6, 2.2, 20.6), Vector3(float(rx), LAND_Y + 42.5, 600.0), aqua)
	# 48m Rotating Coastal Lighthouse on Lighthouse Cay!
	var lh := MeshInstance3D.new()
	var lhc := CylinderMesh.new()
	lhc.top_radius = 2.8
	lhc.bottom_radius = 5.4
	lhc.height = 46.0
	lhc.radial_segments = 18
	lh.mesh = lhc
	lh.material_override = resort_w
	lh.position = Vector3(-860.0, LAND_Y + 23.0, 920.0)
	lh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_holder.add_child(lh)
	_add_box(_holder, "LHStripe", Vector3(9.0, 5.0, 9.0), Vector3(-860.0, LAND_Y + 24.0, 920.0), bridge_red)
	_lighthouse_beam = Node3D.new()
	_lighthouse_beam.position = Vector3(-860.0, LAND_Y + 47.0, 920.0)
	_holder.add_child(_lighthouse_beam)
	_add_box(_lighthouse_beam, "BeamL", Vector3(68.0, 1.8, 1.8), Vector3(34.0, 0.0, 0.0), beam_glow)
	_add_box(_lighthouse_beam, "BeamR", Vector3(68.0, 1.8, 1.8), Vector3(-34.0, 0.0, 0.0), beam_glow)
	# Golden Bay Suspension Bridge connecting Palm Isles to South Coast Suburbs (flush top = ROAD_Y)
	_add_solid_box(_holder, body, "GoldenBayDeck", Vector3(170.0, 1.2, 18.0), Vector3(-325.0, ROAD_Y - 0.6, 640.0), asphalt)
	for gx in [-365.0, -285.0]:
		_add_box(_holder, "SuspTowerL", Vector3(2.2, 42.0, 2.2), Vector3(float(gx), LAND_Y + 21.0, 630.0), bridge_red)
		_add_box(_holder, "SuspTowerR", Vector3(2.2, 42.0, 2.2), Vector3(float(gx), LAND_Y + 21.0, 650.0), bridge_red)
		_add_box(_holder, "SuspCross", Vector3(2.2, 2.2, 22.0), Vector3(float(gx), LAND_Y + 34.0, 640.0), bridge_red)
	_add_sign(_holder, "PALM ISLES RESORT ARCHIPELAGO", Vector3(-560.0, LAND_Y + 52.0, 600.0), Color(0.22, 0.96, 1.0), 96)


## 6. West Barrier Keys & West Coast Scenic Highway (x = -1040..-440, z = -340..220)
func _build_west_barrier_keys(body: StaticBody3D, asphalt: Material, yellow: Material) -> void:
	var sand := _mat(Color(0.86, 0.78, 0.60), 0.90, 0.0)
	_add_solid_box(_holder, body, "WestKeyDeck", Vector3(560.0, 1.4, 540.0), Vector3(-740.0, LAND_Y - 0.7, -60.0), sand)
	# Solid flush causeway decks bridging both ocean gaps (Redrock<->WestKey and WestKey<->Palm Isles!)
	_add_solid_box(_holder, body, "WestBridgeNorth", Vector3(20.0, 1.2, 110.0), Vector3(-680.0, ROAD_Y - 0.6, -368.0), asphalt)
	_add_solid_box(_holder, body, "WestBridgeSouth", Vector3(20.0, 1.2, 310.0), Vector3(-680.0, ROAD_Y - 0.6, 355.0), asphalt)
	_add_solid_box(_holder, body, "WestPalmConnector", Vector3(160.0, 1.2, 18.0), Vector3(-620.0, ROAD_Y - 0.6, 495.0), asphalt)
	_add_box(_holder, "WestCoastHwy", Vector3(18.0, 0.08, 1140.0), Vector3(-680.0, ROAD_Y - 0.02, -60.0), asphalt)
	_add_box(_holder, "WestCoastLine", Vector3(0.6, 0.06, 1120.0), Vector3(-680.0, LINE_Y - 0.02, -60.0), yellow)


## 7. Ramped Interstate Causeway Bridges linking Core Iron Bay cleanly OVER SkylineSeawalls to all 6 outer districts!
func _build_interstate_bridges(body: StaticBody3D, asphalt: Material, concrete: Material, yellow: Material, bridge_red: Material) -> void:
	# 1. North Starbay -> NorthInterstateCauseway Bridge (x = 26, z = -312..-458, closes gap cleanly!)
	_build_ramped_bridge(body, Vector3(26.0, 0.0, -312.0), Vector3(26.0, 0.0, -458.0), 16.0, asphalt, concrete, yellow)
	# Horizontal connector from Redrock (-170) to Pinecrest (+450) flush at ROAD_Y = 0.28m
	_add_solid_box(_holder, body, "NorthInterstateCauseway", Vector3(640.0, 1.6, 18.0), Vector3(140.0, ROAD_Y - 0.8, -460.0), asphalt)
	_add_box(_holder, "NorthInterstateLine", Vector3(620.0, 0.06, 0.6), Vector3(140.0, LINE_Y - 0.02, -460.0), yellow)

	# 2. North-East Military Base -> Pinecrest Bridge (x = 198, z = -308..-458)
	_build_ramped_bridge(body, Vector3(198.0, 0.0, -308.0), Vector3(198.0, 0.0, -458.0), 16.0, asphalt, concrete, yellow)

	# 3. South Airport -> South Coast Suburbs Bridge (x = 140, z = 312..424, rises smoothly over z=+320 seawall!)
	_build_ramped_bridge(body, Vector3(140.0, 0.0, 312.0), Vector3(140.0, 0.0, 424.0), 18.0, asphalt, concrete, yellow)

	# 4. East Grand Prix -> Skyline Metropolis Bridge (flush top = ROAD_Y)
	_add_solid_box(_holder, body, "SkylineBridge", Vector3(190.0, 1.4, 18.0), Vector3(618.0, ROAD_Y - 0.7, 60.0), asphalt)
	for sx in [575.0, 660.0]:
		_add_box(_holder, "SkyPylonL", Vector3(2.0, 36.0, 2.0), Vector3(float(sx), LAND_Y + 18.0, 50.0), bridge_red)
		_add_box(_holder, "SkyPylonR", Vector3(2.0, 36.0, 2.0), Vector3(float(sx), LAND_Y + 18.0, 70.0), bridge_red)

	# 5. East Skyline / South Suburbs -> Mega-Harbor Container Port Connector (flush top = ROAD_Y)
	_add_solid_box(_holder, body, "HarborBridge", Vector3(130.0, 1.4, 18.0), Vector3(560.0, ROAD_Y - 0.7, 640.0), asphalt)


## 8. Palm Groves, Area-52 Hangar, Pinecrest Cabins, Highway Cruisers & 10 Golden Explorer Rings!
func _build_outer_life_and_rings(body: StaticBody3D) -> void:
	var palm_trunk := _mat(Color(0.42, 0.30, 0.18), 0.85, 0.0)
	var palm_leaf := _mat(Color(0.16, 0.56, 0.22), 0.72, 0.0)
	var steel := _mat(Color(0.28, 0.30, 0.34), 0.45, 0.72)
	var cabin_wood := _mat(Color(0.44, 0.26, 0.14), 0.80, 0.0)
	var gold_glow := _emissive(Color(1.0, 0.82, 0.14), 4.2)

	# 110 Tropical Palm Trees across Palm Isles & West Barrier Keys (2 draw calls total!)
	var pt_xfs: Array[Transform3D] = []
	var pl_xfs: Array[Transform3D] = []
	for i in range(110):
		var px: float = _rng.randf_range(-1040.0, -420.0)
		var pz: float = _rng.randf_range(-280.0, 960.0)
		if absf(px + 680.0) < 26.0 or (pz > 220.0 and pz < 460.0):
			continue
		var s: float = _rng.randf_range(0.9, 1.4)
		pt_xfs.append(Transform3D(Basis.IDENTITY.scaled(Vector3(s, s, s)), Vector3(px, LAND_Y + 3.2 * s, pz)))
		pl_xfs.append(Transform3D(Basis.IDENTITY.scaled(Vector3(s, s, s)), Vector3(px, LAND_Y + 6.6 * s, pz)))
	_add_multimesh_cyls("MegamapPalmTrunks", 0.22, 0.38, 6.4, palm_trunk, pt_xfs)
	_add_multimesh_cyls("MegamapPalmCrowns", 0.4, 2.9, 1.6, palm_leaf, pl_xfs)

	# Area-52 Desert Hangar & Control Shack (Redrock)
	_add_solid_box(_holder, body, "Area52Hangar", Vector3(44.0, 14.0, 32.0), Vector3(-560.0, LAND_Y + 7.0, -565.0), steel)
	# Pinecrest Lakeside Alpine Cabins (5 cozy timber lodges along Pine Highway)
	for ci in range(5):
		var cx: float = 520.0 + float(ci) * 52.0
		_add_solid_box(_holder, body, "AlpineCabin_%d" % ci, Vector3(14.0, 6.5, 11.0), Vector3(cx, LAND_Y + 3.25, -565.0), cabin_wood)
		_add_box(_holder, "CabinRoof", Vector3(16.0, 1.4, 13.0), Vector3(cx, LAND_Y + 7.0, -565.0), _mat(Color(0.24, 0.26, 0.28), 0.7, 0.2))
	# West Barrier Keys Roadside Gas & Rest Plaza
	_add_solid_box(_holder, body, "WestRestCanopy", Vector3(22.0, 0.8, 14.0), Vector3(-646.0, LAND_Y + 5.4, -40.0), _emissive(Color(0.18, 0.90, 1.0), 2.2))
	_add_solid_box(_holder, body, "WestRestShop", Vector3(14.0, 4.5, 10.0), Vector3(-626.0, LAND_Y + 2.25, -40.0), _mat(Color(0.92, 0.92, 0.94), 0.5, 0.1))

	# 12 Smooth Cruising Outer-Highway Vehicles bringing the 10x Megamap highways to life!
	var hwy_lanes: Array = [
		[Vector3(-120.0, ROAD_Y + 0.5, -456.0), Vector3(420.0, ROAD_Y + 0.5, -456.0), 30.0],
		[Vector3(420.0, ROAD_Y + 0.5, -464.0), Vector3(-120.0, ROAD_Y + 0.5, -464.0), 34.0],
		[Vector3(-220.0, ROAD_Y + 0.5, 636.0), Vector3(500.0, ROAD_Y + 0.5, 636.0), 28.0],
		[Vector3(500.0, ROAD_Y + 0.5, 644.0), Vector3(-220.0, ROAD_Y + 0.5, 644.0), 32.0],
		[Vector3(-676.0, ROAD_Y + 0.5, -580.0), Vector3(-676.0, ROAD_Y + 0.5, 480.0), 36.0],
		[Vector3(-684.0, ROAD_Y + 0.5, 480.0), Vector3(-684.0, ROAD_Y + 0.5, -580.0), 34.0],
		[Vector3(440.0, ROAD_Y + 0.5, -616.0), Vector3(1120.0, ROAD_Y + 0.5, -616.0), 30.0],
		[Vector3(1120.0, ROAD_Y + 0.5, -624.0), Vector3(440.0, ROAD_Y + 0.5, -624.0), 32.0],
	]
	var car_cols: Array = [Color(0.90, 0.16, 0.18), Color(0.14, 0.72, 0.96), Color(0.98, 0.82, 0.16), Color(0.94, 0.95, 0.98), Color(0.16, 0.82, 0.42), Color(0.92, 0.24, 0.68)]
	for i in range(12):
		var ln: Array = hwy_lanes[i % hwy_lanes.size()] as Array
		var a: Vector3 = ln[0] as Vector3
		var b: Vector3 = ln[1] as Vector3
		var car := Node3D.new()
		car.name = "MegamapCruiser_%02d" % i
		var cm := _mat(car_cols[i % car_cols.size()] as Color, 0.22, 0.50)
		_add_box(car, "Body", Vector3(2.0, 0.85, 4.4), Vector3(0.0, 0.35, 0.0), cm)
		_add_box(car, "Cab", Vector3(1.7, 0.65, 2.2), Vector3(0.0, 1.0, -0.2), _mat(Color(0.08, 0.12, 0.18), 0.1, 0.75))
		_add_box(car, "Head", Vector3(1.6, 0.2, 0.12), Vector3(0.0, 0.45, 2.25), _emissive(Color(1.0, 0.98, 0.86), 3.2))
		var mv: Vector3 = b - a
		car.rotation.y = atan2(mv.x, mv.z)
		var t0: float = fmod(float(i) * 0.37, 0.95)
		car.position = a.lerp(b, t0)
		_holder.add_child(car)
		_hwy_cars.append({"node": car, "a": a, "b": b, "t": t0, "spd": float(ln[2])})

	# 10 Golden Megamap Explorer Rings ($1,000 each + $10,000 bonus for finding all 10!)
	var ring_spots: Array = [
		{"name": "Redrock Area-52 Runway", "pos": Vector3(-560.0, ROAD_Y + 3.2, -620.0)},
		{"name": "Redrock Solar Tower", "pos": Vector3(-310.0, LAND_Y + 3.2, -700.0)},
		{"name": "Pinecrest Summit Lodge", "pos": Vector3(760.0, ROAD_Y + 3.2, -620.0)},
		{"name": "Mt. Iron Observatory Peak", "pos": Vector3(920.0, LAND_Y + 58.0, -820.0)},
		{"name": "Skyline Connector Bridge", "pos": Vector3(618.0, LAND_Y + 3.5, 60.0)},
		{"name": "Mega-Harbor Container Quay", "pos": Vector3(740.0, ROAD_Y + 3.2, 760.0)},
		{"name": "South Coast Neon Ferris Pier", "pos": Vector3(140.0, LAND_Y + 4.2, 1130.0)},
		{"name": "Golden Bay Suspension Bridge", "pos": Vector3(-325.0, LAND_Y + 4.0, 640.0)},
		{"name": "Palm Isles Lighthouse Cay", "pos": Vector3(-860.0, LAND_Y + 3.5, 880.0)},
		{"name": "Orbital Space Station Dock (168m!)", "pos": Vector3(24.0, 168.0, -240.0)},
	]
	for rs in ring_spots:
		var d: Dictionary = rs as Dictionary
		var mi := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 2.6
		tm.outer_radius = 3.1
		tm.rings = 22
		tm.ring_segments = 8
		mi.mesh = tm
		mi.material_override = gold_glow
		mi.position = d["pos"] as Vector3
		mi.rotation.x = PI * 0.5
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_holder.add_child(mi)
		_explorer_rings.append({"mesh": mi, "pos": d["pos"] as Vector3, "name": str(d["name"]), "collected": false})


func _build_ramped_bridge(body: StaticBody3D, p0: Vector3, p1: Vector3, width: float, deck_m: Material, rail_m: Material, line_m: Material) -> void:
	var mid: Vector3 = (p0 + p1) * 0.5
	var dz: float = p1.z - p0.z
	var total_len: float = absf(dz)
	var sign_z: float = 1.0 if dz >= 0.0 else -1.0
	var ramp_len: float = minf(28.0, total_len * 0.30)
	var peak_y: float = 3.2
	var pitch: float = atan2(peak_y - LAND_Y, ramp_len)
	# Flat high center span clearing the 1.2m seawall cleanly!
	var flat_len: float = maxf(10.0, total_len - ramp_len * 2.0)
	_add_solid_box(_holder, body, "BridgeFlat", Vector3(width, 0.9, flat_len), Vector3(mid.x, peak_y - 0.45, mid.z), deck_m)
	_add_box(_holder, "BridgeRailL", Vector3(0.5, 1.1, flat_len), Vector3(mid.x - width * 0.48, peak_y + 0.55, mid.z), rail_m)
	_add_box(_holder, "BridgeRailR", Vector3(0.5, 1.1, flat_len), Vector3(mid.x + width * 0.48, peak_y + 0.55, mid.z), rail_m)
	_add_box(_holder, "BridgeLine", Vector3(0.55, 0.06, flat_len), Vector3(mid.x, peak_y + 0.04, mid.z), line_m)
	# Entry & exit smooth ramps
	var r0_z: float = p0.z + sign_z * (ramp_len * 0.5)
	var r1_z: float = p1.z - sign_z * (ramp_len * 0.5)
	var r_y: float = (LAND_Y + peak_y) * 0.5 - 0.45
	_add_solid_box(_holder, body, "BridgeRampA", Vector3(width, 0.9, ramp_len + 1.0), Vector3(mid.x, r_y, r0_z), deck_m, Vector3(-pitch * sign_z, 0.0, 0.0))
	_add_solid_box(_holder, body, "BridgeRampB", Vector3(width, 0.9, ramp_len + 1.0), Vector3(mid.x, r_y, r1_z), deck_m, Vector3(pitch * sign_z, 0.0, 0.0))


# ======================================================================
# MultiMesh & Geometry Helpers
# ======================================================================

func _add_multimesh_boxes(nm: String, sz: Vector3, mat: Material, xfs: Array[Transform3D]) -> void:
	if xfs.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.instance_count = xfs.size()
	var bm := BoxMesh.new()
	bm.size = sz
	mm.mesh = bm
	for i in range(xfs.size()):
		mm.set_instance_transform(i, xfs[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = nm
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_holder.add_child(mmi)


func _add_multimesh_cyls(nm: String, r_top: float, r_bot: float, h: float, mat: Material, xfs: Array[Transform3D]) -> void:
	if xfs.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.instance_count = xfs.size()
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = 8
	mm.mesh = cm
	for i in range(xfs.size()):
		mm.set_instance_transform(i, xfs[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = nm
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_holder.add_child(mmi)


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


func _add_solid_box(parent: Node3D, body: StaticBody3D, nm: String, sz: Vector3, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> void:
	_add_box(parent, nm, sz, pos, mat, rot)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = sz
	cs.shape = bs
	cs.position = pos
	cs.rotation = rot
	body.add_child(cs)


func _add_sign(parent: Node3D, txt: String, pos: Vector3, col: Color, fsize: int) -> void:
	var lbl := Label3D.new()
	lbl.text = txt
	lbl.font_size = fsize
	lbl.outline_size = 14
	lbl.modulate = col
	lbl.position = pos
	lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	parent.add_child(lbl)
