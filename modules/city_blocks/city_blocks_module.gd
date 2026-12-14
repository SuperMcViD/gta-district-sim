## Iron Bay city_blocks 1.0.0 (Claude, Dec 13 2026).
## Fills the empty blocks of the expansion grid with buildings in modern_city's style, without
## editing any core file or modern_city itself:
##   - blocks are found from modern_city's final road list (the space between two neighbouring
##     north-south roads and two east-west roads that cross the whole gap); a block that already
##     holds one of the original 30 buildings is left alone
##   - each block keeps a 4.2 m building line from the road edge (curb, paving, trees and lamps
##     stay clear) and is cut into lots; lots are shrunk or dropped around anything already
##     standing there (static colliders, mission zones and other fixed trigger areas, with room
##     to drive up to them)
##   - heights rise toward the lake on the east: low-rise in the north and south rows, mid-rise in
##     the outer east rows, towers with Chicago-style setbacks in the core, one tall hero tower
##   - facades use the same procedural glass / concrete ribbon / frame grid look as modern_city,
##     with per-building values carried in vertex data, so all buildings in a 100 m chunk are one
##     mesh and one draw call; caps, fins, balconies, canopies, LED lines and roof kits come from
##     modern_city's own helpers and share its materials and night glow
##   - everything is added under modern_city's root and collider body, so F9 (old look) hides it too
## Settings in module.json: "enabled", "height_scale" (0.5..1.5), "seed". Off: --disable-module=city_blocks.
extends "res://scripts/core/activity_module.gd"

const Geo = preload("res://modules/modern_city/mc_geo.gd")
const VERSION: String = "1.0.0"
const MODULE_ID: String = "city_blocks"
const MANIFEST_PATH: String = "res://modules/city_blocks/module.json"
const SHADER_PATH: String = "res://modules/city_blocks/cb_facade.gdshader"
const GROUND_FLOOR_H: float = 4.6
const FLOOR_H: float = 3.4
const PARAPET_H: float = 1.2
const CAP_H: float = 0.22
const CHUNK_M: float = 100.0
const BUILD_LINE_M: float = 4.2      # road edge to facade: curb 0.3 + paving 3.4 + 0.5
const ALLEY_M: float = 2.0
const MIN_BLOCK_M: float = 12.0
const MIN_LOT_M: float = 10.0
const MIN_TIER_M: float = 7.0
const AREA_CLEAR_M: float = 6.0      # kept around mission zones and other fixed trigger areas
const BODY_CLEAR_M: float = 1.0      # kept around static props and walls
const BUILD_WAIT_TRIES: int = 40
const HERO_POINT := Vector2(295.0, 21.0)
const STYLE_GLASS: int = 0
const STYLE_RIBBON: int = 1
const STYLE_FRAME: int = 2
const MC_HELPERS: PackedStringArray = ["_st", "_add_cap", "_add_fins", "_add_balconies", "_add_roof_kit", "_add_box_shape", "_commit_chunks", "_street_face"]
# Muted wall tints (mixed 22% into the shader's concrete): limestone, brick, terracotta, grey,
# sand, charcoal. Accent tints light the storefront sign line.
const WALL_TINTS: Array[Color] = [Color(0.86, 0.81, 0.70), Color(0.62, 0.36, 0.30), Color(0.78, 0.55, 0.42),
	Color(0.60, 0.62, 0.64), Color(0.86, 0.78, 0.62), Color(0.30, 0.30, 0.32)]
const ACCENT_TINTS: Array[Color] = [Color(0.10, 0.75, 0.80), Color(1.0, 0.62, 0.20), Color(0.95, 0.25, 0.60),
	Color(0.90, 0.92, 1.0), Color(0.40, 0.90, 0.45)]

