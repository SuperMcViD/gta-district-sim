import re
from pathlib import Path

ROOT = Path.home() / "gta-district-sim"
(ROOT / "scripts/world").mkdir(parents=True, exist_ok=True)
(ROOT / "scripts/ui").mkdir(parents=True, exist_ok=True)

city_gd = """extends Node3D

var _stunt_cd: float = 0.0
var _ramps: Array = []
var _water_mat: StandardMaterial3D = null
var _t: float = 0.0
var _cop: Node3D = null
var _cop_l: MeshInstance3D = null
var _cop_r: MeshInstance3D = null
var _yachts: Array = []
var _traffic_lights: Array = []
var _player_rig: Dictionary = {}
var _walk_phase: float = 0.0
var _last_player_pos: Vector3 = Vector3.ZERO
var _ped_rigs: Array = []


func _ready() -> void:
	var w: Node3D = get_parent().get_parent() as Node3D
	if w == null:
		return
	_clear_old_greybox(w)
	_setup_sunset_atmosphere(w)
	_build_city_roads_and_sidewalks(w)
	_build_beach_boardwalk_and_marina(w)
	_build_skyline_architecture(w)
	_build_palms_lamps_and_signals(w)
	_build_stunt_ramps(w)
	_upgrade_player_character(w)
	_upgrade_hero_vehicles(w)
	_spawn_police_cruiser(w)
	call_deferred("_upgrade_ambient_pools", w)
	print("[IRON_BAY_CITY_READY] 3D city, vehicles, character, beach & marina built.")


func _process(delta: float) -> void:
	_t += delta
	if _stunt_cd > 0.0:
		_stunt_cd -= delta
	if _water_mat != null:
		_water_mat.uv1_offset = Vector3(_t * 0.025, _t * 0.018, 0.0)
	_animate_yachts()
	_animate_traffic_signals()
	_animate_player_rig(delta)
	_animate_ped_rigs(delta)
	_update_nitro_and_stunts()
	_update_police_pursuit(delta)


func _mat(col: Color, rough: float = 0.55, metal: float = 0.0, emit: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = emit
	return m


func _clear_old_greybox(w: Node3D) -> void:
	var dist: Node3D = w.get_node_or_null("District") as Node3D
	if dist == null:
		return
	for old_name in ["BlockoutTowerNorth", "BlockoutTowerSouth", "HarborWarehouse", "DockWarehouse", "RoadNorthSouth", "RoadEastWest"]:
		var n: Node = dist.get_node_or_null(old_name)
		if n != null:
			n.queue_free()


func _setup_sunset_atmosphere(w: Node3D) -> void:
	var we: WorldEnvironment = w.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if we != null and we.environment != null:
		var env: Environment = we.environment
		var sm := ProceduralSkyMaterial.new()
		sm.sky_top_color = Color(0.08, 0.24, 0.54, 1.0)
		sm.sky_horizon_color = Color(0.96, 0.58, 0.34, 1.0)
		sm.sky_curve = 0.22
		sm.ground_bottom_color = Color(0.10, 0.14, 0.20, 1.0)
		sm.ground_horizon_color = Color(0.68, 0.44, 0.32, 1.0)
		sm.sun_angle_max = 14.0
		var sk := Sky.new()
		sk.sky_material = sm
		env.sky = sk
		env.background_mode = Environment.BG_SKY
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.ambient_light_energy = 0.65
		env.tonemap_mode = Environment.TONE_MAPPER_ACES
		env.tonemap_exposure = 1.0
		env.glow_enabled = true
		env.glow_hdr_threshold = 1.35
		env.glow_intensity = 0.6
		env.glow_bloom = 0.12
		env.fog_enabled = true
		env.fog_light_color = Color(0.76, 0.56, 0.48, 1.0)
		env.fog_density = 0.00042

	var sun: DirectionalLight3D = w.get_node_or_null("DirectionalLight3D") as DirectionalLight3D
	if sun != null:
		sun.rotation_degrees = Vector3(-24.0, -52.0, 0.0)
		sun.light_color = Color(1.0, 0.84, 0.64, 1.0)
		sun.light_energy = 1.85
		sun.shadow_enabled = true
		sun.directional_shadow_max_distance = 220.0


func _tex_asphalt() -> ImageTexture:
	var img: Image = Image.create_empty(128, 128, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 404
	for y in range(128):
		for x in range(128):
			var g: float = clampf(0.15 + rng.randf_range(-0.035, 0.035), 0.09, 0.22)
			img.set_pixel(x, y, Color(g, g * 1.01, g * 1.04, 1.0))
	return ImageTexture.create_from_image(img)


func _tex_road_lanes() -> ImageTexture:
	var img: Image = Image.create_empty(256, 256, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	for y in range(256):
		for x in range(256):
			var n: float = rng.randf_range(-0.025, 0.025)
			var base: float = clampf(0.125 + n, 0.08, 0.18)
			var col := Color(base, base * 1.01, base * 1.04, 1.0)
			if x <= 6 or x >= 249:
				col = Color(0.55, 0.55, 0.57, 1.0)
			elif (x >= 122 and x <= 125) or (x >= 130 and x <= 133):
				col = Color(0.92, 0.72, 0.14, 1.0)
			elif ((x >= 62 and x <= 65) or (x >= 190 and x <= 193)) and ((y / 32) % 2 == 0):
				col = Color(0.82, 0.83, 0.85, 1.0)
			img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)


func _tex_sidewalk() -> ImageTexture:
	var img: Image = Image.create_empty(128, 128, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 909
	for y in range(128):
		for x in range(128):
			var c: float = clampf(0.58 + rng.randf_range(-0.03, 0.03), 0.48, 0.66)
			if (x % 32) == 0 or (y % 32) == 0:
				c -= 0.14
			img.set_pixel(x, y, Color(c * 1.02, c, c * 0.96, 1.0))
	return ImageTexture.create_from_image(img)


func _tex_sand() -> ImageTexture:
	var img: Image = Image.create_empty(128, 128, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 515
	for y in range(128):
		for x in range(128):
			var n: float = rng.randf_range(-0.04, 0.04)
			img.set_pixel(x, y, Color(clampf(0.84 + n, 0.72, 0.94), clampf(0.75 + n, 0.64, 0.85), clampf(0.56 + n, 0.46, 0.66), 1.0))
	return ImageTexture.create_from_image(img)


func _tex_water() -> ImageTexture:
	var img: Image = Image.create_empty(128, 128, false, Image.FORMAT_RGBA8)
	for y in range(128):
		for x in range(128):
			var w1: float = sin(float(x) * 0.25 + cos(float(y) * 0.2) * 1.5)
			var w2: float = cos(float(y) * 0.35 - float(x) * 0.12)
			var v: float = (w1 + w2) * 0.25 + 0.5
			img.set_pixel(x, y, Color(lerpf(0.02, 0.12, v), lerpf(0.32, 0.58, v), lerpf(0.52, 0.74, v), 1.0))
	return ImageTexture.create_from_image(img)


func _tex_facade(sd: int, wall_c: Color, accent_c: Color) -> Array:
	var w: int = 128
	var h: int = 256
	var alb: Image = Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	var emi: Image = Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	for y in range(h):
		for x in range(w):
			var col: Color = wall_c
			var ec := Color(0.0, 0.0, 0.0, 1.0)
			var gx: int = x % 16
			var gy: int = y % 20
			if gy <= 2:
				col = wall_c.lightened(0.12)
			elif gx >= 2 and gx <= 13 and gy >= 4 and gy <= 16:
				var cell: int = ((x / 16) * 29 + (y / 20) * 17 + sd) % 13
				if gx == 2 or gx == 13 or gy == 4:
					col = wall_c.darkened(0.45)
				elif cell < 4:
					var warm: Color = Color(1.0, 0.86, 0.58, 1.0).lerp(accent_c, 0.28)
					col = warm
					ec = warm * 0.85
				elif cell == 5:
					col = accent_c.lerp(Color(0.9, 0.96, 1.0), 0.35)
					ec = col * 0.75
				else:
					col = Color(0.11, 0.17, 0.24, 1.0)
			alb.set_pixel(x, y, col)
			emi.set_pixel(x, y, ec)
	return [ImageTexture.create_from_image(alb), ImageTexture.create_from_image(emi)]


func _build_city_roads_and_sidewalks(w: Node3D) -> void:
	var dist: Node3D = w.get_node_or_null("District") as Node3D
	if dist == null:
		return

	var ground_mesh: MeshInstance3D = dist.get_node_or_null("Ground/MeshInstance3D") as MeshInstance3D
	if ground_mesh != null:
		var gm := StandardMaterial3D.new()
		gm.albedo_texture = _tex_asphalt()
		gm.uv1_scale = Vector3(80.0, 80.0, 1.0)
		gm.roughness = 0.9
		ground_mesh.set_surface_override_material(0, gm)

	var roads := Node3D.new()
	roads.name = "CityRoads"
	dist.add_child(roads)

	var road_tex: ImageTexture = _tex_road_lanes()
	var sw_tex: ImageTexture = _tex_sidewalk()
	var sw_mat := StandardMaterial3D.new()
	sw_mat.albedo_texture = sw_tex
	sw_mat.uv1_scale = Vector3(4.0, 60.0, 1.0)
	sw_mat.roughness = 0.85

	# North-South Avenues using PlaneMesh (exact un-stretched UVs!)
	for ax in [-42.0, 0.0, 48.0, 96.0]:
		var r := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(14.0, 420.0)
		r.mesh = pm
		r.position = Vector3(ax, 0.03, 10.0)
		var rmat := StandardMaterial3D.new()
		rmat.albedo_texture = road_tex
		rmat.uv1_scale = Vector3(1.0, 28.0, 1.0)
		rmat.roughness = 0.78
		r.set_surface_override_material(0, rmat)
		roads.add_child(r)

		# Raised concrete sidewalks along both sides of each avenue
		for side in [-9.2, 9.2]:
			var sw := MeshInstance3D.new()
			var sb := BoxMesh.new()
			sb.size = Vector3(4.4, 0.24, 420.0)
			sw.mesh = sb
			sw.position = Vector3(ax + side, 0.12, 10.0)
			sw.set_surface_override_material(0, sw_mat)
			roads.add_child(sw)

	# East-West Cross Streets
	for az in [-140.0, -70.0, 0.0, 70.0, 140.0]:
		var cr := MeshInstance3D.new()
		var pm2 := PlaneMesh.new()
		pm2.size = Vector2(14.0, 200.0)
		cr.mesh = pm2
		cr.position = Vector3(28.0, 0.045, az)
		cr.rotation_degrees = Vector3(0.0, 90.0, 0.0)
		var rmat2 := StandardMaterial3D.new()
		rmat2.albedo_texture = road_tex
		rmat2.uv1_scale = Vector3(1.0, 14.0, 1.0)
		rmat2.roughness = 0.78
		cr.set_surface_override_material(0, rmat2)
		roads.add_child(cr)

	# Zebra crosswalks at key Ocean Blvd intersections
	var cw_mat := _mat(Color(0.88, 0.88, 0.90), 0.75)
	var stripe_m := BoxMesh.new()
	stripe_m.size = Vector3(0.75, 0.03, 2.6)
	for iz in [-140.0, -70.0, 0.0, 70.0]:
		for s in range(-5, 6, 2):
			var st := MeshInstance3D.new()
			st.mesh = stripe_m
			st.position = Vector3(float(s) * 1.1, 0.06, iz - 8.2)
			st.set_surface_override_material(0, cw_mat)
			roads.add_child(st)


func _build_beach_boardwalk_and_marina(w: Node3D) -> void:
	var dist: Node3D = w.get_node_or_null("District") as Node3D
	if dist == null:
		return

	var wt: MeshInstance3D = dist.get_node_or_null("IronBayWater") as MeshInstance3D
	if wt != null:
		wt.position = Vector3(-225.0, -0.35, 20.0)
		_water_mat = StandardMaterial3D.new()
		_water_mat.albedo_texture = _tex_water()
		_water_mat.uv1_scale = Vector3(26.0, 56.0, 1.0)
		_water_mat.metallic = 0.42
		_water_mat.roughness = 0.10
		wt.set_surface_override_material(0, _water_mat)

	var coast := Node3D.new()
	coast.name = "BeachAndMarina"
	dist.add_child(coast)

	# Golden sand beach strip between Ocean Drive and the ocean
	var beach := MeshInstance3D.new()
	var bmesh := PlaneMesh.new()
	bmesh.size = Vector2(54.0, 500.0)
	beach.mesh = bmesh
	beach.position = Vector3(-78.0, 0.06, 20.0)
	var sand_mat := StandardMaterial3D.new()
	sand_mat.albedo_texture = _tex_sand()
	sand_mat.uv1_scale = Vector3(16.0, 90.0, 1.0)
	sand_mat.roughness = 0.92
	beach.set_surface_override_material(0, sand_mat)
	coast.add_child(beach)

	# Boardwalk promenade
	var bw := MeshInstance3D.new()
	var bwm := BoxMesh.new()
	bwm.size = Vector3(6.0, 0.36, 460.0)
	bw.mesh = bwm
	bw.position = Vector3(-53.0, 0.18, 20.0)
	bw.set_surface_override_material(0, _mat(Color(0.58, 0.44, 0.32), 0.85))
	coast.add_child(bw)

	# Beach umbrellas along the sand
	var umb_cols: Array = [Color(0.95, 0.25, 0.45), Color(0.15, 0.78, 0.92), Color(1.0, 0.72, 0.15), Color(0.25, 0.86, 0.52)]
	var pole_m := CylinderMesh.new()
	pole_m.top_radius = 0.05
	pole_m.bottom_radius = 0.05
	pole_m.height = 2.4
	var top_m := CylinderMesh.new()
	top_m.top_radius = 0.15
	top_m.bottom_radius = 1.65
	top_m.height = 0.55
	for i in range(12):
		var uz: float = -120.0 + float(i) * 22.0
		var umb := Node3D.new()
		umb.position = Vector3(-72.0 - float(i % 2) * 8.0, 0.06, uz)
		coast.add_child(umb)
		var p := MeshInstance3D.new()
		p.mesh = pole_m
		p.position = Vector3(0, 1.2, 0)
		p.set_surface_override_material(0, _mat(Color(0.85, 0.85, 0.85), 0.4, 0.3))
		umb.add_child(p)
		var t := MeshInstance3D.new()
		t.mesh = top_m
		t.position = Vector3(0, 2.35, 0)
		t.set_surface_override_material(0, _mat(umb_cols[i % umb_cols.size()] as Color, 0.65))
		umb.add_child(t)

	# Marina wooden pier + 3 bobbing yachts
	var pier := MeshInstance3D.new()
	var pm := BoxMesh.new()
	pm.size = Vector3(44.0, 0.5, 6.5)
	pier.mesh = pm
	pier.position = Vector3(-118.0, 0.7, -34.0)
	pier.set_surface_override_material(0, _mat(Color(0.46, 0.34, 0.24), 0.88))
	coast.add_child(pier)

	for yi in range(3):
		var y_root := Node3D.new()
		y_root.position = Vector3(-124.0 - float(yi) * 14.0, 0.15, -24.0 + float(yi % 2) * 16.0)
		coast.add_child(y_root)
		var hull := MeshInstance3D.new()
		var hm := BoxMesh.new()
		hm.size = Vector3(3.6, 1.4, 11.5)
		hull.mesh = hm
		hull.position = Vector3(0, 0.7, 0)
		hull.set_surface_override_material(0, _mat(Color(0.95, 0.96, 0.98), 0.25, 0.2))
		y_root.add_child(hull)
		var stripe := MeshInstance3D.new()
		var stm := BoxMesh.new()
		stm.size = Vector3(3.72, 0.32, 11.55)
		stripe.mesh = stm
		stripe.position = Vector3(0, 0.65, 0)
		stripe.set_surface_override_material(0, _mat(Color(0.08, 0.24, 0.52), 0.3))
		y_root.add_child(stripe)
		var deck := MeshInstance3D.new()
		var dm := BoxMesh.new()
		dm.size = Vector3(2.8, 1.25, 5.2)
		deck.mesh = dm
		deck.position = Vector3(0, 1.95, -0.8)
		deck.set_surface_override_material(0, _mat(Color(0.10, 0.16, 0.24), 0.15, 0.75))
		y_root.add_child(deck)
		_yachts.append(y_root)


func _build_skyline_architecture(w: Node3D) -> void:
	var holder := Node3D.new()
	holder.name = "IronBaySkyline"
	w.add_child(holder)

	# Palette: [wall_color, neon_accent, awning_color]
	var pals: Array = [
		[Color(0.24, 0.29, 0.38), Color(0.15, 0.88, 1.0), Color(0.12, 0.56, 0.78)],
		[Color(0.36, 0.28, 0.34), Color(1.0, 0.32, 0.72), Color(0.86, 0.22, 0.54)],
		[Color(0.42, 0.36, 0.30), Color(1.0, 0.74, 0.24), Color(0.84, 0.44, 0.16)],
		[Color(0.22, 0.32, 0.34), Color(0.20, 1.0, 0.68), Color(0.14, 0.64, 0.48)],
		[Color(0.34, 0.34, 0.38), Color(0.55, 0.72, 1.0), Color(0.28, 0.36, 0.62)],
	]

	# [x, z, width, height, depth, pal_idx, sign_text]
	# Placed directly along Ocean Blvd (-Z in front of spawn!) and across downtown blocks
	var specs: Array = [
		[24.0, -24.0, 20.0, 26.0, 22.0, 1, "PALMS HOTEL"],
		[-24.0, -26.0, 18.0, 18.0, 20.0, 0, "OCEAN DRIVE CLUB"],
		[25.0, -52.0, 22.0, 44.0, 24.0, 0, "IRON BAY TOWER"],
		[-25.0, -54.0, 18.0, 22.0, 20.0, 3, "MARINA LOUNGE"],
		[24.0, -96.0, 22.0, 38.0, 24.0, 2, "VICE PLAZA"],
		[-24.0, -96.0, 18.0, 20.0, 20.0, 1, "SUNSET SUITES"],
		[25.0, -122.0, 22.0, 52.0, 22.0, 4, "CROWN TOWER"],
		[-25.0, -122.0, 18.0, 28.0, 20.0, 0, "HARBOR HOTEL"],
		[24.0, -166.0, 24.0, 62.0, 24.0, 0, "BAYVIEW FINANCIAL"],
		[-24.0, -166.0, 20.0, 34.0, 22.0, 2, "PIER EXCHANGE"],
		[24.0, 26.0, 22.0, 32.0, 22.0, 3, "BISCAYNE LOFTS"],
		[-24.0, 26.0, 18.0, 16.0, 20.0, 2, "BOARDWALK CAFE"],
		[24.0, 54.0, 22.0, 42.0, 22.0, 1, "CORAL PALACE"],
		[-24.0, 92.0, 20.0, 16.0, 20.0, 1, "NEON DOCK"],
		[72.0, -48.0, 24.0, 36.0, 22.0, 0, "THE VAULT"],
		[-64.0, 42.0, 16.0, 12.0, 16.0, 3, "BAYSIDE TIKI"],
		[72.0, 76.0, 24.0, 28.0, 22.0, 2, "IRON ROOM"],
		[72.0, -96.0, 26.0, 58.0, 24.0, 4, "MIDTOWN ONE"],
		[72.0, -142.0, 24.0, 48.0, 24.0, 1, "SKYLINE GRAND"],
		[72.0, 26.0, 24.0, 40.0, 22.0, 0, "EMERALD BAY"],
		[120.0, -48.0, 26.0, 68.0, 26.0, 0, "IRON BAY CENTER"],
		[120.0, -110.0, 26.0, 56.0, 26.0, 2, "APEX TOWER"],
		[120.0, 26.0, 24.0, 46.0, 24.0, 3, "HARBOR HEIGHTS"],
		[-24.0, 54.0, 18.0, 20.0, 20.0, 4, "WAVE RESIDENCES"],
	]

	var glass_store_mat := _mat(Color(0.95, 0.82, 0.56), 0.2, 0.3, 0.9)
	var trim_mat := _mat(Color(0.84, 0.82, 0.78), 0.75)
	var hvac_mat := _mat(Color(0.32, 0.34, 0.36), 0.8)

	for i in range(specs.size()):
		var sp: Array = specs[i]
		var px: float = float(sp[0])
		var pz: float = float(sp[1])
		var sx: float = float(sp[2])
		var sy: float = float(sp[3])
		var sz: float = float(sp[4])
		var pal: Array = pals[int(sp[5]) % pals.size()]
		var wall_c: Color = pal[0] as Color
		var neon_c: Color = pal[1] as Color
		var awn_c: Color = pal[2] as Color
		var sign_text: String = str(sp[6])

		var body := StaticBody3D.new()
		body.position = Vector3(px, 0.0, pz)
		holder.add_child(body)

		var col := CollisionShape3D.new()
		var cshape := BoxShape3D.new()
		cshape.size = Vector3(sx, sy, sz)
		col.shape = cshape
		col.position = Vector3(0.0, sy * 0.5, 0.0)
		body.add_child(col)

		# Ground-floor commercial podium (stone base + lit storefront + awning)
		var podium := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(sx + 0.6, 4.4, sz + 0.6)
		podium.mesh = pm
		podium.position = Vector3(0.0, 2.2, 0.0)
		podium.set_surface_override_material(0, _mat(wall_c.darkened(0.28), 0.8))
		body.add_child(podium)

		var shop_win := MeshInstance3D.new()
		var swm := BoxMesh.new()
		swm.size = Vector3(sx + 0.75, 2.6, sz * 0.72)
		shop_win.mesh = swm
		shop_win.position = Vector3(0.0, 1.8, 0.0)
		shop_win.set_surface_override_material(0, glass_store_mat)
		body.add_child(shop_win)

		var awning := MeshInstance3D.new()
		var awm := BoxMesh.new()
		awm.size = Vector3(sx + 2.0, 0.45, sz * 0.78)
		awning.mesh = awm
		awning.position = Vector3(0.0, 3.6, 0.0)
		awning.set_surface_override_material(0, _mat(awn_c, 0.55))
		body.add_child(awning)

		# Main architectural tower shaft with procedural glass/window facade + emission
		var shaft_h: float = maxf(6.0, sy - 4.4)
		var shaft := MeshInstance3D.new()
		var shm := BoxMesh.new()
		shm.size = Vector3(sx, shaft_h, sz)
		shaft.mesh = shm
		shaft.position = Vector3(0.0, 4.4 + shaft_h * 0.5, 0.0)
		var tex_pair: Array = _tex_facade(200 + i * 31, wall_c, neon_c)
		var fmat := StandardMaterial3D.new()
		fmat.albedo_texture = tex_pair[0] as ImageTexture
		fmat.emission_enabled = true
		fmat.emission_texture = tex_pair[1] as ImageTexture
		fmat.emission_energy_multiplier = 1.15
		fmat.uv1_scale = Vector3(maxf(1.0, sx / 12.0), maxf(1.0, shaft_h / 18.0), 1.0)
		fmat.roughness = 0.32
		fmat.metallic = 0.22
		shaft.set_surface_override_material(0, fmat)
		body.add_child(shaft)

		# Horizontal architectural balcony / cornice bands
		var band_y: float = 10.0
		while band_y < sy - 2.0:
			var band := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(sx + 0.7, 0.42, sz + 0.7)
			band.mesh = bm
			band.position = Vector3(0.0, band_y, 0.0)
			band.set_surface_override_material(0, trim_mat)
			body.add_child(band)
			band_y += 8.0

		# Stepped penthouse crown + glowing Art-Deco neon trim
		var crown := MeshInstance3D.new()
		var crm := BoxMesh.new()
		crm.size = Vector3(sx * 0.72, 3.2, sz * 0.72)
		crown.mesh = crm
		crown.position = Vector3(0.0, sy + 1.6, 0.0)
		crown.set_surface_override_material(0, _mat(wall_c.lightened(0.08), 0.5))
		body.add_child(crown)

		var neon_band := MeshInstance3D.new()
		var nbm := BoxMesh.new()
		nbm.size = Vector3(sx + 0.5, 0.55, sz + 0.5)
		neon_band.mesh = nbm
		neon_band.position = Vector3(0.0, sy - 0.3, 0.0)
		neon_band.set_surface_override_material(0, _mat(neon_c, 0.2, 0.0, 2.8))
		body.add_child(neon_band)

		# Rooftop HVAC + spire on tall towers
		var hvac := MeshInstance3D.new()
		var hvm := BoxMesh.new()
		hvm.size = Vector3(3.4, 1.8, 3.4)
		hvac.mesh = hvm
		hvac.position = Vector3(2.2, sy + 4.1, -1.6)
		hvac.set_surface_override_material(0, hvac_mat)
		body.add_child(hvac)

		if sy >= 36.0:
			var spire := MeshInstance3D.new()
			var spm := CylinderMesh.new()
			spm.top_radius = 0.08
			spm.bottom_radius = 0.28
			spm.height = 11.0
			spire.mesh = spm
			spire.position = Vector3(0.0, sy + 8.5, 0.0)
			spire.set_surface_override_material(0, trim_mat)
			body.add_child(spire)

			var beacon := MeshInstance3D.new()
			var bcm := SphereMesh.new()
			bcm.radius = 0.35
			beacon.mesh = bcm
			beacon.position = Vector3(0.0, sy + 14.2, 0.0)
			beacon.set_surface_override_material(0, _mat(Color(1.0, 0.12, 0.12), 0.2, 0.0, 4.0))
			body.add_child(beacon)

		# Crisp glowing rooftop sign facing the street
		var sign_lbl := Label3D.new()
		sign_lbl.text = sign_text
		sign_lbl.font_size = 84
		sign_lbl.pixel_size = 0.028
		sign_lbl.modulate = neon_c
		sign_lbl.outline_modulate = Color(0.03, 0.03, 0.06, 1.0)
		sign_lbl.outline_size = 10
		sign_lbl.position = Vector3(0.0, sy + 4.8, 0.0)
		sign_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		body.add_child(sign_lbl)


func _build_palms_lamps_and_signals(w: Node3D) -> void:
	var props := Node3D.new()
	props.name = "CityStreetProps"
	w.add_child(props)

	var trunk_m := _mat(Color(0.46, 0.34, 0.24), 0.92)
	var leaf_m := _mat(Color(0.14, 0.48, 0.22), 0.65)
	var pole_m := _mat(Color(0.18, 0.20, 0.24), 0.4, 0.6)
	var bulb_m := _mat(Color(1.0, 0.86, 0.56), 0.15, 0.0, 3.2)
	var hyd_m := _mat(Color(0.86, 0.16, 0.14), 0.4, 0.2)

	var seg_mesh := CylinderMesh.new()
	seg_mesh.top_radius = 0.16
	seg_mesh.bottom_radius = 0.24
	seg_mesh.height = 2.6
	var frond_mesh := BoxMesh.new()
	frond_mesh.size = Vector3(4.2, 0.12, 0.72)
	var lamp_pole := CylinderMesh.new()
	lamp_pole.top_radius = 0.08
	lamp_pole.bottom_radius = 0.12
	lamp_pole.height = 6.8
	var lamp_arm := BoxMesh.new()
	lamp_arm.size = Vector3(1.8, 0.12, 0.12)
	var lamp_head := SphereMesh.new()
	lamp_head.radius = 0.28

	# Curved-trunk palms and Art-Deco lamps lining Ocean Blvd & boardwalk
	for i in range(22):
		var z: float = -175.0 + float(i) * 16.0
		for sx in [-9.6, 9.6, -50.0]:
			var palm := Node3D.new()
			palm.position = Vector3(sx, 0.22, z)
			props.add_child(palm)
			var lean: float = 0.12 if sx < 0.0 else -0.12
			for seg in range(3):
				var t := MeshInstance3D.new()
				t.mesh = seg_mesh
				t.position = Vector3(lean * float(seg) * 1.4, 1.3 + float(seg) * 2.4, 0.0)
				t.rotation = Vector3(0.0, 0.0, -lean * 0.55)
				t.set_surface_override_material(0, trunk_m)
				palm.add_child(t)
			var crown_pos := Vector3(lean * 3.1, 7.6, 0.0)
			for a in range(7):
				var fr := MeshInstance3D.new()
				fr.mesh = frond_mesh
				fr.position = crown_pos
				fr.rotation = Vector3(0.28, float(a) * (TAU / 7.0), 0.22)
				fr.set_surface_override_material(0, leaf_m)
				palm.add_child(fr)

		if i % 2 == 0:
			for lx in [-7.8, 7.8]:
				var lp := Node3D.new()
				lp.position = Vector3(lx, 0.22, z + 8.0)
				props.add_child(lp)
				var pl := MeshInstance3D.new()
				pl.mesh = lamp_pole
				pl.position = Vector3(0, 3.4, 0)
				pl.set_surface_override_material(0, pole_m)
				lp.add_child(pl)
				var arm_dir: float = 1.0 if lx < 0.0 else -1.0
				var arm := MeshInstance3D.new()
				arm.mesh = lamp_arm
				arm.position = Vector3(arm_dir * 0.85, 6.7, 0)
				arm.set_surface_override_material(0, pole_m)
				lp.add_child(arm)
				var bl := MeshInstance3D.new()
				bl.mesh = lamp_head
				bl.position = Vector3(arm_dir * 1.65, 6.55, 0)
				bl.set_surface_override_material(0, bulb_m)
				lp.add_child(bl)

				if absf(z) < 60.0 and lx < 0.0:
					var omni := OmniLight3D.new()
					omni.position = Vector3(arm_dir * 1.65, 6.0, 0.0)
					omni.light_color = Color(1.0, 0.82, 0.52)
					omni.light_energy = 2.4
					omni.omni_range = 16.0
					lp.add_child(omni)

	# Fire hydrants near spawn
	var hm := CylinderMesh.new()
	hm.top_radius = 0.16
	hm.bottom_radius = 0.20
	hm.height = 0.78
	for hz in [-18.0, -52.0, 18.0]:
		var hy := MeshInstance3D.new()
		hy.mesh = hm
		hy.position = Vector3(7.6, 0.6, hz)
		hy.set_surface_override_material(0, hyd_m)
		props.add_child(hy)

	# Cycling traffic lights at intersections
	var box_m := BoxMesh.new()
	box_m.size = Vector3(0.45, 1.35, 0.45)
	var lens_m := SphereMesh.new()
	lens_m.radius = 0.15
	for tz in [-70.0, 0.0, 70.0]:
		var tl := Node3D.new()
		tl.position = Vector3(7.8, 0.22, tz - 7.5)
		props.add_child(tl)
		var post := MeshInstance3D.new()
		post.mesh = lamp_pole
		post.position = Vector3(0, 3.4, 0)
		post.set_surface_override_material(0, pole_m)
		tl.add_child(post)
		var bar := MeshInstance3D.new()
		var barm := BoxMesh.new()
		barm.size = Vector3(5.6, 0.16, 0.16)
		bar.mesh = barm
		bar.position = Vector3(-2.6, 6.6, 0)
		bar.set_surface_override_material(0, pole_m)
		tl.add_child(bar)
		var housing := MeshInstance3D.new()
		housing.mesh = box_m
		housing.position = Vector3(-4.2, 6.1, 0)
		housing.set_surface_override_material(0, _mat(Color(0.12, 0.12, 0.14), 0.5))
		tl.add_child(housing)
		var r_l := MeshInstance3D.new()
		r_l.mesh = lens_m
		r_l.position = Vector3(-4.2, 6.48, 0.22)
		tl.add_child(r_l)
		var y_l := MeshInstance3D.new()
		y_l.mesh = lens_m
		y_l.position = Vector3(-4.2, 6.10, 0.22)
		tl.add_child(y_l)
		var g_l := MeshInstance3D.new()
		g_l.mesh = lens_m
		g_l.position = Vector3(-4.2, 5.72, 0.22)
		tl.add_child(g_l)
		_traffic_lights.append([r_l, y_l, g_l])


func _build_stunt_ramps(w: Node3D) -> void:
	var h := Node3D.new()
	h.name = "StuntRamps"
	w.add_child(h)
	var rm := _mat(Color(1.0, 0.52, 0.10), 0.4, 0.15, 0.9)
	for pos in [Vector3(0.0, 0.4, -44.0), Vector3(0.0, 0.4, 38.0), Vector3(-42.0, 0.4, -95.0)]:
		_ramps.append(pos)
		var b := StaticBody3D.new()
		b.position = pos
		b.rotation_degrees = Vector3(16.0, 0.0, 0.0)
		h.add_child(b)
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = Vector3(5.6, 0.55, 9.5)
		cs.shape = sh
		b.add_child(cs)
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = sh.size
		mi.mesh = bm
		mi.set_surface_override_material(0, rm)
		b.add_child(mi)


func _build_human_figure(parent: Node3D, jacket_c: Color, pants_c: Color, skin_c: Color, hair_c: Color) -> Dictionary:
	var root := Node3D.new()
	root.name = "HumanRig"
	parent.add_child(root)

	var leg_m := BoxMesh.new()
	leg_m.size = Vector3(0.18, 0.72, 0.19)
	var shoe_m := BoxMesh.new()
	shoe_m.size = Vector3(0.19, 0.12, 0.28)
	var torso_m := BoxMesh.new()
	torso_m.size = Vector3(0.46, 0.58, 0.24)
	var shirt_m := BoxMesh.new()
	shirt_m.size = Vector3(0.20, 0.52, 0.25)
	var arm_m := BoxMesh.new()
	arm_m.size = Vector3(0.14, 0.54, 0.15)
	var head_m := SphereMesh.new()
	head_m.radius = 0.15
	var hair_m := BoxMesh.new()
	hair_m.size = Vector3(0.30, 0.14, 0.30)
	var glass_m := BoxMesh.new()
	glass_m.size = Vector3(0.24, 0.07, 0.08)

	var m_pants := _mat(pants_c, 0.8)
	var m_shoe := _mat(Color(0.92, 0.92, 0.94), 0.55)
	var m_jack := _mat(jacket_c, 0.65)
	var m_shirt := _mat(Color(0.96, 0.96, 0.98), 0.75)
	var m_skin := _mat(skin_c, 0.65)
	var m_hair := _mat(hair_c, 0.75)
	var m_shades := _mat(Color(0.05, 0.06, 0.08), 0.15, 0.8)

	var leg_l := Node3D.new()
	leg_l.position = Vector3(-0.12, -0.14, 0.0)
	root.add_child(leg_l)
	var ll := MeshInstance3D.new()
	ll.mesh = leg_m
	ll.position = Vector3(0, -0.36, 0)
	ll.set_surface_override_material(0, m_pants)
	leg_l.add_child(ll)
	var sl := MeshInstance3D.new()
	sl.mesh = shoe_m
	sl.position = Vector3(0, -0.74, 0.04)
	sl.set_surface_override_material(0, m_shoe)
	leg_l.add_child(sl)

	var leg_r := Node3D.new()
	leg_r.position = Vector3(0.12, -0.14, 0.0)
	root.add_child(leg_r)
	var lr := MeshInstance3D.new()
	lr.mesh = leg_m
	lr.position = Vector3(0, -0.36, 0)
	lr.set_surface_override_material(0, m_pants)
	leg_r.add_child(lr)
	var sr := MeshInstance3D.new()
	sr.mesh = shoe_m
	sr.position = Vector3(0, -0.74, 0.04)
	sr.set_surface_override_material(0, m_shoe)
	leg_r.add_child(sr)

	var torso := MeshInstance3D.new()
	torso.mesh = torso_m
	torso.position = Vector3(0, 0.18, 0)
	torso.set_surface_override_material(0, m_jack)
	root.add_child(torso)

	var shirt := MeshInstance3D.new()
	shirt.mesh = shirt_m
	shirt.position = Vector3(0, 0.18, 0.01)
	shirt.set_surface_override_material(0, m_shirt)
	root.add_child(shirt)

	var arm_l := Node3D.new()
	arm_l.position = Vector3(-0.30, 0.42, 0.0)
	root.add_child(arm_l)
	var al := MeshInstance3D.new()
	al.mesh = arm_m
	al.position = Vector3(0, -0.25, 0)
	al.set_surface_override_material(0, m_jack)
	arm_l.add_child(al)

	var arm_r := Node3D.new()
	arm_r.position = Vector3(0.30, 0.42, 0.0)
	root.add_child(arm_r)
	var ar := MeshInstance3D.new()
	ar.mesh = arm_m
	ar.position = Vector3(0, -0.25, 0)
	ar.set_surface_override_material(0, m_jack)
	arm_r.add_child(ar)

	var head := MeshInstance3D.new()
	head.mesh = head_m
	head.position = Vector3(0, 0.64, 0)
	head.set_surface_override_material(0, m_skin)
	root.add_child(head)

	var hair := MeshInstance3D.new()
	hair.mesh = hair_m
	hair.position = Vector3(0, 0.74, -0.02)
	hair.set_surface_override_material(0, m_hair)
	root.add_child(hair)

	var shades := MeshInstance3D.new()
	shades.mesh = glass_m
	shades.position = Vector3(0, 0.65, 0.13)
	shades.set_surface_override_material(0, m_shades)
	root.add_child(shades)

	return {"root": root, "leg_l": leg_l, "leg_r": leg_r, "arm_l": arm_l, "arm_r": arm_r}


func _upgrade_player_character(w: Node3D) -> void:
	var player: Node3D = w.get_node_or_null("Player") as Node3D
	if player == null:
		return
	_last_player_pos = player.global_position
	var vis: MeshInstance3D = player.get_node_or_null("Visual") as MeshInstance3D
	if vis == null:
		return
	vis.mesh = null
	_player_rig = _build_human_figure(
		vis,
		Color(0.10, 0.72, 0.76),
		Color(0.14, 0.18, 0.28),
		Color(0.86, 0.68, 0.54),
		Color(0.16, 0.12, 0.09)
	)


func _build_sculpted_car(v: Node3D, paint: Color, neon: Color, pickup: bool, is_taxi: bool = false, add_headlight_spots: bool = false) -> void:
	var body_m := _mat(paint, 0.18, 0.78)
	var dark_m := _mat(Color(0.08, 0.09, 0.11), 0.45, 0.4)
	var glass_m := _mat(Color(0.06, 0.10, 0.16), 0.08, 0.90)
	var chrome_m := _mat(Color(0.84, 0.86, 0.90), 0.15, 0.95)
	var head_m := _mat(Color(1.0, 0.97, 0.88), 0.1, 0.0, 3.6)
	var tail_m := _mat(Color(1.0, 0.08, 0.10), 0.1, 0.0, 3.2)
	var neon_m := _mat(neon, 0.2, 0.0, 2.2)

	var rig := Node3D.new()
	rig.name = "SculptedCarMesh"
	v.add_child(rig)

	# Lower body tub
	var base := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(2.04, 0.56, 4.75 if pickup else 4.45)
	base.mesh = bm
	base.position = Vector3(0.0, 0.62, 0.0)
	base.set_surface_override_material(0, body_m)
	rig.add_child(base)

	# Sloped front hood
	var hood := MeshInstance3D.new()
	var hm := BoxMesh.new()
	hm.size = Vector3(1.88, 0.28, 1.45)
	hood.mesh = hm
	hood.position = Vector3(0.0, 0.92, 1.32 if not pickup else 1.52)
	hood.rotation_degrees = Vector3(7.0, 0.0, 0.0)
	hood.set_surface_override_material(0, body_m)
	rig.add_child(hood)

	# Upper cabin / greenhouse
	var cab := MeshInstance3D.new()
	var cm := BoxMesh.new()
	cm.size = Vector3(1.78, 0.68, 1.72) if pickup else Vector3(1.68, 0.54, 1.98)
	cab.mesh = cm
	cab.position = Vector3(0.0, 1.24 if not pickup else 1.32, -0.18 if not pickup else 0.35)
	cab.set_surface_override_material(0, glass_m)
	rig.add_child(cab)

	# Painted roof cap
	var roof := MeshInstance3D.new()
	var rm := BoxMesh.new()
	rm.size = Vector3(1.64, 0.10, 1.42)
	roof.mesh = rm
	roof.position = Vector3(0.0, 1.54 if not pickup else 1.68, -0.22 if not pickup else 0.35)
	roof.set_surface_override_material(0, body_m)
	rig.add_child(roof)

	# Front dark grille + bumper
	var fz: float = 2.40 if pickup else 2.25
	var bz: float = -fz
	var grille := MeshInstance3D.new()
	var gm := BoxMesh.new()
	gm.size = Vector3(1.32, 0.30, 0.12)
	grille.mesh = gm
	grille.position = Vector3(0.0, 0.60, fz)
	grille.set_surface_override_material(0, dark_m)
	rig.add_child(grille)

	# Side mirrors
	var mir_m := BoxMesh.new()
	mir_m.size = Vector3(0.22, 0.12, 0.14)
	for sx in [-1.02, 1.02]:
		var mir := MeshInstance3D.new()
		mir.mesh = mir_m
		mir.position = Vector3(sx, 1.05, 0.45)
		mir.set_surface_override_material(0, body_m)
		rig.add_child(mir)

	# Rear GT wing on sports cars or rollbar on pickup
	if not pickup and not is_taxi:
		var wing := MeshInstance3D.new()
		var wm := BoxMesh.new()
		wm.size = Vector3(1.94, 0.08, 0.36)
		wing.mesh = wm
		wing.position = Vector3(0.0, 1.24, bz + 0.24)
		wing.set_surface_override_material(0, dark_m)
		rig.add_child(wing)
		for sx in [-0.62, 0.62]:
			var strut := MeshInstance3D.new()
			var stm := BoxMesh.new()
			stm.size = Vector3(0.08, 0.34, 0.18)
			strut.mesh = stm
			strut.position = Vector3(sx, 1.06, bz + 0.24)
			strut.set_surface_override_material(0, dark_m)
			rig.add_child(strut)
	elif is_taxi:
		var tsign := MeshInstance3D.new()
		var tsm := BoxMesh.new()
		tsm.size = Vector3(0.75, 0.24, 0.28)
		tsign.mesh = tsm
		tsign.position = Vector3(0.0, 1.72, -0.15)
		tsign.set_surface_override_material(0, _mat(Color(1.0, 0.88, 0.18), 0.2, 0.0, 2.4))
		rig.add_child(tsign)

	# Dual chrome exhausts
	var ex_m := CylinderMesh.new()
	ex_m.top_radius = 0.07
	ex_m.bottom_radius = 0.07
	ex_m.height = 0.25
	for sx in [-0.54, 0.54]:
		var ex := MeshInstance3D.new()
		ex.mesh = ex_m
		ex.position = Vector3(sx, 0.38, bz - 0.04)
		ex.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		ex.set_surface_override_material(0, chrome_m)
		rig.add_child(ex)

	# Headlights & full-width taillight bar
	var hl_m := BoxMesh.new()
	hl_m.size = Vector3(0.46, 0.18, 0.10)
	for sx in [-0.72, 0.72]:
		var hl := MeshInstance3D.new()
		hl.mesh = hl_m
		hl.position = Vector3(sx, 0.74, fz)
		hl.set_surface_override_material(0, head_m)
		rig.add_child(hl)

	var tbar := MeshInstance3D.new()
	var tbm := BoxMesh.new()
	tbm.size = Vector3(1.82, 0.16, 0.10)
	tbar.mesh = tbm
	tbar.position = Vector3(0.0, 0.78, bz)
	tbar.set_surface_override_material(0, tail_m)
	rig.add_child(tbar)

	if neon.a > 0.01:
		var ug := MeshInstance3D.new()
		var ugm := BoxMesh.new()
		ugm.size = Vector3(1.72, 0.05, 3.4)
		ug.mesh = ugm
		ug.position = Vector3(0.0, 0.22, 0.0)
		ug.set_surface_override_material(0, neon_m)
		rig.add_child(ug)

	if add_headlight_spots:
		var spot := SpotLight3D.new()
		spot.position = Vector3(0.0, 0.9, fz + 0.1)
		spot.rotation_degrees = Vector3(-8.0, 180.0, 0.0)
		spot.light_color = Color(1.0, 0.95, 0.84)
		spot.light_energy = 4.5
		spot.spot_range = 36.0
		spot.spot_angle = 38.0
		rig.add_child(spot)

	# Attach 4 tires + silver alloy rims to existing VehicleWheel3D nodes OR to rig for ambient traffic
	var tire_mesh := CylinderMesh.new()
	tire_mesh.top_radius = 0.39
	tire_mesh.bottom_radius = 0.39
	tire_mesh.height = 0.28
	var rim_mesh := CylinderMesh.new()
	rim_mesh.top_radius = 0.24
	rim_mesh.bottom_radius = 0.24
	rim_mesh.height = 0.30
	var wheel_offsets: Array = [
		["WheelFL", Vector3(-0.98, 0.39, 1.45)],
		["WheelFR", Vector3(0.98, 0.39, 1.45)],
		["WheelRL", Vector3(-0.98, 0.39, -1.45)],
		["WheelRR", Vector3(0.98, 0.39, -1.45)],
	]
	for wo in wheel_offsets:
		var wn: String = str(wo[0])
		var wp: Vector3 = wo[1] as Vector3
		var existing_wh: Node3D = v.get_node_or_null(wn) as Node3D
		var host: Node3D = existing_wh if existing_wh != null else rig
		var tire := MeshInstance3D.new()
		tire.mesh = tire_mesh
		tire.rotation_degrees = Vector3(0.0, 0.0, 90.0)
		tire.set_surface_override_material(0, dark_m)
		var rim := MeshInstance3D.new()
		rim.mesh = rim_mesh
		rim.rotation_degrees = Vector3(0.0, 0.0, 90.0)
		rim.set_surface_override_material(0, chrome_m)
		if existing_wh == null:
			tire.position = wp
			rim.position = wp
		host.add_child(tire)
		host.add_child(rim)


func _upgrade_hero_vehicles(w: Node3D) -> void:
	var vr: Node3D = w.get_node_or_null("VehiclesRoot") as Node3D
	if vr == null:
		return
	var sedan: Node3D = vr.get_node_or_null("SedanSport01") as Node3D
	if sedan != null:
		# Place right in front of the player on Ocean Blvd!
		sedan.global_position = Vector3(4.2, 0.45, -10.0)
		sedan.rotation_degrees = Vector3(0.0, 180.0, 0.0)
		var ch: MeshInstance3D = sedan.get_node_or_null("ChassisMesh") as MeshInstance3D
		if ch != null:
			ch.visible = false
		_build_sculpted_car(sedan, Color(0.92, 0.10, 0.22), Color(0.12, 0.92, 1.0), false, false, true)

	var pk: Node3D = vr.get_node_or_null("PickupUtility01") as Node3D
	if pk != null:
		pk.global_position = Vector3(-4.2, 0.45, -15.5)
		pk.rotation_degrees = Vector3(0.0, 180.0, 0.0)
		var ch2: MeshInstance3D = pk.get_node_or_null("ChassisMesh") as MeshInstance3D
		if ch2 != null:
			ch2.visible = false
		_build_sculpted_car(pk, Color(0.10, 0.46, 0.94), Color(1.0, 0.64, 0.12), true, false, true)


func _upgrade_ambient_pools(w: Node3D) -> void:
	var pools: Node3D = w.get_node_or_null("AmbientPools") as Node3D
	if pools == null:
		return

	var car_paints: Array = [
		Color(0.96, 0.78, 0.12),
		Color(0.92, 0.94, 0.96),
		Color(0.14, 0.68, 0.62),
		Color(0.86, 0.24, 0.48),
		Color(0.16, 0.24, 0.44),
		Color(0.94, 0.42, 0.14),
		Color(0.28, 0.30, 0.34),
		Color(0.42, 0.18, 0.68),
	]
	var ped_jackets: Array = [
		Color(0.92, 0.36, 0.56),
		Color(0.16, 0.68, 0.84),
		Color(0.96, 0.76, 0.24),
		Color(0.22, 0.74, 0.48),
		Color(0.86, 0.86, 0.90),
	]
	var ped_skins: Array = [
		Color(0.88, 0.70, 0.56),
		Color(0.72, 0.50, 0.36),
		Color(0.52, 0.34, 0.22),
		Color(0.92, 0.76, 0.64),
	]

	var ci: int = 0
	var pi: int = 0
	for child in pools.get_children():
		if not (child is MeshInstance3D):
			continue
		var mi: MeshInstance3D = child as MeshInstance3D
		if mi.name.begins_with("TrafficPool_"):
			mi.mesh = null
			var is_taxi: bool = (ci % 4 == 0)
			var paint: Color = car_paints[ci % car_paints.size()] as Color
			_build_sculpted_car(mi, paint, Color(0, 0, 0, 0), (ci % 3 == 2), is_taxi, false)
			mi.position.y = 0.04
			if ci % 2 == 1:
				mi.rotation_degrees = Vector3(0.0, 180.0, 0.0)
			ci += 1
		elif mi.name.begins_with("PedPool_"):
			mi.mesh = null
			var side_x: float = -8.6 if (pi % 2 == 0) else 8.6
			mi.position = Vector3(side_x, 0.98, -70.0 + float(pi) * 14.0)
			var rig: Dictionary = _build_human_figure(
				mi,
				ped_jackets[pi % ped_jackets.size()] as Color,
				Color(0.16, 0.20, 0.28),
				ped_skins[pi % ped_skins.size()] as Color,
				Color(0.12, 0.10, 0.08)
			)
			_ped_rigs.append(rig)
			pi += 1


func _spawn_police_cruiser(w: Node3D) -> void:
	_cop = Node3D.new()
	_cop.name = "IronBayCruiser"
	_cop.position = Vector3(-4.2, 0.05, -48.0)
	w.add_child(_cop)
	_build_sculpted_car(_cop, Color(0.10, 0.12, 0.16), Color(0, 0, 0, 0), false, false, false)

	var door_white := MeshInstance3D.new()
	var dm := BoxMesh.new()
	dm.size = Vector3(2.08, 0.52, 1.85)
	door_white.mesh = dm
	door_white.position = Vector3(0.0, 0.64, 0.0)
	door_white.set_surface_override_material(0, _mat(Color(0.95, 0.96, 0.98), 0.3))
	_cop.add_child(door_white)

	var lm := BoxMesh.new()
	lm.size = Vector3(0.62, 0.18, 0.26)
	_cop_l = MeshInstance3D.new()
	_cop_l.mesh = lm
	_cop_l.position = Vector3(-0.34, 1.66, -0.15)
	_cop.add_child(_cop_l)
	_cop_r = MeshInstance3D.new()
	_cop_r.mesh = lm
	_cop_r.position = Vector3(0.34, 1.66, -0.15)
	_cop.add_child(_cop_r)


func _animate_yachts() -> void:
	for i in range(_yachts.size()):
		var y: Node3D = _yachts[i] as Node3D
		if is_instance_valid(y):
			y.position.y = 0.12 + sin(_t * 1.4 + float(i) * 1.7) * 0.14
			y.rotation.z = sin(_t * 1.1 + float(i)) * 0.035


func _animate_traffic_signals() -> void:
	var phase: int = int(_t / 4.5) % 3
	var r_on := _mat(Color(1.0, 0.12, 0.10), 0.2, 0.0, 3.8)
	var y_on := _mat(Color(1.0, 0.80, 0.10), 0.2, 0.0, 3.8)
	var g_on := _mat(Color(0.12, 1.0, 0.35), 0.2, 0.0, 3.8)
	var off_m := _mat(Color(0.14, 0.14, 0.16), 0.6)
	for tl in _traffic_lights:
		var arr: Array = tl
		(arr[0] as MeshInstance3D).set_surface_override_material(0, r_on if phase == 0 else off_m)
		(arr[1] as MeshInstance3D).set_surface_override_material(0, y_on if phase == 1 else off_m)
		(arr[2] as MeshInstance3D).set_surface_override_material(0, g_on if phase == 2 else off_m)


func _animate_player_rig(delta: float) -> void:
	if _player_rig.is_empty():
		return
	var p: Node3D = get_tree().get_first_node_in_group("player") as Node3D
	if p == null:
		return
	var spd: float = p.global_position.distance_to(_last_player_pos) / maxf(delta, 0.001)
	_last_player_pos = p.global_position
	var swing: float = 0.0
	if spd > 0.3:
		_walk_phase += delta * clampf(spd * 1.6, 5.0, 14.0)
		swing = sin(_walk_phase) * 0.55
	(_player_rig["leg_l"] as Node3D).rotation.x = swing
	(_player_rig["leg_r"] as Node3D).rotation.x = -swing
	(_player_rig["arm_l"] as Node3D).rotation.x = -swing * 0.75
	(_player_rig["arm_r"] as Node3D).rotation.x = swing * 0.75


func _animate_ped_rigs(_delta: float) -> void:
	for i in range(_ped_rigs.size()):
		var rig: Dictionary = _ped_rigs[i] as Dictionary
		var sw: float = sin(_t * 5.2 + float(i) * 1.3) * 0.42
		(rig["leg_l"] as Node3D).rotation.x = sw
		(rig["leg_r"] as Node3D).rotation.x = -sw
		(rig["arm_l"] as Node3D).rotation.x = -sw * 0.7
		(rig["arm_r"] as Node3D).rotation.x = sw * 0.7


func _update_nitro_and_stunts() -> void:
	var v: Node3D = get_tree().get_first_node_in_group("player_vehicle") as Node3D
	if v == null or not (v is RigidBody3D):
		return
	var rb: RigidBody3D = v as RigidBody3D
	if InputMap.has_action("sprint") and Input.is_action_pressed("sprint"):
		rb.apply_central_force(rb.global_transform.basis.z.normalized() * 24000.0)
	if _stunt_cd <= 0.0 and rb.linear_velocity.length() > 11.0:
		for rp in _ramps:
			if rb.global_position.distance_to(rp as Vector3) < 7.5:
				_stunt_cd = 4.0
				rb.apply_central_impulse(Vector3(0.0, 7200.0, 0.0))
				var sm: Node = get_node_or_null("/root/SaveManager")
				if sm != null:
					sm.call("add_cash", 250)
				var eb: Node = get_node_or_null("/root/EventBus")
				if eb != null:
					eb.call("notify", "STUNT JUMP BONUS +$250", 3.0)
				break


func _update_police_pursuit(delta: float) -> void:
	if _cop == null:
		return
	var fl: bool = int(_t * 6.0) % 2 == 0
	if _cop_l != null:
		_cop_l.set_surface_override_material(0, _mat(Color(1.0, 0.08, 0.08), 0.15, 0.0, 4.2 if fl else 0.3))
	if _cop_r != null:
		_cop_r.set_surface_override_material(0, _mat(Color(0.10, 0.42, 1.0), 0.15, 0.0, 0.3 if fl else 4.2))
	var wc: Node = get_tree().get_first_node_in_group("wanted_controller")
	var wl: int = int(wc.get("wanted_level")) if wc != null else 0
	var tgt: Node3D = get_tree().get_first_node_in_group("player_vehicle") as Node3D
	if tgt == null:
		tgt = get_tree().get_first_node_in_group("player") as Node3D
	if wl > 0 and tgt != null:
		var d: Vector3 = tgt.global_position - _cop.global_position
		d.y = 0.0
		if d.length() > 7.5:
			var dir: Vector3 = d.normalized()
			_cop.global_position += dir * (16.5 + float(wl) * 2.5) * delta
			if dir.length_squared() > 0.001:
				_cop.look_at(_cop.global_position - dir, Vector3.UP)
"""

