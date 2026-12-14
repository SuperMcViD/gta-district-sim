## Visual Fidelity v1.3 (Claude, 2026-12-12) — vehicle lights.
## Every vehicle gets emissive headlight and taillight quads once, when it is first seen (shared
## materials; brake lights swap to a brighter shared material). Real SpotLight3D headlights and
## additive haze beams come from fixed pools built in setup() and are handed to the vehicles
## nearest the camera at 10 Hz, so nothing is instanced or freed during play.
## The player's car is always lit first; only it can get shadowed spots (High preset, max 2).
## A vehicle can override its forward axis with meta "vfx_forward" (Vector3, e.g. Vector3(0,0,1)).
extends Node

const DEFAULT_SIZE: Vector3 = Vector3(1.9, 1.4, 4.4)
const BEAM_LENGTH: float = 14.0

var look: Dictionary = {}
var vehicle_groups: PackedStringArray = []
var forward_sign: float = -1.0
var beam_shader: Shader

var max_lit: int = 4
var beams_on: bool = true
var shadowed_spots: int = 0
var headlights_on: bool = true
var enabled: bool = true

var _vehicles: Dictionary = {}     # id -> {node, rig, head_l, head_r, tail_l, tail_r, front_z, half_w, lamp_y, tail_y, fwd, last_pos, last_speed, braking}
var _spots: Array[SpotLight3D] = []
var _beams: Array[MeshInstance3D] = []
var _assign: Array[int] = []       # vehicle id per lit slot (pairs of spots/beams)
var _tick: float = 0.0
var _rescan: float = 99.0
var _player_id: int = 0          # set from EventBus.player_entered_vehicle
var _is_daylight: bool = false
var _sun_ref: DirectionalLight3D = null

var _mat_head: StandardMaterial3D
var _mat_tail: StandardMaterial3D
var _mat_brake: StandardMaterial3D
var _quad: QuadMesh
var _beam_mesh: CylinderMesh
var _beam_mat: ShaderMaterial
var _pool_root: Node3D


func setup(p_look: Dictionary, p_groups: PackedStringArray, p_forward: String, p_beam_shader: Shader, pool_size: int) -> void:
	look = p_look
	vehicle_groups = p_groups
	forward_sign = 1.0 if p_forward.to_lower() == "+z" or p_forward.to_lower() == "z" else -1.0
	beam_shader = p_beam_shader
	process_mode = Node.PROCESS_MODE_ALWAYS

	_mat_head = _emissive(look.get("headlight_color", Color(1.0, 0.93, 0.8)), 6.0)
	_mat_tail = _emissive(look.get("taillight_color", Color(1.0, 0.05, 0.03)), 2.2)
	_mat_brake = _emissive(look.get("taillight_color", Color(1.0, 0.05, 0.03)), 8.0)
	_quad = QuadMesh.new()
	_quad.size = Vector2(0.32, 0.14)

	_beam_mesh = CylinderMesh.new()
	_beam_mesh.top_radius = 0.09
	_beam_mesh.bottom_radius = 2.1
	_beam_mesh.height = BEAM_LENGTH
	_beam_mesh.radial_segments = 16
	_beam_mesh.rings = 1
	_beam_mesh.cap_top = false
	_beam_mesh.cap_bottom = false
	if beam_shader != null:
		_beam_mat = ShaderMaterial.new()
		_beam_mat.shader = beam_shader
		_beam_mat.set_shader_parameter("beam_color", look.get("headlight_color", Color(1.0, 0.93, 0.8)))
		_beam_mat.set_shader_parameter("beam_length", BEAM_LENGTH)

	_pool_root = Node3D.new()
	_pool_root.name = "VfxVehicleLightPool"
	_pool_root.top_level = true
	add_child(_pool_root)
	for i in range(pool_size * 2):
		var s := SpotLight3D.new()
		s.name = "VfxHeadSpot%d" % i
		s.light_color = look.get("headlight_color", Color(1.0, 0.93, 0.8))
		s.light_energy = 0.0
		s.spot_range = 30.0
		s.spot_angle = 32.0
		s.spot_angle_attenuation = 1.6
		s.shadow_enabled = false
		s.light_specular = 0.7
		s.light_volumetric_fog_energy = 0.8
		s.distance_fade_enabled = true
		s.distance_fade_begin = 70.0
		s.distance_fade_length = 15.0
		s.top_level = true
		s.visible = false
		_pool_root.add_child(s)
		_spots.append(s)
		var b := MeshInstance3D.new()
		b.name = "VfxBeam%d" % i
		b.mesh = _beam_mesh
		b.material_override = _beam_mat
		b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		b.top_level = true
		b.visible = false
		_pool_root.add_child(b)
		_beams.append(b)
	_assign.resize(pool_size)
	_assign.fill(0)