var _active: bool = true
var _height_scale: float = 1.0
var _seed: int = 6060
var _built: bool = false
var _building: bool = false
var _bind_root: Node = null
var _mc: Node = null
var _mc_root: Node3D = null
var _facade_mat: ShaderMaterial = null
var _facade_st: Dictionary = {}      # "cx|cz" -> SurfaceTool
var _night: float = -1.0
var _tick: float = 0.0
var _stats: Dictionary = {}
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	module_id = MODULE_ID
	display_name = "City Blocks"
	version = VERSION


func _ready() -> void:
	var settings: Dictionary = _read_settings()
	_active = bool(settings.get("enabled", true))
	_height_scale = clampf(float(settings.get("height_scale", 1.0)), 0.5, 1.5)
	_seed = int(settings.get("seed", 6060))
	set_process(false)
	if not _active:
		print("CityBlocks %s: disabled in module.json" % VERSION)
		return
	get_tree().create_timer(4.0, true).timeout.connect(_self_bind)


func register_world_nodes(root: Node) -> void:
	_bind_root = root
	if _active and not _building:
		call_deferred("_start_build", 0)


func _self_bind() -> void:
	if _active and not _built and not _building:
		_start_build(0)


## Waits for modern_city to finish (roads cleaned up, its root and collider body in place),
## then lets two physics frames pass so its colliders can be queried.
func _start_build(attempt: int) -> void:
	if not is_inside_tree():
		return
	if _built and is_instance_valid(_mc_root):
		return
	_building = true
	var reg: Node = get_node_or_null("/root/ModuleRegistry")
	var mc: Node = reg.call("get_module", "modern_city") as Node if reg != null and reg.has_method("get_module") else null
	var mc_ready: bool = mc != null and "_built" in mc and bool(mc.get("_built")) and is_instance_valid(mc.get("_root"))
	if not mc_ready:
		if attempt < BUILD_WAIT_TRIES:
			get_tree().create_timer(0.5, true).timeout.connect(_start_build.bind(attempt + 1))
		else:
			_building = false
			print("CityBlocks %s: modern_city not built, nothing added" % VERSION)
		return
	for h in MC_HELPERS:
		if not mc.has_method(h):
			_building = false
			push_warning("CityBlocks %s: modern_city has no %s(); nothing added" % [VERSION, h])
			return
	await get_tree().physics_frame
	await get_tree().physics_frame
	if not is_instance_valid(mc) or not is_instance_valid(mc.get("_root")):
		_building = false
		return
	_build(mc)
	_building = false


func _process(delta: float) -> void:
	_tick += delta
	if _tick < 0.25:
		return
	_tick = 0.0
	if not is_instance_valid(_mc_root):
		# modern_city rebuilt for a new world: build again on its new root
		_built = false
		set_process(false)
		if _active and not _building:
			_start_build(0)
		return
	_update_night(false)


func _update_night(force: bool) -> void:
	var target: float = 1.0
	if is_instance_valid(_mc) and "_night" in _mc and float(_mc.get("_night")) >= 0.0:
		target = float(_mc.get("_night"))
	if not force and is_equal_approx(target, _night):
		return
	_night = target
	if _facade_mat != null:
		_facade_mat.set_shader_parameter("night_glow", _night)


# ======================================================================
# Build
# ======================================================================

