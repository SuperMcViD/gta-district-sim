extends Node3D

const ASSET_HDRI_SUNSET := "res://assets/hdri/belfast_sunset_puresky_2k.hdr"
const ASSET_HDRI_DUSK := "res://assets/hdri/industrial_sunset_02_puresky_2k.hdr"
const ASSET_CAR_CONCEPT := "res://assets/models/vehicles/CarConcept.glb"
const ASSET_TRUCKS := [
	"res://assets/models/vehicles/vehicle-truck-red.glb",
	"res://assets/models/vehicles/vehicle-truck-yellow.glb",
	"res://assets/models/vehicles/vehicle-truck-green.glb",
	"res://assets/models/vehicles/vehicle-truck-purple.glb",
]
const DECO_SHADER := "res://shaders/iron_bay_deco_facade.gdshader"
const PLASTER_TEX := "res://assets/models/city/facades/modular_urban_apartments_facade/textures/modular_urban_apartments_facade_plaster_"
const TRIM_TEX := "res://assets/models/city/facades/modular_urban_apartments_facade/textures/modular_urban_apartments_facade_trim_01_"
const FLOOR_H := 3.4
const GROUND_FLOOR_H := 4.6
const PARAPET_H := 1.2
const HERO_GROUND_OFFSET := 0.2
const LAND_WEST_EDGE := -47.0
const NS_ROAD_XS := [-38.0, 0.0, 36.0, 110.0, 184.0, 258.0, 332.0]
const EW_ROAD_ZS := [-164.0, -90.0, -16.0, 0.0, 58.0, 132.0, 206.0]
const PASTELS := [
	Color(0.98, 0.72, 0.78), Color(0.64, 0.92, 0.82), Color(0.66, 0.84, 0.97), Color(0.99, 0.91, 0.64),
	Color(0.82, 0.74, 0.95), Color(0.99, 0.80, 0.66), Color(0.95, 0.95, 0.92),
]
const ACCENTS := [Color(0.0, 0.60, 0.64), Color(0.96, 0.36, 0.44), Color(0.50, 0.30, 0.74), Color(0.98, 0.56, 0.18), Color(0.12, 0.42, 0.72)]
## Street-parked Iron Bay Exotics scattered parallel along curbs across the map to discover & drive.
## [display name, vehicle_id, paint, spot, yaw degrees, sticker price]
const EXOTICS := [
	["Pearl Concept GT", "exotic_pearl", Color(0.93, 0.92, 0.88), Vector3(-32.2, 0.0, 22.0), 180.0, "$2.4M"],
	["Carmine Concept GT", "exotic_carmine", Color(0.62, 0.02, 0.05), Vector3(41.8, 0.0, -52.0), 0.0, "$2.2M"],
	["Vice Pink Concept GT", "exotic_vice_pink", Color(1.0, 0.24, 0.6), Vector3(74.0, 0.0, 52.2), 90.0, "$2.6M"],
	["Graphite Concept GT", "exotic_graphite", Color(0.06, 0.065, 0.075), Vector3(104.2, 0.0, 20.0), 180.0, "$2.3M"],
	["Champagne Concept GT", "exotic_champagne", Color(0.8, 0.64, 0.36), Vector3(2.0, 0.0, 137.8), -90.0, "$3.1M"],
]
const NEON_COLORS := [Color(1.0, 0.16, 0.62), Color(0.10, 0.92, 1.0), Color(1.0, 0.62, 0.12), Color(0.66, 0.30, 1.0)]

var _world_env: WorldEnvironment
var _sun: DirectionalLight3D
var _is_dusk: bool = false
var _dusk_lights: Array[OmniLight3D] = []
var _lanes: Array[Path3D] = []
var _traffic_cars: Array[TrafficCar] = []
var _peds: Array[PedestrianAgent] = []
var _rng := RandomNumberGenerator.new()
var _road_mat: Material
var _walk_mat: Material
var _deco_mat: ShaderMaterial
var _trim_mat: StandardMaterial3D
var _neon_mats: Array[StandardMaterial3D] = []
var _car_mat_cache: Dictionary = {}
var _city_colliders: StaticBody3D
var _hdri_cache: Dictionary = {}
var _flat_mat_cache: Dictionary = {}
var _palm_trunk_mat: Material = null
var _palm_frond_mat: Material = null
var _traffic_count: int = 8

## Public API: set the active traffic car count.
func set_traffic_count(count: int) -> void:
	_traffic_count = maxi(0, count)
	while _traffic_cars.size() > _traffic_count:
		var car: TrafficCar = _traffic_cars.pop_back()
		if is_instance_valid(car):
			car.queue_free()
	if _traffic_cars.size() < _traffic_count and is_inside_tree():
		_spawn_real_traffic()

func _ready() -> void:
	_rng.seed = 20261211
	_setup_environment_and_sun()
	_setup_quality_manager()
	_build_ocean_and_beach()
	_build_city_grid_and_coast_road()
	_build_traffic_loop_roads()
	_fix_legacy_district()
	_build_buildings_and_facades()
	_build_street_props_and_nature()
	_build_palms()
	_build_marina_pier()
	_build_waterfront_gantry_landmark()
	_build_coastal_drop_access()
	_upgrade_hero_vehicles()
	_spawn_exotics_showroom()
	_upgrade_player_visual()
	_setup_camera_rig()
	_build_lane_network_and_signals()
	_spawn_real_traffic()
	_spawn_real_pedestrians()
	_optimize_render_settings()
	_apply_lighting_preset(_is_dusk)
	call_deferred("_silence_legacy_ambient_pools")

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey:
		var ek: InputEventKey = e as InputEventKey
		if ek.pressed and not ek.echo and ek.keycode == KEY_L:
			_is_dusk = not _is_dusk
			_apply_lighting_preset(_is_dusk)
			var eb: Node = get_node_or_null("/root/EventBus")
			if eb and eb.has_method("notify"):
				eb.call("notify", "Lighting: %s" % ("Neon Dusk" if _is_dusk else "Golden Sunset"), 1.8)

func _silence_legacy_ambient_pools() -> void:
	var root: Node = get_tree().current_scene
	if root == null:
		return
	var legacy: Node = root.find_child("AmbientPools", true, false)
	if legacy:
		legacy.set_process(false)
		legacy.set_physics_process(false)
		if legacy is Node3D:
			(legacy as Node3D).visible = false
		for child in legacy.get_children():
			child.set_process(false)
			child.set_physics_process(false)
			if child is Node3D:
				(child as Node3D).visible = false
	var mod_reg: Node = get_node_or_null("/root/ModuleRegistry")
	if mod_reg and mod_reg.has_method("get_module"):
		var smod: Variant = mod_reg.call("get_module", "sandbox_scalability")
		if smod is Node:
			(smod as Node).set_process(false)
			(smod as Node).set_physics_process(false)

func _setup_environment_and_sun() -> void:
	var root: Node = _scene_root()
	_world_env = root.find_child("WorldEnvironment", true, false) as WorldEnvironment
	if _world_env == null:
		_world_env = WorldEnvironment.new()
		_world_env.name = "WorldEnvironment"
		add_child(_world_env)
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	for hdri_path: String in [ASSET_HDRI_SUNSET, ASSET_HDRI_DUSK]:
		if ResourceLoader.exists(hdri_path):
			_hdri_cache[hdri_path] = load(hdri_path)
	if _hdri_cache.has(ASSET_HDRI_SUNSET):
		var pm := PanoramaSkyMaterial.new()
		pm.panorama = _hdri_cache[ASSET_HDRI_SUNSET] as Texture2D
		pm.energy_multiplier = 1.0
		sky.sky_material = pm
	else:
		var psm := ProceduralSkyMaterial.new()
		psm.sky_top_color = Color(0.18, 0.34, 0.62)
		psm.sky_horizon_color = Color(0.95, 0.56, 0.36)
		sky.sky_material = psm
	env.sky = sky
	env.sky_rotation = Vector3(0.0, deg_to_rad(-115.0), 0.0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.0
	env.tonemap_white = 6.0
	env.glow_enabled = true
	env.glow_hdr_threshold = 1.0
	env.glow_intensity = 0.75
	env.glow_bloom = 0.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.ssao_enabled = true
	env.ssao_radius = 1.2
	env.ssao_intensity = 1.5
	env.ssr_enabled = true
	env.ssr_max_steps = 64
	env.ssr_fade_in = 0.15
	env.ssr_fade_out = 2.0
	env.fog_enabled = true
	env.fog_density = 0.0012
	env.fog_sky_affect = 0.3
	env.fog_aerial_perspective = 0.6
	env.volumetric_fog_density = 0.008
	_world_env.environment = env

	_sun = root.find_child("DirectionalLight3D", true, false) as DirectionalLight3D
	if _sun == null:
		_sun = DirectionalLight3D.new()
		_sun.name = "SunLight"
		add_child(_sun)
	_sun.rotation_degrees = Vector3(-20.0, -115.0, 0.0)
	_sun.light_color = Color(1.0, 0.82, 0.62)
	_sun.light_energy = 1.4
	_sun.shadow_enabled = true
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	_sun.directional_shadow_max_distance = 220.0
	_sun.shadow_blur = 1.0
	_sun.shadow_bias = 0.03
	_sun.shadow_normal_bias = 1.6
	_sun.directional_shadow_blend_splits = true
	_sun.directional_shadow_fade_start = 0.85

func _apply_lighting_preset(dusk: bool) -> void:
	if _world_env == null or _world_env.environment == null:
		return
	var env: Environment = _world_env.environment
	var target_hdri: String = ASSET_HDRI_DUSK if dusk else ASSET_HDRI_SUNSET
	if _hdri_cache.has(target_hdri) and env.sky and env.sky.sky_material is PanoramaSkyMaterial:
		var pano := env.sky.sky_material as PanoramaSkyMaterial
		if pano.panorama != _hdri_cache[target_hdri]:
			pano.panorama = _hdri_cache[target_hdri] as Texture2D
	if _sun:
		_sun.light_energy = 0.4 if dusk else 1.4
		_sun.light_color = Color(0.95, 0.52, 0.38) if dusk else Color(1.0, 0.82, 0.62)
	for lamp in _dusk_lights:
		lamp.light_energy = 2.2 if dusk else 0.0
		lamp.visible = dusk
	if _deco_mat:
		_deco_mat.set_shader_parameter("night_glow", 1.0 if dusk else 0.18)
	# Readability in both states: dusk lifts exposure/ambient and lets neon bloom harder,
	# sunset keeps a warm, light aerial haze. Depth fog only (volumetric fog is ULTRA-only).
	env.tonemap_exposure = 1.22 if dusk else 1.0
	env.ambient_light_energy = 1.35 if dusk else 1.0
	env.glow_intensity = 1.05 if dusk else 0.75
	env.glow_hdr_threshold = 0.85 if dusk else 1.0
	env.fog_light_color = Color(0.36, 0.27, 0.52) if dusk else Color(0.98, 0.72, 0.58)
	env.fog_density = 0.0016 if dusk else 0.0012
	env.fog_sun_scatter = 0.0 if dusk else 0.12
	for nm in _neon_mats:
		nm.emission_energy_multiplier = 7.0 if dusk else 5.0

func _setup_quality_manager() -> void:
	var qm := GraphicsQualityManager.new()
	qm.name = "GraphicsQualityManager"
	qm.world_env = _world_env
	qm.sun = _sun
	add_child(qm)

func _make_noise_normal(freq: float) -> NoiseTexture2D:
	var nt := NoiseTexture2D.new()
	nt.width = 256
	nt.height = 256
	nt.seamless = true
	nt.as_normal_map = true
	nt.bump_strength = 6.0
	var fn := FastNoiseLite.new()
	fn.frequency = freq
	nt.noise = fn
	return nt

func _make_puddle_noise() -> NoiseTexture2D:
	var nt := NoiseTexture2D.new()
	nt.width = 256
	nt.height = 256
	nt.seamless = true
	var fn := FastNoiseLite.new()
	fn.frequency = 0.03
	nt.noise = fn
	return nt

func _make_wet_surface_mat(tex_id: String, wetness: float, uv_scale: float) -> Material:
	var sh_path := "res://shaders/iron_bay_road.gdshader"
	var diff_p := "res://assets/textures/%s/%s_diff_2k.jpg" % [tex_id, tex_id]
	var nor_p := "res://assets/textures/%s/%s_nor_gl_2k.jpg" % [tex_id, tex_id]
	var arm_p := "res://assets/textures/%s/%s_arm_2k.jpg" % [tex_id, tex_id]
	if ResourceLoader.exists(sh_path) and ResourceLoader.exists(diff_p):
		var sm := ShaderMaterial.new()
		sm.shader = load(sh_path) as Shader
		sm.set_shader_parameter("albedo_tex", load(diff_p))
		if ResourceLoader.exists(nor_p):
			sm.set_shader_parameter("normal_tex", load(nor_p))
		if ResourceLoader.exists(arm_p):
			sm.set_shader_parameter("arm_tex", load(arm_p))
		sm.set_shader_parameter("puddle_noise", _make_puddle_noise())
		sm.set_shader_parameter("uv_scale", uv_scale)
		sm.set_shader_parameter("wetness", wetness)
		sm.set_shader_parameter("puddle_coverage", 0.4)
		return sm
	var fallback := StandardMaterial3D.new()
	fallback.albedo_color = Color(0.18, 0.19, 0.21) if tex_id == "asphalt_02" else Color(0.62, 0.61, 0.58)
	fallback.roughness = 0.45
	return fallback

func _build_ocean_and_beach() -> void:
	var ocean := MeshInstance3D.new()
	ocean.name = "IronBayOcean"
	var plane := PlaneMesh.new()
	plane.size = Vector2(415.0, 560.0)
	var gpu: String = RenderingServer.get_video_adapter_name().to_lower()
	var subdiv: int = 160 if gpu.contains("apple") else 96
	plane.subdivide_width = subdiv
	plane.subdivide_depth = subdiv
	ocean.mesh = plane
	ocean.position = Vector3(-307.5, -0.65, 20.0)
	if ResourceLoader.exists("res://shaders/iron_bay_ocean.gdshader"):
		var omat := ShaderMaterial.new()
		omat.shader = load("res://shaders/iron_bay_ocean.gdshader") as Shader
		omat.set_shader_parameter("normal_a", _make_noise_normal(0.02))
		omat.set_shader_parameter("normal_b", _make_noise_normal(0.035))
		ocean.material_override = omat
	else:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.04, 0.34, 0.42)
		m.roughness = 0.08
		ocean.material_override = m
	add_child(ocean)

	var beach := MeshInstance3D.new()
	beach.name = "CoastalBeach"
	var bm := BoxMesh.new()
	bm.size = Vector3(58.0, 1.0, 560.0)
	beach.mesh = bm
	beach.position = Vector3(-76.0, -0.52, 20.0)
	var sand_mat := StandardMaterial3D.new()
	sand_mat.roughness = 0.88
	sand_mat.uv1_triplanar = true
	sand_mat.uv1_scale = Vector3(0.18, 0.18, 0.18)
	if ResourceLoader.exists("res://assets/textures/coast_sand_01/coast_sand_01_diff_2k.jpg"):
		sand_mat.albedo_texture = load("res://assets/textures/coast_sand_01/coast_sand_01_diff_2k.jpg") as Texture2D
		if ResourceLoader.exists("res://assets/textures/coast_sand_01/coast_sand_01_nor_gl_2k.jpg"):
			sand_mat.normal_enabled = true
			sand_mat.normal_texture = load("res://assets/textures/coast_sand_01/coast_sand_01_nor_gl_2k.jpg") as Texture2D
	else:
		sand_mat.albedo_color = Color(0.84, 0.76, 0.60)
	beach.material_override = sand_mat
	add_child(beach)

