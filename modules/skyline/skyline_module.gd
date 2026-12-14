## Iron Bay skyline (skyline) 1.0.0 (Claude, Dec 13 2026).
## A distant downtown skyline across a lake east of the city, in the style of a Great Lakes
## downtown: a stepped bundled-tube tower and a tapered tower with twin masts, a slender white
## tower, a glass setback tower with a spire, stone towers with stepped crowns, and about 70 mid-rise
## fillers. All towers are original shapes (no real names or logos). Lit windows follow the city's
## dusk/sunset mood (modern_city's night level). One mesh and one material for all towers, one for
## the beacons; no collision and no shadows. Also adds the lake around the island, low seawalls on
## the east, north and south edges so cars stay on land, and raises the camera's far plane so the
## skyline is drawn. Settings in module.json ("enabled", "camera_far_min", "seawalls").
extends "res://scripts/core/activity_module.gd"

const VERSION: String = "1.0.0"
const MODULE_ID: String = "skyline"
const MANIFEST_PATH: String = "res://modules/skyline/module.json"
const SHADER_PATH: String = "res://modules/skyline/skyline.gdshader"
const SEED: int = 4242
const LAND_RECT := Rect2(700.0, -420.0, 260.0, 880.0)   # x 700..960, z -420..460
const LAND_TOP: float = 0.6
const LAKE_Y: float = -1.0
const LAKE_SIZE: float = 5200.0
const LAKE_CENTER := Vector3(150.0, 0.0, 20.0)
const WALL_H: float = 1.2
const WALL_T: float = 1.0
const WALL_WEST_X: float = -45.0
const BUILD_WAIT_TRIES: int = 16

var _root: Node3D = null
var _tower_mat: ShaderMaterial = null
var _beacon_mat: StandardMaterial3D = null
var _far_min: float = 1700.0
var _seawalls: bool = true
var _active: bool = true
var _built: bool = false
var _building: bool = false
var _bind_root: Node = null
var _tick: float = 0.0
var _night: float = -1.0
var _towers: int = 0
var _st: SurfaceTool = null
var _beacons: SurfaceTool = null
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	module_id = MODULE_ID
	display_name = "Skyline"
	version = VERSION


func _ready() -> void:
	var settings: Dictionary = _read_settings()
	_active = bool(settings.get("enabled", true))
	_far_min = clampf(float(settings.get("camera_far_min", 1700.0)), 900.0, 4000.0)
	_seawalls = bool(settings.get("seawalls", true))
	set_process(false)
	if not _active:
		print("Skyline %s: disabled in module.json" % VERSION)
		return
	get_tree().create_timer(4.5, true).timeout.connect(_self_bind)


func register_world_nodes(root: Node) -> void:
	_bind_root = root
	if _active and not _built and not _building:
		call_deferred("_start_build", 0)


func _self_bind() -> void:
	if _active and not _built and not _building:
		_start_build(0)


## Waits for modern_city (it extends the ground the seawalls follow), then builds once.
func _start_build(attempt: int) -> void:
	if _built or not is_inside_tree():
		return
	_building = true
	var mc: Node = null
	var reg: Node = get_node_or_null("/root/ModuleRegistry")
	if reg != null and reg.has_method("get_module"):
		mc = reg.call("get_module", "modern_city") as Node
	var mc_ready: bool = mc == null or not ("_built" in mc) or bool(mc.get("_built"))
	if not mc_ready and attempt < BUILD_WAIT_TRIES:
		get_tree().create_timer(0.5, true).timeout.connect(_start_build.bind(attempt + 1))
		return
	var scene: Node = _bind_root if is_instance_valid(_bind_root) else get_tree().current_scene
	if scene == null:
		_building = false
		return
	_build(scene)
	_building = false