func _build(mc: Node) -> void:
	var t0: int = Time.get_ticks_msec()
	_mc = mc
	_mc_root = mc.get("_root") as Node3D
	_rng.seed = _seed
	_stats = {"blocks": 0, "skipped_blocks": 0, "lots": 0, "lots_cut": 0, "lots_dropped": 0, "buildings": 0,
		"glass": 0, "ribbon": 0, "frame": 0, "tallest": 0.0, "tiers": 0}
	if _facade_mat == null:
		_facade_mat = ShaderMaterial.new()
		_facade_mat.shader = load(SHADER_PATH) as Shader
	_facade_st.clear()

	var roads: Array[Rect2] = []
	for r in mc.get("_roads"):
		roads.append(r as Rect2)
	var plazas: Array[Rect2] = []
	for p in mc.get("_plazas"):
		plazas.append(p as Rect2)
	var taken: Array[Vector2] = _existing_building_centres(mc)
	for block in _find_blocks(roads):
		var occupied: bool = false
		for c in taken:
			if block.has_point(c):
				occupied = true
				break
		if occupied:
			_stats["skipped_blocks"] = int(_stats["skipped_blocks"]) + 1
			continue
		var inner: Rect2 = _largest_free(block.grow(-BUILD_LINE_M), roads, plazas)
		if inner.size.x < MIN_LOT_M or inner.size.y < MIN_LOT_M:
			continue
		_stats["blocks"] = int(_stats["blocks"]) + 1
		_fill_block(block, inner)

	mc.call("_commit_chunks")
	_commit_facades()
	_built = true
	_update_night(true)
	set_process(true)
	print("CityBlocks %s: %d buildings in %d empty blocks (%d blocks already built), %d glass, %d concrete ribbon, %d frame grid, %d tiers, tallest %d m; %d lots cut and %d dropped around existing things; built in %d ms" % [
		VERSION, _stats["buildings"], _stats["blocks"], _stats["skipped_blocks"], _stats["glass"], _stats["ribbon"], _stats["frame"],
		_stats["tiers"], int(_stats["tallest"]), _stats["lots_cut"], _stats["lots_dropped"], Time.get_ticks_msec() - t0])


## Centres of buildings that already stand: the beautifier's DecoBldg holders and any MC tower.
func _existing_building_centres(mc: Node) -> Array[Vector2]:
	var out: Array[Vector2] = []
	var beaut: Node = mc.get("_beautifier") as Node if "_beautifier" in mc else null
	var city: Node = beaut.get_node_or_null("DecoCity") if is_instance_valid(beaut) else null
	if city != null:
		for h in city.get_children():
			if h is Node3D and str(h.name).begins_with("DecoBldg"):
				var p: Vector3 = (h as Node3D).global_position
				out.append(Vector2(p.x, p.z))
	return out


## Space between two neighbouring north-south roads and two east-west roads that cross that
## whole gap.
func _find_blocks(roads: Array[Rect2]) -> Array[Rect2]:
	var vroads: Array[Rect2] = []
	var hroads: Array[Rect2] = []
	for r in roads:
		if r.size.y > r.size.x:
			vroads.append(r)
		else:
			hroads.append(r)
	vroads.sort_custom(func(a: Rect2, b: Rect2) -> bool: return a.position.x < b.position.x)
	hroads.sort_custom(func(a: Rect2, b: Rect2) -> bool: return a.position.y < b.position.y)
	var out: Array[Rect2] = []
	for i in range(vroads.size() - 1):
		var gx0: float = vroads[i].end.x
		var gx1: float = vroads[i + 1].position.x
		if gx1 - gx0 < MIN_BLOCK_M:
			continue
		var cross: Array[Rect2] = []
		for h in hroads:
			if h.position.x <= gx0 + 0.5 and h.end.x >= gx1 - 0.5:
				cross.append(h)
		for j in range(cross.size() - 1):
			var gz0: float = cross[j].end.y
			var gz1: float = cross[j + 1].position.y
			if gz1 - gz0 < MIN_BLOCK_M:
				continue
			# both side roads must run past the block
			if vroads[i].position.y > gz0 + 0.5 or vroads[i].end.y < gz1 - 0.5:
				continue
			if vroads[i + 1].position.y > gz0 + 0.5 or vroads[i + 1].end.y < gz1 - 0.5:
				continue
			out.append(Rect2(gx0, gz0, gx1 - gx0, gz1 - gz0))
	return out


