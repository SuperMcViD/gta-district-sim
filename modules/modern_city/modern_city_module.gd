## Iron Bay v1.9 - Modern City (Claude, 2026-12-12).
## Turns the beautifier's boxy Art Deco blocks into a modern skyline at load time, without editing
## any core file:
##   - glass curtain walls, concrete ribbon windows and frame-grid facades with glass storefronts
##     (one shared shader, so the whole skyline is still drawn with one material)
##   - new silhouettes: chamfered corners, glass towers raised on top of tall blocks, setback caps,
##     vertical fins, balcony slabs, rooftop plant rooms, AC units, masts and helipads
##   - streets: curbs, paved sidewalks, edge lines, zebra crossings and stop lines on every approach,
##     modern street lights with light pools, trees in planters, benches, bins and bus shelters
## Small parts are merged into one mesh per 100 m chunk, and props are MultiMeshes, so the extra
## detail costs very few draw calls. Props have a draw distance and cast no shadows.
## F9 switches between the modern city and the old one (before/after compare).
## v1.10 (Claude, 2026-12-13): road layout cleanup before the streets are dressed. Road ends stop at
## the outer ring of cross roads (no dead-end stubs), parallel duplicate roads (the traffic loop
## roads and the old cross street beside the grid roads) become one road each side of a staggered
## junction with the dropped strip paved as a plaza, every road gets one surface height and the
## same asphalt so markings show on all of them, the old full-length yellow lines are replaced by
## centre lines that stop clear of crossings, beautifier props standing in a road are moved to the
## kerb, and the ground is extended under roads that ran past its edge. F9 restores the old layout.
extends "res://scripts/core/activity_module.gd"

const Geo = preload("res://modules/modern_city/mc_geo.gd")
const VERSION: String = "v1.11"
const FACADE_SHADER: String = "res://modules/modern_city/shaders/mc_facade.gdshader"
const PAVER_SHADER: String = "res://modules/modern_city/shaders/mc_paver.gdshader"
const POOL_SHADER: String = "res://modules/modern_city/shaders/mc_light_pool.gdshader"
const FOLIAGE_SHADER: String = "res://modules/modern_city/shaders/mc_foliage.gdshader"
const BARK_DIFF_TEX: String = "res://assets/models/city/nature/island_tree_01/textures/island_tree_01_diff_2k.jpg"
const BARK_NORM_TEX: String = "res://assets/models/city/nature/island_tree_01/textures/island_tree_01_nor_gl_2k.jpg"
const TOGGLE_ACTION: String = "modern_city_toggle"
const SELF_BIND_DELAY_SEC: float = 3.5
const CHUNK_M: float = 100.0
const LAND_WEST_EDGE: float = -47.0
const GROUND_FLOOR_H: float = 4.6
const FLOOR_H: float = 3.4
const PARAPET_H: float = 1.2
const CAP_H: float = 0.22
const PARAMS: PackedStringArray = ["wall_tint", "accent_tint", "glow_tint", "bsize", "tier_base", "seed", "mc_style"]
const STYLE_GLASS: int = 0
const STYLE_RIBBON: int = 1
const STYLE_FRAME: int = 2
const ROAD_TOP_V: float = 0.035
const ROAD_TOP_H: float = 0.036
const DUP_GAP_M: float = 3.0
const CENTER_CUT_M: float = 5.2
const PLAZA_H: float = 0.075
const PROP_MOVE_PREFIXES: PackedStringArray = ["FireHydrant", "RoadBarrier", "CoastalRock"]
const GROUND_EXT_NAME: String = "ModernCityGroundExtension"
const GROUND_EXT_MARGIN_M: float = 60.0

var _bind_root: Node = null
var _beautifier: Node = null
var _built: bool = false
var _building: bool = false
var _enabled: bool = true
var _root: Node3D = null
var _body: StaticBody3D = null
var _tier_records: Array[Dictionary] = []
var _hidden: Array[Node3D] = []
var _facade_mat: ShaderMaterial = null
var _pool_mat: ShaderMaterial = null
var _mats: Dictionary = {}
var _glow: Array[Dictionary] = []   # {mat, day, night, kind}
var _night: float = -1.0
var _tick: float = 0.0
var _roads: Array[Rect2] = []
var _road_nodes: Array[MeshInstance3D] = []   # parallel to _roads
var _one_way: Array[bool] = []                # parallel to _roads (traffic loop roads)
var _road_edits: Array[Dictionary] = []       # {node, mesh_orig, mesh_new, xf_orig, xf_new, mat_orig, mat_new}
var _lane_edits: Array[Dictionary] = []       # {node, curve_orig, curve_new}
var _prop_moves: Array[Dictionary] = []       # {node, xf_orig, xf_new}
var _plazas: Array[Rect2] = []
var _curb_cuts: Array[Rect2] = []             # driveway/causeway curb openings
var _chunk_st: Dictionary = {}      # "cat|mat|cx|cz" -> SurfaceTool
var _props: Dictionary = {}         # type -> {"cx|cz": [ [Transform3D, Color], ... ]}
var _stats: Dictionary = {}


func _init() -> void:
	module_id = "modern_city"
	display_name = "Modern City"


func _ready() -> void:
	print("ModernCity %s: module loaded" % VERSION)
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	if not InputMap.has_action(TOGGLE_ACTION):
		InputMap.add_action(TOGGLE_ACTION)
		var ev := InputEventKey.new()
		ev.keycode = KEY_F9
		InputMap.action_add_event(TOGGLE_ACTION, ev)
	get_tree().create_timer(SELF_BIND_DELAY_SEC, true).timeout.connect(_self_bind)


## Called by the world loader on every bind_world().
func register_world_nodes(root):
	_bind_root = root
	if _built and not is_instance_valid(_root):
		_reset_state()
	call_deferred("_start_build", 0)


func _self_bind() -> void:
	if not _built and not _building:
		_start_build(0)


func _reset_state() -> void:
	_built = false
	_root = null
	_body = null
	_tier_records.clear()
	_hidden.clear()
	_roads.clear()
	_road_nodes.clear()
	_one_way.clear()
	_road_edits.clear()
	_lane_edits.clear()
	_prop_moves.clear()
	_plazas.clear()
	_curb_cuts.clear()
	_chunk_st.clear()
	_props.clear()
	_glow.clear()
	_mats.clear()
	_night = -1.0
	set_process(false)


func _start_build(attempt: int) -> void:
	if _built and is_instance_valid(_root):
		return
	if not is_inside_tree():
		return
	_building = true
	var scene: Node = _bind_root if is_instance_valid(_bind_root) else get_tree().current_scene
	_beautifier = _find_beautifier(scene)
	var city: Node3D = null
	if _beautifier != null:
		city = _beautifier.get_node_or_null("DecoCity") as Node3D
	if city == null or city.get_child_count() == 0:
		if attempt < 12:
			get_tree().create_timer(0.5, true).timeout.connect(_start_build.bind(attempt + 1))
		else:
			_building = false
			print("ModernCity %s: city not found, nothing changed" % VERSION)
		return
	_build(city, scene)
	_building = false


func _build(city: Node3D, scene: Node) -> void:
	var t0: int = Time.get_ticks_msec()
	_stats = {"glass": 0, "ribbon": 0, "frame": 0, "chamfered": 0, "towers": 0, "tallest": 0.0, "props": 0, "crossings": 0,
		"trimmed": 0, "merged": 0, "plazas": 0, "props_moved": 0, "stripes_hidden": 0, "ground_ext": 0}
	_make_materials()
	_root = Node3D.new()
	_root.name = "ModernCityV19"
	_beautifier.add_child(_root)
	_root.global_transform = Transform3D.IDENTITY
	_body = StaticBody3D.new()
	_body.name = "ModernCityColliders"
	_body.collision_layer = 1
	_body.collision_mask = 0
	_root.add_child(_body)

	_collect_roads(scene)
	_cleanup_roads(scene)
	for holder in city.get_children():
		if holder is Node3D and str(holder.name).begins_with("DecoBldg"):
			_modernize_building(holder as Node3D)
	_build_streets()
	_move_props_out_of_roads()
	_commit_chunks()
	_commit_props()
	_built = true
	_enabled = true
	_update_glow(true)
	set_process(true)
	print("ModernCity %s: %d buildings restyled (%d glass, %d concrete ribbon, %d frame grid), %d chamfered, %d towers raised (tallest %d m), %d roads, %d crossings, %d street props, built in %d ms. F9 = before/after" % [
		VERSION, int(_stats["glass"]) + int(_stats["ribbon"]) + int(_stats["frame"]), _stats["glass"], _stats["ribbon"], _stats["frame"],
		_stats["chamfered"], _stats["towers"], int(_stats["tallest"]), _roads.size(), _stats["crossings"], _stats["props"], Time.get_ticks_msec() - t0])
	print("ModernCity %s: road cleanup: %d road ends trimmed, %d duplicate roads merged, %d plaza strips, %d old stripes hidden, %d props moved out of roads, ground extended %d" % [
		VERSION, _stats["trimmed"], _stats["merged"], _stats["plazas"], _stats["stripes_hidden"], _stats["props_moved"], _stats["ground_ext"]])


