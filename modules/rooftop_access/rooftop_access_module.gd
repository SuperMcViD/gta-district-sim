## Iron Bay Rooftop Ladders & Accessible Skyscraper Rooftops v1.0.0.
## Plug-in ActivityModule: zero frozen core edits, --disable-module=rooftop_access & F9 safe.
## Installs yellow industrial exterior ladders on downtown & waterfront buildings with solid
## rooftop collision decks + safety rails. Press O at any ladder base to climb to the roof,
## or O at the rooftop hatch to climb back down to the street.
extends "res://scripts/core/activity_module.gd"

const VERSION: String = "1.0.0"
const INTERACT_ACTION: String = "world_interact"
const MAX_LADDERS: int = 14
const CLIMB_SPEED: float = 18.0

var _root: Node = null
var _holder: Node3D = null
var _player: CharacterBody3D = null
var _built: bool = false
var _building: bool = false
var _paused: bool = false

var _ladders: Array[Dictionary] = []   # {base_pos, roof_pos, climb_x, climb_z, top_y, name}
var _near_ladder: Dictionary = {}      # {ladder, going_up}
var _climbing: bool = false
var _climb_target: Vector3 = Vector3.ZERO
var _climb_end_pos: Vector3 = Vector3.ZERO

var _hud: CanvasLayer = null
var _prompt_panel: PanelContainer = null
var _prompt_label: Label = null


func _init() -> void:
	module_id = "rooftop_access"
	display_name = "Rooftop Ladders"
	version = VERSION


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_build_hud()
	print("RooftopAccess v%s: module loaded (press O at yellow building ladders)" % VERSION)


func register_world_nodes(root: Node) -> void:
	_root = root
	_built = false
	_climbing = false
	call_deferred("_wait_and_build", 0)


func _wait_and_build(attempt: int) -> void:
	if not is_inside_tree() or not is_instance_valid(_root):
		return
	if _built:
		return
	_building = true
	var reg: Node = get_node_or_null("/root/ModuleRegistry")
	var mc: Node = reg.call("get_module", "modern_city") as Node if reg != null and reg.has_method("get_module") else null
	if mc == null or not ("_built" in mc) or not bool(mc.get("_built")):
		if attempt < 24:
			get_tree().create_timer(0.5, true).timeout.connect(_wait_and_build.bind(attempt + 1))
		else:
			_building = false
		return
	_find_player()
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null and bus.has_signal("pause_toggled") and not bus.is_connected("pause_toggled", _on_pause):
		bus.connect("pause_toggled", _on_pause)
	_build_ladders(mc)
	_built = true
	_building = false


func _on_pause(p: bool) -> void:
	_paused = p


func _find_player() -> void:
	_player = null
	for n in get_tree().get_nodes_in_group("player"):
		if n is CharacterBody3D:
			_player = n as CharacterBody3D
			break