func configure(p_max_lit: int, p_beams: bool, p_shadowed: int) -> void:
	max_lit = clampi(p_max_lit, 0, _assign.size())
	beams_on = p_beams
	shadowed_spots = clampi(p_shadowed, 0, 2)
	_tick = 1.0  # force a re-rank on the next frame


func set_enabled(on: bool) -> void:
	enabled = on
	for id in _vehicles:
		var v: Dictionary = _vehicles[id]
		if is_instance_valid(v["rig"]):
			(v["rig"] as Node3D).visible = on
	if not on:
		_hide_all_pool()


func toggle_headlights() -> bool:
	headlights_on = not headlights_on
	_tick = 1.0
	return headlights_on


func rescan_now() -> void:
	_rescan = 99.0


func clear() -> void:
	for id in _vehicles:
		var v: Dictionary = _vehicles[id]
		if is_instance_valid(v["rig"]):
			(v["rig"] as Node).queue_free()
	_vehicles.clear()
	_hide_all_pool()


func vehicle_count() -> int:
	return _vehicles.size()


func _process(delta: float) -> void:
	if not enabled:
		return
	_rescan += delta
	if _rescan >= 2.0:
		_rescan = 0.0
		_discover()

	# Per-frame: brake state from speed change, and pooled lights follow their vehicles.
	var dead: Array = []
	for id in _vehicles:
		var v: Dictionary = _vehicles[id]
		# Check validity before casting: casting a freed car (traffic despawn) is a SCRIPT ERROR
		# that aborts _process every frame and freezes all vehicle lights.
		var node_var: Variant = v["node"]
		if not is_instance_valid(node_var):
			dead.append(id)
			continue
		var node: Node3D = node_var as Node3D
		if node == null:
			dead.append(id)
			continue
		_update_brake(v, node, delta)
	for id in dead:
		_vehicles.erase(id)

	_tick += delta
	if _tick >= 0.1:
		_tick = 0.0
		_rank_and_assign()
	_follow()


# ---------- Discovery ----------

func _discover() -> void:
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	for g in vehicle_groups:
		for n in tree.get_nodes_in_group(g):
			_try_add(n)


func set_player_vehicle(n: Node) -> void:
	if n == null or not is_instance_valid(n):
		_player_id = 0
		return
	_try_add(n)
	_player_id = n.get_instance_id()
	_tick = 1.0


func register_vehicle(n: Node) -> void:
	_try_add(n)