func _build(scene: Node) -> void:
	var t0: int = Time.get_ticks_msec()
	_rng.seed = SEED
	_root = Node3D.new()
	_root.name = "IronBaySkyline"
	scene.add_child(_root)
	_root.global_transform = Transform3D.IDENTITY
	_make_materials()
	_add_lake()
	_add_land()
	_st = SurfaceTool.new()
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_beacons = SurfaceTool.new()
	_beacons.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_hero_towers()
	_add_fillers()
	_commit(_st, _tower_mat, "SkylineTowers")
	_commit(_beacons, _beacon_mat, "SkylineBeacons")
	var walls: int = _add_seawalls(scene) if _seawalls else 0
	_built = true
	set_process(true)
	_update_night(true)
	print("Skyline %s: %d towers across the lake (x %d..%d), %d seawalls, camera far >= %d m, built in %d ms" % [
		VERSION, _towers, int(LAND_RECT.position.x), int(LAND_RECT.end.x), walls, int(_far_min), Time.get_ticks_msec() - t0])


func _process(delta: float) -> void:
	_tick += delta
	if _tick < 0.5:
		return
	_tick = 0.0
	_update_night(false)
	var vp: Viewport = get_viewport()
	var cam: Camera3D = vp.get_camera_3d() if vp != null else null
	if cam != null and cam.far < _far_min:
		cam.far = _far_min


## Same night level as modern_city's lit windows (dusk look 1.0, sunset look 0.12).
func _update_night(force: bool) -> void:
	var target: float = 1.0
	var reg: Node = get_node_or_null("/root/ModuleRegistry")
	var mc: Node = reg.call("get_module", "modern_city") as Node if reg != null and reg.has_method("get_module") else null
	if mc != null and "_night" in mc and float(mc.get("_night")) >= 0.0:
		target = float(mc.get("_night"))
	if not force and is_equal_approx(target, _night):
		return
	_night = target
	if _tower_mat != null:
		_tower_mat.set_shader_parameter("night", _night)
	if _beacon_mat != null:
		_beacon_mat.emission_energy_multiplier = lerpf(1.0, 4.0, _night)


func _make_materials() -> void:
	_tower_mat = ShaderMaterial.new()
	_tower_mat.shader = load(SHADER_PATH) as Shader
	_beacon_mat = StandardMaterial3D.new()
	_beacon_mat.albedo_color = Color(0.6, 0.04, 0.03)
	_beacon_mat.emission_enabled = true
	_beacon_mat.emission = Color(1.0, 0.08, 0.05)
	_beacon_mat.emission_energy_multiplier = 3.0
	_beacon_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED


func _add_lake() -> void:
	var lake := MeshInstance3D.new()
	lake.name = "SkylineLake"
	var pm := PlaneMesh.new()
	pm.size = Vector2(LAKE_SIZE, LAKE_SIZE)
	lake.mesh = pm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.09, 0.15, 0.19)
	m.roughness = 0.07
	m.metallic = 0.35
	lake.material_override = m
	lake.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lake.set_meta("vfx_kind", "skip")
	_root.add_child(lake)
	lake.global_position = Vector3(LAKE_CENTER.x, LAKE_Y, LAKE_CENTER.z)


func _add_land() -> void:
	var land := MeshInstance3D.new()
	land.name = "SkylineShore"
	var bm := BoxMesh.new()
	var depth: float = LAND_TOP - LAKE_Y + 1.0
	bm.size = Vector3(LAND_RECT.size.x, depth, LAND_RECT.size.y)
	land.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.17, 0.17, 0.18)
	m.roughness = 0.9
	land.material_override = m
	land.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	land.set_meta("vfx_kind", "skip")
	_root.add_child(land)
	land.global_position = Vector3(LAND_RECT.get_center().x, LAND_TOP - depth * 0.5, LAND_RECT.get_center().y)


# ----------------------------------------------------------------------------------------------
# Towers
# ----------------------------------------------------------------------------------------------

