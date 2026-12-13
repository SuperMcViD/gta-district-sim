## Visual Fidelity v1.8 (Claude, 2026-12-12) — runtime material upgrader.
## v1.8: also gives small and mid-size props a draw distance (visibility range) so far-off clutter
## is not drawn every frame; originals are restored when the module is switched off (F11 compare).
## Walks the current scene a slice at a time (budget in microseconds per frame, no hitches),
## classifies each StandardMaterial3D surface by name and upgrades it:
##   road / sidewalk -> wet asphalt shader (keeps the original textures)
##   neon / signs / emissive -> HDR emission above the glow threshold so it blooms
##   glass / windows -> mirror-like glass, warm lit windows on buildings
##   paint -> clear-coat car paint      metal -> brushed metal      water -> glossy dark water
## Materials are duplicated once per source material (shared, so batching survives) and applied
## as surface overrides, never written to disk. Everything can be swapped back (A/B compare) or restored.
## Tag any node with meta "vfx_kind" (road, sidewalk, neon, glass, paint, metal, water, skip)
## or the group "vfx_skip" to override the name-based guess.
extends Node

signal neon_found(mesh_id: int, local_center: Vector3, color: Color)

const ROAD_TOKENS: PackedStringArray = ["road", "roads", "street", "streets", "asphalt", "lane", "lanes", "highway", "freeway", "tarmac", "intersection", "crosswalk", "runway", "avenue", "boulevard", "carpark", "parking"]
const SIDEWALK_TOKENS: PackedStringArray = ["sidewalk", "sidewalks", "pavement", "curb", "kerb", "plaza", "pier", "dock", "docks", "concrete", "boardwalk", "promenade", "quay"]
const NEON_TOKENS: PackedStringArray = ["neon", "sign", "signs", "signage", "led", "glow", "billboard", "marquee", "strip"]
const GLASS_TOKENS: PackedStringArray = ["glass", "window", "windows", "windshield", "windscreen", "pane"]
const PAINT_TOKENS: PackedStringArray = ["paint", "carpaint", "body", "carbody", "chassis", "hood", "bonnet", "door", "fender"]
const METAL_TOKENS: PackedStringArray = ["metal", "steel", "chrome", "rail", "railing", "pole", "pipe", "rim", "rims", "aluminium", "aluminum"]
const WATER_TOKENS: PackedStringArray = ["water", "ocean", "sea", "harbor", "harbour", "river", "lake"]
const NOT_GROUND_TOKENS: PackedStringArray = ["lamp", "light", "lights", "post", "wall", "building", "roof", "fence", "tree", "bench", "hydrant", "cone", "barrier"]
const SKIP_TOKENS: PackedStringArray = ["beacon", "marker", "arrow", "hud", "gizmo", "debug", "trigger", "zone", "pillar"]
const VEHICLE_LIGHT_TOKENS: PackedStringArray = ["headlight", "headlights", "taillight", "taillights", "brake", "indicator"]

var look: Dictionary = {}
var wet_shader: Shader
var budget_usec: int = 1500
var vehicle_groups: PackedStringArray = []
var ignore_root: Node = null

var wetness: float = 0.7
var rain: float = 0.0
var puddle_quality: int = 1
var enabled: bool = true

var _queue: Array[int] = []
var _queue_head: int = 0
var _done: Dictionary = {}          # "meshId:surf" -> true
var _records: Array[Dictionary] = []  # {id, surf, orig, up}
var _cache: Dictionary = {}         # "srcId:kind" -> upgraded Material
var _wet_mats: Array[ShaderMaterial] = []
var _rx: RegEx
var _neon_i: int = 0
var distance_cull: bool = true
var cull_small_m: float = 120.0   # props under 3 m across
var cull_mid_m: float = 260.0     # props under 12 m across
var _cull_records: Array[Dictionary] = []  # {id, end, margin}
var stats: Dictionary = {"road": 0, "sidewalk": 0, "neon": 0, "glass": 0, "paint": 0, "metal": 0, "water": 0}


