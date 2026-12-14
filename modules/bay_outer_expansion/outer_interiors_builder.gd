## Procedural Doorway & Sky-Pocket Interior Builder for Iron Bay Outer Districts.
## Builds 4 distinct enterable outer-district interiors at y = 310m (shadowless, 2 OmniLight3Ds each):
##   1. Area-52 Classified Vault & Prototype Lab (Redrock Canyon)
##   2. Pinecrest Alpine Lodge (Pinecrest Highlands)
##   3. Palm Isles Lighthouse Observatory & Suite (Palm Isles Archipelago)
##   4. South Coast Neon Pier Arcade & Lounge (South Coast Amusement Pier)
extends RefCounted

const OUTER_DOORS: Array = [
	{
		"id": "area52_vault",
		"name": "Area-52 Classified Vault",
		"district": "Redrock Canyon",
		"theme": "vault",
		"pos": Vector3(-560.0, 0.2, -547.5),
		"yaw": 0.0,
		"accent": Color(0.16, 0.94, 1.0),
		"subtitle": "CLASSIFIED PROTOTYPE LAB",
	},
	{
		"id": "pinecrest_lodge",
		"name": "Pinecrest Alpine Lodge",
		"district": "Pinecrest Highlands",
		"theme": "lodge",
		"pos": Vector3(520.0, 0.2, -558.0),
		"yaw": 0.0,
		"accent": Color(1.0, 0.66, 0.24),
		"subtitle": "HIGHLAND SAFEHOUSE & SUMMIT WARP",
	},
	{
		"id": "palm_lighthouse",
		"name": "Palm Isles Lighthouse Suite",
		"district": "Palm Isles Archipelago",
		"theme": "lighthouse",
		"pos": Vector3(-860.0, 0.2, 913.5),
		"yaw": PI,
		"accent": Color(1.0, 0.88, 0.34),
		"subtitle": "COASTAL OBSERVATORY & SPA",
	},
	{
		"id": "pier_arcade",
		"name": "South Coast Neon Arcade",
		"district": "South Coast Pier",
		"theme": "arcade",
		"pos": Vector3(140.0, 0.7, 1086.0),
		"yaw": PI,
		"accent": Color(1.0, 0.24, 0.82),
		"subtitle": "BOARDWALK ARCADE & LOUNGE",
	},
]


func build_all(world_holder: Node3D, interiors_holder: Node3D, base_y: float) -> Dictionary:
	var entries: Dictionary = {}
	var anim_nodes: Array[Node3D] = []
	for idx in range(OUTER_DOORS.size()):
		var spec: Dictionary = OUTER_DOORS[idx] as Dictionary
		var room_origin := Vector3(-120.0 + float(idx) * 44.0, base_y, -240.0)
		var built: Dictionary = _build_one(world_holder, interiors_holder, spec, room_origin, anim_nodes)
		entries[str(spec["id"])] = built
	return {"entries": entries, "anim_nodes": anim_nodes}