func _build_city_grid_and_coast_road() -> void:
	var road_mat: Material = _make_wet_surface_mat("asphalt_02", 0.38, 0.25)
	var walk_mat: Material = _make_wet_surface_mat("concrete_pavement_02", 0.16, 0.22)
	var stripe_mat := StandardMaterial3D.new()
	stripe_mat.albedo_color = Color(0.92, 0.78, 0.24)
	stripe_mat.roughness = 0.65
	var white_mat := StandardMaterial3D.new()
	white_mat.albedo_color = Color(0.92, 0.92, 0.92)
	white_mat.roughness = 0.65

	_road_mat = road_mat
	_walk_mat = walk_mat

	var ns_roads: Array[float] = [-38.0, 36.0, 110.0, 184.0, 258.0, 332.0]
	for rx in ns_roads:
		var rm := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(14.0, 0.04, 490.0)
		rm.mesh = bm
		rm.position = Vector3(rx, 0.015, 21.0)
		rm.material_override = road_mat
		add_child(rm)

		for sx in [-0.18, 0.18]:
			var st := MeshInstance3D.new()
			var sm := BoxMesh.new()
			sm.size = Vector3(0.14, 0.015, 486.0)
			st.mesh = sm
			st.position = Vector3(rx + sx, 0.04, 21.0)
			st.material_override = stripe_mat
			add_child(st)

	var ew_roads: Array[float] = [-164.0, -90.0, -16.0, 58.0, 132.0, 206.0]
	for rz in ew_roads:
		var rm := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(392.0, 0.04, 14.0)
		rm.mesh = bm
		rm.position = Vector3(147.0, 0.016, rz)
		rm.material_override = road_mat
		add_child(rm)

		for sz in [-0.18, 0.18]:
			var st := MeshInstance3D.new()
			var sm := BoxMesh.new()
			sm.size = Vector3(240.0, 0.015, 0.14)
			st.mesh = sm
			st.position = Vector3(73.0, 0.041, rz + sz)
			st.material_override = stripe_mat
			add_child(st)

	# crosswalk bars: one MultiMesh instead of 80 MeshInstances (perf pass)
	var cw_mesh := BoxMesh.new()
	cw_mesh.size = Vector3(1.8, 0.015, 0.45)
	cw_mesh.material = white_mat
	var cw_mm := MultiMesh.new()
	cw_mm.transform_format = MultiMesh.TRANSFORM_3D
	cw_mm.mesh = cw_mesh
	cw_mm.instance_count = ns_roads.size() * ew_roads.size() * 5
	var cw_i: int = 0
	for rx in ns_roads:
		for rz in ew_roads:
			for c_idx in range(-2, 3):
				cw_mm.set_instance_transform(cw_i, Transform3D(Basis.IDENTITY, Vector3(rx + float(c_idx) * 2.2, 0.043, rz - 8.2)))
				cw_i += 1
	var cw_mmi := MultiMeshInstance3D.new()
	cw_mmi.name = "Crosswalks"
	cw_mmi.multimesh = cw_mm
	cw_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(cw_mmi)

func _add_aabb_collider(parent_node: Node3D, box_size: Vector3, offset: Vector3) -> void:
	var sb := StaticBody3D.new()
	sb.collision_layer = 1
	sb.collision_mask = 0
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = box_size
	cs.shape = shape
	cs.position = offset
	sb.add_child(cs)
	parent_node.add_child(sb)

func _try_instance(path: String) -> Node3D:
	if not ResourceLoader.exists(path):
		return null
	var packed: PackedScene = load(path) as PackedScene
	if packed == null:
		return null
	return packed.instantiate() as Node3D

func _build_buildings_and_facades() -> void:
	# Procedural Art Deco blocks: shared materials, textures in metres, colliders on one body.
	_init_city_materials()
	_city_colliders = StaticBody3D.new()
	_city_colliders.name = "CityColliders"
	_city_colliders.collision_layer = 1
	_city_colliders.collision_mask = 0
	add_child(_city_colliders)
	var city := Node3D.new()
	city.name = "DecoCity"
	add_child(city)
	var block_xs: Array[Vector2] = [Vector2(-31.0, 29.0), Vector2(43.0, 103.0), Vector2(117.0, 177.0)]
	var block_zs: Array[Vector2] = [Vector2(-83.0, -23.0), Vector2(-9.0, 51.0), Vector2(65.0, 125.0)]
	# original boulevard (x = 0) and cross street (z = 0) plus sidewalks/palms stay clear
	var keep_out: Array[Rect2] = [Rect2(-12.0, -215.0, 24.0, 470.0), Rect2(-165.0, -12.0, 330.0, 24.0)]
	var margin: float = 4.0
	var b_idx: int = 0
	for bx in block_xs:
		for bz in block_zs:
			var pieces: Array[Rect2] = [Rect2(bx.x + margin, bz.x + margin, bx.y - bx.x - 2.0 * margin, bz.y - bz.x - 2.0 * margin)]
			for k in keep_out:
				var next_pieces: Array[Rect2] = []
				for p in pieces:
					next_pieces.append_array(_subtract_rect(p, k))
				pieces = next_pieces
			for p in pieces:
				if p.size.x < 10.0 or p.size.y < 10.0:
					continue
				for lot in _split_into_lots(p, 2.0):
					if lot.size.x < 10.0 or lot.size.y < 10.0:
						continue
					_spawn_deco_building(city, lot, b_idx)
					b_idx += 1

func _build_street_props_and_nature() -> void:
	var lamp_path := "res://assets/models/city/props/street_lamp_01/street_lamp_01_2k.gltf"
	# Budgeted coastal & jacaranda canopies (~490 tris/tree) replacing raw 1.07M-3.86M tri Poly Haven glTFs
	# after A/B --bench proved those 10 trees dropped M4 FPS from 59.0 to 39.7 (+11.2M avg primitives).
	var tree_mesh_green: ArrayMesh = _build_budget_coastal_tree_mesh(false)
	var tree_mesh_jacaranda: ArrayMesh = _build_budget_coastal_tree_mesh(true)
	# Budgeted coastal boulder outcrop (~280 tris vs 680k tris per coast_rocks_01_2k.gltf).
	var rock_mesh: ArrayMesh = _build_budget_coastal_rock_mesh()
	# Budgeted Jersey barrier (~44 tris vs 61k tris) and hydrant (~180 tris vs 86k tris).
	var barrier_mesh: ArrayMesh = _build_budget_barrier_mesh()
	var hydrant_mesh: ArrayMesh = _build_budget_hydrant_mesh()

	for i in range(10):
		var z_pos: float = -105.0 + float(i) * 28.0
		var lamp: Node3D = _try_instance(lamp_path)
		if lamp:
			lamp.position = Vector3(-46.5, 0.0, z_pos)
			lamp.rotation_degrees.y = 90.0
			add_child(lamp)
			var ol := OmniLight3D.new()
			ol.position = Vector3(-44.8, 5.2, z_pos)
			ol.light_color = Color(1.0, 0.84, 0.56)
			ol.omni_range = 13.0
			ol.light_energy = 0.0
			ol.shadow_enabled = false
			add_child(ol)
			_dusk_lights.append(ol)

		var bar_mi := MeshInstance3D.new()
		bar_mi.name = "RoadBarrier_%02d" % i
		bar_mi.mesh = barrier_mesh
		bar_mi.position = Vector3(-47.5, 0.0, z_pos + 6.0)
		bar_mi.rotation_degrees.y = 90.0
		bar_mi.visibility_range_end = 150.0
		bar_mi.visibility_range_end_margin = 15.0
		add_child(bar_mi)

		var tree_mi := MeshInstance3D.new()
		tree_mi.name = "CoastalTree_%02d" % i
		tree_mi.mesh = tree_mesh_jacaranda if (i % 4 == 3) else tree_mesh_green
		tree_mi.position = Vector3(-56.0 - _rng.randf_range(0.0, 12.0), -0.05, z_pos)
		var sc: float = _rng.randf_range(1.05, 1.45)
		tree_mi.scale = Vector3(sc, sc, sc)
		tree_mi.rotation_degrees.y = _rng.randf_range(0.0, 360.0)
		tree_mi.visibility_range_end = 220.0
		tree_mi.visibility_range_end_margin = 20.0
		add_child(tree_mi)

		if i % 2 == 0:
			var hyd_mi := MeshInstance3D.new()
			hyd_mi.name = "FireHydrant_%02d" % i
			hyd_mi.mesh = hydrant_mesh
			hyd_mi.position = Vector3(28.0, 0.0, z_pos)
			hyd_mi.visibility_range_end = 130.0
			hyd_mi.visibility_range_end_margin = 15.0
			add_child(hyd_mi)
			var rock_mi := MeshInstance3D.new()
			rock_mi.name = "CoastalRock_%02d" % i
			rock_mi.mesh = rock_mesh
			rock_mi.position = Vector3(-92.0, -0.25, z_pos)
			rock_mi.scale = Vector3(1.8, 1.4, 1.8)
			rock_mi.rotation_degrees.y = _rng.randf_range(0.0, 360.0)
			rock_mi.visibility_range_end = 220.0
			rock_mi.visibility_range_end_margin = 20.0
			add_child(rock_mi)


func _build_waterfront_gantry_landmark() -> void:
	# Top 100 #53 (Bellard): Signature 42 m illuminated Port Gantry Crane & container yard
	# visible from every street in Iron Bay for instant spatial orientation (3 draw calls total).
	var landmark := Node3D.new()
	landmark.name = "WaterfrontPortGantry"
	landmark.position = Vector3(-76.0, 0.0, 156.0)
	add_child(landmark)

	var st_red := SurfaceTool.new()
	st_red.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_steel := SurfaceTool.new()
	st_steel.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_glow := SurfaceTool.new()
	st_glow.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Concrete port apron slab & crane rails
	_add_st_box(st_steel, Vector3(2.0, 0.25, 0.0), Vector3(26.0, 0.5, 32.0))
	for rx: float in [-7.0, 7.0]:
		_add_st_box(st_steel, Vector3(rx, 0.62, 0.0), Vector3(0.45, 0.24, 30.0))

	# Twin 42 m A-frame gantry crane legs + crossbeams + 46 m overhanging ocean boom
	for side_z: float in [-8.0, 8.0]:
		_add_tapered_branch(st_red, Vector3(-7.0, 0.6, side_z), Vector3(-2.4, 41.0, side_z * 0.72), 0.72, 0.48, 6)
		_add_tapered_branch(st_red, Vector3(7.0, 0.6, side_z), Vector3(2.4, 41.0, side_z * 0.72), 0.72, 0.48, 6)
		_add_st_box(st_red, Vector3(0.0, 13.5, side_z * 0.90), Vector3(11.6, 1.3, 1.1))
		_add_st_box(st_red, Vector3(0.0, 27.5, side_z * 0.80), Vector3(8.2, 1.4, 1.1))
		_add_st_box(st_red, Vector3(0.0, 41.0, side_z * 0.72), Vector3(6.2, 1.5, 1.2))
	# Longitudinal tie girders linking front & rear A-frames
	for side_x: float in [-5.4, 5.4]:
		_add_st_box(st_red, Vector3(side_x, 13.5, 0.0), Vector3(1.1, 1.3, 16.0))
	for side_x: float in [-2.4, 2.4]:
		_add_st_box(st_red, Vector3(side_x, 41.0, 0.0), Vector3(1.2, 1.5, 13.2))
	# Overhanging 48 m horizontal boom reaching out over the bay (-X = ocean)
	for bz: float in [-2.6, 2.6]:
		_add_st_box(st_red, Vector3(-9.0, 29.2, bz), Vector3(48.0, 1.6, 0.95))
	# Diagonal tension stay cables from 41 m apex to boom tips
	for bz: float in [-2.6, 2.6]:
		_add_tapered_branch(st_steel, Vector3(-2.4, 41.2, bz * 2.1), Vector3(-31.5, 29.8, bz), 0.14, 0.14, 5)
		_add_tapered_branch(st_steel, Vector3(2.4, 41.2, bz * 2.1), Vector3(13.5, 29.8, bz), 0.14, 0.14, 5)
	# Operator cab + trolley + hoist cables + suspended cargo container
	_add_st_box(st_steel, Vector3(-16.0, 27.2, 0.0), Vector3(4.2, 2.6, 3.4))
	for cx: float in [-18.5, -13.5]:
		for cz: float in [-1.0, 1.0]:
			_add_tapered_branch(st_steel, Vector3(cx, 26.0, cz), Vector3(cx, 15.8, cz), 0.06, 0.06, 4)
	_add_st_box(st_red, Vector3(-16.0, 14.2, 0.0), Vector3(6.2, 2.6, 2.5))

	# Emissive aviation warning beacons at 42.5 m apex + warm sodium work floodlight panels along boom
	for bz: float in [-5.6, 5.6]:
		_add_st_box(st_glow, Vector3(0.0, 42.6, bz), Vector3(0.9, 0.9, 0.9))
	for fx: float in [-28.0, -16.0, -4.0, 8.0]:
		_add_st_box(st_glow, Vector3(fx, 28.2, 0.0), Vector3(1.6, 0.35, 3.8))

	var mesh := ArrayMesh.new()
	var red_mat := StandardMaterial3D.new()
	red_mat.albedo_color = Color(0.80, 0.19, 0.12)
	red_mat.metallic = 0.45
	red_mat.roughness = 0.48
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, st_red.commit_to_arrays())
	mesh.surface_set_material(0, red_mat)

	var steel_mat := StandardMaterial3D.new()
	steel_mat.albedo_color = Color(0.24, 0.26, 0.29)
	steel_mat.metallic = 0.60
	steel_mat.roughness = 0.56
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, st_steel.commit_to_arrays())
	mesh.surface_set_material(1, steel_mat)

	var glow_mat := StandardMaterial3D.new()
	glow_mat.albedo_color = Color(1.0, 0.72, 0.28)
	glow_mat.emission_enabled = true
	glow_mat.emission = Color(1.0, 0.58, 0.20)
	glow_mat.emission_energy_multiplier = 5.5
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, st_glow.commit_to_arrays())
	mesh.surface_set_material(2, glow_mat)

	var crane_mi := MeshInstance3D.new()
	crane_mi.name = "PortGantryCraneMesh"
	crane_mi.mesh = mesh
	crane_mi.visibility_range_end = 750.0  # Landmark stays readable from every street in Iron Bay
	landmark.add_child(crane_mi)

	# Stacked dockside shipping containers (4 distinct industrial colors)
	var container_specs: Array = [
		[Vector3(10.5, 1.8, -10.5), Color(0.12, 0.28, 0.52)],
		[Vector3(10.5, 4.4, -10.5), Color(0.72, 0.24, 0.14)],
		[Vector3(10.5, 1.8, -7.6), Color(0.78, 0.56, 0.16)],
		[Vector3(10.5, 1.8, 10.5), Color(0.14, 0.44, 0.42)],
		[Vector3(10.5, 4.4, 10.5), Color(0.18, 0.30, 0.54)],
	]
	var cbox := BoxMesh.new()
	cbox.size = Vector3(6.1, 2.55, 2.45)
	for idx in range(container_specs.size()):
		var spec: Array = container_specs[idx] as Array
		var cm := MeshInstance3D.new()
		cm.name = "PortContainer_%d" % idx
		cm.mesh = cbox
		cm.position = spec[0] as Vector3
		cm.material_override = _flat_mat(spec[1] as Color, 0.62)
		cm.visibility_range_end = 420.0
		landmark.add_child(cm)

	# Port identification signage readable from Coast Boulevard
	var sign_lbl := Label3D.new()
	sign_lbl.name = "PortTerminalSign"
	sign_lbl.text = "IRON BAY PORT\nTERMINAL 1"
	sign_lbl.font_size = 72
	sign_lbl.pixel_size = 0.018
	sign_lbl.modulate = Color(0.98, 0.88, 0.62)
	sign_lbl.outline_modulate = Color(0.06, 0.06, 0.08)
	sign_lbl.outline_size = 16
	sign_lbl.position = Vector3(6.2, 29.2, 0.0)
	sign_lbl.rotation_degrees.y = 90.0
	sign_lbl.visibility_range_end = 450.0
	landmark.add_child(sign_lbl)