func _try_add(n: Node) -> void:
	if not (n is Node3D):
		return
	# The on-foot player can sit in player groups; a car never is a CharacterBody3D player.
	if not (n is VehicleBody3D) and (n.is_in_group("player_on_foot") or n.is_in_group("player")):
		return
	var id: int = n.get_instance_id()
	if _vehicles.has(id):
		return
	var node: Node3D = n as Node3D
	var fwd: Vector3 = Vector3(0, 0, forward_sign)
	var meta_fwd: Variant = node.get_meta("vfx_forward") if node.has_meta("vfx_forward") else null
	if meta_fwd is Vector3:
		fwd = (meta_fwd as Vector3).normalized()
	var box: AABB = _local_bounds(node)
	var size: Vector3 = box.size if box.size.length() > 0.5 else DEFAULT_SIZE
	var center: Vector3 = box.get_center() if box.size.length() > 0.5 else Vector3(0, DEFAULT_SIZE.y * 0.5, 0)

	var front_z: float = center.z + fwd.z * size.z * 0.48
	var back_z: float = center.z - fwd.z * size.z * 0.48
	var half_w: float = size.x * 0.5 * 0.64
	var lamp_y: float = center.y - size.y * 0.12
	var tail_y: float = center.y + size.y * 0.02
	if node.has_meta("vfx_light_anchors"):
		var anc: Variant = node.get_meta("vfx_light_anchors")
		if anc is Dictionary:
			var ad: Dictionary = anc as Dictionary
			front_z = float(ad.get("front_z", front_z))
			back_z = float(ad.get("back_z", back_z))
			half_w = float(ad.get("half_w", half_w))
			lamp_y = float(ad.get("lamp_y", lamp_y))
			tail_y = float(ad.get("tail_y", tail_y))

	var rig := Node3D.new()
	rig.name = "VfxLightRig"
	rig.visible = enabled
	node.add_child(rig)
	# Quads face outward: front quads look along fwd, rear quads along -fwd.
	var hl := _make_quad(rig, Vector3(-half_w, lamp_y, front_z + fwd.z * 0.01), fwd, _mat_head)
	var hr := _make_quad(rig, Vector3(half_w, lamp_y, front_z + fwd.z * 0.01), fwd, _mat_head)
	var tl := _make_quad(rig, Vector3(-half_w, tail_y, back_z - fwd.z * 0.01), -fwd, _mat_tail)
	var tr_quad := _make_quad(rig, Vector3(half_w, tail_y, back_z - fwd.z * 0.01), -fwd, _mat_tail)

	_vehicles[id] = {
		"node": node, "rig": rig, "head_l": hl, "head_r": hr, "tail_l": tl, "tail_r": tr_quad,
		"front_z": front_z, "half_w": half_w, "lamp_y": lamp_y, "fwd": fwd,
		"last_pos": node.global_position, "last_speed": 0.0, "braking": false
	}


func _make_quad(parent: Node3D, pos: Vector3, facing: Vector3, mat: Material) -> MeshInstance3D:
	var q := MeshInstance3D.new()
	q.mesh = _quad
	q.material_override = mat
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	q.add_to_group("vfx_skip")
	parent.add_child(q)
	q.position = pos
	# QuadMesh faces +Z; rotate so it faces "facing".
	if facing.z < 0.0:
		q.rotation = Vector3(0, PI, 0)
	return q


func _local_bounds(root: Node3D) -> AABB:
	var out := AABB()
	var first: bool = true
	var inv: Transform3D = root.global_transform.affine_inverse()
	var stack: Array[Node] = [root]
	var guard: int = 0
	while not stack.is_empty() and guard < 400:
		guard += 1
		var n: Node = stack.pop_back()
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			var mi: MeshInstance3D = n as MeshInstance3D
			var a: AABB = (inv * mi.global_transform) * mi.get_aabb()
			if first:
				out = a
				first = false
			else:
				out = out.merge(a)
		for c in n.get_children():
			if c.name != "VfxLightRig":
				stack.append(c)
	return out


# ---------- Brakes ----------

func _update_brake(v: Dictionary, node: Node3D, delta: float) -> void:
	if delta <= 0.0:
		return
	var fwd_world: Vector3 = (node.global_transform.basis * (v["fwd"] as Vector3)).normalized()
	var vel: Vector3 = Vector3.ZERO
	if node is RigidBody3D:
		vel = (node as RigidBody3D).linear_velocity
	else:
		vel = (node.global_position - (v["last_pos"] as Vector3)) / delta
	v["last_pos"] = node.global_position
	var speed: float = vel.dot(fwd_world)
	var decel: float = (float(v["last_speed"]) - speed) / delta
	v["last_speed"] = lerpf(float(v["last_speed"]), speed, 0.5)
	var braking: bool = speed > 0.8 and decel > 3.5
	if braking != bool(v["braking"]):
		v["braking"] = braking
		var m: Material = _mat_brake if braking else _mat_tail
		if is_instance_valid(v["tail_l"]):
			(v["tail_l"] as MeshInstance3D).material_override = m
		if is_instance_valid(v["tail_r"]):
			(v["tail_r"] as MeshInstance3D).material_override = m


