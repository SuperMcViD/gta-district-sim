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
extends "res://scripts/core/activity_module.gd"

const Geo = preload("res://modules/modern_city/mc_geo.gd")
const VERSION: String = "v1.9"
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
	_stats = {"glass": 0, "ribbon": 0, "frame": 0, "chamfered": 0, "towers": 0, "tallest": 0.0, "props": 0, "crossings": 0}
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
	for holder in city.get_children():
		if holder is Node3D and str(holder.name).begins_with("DecoBldg"):
			_modernize_building(holder as Node3D)
	_build_streets()
	_commit_chunks()
	_commit_props()
	_built = true
	_enabled = true
	_update_glow(true)
	set_process(true)
	print("ModernCity %s: %d buildings restyled (%d glass, %d concrete ribbon, %d frame grid), %d chamfered, %d towers raised (tallest %d m), %d roads, %d crossings, %d street props, built in %d ms. F9 = before/after" % [
		VERSION, int(_stats["glass"]) + int(_stats["ribbon"]) + int(_stats["frame"]), _stats["glass"], _stats["ribbon"], _stats["frame"],
		_stats["chamfered"], _stats["towers"], int(_stats["tallest"]), _roads.size(), _stats["crossings"], _stats["props"], Time.get_ticks_msec() - t0])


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


## Lights follow the beautifier's L key (Neon Dusk vs Golden Sunset).
func _update_glow(force: bool) -> void:
	var dusk: bool = true
	if is_instance_valid(_beautifier) and "_is_dusk" in _beautifier:
		dusk = bool(_beautifier.get("_is_dusk"))
	var target: float = 1.0 if dusk else 0.12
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
			Geo.commit_to(st, pm, null)
			rec["new_mesh"] = pm
		t.set_instance_shader_parameter(&"mc_style", float(style))
		_tier_records.append(rec)
		_apply_tier(rec, true)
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
			Geo.commit_to(st2, pm2, null)
			mi.mesh = pm2
		else:
			var bm := BoxMesh.new()
			bm.size = Vector3(ew, eh, ed)
			mi.mesh = bm
		mi.material_override = _facade_mat
		mi.set_meta("vfx_kind", "skip")
		_root.add_child(mi)
		mi.global_position = ctr + Vector3(0.0, base_y + eh * 0.5, 0.0)
		for p in ["wall_tint", "accent_tint", "glow_tint"]:
			var v: Variant = last.get_instance_shader_parameter(p)
			if v != null:
				mi.set_instance_shader_parameter(p, v)
		mi.set_instance_shader_parameter(&"bsize", Vector3(ew, eh, ed))
		mi.set_instance_shader_parameter(&"tier_base", base_y)
		mi.set_instance_shader_parameter(&"seed", float(idx * 7 + 5))
		mi.set_instance_shader_parameter(&"mc_style", float(STYLE_GLASS))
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
	for p in PARAMS:
		vals[p] = mi.get_instance_shader_parameter(p)
	mi.mesh = rec["new_mesh"] if on else rec["old_mesh"]
	mi.material_override = _facade_mat if on else rec["old_mat"]
	for p in vals.keys():
		if vals[p] != null and (on or p != "mc_style"):
			mi.set_instance_shader_parameter(p, vals[p])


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
		for s: float in [-1.0, 1.0]:
			# skip the beach side of the coast road
			var side_line: float = (ctr.x + s * (hw + 2.0)) if vertical else (ctr.y + s * (hw + 2.0))
			var beach: bool = vertical and side_line < LAND_WEST_EDGE + 1.0
			for piece in _subtract_all(_side_rect(rr, s, 0.0, 0.3), others):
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