minimap_gd = """extends CanvasLayer

class RadarView extends Control:
	var scale_px: float = 0.55

	func _process(_delta: float) -> void:
		queue_redraw()

	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		var center := size * 0.5
		draw_rect(rect, Color(0.06, 0.09, 0.14, 0.86), true)
		draw_rect(rect, Color(0.95, 0.68, 0.28, 0.9), false, 2.5)

		var p: Node3D = get_tree().get_first_node_in_group("player_vehicle") as Node3D
		if p == null:
			p = get_tree().get_first_node_in_group("player") as Node3D
		var ppos: Vector3 = p.global_position if p != null else Vector3.ZERO

		# Ocean water tint on west side
		var coast_x: float = center.x + (-105.0 - ppos.x) * scale_px
		if coast_x > 2.0:
			draw_rect(Rect2(2.0, 2.0, minf(coast_x - 2.0, size.x - 4.0), size.y - 4.0), Color(0.07, 0.24, 0.38, 0.85), true)

		# City avenues & cross streets
		for ax in [-42.0, 0.0, 48.0, 96.0]:
			var sx: float = center.x + (ax - ppos.x) * scale_px
			if sx > 4.0 and sx < size.x - 4.0:
				draw_line(Vector2(sx, 4.0), Vector2(sx, size.y - 4.0), Color(0.32, 0.36, 0.42, 0.8), 4.0)
		for az in [-140.0, -70.0, 0.0, 70.0, 140.0]:
			var sy: float = center.y + (az - ppos.z) * scale_px
			if sy > 4.0 and sy < size.y - 4.0:
				draw_line(Vector2(4.0, sy), Vector2(size.x - 4.0, sy), Color(0.32, 0.36, 0.42, 0.8), 4.0)

		# Nightlife clubs (magenta blips)
		for cp in [Vector3(-24, 0, 92), Vector3(72, 0, -48), Vector3(-64, 0, 42), Vector3(72, 0, 76)]:
			var bp := Vector2(center.x + (cp.x - ppos.x) * scale_px, center.y + (cp.z - ppos.z) * scale_px)
			bp = bp.clamp(Vector2(8, 8), size - Vector2(8, 8))
			draw_circle(bp, 4.5, Color(1.0, 0.28, 0.78))

		# Mission zones (green & gold blips)
		var cz := Vector2(center.x + (-85.0 - ppos.x) * scale_px, center.y + (190.0 - ppos.z) * scale_px).clamp(Vector2(8, 8), size - Vector2(8, 8))
		draw_circle(cz, 5.5, Color(0.18, 0.95, 0.48))
		var dz := Vector2(center.x + (45.0 - ppos.x) * scale_px, center.y + (-120.0 - ppos.z) * scale_px).clamp(Vector2(8, 8), size - Vector2(8, 8))
		draw_circle(dz, 5.5, Color(1.0, 0.78, 0.16))

		# Vehicles (cyan blips)
		for v in get_tree().get_nodes_in_group("vehicles"):
			if v is Node3D:
				var vp: Vector3 = (v as Node3D).global_position
				var v2 := Vector2(center.x + (vp.x - ppos.x) * scale_px, center.y + (vp.z - ppos.z) * scale_px)
				if rect.grow(-6.0).has_point(v2):
					draw_rect(Rect2(v2 - Vector2(3, 3), Vector2(6, 6)), Color(0.22, 0.88, 1.0), true)

		# Player arrow in center
		draw_colored_polygon(PackedVector2Array([
			center + Vector2(0, -7),
			center + Vector2(5.5, 6),
			center + Vector2(0, 3),
			center + Vector2(-5.5, 6),
		]), Color(1.0, 0.95, 0.42))


func _ready() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	var radar := RadarView.new()
	radar.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	radar.offset_left = 20.0
	radar.offset_top = -200.0
	radar.offset_right = 200.0
	radar.offset_bottom = -20.0
	radar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(radar)

	var lbl := Label.new()
	lbl.text = "IRON BAY RADAR  |  Pink: Clubs  Green/Gold: Missions"
	lbl.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	lbl.offset_left = 20.0
	lbl.offset_top = -224.0
	lbl.offset_right = 380.0
	lbl.offset_bottom = -202.0
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.modulate = Color(0.92, 0.94, 0.98, 0.92)
	root.add_child(lbl)
"""