func setup(p_look: Dictionary, p_shader: Shader, p_budget: int, p_vehicle_groups: PackedStringArray, p_ignore: Node) -> void:
	look = p_look
	wet_shader = p_shader
	budget_usec = maxi(300, p_budget)
	vehicle_groups = p_vehicle_groups
	ignore_root = p_ignore
	_rx = RegEx.new()
	_rx.compile("[A-Z]+(?![a-z])|[A-Z]?[a-z]+")
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)


func scan(root: Node) -> void:
	if root == null:
		return
	_queue.clear()
	_queue_head = 0
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n == ignore_root:
			continue
		if n is MeshInstance3D:
			_queue.append(n.get_instance_id())
		for c in n.get_children():
			stack.append(c)
	set_process(not _queue.is_empty())


func enqueue(node: Node) -> void:
	if node is MeshInstance3D:
		_queue.append(node.get_instance_id())
		set_process(true)


func is_busy() -> bool:
	return _queue_head < _queue.size()


func _process(_delta: float) -> void:
	var start: int = Time.get_ticks_usec()
	while _queue_head < _queue.size():
		var id: int = _queue[_queue_head]
		_queue_head += 1
		var obj: Object = instance_from_id(id)
		if obj is MeshInstance3D and is_instance_valid(obj):
			_upgrade_mesh(obj as MeshInstance3D)
		if Time.get_ticks_usec() - start > budget_usec:
			return
	_queue.clear()
	_queue_head = 0
	set_process(false)


# ---------- Public controls ----------

func set_weather(p_rain: float, p_wetness: float) -> void:
	rain = clampf(p_rain, 0.0, 1.0)
	wetness = clampf(p_wetness, 0.0, 1.0)
	for m in _wet_mats:
		if is_instance_valid(m):
			m.set_shader_parameter("rain", rain)
			var base_w: float = float(m.get_meta("vfx_wet_mult", 1.0))
			m.set_shader_parameter("wetness", wetness * base_w)


func set_puddle_quality(q: int) -> void:
	puddle_quality = q
	for m in _wet_mats:
		if is_instance_valid(m):
			m.set_shader_parameter("puddle_quality", q)


func set_enabled(on: bool) -> void:
	enabled = on
	for c in _cull_records:
		var cobj: Object = instance_from_id(int(c["id"]))
		if cobj is GeometryInstance3D and is_instance_valid(cobj):
			var gi: GeometryInstance3D = cobj as GeometryInstance3D
			gi.visibility_range_end = float(c["cull"]) if on else float(c["end"])
			gi.visibility_range_end_margin = float(c["cull_margin"]) if on else float(c["margin"])
	for r in _records:
		var obj: Object = instance_from_id(int(r["id"]))
		if obj is MeshInstance3D and is_instance_valid(obj):
			var mi: MeshInstance3D = obj as MeshInstance3D
			var surf: int = int(r["surf"])
			if mi.mesh != null and surf < mi.mesh.get_surface_count():
				mi.set_surface_override_material(surf, r["up"] if on else r["orig"])


func restore_all() -> void:
	set_enabled(false)
	_records.clear()
	_cull_records.clear()
	_done.clear()
	_cache.clear()
	_wet_mats.clear()
	_queue.clear()
	_queue_head = 0
	set_process(false)


# ---------- Classification and upgrade ----------