func _add_st_box(st: SurfaceTool, c: Vector3, sz: Vector3) -> void:
	var h: Vector3 = sz * 0.5
	var p000 := c + Vector3(-h.x, -h.y, -h.z)
	var p001 := c + Vector3(-h.x, -h.y, h.z)
	var p010 := c + Vector3(-h.x, h.y, -h.z)
	var p011 := c + Vector3(-h.x, h.y, h.z)
	var p100 := c + Vector3(h.x, -h.y, -h.z)
	var p101 := c + Vector3(h.x, -h.y, h.z)
	var p110 := c + Vector3(h.x, h.y, -h.z)
	var p111 := c + Vector3(h.x, h.y, h.z)
	var faces: Array = [
		[p100, p110, p111, p101, Vector3.RIGHT],
		[p001, p011, p010, p000, Vector3.LEFT],
		[p001, p101, p111, p011, Vector3.BACK],
		[p100, p000, p010, p110, Vector3.FORWARD],
		[p010, p011, p111, p110, Vector3.UP],
		[p001, p000, p100, p101, Vector3.DOWN],
	]
	var uv0 := Vector2(0.0, 0.0)
	var uv1 := Vector2(0.0, 1.0)
	var uv2 := Vector2(1.0, 1.0)
	var uv3 := Vector2(1.0, 0.0)
	for f in faces:
		var v0: Vector3 = f[0] as Vector3
		var v1: Vector3 = f[1] as Vector3
		var v2: Vector3 = f[2] as Vector3
		var v3: Vector3 = f[3] as Vector3
		var nrm: Vector3 = f[4] as Vector3
		if (v1 - v0).cross(v2 - v0).dot(nrm) > 0.0:
			_st_vert(st, v0, nrm, uv0)
			_st_vert(st, v2, nrm, uv2)
			_st_vert(st, v1, nrm, uv1)
			_st_vert(st, v0, nrm, uv0)
			_st_vert(st, v3, nrm, uv3)
			_st_vert(st, v2, nrm, uv2)
		else:
			_st_vert(st, v0, nrm, uv0)
			_st_vert(st, v1, nrm, uv1)
			_st_vert(st, v2, nrm, uv2)
			_st_vert(st, v0, nrm, uv0)
			_st_vert(st, v2, nrm, uv2)
			_st_vert(st, v3, nrm, uv3)


func _build_budget_barrier_mesh() -> ArrayMesh:
	# Jersey concrete road barrier (~2.4 m wide, 0.85 m tall, tapered profile) using 2K concrete textures.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var prof: Array[Vector2] = [
		Vector2(-0.32, 0.0), Vector2(0.32, 0.0),
		Vector2(0.30, 0.14), Vector2(0.14, 0.42),
		Vector2(0.10, 0.85), Vector2(-0.10, 0.85),
		Vector2(-0.14, 0.42), Vector2(-0.30, 0.14),
	]
	var hl: float = 1.2
	var n: int = prof.size()
	for i in range(n):
		var a: Vector2 = prof[i]
		var b: Vector2 = prof[(i + 1) % n]
		var v00 := Vector3(-hl, a.y, a.x)
		var v01 := Vector3(hl, a.y, a.x)
		var v11 := Vector3(hl, b.y, b.x)
		var v10 := Vector3(-hl, b.y, b.x)
		var ctr := Vector3(0.0, 0.35, 0.0)
		_add_rock_tri(st, v00, v01, v11, ctr)
		_add_rock_tri(st, v00, v11, v10, ctr)
	for side_x: float in [-hl, hl]:
		var cap_c := Vector3(side_x, 0.35, 0.0)
		var ref_c := Vector3(0.0, 0.35, 0.0)
		for i in range(n):
			var a: Vector2 = prof[i]
			var b: Vector2 = prof[(i + 1) % n]
			_add_rock_tri(st, cap_c, Vector3(side_x, a.y, a.x), Vector3(side_x, b.y, b.x), ref_c)
	st.generate_normals()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, st.commit_to_arrays())
	var mat := StandardMaterial3D.new()
	mat.roughness = 0.88
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3(0.8, 0.8, 0.8)
	var diff_p := "res://assets/models/city/props/concrete_road_barrier/textures/concrete_road_barrier_diff_2k.jpg"
	var norm_p := "res://assets/models/city/props/concrete_road_barrier/textures/concrete_road_barrier_nor_gl_2k.jpg"
	if ResourceLoader.exists(diff_p):
		mat.albedo_texture = load(diff_p) as Texture2D
		mat.albedo_color = Color(0.90, 0.89, 0.86)
	else:
		mat.albedo_color = Color(0.62, 0.61, 0.59)
	if ResourceLoader.exists(norm_p):
		mat.normal_enabled = true
		mat.normal_texture = load(norm_p) as Texture2D
		mat.normal_scale = 1.0
	mesh.surface_set_material(0, mat)
	return mesh


func _build_budget_hydrant_mesh() -> ArrayMesh:
	# Compact sculpted fire hydrant (~180 tris) reusing existing 2K hydrant normal detail.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_tapered_branch(st, Vector3(0.0, 0.0, 0.0), Vector3(0.0, 0.12, 0.0), 0.19, 0.15, 10)
	_add_tapered_branch(st, Vector3(0.0, 0.10, 0.0), Vector3(0.0, 0.66, 0.0), 0.145, 0.135, 10)
	_add_tapered_branch(st, Vector3(0.0, 0.64, 0.0), Vector3(0.0, 0.72, 0.0), 0.175, 0.165, 10)
	_add_tapered_branch(st, Vector3(0.0, 0.71, 0.0), Vector3(0.0, 0.84, 0.0), 0.14, 0.045, 10)
	_add_tapered_branch(st, Vector3(-0.21, 0.50, 0.0), Vector3(0.21, 0.50, 0.0), 0.055, 0.055, 8)
	_add_tapered_branch(st, Vector3(0.0, 0.48, 0.0), Vector3(0.0, 0.48, 0.20), 0.068, 0.068, 8)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, st.commit_to_arrays())
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.76, 0.14, 0.12)
	mat.metallic = 0.25
	mat.roughness = 0.48
	var norm_p := "res://assets/models/city/props/fire_hydrant/textures/fire_hydrant_nor_gl_2k.jpg"
	if ResourceLoader.exists(norm_p):
		mat.normal_enabled = true
		mat.normal_texture = load(norm_p) as Texture2D
		mat.normal_scale = 0.85
	mesh.surface_set_material(0, mat)
	return mesh


func _build_budget_coastal_rock_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# 3 overlapping organically displaced boulders forming a low-poly coastal outcrop (~280 tris)
	var lobes: Array = [
		[Vector3(0.0, 0.45, 0.0), Vector3(2.3, 1.15, 1.85), 11],
		[Vector3(1.55, 0.25, 0.85), Vector3(1.45, 0.80, 1.30), 29],
		[Vector3(-1.40, 0.22, -0.70), Vector3(1.55, 0.72, 1.25), 47],
	]
	var rings: int = 5
	var segs: int = 9
	for lobe in lobes:
		var ctr: Vector3 = lobe[0] as Vector3
		var rad: Vector3 = lobe[1] as Vector3
		var sd: float = float(lobe[2])
		for j in range(rings):
			var t0: float = PI * float(j) / float(rings)
			var t1: float = PI * float(j + 1) / float(rings)
			for i in range(segs):
				var a0: float = TAU * float(i) / float(segs)
				var a1: float = TAU * float(i + 1) / float(segs)
				var p00: Vector3 = _rock_pt(ctr, rad, t0, a0, sd)
				var p01: Vector3 = _rock_pt(ctr, rad, t0, a1, sd)
				var p10: Vector3 = _rock_pt(ctr, rad, t1, a0, sd)
				var p11: Vector3 = _rock_pt(ctr, rad, t1, a1, sd)
				if j == 0:
					_add_rock_tri(st, p00, p10, p11, ctr)
				elif j == rings - 1:
					_add_rock_tri(st, p00, p01, p10, ctr)
				else:
					_add_rock_tri(st, p00, p10, p11, ctr)
					_add_rock_tri(st, p00, p11, p01, ctr)
	st.generate_normals()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, st.commit_to_arrays())
	var rmat := StandardMaterial3D.new()
	rmat.roughness = 0.86
	rmat.uv1_triplanar = true
	rmat.uv1_scale = Vector3(0.45, 0.45, 0.45)
	var diff_p := "res://assets/models/city/nature/coast_rocks_01/textures/coast_rocks_01_diff_2k.jpg"
	var norm_p := "res://assets/models/city/nature/coast_rocks_01/textures/coast_rocks_01_nor_gl_2k.jpg"
	if ResourceLoader.exists(diff_p):
		rmat.albedo_texture = load(diff_p) as Texture2D
		rmat.albedo_color = Color(0.88, 0.86, 0.82)
	else:
		rmat.albedo_color = Color(0.42, 0.40, 0.37)
	if ResourceLoader.exists(norm_p):
		rmat.normal_enabled = true
		rmat.normal_texture = load(norm_p) as Texture2D
		rmat.normal_scale = 1.15
	mesh.surface_set_material(0, rmat)
	return mesh


func _rock_pt(ctr: Vector3, rad: Vector3, theta: float, phi: float, sd: float) -> Vector3:
	var dir := Vector3(sin(theta) * cos(phi), cos(theta), sin(theta) * sin(phi))
	var n: float = 0.84 + 0.16 * sin(dir.x * 3.7 + sd) * cos(dir.z * 4.1 - sd * 0.5) + 0.10 * sin(dir.y * 5.2 + dir.x * 2.1)
	var y_flat: float = dir.y * rad.y * (0.45 if dir.y < 0.0 else 1.0)
	return ctr + Vector3(dir.x * rad.x * n, y_flat * n, dir.z * rad.z * n)


func _add_rock_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, ctr: Vector3) -> void:
	var out_dir: Vector3 = ((a + b + c) / 3.0) - ctr
	if (b - a).cross(c - a).dot(out_dir) > 0.0:
		st.add_vertex(a)
		st.add_vertex(c)
		st.add_vertex(b)
	else:
		st.add_vertex(a)
		st.add_vertex(b)
		st.add_vertex(c)


func _make_bark_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.roughness = 0.92
	var diff_p := "res://assets/models/city/nature/island_tree_01/textures/island_tree_01_diff_2k.jpg"
	var norm_p := "res://assets/models/city/nature/island_tree_01/textures/island_tree_01_nor_gl_2k.jpg"
	if ResourceLoader.exists(diff_p):
		mat.albedo_texture = load(diff_p) as Texture2D
		mat.albedo_color = Color(0.82, 0.78, 0.72)
		mat.uv1_scale = Vector3(2.0, 2.0, 1.0)
	else:
		mat.albedo_color = Color(0.32, 0.24, 0.17)
	if ResourceLoader.exists(norm_p):
		mat.normal_enabled = true
		mat.normal_texture = load(norm_p) as Texture2D
		mat.normal_scale = 1.15
	return mat


func _st_vert(st: SurfaceTool, pos: Vector3, nrm: Vector3, uv: Vector2, uv2: Vector2 = Vector2.ZERO) -> void:
	st.set_normal(nrm)
	st.set_uv(uv)
	st.set_uv2(uv2)
	st.add_vertex(pos)


func _add_tapered_branch(st: SurfaceTool, p0: Vector3, p1: Vector3, r0: float, r1: float, seg: int = 8) -> void:
	var axis: Vector3 = p1 - p0
	var length: float = axis.length()
	if length < 0.001:
		return
	var up: Vector3 = axis / length
	var ref: Vector3 = Vector3.RIGHT if absf(up.y) > 0.9 else Vector3.UP
	var tangent: Vector3 = up.cross(ref).normalized()
	var bitangent: Vector3 = tangent.cross(up).normalized()
	var v_max: float = maxf(0.5, length * 0.6)
	for i in range(seg):
		var f0: float = float(i) / float(seg)
		var f1: float = float(i + 1) / float(seg)
		var a0: float = TAU * f0
		var a1: float = TAU * f1
		var n0: Vector3 = (tangent * cos(a0) + bitangent * sin(a0)).normalized()
		var n1: Vector3 = (tangent * cos(a1) + bitangent * sin(a1)).normalized()
		var v00: Vector3 = p0 + n0 * r0
		var v01: Vector3 = p1 + n0 * r1
		var v11: Vector3 = p1 + n1 * r1
		var v10: Vector3 = p0 + n1 * r0
		var face_n: Vector3 = (n0 + n1).normalized()
		var uv00 := Vector2(f0, 0.0)
		var uv01 := Vector2(f0, v_max)
		var uv11 := Vector2(f1, v_max)
		var uv10 := Vector2(f1, 0.0)
		if (v01 - v00).cross(v11 - v00).dot(face_n) > 0.0:
			_st_vert(st, v00, n0, uv00)
			_st_vert(st, v10, n1, uv10)
			_st_vert(st, v11, n1, uv11)
			_st_vert(st, v00, n0, uv00)
			_st_vert(st, v11, n1, uv11)
			_st_vert(st, v01, n0, uv01)
		else:
			_st_vert(st, v00, n0, uv00)
			_st_vert(st, v01, n0, uv01)
			_st_vert(st, v11, n1, uv11)
			_st_vert(st, v00, n0, uv00)
			_st_vert(st, v11, n1, uv11)
			_st_vert(st, v10, n1, uv10)