(ROOT / "scripts/world/iron_bay_beautifier.gd").write_text(city_gd.lstrip("\n"), encoding="utf-8")
(ROOT / "scripts/ui/minimap_hud.gd").write_text(minimap_gd.lstrip("\n"), encoding="utf-8")
print("[WRITE] scripts/world/iron_bay_beautifier.gd (400% City, Cars, Character, Beach & Marina)")
print("[WRITE] scripts/ui/minimap_hud.gd (Live GTA-style Radar)")

sp = ROOT / "scenes/main/vertical_slice_world.tscn"
scn = sp.read_text(encoding="utf-8")
if 'id="10_minimap"' not in scn:
    scn = scn.replace(
        'id="9_empire"]',
        'id="9_empire"]\n[ext_resource type="Script" path="res://scripts/ui/minimap_hud.gd" id="10_minimap"]',
    )
if 'name="MinimapHUD"' not in scn:
    scn = scn.rstrip() + '\n\n[node name="MinimapHUD" type="CanvasLayer" parent="UI"]\nscript = ExtResource("10_minimap")\n'
steps = len(re.findall(r"^\[ext_resource ", scn, re.M)) + len(re.findall(r"^\[sub_resource ", scn, re.M)) + 1
scn = re.sub(r"load_steps=\d+", f"load_steps={steps}", scn, count=1)
sp.write_text(scn, encoding="utf-8")
print("[PATCH] Wired MinimapHUD into vertical_slice_world.tscn")