## Largest piece of r left after cutting out every road (with its building line) and plaza.
func _largest_free(r: Rect2, roads: Array[Rect2], plazas: Array[Rect2]) -> Rect2:
	var cuts: Array[Rect2] = []
	for q in roads:
		cuts.append(q.grow(BUILD_LINE_M - 0.05))
	for q in plazas:
		cuts.append(q.grow(1.0))
	var pieces: Array[Rect2] = [r]
	for k in cuts:
		var next: Array[Rect2] = []
		for p in pieces:
			next.append_array(_subtract_rect(p, k))
		pieces = next
	var best := Rect2()
	for p in pieces:
		if p.get_area() > best.get_area():
			best = p
	return best


# ======================================================================
# Blocks and lots
# ======================================================================

## 0 = low-rise (west of x 110), 1 = mid-rise (east, outer rows), 2 = core (east, middle rows).
func _zone_of(block: Rect2) -> int:
	var c: Vector2 = block.get_center()
	if c.x < 110.0:
		return 0
	if c.x > 180.0 and c.y > -95.0 and c.y < 135.0:
		return 2
	return 1


func _fill_block(block: Rect2, inner: Rect2) -> void:
	var zone: int = _zone_of(block)
	var hero: bool = block.has_point(HERO_POINT)
	var obstacles: Array[Rect2] = _obstacles_in(inner)
	# lots: [Rect2, kind] with kind "tower" (one big lot), "slab" or "lot"
	var lots: Array = []
	var w: float = inner.size.x
	var d: float = inner.size.y
	if zone == 0:
		var long_x: bool = w >= d
		var n_long: int = maxi(1, int(round((w if long_x else d) / 22.0)))
		var n_short: int = 2 if minf(w, d) > 44.0 else 1
		for lr in _grid(inner, n_long if long_x else n_short, n_short if long_x else n_long):
			lots.append([lr, "lot"])
	else:
		var roll: float = _rng.randf()
		var p_tower: float = 0.35 if zone == 2 else 0.15
		var p_slab: float = 0.70 if zone == 2 else 0.45
		if hero or roll < p_tower:
			lots.append([inner, "tower"])
		elif roll < p_slab:
			var split_x: bool = _rng.randf() < 0.5
			var halves: Array[Rect2] = _grid(inner, 2, 1) if split_x else _grid(inner, 1, 2)
			var slab_i: int = _rng.randi_range(0, 1)
			lots.append([halves[slab_i], "slab"])
			for lr in (_grid(halves[1 - slab_i], 1, 2) if split_x else _grid(halves[1 - slab_i], 2, 1)):
				lots.append([lr, "lot"])
		else:
			for lr in _grid(inner, 2, 2):
				lots.append([lr, "lot"])
	for entry in lots:
		var lot: Rect2 = _fit_lot(entry[0] as Rect2, obstacles)
		_stats["lots"] = int(_stats["lots"]) + 1
		if lot.size.x < MIN_LOT_M or lot.size.y < MIN_LOT_M:
			_stats["lots_dropped"] = int(_stats["lots_dropped"]) + 1
			continue
		var kind: String = str(entry[1])
		if lot != entry[0] and kind == "tower":
			kind = "slab"
		_spawn_building(lot, zone, kind, hero and kind == "tower")


func _grid(r: Rect2, nx: int, nz: int) -> Array[Rect2]:
	var out: Array[Rect2] = []
	var lw: float = (r.size.x - ALLEY_M * float(nx - 1)) / float(nx)
	var ld: float = (r.size.y - ALLEY_M * float(nz - 1)) / float(nz)
	for i in range(nx):
		for j in range(nz):
			out.append(Rect2(r.position.x + float(i) * (lw + ALLEY_M), r.position.y + float(j) * (ld + ALLEY_M), lw, ld))
	return out