func _add_foliage_cluster(st: SurfaceTool, crown_origin: Vector3, c: Vector3, radius: Vector3, card_count: int, card_size: float, seed_base: int) -> void:
	var golden_angle: float = 2.3999632
	for k in range(card_count):
		var t: float = (float(k) + 0.5) / float(card_count)
		var y_unit: float = 1.0 - 2.0 * t
		var r_ring: float = sqrt(maxf(0.0, 1.0 - y_unit * y_unit))
		var theta: float = golden_angle * float(k + seed_base)
		var radial_dir := Vector3(cos(theta) * r_ring, y_unit, sin(theta) * r_ring)
		var shell: float = 0.40 + 0.60 * fmod(float(k * 37 + seed_base * 13) * 0.6180339, 1.0)
		var pos: Vector3 = c + Vector3(radial_dir.x * radius.x, radial_dir.y * radius.y, radial_dir.z * radius.z) * shell
		var sph_n: Vector3 = pos - crown_origin
		sph_n = sph_n.normalized() if sph_n.length_squared() > 0.0001 else Vector3.UP
		var ao: float = clampf(0.42 + 0.58 * clampf((pos.y - (crown_origin.y - 2.2)) / 4.4, 0.0, 1.0) * (0.55 + 0.45 * shell), 0.38, 1.0)
		var card_seed: float = fmod(float(k * 19 + seed_base * 7) * 0.371, 1.0)
		var up_dir: Vector3 = (sph_n + Vector3(0.0, 0.55, 0.0)).normalized()
		var side_ref: Vector3 = Vector3.RIGHT if absf(up_dir.y) > 0.92 else Vector3.UP
		var right: Vector3 = up_dir.cross(side_ref).normalized()
		var fwd: Vector3 = right.cross(up_dir).normalized()
		var tilt: float = (card_seed - 0.5) * 1.25
		var card_right: Vector3 = (right * cos(tilt) + fwd * sin(tilt)).normalized() * (card_size * (0.82 + 0.36 * card_seed) * 0.5)
		var card_up: Vector3 = (up_dir * 0.8 + fwd * 0.6 * (card_seed - 0.3)).normalized() * (card_size * (0.85 + 0.30 * (1.0 - card_seed)) * 0.5)
		var uv2 := Vector2(ao, card_seed)
		var v0: Vector3 = pos - card_right - card_up
		var v1: Vector3 = pos - card_right + card_up
		var v2: Vector3 = pos + card_right + card_up
		var v3: Vector3 = pos + card_right - card_up
		_st_vert(st, v0, sph_n, Vector2(0.0, 0.0), uv2)
		_st_vert(st, v1, sph_n, Vector2(0.0, 1.0), uv2)
		_st_vert(st, v2, sph_n, Vector2(1.0, 1.0), uv2)
		_st_vert(st, v0, sph_n, Vector2(0.0, 0.0), uv2)
		_st_vert(st, v2, sph_n, Vector2(1.0, 1.0), uv2)
		_st_vert(st, v3, sph_n, Vector2(1.0, 0.0), uv2)
		if k % 2 == 0:
			var cr: Vector3 = fwd * card_right.length()
			var uv2b := Vector2(ao, fmod(card_seed + 0.53, 1.0))
			_st_vert(st, pos - cr - card_up, sph_n, Vector2(0.0, 0.0), uv2b)
			_st_vert(st, pos - cr + card_up, sph_n, Vector2(0.0, 1.0), uv2b)
			_st_vert(st, pos + cr + card_up, sph_n, Vector2(1.0, 1.0), uv2b)
			_st_vert(st, pos - cr - card_up, sph_n, Vector2(0.0, 0.0), uv2b)
			_st_vert(st, pos + cr + card_up, sph_n, Vector2(1.0, 1.0), uv2b)
			_st_vert(st, pos + cr - card_up, sph_n, Vector2(1.0, 0.0), uv2b)


func _build_budget_coastal_tree_mesh(is_jacaranda: bool) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var trunk := SurfaceTool.new()
	trunk.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Broad coastal root flare -> leaning trunk -> 5 spreading boughs
	_add_tapered_branch(trunk, Vector3(0.0, 0.0, 0.0), Vector3(0.14, 1.9, -0.08), 0.42, 0.28, 9)
	_add_tapered_branch(trunk, Vector3(0.14, 1.82, -0.08), Vector3(0.08, 4.4, 0.06), 0.28, 0.16, 8)
	_add_tapered_branch(trunk, Vector3(0.12, 2.75, -0.04), Vector3(1.95, 4.75, 0.95), 0.16, 0.07, 6)
	_add_tapered_branch(trunk, Vector3(0.10, 3.00, 0.00), Vector3(-1.85, 4.95, 0.80), 0.15, 0.065, 6)
	_add_tapered_branch(trunk, Vector3(0.09, 3.25, 0.02), Vector3(0.75, 5.20, -1.90), 0.14, 0.06, 6)
	_add_tapered_branch(trunk, Vector3(0.08, 3.45, 0.04), Vector3(-1.15, 5.45, -1.45), 0.13, 0.055, 6)
	_add_tapered_branch(trunk, Vector3(0.08, 4.25, 0.05), Vector3(0.10, 6.20, 0.12), 0.12, 0.05, 6)
	var trunk_arr: Array = trunk.commit_to_arrays()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, trunk_arr)
	mesh.surface_set_material(0, _make_bark_material())

	var leaf := SurfaceTool.new()
	leaf.begin(Mesh.PRIMITIVE_TRIANGLES)
	var crown_ctr := Vector3(0.05, 5.6, 0.0)
	var s0: int = 101 if is_jacaranda else 17
	_add_foliage_cluster(leaf, crown_ctr, Vector3(0.08, 6.35, 0.10), Vector3(2.2, 1.45, 2.2), 20, 1.85, s0)
	_add_foliage_cluster(leaf, crown_ctr, Vector3(1.90, 5.05, 0.90), Vector3(1.65, 1.15, 1.65), 14, 1.70, s0 + 19)
	_add_foliage_cluster(leaf, crown_ctr, Vector3(-1.80, 5.20, 0.78), Vector3(1.65, 1.15, 1.65), 14, 1.70, s0 + 37)
	_add_foliage_cluster(leaf, crown_ctr, Vector3(0.72, 5.45, -1.82), Vector3(1.60, 1.10, 1.60), 14, 1.65, s0 + 53)
	_add_foliage_cluster(leaf, crown_ctr, Vector3(-1.10, 5.65, -1.40), Vector3(1.50, 1.10, 1.50), 12, 1.60, s0 + 71)
	var leaf_arr: Array = leaf.commit_to_arrays()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, leaf_arr)

	var sh_path := "res://shaders/iron_bay_foliage.gdshader"
	if ResourceLoader.exists(sh_path):
		var lmat := ShaderMaterial.new()
		lmat.shader = load(sh_path) as Shader
		if is_jacaranda:
			lmat.set_shader_parameter("leaf_base_color", Color(0.36, 0.24, 0.56))
			lmat.set_shader_parameter("leaf_tip_color", Color(0.64, 0.46, 0.88))
			lmat.set_shader_parameter("backlight_color", Color(0.46, 0.30, 0.68))
		mesh.surface_set_material(1, lmat)
	else:
		var fb := StandardMaterial3D.new()
		fb.albedo_color = Color(0.52, 0.36, 0.76) if is_jacaranda else Color(0.24, 0.46, 0.22)
		fb.roughness = 0.75
		fb.cull_mode = BaseMaterial3D.CULL_DISABLED
		mesh.surface_set_material(1, fb)
	return mesh

func _build_marina_pier() -> void:
	var pier_path := "res://assets/models/city/props/modular_wooden_pier/modular_wooden_pier_2k.gltf"
	for i in range(6):
		var seg: Node3D = _try_instance(pier_path)
		if seg:
			seg.position = Vector3(-94.0 - float(i) * 8.0, 0.15, -40.0)
			seg.rotation_degrees.y = 90.0
			seg.scale = Vector3(1.6, 1.6, 1.6)
			add_child(seg)

func _compute_local_aabb(root: Node3D) -> AABB:
	# AABB in root's local space, including every node transform under it
	# (CarConcept.glb is authored Z-up; raw mesh AABBs made it 1.9x too big and ~4.6 m in the air).
	var combined := AABB()
	var has_any: bool = false
	var nodes: Array[Node] = root.find_children("*", "MeshInstance3D", true, false)
	if root is MeshInstance3D:
		nodes.push_front(root)
	for node in nodes:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi == null or mi.mesh == null or not mi.visible:
			continue
		var a: AABB = _relative_xform(root, mi) * mi.mesh.get_aabb()
		if not has_any:
			combined = a
			has_any = true
		else:
			combined = combined.merge(a)
	return combined

func _mount_vehicle_model(veh: VehicleBody3D, glb_path: String, target_len: float, paint_tint: Color) -> void:
	var model: Node3D = _try_instance(glb_path)
	if model == null:
		push_warning("IronBay: vehicle model missing: %s" % glb_path)
		return
	# one visual owner per vehicle: hide the placeholder box, drop any earlier mount
	for child in veh.get_children():
		if child is MeshInstance3D:
			(child as MeshInstance3D).visible = false
		elif str(child.name).begins_with("UpgradedBody"):
			child.queue_free()
	var holder := Node3D.new()
	holder.name = "UpgradedBody"
	veh.add_child(holder)
	holder.add_child(model)
	_apply_hero_car_materials(model, paint_tint)
	var aabb: AABB = _compute_local_aabb(model)
	if aabb.size.length() < 0.01:
		return
	if aabb.size.x > aabb.size.z * 1.15:
		model.rotation_degrees.y = 90.0
	var sc: float = target_len / maxf(maxf(aabb.size.x, aabb.size.z), 0.1)
	model.scale = Vector3(sc, sc, sc)
	var vaabb: AABB = model.transform * aabb
	# centre the body and put its lowest point (tyre contact) HERO_GROUND_OFFSET below the origin
	model.position = Vector3(-vaabb.get_center().x, -HERO_GROUND_OFFSET - vaabb.position.y, -vaabb.get_center().z)
	vaabb = model.transform * aabb
	if _fit_wheels_to_model(veh, model, sc) == 0:
		for c in veh.get_children():
			if c is VehicleWheel3D:
				var vw := c as VehicleWheel3D
				model.position.y += (vw.position.y - vw.wheel_rest_length - vw.wheel_radius) - vaabb.position.y
				vaabb = model.transform * aabb
				break
	_fit_chassis_collider(veh, vaabb)
	# settle on the road with no drop or bounce
	veh.global_position.y = HERO_GROUND_OFFSET + 0.1
	veh.linear_velocity = Vector3.ZERO
	veh.angular_velocity = Vector3.ZERO

func _tune_hero_vehicle(veh: VehicleBody3D, is_sport: bool) -> void:
	veh.collision_layer = 1
	veh.collision_mask = veh.collision_mask | 16
	veh.mass = 1350.0 if is_sport else 1850.0
	veh.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	veh.center_of_mass = Vector3(0.0, -0.35 if is_sport else -0.25, 0.0)
	for child in veh.get_children():
		if child is VehicleWheel3D:
			var w: VehicleWheel3D = child as VehicleWheel3D
			w.suspension_stiffness = 70.0 if is_sport else 50.0
			w.suspension_travel = 0.20 if is_sport else 0.30
			w.wheel_rest_length = 0.35 if is_sport else 0.45
			w.damping_compression = 0.35 if is_sport else 0.30
			w.damping_relaxation = 0.50 if is_sport else 0.45
			w.wheel_roll_influence = 0.15 if is_sport else 0.20
			if w.use_as_steering:
				w.wheel_friction_slip = 3.2 if is_sport else 2.8
			else:
				w.wheel_friction_slip = 3.0 if is_sport else 2.6
	if veh.get_node_or_null("VehicleFeel") == null:
		var vf := VehicleFeel.new()
		vf.name = "VehicleFeel"
		vf.low_speed_max_steer = 0.42 if is_sport else 0.38
		veh.add_child(vf)

func _upgrade_hero_vehicles() -> void:
	var root: Node = _scene_root()
	var sedan: VehicleBody3D = root.find_child("SedanSport01", true, false) as VehicleBody3D
	if sedan:
		_tune_hero_vehicle(sedan, true)
		_mount_vehicle_model(sedan, ASSET_CAR_CONCEPT, 4.45, Color(0.78, 0.06, 0.18, 1.0))
	var pickup: VehicleBody3D = root.find_child("PickupUtility01", true, false) as VehicleBody3D
	if pickup:
		_tune_hero_vehicle(pickup, false)
		_mount_vehicle_model(pickup, ASSET_TRUCKS[0], 4.8, Color(0.0, 0.0, 0.0, 0.0))

func _find_first_glb(dir_path: String) -> String:
	var d: DirAccess = DirAccess.open(dir_path)
	if d == null:
		return ""
	d.list_dir_begin()
	var fname: String = d.get_next()
	while not fname.is_empty():
		if fname.to_lower().ends_with(".glb") or fname.to_lower().ends_with(".gltf"):
			return dir_path.path_join(fname)
		fname = d.get_next()
	return ""

func _build_clean_humanoid(shirt_col: Color, pants_col: Color) -> Node3D:
	var root := Node3D.new()
	# a CC0 rigged GLB wins if one is ever dropped into res://assets/models/characters/
	var rigged: String = _find_first_glb("res://assets/models/characters")
	if rigged.is_empty():
		rigged = _find_first_glb("res://assets/models/characters/ual")
	if not rigged.is_empty():
		var inst: Node3D = _try_instance(rigged)
		if inst:
			root.add_child(inst)
			var a: AABB = _compute_local_aabb(inst)
			if a.size.y > 0.01:
				var s: float = 1.8 / a.size.y
				inst.scale = Vector3(s, s, s)
				inst.position = Vector3(-a.get_center().x * s, -a.position.y * s, -a.get_center().z * s)
			return root
	var skin := _flat_mat(Color(0.80, 0.62, 0.50), 0.6)
	var shirt := _flat_mat(shirt_col, 0.62)
	var pants := _flat_mat(pants_col, 0.75)
	var hair := _flat_mat(Color(0.12, 0.09, 0.07), 0.8)
	var shoe := _flat_mat(Color(0.95, 0.95, 0.93), 0.5)
	_add_part(root, "Hips", _capsule(0.17, 0.36), Vector3(0.0, 0.92, 0.0), pants, Vector3(1.15, 1.0, 0.8))
	_add_part(root, "Torso", _capsule(0.2, 0.64), Vector3(0.0, 1.2, 0.0), shirt, Vector3(1.12, 1.0, 0.78))
	_add_part(root, "Neck", _cyl(0.055, 0.12), Vector3(0.0, 1.535, 0.0), skin, Vector3.ONE)
	_add_part(root, "Head", _sphere(0.118, 0.25), Vector3(0.0, 1.67, 0.0), skin, Vector3.ONE)
	_add_part(root, "Hair", _sphere(0.124, 0.15), Vector3(0.0, 1.735, -0.01), hair, Vector3.ONE)
	for side: float in [-1.0, 1.0]:
		# pivots at hip / shoulder so player_controller's walk swing rotates from the joint
		var leg := Node3D.new()
		leg.name = "LegL" if side < 0.0 else "LegR"
		leg.position = Vector3(0.1 * side, 0.88, 0.0)
		root.add_child(leg)
		_add_part(leg, "Leg", _capsule(0.085, 0.86), Vector3(0.0, -0.43, 0.0), pants, Vector3.ONE)
		_add_part(leg, "Shoe", _box(Vector3(0.12, 0.08, 0.27)), Vector3(0.0, -0.84, 0.045), shoe, Vector3.ONE)
		var arm := Node3D.new()
		arm.name = "ArmL" if side < 0.0 else "ArmR"
		arm.position = Vector3(0.27 * side, 1.46, 0.0)
		root.add_child(arm)
		_add_part(arm, "Sleeve", _capsule(0.068, 0.3), Vector3(0.0, -0.13, 0.0), shirt, Vector3.ONE)
		_add_part(arm, "Forearm", _capsule(0.05, 0.36), Vector3(0.0, -0.4, 0.0), skin, Vector3.ONE)
		_add_part(arm, "Hand", _sphere(0.055, 0.11), Vector3(0.0, -0.6, 0.0), skin, Vector3.ONE)
	return root