func _upgrade_mesh(mi: MeshInstance3D) -> void:
	if mi.mesh == null or mi.is_in_group("vfx_skip") or str(mi.get_meta("vfx_kind", "")) == "skip":
		return
	if ignore_root != null and ignore_root.is_ancestor_of(mi):
		return
	var in_vehicle: bool = _is_in_vehicle(mi)
	_apply_draw_distance(mi, in_vehicle)
	for surf in range(mi.mesh.get_surface_count()):
		var key: String = "%d:%d" % [mi.get_instance_id(), surf]
		if _done.has(key):
			continue
		_done[key] = true
		var src: Material = mi.get_active_material(surf)
		if src == null:
			continue
		var kind: String = _classify(mi, src, in_vehicle)
		if kind == "":
			continue
		var up: Material = _get_upgraded(src, kind, mi)
		if up == null:
			continue
		var orig: Material = mi.get_surface_override_material(surf)
		_records.append({"id": mi.get_instance_id(), "surf": surf, "orig": orig, "up": up})
		if enabled:
			mi.set_surface_override_material(surf, up)
		stats[kind] = int(stats.get(kind, 0)) + 1
		if kind == "neon":
			var col: Color = _emission_color(up)
			neon_found.emit(mi.get_instance_id(), mi.get_aabb().get_center(), col)


## Small and mid-size static props get a draw distance; big things (buildings, roads), cars,
## and anything that already has one are left alone.
func _apply_draw_distance(mi: MeshInstance3D, in_vehicle: bool) -> void:
	if not distance_cull or in_vehicle or not mi.is_inside_tree():
		return
	var key: String = "cull:%d" % mi.get_instance_id()
	if _done.has(key):
		return
	_done[key] = true
	if mi.visibility_range_end > 0.0 or mi.visibility_range_begin > 0.0:
		return
	var sc: Vector3 = mi.global_transform.basis.get_scale().abs()
	var size: Vector3 = mi.get_aabb().size * sc
	var span: float = maxf(size.x, maxf(size.y, size.z))
	if span <= 0.01:
		return
	var cull: float = 0.0
	if span < 3.0:
		cull = cull_small_m
	elif span < 12.0:
		cull = cull_mid_m
	else:
		return
	_cull_records.append({"id": mi.get_instance_id(), "end": mi.visibility_range_end, "margin": mi.visibility_range_end_margin, "cull": cull, "cull_margin": 8.0})
	if enabled:
		mi.visibility_range_end = cull
		mi.visibility_range_end_margin = 8.0


func _classify(mi: MeshInstance3D, src: Material, in_vehicle: bool) -> String:
	var forced: String = str(mi.get_meta("vfx_kind", ""))
	if forced != "":
		return forced
	for g in ["vfx_road", "vfx_sidewalk", "vfx_neon", "vfx_glass", "vfx_paint", "vfx_metal", "vfx_water"]:
		if mi.is_in_group(g):
			return g.substr(4)

	if src is ShaderMaterial:
		var sh: Shader = (src as ShaderMaterial).shader
		if sh != null and sh.resource_path.get_file().begins_with("iron_bay_road"):
			return "road"
		return ""
	if not (src is BaseMaterial3D):
		return ""
	var bm: BaseMaterial3D = src as BaseMaterial3D
	if bm.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED:
		return ""

	var mesh_name: String = mi.mesh.resource_name if mi.mesh != null else ""
	var tokens: Dictionary = _tokens([str(mi.name), mesh_name, src.resource_name, mi.mesh.resource_path.get_file().get_basename() if mi.mesh != null else ""])

	if _any(tokens, VEHICLE_LIGHT_TOKENS):
		return ""
	if _any(tokens, SKIP_TOKENS) or _any(_tokens([str(mi.get_parent().name) if mi.get_parent() != null else ""]), SKIP_TOKENS):
		return ""
	if _any(tokens, NEON_TOKENS) and not in_vehicle:
		return "neon"
	if bm.emission_enabled and bm.emission.get_luminance() > 0.02 and not in_vehicle:
		return "neon"
	if _any(tokens, GLASS_TOKENS):
		return "glass"
	if in_vehicle and _any(tokens, PAINT_TOKENS):
		return "paint"
	if _any(tokens, METAL_TOKENS):
		return "metal"
	if not in_vehicle and not _any(tokens, NOT_GROUND_TOKENS):
		if _any(tokens, ROAD_TOKENS):
			return "road"
		if _any(tokens, SIDEWALK_TOKENS):
			return "sidewalk"
		if _any(tokens, WATER_TOKENS):
			return "water"
		# Parent name only for ground surfaces (e.g. a "Roads" folder of plain meshes).
		var parent: Node = mi.get_parent()
		if parent != null:
			var ptok: Dictionary = _tokens([str(parent.name)])
			if _any(ptok, ROAD_TOKENS):
				return "road"
			if _any(ptok, SIDEWALK_TOKENS):
				return "sidewalk"
	elif in_vehicle and _is_body_paint_guess(bm):
		return "paint"
	return ""