## Static colliders and fixed trigger areas above ground inside r (grown by the space they keep).
## Anything carried by a moving body (cars, pedestrians, their sensors) is ignored.
func _obstacles_in(r: Rect2) -> Array[Rect2]:
	var out: Array[Rect2] = []
	var world: World3D = _mc_root.get_world_3d()
	if world == null:
		return out
	var space: PhysicsDirectSpaceState3D = world.direct_space_state
	var q := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(r.size.x + 2.0 * AREA_CLEAR_M, 6.0, r.size.y + 2.0 * AREA_CLEAR_M)
	q.shape = box
	q.transform = Transform3D(Basis.IDENTITY, Vector3(r.get_center().x, 3.6, r.get_center().y))
	q.collide_with_areas = true
	q.collide_with_bodies = true
	q.collision_mask = 0xFFFFFFFF
	for hit in space.intersect_shape(q, 128):
		var col := hit.get("collider") as CollisionObject3D
		if col == null or _is_moving(col):
			continue
		var grow: float = AREA_CLEAR_M if col is Area3D else BODY_CLEAR_M
		if not (col is Area3D) and not (col is StaticBody3D):
			continue
		var ab: AABB = _shape_aabb(col, int(hit.get("shape", 0)))
		if ab.size == Vector3.ZERO or ab.end.y < 0.5 or ab.position.y > 6.6:
			continue
		if ab.size.x > 200.0 or ab.size.z > 200.0:
			continue   # ground, lake, seawalls
		var rr := Rect2(ab.position.x, ab.position.z, ab.size.x, ab.size.z).grow(grow)
		if rr.intersects(r):
			out.append(rr)
	return out


func _is_moving(n: Node) -> bool:
	var p: Node = n
	while p != null:
		if p is RigidBody3D or p is CharacterBody3D or p is AnimatableBody3D or p is PathFollow3D:
			return true
		p = p.get_parent()
	return false


func _shape_aabb(col: CollisionObject3D, shape_idx: int) -> AABB:
	var owner_id: int = col.shape_find_owner(shape_idx)
	if owner_id < 0:
		return AABB()
	var owner_node := col.shape_owner_get_owner(owner_id) as Node3D
	var shape: Shape3D = col.shape_owner_get_shape(owner_id, 0)
	if owner_node == null or shape == null:
		return AABB()
	var local: AABB
	if shape is BoxShape3D:
		var s: Vector3 = (shape as BoxShape3D).size
		local = AABB(-s * 0.5, s)
	else:
		local = shape.get_debug_mesh().get_aabb()
	return owner_node.global_transform * local


## Cuts a lot clear of the obstacles: keeps the largest piece left by each cut.
func _fit_lot(lot: Rect2, obstacles: Array[Rect2]) -> Rect2:
	var cur: Rect2 = lot
	var cut: bool = false
	for o in obstacles:
		if not o.intersects(cur):
			continue
		cut = true
		var best := Rect2()
		for p in _subtract_rect(cur, o):
			if p.size.x >= MIN_LOT_M and p.size.y >= MIN_LOT_M and p.get_area() > best.get_area():
				best = p
		cur = best
		if cur.get_area() <= 0.0:
			break
	if cut:
		_stats["lots_cut"] = int(_stats["lots_cut"]) + 1
	return cur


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


# ======================================================================
# Buildings
# ======================================================================

func _floors_for(zone: int, kind: String, hero: bool) -> int:
	var f: int
	if hero:
		f = 38
	elif zone == 0:
		f = _rng.randi_range(3, 8)
	elif zone == 1:
		f = _rng.randi_range(5, 10) if _rng.randf() < 0.6 else _rng.randi_range(11, 16)
	elif kind == "tower":
		f = _rng.randi_range(24, 32)
	elif kind == "slab":
		f = _rng.randi_range(14, 24)
	else:
		f = _rng.randi_range(9, 20)
	return maxi(2, int(round(float(f) * _height_scale)))