func _upgrade_player_visual() -> void:
	var player: Node3D = _scene_root().find_child("Player", true, false) as Node3D
	if player == null:
		return
	if not player.is_in_group(&"player_on_foot"):
		player.add_to_group(&"player_on_foot")
	if player.get_node_or_null("IronBayHeroVisual") != null:
		return
	for child in player.get_children():
		if child is MeshInstance3D or child.name.contains("Avatar") or child.name.contains("Visual"):
			if child is Node3D:
				(child as Node3D).visible = false
	# feet at y = 0 relative to Player (capsule bottom), facing +Z like player_controller expects
	var hero := _build_clean_humanoid(Color(0.08, 0.60, 0.64), Color(0.90, 0.87, 0.78))
	hero.name = "IronBayHeroVisual"
	player.add_child(hero)

func _setup_camera_rig() -> void:
	var root: Node = _scene_root()
	var existing: Node = root.find_child("IronBayCameraRig", true, false)
	if existing:
		return
	var rig := IronBayCameraRig.new()
	rig.name = "IronBayCameraRig"
	add_child(rig)

func _make_lane(lane_name: String, pts: Array[Vector3], speed_factor: float) -> Path3D:
	var p := Path3D.new()
	p.name = lane_name
	var c := Curve3D.new()
	for pt in pts:
		c.add_point(pt)
	p.curve = c
	p.set_meta("speed_factor", speed_factor)
	return p

func _build_lane_network_and_signals() -> void:
	var net := Node3D.new()
	net.name = "LaneNetwork"
	add_child(net)

	var coast_n := _make_lane("Lane_Coast_N", [Vector3(-34.5, 0.1, 145.0), Vector3(-34.5, 0.1, -105.0)], 1.5)
	var north_e := _make_lane("Lane_North_E", [Vector3(-34.5, 0.1, -105.0), Vector3(113.5, 0.1, -105.0)], 1.1)
	var mid_s := _make_lane("Lane_Mid_S", [Vector3(113.5, 0.1, -105.0), Vector3(113.5, 0.1, 145.0)], 1.0)
	var south_w := _make_lane("Lane_South_W", [Vector3(113.5, 0.1, 145.0), Vector3(-34.5, 0.1, 145.0)], 1.1)

	var ave_n := _make_lane("Lane_Ave_N", [Vector3(39.5, 0.1, 145.0), Vector3(39.5, 0.1, -105.0)], 1.0)
	var ave_s := _make_lane("Lane_Ave_S", [Vector3(32.5, 0.1, -105.0), Vector3(32.5, 0.1, 145.0)], 1.0)
	var cross_e := _make_lane("Lane_Cross_E", [Vector3(-34.5, 0.1, 61.5), Vector3(113.5, 0.1, 61.5)], 0.95)
	var cross_w := _make_lane("Lane_Cross_W", [Vector3(113.5, 0.1, 54.5), Vector3(-34.5, 0.1, 54.5)], 0.95)

	for l in [coast_n, north_e, mid_s, south_w, ave_n, ave_s, cross_e, cross_w]:
		net.add_child(l)
		_lanes.append(l)

	coast_n.set_meta("next_lanes", [NodePath("../Lane_North_E")])
	north_e.set_meta("next_lanes", [NodePath("../Lane_Mid_S"), NodePath("../Lane_Ave_S")])
	mid_s.set_meta("next_lanes", [NodePath("../Lane_South_W")])
	south_w.set_meta("next_lanes", [NodePath("../Lane_Coast_N"), NodePath("../Lane_Ave_N")])
	ave_n.set_meta("next_lanes", [NodePath("../Lane_North_E")])
	ave_s.set_meta("next_lanes", [NodePath("../Lane_South_W")])
	cross_e.set_meta("next_lanes", [NodePath("../Lane_Mid_S")])
	cross_w.set_meta("next_lanes", [NodePath("../Lane_Coast_N")])

	var signals_root := Node3D.new()
	signals_root.name = "Signals"
	net.add_child(signals_root)
	_create_intersection_signal(signals_root, "Signal_Ave_Cross", Vector3(36.0, 0.0, 58.0))
	_create_intersection_signal(signals_root, "Signal_Ave_North", Vector3(36.0, 0.0, -16.0))

func _create_intersection_signal(parent_node: Node3D, sig_id: String, pos: Vector3) -> void:
	var sig := TrafficSignal.new()
	sig.name = sig_id
	sig.signal_id = sig_id
	sig.position = pos
	parent_node.add_child(sig)

	var pole_mat := StandardMaterial3D.new()
	pole_mat.albedo_color = Color(0.16, 0.18, 0.20)
	pole_mat.metallic = 0.6
	pole_mat.roughness = 0.4

	for dir_cfg in [[Vector3(8.5, 0.0, 8.5), "ns"], [Vector3(-8.5, 0.0, -8.5), "ew"]]:
		var p_pos: Vector3 = dir_cfg[0] as Vector3
		var axis_tag: String = str(dir_cfg[1])
		var pole := MeshInstance3D.new()
		var pm := CylinderMesh.new()
		pm.top_radius = 0.12
		pm.bottom_radius = 0.15
		pm.height = 5.6
		pole.mesh = pm
		pole.position = p_pos + Vector3(0.0, 2.8, 0.0)
		pole.material_override = pole_mat
		sig.add_child(pole)

		var mats: Dictionary = {}
		var lamp_specs: Array = [
			["red", Color(1.0, 0.12, 0.08), 5.2],
			["amber", Color(1.0, 0.72, 0.08), 4.8],
			["green", Color(0.12, 1.0, 0.34), 4.4],
		]
		for spec in lamp_specs:
			var bulb := MeshInstance3D.new()
			var bm := SphereMesh.new()
			bm.radius = 0.18
			bm.height = 0.36
			bulb.mesh = bm
			bulb.position = p_pos + Vector3(0.0, float(spec[2]), 0.0)
			var lmat := StandardMaterial3D.new()
			var col: Color = spec[1] as Color
			lmat.albedo_color = col
			lmat.emission_enabled = true
			lmat.emission = col
			lmat.emission_energy_multiplier = 0.15
			bulb.material_override = lmat
			sig.add_child(bulb)
			mats[str(spec[0])] = lmat
		if axis_tag == "ns":
			sig.ns_mats = mats
		else:
			sig.ew_mats = mats

	for z_cfg in [
		[Vector3(3.5, 1.0, 10.5), Vector3(3.6, 2.0, 6.0), true],
		[Vector3(-3.5, 1.0, -10.5), Vector3(3.6, 2.0, 6.0), true],
		[Vector3(-10.5, 1.0, 3.5), Vector3(6.0, 2.0, 3.6), false],
		[Vector3(10.5, 1.0, -3.5), Vector3(6.0, 2.0, 3.6), false],
	]:
		var area := Area3D.new()
		area.collision_layer = 8
		area.collision_mask = 0
		area.monitorable = true
		area.monitoring = false
		area.position = z_cfg[0] as Vector3
		area.set_meta("is_red", false)
		area.set_script(preload("res://systems/traffic/stop_zone.gd"))
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = z_cfg[1] as Vector3
		cs.shape = bs
		area.add_child(cs)
		sig.add_child(area)
		if bool(z_cfg[2]):
			sig.ns_zones.append(area)
		else:
			sig.ew_zones.append(area)

func _collect_traffic_models() -> Array[String]:
	var pool: Array[String] = []
	var kit_dir := "res://assets/models/vehicles/kenney_car_kit"
	var d: DirAccess = DirAccess.open(kit_dir)
	if d:
		d.list_dir_begin()
		var f: String = d.get_next()
		while not f.is_empty():
			if f.to_lower().ends_with(".glb") and not f.to_lower().contains("wheel"):
				pool.append(kit_dir.path_join(f))
			f = d.get_next()
	if pool.is_empty():
		for p in ASSET_TRUCKS:
			if ResourceLoader.exists(p):
				pool.append(p)
		if ResourceLoader.exists(ASSET_CAR_CONCEPT):
			pool.append(ASSET_CAR_CONCEPT)
	return pool

func _spawn_real_traffic() -> void:
	if _lanes.is_empty():
		return
	var traffic_root: Node3D = get_node_or_null("IronBayTraffic") as Node3D
	if traffic_root == null:
		traffic_root = Node3D.new()
		traffic_root.name = "IronBayTraffic"
		add_child(traffic_root)
	var models: Array[String] = _collect_traffic_models()
	var tints: Array[Color] = [
		Color(0.85, 0.22, 0.20, 1.0),
		Color(0.16, 0.45, 0.85, 1.0),
		Color(0.92, 0.72, 0.14, 1.0),
		Color(0.20, 0.65, 0.45, 1.0),
		Color(0.88, 0.88, 0.90, 1.0),
	]

	for i in range(_traffic_cars.size(), _traffic_count):
		var car := TrafficCar.new()
		car.name = "TrafficCar_%02d" % i
		var chassis := CollisionShape3D.new()
		chassis.name = "Chassis"
		var cbox := BoxShape3D.new()
		cbox.size = Vector3(1.9, 1.4, 4.3)
		chassis.shape = cbox
		chassis.position = Vector3(0.0, 0.75, 0.0)
		car.add_child(chassis)

		var sensor := ShapeCast3D.new()
		sensor.name = "SensorFront"
		var sbox := BoxShape3D.new()
		sbox.size = Vector3(1.7, 1.0, 0.6)
		sensor.shape = sbox
		sensor.position = Vector3(0.0, 0.8, -2.35)
		sensor.target_position = Vector3(0.0, 0.0, -10.0)
		car.add_child(sensor)

		var vis := VisibleOnScreenNotifier3D.new()
		vis.name = "OnScreen"
		car.add_child(vis)

		var eng := AudioStreamPlayer3D.new()
		eng.name = "Engine"
		eng.unit_size = 6.0
		eng.volume_db = -14.0
		if ResourceLoader.exists("res://assets/audio/vehicles/engine.ogg"):
			var est: AudioStream = load("res://assets/audio/vehicles/engine.ogg") as AudioStream
			if est is AudioStreamOggVorbis:
				(est as AudioStreamOggVorbis).loop = true
			eng.stream = est
		car.add_child(eng)

		var hrn := AudioStreamPlayer3D.new()
		hrn.name = "Horn"
		hrn.unit_size = 10.0
		if ResourceLoader.exists("res://assets/audio/vehicles/horn.wav"):
			hrn.stream = load("res://assets/audio/vehicles/horn.wav") as AudioStream
		car.add_child(hrn)

		if not models.is_empty():
			var m_inst: Node3D = _try_instance(models[i % models.size()])
			if m_inst:
				var body := Node3D.new()
				body.name = "Body"
				car.add_child(body)
				body.add_child(m_inst)
				CarMaterials.apply(m_inst, tints[i % tints.size()])
				var aabb: AABB = _compute_local_aabb(m_inst)
				var longest: float = maxf(aabb.size.x, maxf(aabb.size.z, 0.1))
				var sc: float = 4.3 / longest
				m_inst.scale = Vector3(sc, sc, sc)
				if aabb.size.x > aabb.size.z * 1.15:
					m_inst.rotation_degrees.y = -90.0
				else:
					m_inst.rotation_degrees.y = 180.0
				m_inst.position.y = -aabb.position.y * sc + 0.05

		traffic_root.add_child(car)
		var lane: Path3D = _lanes[i % _lanes.size()]
		var off: float = fmod(20.0 + float(i) * 32.0, maxf(lane.curve.get_baked_length() - 10.0, 5.0))
		car.spawn_on(lane, off)
		car.wrecked.connect(_on_traffic_wrecked)
		_traffic_cars.append(car)

func _on_traffic_wrecked(car: TrafficCar) -> void:
	if _lanes.is_empty():
		return
	var lane: Path3D = _lanes[_rng.randi_range(0, _lanes.size() - 1)]
	car.spawn_on(lane, 12.0)

func _spawn_real_pedestrians() -> void:
	var ped_root := Node3D.new()
	ped_root.name = "IronBayPedestrians"
	add_child(ped_root)

	var loops: Array[Path3D] = []
	var loop_coords: Array = [
		[Vector3(-29.0, 0.05, -78.0), Vector3(26.5, 0.05, -78.0), Vector3(26.5, 0.05, -26.0), Vector3(-29.0, 0.05, -26.0), Vector3(-29.0, 0.05, -78.0)],
		[Vector3(-29.0, 0.05, -6.0), Vector3(26.5, 0.05, -6.0), Vector3(26.5, 0.05, 48.0), Vector3(-29.0, 0.05, 48.0), Vector3(-29.0, 0.05, -6.0)],
		[Vector3(45.5, 0.05, -6.0), Vector3(100.5, 0.05, -6.0), Vector3(100.5, 0.05, 48.0), Vector3(45.5, 0.05, 48.0), Vector3(45.5, 0.05, -6.0)],
	]
	for idx in range(loop_coords.size()):
		var p := Path3D.new()
		p.name = "SidewalkLoop_%d" % idx
		p.add_to_group(&"sidewalk_path")
		var c := Curve3D.new()
		for pt in loop_coords[idx]:
			c.add_point(pt as Vector3)
		p.curve = c
		p.set_meta("half_width", 1.2)
		p.set_meta("road_side", 1.0)
		ped_root.add_child(p)
		loops.append(p)

	var outfits: Array[Color] = [
		Color(0.85, 0.34, 0.28),
		Color(0.24, 0.62, 0.82),
		Color(0.90, 0.76, 0.24),
		Color(0.32, 0.72, 0.44),
		Color(0.76, 0.38, 0.72),
	]

	for i in range(10):
		var ped := PedestrianAgent.new()
		ped.name = "Pedestrian_%02d" % i
		var col := CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = 0.28
		cap.height = 1.72
		col.shape = cap
		col.position = Vector3(0.0, 0.88, 0.0)
		ped.add_child(col)

		var danger := Area3D.new()
		danger.name = "DangerSense"
		danger.collision_layer = 0
		danger.collision_mask = 1 | 2
		var dcs := CollisionShape3D.new()
		var dsp := SphereShape3D.new()
		dsp.radius = 7.0
		dcs.shape = dsp
		danger.add_child(dcs)
		ped.add_child(danger)

		var vis := _build_clean_humanoid(outfits[i % outfits.size()], Color(0.20, 0.22, 0.28))
		vis.name = "Visual"
		ped.add_child(vis)

		ped_root.add_child(ped)
		var loop: Path3D = loops[i % loops.size()]
		ped.setup_on_path(loop, float(i) * 18.0, 1.0 if i % 2 == 0 else -1.0)
		_peds.append(ped)