func _is_body_paint_guess(bm: BaseMaterial3D) -> bool:
	# Untagged vehicle material that is opaque, saturated or bright, not textured: most likely the paint.
	if bm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or bm.albedo_texture != null:
		return false
	var c: Color = bm.albedo_color
	return c.s > 0.25 or c.v > 0.75


func _get_upgraded(src: Material, kind: String, mi: MeshInstance3D) -> Material:
	var ckey: String = "%d:%s" % [src.get_instance_id(), kind]
	if _cache.has(ckey):
		return _cache[ckey]
	var up: Material = null
	match kind:
		"road":
			up = _make_wet(src, 1.0, 0.42, 0.86)
		"sidewalk":
			up = _make_wet(src, 0.75, 0.14, 0.8)
		"neon":
			up = _make_neon(src)
		"glass":
			up = _make_glass(src, _is_in_vehicle(mi))
		"paint":
			up = _make_paint(src)
		"metal":
			up = _make_metal(src)
		"water":
			up = _make_water(src)
	if up != null:
		_cache[ckey] = up
	return up


func _make_wet(src: Material, wet_mult: float, coverage: float, base_rough: float) -> ShaderMaterial:
	if wet_shader == null:
		return null
	var m := ShaderMaterial.new()
	m.shader = wet_shader
	m.set_meta("vfx_wet_mult", wet_mult)
	if src is BaseMaterial3D:
		var bm: BaseMaterial3D = src as BaseMaterial3D
		var c: Color = bm.albedo_color
		if bm.albedo_texture == null and c.v > 0.6:
			# Plain light-grey placeholder roads: pull toward real asphalt.
			c = c.darkened(0.7)
		m.set_shader_parameter("albedo_color", c)
		if bm.albedo_texture != null:
			m.set_shader_parameter("albedo_tex", bm.albedo_texture)
			m.set_shader_parameter("use_albedo_tex", true)
		if bm.normal_enabled and bm.normal_texture != null:
			m.set_shader_parameter("normal_tex", bm.normal_texture)
			m.set_shader_parameter("use_normal_tex", true)
		if bm.roughness_texture != null:
			m.set_shader_parameter("roughness_tex", bm.roughness_texture)
			m.set_shader_parameter("use_roughness_tex", true)
		m.set_shader_parameter("uv1_scale", bm.uv1_scale)
		m.set_shader_parameter("uv1_offset", bm.uv1_offset)
		m.set_shader_parameter("base_roughness", clampf(bm.roughness, 0.5, 1.0) if bm.roughness_texture == null else 1.0)
	elif src is ShaderMaterial:
		# Extends iron_bay_road.gdshader from the Dec 11 handoff: carry its textures across.
		var sm: ShaderMaterial = src as ShaderMaterial
		var at: Variant = sm.get_shader_parameter("albedo_texture")
		var nt: Variant = sm.get_shader_parameter("normal_texture")
		var rt: Variant = sm.get_shader_parameter("roughness_texture")
		if at is Texture2D:
			m.set_shader_parameter("albedo_tex", at)
			m.set_shader_parameter("use_albedo_tex", true)
			m.set_shader_parameter("albedo_color", Color(1, 1, 1, 1))
		if nt is Texture2D:
			m.set_shader_parameter("normal_tex", nt)
			m.set_shader_parameter("use_normal_tex", true)
		if rt is Texture2D:
			m.set_shader_parameter("roughness_tex", rt)
			m.set_shader_parameter("use_roughness_tex", true)
			m.set_shader_parameter("base_roughness", 1.0)
	m.set_shader_parameter("puddle_coverage", coverage)
	m.set_shader_parameter("wetness", wetness * wet_mult)
	m.set_shader_parameter("rain", rain)
	m.set_shader_parameter("puddle_quality", puddle_quality)
	if wet_mult < 1.0:
		m.set_shader_parameter("puddle_tint", Color(0.05, 0.055, 0.065))
	_wet_mats.append(m)
	return m