func _add_hero_towers() -> void:
	# Stepped bundled-tube tower (3 x 3 tubes of different heights) with twin masts.
	var dark := Color(0.13, 0.13, 0.14)
	var tube: float = 20.0
	var heights: Array = [[210.0, 300.0, 240.0], [290.0, 410.0, 330.0], [190.0, 340.0, 260.0]]
	var cx: float = 800.0
	var cz: float = 60.0
	var seed_a: float = _rng.randf()
	for ix in range(3):
		for iz in range(3):
			var tx: float = cx + (float(ix) - 1.0) * tube
			var tz: float = cz + (float(iz) - 1.0) * tube
			_prism(tx, tz, LAND_TOP, float(heights[ix][iz]), tube, tube, tube, tube, Color(dark.r, dark.g, dark.b, seed_a))
	_mast(cx - 4.0, cz - 4.0, 410.0, 72.0)
	_mast(cx + 4.0, cz + 4.0, 410.0, 64.0)
	_towers += 1
	# Tapered dark tower with twin masts.
	_prism(870.0, -130.0, LAND_TOP, 330.0, 52.0, 52.0, 32.0, 32.0, Color(0.10, 0.10, 0.11, _rng.randf()))
	_mast(864.0, -130.0, 330.0, 70.0)
	_mast(876.0, -130.0, 330.0, 70.0)
	_towers += 1
	# Slender white tower.
	_prism(790.0, 240.0, LAND_TOP, 320.0, 44.0, 44.0, 44.0, 44.0, Color(0.66, 0.66, 0.64, _rng.randf()))
	_towers += 1
	# Glass tower with three setbacks and a spire.
	var glass := Color(0.20, 0.27, 0.33, _rng.randf())
	_prism(845.0, 340.0, LAND_TOP, 170.0, 48.0, 40.0, 48.0, 40.0, glass)
	_prism(845.0, 340.0, 170.0, 250.0, 40.0, 34.0, 40.0, 34.0, glass)
	_prism(845.0, 340.0, 250.0, 305.0, 30.0, 26.0, 30.0, 26.0, glass)
	_mast(845.0, 340.0, 305.0, 60.0)
	_towers += 1
	# Stone towers with stepped crowns and a lantern.
	for p: Vector2 in [Vector2(750.0, -20.0), Vector2(755.0, 160.0), Vector2(925.0, 40.0)]:
		_deco(p.x, p.y, 34.0, _rng.randf_range(125.0, 165.0), Color(0.52, 0.47, 0.40, _rng.randf()))


func _deco(cx: float, cz: float, w: float, h: float, col: Color) -> void:
	_prism(cx, cz, LAND_TOP, h, w, w, w, w, col)
	_prism(cx, cz, h, h + 22.0, w * 0.76, w * 0.76, w * 0.76, w * 0.76, col)
	_prism(cx, cz, h + 22.0, h + 36.0, w * 0.52, w * 0.52, w * 0.52, w * 0.52, col)
	_prism(cx, cz, h + 36.0, h + 52.0, w * 0.40, w * 0.40, 1.0, 1.0, col)
	_towers += 1


func _add_fillers() -> void:
	var heroes: Array[Vector2] = [Vector2(800, 60), Vector2(870, -130), Vector2(790, 240), Vector2(845, 340),
		Vector2(750, -20), Vector2(755, 160), Vector2(925, 40)]
	var palette: Array[Color] = [Color(0.16, 0.19, 0.23), Color(0.28, 0.30, 0.33), Color(0.46, 0.42, 0.36),
		Color(0.36, 0.27, 0.23), Color(0.55, 0.55, 0.53), Color(0.10, 0.10, 0.11), Color(0.21, 0.26, 0.29)]
	var hub := Vector2(820.0, 80.0)
	var x: float = LAND_RECT.position.x + 22.0
	while x < LAND_RECT.end.x - 20.0:
		var z: float = LAND_RECT.position.y + 22.0
		while z < LAND_RECT.end.y - 20.0:
			var p := Vector2(x + _rng.randf_range(-8.0, 8.0), z + _rng.randf_range(-8.0, 8.0))
			var clear: bool = true
			for hp in heroes:
				if p.distance_to(hp) < 50.0:
					clear = false
					break
			var d: float = p.distance_to(hub)
			# thinner and lower away from the core, so the skyline reads as a peak, not a wall
			if clear and _rng.randf() > 0.12 + 0.5 * clampf(d / 450.0, 0.0, 1.0):
				var h: float = (40.0 + 190.0 * exp(-d * d / (2.0 * 170.0 * 170.0))) * _rng.randf_range(0.55, 1.2)
				var w: float = _rng.randf_range(22.0, 38.0)
				var dd: float = _rng.randf_range(22.0, 38.0)
				var c: Color = palette[_rng.randi_range(0, palette.size() - 1)]
				var col := Color(c.r, c.g, c.b, _rng.randf())
				if h > 110.0 and _rng.randf() < 0.4:
					var split: float = h * _rng.randf_range(0.55, 0.75)
					_prism(p.x, p.y, LAND_TOP, split, w, dd, w, dd, col)
					_prism(p.x, p.y, split, h, w - 8.0, dd - 8.0, w - 8.0, dd - 8.0, col)
				else:
					_prism(p.x, p.y, LAND_TOP, h, w, dd, w, dd, col)
				_towers += 1
			z += 44.0
		x += 44.0