func _build_ladders(mc: Node) -> void:
	if is_instance_valid(_holder):
		_holder.queue_free()
	_ladders.clear()
	_holder = Node3D.new()
	_holder.name = "IronBayRooftopLadders"
	_root.add_child(_holder)

	var body := StaticBody3D.new()
	body.name = "RooftopDeckColliders"
	body.collision_layer = 1
	body.collision_mask = 0
	_holder.add_child(body)

	var beaut: Node = mc.get("_beautifier") as Node if "_beautifier" in mc else null
	var city: Node = beaut.get_node_or_null("DecoCity") if is_instance_valid(beaut) else null
	if city == null:
		return

	var ladder_mat := StandardMaterial3D.new()
	ladder_mat.albedo_color = Color(0.96, 0.76, 0.14)
	ladder_mat.metallic = 0.55
	ladder_mat.roughness = 0.36

	var glow_mat := StandardMaterial3D.new()
	glow_mat.albedo_color = Color(0.98, 0.80, 0.18)
	glow_mat.emission_enabled = true
	glow_mat.emission = Color(1.0, 0.78, 0.16)
	glow_mat.emission_energy_multiplier = 3.0

	var rail_mat := StandardMaterial3D.new()
	rail_mat.albedo_color = Color(0.24, 0.26, 0.30)
	rail_mat.metallic = 0.70
	rail_mat.roughness = 0.40

	var placed_centers: Array[Vector2] = []
	for h in city.get_children():
		if _ladders.size() >= MAX_LADDERS:
			break
		if not (h is Node3D) or not str(h.name).begins_with("DecoBldg"):
			continue
		var bldg: Node3D = h as Node3D
		var ab: AABB = _building_aabb(bldg)
		if ab.size.y < 10.0 or ab.size.x < 8.0 or ab.size.z < 8.0:
			continue
		var ctr := Vector2(ab.get_center().x, ab.get_center().z)
		var too_close: bool = false
		for pc in placed_centers:
			if pc.distance_to(ctr) < 34.0:
				too_close = true
				break
		if too_close:
			continue
		placed_centers.append(ctr)

		# Mount ladder cleanly on the south face (+Z) or west face (-X)
		var face_dir := Vector3(0.0, 0.0, 1.0)
		var lx: float = ctr.x
		var lz: float = ab.end.z + 0.22
		var top_y: float = ab.end.y
		var ladder_h: float = top_y

		# Single lightweight ArrayMesh for rails + rungs
		var mi := MeshInstance3D.new()
		mi.name = "Ladder_%02d" % _ladders.size()
		mi.mesh = _make_ladder_mesh(ladder_h)
		mi.material_override = ladder_mat
		mi.position = Vector3(lx, 0.0, lz)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_holder.add_child(mi)

		# Street-level glowing ring + sign
		var base_pos := Vector3(lx, 0.0, lz + 0.85)
		_add_ring(_holder, Vector3(lx, 0.08, lz + 0.85), 0.85, glow_mat)
		var lbl := Label3D.new()
		lbl.text = "ROOFTOP LADDER (%dm)\nPRESS [O] TO CLIMB" % int(round(top_y))
		lbl.font_size = 26
		lbl.outline_size = 8
		lbl.modulate = Color(1.0, 0.84, 0.22)
		lbl.position = Vector3(lx, 2.35, lz + 0.35)
		lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		_holder.add_child(lbl)

		# Solid rooftop walkable deck collider + subtle safety border + exit hatch marker
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(ab.size.x + 0.4, 0.5, ab.size.z + 0.4)
		cs.shape = bs
		cs.position = Vector3(ctr.x, top_y - 0.22, ctr.y)
		body.add_child(cs)

		var roof_pos := Vector3(lx, top_y + 0.25, ab.end.z - 1.6)
		_add_ring(_holder, Vector3(lx, top_y + 0.08, ab.end.z - 1.6), 0.90, glow_mat)
		var rlbl := Label3D.new()
		rlbl.text = "LADDER DOWN [O]"
		rlbl.font_size = 28
		rlbl.outline_size = 8
		rlbl.modulate = Color(0.28, 0.94, 1.0)
		rlbl.position = roof_pos + Vector3(0.0, 1.8, 0.0)
		rlbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		_holder.add_child(rlbl)

		# Low rooftop safety parapet trim around edges
		var rim_h: float = 0.85
		for rspec in [
			[Vector3(ab.size.x, rim_h, 0.14), Vector3(ctr.x, top_y + rim_h * 0.5, ab.position.z + 0.15)],
			[Vector3(0.14, rim_h, ab.size.z), Vector3(ab.position.x + 0.15, top_y + rim_h * 0.5, ctr.y)],
			[Vector3(0.14, rim_h, ab.size.z), Vector3(ab.end.x - 0.15, top_y + rim_h * 0.5, ctr.y)],
		]:
			var rmi := MeshInstance3D.new()
			var rbm := BoxMesh.new()
			rbm.size = rspec[0] as Vector3
			rmi.mesh = rbm
			rmi.material_override = rail_mat
			rmi.position = rspec[1] as Vector3
			rmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_holder.add_child(rmi)

		_ladders.append({
			"name": "Tower %d (%dm)" % [_ladders.size() + 1, int(round(top_y))],
			"base_pos": base_pos,
			"roof_pos": roof_pos,
			"climb_x": lx,
			"climb_z": lz + 0.45,
			"top_y": top_y,
			"face_dir": face_dir,
		})

	print("RooftopAccess v%s: installed %d climbable rooftop ladders & walkable roof decks" % [VERSION, _ladders.size()])


func _building_aabb(bldg: Node3D) -> AABB:
	var has_any: bool = false
	var combined := AABB()
	for c in bldg.get_children():
		if c is MeshInstance3D and str(c.name).begins_with("Tier"):
			var mi: MeshInstance3D = c as MeshInstance3D
			var a: AABB = mi.global_transform * mi.get_aabb()
			if not has_any:
				combined = a
				has_any = true
			else:
				combined = combined.merge(a)
	return combined


func _make_ladder_mesh(height: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Twin side rails
	_st_box(st, Vector3(-0.28, height * 0.5, 0.0), Vector3(0.06, height, 0.08))
	_st_box(st, Vector3(0.28, height * 0.5, 0.0), Vector3(0.06, height, 0.08))
	# Rungs every 0.48 m
	var y: float = 0.45
	while y < height - 0.15:
		_st_box(st, Vector3(0.0, y, 0.02), Vector3(0.56, 0.045, 0.045))
		y += 0.48
	return st.commit()


func _st_box(st: SurfaceTool, c: Vector3, sz: Vector3) -> void:
	var hx: float = sz.x * 0.5
	var hy: float = sz.y * 0.5
	var hz: float = sz.z * 0.5
	var p000 := c + Vector3(-hx, -hy, -hz)
	var p100 := c + Vector3(hx, -hy, -hz)
	var p110 := c + Vector3(hx, hy, -hz)
	var p010 := c + Vector3(-hx, hy, -hz)
	var p001 := c + Vector3(-hx, -hy, hz)
	var p101 := c + Vector3(hx, -hy, hz)
	var p111 := c + Vector3(hx, hy, hz)
	var p011 := c + Vector3(-hx, hy, hz)
	_quad(st, p001, p101, p111, p011, Vector3.BACK)
	_quad(st, p100, p000, p010, p110, Vector3.FORWARD)
	_quad(st, p000, p001, p011, p010, Vector3.LEFT)
	_quad(st, p101, p100, p110, p111, Vector3.RIGHT)
	_quad(st, p011, p111, p110, p010, Vector3.UP)
	_quad(st, p000, p100, p101, p001, Vector3.DOWN)


func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3) -> void:
	st.set_normal(n); st.add_vertex(a)
	st.set_normal(n); st.add_vertex(b)
	st.set_normal(n); st.add_vertex(c)
	st.set_normal(n); st.add_vertex(a)
	st.set_normal(n); st.add_vertex(c)
	st.set_normal(n); st.add_vertex(d)