func _make_neon(src: Material) -> Material:
	if not (src is BaseMaterial3D):
		return null
	var m: BaseMaterial3D = src.duplicate() as BaseMaterial3D
	var energy: float = float(look.get("neon_energy", 4.0))
	if not m.emission_enabled or m.emission.get_luminance() < 0.02:
		var pal: Array = look.get("neon_palette", [Color(1.0, 0.12, 0.62)])
		var base: Color = m.albedo_color
		if base.s < 0.3:
			base = pal[_neon_i % pal.size()]
			_neon_i += 1
		m.emission_enabled = true
		m.emission = base
	m.emission_energy_multiplier = maxf(m.emission_energy_multiplier, energy)
	m.albedo_color = m.emission.darkened(0.3)
	m.roughness = 0.35
	return m


func _make_glass(src: Material, in_vehicle: bool) -> Material:
	if not (src is BaseMaterial3D):
		return null
	var m: BaseMaterial3D = src.duplicate() as BaseMaterial3D
	m.roughness = 0.03
	m.metallic = 0.15
	m.metallic_specular = 0.9
	if not in_vehicle:
		m.emission_enabled = true
		m.emission = look.get("window_color", Color(1.0, 0.76, 0.48))
		m.emission_energy_multiplier = float(look.get("window_energy", 0.35))
	return m


func _make_paint(src: Material) -> Material:
	if not (src is BaseMaterial3D):
		return null
	var m: BaseMaterial3D = src.duplicate() as BaseMaterial3D
	m.metallic = maxf(m.metallic, 0.55)
	m.roughness = minf(m.roughness, 0.28)
	m.clearcoat_enabled = true
	m.clearcoat = 1.0
	m.clearcoat_roughness = 0.06
	return m


func _make_metal(src: Material) -> Material:
	if not (src is BaseMaterial3D):
		return null
	var m: BaseMaterial3D = src.duplicate() as BaseMaterial3D
	m.metallic = maxf(m.metallic, 0.85)
	m.roughness = clampf(m.roughness, 0.18, 0.4)
	return m


func _make_water(src: Material) -> Material:
	if not (src is BaseMaterial3D):
		return null
	var m: BaseMaterial3D = src.duplicate() as BaseMaterial3D
	m.albedo_color = Color(m.albedo_color.r * 0.35, m.albedo_color.g * 0.45, m.albedo_color.b * 0.55, m.albedo_color.a)
	m.roughness = 0.04
	m.metallic = 0.0
	m.metallic_specular = 0.7
	return m


# ---------- Helpers ----------

func _emission_color(m: Material) -> Color:
	if m is BaseMaterial3D:
		return (m as BaseMaterial3D).emission
	return Color(1.0, 0.2, 0.6)


func _is_in_vehicle(n: Node) -> bool:
	var cur: Node = n
	var depth: int = 0
	while cur != null and depth < 12:
		for g in vehicle_groups:
			if cur.is_in_group(g):
				return not (cur is CharacterBody3D)
		if cur is VehicleBody3D:
			return true
		cur = cur.get_parent()
		depth += 1
	return false


func _tokens(names: Array) -> Dictionary:
	var out: Dictionary = {}
	for s in names:
		var txt: String = str(s)
		if txt == "":
			continue
		for m in _rx.search_all(txt):
			out[m.get_string().to_lower()] = true
	return out


func _any(tokens: Dictionary, wanted: PackedStringArray) -> bool:
	for w in wanted:
		if tokens.has(w):
			return true
	return false