func _spawn_sculpted_palm_tree(pos: Vector3, height_m: float, lean_rad: float) -> void:
	if _palm_trunk_mat == null:
		_palm_trunk_mat = _make_bark_material()
	if _palm_frond_mat == null:
		var sh_path := "res://shaders/iron_bay_palm_frond.gdshader"
		if ResourceLoader.exists(sh_path):
			var fm := ShaderMaterial.new()
			fm.shader = load(sh_path) as Shader
			_palm_frond_mat = fm
		else:
			var fb := StandardMaterial3D.new()
			fb.albedo_color = Color(0.18, 0.50, 0.20)
			fb.roughness = 0.55
			fb.cull_mode = BaseMaterial3D.CULL_DISABLED
			_palm_frond_mat = fb

	var mesh := ArrayMesh.new()
	var trunk := SurfaceTool.new()
	trunk.begin(Mesh.PRIMITIVE_TRIANGLES)

	var segs: int = 8
	var seg_h: float = height_m / float(segs)
	var cur_pos := Vector3.ZERO
	var cur_pitch: float = 0.0
	for s in range(segs):
		var t0: float = float(s) / float(segs)
		var t1: float = float(s + 1) / float(segs)
		cur_pitch += lean_rad / float(segs)
		var next_pos: Vector3 = cur_pos + Vector3(0.0, cos(cur_pitch) * seg_h, sin(cur_pitch) * seg_h)
		var r0: float = lerpf(0.30, 0.13, t0)
		var r1: float = lerpf(0.30, 0.13, t1) * (1.06 if (s % 2 == 0) else 0.98)
		_add_tapered_branch(trunk, cur_pos, next_pos, r0, r1, 8)
		cur_pos = next_pos
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, trunk.commit_to_arrays())
	mesh.surface_set_material(0, _palm_trunk_mat)

	var fronds := SurfaceTool.new()
	fronds.begin(Mesh.PRIMITIVE_TRIANGLES)
	var frond_count: int = 11
	var span_segs: int = 5
	for f in range(frond_count):
		var yaw: float = (TAU * float(f) / float(frond_count)) + _rng.randf_range(-0.18, 0.18)
		var upper_tier: bool = (f % 3 == 0)
		var frond_len: float = _rng.randf_range(2.6, 3.35) if not upper_tier else _rng.randf_range(2.0, 2.55)
		var half_w: float = _rng.randf_range(0.58, 0.76)
		var lift: float = _rng.randf_range(0.75, 1.15) if upper_tier else _rng.randf_range(0.32, 0.65)
		var droop: float = _rng.randf_range(0.75, 1.15) if upper_tier else _rng.randf_range(1.25, 1.75)
		var f_seed: float = fmod(float(f) * 0.317 + pos.x * 0.07 + pos.z * 0.05, 1.0)
		var dir_xz := Vector3(sin(yaw), 0.0, cos(yaw))
		var side_xz := Vector3(cos(yaw), 0.0, -sin(yaw))
		for k in range(span_segs):
			var v0: float = float(k) / float(span_segs)
			var v1: float = float(k + 1) / float(span_segs)
			var c0: Vector3 = cur_pos + dir_xz * (frond_len * v0) + Vector3(0.0, lift * sin(v0 * PI * 0.72) - droop * v0 * v0, 0.0)
			var c1: Vector3 = cur_pos + dir_xz * (frond_len * v1) + Vector3(0.0, lift * sin(v1 * PI * 0.72) - droop * v1 * v1, 0.0)
			# Subtle V-fold along central spine for realistic palm frond depth
			var fold0: float = -0.10 * sin(v0 * PI)
			var fold1: float = -0.10 * sin(v1 * PI)
			var n_up: Vector3 = (Vector3.UP + dir_xz * (0.25 + 0.45 * v0)).normalized()
			var uv2 := Vector2(f_seed, 0.0)
			var l0: Vector3 = c0 - side_xz * half_w + Vector3(0.0, fold0, 0.0)
			var r0: Vector3 = c0 + side_xz * half_w + Vector3(0.0, fold0, 0.0)
			var l1: Vector3 = c1 - side_xz * half_w + Vector3(0.0, fold1, 0.0)
			var r1: Vector3 = c1 + side_xz * half_w + Vector3(0.0, fold1, 0.0)
			# Left half of V-folded frond
			_st_vert(fronds, l0, n_up, Vector2(0.0, v0), uv2)
			_st_vert(fronds, l1, n_up, Vector2(0.0, v1), uv2)
			_st_vert(fronds, c1, n_up, Vector2(0.5, v1), uv2)
			_st_vert(fronds, l0, n_up, Vector2(0.0, v0), uv2)
			_st_vert(fronds, c1, n_up, Vector2(0.5, v1), uv2)
			_st_vert(fronds, c0, n_up, Vector2(0.5, v0), uv2)
			# Right half of V-folded frond
			_st_vert(fronds, c0, n_up, Vector2(0.5, v0), uv2)
			_st_vert(fronds, c1, n_up, Vector2(0.5, v1), uv2)
			_st_vert(fronds, r1, n_up, Vector2(1.0, v1), uv2)
			_st_vert(fronds, c0, n_up, Vector2(0.5, v0), uv2)
			_st_vert(fronds, r1, n_up, Vector2(1.0, v1), uv2)
			_st_vert(fronds, r0, n_up, Vector2(1.0, v0), uv2)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, fronds.commit_to_arrays())
	mesh.surface_set_material(1, _palm_frond_mat)

	var palm := MeshInstance3D.new()
	palm.name = "CoastalPalm"
	palm.mesh = mesh
	palm.position = pos
	palm.rotation_degrees.y = _rng.randf_range(0.0, 360.0)
	palm.visibility_range_end = 220.0
	palm.visibility_range_end_margin = 20.0
	add_child(palm)

# =====================================================================
# Visual pipeline fixes (Dec 2026)
# =====================================================================

func _scene_root() -> Node:
	# WorldBeautifier lives under Systems; every lookup must start at the scene root.
	if owner != null:
		return owner
	var n: Node = self
	while n.get_parent() != null and n.get_parent() != get_tree().root:
		n = n.get_parent()
	return n