## A thin mast with a red beacon on top.
func _mast(cx: float, cz: float, base_y: float, h: float) -> void:
	_prism(cx, cz, base_y, base_y + h, 1.6, 1.6, 0.8, 0.8, Color(0.30, 0.30, 0.32, 0.0))
	_box_into(_beacons, Vector3(cx, base_y + h + 0.6, cz), Vector3(1.4, 1.2, 1.4))


## A box or tapered block from y0 to y1, bottom w0 x d0 and top w1 x d1, into the tower mesh.
func _prism(cx: float, cz: float, y0: float, y1: float, w0: float, d0: float, w1: float, d1: float, col: Color) -> void:
	var b := [Vector3(cx - w0 * 0.5, y0, cz - d0 * 0.5), Vector3(cx + w0 * 0.5, y0, cz - d0 * 0.5),
		Vector3(cx + w0 * 0.5, y0, cz + d0 * 0.5), Vector3(cx - w0 * 0.5, y0, cz + d0 * 0.5)]
	var t := [Vector3(cx - w1 * 0.5, y1, cz - d1 * 0.5), Vector3(cx + w1 * 0.5, y1, cz - d1 * 0.5),
		Vector3(cx + w1 * 0.5, y1, cz + d1 * 0.5), Vector3(cx - w1 * 0.5, y1, cz + d1 * 0.5)]
	var ctr := Vector3(cx, (y0 + y1) * 0.5, cz)
	_st.set_color(col)
	for i in range(4):
		var j: int = (i + 1) % 4
		var a: Vector3 = b[i]
		var bb: Vector3 = b[j]
		var c: Vector3 = t[j]
		var d: Vector3 = t[i]
		var n: Vector3 = (bb - a).cross(d - a).normalized()
		if n.dot((a + bb) * 0.5 - ctr) < 0.0:
			n = -n
		_quad(_st, a, bb, c, d, n)
	_quad(_st, t[0], t[1], t[2], t[3], Vector3.UP)


func _box_into(st: SurfaceTool, c: Vector3, s: Vector3) -> void:
	var h: Vector3 = s * 0.5
	_quad(st, c + Vector3(-h.x, h.y, -h.z), c + Vector3(h.x, h.y, -h.z), c + Vector3(h.x, h.y, h.z), c + Vector3(-h.x, h.y, h.z), Vector3.UP)
	_quad(st, c + Vector3(h.x, -h.y, -h.z), c + Vector3(h.x, h.y, -h.z), c + Vector3(h.x, h.y, h.z), c + Vector3(h.x, -h.y, h.z), Vector3.RIGHT)
	_quad(st, c + Vector3(-h.x, -h.y, -h.z), c + Vector3(-h.x, h.y, -h.z), c + Vector3(-h.x, h.y, h.z), c + Vector3(-h.x, -h.y, h.z), Vector3.LEFT)
	_quad(st, c + Vector3(-h.x, -h.y, h.z), c + Vector3(h.x, -h.y, h.z), c + Vector3(h.x, h.y, h.z), c + Vector3(-h.x, h.y, h.z), Vector3.BACK)
	_quad(st, c + Vector3(-h.x, -h.y, -h.z), c + Vector3(h.x, -h.y, -h.z), c + Vector3(h.x, h.y, -h.z), c + Vector3(-h.x, h.y, -h.z), Vector3.FORWARD)