## Tiers as [floors, inset]: podium and setbacks (Chicago style) on tall buildings.
func _tiers_for(floors: int, w: float, d: float, kind: String) -> Array:
	if kind == "tower" and floors >= 20:
		var podium: int = _rng.randi_range(3, 6)
		var shaft_inset: float = clampf(minf(w, d) * 0.2, 3.0, 9.0)
		var crown: int = maxi(2, int(round(float(floors) * 0.12)))
		var shaft: int = floors - podium - crown - 2
		return [[podium, 0.0], [shaft, shaft_inset], [crown, shaft_inset + 2.4], [2, shaft_inset + 4.8]]
	if floors >= 14:
		var f2: int = maxi(2, int(round(float(floors) * 0.3)))
		return [[floors - f2 - 2, 0.0], [f2, 2.2], [2, 4.4]]
	if floors >= 6 and _rng.randf() < 0.6:
		return [[floors - 2, 0.0], [2, 2.0]]
	return [[floors, 0.0]]


func _style_for(floors: int) -> int:
	var roll: float = _rng.randf()
	if floors >= 14:
		return STYLE_GLASS if roll < 0.55 else (STYLE_FRAME if roll < 0.9 else STYLE_RIBBON)
	if floors >= 7:
		return STYLE_GLASS if roll < 0.3 else (STYLE_FRAME if roll < 0.7 else STYLE_RIBBON)
	return STYLE_GLASS if roll < 0.15 else (STYLE_FRAME if roll < 0.45 else STYLE_RIBBON)


func _chamfer_of(w: float, d: float) -> float:
	if minf(w, d) < 9.0:
		return 0.0
	return clampf(minf(w, d) * 0.14, 1.2, 3.5)


func _spawn_building(lot: Rect2, zone: int, kind: String, hero: bool) -> void:
	var idx: int = int(_stats["buildings"])
	var r := RandomNumberGenerator.new()
	r.seed = _seed * 31 + idx * 7919 + 17
	var c: Vector2 = lot.get_center()
	var w: float = lot.size.x - _rng.randf_range(0.0, 1.0)
	var d: float = lot.size.y - _rng.randf_range(0.0, 1.0)
	var floors: int = _floors_for(zone, kind, hero)
	var style: int = STYLE_GLASS if hero else _style_for(floors)
	var tiers: Array = _tiers_for(floors, w, d, kind)
	var chamfer: bool = style == STYLE_GLASS and r.randf() < (0.8 if hero else 0.45)
	var fins: bool = style == STYLE_GLASS and not chamfer and r.randf() < 0.45
	var balconies: bool = style == STYLE_RIBBON and r.randf() < 0.7
	var metal_key: String = "light_metal" if r.randf() < 0.5 else "dark_metal"
	var cap_key: String = metal_key if style == STYLE_GLASS else "concrete"
	var wall: Color = WALL_TINTS[_rng.randi() % WALL_TINTS.size()]
	var accent: Color = ACCENT_TINTS[_rng.randi() % ACCENT_TINTS.size()]
	var cool: float = 1.0 if _rng.randf() < 0.3 else 0.0
	var seed_v: float = float(1000 + idx * 7)
	var ctr := Vector3(c.x, 0.0, c.y)

	var base_h: float = 0.0
	var top_w: float = w
	var top_d: float = d
	var top_c: float = 0.0
	var placed: int = 0
	for t in range(tiers.size()):
		var nf: int = int(tiers[t][0])
		var inset: float = float(tiers[t][1])
		var tw: float = w - 2.0 * inset
		var td: float = d - 2.0 * inset
		if nf < 1 or tw < MIN_TIER_M or td < MIN_TIER_M:
			break
		var th: float = float(nf) * FLOOR_H + PARAPET_H
		if t == 0:
			th += GROUND_FLOOR_H
		var c_amt: float = _chamfer_of(tw, td) if chamfer else 0.0
		var st: SurfaceTool = _facade(ctr)
		st.set_color(Color(wall.srgb_to_linear().r, wall.srgb_to_linear().g, wall.srgb_to_linear().b, float(style) / 4.0))
		st.set_custom(0, Color(ctr.x, base_h + th * 0.5, ctr.z, seed_v + float(t)))
		st.set_custom(1, Color(tw, th, td, base_h))
		var acc: Color = accent.srgb_to_linear()
		st.set_custom(2, Color(acc.r, acc.g, acc.b, cool))
		Geo.prism(st, Vector3(ctr.x, base_h, ctr.z), tw, td, th, c_amt)
		_mc.call("_add_box_shape", Vector3(tw, th, td), Vector3(ctr.x, base_h + th * 0.5, ctr.z))
		_mc.call("_add_cap", ctr, base_h + th, tw, td, c_amt, cap_key)
		if fins:
			_mc.call("_add_fins", ctr, maxf(base_h, GROUND_FLOOR_H), base_h + th - 0.3, tw, td, metal_key)
		if balconies:
			_mc.call("_add_balconies", ctr, base_h, base_h + th, tw, td)
		base_h += th + (CAP_H if t < tiers.size() - 1 else 0.0)
		top_w = tw
		top_d = td
		top_c = c_amt
		placed += 1
	if placed == 0:
		return
	var top_h: float = base_h
	_stats["tiers"] = int(_stats["tiers"]) + placed
	_stats["buildings"] = idx + 1
	_stats[["glass", "ribbon", "frame"][style]] = int(_stats[["glass", "ribbon", "frame"][style]]) + 1
	_stats["tallest"] = maxf(float(_stats["tallest"]), top_h + CAP_H)

	# Ground floor canopy toward the street
	var face: Vector3 = _mc.call("_street_face", c) as Vector3
	if face != Vector3.ZERO and r.randf() < 0.8:
		var half: float = w * 0.5 if absf(face.x) > 0.5 else d * 0.5
		var along: float = d if absf(face.x) > 0.5 else w
		var cpos := Vector3(ctr.x, GROUND_FLOOR_H - 1.0, ctr.z) + face * (half + 0.95)
		var csz := Vector3(1.9, 0.16, along * 0.7) if absf(face.x) > 0.5 else Vector3(along * 0.7, 0.16, 1.9)
		Geo.box(_mc.call("_st", "bldg", "dark_metal", cpos) as SurfaceTool, cpos, csz, 0.0, true)
	var roof_y: float = top_h + CAP_H
	# LED line just under the roof edge on glass towers
	if style == STYLE_GLASS and r.randf() < 0.6:
		var led_key: String = "led" if r.randf() < 0.6 else "led_warm"
		Geo.prism(_mc.call("_st", "bldg", led_key, ctr) as SurfaceTool, Vector3(ctr.x, roof_y - CAP_H - 0.75, ctr.z), top_w + 0.24, top_d + 0.24, 0.12, top_c)
	_mc.call("_add_roof_kit", r, ctr, roof_y, top_w, top_d, top_h, style)