func _relative_xform(root: Node3D, node: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var n: Node = node
	while n != null and n != root:
		if n is Node3D:
			xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf

func _add_box_shape(body: StaticBody3D, size: Vector3, pos: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	cs.position = pos
	body.add_child(cs)

func _fix_legacy_district() -> void:
	var district: Node = _scene_root().get_node_or_null("District")
	if district == null:
		return
	# raw blockout placeholders: hidden + collision off (nodes kept, scene untouched)
	for n in ["BlockoutTowerNorth", "BlockoutTowerSouth", "HarborWarehouse", "DockWarehouse"]:
		var body: Node = district.get_node_or_null(n)
		if body == null:
			continue
		for c in body.get_children():
			if c is CollisionShape3D:
				(c as CollisionShape3D).disabled = true
		if body is Node3D:
			(body as Node3D).visible = false
	# flat legacy water box sat over the shader ocean
	var legacy_water := district.get_node_or_null("IronBayWater") as Node3D
	if legacy_water:
		legacy_water.visible = false
	# wet asphalt on the original boulevard + cross street
	for rn in ["RoadNorthSouth", "RoadEastWest"]:
		var r := district.get_node_or_null(rn) as MeshInstance3D
		if r and _road_mat:
			r.material_override = _road_mat
			r.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var cross_street := district.get_node_or_null("RoadEastWest") as MeshInstance3D
	if cross_street:
		var cs_mesh := BoxMesh.new()
		cs_mesh.size = Vector3(160.0 - LAND_WEST_EDGE, 0.08, 14.0)
		cross_street.mesh = cs_mesh
		cross_street.position.x = (160.0 + LAND_WEST_EDGE) * 0.5
	# 640 m ground slab (top y = 0) buried the beach + ocean: trim it to the land
	var ground := district.get_node_or_null("Ground") as StaticBody3D
	if ground:
		var land_w: float = 320.0 - LAND_WEST_EDGE
		var land_cx: float = (320.0 + LAND_WEST_EDGE) * 0.5
		var gcs := ground.get_node_or_null("CollisionShape3D") as CollisionShape3D
		if gcs:
			var gs := BoxShape3D.new()
			gs.size = Vector3(land_w, 2.0, 640.0)
			gcs.shape = gs
			gcs.position = Vector3(land_cx, 0.0, 0.0)
		var gmi := ground.get_node_or_null("MeshInstance3D") as MeshInstance3D
		if gmi:
			var gm := BoxMesh.new()
			gm.size = Vector3(land_w, 2.0, 640.0)
			gmi.mesh = gm
			gmi.position = Vector3(land_cx, 0.0, 0.0)
			gmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if _walk_mat:
				gmi.material_override = _walk_mat
	# beach + seabed collision now that the slab no longer covers them
	var coast := StaticBody3D.new()
	coast.name = "CoastColliders"
	coast.collision_layer = 1
	coast.collision_mask = 0
	add_child(coast)
	_add_box_shape(coast, Vector3(58.0, 1.0, 560.0), Vector3(-76.0, -0.52, 20.0))
	_add_box_shape(coast, Vector3(420.0, 1.0, 600.0), Vector3(-315.0, -4.5, 20.0))

func _subtract_rect(r: Rect2, k: Rect2) -> Array[Rect2]:
	var out: Array[Rect2] = []
	if not r.intersects(k):
		out.append(r)
		return out
	if k.position.x > r.position.x:
		out.append(Rect2(r.position.x, r.position.y, k.position.x - r.position.x, r.size.y))
	if k.end.x < r.end.x:
		out.append(Rect2(k.end.x, r.position.y, r.end.x - k.end.x, r.size.y))
	var mx0: float = maxf(r.position.x, k.position.x)
	var mx1: float = minf(r.end.x, k.end.x)
	if k.position.y > r.position.y:
		out.append(Rect2(mx0, r.position.y, mx1 - mx0, k.position.y - r.position.y))
	if k.end.y < r.end.y:
		out.append(Rect2(mx0, k.end.y, mx1 - mx0, r.end.y - k.end.y))
	return out

func _split_into_lots(r: Rect2, alley: float) -> Array[Rect2]:
	var out: Array[Rect2] = []
	var nx: int = maxi(1, int(round(r.size.x / 26.0)))
	var nz: int = maxi(1, int(round(r.size.y / 26.0)))
	var lw: float = (r.size.x - alley * float(nx - 1)) / float(nx)
	var ld: float = (r.size.y - alley * float(nz - 1)) / float(nz)
	for i in range(nx):
		for j in range(nz):
			out.append(Rect2(r.position.x + float(i) * (lw + alley), r.position.y + float(j) * (ld + alley), lw, ld))
	return out

func _init_city_materials() -> void:
	if _deco_mat != null:
		return
	_deco_mat = ShaderMaterial.new()
	if ResourceLoader.exists(DECO_SHADER):
		_deco_mat.shader = load(DECO_SHADER) as Shader
	else:
		push_warning("IronBay: missing %s" % DECO_SHADER)
	var tex_params: Dictionary = {"plaster_albedo": "diff_2k.jpg", "plaster_normal": "nor_gl_2k.jpg", "plaster_arm": "arm_2k.jpg"}
	for p in tex_params:
		var path: String = PLASTER_TEX + str(tex_params[p])
		if ResourceLoader.exists(path):
			_deco_mat.set_shader_parameter(str(p), load(path))
	_deco_mat.set_shader_parameter("night_glow", 0.18)

	_trim_mat = StandardMaterial3D.new()
	_trim_mat.albedo_color = Color(0.97, 0.95, 0.90)
	_trim_mat.roughness = 0.68
	_trim_mat.uv1_triplanar = true
	_trim_mat.uv1_world_triplanar = true
	_trim_mat.uv1_scale = Vector3(0.4, 0.4, 0.4)
	if ResourceLoader.exists(TRIM_TEX + "diff_2k.jpg"):
		_trim_mat.albedo_texture = load(TRIM_TEX + "diff_2k.jpg") as Texture2D
	if ResourceLoader.exists(TRIM_TEX + "nor_gl_2k.jpg"):
		_trim_mat.normal_enabled = true
		_trim_mat.normal_texture = load(TRIM_TEX + "nor_gl_2k.jpg") as Texture2D

	_neon_mats.clear()
	for nc in NEON_COLORS:
		var col: Color = nc
		var nm := StandardMaterial3D.new()
		nm.albedo_color = Color(col.r * 0.35, col.g * 0.35, col.b * 0.35)
		nm.emission_enabled = true
		nm.emission = col
		nm.emission_energy_multiplier = 5.0
		nm.roughness = 0.4
		_neon_mats.append(nm)

func _nearest_road_face(c: Vector2) -> Vector3:
	var best_x: float = INF
	var dir_x: float = 1.0
	for rx in NS_ROAD_XS:
		var dx: float = float(rx) - c.x
		if absf(dx) < best_x:
			best_x = absf(dx)
			dir_x = signf(dx)
	var best_z: float = INF
	var dir_z: float = 1.0
	for rz in EW_ROAD_ZS:
		var dz: float = float(rz) - c.y
		if absf(dz) < best_z:
			best_z = absf(dz)
			dir_z = signf(dz)
	if best_x < best_z:
		return Vector3(dir_x, 0.0, 0.0)
	return Vector3(0.0, 0.0, dir_z)

static func _safe_set_instance_shader_param(node: GeometryInstance3D, param: StringName, value: Variant) -> bool:
	if node == null or not is_instance_valid(node):
		return false
	var mat: Material = node.material_override
	if mat == null and node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null and mi.mesh.get_surface_count() > 0:
			mat = mi.mesh.surface_get_material(0)
	if mat == null:
		return false
	node.set_instance_shader_parameter(param, value)
	return true

func _spawn_deco_building(parent: Node3D, lot: Rect2, idx: int) -> void:
	var c: Vector2 = lot.get_center()
	var w: float = lot.size.x - _rng.randf_range(0.0, 1.2)
	var d: float = lot.size.y - _rng.randf_range(0.0, 1.2)
	var holder := Node3D.new()
	holder.name = "DecoBldg_%02d" % idx
	holder.position = Vector3(c.x, 0.0, c.y)
	parent.add_child(holder)

	var roll: float = _rng.randf()
	var floors: int = _rng.randi_range(2, 3)
	if roll > 0.8:
		floors = _rng.randi_range(10, 14)
	elif roll > 0.35:
		floors = _rng.randi_range(5, 8)
	var split: Array[int] = [floors]
	var insets: Array[float] = [0.0]
	if floors >= 10:
		var f2: int = maxi(2, int(round(float(floors) * 0.3)))
		split = [floors - f2 - 2, f2, 2]
		insets = [0.0, 2.2, 4.4]
	elif floors >= 5:
		split = [floors - 2, 2]
		insets = [0.0, 2.0]

	var tint: Color = PASTELS[_rng.randi() % PASTELS.size()]
	var accent: Color = ACCENTS[_rng.randi() % ACCENTS.size()]
	var glow: Color = Color(1.0, 0.80, 0.55) if _rng.randf() < 0.7 else Color(0.60, 0.88, 1.0)
	var base_h: float = 0.0
	var top_w: float = w
	var top_d: float = d
	for t in range(split.size()):
		var tw: float = w - 2.0 * insets[t]
		var td: float = d - 2.0 * insets[t]
		if tw < 6.0 or td < 6.0:
			break
		var th: float = float(split[t]) * FLOOR_H + PARAPET_H
		if t == 0:
			th += GROUND_FLOOR_H
		var tier := MeshInstance3D.new()
		tier.name = "Tier%d" % t
		var bm := BoxMesh.new()
		bm.size = Vector3(tw, th, td)
		tier.mesh = bm
		tier.material_override = _deco_mat
		tier.position = Vector3(0.0, base_h + th * 0.5, 0.0)
		holder.add_child(tier)
		_safe_set_instance_shader_param(tier, &"wall_tint", tint)
		_safe_set_instance_shader_param(tier, &"accent_tint", accent)
		_safe_set_instance_shader_param(tier, &"glow_tint", glow)
		_safe_set_instance_shader_param(tier, &"bsize", Vector3(tw, th, td))
		_safe_set_instance_shader_param(tier, &"tier_base", base_h)
		_safe_set_instance_shader_param(tier, &"seed", float(idx * 7 + t))
		_add_box_shape(_city_colliders, Vector3(tw, th, td), holder.position + tier.position)
		# cornice wraps the parapet top; the next setback tier sits on it (nothing floats)
		var ledge := MeshInstance3D.new()
		ledge.name = "Cornice%d" % t
		var lm := BoxMesh.new()
		lm.size = Vector3(tw + 0.5, 0.34, td + 0.5)
		ledge.mesh = lm
		ledge.material_override = _trim_mat
		ledge.position = Vector3(0.0, base_h + th - 0.17, 0.0)
		holder.add_child(ledge)
		base_h += th
		top_w = tw
		top_d = td

	if floors >= 5 or idx % 2 == 0:
		var crown := MeshInstance3D.new()
		crown.name = "NeonCrown"
		var cm := BoxMesh.new()
		cm.size = Vector3(top_w + 0.62, 0.16, top_d + 0.62)
		crown.mesh = cm
		crown.material_override = _neon_mats[idx % _neon_mats.size()]
		crown.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		crown.position = Vector3(0.0, base_h - 0.42, 0.0)
		holder.add_child(crown)
	if floors >= 10:
		var spire := MeshInstance3D.new()
		spire.name = "Spire"
		var sm := BoxMesh.new()
		sm.size = Vector3(1.4, 6.0, 1.4)
		spire.mesh = sm
		spire.material_override = _trim_mat
		spire.position = Vector3(0.0, base_h + 3.0, 0.0)
		holder.add_child(spire)
		var tip := MeshInstance3D.new()
		tip.name = "SpireNeon"
		var tm := BoxMesh.new()
		tm.size = Vector3(0.55, 2.4, 0.55)
		tip.mesh = tm
		tip.material_override = _neon_mats[(idx + 2) % _neon_mats.size()]
		tip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		tip.position = Vector3(0.0, base_h + 7.2, 0.0)
		holder.add_child(tip)
	if idx % 3 != 2:
		var face: Vector3 = _nearest_road_face(c)
		var shop_sign := MeshInstance3D.new()
		shop_sign.name = "StreetNeon"
		var sgm := BoxMesh.new()
		var sy: float = GROUND_FLOOR_H - 0.55
		if absf(face.x) > 0.5:
			sgm.size = Vector3(0.18, 0.8, d * 0.5)
			shop_sign.position = Vector3(face.x * (w * 0.5 + 0.09), sy, 0.0)
		else:
			sgm.size = Vector3(w * 0.5, 0.8, 0.18)
			shop_sign.position = Vector3(0.0, sy, face.z * (d * 0.5 + 0.09))
		shop_sign.mesh = sgm
		shop_sign.material_override = _neon_mats[(idx + 1) % _neon_mats.size()]
		shop_sign.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(shop_sign)

func _fit_wheels_to_model(veh: VehicleBody3D, model: Node3D, sc: float) -> int:
	# Move each VehicleWheel3D onto the model's wheel, size it, and hand the model's wheel mesh
	# to the physics wheel so it spins, steers and rides the suspension on the road.
	var model_wheels: Array[Node3D] = []
	for n in model.find_children("*", "Node3D", true, false):
		var nm: String = str(n.name).to_lower()
		if not nm.begins_with("wheel"):
			continue
		if nm.contains("rim") or nm.contains("brake") or nm.contains("disc") or nm.contains("hub"):
			continue
		if nm.contains("front") or nm.contains("back") or nm.contains("rear"):
			model_wheels.append(n as Node3D)
	# keep only top-level wheel nodes (a tyre nested inside a wheel node is carried along)
	var roots_only: Array[Node3D] = []
	for mw in model_wheels:
		var nested: bool = false
		var pnode: Node = mw.get_parent()
		while pnode != null and pnode != model:
			if pnode in model_wheels:
				nested = true
				break
			pnode = pnode.get_parent()
		if not nested:
			roots_only.append(mw)
	model_wheels = roots_only
	var phys_wheels: Array[VehicleWheel3D] = []
	for c in veh.get_children():
		if c is VehicleWheel3D:
			phys_wheels.append(c as VehicleWheel3D)
	if model_wheels.size() < 4 or phys_wheels.is_empty():
		return 0
	var fitted: int = 0
	for vw in phys_wheels:
		var best: Node3D = null
		var best_center := Vector3.ZERO
		var best_local := Vector3.ZERO
		var best_radius: float = 0.0
		var best_d: float = INF
		for mw in model_wheels:
			var wa: AABB = _compute_local_aabb(mw)
			if wa.size.length() < 0.001:
				continue
			var local_c: Vector3 = wa.get_center()
			var center: Vector3 = model.transform * (_relative_xform(model, mw) * local_c)
			if signf(center.x) != signf(vw.position.x) or signf(center.z) != signf(vw.position.z):
				continue
			var dd: float = Vector2(center.x - vw.position.x, center.z - vw.position.z).length()
			if dd < best_d:
				best_d = dd
				best = mw
				best_center = center
				best_local = local_c
				best_radius = maxf(wa.size.y, wa.size.z) * 0.5 * sc
		if best == null:
			continue
		model_wheels.erase(best)
		vw.position = Vector3(best_center.x, best_center.y + vw.wheel_rest_length, best_center.z)
		vw.wheel_radius = best_radius
		best.get_parent().remove_child(best)
		vw.add_child(best)
		var b := Basis().scaled(Vector3(sc, sc, sc))
		best.transform = Transform3D(b, -(b * best_local))
		# VehicleWheel3D latches its mount point on ENTER_TREE: re-enter so physics uses the new spot
		veh.remove_child(vw)
		veh.add_child(vw)
		fitted += 1
	return fitted

func _fit_chassis_collider(veh: VehicleBody3D, vaabb: AABB) -> void:
	var cs := veh.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if cs == null:
		return
	var bottom: float = vaabb.position.y + 0.32
	var top: float = vaabb.end.y
	var box := BoxShape3D.new()
	box.size = Vector3(vaabb.size.x * 0.88, maxf(top - bottom, 0.4), vaabb.size.z * 0.96)
	cs.shape = box
	cs.position = Vector3(vaabb.get_center().x, (top + bottom) * 0.5, vaabb.get_center().z)

func _apply_hero_car_materials(root: Node, paint_tint: Color) -> void:
	# shared, cached materials: metallic clear-coat paint, dark glass, rubber, chrome, lit lamps
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var node_name: String = str(mi.name).to_lower()
		if node_name.contains("khronos") or node_name.contains("logo"):
			mi.visible = false
			continue
		var in_wheel: bool = node_name.contains("wheel") or node_name.contains("tire") or str(mi.get_parent().name).to_lower().begins_with("wheel")
		for s in range(mi.mesh.get_surface_count()):
			var src: Material = mi.get_active_material(s)
			if not (src is BaseMaterial3D):
				continue
			var kind: String = _car_part_kind(str(src.resource_name).to_lower(), in_wheel)
			var key: String = "%d|%s|%s" % [src.get_instance_id(), kind, paint_tint.to_html()]
			var m: BaseMaterial3D = _car_mat_cache.get(key) as BaseMaterial3D
			if m == null:
				m = (src as BaseMaterial3D).duplicate() as BaseMaterial3D
				_style_car_material(m, kind, paint_tint)
				_car_mat_cache[key] = m
			mi.set_surface_override_material(s, m)
			if kind == "glass":
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _car_part_kind(mat_name: String, in_wheel: bool) -> String:
	if mat_name.contains("glass") or mat_name.contains("window") or mat_name.contains("windshield"):
		return "glass"
	if mat_name.contains("headlight") or mat_name.contains("frontlight"):
		return "headlight"
	if mat_name.contains("brakelight") or mat_name.contains("taillight") or mat_name.contains("rearlight"):
		return "taillight"
	if mat_name.contains("signal"):
		return "signal"
	if mat_name.contains("tire") or mat_name.contains("rubber"):
		return "tire"
	if mat_name.contains("rim") or mat_name.contains("disc") or mat_name.contains("brake") or mat_name.contains("hardware") or mat_name.contains("mirror"):
		return "chrome"
	if mat_name.contains("interior") or mat_name.contains("floormat") or mat_name.contains("dashboard") or mat_name.contains("mechanical"):
		return "interior"
	if mat_name.contains("colormap"):
		return "palette"
	if in_wheel:
		return "tire"
	if mat_name.contains("paint 2") or mat_name.contains("paint2"):
		return "paint2"
	if mat_name.contains("paint") or mat_name.contains("body"):
		return "paint"
	return "trim"

func _style_car_material(m: BaseMaterial3D, kind: String, paint_tint: Color) -> void:
	match kind:
		"glass":
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.albedo_texture = null
			m.albedo_color = Color(0.02, 0.03, 0.04, 0.78)
			m.metallic = 0.1
			m.roughness = 0.04
			m.metallic_specular = 0.9
		"headlight":
			m.emission_enabled = true
			m.emission = Color(1.0, 0.95, 0.82)
			m.emission_energy_multiplier = 3.0
		"taillight":
			m.emission_enabled = true
			m.emission = Color(1.0, 0.08, 0.06)
			m.emission_energy_multiplier = 2.4
		"signal":
			m.emission_enabled = true
			m.emission = Color(1.0, 0.55, 0.05)
			m.emission_energy_multiplier = 1.2
		"tire":
			m.metallic = 0.0
			m.roughness = 0.92
			m.clearcoat_enabled = false
			if m.albedo_texture == null:
				m.albedo_color = Color(0.05, 0.05, 0.055)
		"chrome":
			m.metallic = 0.95
			m.roughness = 0.16
		"interior":
			m.metallic = 0.0
			m.roughness = maxf(m.roughness, 0.6)
		"paint":
			# glossy clear-coated paint: pale finishes read as pearl, dark/saturated ones as metallic flake
			var pc: Color = paint_tint if paint_tint.a > 0.05 else m.albedo_color
			m.albedo_color = Color(pc.r, pc.g, pc.b, 1.0)
			m.metallic = 0.25 if pc.get_luminance() > 0.6 else 0.6
			m.roughness = 0.22
			m.clearcoat_enabled = true
			m.clearcoat = 1.0
			m.clearcoat_roughness = 0.02
		"paint2":
			# secondary panels (roof, sills, mirror caps) in gloss black for a two-tone supercar look
			m.albedo_color = Color(0.018, 0.019, 0.022)
			m.metallic = 0.55
			m.roughness = 0.18
			m.clearcoat_enabled = true
			m.clearcoat = 1.0
			m.clearcoat_roughness = 0.02
		"palette":
			# Kenney models: colours come from the colormap atlas (was missing -> plain white trucks)
			if m.albedo_texture == null:
				m.albedo_texture = CarMaterials.kenney_colormap()
			m.albedo_color = Color.WHITE
			m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
			m.metallic = 0.15
			m.roughness = 0.42
			m.clearcoat_enabled = true
			m.clearcoat = 0.6
			m.clearcoat_roughness = 0.08
		_:
			m.roughness = minf(m.roughness, 0.55)

func _flat_mat(col: Color, rough: float) -> StandardMaterial3D:
	var key: String = "%s_%.2f" % [col.to_html(), rough]
	if _flat_mat_cache.has(key):
		return _flat_mat_cache[key] as StandardMaterial3D
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	_flat_mat_cache[key] = m
	return m

func _capsule(r: float, h: float) -> CapsuleMesh:
	var m := CapsuleMesh.new()
	m.radius = r
	m.height = h
	return m

func _cyl(r: float, h: float) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = r
	m.bottom_radius = r
	m.height = h
	return m

func _sphere(r: float, h: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = h
	return m

func _box(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m

func _add_part(parent: Node3D, part_name: String, mesh: Mesh, pos: Vector3, mat: Material, scl: Vector3) -> void:
	var mi := MeshInstance3D.new()
	mi.name = part_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.scale = scl
	parent.add_child(mi)

func _min_dist(v: float, arr: Array) -> float:
	var best: float = INF
	for a in arr:
		best = minf(best, absf(v - float(a)))
	return best

func _build_palms() -> void:
	# ~110 palms in ONE MultiMesh (2 draw calls) + one static body of trunk colliders
	var spots: Array[Vector3] = []
	var avoid_z: Array = EW_ROAD_ZS.duplicate()
	avoid_z.append_array([-105.0, 145.0])   # traffic lanes with no road mesh
	var z: float = -200.0
	while z <= 240.0:
		if _min_dist(z, avoid_z) > 11.0:
			spots.append(Vector3(-9.3, 0.0, z))
			spots.append(Vector3(9.3, 0.0, z))
		z += 16.0
	var x: float = -30.0
	while x <= 155.0:
		if _min_dist(x, NS_ROAD_XS) > 11.0:
			spots.append(Vector3(x, 0.0, 9.3))
		x += 16.0
	z = -200.0
	while z <= 240.0:
		if absf(z + 40.0) > 7.0:
			spots.append(Vector3(-50.5, -0.1, z))
		z += 14.0
	var placed: int = 0
	var tries: int = 0
	while placed < 26 and tries < 400:
		tries += 1
		var p := Vector3(_rng.randf_range(-100.0, -60.0), -0.15, _rng.randf_range(-200.0, 240.0))
		if Vector2(p.x + 85.0, p.z - 190.0).length() < 12.0 or absf(p.z + 40.0) < 7.0:
			continue
		if p.z > 174.0 and p.z < 206.0:
			continue
		var ok: bool = true
		for q in spots:
			if q.distance_to(p) < 6.0:
				ok = false
				break
		if ok:
			spots.append(p)
			placed += 1

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _make_palm_mesh()
	mm.instance_count = spots.size()
	var colliders := StaticBody3D.new()
	colliders.name = "PalmColliders"
	colliders.collision_layer = 1
	colliders.collision_mask = 0
	add_child(colliders)
	var trunk_shape := CylinderShape3D.new()
	trunk_shape.radius = 0.3
	trunk_shape.height = 4.0
	for i in range(spots.size()):
		var s: float = _rng.randf_range(0.85, 1.2)
		var b := Basis(Vector3.UP, _rng.randf_range(0.0, TAU)).scaled(Vector3(s, s, s))
		mm.set_instance_transform(i, Transform3D(b, spots[i]))
		var cs := CollisionShape3D.new()
		cs.shape = trunk_shape
		cs.position = spots[i] + Vector3(0.0, 2.0, 0.0)
		colliders.add_child(cs)
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "IronBayPalms"
	mmi.multimesh = mm
	add_child(mmi)

func _make_palm_mesh() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var trunk_h: float = 7.2
	var lean: float = 0.9
	var segs: int = 9
	var sides: int = 8
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for s in range(segs + 1):
		var t: float = float(s) / float(segs)
		var c := Vector3(0.0, t * trunk_h, lean * t * t)
		var r: float = lerpf(0.27, 0.14, t)
		var ring: float = 0.82 if s % 2 == 0 else 1.0
		for k in range(sides + 1):
			var a: float = TAU * float(k) / float(sides)
			var dir := Vector3(cos(a), 0.0, sin(a))
			st.set_color(Color(0.50 * ring, 0.39 * ring, 0.28 * ring))
			st.set_normal(dir)
			st.set_uv(Vector2(float(k) / float(sides), t * 4.0))
			st.add_vertex(c + dir * r)
	var row: int = sides + 1
	for s in range(segs):
		for k in range(sides):
			var i0: int = s * row + k
			var i1: int = i0 + 1
			var i2: int = i0 + row
			var i3: int = i2 + 1
			st.add_index(i0)
			st.add_index(i1)
			st.add_index(i2)
			st.add_index(i1)
			st.add_index(i3)
			st.add_index(i2)
	var trunk_mat := StandardMaterial3D.new()
	trunk_mat.vertex_color_use_as_albedo = true
	trunk_mat.roughness = 0.9
	st.set_material(trunk_mat)
	st.commit(mesh)

	var fst := SurfaceTool.new()
	fst.begin(Mesh.PRIMITIVE_TRIANGLES)
	var crown_top := Vector3(0.0, trunk_h, lean)
	var fronds: int = 11
	var fsegs: int = 6
	for f in range(fronds):
		var yaw: float = TAU * float(f) / float(fronds) + sin(float(f) * 12.9898) * 0.25
		var hdir := Vector3(sin(yaw), 0.0, cos(yaw))
		var side := Vector3(cos(yaw), 0.0, -sin(yaw))
		var flen: float = 3.4 + 0.5 * sin(float(f) * 3.7)
		var lift: float = 0.55 + 0.25 * cos(float(f) * 5.3)
		var base_index: int = f * (fsegs + 1) * 3
		for s in range(fsegs + 1):
			var u: float = float(s) / float(fsegs)
			var p: Vector3 = crown_top + hdir * (flen * u) + Vector3.UP * (flen * (lift * u - 0.95 * u * u))
			var fw: float = 0.62 * (1.0 - u) + 0.04
			var shade: float = lerpf(0.75, 1.1, u)
			for k in range(3):
				var off: float = float(k - 1)
				fst.set_color(Color(0.20 * shade, 0.52 * shade, 0.20 * shade))
				fst.set_normal((Vector3.UP + hdir * 0.2).normalized())
				fst.set_uv(Vector2(off * 0.5 + 0.5, u))
				fst.add_vertex(p + side * (off * fw * 0.5) + Vector3.UP * ((1.0 - absf(off)) * 0.07 * (1.0 - u)))
		for s in range(fsegs):
			for k in range(2):
				var a0: int = base_index + s * 3 + k
				var a1: int = a0 + 1
				var b0: int = a0 + 3
				var b1: int = b0 + 1
				fst.add_index(a0)
				fst.add_index(b0)
				fst.add_index(a1)
				fst.add_index(a1)
				fst.add_index(b0)
				fst.add_index(b1)
	var frond_mat := StandardMaterial3D.new()
	frond_mat.vertex_color_use_as_albedo = true
	frond_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	frond_mat.roughness = 0.6
	frond_mat.backlight_enabled = true
	frond_mat.backlight = Color(0.30, 0.42, 0.12)
	fst.set_material(frond_mat)
	fst.commit(mesh)
	return mesh

# =====================================================================
# Test-run pass (Dec 11 2026)
# =====================================================================

func _build_traffic_loop_roads() -> void:
	# Lane_North_E (z = -105) and Lane_South_W (z = 145) had no road mesh, so traffic drove on bare slab.
	# Same wet asphalt + double yellow centre line as the rest of the grid.
	var stripe_mat := StandardMaterial3D.new()
	stripe_mat.albedo_color = Color(0.92, 0.78, 0.24)
	stripe_mat.roughness = 0.65
	for rz: float in [-105.0, 145.0]:
		var rm := MeshInstance3D.new()
		rm.name = "LoopRoad_%d" % int(rz)
		var bm := BoxMesh.new()
		bm.size = Vector3(162.0, 0.04, 14.0)
		rm.mesh = bm
		rm.position = Vector3(36.0, 0.02, rz)
		rm.material_override = _road_mat
		rm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(rm)
		for sz: float in [-0.18, 0.18]:
			var st := MeshInstance3D.new()
			var sm := BoxMesh.new()
			sm.size = Vector3(158.0, 0.015, 0.14)
			st.mesh = sm
			st.position = Vector3(36.0, 0.045, rz + sz)
			st.material_override = stripe_mat
			st.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(st)

func _build_coastal_drop_access() -> void:
	# m01 CoastalDropZone (-85, 0.5, 190) is on dry beach past the end of the x = -38 coast road.
	# Give it a paved causeway (flush with the land slab, y = 0), curbs, a deco arch and a lit plaza
	# with a seawall so the delivery reads as a destination and nobody drives into the sea.
	var holder := Node3D.new()
	holder.name = "CoastalDropAccess"
	add_child(holder)
	var body := StaticBody3D.new()
	body.name = "CoastalDropAccessColliders"
	body.collision_layer = 1
	body.collision_mask = 0
	holder.add_child(body)
	var road_z: float = 185.0
	var plaza := Vector3(-85.0, 0.0, 190.0)
	# drive surfaces (colliders top out at y = 0 like the land slab)
	_add_box_shape(body, Vector3(30.0, 0.5, 12.0), Vector3(-59.0, -0.25, road_z))
	_add_box_shape(body, Vector3(26.0, 0.5, 26.0), Vector3(plaza.x, -0.25, plaza.z))
	_add_part(holder, "CausewayRoad", _box(Vector3(30.0, 0.04, 12.0)), Vector3(-59.0, 0.018, road_z), _road_mat, Vector3.ONE)
	var stripe_mat := _flat_mat(Color(0.92, 0.78, 0.24), 0.65)
	for sz: float in [-0.18, 0.18]:
		_add_part(holder, "CausewayStripe", _box(Vector3(28.0, 0.015, 0.14)), Vector3(-59.0, 0.044, road_z + sz), stripe_mat, Vector3.ONE)
	_add_part(holder, "PlazaPad", _box(Vector3(26.0, 0.05, 26.0)), Vector3(plaza.x, 0.02, plaza.z), _walk_mat, Vector3.ONE)
	# neon inlay around the plaza
	var inlay: Material = _neon_mats[0] if not _neon_mats.is_empty() else _flat_mat(Color(1.0, 0.2, 0.6), 0.4)
	for e in [[Vector3(0.0, 0.0, -12.8), Vector3(26.0, 0.06, 0.25)], [Vector3(0.0, 0.0, 12.8), Vector3(26.0, 0.06, 0.25)],
			[Vector3(-12.8, 0.0, 0.0), Vector3(0.25, 0.06, 26.0)], [Vector3(12.8, 0.0, 0.0), Vector3(0.25, 0.06, 26.0)]]:
		_add_part(holder, "PlazaNeon", _box(e[1] as Vector3), plaza + (e[0] as Vector3) + Vector3(0.0, 0.05, 0.0), inlay, Vector3.ONE)
	# curbs along the causeway (clear of the x = -50.5 shoreline palm row)
	for cz: float in [road_z - 6.25, road_z + 6.25]:
		_add_part(holder, "CausewayCurb", _box(Vector3(16.0, 0.5, 0.35)), Vector3(-64.0, 0.25, cz), _trim_mat, Vector3.ONE)
		_add_box_shape(body, Vector3(16.0, 0.5, 0.35), Vector3(-64.0, 0.25, cz))
	# seawall on the plaza's ocean side
	_add_part(holder, "PlazaSeawall", _box(Vector3(0.6, 0.7, 26.0)), Vector3(plaza.x - 13.3, 0.35, plaza.z), _trim_mat, Vector3.ONE)
	_add_box_shape(body, Vector3(0.6, 0.7, 26.0), Vector3(plaza.x - 13.3, 0.35, plaza.z))
	# deco arch over the causeway entrance to the plaza
	var arch_x: float = -71.5
	for pz: float in [road_z - 6.8, road_z + 6.8]:
		_add_part(holder, "ArchPillar", _box(Vector3(0.8, 6.6, 0.8)), Vector3(arch_x, 3.3, pz), _trim_mat, Vector3.ONE)
		_add_box_shape(body, Vector3(0.8, 6.6, 0.8), Vector3(arch_x, 3.3, pz))
	_add_part(holder, "ArchLintel", _box(Vector3(0.8, 1.2, 14.4)), Vector3(arch_x, 7.2, road_z), _trim_mat, Vector3.ONE)
	var arch_neon: Material = _neon_mats[1 % maxi(_neon_mats.size(), 1)] if not _neon_mats.is_empty() else inlay
	_add_part(holder, "ArchNeon", _box(Vector3(0.12, 0.16, 14.0)), Vector3(arch_x + 0.46, 6.55, road_z), arch_neon, Vector3.ONE)
	var sign_label := Label3D.new()
	sign_label.name = "CoastalDropSign"
	sign_label.text = "COASTAL DROP"
	sign_label.font_size = 96
	sign_label.pixel_size = 0.012
	sign_label.outline_size = 18
	sign_label.modulate = Color(1.0, 0.42, 0.78)
	sign_label.outline_modulate = Color(0.08, 0.02, 0.12)
	sign_label.position = Vector3(arch_x + 0.45, 7.25, road_z)
	sign_label.rotation_degrees = Vector3(0.0, 90.0, 0.0)
	holder.add_child(sign_label)
	# two plaza lamps that come on with the L-key dusk preset
	var lamp_head := StandardMaterial3D.new()
	lamp_head.albedo_color = Color(1.0, 0.9, 0.7)
	lamp_head.emission_enabled = true
	lamp_head.emission = Color(1.0, 0.82, 0.56)
	lamp_head.emission_energy_multiplier = 3.0
	for lz: float in [plaza.z - 11.0, plaza.z + 11.0]:
		var lp := Vector3(plaza.x - 11.5, 0.0, lz)
		_add_part(holder, "PlazaLampPole", _cyl(0.12, 5.4), lp + Vector3(0.0, 2.7, 0.0), _trim_mat, Vector3.ONE)
		_add_part(holder, "PlazaLampHead", _sphere(0.3, 0.6), lp + Vector3(0.0, 5.5, 0.0), lamp_head, Vector3.ONE)
		var ol := OmniLight3D.new()
		ol.position = lp + Vector3(0.0, 5.2, 0.0)
		ol.light_color = Color(1.0, 0.84, 0.56)
		ol.omni_range = 16.0
		ol.light_energy = 0.0
		ol.shadow_enabled = false
		holder.add_child(ol)
		_dusk_lights.append(ol)

func _optimize_render_settings() -> void:
	# Perf pass (Dec 11 2026). The Art Deco skyline (DecoCity) is never touched.
	#  - flat ground pieces (roads, stripes, plaza, beach, ocean) stop casting sun shadows
	#  - traffic + pedestrians stop drawing past 260 m and small street props past 180 m
	#    (depth fog has mostly hidden them by then)
	var city: Node = get_node_or_null("DecoCity")
	for n in find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		if city != null and city.is_ancestor_of(mi):
			continue
		var sz: Vector3 = mi.get_aabb().size * mi.global_transform.basis.get_scale().abs()
		var horiz: float = maxf(sz.x, sz.z)
		if (sz.y < 0.25 and horiz > 0.5) or (sz.y <= 1.05 and horiz > 40.0):
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for root_name: String in ["IronBayTraffic", "IronBayPedestrians"]:
		var group_root: Node = get_node_or_null(root_name)
		if group_root:
			_set_visibility_range(group_root, 260.0, 20.0)
	for child in get_children():
		if not (child is Node3D) or child is MeshInstance3D or child is MultiMeshInstance3D:
			continue
		if str(child.name) in ["DecoCity", "IronBayTraffic", "IronBayPedestrians", "LaneNetwork", "CoastalDropAccess", "GraphicsQualityManager"]:
			continue
		var a: AABB = _compute_local_aabb(child as Node3D)
		var longest: float = maxf(a.size.x, maxf(a.size.y, a.size.z)) * (child as Node3D).scale.x
		if longest > 0.01 and longest < 4.0:
			_set_visibility_range(child, 180.0, 12.0)

func _set_visibility_range(root: Node, end_m: float, margin_m: float) -> void:
	for n in root.find_children("*", "GeometryInstance3D", true, false):
		var gi := n as GeometryInstance3D
		gi.visibility_range_end = end_m
		gi.visibility_range_end_margin = margin_m

func _spawn_exotics_showroom() -> void:
	# Five drivable Concept GTs parked parallel along street curbs throughout the city
	# so the player can discover and drive them without cars crowding or creeping near spawn.
	var vehicles_root: Node = _scene_root().get_node_or_null("VehiclesRoot")
	if vehicles_root == null or not ResourceLoader.exists(ASSET_CAR_CONCEPT):
		return
	for e in EXOTICS:
		var spot: Vector3 = e[3] as Vector3
		var yaw: float = deg_to_rad(float(e[4]))
		var veh := GameVehicle3D.new()
		veh.name = str(e[0])
		veh.vehicle_id = str(e[1])
		veh.collision_layer = 1
		veh.collision_mask = 1
		var cs := CollisionShape3D.new()
		cs.name = "CollisionShape3D"
		var bs := BoxShape3D.new()
		bs.size = Vector3(2.0, 1.15, 4.4)
		cs.shape = bs
		cs.position = Vector3(0.0, 0.8, 0.0)
		veh.add_child(cs)
		for w in [["WheelFL", -0.95, 1.45, true], ["WheelFR", 0.95, 1.45, true], ["WheelRL", -0.95, -1.45, false], ["WheelRR", 0.95, -1.45, false]]:
			var vw := VehicleWheel3D.new()
			vw.name = str(w[0])
			vw.position = Vector3(float(w[1]), 0.38, float(w[2]))
			vw.use_as_steering = bool(w[3])
			vw.use_as_traction = not bool(w[3])
			vw.wheel_radius = 0.38
			vw.wheel_rest_length = 0.18
			veh.add_child(vw)
		veh.transform = Transform3D(Basis(Vector3.UP, yaw), Vector3(spot.x, 0.6, spot.z))
		veh.add_to_group("vehicles")
		vehicles_root.add_child(veh)
		_tune_hero_vehicle(veh, true)
		_mount_vehicle_model(veh, ASSET_CAR_CONCEPT, 4.45, e[2] as Color)
		veh.apply_parked_state()
		for mi in veh.find_children("Interior*", "MeshInstance3D", true, false):
			(mi as MeshInstance3D).visible = false
		for mi in veh.find_children("Engine*", "MeshInstance3D", true, false):
			(mi as MeshInstance3D).visible = false
		_set_visibility_range(veh, 220.0, 15.0)