# ---------- Pooled spot lights and beams ----------

func _update_daylight_dimming() -> void:
	if not is_instance_valid(_sun_ref):
		var tree: SceneTree = get_tree()
		if tree != null and tree.current_scene != null:
			_sun_ref = tree.current_scene.find_child("DirectionalLight3D", true, false) as DirectionalLight3D
	var day_now: bool = is_instance_valid(_sun_ref) and _sun_ref.visible and _sun_ref.light_energy >= 1.8
	if day_now == _is_daylight:
		return
	_is_daylight = day_now
	if _mat_head != null:
		_mat_head.emission_energy_multiplier = 1.1 if day_now else 6.0
	if _mat_tail != null:
		_mat_tail.emission_energy_multiplier = 0.45 if day_now else 2.2
	if _mat_brake != null:
		_mat_brake.emission_energy_multiplier = 3.2 if day_now else 8.0


func _rank_and_assign() -> void:
	_update_daylight_dimming()
	_assign.fill(0)
	if not headlights_on or max_lit <= 0:
		_hide_all_pool()
		return
	var cam: Camera3D = get_viewport().get_camera_3d() if get_viewport() != null else null
	var cam_pos: Vector3 = cam.global_position if cam != null else Vector3.ZERO
	var ranked: Array = []
	for id in _vehicles:
		var v: Dictionary = _vehicles[id]
		if not is_instance_valid(v["node"]):
			continue
		var node: Node3D = v["node"] as Node3D
		if node == null or not node.is_visible_in_tree():
			continue
		var d: float = node.global_position.distance_squared_to(cam_pos)
		if int(id) == _player_id or (node is VehicleBody3D and node.is_in_group("player_vehicle")):
			d = -1.0
		ranked.append([d, id])
	ranked.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	var n: int = mini(max_lit, ranked.size())
	for i in range(n):
		_assign[i] = int(ranked[i][1])
	for slot in range(_assign.size()):
		var on: bool = slot < n
		for side in range(2):
			var s: SpotLight3D = _spots[slot * 2 + side]
			s.visible = on
			s.light_energy = 5.0 if on else 0.0
			var is_player: bool = on and float(ranked[slot][0]) < 0.0
			s.shadow_enabled = is_player and side < shadowed_spots
			_beams[slot * 2 + side].visible = on and beams_on and not _is_daylight and _beam_mat != null


func _follow() -> void:
	for slot in range(_assign.size()):
		var id: int = _assign[slot]
		if id == 0 or not _vehicles.has(id):
			continue
		var v: Dictionary = _vehicles[id]
		if not is_instance_valid(v["node"]):
			continue
		var node: Node3D = v["node"] as Node3D
		if node == null:
			continue
		var fwd: Vector3 = v["fwd"]
		var xf: Transform3D = node.global_transform
		for side in range(2):
			var x: float = -float(v["half_w"]) if side == 0 else float(v["half_w"])
			var local_pos := Vector3(x, float(v["lamp_y"]), float(v["front_z"]))
			var world_pos: Vector3 = xf * local_pos
			var dir: Vector3 = (xf.basis * fwd).normalized()
			dir = (dir + Vector3(0, -0.06, 0)).normalized()
			var s: SpotLight3D = _spots[slot * 2 + side]
			if s.visible:
				s.global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP), world_pos)
			var b: MeshInstance3D = _beams[slot * 2 + side]
			if b.visible:
				# Cylinder axis is +Y: point its narrow top back at the lamp.
				var basis := Basis.looking_at(dir, Vector3.UP) * Basis(Vector3.RIGHT, PI * 0.5)
				b.global_transform = Transform3D(basis, world_pos + dir * (BEAM_LENGTH * 0.5))


func _hide_all_pool() -> void:
	for s in _spots:
		s.visible = false
	for b in _beams:
		b.visible = false


func _emissive(c: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = energy
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m