func _build_one(world_holder: Node3D, interiors_holder: Node3D, spec: Dictionary, origin: Vector3, anim_nodes: Array[Node3D]) -> Dictionary:
	var oid: String = str(spec["id"])
	var pname: String = str(spec["name"])
	var theme: String = str(spec["theme"])
	var pos: Vector3 = spec["pos"] as Vector3
	var yaw: float = float(spec["yaw"])
	var accent: Color = spec["accent"] as Color

	# Exterior doorway portal + glowing ground ring + 3D sign
	var door_node := Node3D.new()
	door_node.name = "OuterDoor_%s" % oid
	door_node.position = pos
	door_node.rotation.y = yaw
	world_holder.add_child(door_node)

	var frame_m := _mat(Color(0.14, 0.16, 0.20), 0.36, 0.65)
	var glass_m := _mat(Color(0.08, 0.16, 0.24), 0.12, 0.38)
	glass_m.emission_enabled = true
	glass_m.emission = accent * 0.42
	glass_m.emission_energy_multiplier = 1.3
	var ring_m := _emissive(accent, 3.2)

	_add_box(door_node, "PostL", Vector3(0.24, 3.2, 0.30), Vector3(-1.25, 1.6, 0.0), frame_m)
	_add_box(door_node, "PostR", Vector3(0.24, 3.2, 0.30), Vector3(1.25, 1.6, 0.0), frame_m)
	_add_box(door_node, "Header", Vector3(2.85, 0.48, 0.40), Vector3(0.0, 3.25, 0.0), frame_m)
	_add_box(door_node, "DoorLeaf", Vector3(2.20, 2.95, 0.14), Vector3(0.0, 1.48, -0.05), glass_m)
	_add_box(door_node, "NeonBar", Vector3(2.75, 0.10, 0.10), Vector3(0.0, 3.55, 0.22), ring_m)

	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 1.05
	tm.outer_radius = 1.24
	tm.rings = 26
	tm.ring_segments = 6
	ring.mesh = tm
	ring.material_override = ring_m
	ring.position = Vector3(0.0, 0.08, 1.55)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	door_node.add_child(ring)

	var sign_lbl := Label3D.new()
	sign_lbl.text = "%s\nENTER [B]" % pname.to_upper()
	sign_lbl.font_size = 38
	sign_lbl.outline_size = 10
	sign_lbl.modulate = accent
	sign_lbl.position = Vector3(0.0, 4.25, 0.3)
	sign_lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	door_node.add_child(sign_lbl)

	var room_info: Dictionary = _build_room(interiors_holder, oid, pname, theme, accent, origin, anim_nodes)
	var entry_trigger: Vector3 = door_node.global_transform * Vector3(0.0, 0.0, 1.55)
	var exit_drop: Vector3 = door_node.global_transform * Vector3(0.0, 0.25, 2.6)

	return {
		"id": oid,
		"name": pname,
		"district": str(spec["district"]),
		"subtitle": str(spec["subtitle"]),
		"door_pos": entry_trigger,
		"door_exit_pos": exit_drop,
		"ring_mat": ring_m,
		"room_origin": origin,
		"spawn_pos": room_info["spawn_pos"],
		"stations": room_info["stations"],
	}