## Quad a-b-c-d around its edge; the winding is set so the front face points along n.
func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3) -> void:
	var nn: Vector3 = n.normalized()
	if (b - a).cross(c - a).dot(nn) > 0.0:
		var tmp: Vector3 = b
		b = d
		d = tmp
	for v: Vector3 in [a, b, c, a, c, d]:
		st.set_normal(nn)
		st.add_vertex(v)


func _commit(st: SurfaceTool, mat: Material, node_name: String) -> void:
	var mesh: ArrayMesh = st.commit()
	if mesh == null or mesh.get_surface_count() == 0:
		return
	mesh.surface_set_material(0, mat)
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.set_meta("vfx_kind", "skip")
	_root.add_child(mi)


# ----------------------------------------------------------------------------------------------
# Seawalls
# ----------------------------------------------------------------------------------------------

## Low walls (with collision) on the east, north and south edges of the island's ground, so cars
## stop at the water instead of driving off into the lake. Follows modern_city's ground extension.
func _add_seawalls(scene: Node) -> int:
	var ground: Node3D = scene.get_node_or_null("District/Ground") as Node3D
	if ground == null:
		return 0
	var box := AABB()
	var first: bool = true
	for mi_v: Node in ground.find_children("*", "MeshInstance3D", true, false):
		var mi := mi_v as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var ab: AABB = mi.global_transform * mi.get_aabb()
		box = ab if first else box.merge(ab)
		first = false
	if first:
		return 0
	var top: float = box.end.y
	var x0: float = WALL_WEST_X
	var x1: float = box.end.x
	var z0: float = box.position.z
	var z1: float = box.end.z
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.58, 0.57, 0.54)
	mat.roughness = 0.85
	var specs: Array = [
		[Vector3(x1 - WALL_T * 0.5, top + WALL_H * 0.5, (z0 + z1) * 0.5), Vector3(WALL_T, WALL_H, z1 - z0)],
		[Vector3((x0 + x1) * 0.5, top + WALL_H * 0.5, z0 + WALL_T * 0.5), Vector3(x1 - x0, WALL_H, WALL_T)],
		[Vector3((x0 + x1) * 0.5, top + WALL_H * 0.5, z1 - WALL_T * 0.5), Vector3(x1 - x0, WALL_H, WALL_T)],
	]
	var walls := Node3D.new()
	walls.name = "SkylineSeawalls"
	_root.add_child(walls)
	for spec in specs:
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		walls.add_child(body)
		body.global_position = spec[0] as Vector3
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = spec[1] as Vector3
		cs.shape = shape
		body.add_child(cs)
		var m := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = shape.size
		m.mesh = bm
		m.material_override = mat
		body.add_child(m)
	return specs.size()


func get_hud_summary() -> Dictionary:
	return {"module_id": module_id, "display_name": display_name, "status": "%d towers" % _towers if _built else "not built"}


func _read_settings() -> Dictionary:
	var manifest: Dictionary = {}
	var reg: Node = get_node_or_null("/root/ModuleRegistry")
	if reg != null and reg.has_method("get_manifest"):
		var m: Variant = reg.call("get_manifest", MODULE_ID)
		if m is Dictionary:
			manifest = m as Dictionary
	if manifest.is_empty() and FileAccess.file_exists(MANIFEST_PATH):
		var f: FileAccess = FileAccess.open(MANIFEST_PATH, FileAccess.READ)
		if f != null:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				manifest = parsed as Dictionary
	var settings: Variant = manifest.get("settings", {})
	return settings as Dictionary if settings is Dictionary else {}