# ======================================================================
# Climbing & Input
# ======================================================================

func _process(delta: float) -> void:
	if not _built or _paused or not is_instance_valid(_player):
		return
	if _climbing:
		var pos: Vector3 = _player.global_position
		var next_p: Vector3 = pos.move_toward(_climb_target, CLIMB_SPEED * delta)
		_player.global_position = next_p
		_player.velocity = Vector3.ZERO
		if next_p.distance_to(_climb_target) < 0.25:
			_player.global_position = _climb_end_pos
			_player.velocity = Vector3.ZERO
			_player.reset_physics_interpolation()
			_climbing = false
			_set_prompt("")
		return

	if ("in_vehicle" in _player) and bool(_player.get("in_vehicle")):
		_near_ladder = {}
		_player.set_meta("world_interact_claimed", false)
		_set_prompt("")
		return

	var ppos: Vector3 = _player.global_position
	_near_ladder = {}
	for lad in _ladders:
		var bp: Vector3 = lad["base_pos"] as Vector3
		var rp: Vector3 = lad["roof_pos"] as Vector3
		if ppos.distance_to(bp) < 2.8:
			_near_ladder = {"ladder": lad, "up": true}
			break
		if ppos.distance_to(rp) < 3.0:
			_near_ladder = {"ladder": lad, "up": false}
			break

	if _near_ladder.is_empty():
		if _player.has_meta("world_interact_claimed") and str(_player.get_meta("world_interact_owner", "")) == "rooftop":
			_player.set_meta("world_interact_claimed", false)
		_set_prompt("")
	else:
		_player.set_meta("world_interact_claimed", true)
		_player.set_meta("world_interact_owner", "rooftop")
		var lad: Dictionary = _near_ladder["ladder"] as Dictionary
		if bool(_near_ladder["up"]):
			_set_prompt("[O]  Climb Ladder to Rooftop (%s)" % str(lad["name"]))
		else:
			_set_prompt("[O]  Climb Ladder Down to Street")


func _unhandled_input(event: InputEvent) -> void:
	if not _built or _paused or _climbing or _near_ladder.is_empty():
		return
	if InputMap.has_action(INTERACT_ACTION) and event.is_action_pressed(INTERACT_ACTION):
		var lad: Dictionary = _near_ladder["ladder"] as Dictionary
		var going_up: bool = bool(_near_ladder["up"])
		var cx: float = float(lad["climb_x"])
		var cz: float = float(lad["climb_z"])
		var ty: float = float(lad["top_y"])
		_climbing = true
		if going_up:
			_player.global_position = Vector3(cx, 0.5, cz)
			_climb_target = Vector3(cx, ty + 0.35, cz)
			_climb_end_pos = lad["roof_pos"] as Vector3
			_set_prompt("Climbing to rooftop...")
		else:
			_player.global_position = Vector3(cx, ty + 0.1, cz)
			_climb_target = Vector3(cx, 0.4, cz)
			_climb_end_pos = lad["base_pos"] as Vector3
			_set_prompt("Climbing down to street...")
		_player.velocity = Vector3.ZERO
		_player.reset_physics_interpolation()
		get_viewport().set_input_as_handled()


func _add_ring(parent: Node3D, pos: Vector3, r: float, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = r - 0.12
	tm.outer_radius = r
	tm.rings = 20
	tm.ring_segments = 6
	mi.mesh = tm
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.name = "RooftopAccessHUD"
	_hud.layer = 19
	add_child(_hud)
	_prompt_panel = PanelContainer.new()
	_prompt_panel.anchor_left = 0.5
	_prompt_panel.anchor_right = 0.5
	_prompt_panel.anchor_top = 1.0
	_prompt_panel.anchor_bottom = 1.0
	_prompt_panel.offset_left = -240.0
	_prompt_panel.offset_right = 240.0
	_prompt_panel.offset_top = -172.0
	_prompt_panel.offset_bottom = -132.0
	_prompt_panel.visible = false
	_prompt_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.07, 0.10, 0.88)
	sb.border_color = Color(1.0, 0.80, 0.18, 0.90)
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