func _facade(pos: Vector3) -> SurfaceTool:
	var key: String = "%d|%d" % [floori(pos.x / CHUNK_M), floori(pos.z / CHUNK_M)]
	if not _facade_st.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_custom_format(0, SurfaceTool.CUSTOM_RGBA_FLOAT)
		st.set_custom_format(1, SurfaceTool.CUSTOM_RGBA_FLOAT)
		st.set_custom_format(2, SurfaceTool.CUSTOM_RGBA_FLOAT)
		_facade_st[key] = st
	return _facade_st[key] as SurfaceTool


func _commit_facades() -> void:
	for key in _facade_st.keys():
		var st: SurfaceTool = _facade_st[key]
		var mesh: ArrayMesh = st.commit()
		if mesh == null or mesh.get_surface_count() == 0:
			continue
		var parts: PackedStringArray = str(key).split("|")
		var mi := MeshInstance3D.new()
		mi.name = "CB_Facade_%s_%s" % [parts[0], parts[1]]
		mi.mesh = mesh
		mi.material_override = _facade_mat
		mi.set_meta("vfx_kind", "skip")
		_mc_root.add_child(mi)
	_facade_st.clear()


func get_hud_summary() -> Dictionary:
	return {"module_id": module_id, "display_name": display_name,
		"status": "%d buildings" % int(_stats.get("buildings", 0)) if _built else "not built"}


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