# ======================================================================
# Materials
# ======================================================================

func _std(col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	return m


func _emissive(col: Color, emit: Color, day: float, night: float, kind: String) -> StandardMaterial3D:
	var m := _std(col, 0.4, 0.0)
	m.emission_enabled = true
	m.emission = emit
	m.emission_energy_multiplier = night
	_glow.append({"mat": m, "day": day, "night": night, "kind": kind})
	return m


func _make_materials() -> void:
	_facade_mat = ShaderMaterial.new()
	_facade_mat.shader = load(FACADE_SHADER) as Shader
	_mats["roof"] = _std(Color(0.40, 0.41, 0.42), 0.6, 0.4)
	_mats["dark_metal"] = _std(Color(0.07, 0.075, 0.08), 0.35, 0.7)
	_mats["light_metal"] = _std(Color(0.62, 0.64, 0.66), 0.3, 0.85)
	_mats["concrete"] = _std(Color(0.72, 0.71, 0.68), 0.85, 0.0)
	_mats["curb"] = _std(Color(0.64, 0.63, 0.60), 0.8, 0.0)
	_mats["marking"] = _std(Color(0.90, 0.90, 0.88), 0.6, 0.0)
	_mats["marking_yellow"] = _std(Color(0.92, 0.78, 0.24), 0.6, 0.0)
	_mats["helipad"] = _std(Color(0.16, 0.17, 0.18), 0.7, 0.0)
	_mats["wood"] = _std(Color(0.47, 0.31, 0.18), 0.7, 0.0)
	var trunk_mat := _std(Color(0.75, 0.70, 0.65), 0.92, 0.0)
	if ResourceLoader.exists(BARK_DIFF_TEX):
		trunk_mat.albedo_texture = load(BARK_DIFF_TEX) as Texture2D
		trunk_mat.uv1_scale = Vector3(2.0, 2.0, 1.0)
	else:
		trunk_mat.albedo_color = Color(0.30, 0.22, 0.15)
	if ResourceLoader.exists(BARK_NORM_TEX):
		trunk_mat.normal_enabled = true
		trunk_mat.normal_texture = load(BARK_NORM_TEX) as Texture2D
		trunk_mat.normal_scale = 1.15
	_mats["trunk"] = trunk_mat
	var foliage_shader: Shader = load(FOLIAGE_SHADER) as Shader
	if foliage_shader != null:
		var leaf_sh := ShaderMaterial.new()
		leaf_sh.shader = foliage_shader
		_mats["leaf"] = leaf_sh
	else:
		var leaf := _std(Color(0.30, 0.52, 0.26), 0.85, 0.0)
		leaf.vertex_color_use_as_albedo = true
		_mats["leaf"] = leaf
	var glass := _std(Color(0.55, 0.70, 0.75, 0.3), 0.05, 0.2)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mats["glass"] = glass
	var paver := ShaderMaterial.new()
	paver.shader = load(PAVER_SHADER) as Shader
	_mats["paver"] = paver
	_mats["lamp_head"] = _emissive(Color(1.0, 0.96, 0.88), Color(1.0, 0.88, 0.66), 0.3, 4.0, "lamp")
	_mats["beacon"] = _emissive(Color(0.6, 0.05, 0.05), Color(1.0, 0.1, 0.08), 1.0, 4.0, "beacon")
	_mats["ad"] = _emissive(Color(0.9, 0.95, 1.0), Color(0.75, 0.9, 1.0), 0.6, 2.4, "ad")
	_mats["led"] = _emissive(Color(0.2, 0.8, 0.9), Color(0.25, 0.9, 1.0), 0.8, 3.0, "led")
	_mats["led_warm"] = _emissive(Color(0.9, 0.6, 0.3), Color(1.0, 0.62, 0.3), 0.8, 3.0, "led")
	_pool_mat = ShaderMaterial.new()
	_pool_mat.shader = load(POOL_SHADER) as Shader


## Lights follow Photoreal's active look (day=0, sunset=0.38, night=1.0) when enabled,
## falling back to the beautifier's L key (Neon Dusk vs Golden Sunset) when Photoreal is off.
func _update_glow(force: bool) -> void:
	var target: float = -1.0
	var reg: Node = get_node_or_null("/root/ModuleRegistry")
	if reg != null and reg.has_method("get_module"):
		var pr: Variant = reg.call("get_module", "photoreal")
		if pr is Node and is_instance_valid(pr as Node):
			var pn: Node = pr as Node
			if bool(pn.get("_enabled")) and bool(pn.get("_applied")):
				var lid: String = str(pn.get("_look_id"))
				match lid:
					"day":
						target = 0.0
					"sunset":
						target = 0.38
					"night":
						target = 1.0
	if target < 0.0:
		var dusk: bool = true
		if is_instance_valid(_beautifier) and "_is_dusk" in _beautifier:
			dusk = bool(_beautifier.get("_is_dusk"))
		target = 1.0 if dusk else 0.12
	if _night < 0.0:
		_night = target
	var nv: float = move_toward(_night, target, 0.25)
	if not force and is_equal_approx(nv, _night):
		return
	_night = nv
	if _facade_mat != null:
		_facade_mat.set_shader_parameter("night_glow", _night)
	if _pool_mat != null:
		_pool_mat.set_shader_parameter("intensity", 0.5 * _night)
	for g in _glow:
		var m: StandardMaterial3D = g["mat"]
		m.emission_energy_multiplier = lerpf(float(g["day"]), float(g["night"]), _night)


func _process(delta: float) -> void:
	if not _built:
		return
	if not is_instance_valid(_root):
		_reset_state()
		return
	_tick += delta
	if _tick < 0.25:
		return
	_tick = 0.0
	_update_glow(false)


func _unhandled_input(event: InputEvent) -> void:
	if _built and is_instance_valid(_root) and event.is_action_pressed(TOGGLE_ACTION):
		_set_enabled(not _enabled)
		var eb: Node = get_node_or_null("/root/EventBus")
		if eb != null and eb.has_method("notify"):
			eb.call("notify", "Modern City: %s" % ("ON" if _enabled else "OFF (old look)"), 1.6)


func _set_enabled(on: bool) -> void:
	_enabled = on
	for rec in _tier_records:
		_apply_tier(rec, on)
	for n in _hidden:
		if is_instance_valid(n):
			n.visible = not on
	_root.visible = on
	_body.collision_layer = 1 if on else 0
	for rec in _road_edits:
		var rmi := rec["node"] as MeshInstance3D
		if is_instance_valid(rmi):
			rmi.mesh = (rec["mesh_new"] if on else rec["mesh_orig"]) as Mesh
			rmi.global_transform = (rec["xf_new"] if on else rec["xf_orig"]) as Transform3D
			rmi.material_override = (rec["mat_new"] if on else rec["mat_orig"]) as Material
	for rec in _lane_edits:
		var ln := rec["node"] as Path3D
		if is_instance_valid(ln):
			ln.curve = (rec["curve_new"] if on else rec["curve_orig"]) as Curve3D
	_resnap_traffic_cars()
	for rec in _prop_moves:
		var pn := rec["node"] as Node3D
		if is_instance_valid(pn):
			pn.global_transform = (rec["xf_new"] if on else rec["xf_orig"]) as Transform3D
	print("ModernCity %s: %s" % [VERSION, "modern look ON" if on else "old look (F9 to switch back)"])


func _hide(n: Node) -> void:
	var n3 := n as Node3D
	if n3 == null or not n3.visible:
		return
	n3.visible = false
	_hidden.append(n3)


# ======================================================================
# Chunked geometry
# ======================================================================

func _st(cat: String, mat_key: String, pos: Vector3) -> SurfaceTool:
	var key: String = "%s|%s|%d|%d" % [cat, mat_key, floori(pos.x / CHUNK_M), floori(pos.z / CHUNK_M)]
	if not _chunk_st.has(key):
		_chunk_st[key] = Geo.begin()
	return _chunk_st[key] as SurfaceTool


func _commit_chunks() -> void:
	var groups: Dictionary = {}
	for key in _chunk_st.keys():
		var parts: PackedStringArray = str(key).split("|")
		var gk: String = "%s|%s|%s" % [parts[0], parts[2], parts[3]]
		if not groups.has(gk):
			groups[gk] = []
		(groups[gk] as Array).append([parts[1], _chunk_st[key]])
	for gk in groups.keys():
		var mesh := ArrayMesh.new()
		for entry in groups[gk]:
			Geo.commit_to(entry[1] as SurfaceTool, mesh, _mats[str(entry[0])] as Material)
		if mesh.get_surface_count() == 0:
			continue
		var parts: PackedStringArray = str(gk).split("|")
		var mi := MeshInstance3D.new()
		mi.name = "MC_%s_%s_%s" % [parts[0], parts[1], parts[2]]
		mi.mesh = mesh
		mi.set_meta("vfx_kind", "skip")
		if parts[0] == "street":
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visibility_range_end = 330.0
			mi.visibility_range_end_margin = 20.0
		elif parts[0] == "roof":
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_root.add_child(mi)
	_chunk_st.clear()


func _add_prop(type: String, xf: Transform3D, col: Color = Color.WHITE) -> void:
	if not _props.has(type):
		_props[type] = {}
	var ck: String = "%d|%d" % [floori(xf.origin.x / CHUNK_M), floori(xf.origin.z / CHUNK_M)]
	var per: Dictionary = _props[type]
	if not per.has(ck):
		per[ck] = []
	(per[ck] as Array).append([xf, col])
	_stats["props"] = int(_stats["props"]) + 1


func _commit_props() -> void:
	for type in _props.keys():
		var mesh: Mesh = _prop_mesh(str(type))
		if mesh == null:
			continue
		var per: Dictionary = _props[type]
		for ck in per.keys():
			var items: Array = per[ck]
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = (type == "tree")
			mm.mesh = mesh
			mm.instance_count = items.size()
			for i in range(items.size()):
				mm.set_instance_transform(i, items[i][0] as Transform3D)
				if mm.use_colors:
					mm.set_instance_color(i, items[i][1] as Color)
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "MC_%s_%s" % [type, str(ck).replace("|", "_")]
			mmi.multimesh = mm
			mmi.set_meta("vfx_kind", "skip")
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if type == "tree" else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mmi.visibility_range_end = 200.0 if (type == "pool" or type == "tree") else 280.0
			mmi.visibility_range_end_margin = 20.0
			_root.add_child(mmi)
	_props.clear()


## Adds one surface per material key that has geometry.
func _mesh_from(parts: Dictionary) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for key in parts.keys():
		Geo.commit_to(parts[key] as SurfaceTool, mesh, _mats[str(key)] as Material)
	return mesh


## Prop meshes face local +X toward the road.
func _prop_mesh(type: String) -> Mesh:
	if type == "pool":
		var pm := PlaneMesh.new()
		pm.size = Vector2(13.0, 13.0)
		pm.material = _pool_mat
		return pm
	var parts: Dictionary = {}
	if type == "lamp":
		var metal: SurfaceTool = Geo.begin()
		Geo.cylinder(metal, Vector3.ZERO, 0.22, 0.35, 8)
		Geo.cylinder(metal, Vector3(0.0, 0.35, 0.0), 0.09, 7.3, 8)
		Geo.box(metal, Vector3(0.95, 7.58, 0.0), Vector3(1.9, 0.1, 0.12))
		var head: SurfaceTool = Geo.begin()
		Geo.box(head, Vector3(1.9, 7.48, 0.0), Vector3(0.75, 0.1, 0.32), 0.0, true)
		parts = {"dark_metal": metal, "lamp_head": head}
	elif type == "tree":
		var pot: SurfaceTool = Geo.begin()
		Geo.cylinder(pot, Vector3.ZERO, 0.78, 0.44, 12)
		var trunk: SurfaceTool = Geo.begin()
		# Smooth tapered main trunk with slight organic lean + 4 spreading primary boughs
		Geo.tapered_branch(trunk, Vector3(0.0, 0.35, 0.0), Vector3(0.06, 2.25, -0.04), 0.20, 0.14, 8)
		Geo.tapered_branch(trunk, Vector3(0.06, 2.20, -0.04), Vector3(0.02, 4.15, 0.03), 0.14, 0.075, 7)
		Geo.tapered_branch(trunk, Vector3(0.05, 2.55, -0.02), Vector3(1.15, 3.85, 0.55), 0.09, 0.04, 6)
		Geo.tapered_branch(trunk, Vector3(0.04, 2.75, 0.00), Vector3(-1.10, 4.00, 0.45), 0.085, 0.038, 6)
		Geo.tapered_branch(trunk, Vector3(0.03, 2.95, 0.01), Vector3(0.35, 4.20, -1.15), 0.08, 0.035, 6)
		Geo.tapered_branch(trunk, Vector3(0.03, 3.15, 0.02), Vector3(-0.55, 4.45, -0.85), 0.075, 0.032, 6)
		var leaf: SurfaceTool = Geo.begin()
		var crown_ctr := Vector3(0.0, 4.55, 0.0)
		# Multi-cluster botanical sprig cards (~174 tris total per tree; sharp at all distances)
		Geo.foliage_cluster(leaf, crown_ctr, Vector3(0.0, 4.85, 0.0), Vector3(1.45, 1.05, 1.45), 18, 1.35, 11)
		Geo.foliage_cluster(leaf, crown_ctr, Vector3(1.10, 4.05, 0.50), Vector3(1.05, 0.78, 1.05), 10, 1.20, 23)
		Geo.foliage_cluster(leaf, crown_ctr, Vector3(-1.05, 4.15, 0.42), Vector3(1.05, 0.80, 1.05), 10, 1.20, 37)
		Geo.foliage_cluster(leaf, crown_ctr, Vector3(0.32, 4.30, -1.08), Vector3(1.00, 0.78, 1.00), 10, 1.18, 53)
		Geo.foliage_cluster(leaf, crown_ctr, Vector3(-0.50, 4.60, -0.78), Vector3(0.95, 0.78, 0.95), 10, 1.15, 71)
		parts = {"concrete": pot, "trunk": trunk, "leaf": leaf}
	elif type == "bench":
		var seat: SurfaceTool = Geo.begin()
		Geo.box(seat, Vector3(0.0, 0.46, 0.0), Vector3(0.45, 0.07, 1.8))
		Geo.box(seat, Vector3(-0.22, 0.76, 0.0), Vector3(0.06, 0.45, 1.8))
		var legs: SurfaceTool = Geo.begin()
		for z: float in [-0.75, 0.75]:
			Geo.box(legs, Vector3(-0.02, 0.22, z), Vector3(0.45, 0.44, 0.06))
		parts = {"wood": seat, "dark_metal": legs}
	elif type == "bin":
		var bin: SurfaceTool = Geo.begin()
		Geo.cylinder(bin, Vector3.ZERO, 0.27, 0.95, 10)
		parts = {"dark_metal": bin}
	elif type == "shelter":
		var frame: SurfaceTool = Geo.begin()
		for px: float in [-0.75, 0.7]:
			for pz: float in [-2.0, 2.0]:
				Geo.box(frame, Vector3(px, 1.25, pz), Vector3(0.08, 2.5, 0.08))
		Geo.box(frame, Vector3(0.0, 2.55, 0.0), Vector3(1.8, 0.1, 4.4), 0.0, true)
		var glass: SurfaceTool = Geo.begin()
		Geo.box(glass, Vector3(-0.78, 1.35, 0.0), Vector3(0.03, 2.0, 3.9))
		Geo.box(glass, Vector3(-0.05, 1.35, 2.0), Vector3(1.35, 2.0, 0.03))
		var ad: SurfaceTool = Geo.begin()
		Geo.box(ad, Vector3(-0.05, 1.3, -2.0), Vector3(1.3, 1.8, 0.1))
		var seat2: SurfaceTool = Geo.begin()
		Geo.box(seat2, Vector3(-0.5, 0.48, 0.4), Vector3(0.4, 0.06, 2.4))
		parts = {"dark_metal": frame, "glass": glass, "ad": ad, "wood": seat2}
	if parts.is_empty():
		return null
	return _mesh_from(parts)


# ======================================================================
# Buildings
# ======================================================================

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

func _modernize_building(holder: Node3D) -> void:
	var idx: int = int(str(holder.name).get_slice("_", 1))
	var tiers: Array[MeshInstance3D] = []
	var crown: MeshInstance3D = null
	for c in holder.get_children():
		var nm: String = str(c.name)
		if not (c is MeshInstance3D):
			continue
		if nm.begins_with("Tier") and (c as MeshInstance3D).mesh is BoxMesh:
			tiers.append(c as MeshInstance3D)
		elif nm.begins_with("Cornice") or nm == "Spire" or nm == "SpireNeon":
			_hide(c)
		elif nm == "NeonCrown":
			crown = c as MeshInstance3D
	if tiers.is_empty():
		return
	tiers.sort_custom(func(a: MeshInstance3D, b: MeshInstance3D) -> bool: return a.position.y < b.position.y)

	var r := RandomNumberGenerator.new()
	r.seed = 7919 * idx + 104729
	var hpos: Vector3 = holder.global_position
	var last: MeshInstance3D = tiers[tiers.size() - 1]
	var last_size: Vector3 = (last.mesh as BoxMesh).size
	var top_h: float = last.position.y + last_size.y * 0.5

	# Style and silhouette
	var style: int = STYLE_RIBBON
	var chamfer: bool = false
	var ext_floors: int = 0
	var fins: bool = false
	var balconies: bool = false
	var roll: float = r.randf()
	if top_h >= 34.0:
		style = STYLE_GLASS
		chamfer = r.randf() < 0.55
		if r.randf() < 0.7:
			ext_floors = r.randi_range(6, 20)
	elif top_h >= 17.0:
		style = STYLE_GLASS if roll < 0.45 else (STYLE_FRAME if roll < 0.75 else STYLE_RIBBON)
		chamfer = style == STYLE_GLASS and r.randf() < 0.4
		if style != STYLE_RIBBON and r.randf() < 0.35:
			ext_floors = r.randi_range(3, 9)
	else:
		style = STYLE_GLASS if roll < 0.2 else (STYLE_FRAME if roll < 0.55 else STYLE_RIBBON)
	if style == STYLE_GLASS and not chamfer:
		fins = r.randf() < 0.45
	if style == STYLE_RIBBON:
		balconies = r.randf() < 0.7
	_stats[["glass", "ribbon", "frame"][style]] = int(_stats[["glass", "ribbon", "frame"][style]]) + 1
	if chamfer:
		_stats["chamfered"] = int(_stats["chamfered"]) + 1
	var metal_key: String = "light_metal" if r.randf() < 0.5 else "dark_metal"
	var cap_key: String = metal_key if style == STYLE_GLASS else "concrete"

	# Read the base tier size now: _apply_tier() below can swap tiers[0].mesh for a
	# chamfered ArrayMesh, and a later `as BoxMesh` cast would then return null (line 489 error).
	var base_size: Vector3 = (tiers[0].mesh as BoxMesh).size

	# Restyle each existing tier
	for t in tiers:
		var size: Vector3 = (t.mesh as BoxMesh).size
		var c_amt: float = _chamfer_of(size.x, size.z) if chamfer else 0.0
		var rec: Dictionary = {"node": t, "old_mesh": t.mesh, "old_mat": t.material_override, "new_mesh": t.mesh}
		if c_amt > 0.0:
			var st: SurfaceTool = Geo.begin()
			Geo.prism(st, Vector3(0.0, -size.y * 0.5, 0.0), size.x, size.z, size.y, c_amt)
			var pm := ArrayMesh.new()
			Geo.commit_to(st, pm, _facade_mat)
			rec["new_mesh"] = pm
		_tier_records.append(rec)
		_apply_tier(rec, true)
		_safe_set_instance_shader_param(t, &"mc_style", float(style))
		var bottom_y: float = hpos.y + t.position.y - size.y * 0.5
		var top_y: float = bottom_y + size.y
		var ctr := Vector3(hpos.x + t.position.x, 0.0, hpos.z + t.position.z)
		_add_cap(ctr, top_y, size.x, size.z, c_amt, cap_key)
		if fins:
			_add_fins(ctr, maxf(bottom_y, GROUND_FLOOR_H), top_y - 0.3, size.x, size.z, metal_key)
		if balconies:
			_add_balconies(ctr, bottom_y, top_y, size.x, size.z)

	# Ground floor canopy toward the street (base_size was read before the restyle loop)
	var face: Vector3 = _street_face(Vector2(hpos.x, hpos.z))
	if face != Vector3.ZERO and r.randf() < 0.8:
		var half: float = base_size.x * 0.5 if absf(face.x) > 0.5 else base_size.z * 0.5
		var along: float = base_size.z if absf(face.x) > 0.5 else base_size.x
		var cpos := Vector3(hpos.x, GROUND_FLOOR_H - 1.0, hpos.z) + face * (half + 0.95)
		var csz := Vector3(1.9, 0.16, along * 0.7) if absf(face.x) > 0.5 else Vector3(along * 0.7, 0.16, 1.9)
		Geo.box(_st("bldg", "dark_metal", cpos), cpos, csz, 0.0, true)

	# Glass tower raised on top
	var top_w: float = last_size.x
	var top_d: float = last_size.z
	var top_c: float = _chamfer_of(top_w, top_d) if chamfer else 0.0
	if ext_floors > 0:
		var inset: float = 1.2 if minf(top_w, top_d) > 14.0 else 0.0
		var ew: float = top_w - 2.0 * inset
		var ed: float = top_d - 2.0 * inset
		var eh: float = float(ext_floors) * FLOOR_H + PARAPET_H
		var base_y: float = hpos.y + top_h + CAP_H
		var ctr := Vector3(hpos.x + last.position.x, 0.0, hpos.z + last.position.z)
		var ec: float = _chamfer_of(ew, ed) if chamfer else 0.0
		var mi := MeshInstance3D.new()
		mi.name = "MC_Tower_%02d" % idx
		if ec > 0.0:
			var st2: SurfaceTool = Geo.begin()
			Geo.prism(st2, Vector3(0.0, -eh * 0.5, 0.0), ew, ed, eh, ec)
			var pm2 := ArrayMesh.new()
			Geo.commit_to(st2, pm2, _facade_mat)
			mi.mesh = pm2
		else:
			var bm := BoxMesh.new()
			bm.size = Vector3(ew, eh, ed)
			mi.mesh = bm
		mi.material_override = _facade_mat
		mi.set_meta("vfx_kind", "skip")
		_root.add_child(mi)
		mi.global_position = ctr + Vector3(0.0, base_y + eh * 0.5, 0.0)
		if last.material_override is ShaderMaterial:
			for p in ["wall_tint", "accent_tint", "glow_tint"]:
				var v: Variant = last.get_instance_shader_parameter(p)
				if v != null:
					_safe_set_instance_shader_param(mi, p, v)
		_safe_set_instance_shader_param(mi, &"bsize", Vector3(ew, eh, ed))
		_safe_set_instance_shader_param(mi, &"tier_base", base_y)
		_safe_set_instance_shader_param(mi, &"seed", float(idx * 7 + 5))
		_safe_set_instance_shader_param(mi, &"mc_style", float(STYLE_GLASS))
		_add_box_shape(Vector3(ew, eh, ed), ctr + Vector3(0.0, base_y + eh * 0.5, 0.0))
		_add_cap(ctr, base_y + eh, ew, ed, ec, metal_key)
		if fins:
			_add_fins(ctr, base_y, base_y + eh - 0.3, ew, ed, metal_key)
		top_h = top_h + CAP_H + eh
		top_w = ew
		top_d = ed
		top_c = ec
		_stats["towers"] = int(_stats["towers"]) + 1
		if crown != null:
			_hide(crown)
			crown = null
	elif crown != null and chamfer:
		_hide(crown)
		crown = null
	_stats["tallest"] = maxf(float(_stats["tallest"]), top_h)

	var roof_y: float = hpos.y + top_h + CAP_H
	var rc := Vector3(hpos.x + last.position.x, 0.0, hpos.z + last.position.z)
	# LED line just under the roof edge on modern towers that lost the old neon crown
	if crown == null and style == STYLE_GLASS and r.randf() < 0.6:
		Geo.prism(_st("bldg", "led" if r.randf() < 0.6 else "led_warm", rc), Vector3(rc.x, roof_y - CAP_H - 0.75, rc.z), top_w + 0.24, top_d + 0.24, 0.12, top_c)
	_add_roof_kit(r, rc, roof_y, top_w, top_d, top_h, style)


func _apply_tier(rec: Dictionary, on: bool) -> void:
	var mi: MeshInstance3D = rec["node"] as MeshInstance3D
	if not is_instance_valid(mi):
		return
	var vals: Dictionary = {}
	if mi.material_override is ShaderMaterial:
		for p in PARAMS:
			vals[p] = mi.get_instance_shader_parameter(p)
	mi.mesh = rec["new_mesh"] if on else rec["old_mesh"]
	mi.material_override = _facade_mat if on else rec["old_mat"]
	for p in vals.keys():
		if vals[p] != null and (on or p != "mc_style"):
			_safe_set_instance_shader_param(mi, p, vals[p])


func _chamfer_of(w: float, d: float) -> float:
	if minf(w, d) < 9.0:
		return 0.0
	return clampf(minf(w, d) * 0.14, 1.2, 3.5)


func _add_box_shape(size: Vector3, center: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	_body.add_child(cs)
	cs.global_position = center


func _add_cap(ctr: Vector3, top_y: float, w: float, d: float, c: float, key: String) -> void:
	Geo.prism(_st("bldg", key, ctr), Vector3(ctr.x, top_y, ctr.z), w + 0.3, d + 0.3, CAP_H, c + 0.1 if c > 0.0 else 0.0)


func _add_fins(ctr: Vector3, y0: float, y1: float, w: float, d: float, key: String) -> void:
	if y1 - y0 < 3.0:
		return
	var st: SurfaceTool = _st("bldg", key, ctr)
	var hgt: float = y1 - y0
	var yc: float = (y0 + y1) * 0.5
	var nx: int = maxi(1, int(w / 3.0))
	var nz: int = maxi(1, int(d / 3.0))
	for i in range(nx + 1):
		var x: float = -w * 0.5 + w * float(i) / float(nx)
		for s: float in [-1.0, 1.0]:
			Geo.box(st, Vector3(ctr.x + x, yc, ctr.z + s * (d * 0.5 + 0.28)), Vector3(0.18, hgt, 0.56))
	for j in range(1, nz):
		var z: float = -d * 0.5 + d * float(j) / float(nz)
		for s: float in [-1.0, 1.0]:
			Geo.box(st, Vector3(ctr.x + s * (w * 0.5 + 0.28), yc, ctr.z + z), Vector3(0.56, hgt, 0.18))


func _add_balconies(ctr: Vector3, y0: float, y1: float, w: float, d: float) -> void:
	var slab: SurfaceTool = _st("bldg", "concrete", ctr)
	var rail: SurfaceTool = _st("bldg", "dark_metal", ctr)
	var k: int = 0
	while true:
		var y: float = GROUND_FLOOR_H + float(k) * FLOOR_H
		k += 1
		if y > y1 - PARAPET_H - 0.5:
			break
		if y < y0 + 0.5:
			continue
		Geo.box(slab, Vector3(ctr.x, y, ctr.z), Vector3(w + 1.6, 0.2, d + 1.6), 0.0, true)
		var ry: float = y + 1.0
		Geo.box(rail, Vector3(ctr.x, ry, ctr.z + d * 0.5 + 0.76), Vector3(w + 1.6, 0.05, 0.05))
		Geo.box(rail, Vector3(ctr.x, ry, ctr.z - d * 0.5 - 0.76), Vector3(w + 1.6, 0.05, 0.05))
		Geo.box(rail, Vector3(ctr.x + w * 0.5 + 0.76, ry, ctr.z), Vector3(0.05, 0.05, d + 1.6))
		Geo.box(rail, Vector3(ctr.x - w * 0.5 - 0.76, ry, ctr.z), Vector3(0.05, 0.05, d + 1.6))


func _add_roof_kit(r: RandomNumberGenerator, rc: Vector3, y: float, w: float, d: float, top_h: float, style: int) -> void:
	var roof: SurfaceTool = _st("roof", "roof", rc)
	var lim_x: float = maxf(0.0, w * 0.5 - 2.0)
	var lim_z: float = maxf(0.0, d * 0.5 - 2.0)
	if minf(w, d) > 9.0:
		var pw: float = w * r.randf_range(0.3, 0.48)
		var pd: float = d * r.randf_range(0.3, 0.45)
		var ph: float = r.randf_range(2.6, 3.8)
		var px: float = r.randf_range(-1.0, 1.0) * maxf(0.0, w * 0.5 - pw * 0.5 - 1.5)
		var pz: float = r.randf_range(-1.0, 1.0) * maxf(0.0, d * 0.5 - pd * 0.5 - 1.5)
		Geo.box(_st("bldg", "roof", rc), Vector3(rc.x + px, y + ph * 0.5, rc.z + pz), Vector3(pw, ph, pd))
	var n_ac: int = clampi(int(w * d / 60.0), 1, 7)
	for i in range(n_ac):
		var yaw: float = 0.0 if r.randf() < 0.5 else PI * 0.5
		Geo.box(roof, Vector3(rc.x + r.randf_range(-lim_x, lim_x), y + 0.55, rc.z + r.randf_range(-lim_z, lim_z)), Vector3(1.8, 1.1, 1.2), yaw)
	if top_h > 75.0 and minf(w, d) > 12.0 and r.randf() < 0.5:
		var hr: float = minf(w, d) * 0.32
		Geo.cylinder(_st("roof", "led", rc), Vector3(rc.x, y + 0.05, rc.z), hr + 0.18, 0.2, 16)
		Geo.cylinder(_st("roof", "helipad", rc), Vector3(rc.x, y + 0.05, rc.z), hr, 0.28, 16)
	elif top_h > 30.0:
		var mh: float = r.randf_range(7.0, 14.0)
		var mx: float = rc.x + r.randf_range(-lim_x, lim_x) * 0.5
		var mz: float = rc.z + r.randf_range(-lim_z, lim_z) * 0.5
		Geo.cylinder(_st("bldg", "light_metal", rc), Vector3(mx, y, mz), 0.18, mh, 6)
		Geo.box(_st("roof", "beacon", rc), Vector3(mx, y + mh + 0.2, mz), Vector3(0.4, 0.4, 0.4), 0.0, true)
	elif style == STYLE_RIBBON and minf(w, d) > 8.0 and r.randf() < 0.4:
		var tx: float = rc.x + r.randf_range(-lim_x, lim_x)
		var tz: float = rc.z + r.randf_range(-lim_z, lim_z)
		for lx: float in [-0.9, 0.9]:
			for lz: float in [-0.9, 0.9]:
				Geo.box(roof, Vector3(tx + lx, y + 0.5, tz + lz), Vector3(0.15, 1.0, 0.15))
		Geo.cylinder(_st("roof", "wood", rc), Vector3(tx, y + 1.0, tz), 1.3, 2.6, 10)


# ======================================================================
# Streets
# ======================================================================

func _collect_roads(scene: Node) -> void:
	_roads.clear()
	var road_mat: Variant = _beautifier.get("_road_mat") if "_road_mat" in _beautifier else null
	var cands: Array[Node] = _beautifier.find_children("*", "MeshInstance3D", true, false)
	var district: Node = scene.get_node_or_null("District") if scene != null else null
	if district != null:
		cands.append_array(district.find_children("Road*", "MeshInstance3D", true, false))
	for n in cands:
		var mi := n as MeshInstance3D
		if mi == null or not (mi.mesh is BoxMesh) or _root.is_ancestor_of(mi):
			continue
		var nm: String = str(mi.name)
		var is_road: bool = nm.begins_with("Road") or nm.begins_with("LoopRoad")
		if road_mat != null and mi.material_override == road_mat:
			is_road = true
		if not is_road:
			continue
		var ab: AABB = mi.global_transform * mi.get_aabb()
		if ab.size.y > 0.2:
			continue
		var rect := Rect2(ab.position.x, ab.position.z, ab.size.x, ab.size.z)
		if maxf(rect.size.x, rect.size.y) < 60.0 or minf(rect.size.x, rect.size.y) < 6.0 or minf(rect.size.x, rect.size.y) > 30.0:
			continue
		var dup: bool = false
		for q in _roads:
			if q.get_center().distance_to(rect.get_center()) < 0.5 and q.size.distance_to(rect.size) < 0.5:
				dup = true
				break
		if not dup:
			_roads.append(rect)
			_road_nodes.append(mi)
			_one_way.append(nm.begins_with("LoopRoad"))


# ======================================================================
# v1.10 road layout cleanup
# ======================================================================

## Fixes the road layout before the streets are dressed (see the header). Every node change is
## recorded in _road_edits / _hidden so F9 shows the old layout again.
func _cleanup_roads(scene: Node) -> void:
	var n: int = _roads.size()
	if n == 0:
		return
	var x_min: float = INF
	var x_max: float = -INF
	var z_min: float = INF
	var z_max: float = -INF
	for r in _roads:
		if _is_vertical(r):
			x_min = minf(x_min, r.position.x)
			x_max = maxf(x_max, r.end.x)
		else:
			z_min = minf(z_min, r.position.y)
			z_max = maxf(z_max, r.end.y)
	# 1) road ends stop at the outer ring of cross roads
	var want: Array[Rect2] = []
	for i in range(n):
		var r: Rect2 = _roads[i]
		var t: Rect2 = r
		if _is_vertical(r) and z_min < z_max:
			t = _with_along(r, maxf(_along0(r), z_min), minf(_along1(r), z_max))
		elif not _is_vertical(r) and x_min < x_max:
			t = _with_along(r, maxf(_along0(r), x_min), minf(_along1(r), x_max))
		if not t.is_equal_approx(r):
			_stats["trimmed"] = int(_stats["trimmed"]) + 1
		want.append(t)
	# 2) parallel duplicates (v1.11): keep the longer continuous city grid road (b) intact across
	# the entire city so NO street dead-ends into a sidewalk at x=110. Hide the shorter misaligned
	# parallel legacy strip (a: LoopRoad_-105, RoadEastWest z=0, LoopRoad_145) and pave its vacated
	# strip as a clean pedestrian plaza.
	for i in range(n):
		for j in range(n):
			if i == j or want[i].get_area() <= 0.0 or want[j].get_area() <= 0.0:
				continue
			var a: Rect2 = want[i]
			var b: Rect2 = want[j]
			if _is_vertical(a) != _is_vertical(b):
				continue
			var la: float = _along_len(a)
			var lb: float = _along_len(b)
			if la > lb or (is_equal_approx(la, lb) and i > j):
				continue
			if _band_gap(a, b) > DUP_GAP_M or _along_overlap(a, b) < 20.0:
				continue
			want[i] = Rect2()
			_stats["merged"] = int(_stats["merged"]) + 1
			var cuts: Array[Rect2] = []
			for k in range(n):
				if k != i and want[k].get_area() > 0.0:
					cuts.append(want[k])
			for piece in _subtract_all(a, cuts):
				if piece.size.x >= 1.0 and piece.size.y >= 1.0:
					_plazas.append(piece)
					_stats["plazas"] = int(_stats["plazas"]) + 1
	# 3) apply: one surface height and one asphalt for every road, new extents where they changed
	var road_mat: Material = null
	if "_road_mat" in _beautifier:
		road_mat = _beautifier.get("_road_mat") as Material
	var final_roads: Array[Rect2] = []
	var final_nodes: Array[MeshInstance3D] = []
	var final_one_way: Array[bool] = []
	for i in range(n):
		var mi: MeshInstance3D = _road_nodes[i]
		if want[i].get_area() <= 0.0:
			_hide(mi)
			continue
		if _apply_road_rect(mi, want[i], road_mat):
			final_roads.append(want[i])
		else:
			final_roads.append(_roads[i])
		final_nodes.append(mi)
		final_one_way.append(_one_way[i])
	_roads = final_roads
	_road_nodes = final_nodes
	_one_way = final_one_way
	_collect_curb_cuts()
	_align_traffic_lanes()
	_hide_old_stripes()
	_extend_ground(scene)


## Detects secondary driveway/causeway road meshes (like CoastalDropAccess/CausewayRoad) so curbs
## never wall off their connection into the main street grid.
func _collect_curb_cuts() -> void:
	_curb_cuts.clear()
	if not is_instance_valid(_beautifier):
		return
	var cw_road: MeshInstance3D = _beautifier.find_child("CausewayRoad", true, false) as MeshInstance3D
	if cw_road != null:
		var ab: AABB = cw_road.global_transform * cw_road.get_aabb()
		_curb_cuts.append(Rect2(ab.position.x - 1.0, ab.position.z, ab.size.x + 3.0, ab.size.z))


## Re-aligns the beautifier's traffic loop paths from the legacy z=-105 / z=145 strips onto the
## true continuous city grid avenues (z=-90 eastbound lane -86.5, z=132 westbound lane 128.5).
## Restored automatically on F9.
func _align_traffic_lanes() -> void:
	if not is_instance_valid(_beautifier):
		return
	var lane_net: Node = _beautifier.get_node_or_null("LaneNetwork")
	if lane_net == null:
		return
	var new_z_north: float = -86.5
	var new_z_south: float = 128.5
	for c in lane_net.get_children():
		var p := c as Path3D
		if p == null or p.curve == null or p.curve.point_count < 2:
			continue
		var orig: Curve3D = p.curve
		var changed: bool = false
		var nc := Curve3D.new()
		for k in range(orig.point_count):
			var pt: Vector3 = orig.get_point_position(k)
			if absf(pt.z - (-105.0)) < 1.5:
				pt.z = new_z_north
				changed = true
			elif absf(pt.z - 145.0) < 1.5:
				pt.z = new_z_south
				changed = true
			nc.add_point(pt)
		if changed:
			_lane_edits.append({"node": p, "curve_orig": orig, "curve_new": nc})
			p.curve = nc
	_resnap_traffic_cars()


func _resnap_traffic_cars() -> void:
	if not is_inside_tree():
		return
	var scene: Node = _bind_root if is_instance_valid(_bind_root) else get_tree().current_scene
	if scene == null:
		return
	for n in scene.find_children("*", "RigidBody3D", true, false):
		if n.has_method("spawn_on") and ("lane" in n):
			var ln: Variant = n.get("lane")
			if ln is Path3D and is_instance_valid(ln as Path3D):
				var p3: Path3D = ln as Path3D
				if p3.curve != null and p3.curve.get_baked_length() > 1.0:
					var off: float = clampf(p3.curve.get_closest_offset(p3.to_local((n as Node3D).global_position)), 2.0, p3.curve.get_baked_length() - 2.0)
					n.call("spawn_on", p3, off)
					(n as Node3D).reset_physics_interpolation()


## Gives a road mesh its new extent, the shared surface height and the beautifier's asphalt.
## Returns false (and changes nothing) for a road that is rotated or not a BoxMesh.
func _apply_road_rect(mi: MeshInstance3D, rect: Rect2, road_mat: Material) -> bool:
	if not is_instance_valid(mi) or not (mi.mesh is BoxMesh):
		return false
	var xf_orig: Transform3D = mi.global_transform
	if not xf_orig.basis.is_equal_approx(Basis.IDENTITY):
		return false
	var src_mesh: BoxMesh = mi.mesh as BoxMesh
	var bm: BoxMesh = src_mesh.duplicate() as BoxMesh
	bm.size = Vector3(rect.size.x, src_mesh.size.y, rect.size.y)
	var top: float = ROAD_TOP_V if _is_vertical(rect) else ROAD_TOP_H
	var xf_new := Transform3D(Basis.IDENTITY, Vector3(rect.get_center().x, top - bm.size.y * 0.5, rect.get_center().y))
	var mat_new: Material = road_mat if road_mat != null else mi.material_override
	var parent_is_root: bool = _root.is_ancestor_of(mi)
	if not parent_is_root:
		_road_edits.append({"node": mi, "mesh_orig": mi.mesh, "mesh_new": bm, "xf_orig": xf_orig, "xf_new": xf_new,
			"mat_orig": mi.material_override, "mat_new": mat_new})
	mi.mesh = bm
	mi.global_transform = xf_new
	mi.material_override = mat_new
	return true


## The beautifier draws full-length yellow lines (through every crossing); v1.10 draws its own.
func _hide_old_stripes() -> void:
	for nd in _beautifier.find_children("*", "MeshInstance3D", true, false):
		var mi := nd as MeshInstance3D
		if mi == null or not (mi.mesh is BoxMesh) or _root.is_ancestor_of(mi) or not mi.visible:
			continue
		var sz: Vector3 = (mi.mesh as BoxMesh).size
		if sz.y <= 0.02 and minf(sz.x, sz.z) <= 0.3 and maxf(sz.x, sz.z) >= 20.0:
			_hide(mi)
			_stats["stripes_hidden"] = int(_stats["stripes_hidden"]) + 1


## Roads added after the scene was made run past the ground's edge (the east road at x=332 sits
## beyond the 640 m ground). Adds ground (mesh and collision) under them, once per scene.
func _extend_ground(scene: Node) -> void:
	if scene == null or _roads.is_empty():
		return
	var ground: Node3D = scene.get_node_or_null("District/Ground") as Node3D
	if ground == null or ground.get_node_or_null(GROUND_EXT_NAME) != null:
		return
	var gmi: MeshInstance3D = null
	for c in ground.get_children():
		if c is MeshInstance3D:
			gmi = c as MeshInstance3D
			break
	if gmi == null or gmi.mesh == null:
		return
	var gab: AABB = gmi.global_transform * gmi.get_aabb()
	var rb := Rect2(_roads[0].position, Vector2.ZERO)
	for r in _roads:
		rb = rb.merge(r)
	var top: float = gab.end.y
	var depth: float = gab.size.y
	var holder := Node3D.new()
	holder.name = GROUND_EXT_NAME
	ground.add_child(holder)
	var pieces: Array[Rect2] = []
	if rb.end.x > gab.end.x - 1.0:
		pieces.append(Rect2(gab.end.x, gab.position.z, rb.end.x + GROUND_EXT_MARGIN_M - gab.end.x, gab.size.z))
	if rb.position.x < gab.position.x + 1.0:
		var w: float = gab.position.x - (rb.position.x - GROUND_EXT_MARGIN_M)
		pieces.append(Rect2(gab.position.x - w, gab.position.z, w, gab.size.z))
	if rb.end.y > gab.end.z - 1.0:
		pieces.append(Rect2(gab.position.x, gab.end.z, gab.size.x, rb.end.y + GROUND_EXT_MARGIN_M - gab.end.z))
	if rb.position.y < gab.position.z + 1.0:
		var d: float = gab.position.z - (rb.position.y - GROUND_EXT_MARGIN_M)
		pieces.append(Rect2(gab.position.x, gab.position.z - d, gab.size.x, d))
	for pc in pieces:
		var body := StaticBody3D.new()
		body.collision_layer = (ground as CollisionObject3D).collision_layer if ground is CollisionObject3D else 1
		body.collision_mask = 0
		holder.add_child(body)
		var center := Vector3(pc.get_center().x, top - depth * 0.5, pc.get_center().y)
		body.global_transform = Transform3D(Basis.IDENTITY, center)
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(pc.size.x, depth, pc.size.y)
		cs.shape = shape
		body.add_child(cs)
		var m := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = shape.size
		m.mesh = bm
		m.material_override = gmi.get_active_material(0)
		body.add_child(m)
		_stats["ground_ext"] = int(_stats["ground_ext"]) + 1


## Beautifier props (hydrants, barriers, rocks) that stand in a road move to the nearest kerb.
func _move_props_out_of_roads() -> void:
	for c in _beautifier.get_children():
		var p := c as Node3D
		if p == null or _root.is_ancestor_of(p):
			continue
		var nm: String = str(p.name)
		var match_prefix: bool = false
		for pre in PROP_MOVE_PREFIXES:
			if nm.begins_with(pre):
				match_prefix = true
				break
		if not match_prefix:
			continue
		var xf: Transform3D = p.global_transform
		var p2 := Vector2(xf.origin.x, xf.origin.z)
		var hit: int = -1
		for k in range(_roads.size()):
			if _roads[k].grow(0.6).has_point(p2):
				hit = k
				break
		if hit < 0:
			continue
		var rr: Rect2 = _roads[hit]
		var lo: Vector2
		var hi: Vector2
		var near_low: bool
		if _is_vertical(rr):
			near_low = absf(p2.x - rr.position.x) <= absf(rr.end.x - p2.x)
			lo = Vector2(rr.position.x - 1.4, p2.y)
			hi = Vector2(rr.end.x + 1.4, p2.y)
		else:
			near_low = absf(p2.y - rr.position.y) <= absf(rr.end.y - p2.y)
			lo = Vector2(p2.x, rr.position.y - 1.4)
			hi = Vector2(p2.x, rr.end.y + 1.4)
		var spots: Array[Vector2] = []
		spots.append(lo if near_low else hi)
		spots.append(hi if near_low else lo)
		var placed: bool = false
		for sp in spots:
			if not _in_any_road(sp, 0.6):
				var xf_new := Transform3D(xf.basis, Vector3(sp.x, xf.origin.y, sp.y))
				_prop_moves.append({"node": p, "xf_orig": xf, "xf_new": xf_new})
				p.global_transform = xf_new
				placed = true
				break
		if not placed:
			_hide(p)
		_stats["props_moved"] = int(_stats["props_moved"]) + 1


func _along0(r: Rect2) -> float:
	return r.position.y if _is_vertical(r) else r.position.x


func _along1(r: Rect2) -> float:
	return r.end.y if _is_vertical(r) else r.end.x


func _along_len(r: Rect2) -> float:
	return r.size.y if _is_vertical(r) else r.size.x


func _with_along(r: Rect2, s0: float, s1: float) -> Rect2:
	if s1 <= s0:
		return Rect2()
	if _is_vertical(r):
		return Rect2(r.position.x, s0, r.size.x, s1 - s0)
	return Rect2(s0, r.position.y, s1 - s0, r.size.y)


## Gap between the bands of two parallel roads (negative when they overlap).
func _band_gap(a: Rect2, b: Rect2) -> float:
	if _is_vertical(a):
		return maxf(a.position.x, b.position.x) - minf(a.end.x, b.end.x)
	return maxf(a.position.y, b.position.y) - minf(a.end.y, b.end.y)


func _along_overlap(a: Rect2, b: Rect2) -> float:
	return minf(_along1(a), _along1(b)) - maxf(_along0(a), _along0(b))


## The cross road that road a meets nearest to its end at `at`, as its band along a's axis
## (Vector2(start, end)); Vector2.ZERO when none. at_start: the first cross road at or after a's
## start; otherwise the last one at or before a's end.
func _cross_band(roads: Array[Rect2], a: Rect2, ia: int, ib: int, at: float, at_start: bool) -> Vector2:
	var best := Vector2.ZERO
	var found: bool = false
	var a_vert: bool = _is_vertical(a)
	var a_mid: float = a.get_center().x if a_vert else a.get_center().y
	for k in range(roads.size()):
		if k == ia or k == ib:
			continue
		var c: Rect2 = roads[k]
		if c.get_area() <= 0.0 or _is_vertical(c) == a_vert:
			continue
		# c must actually cross a
		var c_lo: float = c.position.x if a_vert else c.position.y
		var c_hi: float = c.end.x if a_vert else c.end.y
		if a_mid < c_lo or a_mid > c_hi:
			continue
		var b0: float = c.position.y if a_vert else c.position.x
		var b1: float = c.end.y if a_vert else c.end.x
		if b0 < _along0(a) - 0.5 or b1 > _along1(a) + 0.5:
			continue
		if at_start:
			if b0 >= at - 0.5 and (not found or b0 < best.x):
				best = Vector2(b0, b1)
				found = true
		else:
			if b1 <= at + 0.5 and (not found or b1 > best.y):
				best = Vector2(b0, b1)
				found = true
	return best


func _is_vertical(rr: Rect2) -> bool:
	return rr.size.y > rr.size.x


func _subtract_rect(rr: Rect2, k: Rect2) -> Array[Rect2]:
	var out: Array[Rect2] = []
	if not rr.intersects(k):
		out.append(rr)
		return out
	if k.position.x > rr.position.x:
		out.append(Rect2(rr.position.x, rr.position.y, k.position.x - rr.position.x, rr.size.y))
	if k.end.x < rr.end.x:
		out.append(Rect2(k.end.x, rr.position.y, rr.end.x - k.end.x, rr.size.y))
	var mx0: float = maxf(rr.position.x, k.position.x)
	var mx1: float = minf(rr.end.x, k.end.x)
	if k.position.y > rr.position.y:
		out.append(Rect2(mx0, rr.position.y, mx1 - mx0, k.position.y - rr.position.y))
	if k.end.y < rr.end.y:
		out.append(Rect2(mx0, k.end.y, mx1 - mx0, rr.end.y - k.end.y))
	return out


func _subtract_all(rr: Rect2, cuts: Array[Rect2]) -> Array[Rect2]:
	var pieces: Array[Rect2] = [rr]
	for k in cuts:
		var next: Array[Rect2] = []
		for p in pieces:
			next.append_array(_subtract_rect(p, k))
		pieces = next
		if pieces.is_empty():
			break
	return pieces


## Strip beside road rr on side s (-1 = west/north, +1 = east/south), starting off metres from the edge.
func _side_rect(rr: Rect2, s: float, off: float, width: float) -> Rect2:
	if _is_vertical(rr):
		var x0: float = rr.end.x + off if s > 0.0 else rr.position.x - off - width
		return Rect2(x0, rr.position.y, width, rr.size.y)
	var z0: float = rr.end.y + off if s > 0.0 else rr.position.y - off - width
	return Rect2(rr.position.x, z0, rr.size.x, width)


func _in_any_road(p: Vector2, grow: float) -> bool:
	for q in _roads:
		if q.grow(grow).has_point(p):
			return true
	return false


func _near_crossing(p: Vector2, skip: int, dist: float) -> bool:
	for i in range(_roads.size()):
		if i != skip and _roads[i].grow(dist).has_point(p):
			return true
	return false


## Direction from a building centre to the nearest road it fronts.
func _street_face(c: Vector2) -> Vector3:
	var best: float = INF
	var dir := Vector3.ZERO
	for q in _roads:
		var ctr: Vector2 = q.get_center()
		if _is_vertical(q):
			if c.y < q.position.y or c.y > q.end.y:
				continue
			var dx: float = ctr.x - c.x
			if absf(dx) < best:
				best = absf(dx)
				dir = Vector3(signf(dx), 0.0, 0.0)
		else:
			if c.x < q.position.x or c.x > q.end.x:
				continue
			var dz: float = ctr.y - c.y
			if absf(dz) < best:
				best = absf(dz)
				dir = Vector3(0.0, 0.0, signf(dz))
	return dir if best < 40.0 else Vector3.ZERO


func _plate(cat: String, mat_key: String, rect: Rect2, y: float, h: float) -> void:
	var ctr := Vector3(rect.get_center().x, y + h * 0.5, rect.get_center().y)
	Geo.box(_st(cat, mat_key, ctr), ctr, Vector3(rect.size.x, h, rect.size.y))


func _build_streets() -> void:
	if _roads.is_empty():
		return
	var cw: Node = _beautifier.find_child("Crosswalks", true, false)
	if cw != null:
		_hide(cw)
	for pz in _plazas:
		_plate("street", "paver", pz, 0.0, PLAZA_H)
	var paved: Array[Rect2] = []
	for i in range(_roads.size()):
		var rr: Rect2 = _roads[i]
		var vertical: bool = _is_vertical(rr)
		var hw: float = (rr.size.x if vertical else rr.size.y) * 0.5
		var ctr: Vector2 = rr.get_center()
		var others: Array[Rect2] = []
		var others_wide: Array[Rect2] = []
		for j in range(_roads.size()):
			if j != i:
				others.append(_roads[j])
				others_wide.append(_roads[j].grow(1.2))
		# white edge lines, stopped short of crossings
		for s: float in [-1.0, 1.0]:
			var line: Rect2
			if vertical:
				line = Rect2(ctr.x + s * (hw - 0.45) - 0.06, rr.position.y + 1.0, 0.12, rr.size.y - 2.0)
			else:
				line = Rect2(rr.position.x + 1.0, ctr.y + s * (hw - 0.45) - 0.06, rr.size.x - 2.0, 0.12)
			for piece in _subtract_all(line, others_wide):
				if maxf(piece.size.x, piece.size.y) > 1.0:
					_plate("street", "marking", piece, 0.036, 0.012)
		# v1.10: double yellow centre line that stops clear of crossings, zebras and stop lines
		# (one-way traffic loop roads get none)
		if not (i < _one_way.size() and _one_way[i]):
			var others_center: Array[Rect2] = []
			for q in others:
				others_center.append(q.grow(CENTER_CUT_M))
			for s: float in [-1.0, 1.0]:
				var cl: Rect2
				if vertical:
					cl = Rect2(ctr.x + s * 0.18 - 0.06, rr.position.y, 0.12, rr.size.y)
				else:
					cl = Rect2(rr.position.x, ctr.y + s * 0.18 - 0.06, rr.size.x, 0.12)
				for piece in _subtract_all(cl, others_center):
					if maxf(piece.size.x, piece.size.y) > 2.0:
						_plate("street", "marking_yellow", piece, 0.036, 0.012)
		for s: float in [-1.0, 1.0]:
			# skip the beach side of the coast road
			var side_line: float = (ctr.x + s * (hw + 2.0)) if vertical else (ctr.y + s * (hw + 2.0))
			var beach: bool = vertical and side_line < LAND_WEST_EDGE + 1.0
			var curb_cuts: Array[Rect2] = []
			curb_cuts.append_array(others)
			curb_cuts.append_array(_curb_cuts)
			for piece in _subtract_all(_side_rect(rr, s, 0.0, 0.3), curb_cuts):
				if maxf(piece.size.x, piece.size.y) > 0.6:
					_plate("street", "curb", piece, 0.0, 0.15)
			if beach:
				continue
			var cuts: Array[Rect2] = []
			cuts.append_array(others)
			cuts.append_array(paved)
			for piece in _subtract_all(_side_rect(rr, s, 0.3, 3.4), cuts):
				if piece.get_area() > 0.5:
					_plate("street", "paver", piece, 0.0, 0.08)
					paved.append(piece)
			_place_street_props(i, rr, vertical, hw, s)
	_build_crossings()


func _place_street_props(i: int, rr: Rect2, vertical: bool, hw: float, s: float) -> void:
	var ctr: Vector2 = rr.get_center()
	var palm_road: bool = (vertical and absf(ctr.x) < 2.0) or (not vertical and absf(ctr.y) < 2.0)
	var start: float = rr.position.y if vertical else rr.position.x
	var length: float = rr.size.y if vertical else rr.size.x
	var edge: float = (ctr.x if vertical else ctr.y) + s * hw
	# local +X of a prop points back toward the road
	var to_road := Vector3(-s, 0.0, 0.0) if vertical else Vector3(0.0, 0.0, -s)
	var yaw: float = atan2(-to_road.z, to_road.x)
	var face_b := Basis(Vector3.UP, yaw)
	var lamp_k: int = 0 if s < 0.0 else 2
	var k: int = 1
	while 7.5 * float(k) < length - 6.0:
		var along: float = start + 7.5 * float(k)
		if not palm_road and k % 4 == lamp_k:
			_try_prop(i, "lamp", along, edge + s * 0.7, vertical, face_b, 9.0)
		if not palm_road and k % 2 == 1:
			var tint := Color.from_hsv(randf_range(0.22, 0.33), randf_range(0.35, 0.6), randf_range(0.75, 1.05))
			var tb := Basis(Vector3.UP, randf() * TAU).scaled(Vector3.ONE * randf_range(0.85, 1.15))
			_try_prop(i, "tree", along, edge + s * 2.3, vertical, tb, 8.0, tint)
		if not palm_road and k % 8 == 3:
			_try_prop(i, "bench", along, edge + s * 3.0, vertical, face_b, 8.0)
		if k % 8 == 5:
			_try_prop(i, "bin", along, edge + s * 0.9, vertical, face_b, 6.0)
		if s > 0.0 and k % 16 == 8:
			_try_prop(i, "shelter", along, edge + s * 2.4, vertical, face_b, 12.0)
		k += 1


func _try_prop(i: int, type: String, along: float, side: float, vertical: bool, b: Basis, clear_m: float, col: Color = Color.WHITE) -> void:
	var p2 := Vector2(side, along) if vertical else Vector2(along, side)
	if _near_crossing(p2, i, clear_m) or _in_any_road(p2, 0.0):
		return
	var pos := Vector3(p2.x, 0.0, p2.y)
	_add_prop(type, Transform3D(b, pos), col)
	if type == "lamp":
		var head: Vector3 = pos + b * Vector3(1.9, 0.0, 0.0)
		_add_prop("pool", Transform3D(Basis.IDENTITY, Vector3(head.x, 0.1, head.z)))


func _build_crossings() -> void:
	for i in range(_roads.size()):
		var v: Rect2 = _roads[i]
		if not _is_vertical(v):
			continue
		for j in range(_roads.size()):
			var hz: Rect2 = _roads[j]
			if i == j or _is_vertical(hz) or not v.intersects(hz):
				continue
			var cross: Rect2 = v.intersection(hz)
			_stats["crossings"] = int(_stats["crossings"]) + 1
			var vcx: float = v.get_center().x
			var hcz: float = hz.get_center().y
			# approaches along the vertical road (north = smaller z)
			for s: float in [-1.0, 1.0]:
				var zc: float = cross.position.y - 2.2 if s < 0.0 else cross.end.y + 2.2
				var zs: float = cross.position.y - 4.6 if s < 0.0 else cross.end.y + 4.6
				if zs < v.position.y + 0.5 or zs > v.end.y - 0.5 or _hits_other(Vector2(vcx, zs), i, j):
					continue
				var x: float = v.position.x + 1.0
				while x < v.end.x - 1.2:
					_plate("street", "marking", Rect2(x, zc - 1.5, 0.55, 3.0), 0.036, 0.012)
					x += 1.1
				# stop line on the inbound half
				var sx0: float = v.position.x + 0.4 if s < 0.0 else vcx + 0.2
				_plate("street", "marking", Rect2(sx0, zs - 0.2, v.size.x * 0.5 - 0.6, 0.4), 0.036, 0.012)
			# approaches along the horizontal road (west = smaller x)
			for s: float in [-1.0, 1.0]:
				var xc: float = cross.position.x - 2.2 if s < 0.0 else cross.end.x + 2.2
				var xs: float = cross.position.x - 4.6 if s < 0.0 else cross.end.x + 4.6
				if xs < hz.position.x + 0.5 or xs > hz.end.x - 0.5 or _hits_other(Vector2(xs, hcz), i, j):
					continue
				var z: float = hz.position.y + 1.0
				while z < hz.end.y - 1.2:
					_plate("street", "marking", Rect2(xc - 1.5, z, 3.0, 0.55), 0.036, 0.012)
					z += 1.1
				var sz0: float = hcz + 0.2 if s < 0.0 else hz.position.y + 0.4
				_plate("street", "marking", Rect2(xs - 0.2, sz0, 0.4, hz.size.y * 0.5 - 0.6), 0.036, 0.012)


func _hits_other(p: Vector2, a: int, b: int) -> bool:
	for k in range(_roads.size()):
		if k != a and k != b and _roads[k].has_point(p):
			return true
	return false


# ======================================================================
# Lookup
# ======================================================================

func _find_beautifier(root: Node) -> Node:
	if root == null:
		return null
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		var sc: Script = n.get_script() as Script
		if sc != null and sc.resource_path.get_file() == "iron_bay_beautifier.gd":
			return n
		for c in n.get_children():
			stack.append(c)
	return null