func _build_room(parent: Node3D, oid: String, pname: String, theme: String, accent: Color, origin: Vector3, anim_nodes: Array[Node3D]) -> Dictionary:
	var room := Node3D.new()
	room.name = "OuterInterior_%s" % oid
	room.position = origin
	parent.add_child(room)

	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	room.add_child(body)

	var w: float = 15.0 if theme == "vault" or theme == "arcade" else 13.5
	var d: float = 13.0 if theme == "vault" else 11.5
	var h: float = 4.5 if theme == "vault" else 4.1

	var floor_col := Color(0.14, 0.16, 0.20)
	var wall_col := Color(0.20, 0.23, 0.28)
	var ceil_col := Color(0.10, 0.12, 0.16)
	var lt_col := accent.lerp(Color.WHITE, 0.45)
	match theme:
		"lodge":
			floor_col = Color(0.30, 0.19, 0.11)
			wall_col = Color(0.42, 0.26, 0.15)
			ceil_col = Color(0.24, 0.16, 0.10)
			lt_col = Color(1.0, 0.86, 0.66)
		"lighthouse":
			floor_col = Color(0.84, 0.82, 0.78)
			wall_col = Color(0.92, 0.94, 0.96)
			ceil_col = Color(0.86, 0.90, 0.94)
			lt_col = Color(1.0, 0.95, 0.80)
		"arcade":
			floor_col = Color(0.08, 0.06, 0.14)
			wall_col = Color(0.11, 0.08, 0.18)
			ceil_col = Color(0.06, 0.05, 0.10)
			lt_col = Color(0.92, 0.55, 1.0)

	var floor_m := _mat(floor_col, 0.35, 0.15)
	var wall_m := _mat(wall_col, 0.72, 0.08)
	var ceil_m := _mat(ceil_col, 0.82, 0.05)
	var metal_m := _mat(Color(0.56, 0.60, 0.66), 0.28, 0.82)
	var wood_m := _mat(Color(0.26, 0.16, 0.10), 0.58, 0.05)
	var neon_m := _emissive(accent, 3.0)

	# Room shell + colliders
	_add_solid_box(room, body, "Floor", Vector3(w, 0.4, d), Vector3(0.0, -0.2, 0.0), floor_m)
	_add_solid_box(room, body, "Ceiling", Vector3(w, 0.3, d), Vector3(0.0, h + 0.15, 0.0), ceil_m)
	_add_solid_box(room, body, "WallN", Vector3(w, h, 0.35), Vector3(0.0, h * 0.5, -d * 0.5), wall_m)
	_add_solid_box(room, body, "WallS", Vector3(w, h, 0.35), Vector3(0.0, h * 0.5, d * 0.5), wall_m)
	_add_solid_box(room, body, "WallW", Vector3(0.35, h, d), Vector3(-w * 0.5, h * 0.5, 0.0), wall_m)
	_add_solid_box(room, body, "WallE", Vector3(0.35, h, d), Vector3(w * 0.5, h * 0.5, 0.0), wall_m)

	# 2 shadowless OmniLights for clean 80+ FPS
	for lx in [-w * 0.25, w * 0.25]:
		var lt := OmniLight3D.new()
		lt.position = Vector3(float(lx), h - 0.55, 0.0)
		lt.light_color = lt_col
		lt.light_energy = 2.8
		lt.omni_range = 18.0
		lt.shadow_enabled = false
		room.add_child(lt)

	# South Exit Door
	_add_box(room, "ExitDoor", Vector3(1.8, 2.6, 0.14), Vector3(0.0, 1.3, d * 0.5 - 0.22), _mat(Color(0.20, 0.18, 0.22), 0.45, 0.35))
	_add_box(room, "ExitSign", Vector3(1.2, 0.24, 0.08), Vector3(0.0, 2.85, d * 0.5 - 0.24), neon_m)

	var stations: Array[Dictionary] = []
	stations.append({"action": "exit", "label": "Exit %s [B]" % pname, "pos": origin + Vector3(0.0, 0.0, d * 0.5 - 1.2)})

	match theme:
		"vault":
			# Central Holographic Saucer Containment Core (rotating!)
			_add_solid_box(room, body, "CorePedestal", Vector3(3.2, 0.8, 3.2), Vector3(0.0, 0.4, -0.6), metal_m)
			var holo_ring := _emissive(Color(0.14, 0.96, 1.0), 4.0)
			_add_box(room, "HoloTrim", Vector3(3.35, 0.12, 3.35), Vector3(0.0, 0.86, -0.6), holo_ring)
			var saucer := Node3D.new()
			saucer.name = "VaultSaucerProto"
			saucer.position = Vector3(0.0, 2.15, -0.6)
			room.add_child(saucer)
			var disc := MeshInstance3D.new()
			var dc := CylinderMesh.new()
			dc.top_radius = 0.65
			dc.bottom_radius = 1.65
			dc.height = 0.36
			dc.radial_segments = 20
			disc.mesh = dc
			disc.material_override = metal_m
			disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			saucer.add_child(disc)
			var dome := MeshInstance3D.new()
			var sp := SphereMesh.new()
			sp.radius = 0.68
			sp.height = 0.85
			dome.mesh = sp
			dome.material_override = holo_ring
			dome.position = Vector3(0.0, 0.26, 0.0)
			dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			saucer.add_child(dome)
			anim_nodes.append(saucer)
			# Server racks along West & North walls
			for sz in [-3.4, -1.2, 1.0]:
				_add_solid_box(room, body, "ServerRack", Vector3(0.95, 2.6, 1.3), Vector3(-6.4, 1.3, float(sz)), _mat(Color(0.10, 0.12, 0.16), 0.35, 0.72))
				_add_box(room, "ServerLED", Vector3(0.08, 1.8, 0.9), Vector3(-5.88, 1.4, float(sz)), holo_ring)
			# Intel Terminal (East)
			_add_solid_box(room, body, "IntelDesk", Vector3(1.1, 1.0, 2.2), Vector3(6.2, 0.5, -2.0), metal_m)
			_add_box(room, "IntelScreen", Vector3(0.10, 0.8, 1.6), Vector3(6.6, 1.45, -2.0), holo_ring)
			_add_station_marker(room, Vector3(4.9, 0.0, -2.0), Color(0.18, 0.96, 1.0), "CLASSIFIED INTEL [B]")
			stations.append({"action": "vault_intel", "label": "Download Area-52 Intel (+$1,200) [B]", "pos": origin + Vector3(4.9, 0.0, -2.0)})
			# Prototype Armory Bench (North-West)
			_add_solid_box(room, body, "ProtoBench", Vector3(2.6, 0.95, 1.0), Vector3(-3.8, 0.48, -5.2), metal_m)
			_add_box(room, "BenchGlow", Vector3(2.4, 0.08, 0.8), Vector3(-3.8, 0.98, -5.2), _emissive(Color(1.0, 0.62, 0.16), 3.2))
			_add_station_marker(room, Vector3(-3.8, 0.0, -3.9), Color(1.0, 0.68, 0.18), "PROTOTYPE ARMORY [B]")
			stations.append({"action": "vault_armory", "label": "Equip Prototype Armor & Max Ammo [B]", "pos": origin + Vector3(-3.8, 0.0, -3.9)})

		"lodge":
			# Stone Fireplace + Glowing Embers on North Wall
			var stone_m := _mat(Color(0.46, 0.45, 0.44), 0.92, 0.0)
			var ember_m := _emissive(Color(1.0, 0.42, 0.10), 4.5)
			_add_solid_box(room, body, "Hearth", Vector3(3.4, 3.6, 1.1), Vector3(0.0, 1.8, -5.0), stone_m)
			_add_box(room, "FireGlow", Vector3(1.6, 0.85, 0.35), Vector3(0.0, 0.55, -4.35), ember_m)
			# Alpine Rug + Sofa + Table
			_add_box(room, "LodgeRug", Vector3(4.8, 0.04, 3.4), Vector3(0.0, 0.02, -0.5), _mat(Color(0.56, 0.18, 0.14), 0.92, 0.0))
			_add_solid_box(room, body, "LodgeSofa", Vector3(3.2, 0.9, 1.0), Vector3(0.0, 0.45, 1.4), _mat(Color(0.28, 0.22, 0.16), 0.84, 0.0))
			_add_solid_box(room, body, "LodgeTable", Vector3(1.8, 0.48, 0.9), Vector3(0.0, 0.24, -0.2), wood_m)
			# Snowy Mountain Window (West Wall)
			var snow_win := _emissive(Color(0.68, 0.84, 0.98), 1.4)
			_add_box(room, "AlpineView", Vector3(0.10, 2.0, 5.2), Vector3(-w * 0.5 + 0.22, 2.1, -0.5), snow_win)
			# Stations
			_add_station_marker(room, Vector3(0.0, 0.0, -2.8), Color(1.0, 0.62, 0.20), "HEARTH REST [B]")
			stations.append({"action": "lodge_rest", "label": "Rest by Hearth (100% HP + Clear Heat) [B]", "pos": origin + Vector3(0.0, 0.0, -2.8)})
			_add_solid_box(room, body, "SupplyLocker", Vector3(1.0, 2.0, 1.6), Vector3(-5.8, 1.0, -3.5), wood_m)
			_add_station_marker(room, Vector3(-4.5, 0.0, -3.5), Color(0.98, 0.82, 0.28), "SUPPLY LOCKER [B]")
			stations.append({"action": "refill_ammo", "label": "Refill All Weapon Ammo [B]", "pos": origin + Vector3(-4.5, 0.0, -3.5)})
			_add_solid_box(room, body, "SummitMap", Vector3(1.0, 1.0, 1.8), Vector3(5.8, 0.5, -1.5), wood_m)
			_add_station_marker(room, Vector3(4.5, 0.0, -1.5), Color(0.32, 0.96, 0.58), "MT. IRON SUMMIT WARP [B]")
			stations.append({"action": "warp_summit", "label": "Fast-Travel to Mt. Iron Observatory Peak [B]", "pos": origin + Vector3(4.5, 0.0, -1.5)})

		"lighthouse":
			# Rotating Fresnel Beacon Pedestal (center)
			var aqua_m := _emissive(Color(0.18, 0.88, 0.96), 1.4)
			_add_box(room, "OceanViewN", Vector3(7.5, 2.2, 0.08), Vector3(0.0, 2.2, -d * 0.5 + 0.22), aqua_m)
			_add_solid_box(room, body, "LensStand", Vector3(2.0, 1.2, 2.0), Vector3(0.0, 0.6, -1.0), metal_m)
			var lens_rig := Node3D.new()
			lens_rig.name = "LighthouseLensReplica"
			lens_rig.position = Vector3(0.0, 2.0, -1.0)
			room.add_child(lens_rig)
			var gold_m := _emissive(Color(1.0, 0.90, 0.42), 4.5)
			_add_box(lens_rig, "LensCore", Vector3(0.95, 1.15, 0.95), Vector3.ZERO, gold_m)
			_add_box(lens_rig, "LensBeam", Vector3(3.4, 0.22, 0.22), Vector3.ZERO, gold_m)
			anim_nodes.append(lens_rig)
			# Resort Lounge Bed (West)
			_add_solid_box(room, body, "SuiteBed", Vector3(2.4, 0.62, 2.8), Vector3(-4.6, 0.31, -2.0), wood_m)
			_add_box(room, "SuiteSheet", Vector3(2.25, 0.22, 2.65), Vector3(-4.6, 0.70, -2.0), _mat(Color(0.96, 0.97, 0.98), 0.85, 0.0))
			_add_station_marker(room, Vector3(-3.0, 0.0, -2.0), Color(0.24, 0.96, 0.72), "COASTAL SPA REST [B]")
			stations.append({"action": "spa_rest", "label": "Coastal Spa Rest (100% HP + 50% Armor) [B]", "pos": origin + Vector3(-3.0, 0.0, -2.0)})
			# Beacon Control Console (East)
			_add_solid_box(room, body, "BeaconConsole", Vector3(1.1, 1.1, 1.8), Vector3(5.4, 0.55, -1.5), metal_m)
			_add_station_marker(room, Vector3(4.1, 0.0, -1.5), Color(1.0, 0.86, 0.24), "BEACON SIGNAL BONUS [B]")
			stations.append({"action": "beacon_bonus", "label": "Pulse Harbor Beacon (+$500 Marine Bonus) [B]", "pos": origin + Vector3(4.1, 0.0, -1.5)})

		"arcade":
			# Glowing Synthwave Grid Floor + 6 Neon Arcade Cabinets + Spinning Prism
			var grid_m := _emissive(Color(0.86, 0.18, 0.74), 1.5)
			_add_box(room, "ArcadeGrid", Vector3(7.5, 0.04, 6.0), Vector3(0.0, 0.02, -0.4), grid_m)
			var cab_cols: Array = [Color(1.0, 0.22, 0.72), Color(0.14, 0.94, 1.0), Color(1.0, 0.82, 0.16)]
			for ci in range(6):
				var cx: float = -4.6 + float(ci) * 1.84
				var cm := _emissive(cab_cols[ci % cab_cols.size()] as Color, 3.2)
				_add_solid_box(room, body, "Cabinet_%d" % ci, Vector3(0.95, 2.0, 0.95), Vector3(cx, 1.0, -4.6), _mat(Color(0.12, 0.10, 0.18), 0.4, 0.3))
				_add_box(room, "CabScreen_%d" % ci, Vector3(0.75, 0.65, 0.08), Vector3(cx, 1.35, -4.08), cm)
			var prism := Node3D.new()
			prism.name = "ArcadeNeonPrism"
			prism.position = Vector3(0.0, h - 0.85, -0.5)
			room.add_child(prism)
			_add_box(prism, "PrismA", Vector3(2.2, 0.28, 0.28), Vector3.ZERO, neon_m)
			_add_box(prism, "PrismB", Vector3(0.28, 0.28, 2.2), Vector3.ZERO, _emissive(Color(0.14, 0.94, 1.0), 3.6))
			anim_nodes.append(prism)
			# High-Score Jackpot Station (North)
			_add_station_marker(room, Vector3(0.0, 0.0, -3.1), Color(1.0, 0.84, 0.20), "JACKPOT CABINET [B]")
			stations.append({"action": "arcade_jackpot", "label": "Play Retro High-Score Cabinet (+$350-$900) [B]", "pos": origin + Vector3(0.0, 0.0, -3.1)})
			# Energy Drink Bar (East)
			_add_solid_box(room, body, "EnergyBar", Vector3(1.1, 1.1, 4.4), Vector3(6.2, 0.55, 0.0), _mat(Color(0.16, 0.12, 0.24), 0.4, 0.2))
			_add_box(room, "BarNeon", Vector3(1.2, 0.08, 4.5), Vector3(6.2, 1.14, 0.0), _emissive(Color(0.16, 0.96, 1.0), 3.2))
			_add_station_marker(room, Vector3(4.8, 0.0, 0.0), Color(0.16, 0.96, 1.0), "NEON ENERGY BAR [B]")
			stations.append({"action": "energy_bar", "label": "Order Neon Surge (100% HP + Clear Heat) [B]", "pos": origin + Vector3(4.8, 0.0, 0.0)})

	return {"spawn_pos": origin + Vector3(0.0, 0.2, d * 0.5 - 2.4), "stations": stations}


func _add_station_marker(parent: Node3D, local_pos: Vector3, col: Color, title: String) -> void:
	var m := _emissive(col, 2.6)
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
