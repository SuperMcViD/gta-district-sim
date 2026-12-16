# res://modules/police_v2/pv2_interceptor.gd
## Iron Bay Police Cars v2 — Phase Q1 real VehicleBody3D police interceptor.
## Local forward is +Z (VehicleBody3D convention). Origin sits low for stability.
extends VehicleBody3D

signal wall_hit_detected(cop: VehicleBody3D, speed_mps: float)
signal cruiser_damaged(cop: VehicleBody3D, amount: float)

const INTERCEPTOR_MASS_KG: float = 1650.0
const WHEEL_RADIUS_M: float = 0.36
const WHEEL_REST_LEN_M: float = 0.18
const SUSP_TRAVEL_M: float = 0.26
const SUSP_STIFFNESS: float = 55.0
const SUSP_MAX_FORCE: float = 9500.0
const DAMP_COMP: float = 0.58
const DAMP_RELAX: float = 0.80
const FRONT_GRIP: float = 2.75
const REAR_GRIP: float = 2.75
const ROLL_INFLUENCE: float = 0.02

const CHASSIS_SIZE: Vector3 = Vector3(1.90, 0.78, 4.40)
const CHASSIS_Y_OFFSET: float = 0.56
const WHEEL_X: float = 0.88
const WHEEL_Y: float = 0.16
const WHEEL_Z_FRONT: float = 1.40
const WHEEL_Z_REAR: float = -1.26
const ASSET_CRUISER_GLB: String = "res://assets/models/vehicles/CarConcept.glb"

var unit_id: int = 0
var is_stowed: bool = true
var wheels: Array[VehicleWheel3D] = []
var wall_hit_count: int = 0

var _last_wall_hit_msec: int = 0
var _reposition_cd: float = 0.0
var _flash_t: float = 0.0
var _mat_red_bar: StandardMaterial3D = null
var _mat_blue_bar: StandardMaterial3D = null
var _mat_white_bar: StandardMaterial3D = null
var _omni_red: OmniLight3D = null
var _omni_blue: OmniLight3D = null
var _siren_player: AudioStreamPlayer3D = null
var _siren_pb: AudioStreamGeneratorPlayback = null
var _siren_phase: float = 0.0
var _siren_lfo: float = 0.0


func _ready() -> void:
	mass = INTERCEPTOR_MASS_KG
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.03
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp = 0.25
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0.0, -0.45, 0.0)
	can_sleep = false
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 4
	set_meta("vfx_forward", Vector3(0.0, 0.0, 1.0))
	set_meta("pv2_state", "stowed")

	add_to_group("police")
	_configure_collision_bits()
	_build_collider()
	_build_wheels()
	_build_q3_cruiser_visual()
	_build_siren_audio()

	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)

	stow()


func _exit_tree() -> void:
	if _siren_player != null:
		_siren_player.stop()
		_siren_player.stream = null
		_siren_pb = null


func take_damage(amount: float, _source: Node = null) -> void:
	if is_stowed:
		return
	var jolt: Vector3 = Vector3(randf_range(-1.0, 1.0), 0.35, randf_range(-1.0, 1.0)).normalized()
	apply_impulse(jolt * clampf(amount * 18.0, 120.0, 1400.0))
	cruiser_damaged.emit(self, amount)


func _configure_collision_bits() -> void:
	collision_layer = 0
	collision_mask = 0
	# Layer 6 = police (bit 32)
	set_collision_layer_value(6, true)
	# Mask: 1 (world + hero + traffic), 2 (player), 3 (rabbit/vehicles_hero), 5 (pedestrian), 6 (police)
	set_collision_mask_value(1, true)
	set_collision_mask_value(2, true)
	set_collision_mask_value(3, true)
	set_collision_mask_value(5, true)
	set_collision_mask_value(6, true)


func _build_collider() -> void:
	var col := CollisionShape3D.new()
	col.name = "BodyCollider"
	var box := BoxShape3D.new()
	box.size = CHASSIS_SIZE
	col.shape = box
	col.position = Vector3(0.0, CHASSIS_Y_OFFSET, 0.0)
	add_child(col)


func _build_wheels() -> void:
	var wheel_mat := StandardMaterial3D.new()
	wheel_mat.albedo_color = Color(0.05, 0.05, 0.055)
	wheel_mat.roughness = 0.92
	wheel_mat.metallic = 0.0

	var sidewall_mat := StandardMaterial3D.new()
	sidewall_mat.albedo_color = Color(0.075, 0.075, 0.082)
	sidewall_mat.roughness = 0.82

	var rim_mat := StandardMaterial3D.new()
	rim_mat.albedo_color = Color(0.14, 0.15, 0.17)
	rim_mat.metallic = 0.85
	rim_mat.roughness = 0.24

	var rotor_mat := StandardMaterial3D.new()
	rotor_mat.albedo_color = Color(0.58, 0.60, 0.64)
	rotor_mat.metallic = 0.90
	rotor_mat.roughness = 0.22

	var cap_mat := StandardMaterial3D.new()
	cap_mat.albedo_color = Color(0.84, 0.86, 0.90)
	cap_mat.metallic = 0.96
	cap_mat.roughness = 0.14

	var tire_mesh := CylinderMesh.new()
	tire_mesh.top_radius = WHEEL_RADIUS_M
	tire_mesh.bottom_radius = WHEEL_RADIUS_M
	tire_mesh.height = 0.245
	tire_mesh.radial_segments = 20

	var wall_mesh := CylinderMesh.new()
	wall_mesh.top_radius = WHEEL_RADIUS_M * 0.86
	wall_mesh.bottom_radius = WHEEL_RADIUS_M * 0.86
	wall_mesh.height = 0.256
	wall_mesh.radial_segments = 20

	var rim_mesh := CylinderMesh.new()
	rim_mesh.top_radius = WHEEL_RADIUS_M * 0.62
	rim_mesh.bottom_radius = WHEEL_RADIUS_M * 0.62
	rim_mesh.height = 0.264
	rim_mesh.radial_segments = 16

	var rotor_mesh := CylinderMesh.new()
	rotor_mesh.top_radius = WHEEL_RADIUS_M * 0.45
	rotor_mesh.bottom_radius = WHEEL_RADIUS_M * 0.45
	rotor_mesh.height = 0.08
	rotor_mesh.radial_segments = 14

	var cap_mesh := CylinderMesh.new()
	cap_mesh.top_radius = WHEEL_RADIUS_M * 0.22
	cap_mesh.bottom_radius = WHEEL_RADIUS_M * 0.24
	cap_mesh.height = 0.276
	cap_mesh.radial_segments = 12

	# Q1 Round 3: AWD (4 traction wheels) to eliminate RWD fishtail and yaw wobble.
	var specs: Array = [
		["WheelFL", Vector3(-WHEEL_X, WHEEL_Y, WHEEL_Z_FRONT), true, true, FRONT_GRIP],
		["WheelFR", Vector3(WHEEL_X, WHEEL_Y, WHEEL_Z_FRONT), true, true, FRONT_GRIP],
		["WheelRL", Vector3(-WHEEL_X, WHEEL_Y, WHEEL_Z_REAR), false, true, REAR_GRIP],
		["WheelRR", Vector3(WHEEL_X, WHEEL_Y, WHEEL_Z_REAR), false, true, REAR_GRIP],
	]

	for s in specs:
		var w := VehicleWheel3D.new()
		w.name = str(s[0])
		w.position = s[1] as Vector3
		w.use_as_steering = bool(s[2])
		w.use_as_traction = bool(s[3])
		w.wheel_radius = WHEEL_RADIUS_M
		w.wheel_rest_length = WHEEL_REST_LEN_M
		w.suspension_travel = SUSP_TRAVEL_M
		w.suspension_stiffness = SUSP_STIFFNESS
		w.suspension_max_force = SUSP_MAX_FORCE
		w.damping_compression = DAMP_COMP
		w.damping_relaxation = DAMP_RELAX
		w.wheel_friction_slip = float(s[4])
		w.wheel_roll_influence = ROLL_INFLUENCE

		for part_cfg in [
			["TireMesh", tire_mesh, wheel_mat],
			["SidewallMesh", wall_mesh, sidewall_mat],
			["RimMesh", rim_mesh, rim_mat],
			["RotorMesh", rotor_mesh, rotor_mat],
			["CenterCapMesh", cap_mesh, cap_mat],
		]:
			var pm := MeshInstance3D.new()
			pm.name = str(part_cfg[0])
			pm.mesh = part_cfg[1] as Mesh
			pm.material_override = part_cfg[2] as Material
			pm.rotation_degrees = Vector3(0.0, 0.0, 90.0)
			pm.visibility_range_end = 220.0
			w.add_child(pm)

		add_child(w)
		wheels.append(w)


func _build_q3_cruiser_visual() -> void:
	## Police v2 Q3: CarConcept.glb midnight-black cruiser + push bumper + door emblems +
	## 6-segment alternating red/blue lightbar + 2 shadowless road-wash OmniLight3Ds.
	var visual := Node3D.new()
	visual.name = "PV2VisualQ3"
	add_child(visual)

	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.03, 0.035, 0.05)
	body_mat.roughness = 0.18
	body_mat.metallic = 0.68
	body_mat.clearcoat_enabled = true
	body_mat.clearcoat = 1.0
	body_mat.clearcoat_roughness = 0.03

	var door_white_mat := StandardMaterial3D.new()
	door_white_mat.albedo_color = Color(0.93, 0.94, 0.96)
	door_white_mat.roughness = 0.20
	door_white_mat.metallic = 0.22
	door_white_mat.clearcoat_enabled = true
	door_white_mat.clearcoat = 1.0
	door_white_mat.clearcoat_roughness = 0.04

	var trim_mat := StandardMaterial3D.new()
	trim_mat.albedo_color = Color(0.09, 0.10, 0.12)
	trim_mat.roughness = 0.50
	trim_mat.metallic = 0.55

	var glass_mat := StandardMaterial3D.new()
	glass_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass_mat.albedo_color = Color(0.02, 0.03, 0.05, 0.84)
	glass_mat.roughness = 0.05
	glass_mat.metallic = 0.25

	var headlight_mat := _make_bar_mat(Color(1.0, 0.96, 0.86), 3.2)
	var taillight_mat := _make_bar_mat(Color(1.0, 0.08, 0.06), 2.6)

	var roof_y: float = 1.24
	var mounted_glb: bool = false
	if ResourceLoader.exists(ASSET_CRUISER_GLB):
		var ps: PackedScene = load(ASSET_CRUISER_GLB) as PackedScene
		if ps != null:
			var model: Node3D = ps.instantiate() as Node3D
			if model != null:
				visual.add_child(model)
				var aabb: AABB = _compute_local_aabb(model)
				if aabb.size.length() > 0.05:
					if aabb.size.x > aabb.size.z * 1.15:
						model.rotation_degrees.y = 90.0
					var sc: float = 4.45 / maxf(maxf(aabb.size.x, aabb.size.z), 0.1)
					model.scale = Vector3(sc, sc, sc)
					var vaabb: AABB = model.transform * aabb
					model.position = Vector3(-vaabb.get_center().x, -0.20 - vaabb.position.y, -vaabb.get_center().z)
					vaabb = model.transform * aabb
					roof_y = maxf(1.18, vaabb.end.y - 0.02)
				# Hide entire WheelFront/Rear (including unnamed tire child meshes posed at 30 deg!) + Axles
				for nd in model.find_children("*", "Node3D", true, false):
					var nd_nm: String = str(nd.name).to_lower()
					if nd_nm.begins_with("wheel") or nd_nm.begins_with("axle"):
						(nd as Node3D).visible = false
				# Hide interior/engine submeshes for draw-call efficiency and apply B&W Pursuit Interceptor livery
				for mi in model.find_children("*", "MeshInstance3D", true, false):
					var m: MeshInstance3D = mi as MeshInstance3D
					var nm: String = m.name.to_lower()
					var in_wheel_branch: bool = false
					var pcur: Node = m.get_parent()
					while pcur != null and pcur != model:
						var pnm: String = str(pcur.name).to_lower()
						if pnm.begins_with("wheel") or pnm.begins_with("axle"):
							in_wheel_branch = true
							break
						pcur = pcur.get_parent()
					if in_wheel_branch or nm.contains("wheel") or nm.contains("tire") or nm.contains("rim") or nm.contains("axle") or nm.contains("khronos") or nm.contains("logo"):
						m.visible = false  # VehicleWheel3D draws properly aligned spinning wheels
						continue
					if nm.begins_with("interior") or nm.begins_with("engine"):
						m.visible = false
						continue
					if nm.contains("glass") or nm.contains("window") or nm.contains("windshield"):
						m.material_override = glass_mat
						m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					elif nm.contains("headlight"):
						m.material_override = headlight_mat
					elif nm.contains("taillight") or nm.contains("turnsignal"):
						m.material_override = taillight_mat
					elif nm.contains("door") or nm.contains("roofpanel"):
						m.material_override = door_white_mat
					elif nm.contains("body") or nm.contains("chassis") or nm.contains("hood") or nm.contains("roof") or nm.contains("fender") or nm.contains("panel") or nm.contains("pillar"):
						m.material_override = body_mat
					else:
						m.material_override = trim_mat
					m.visibility_range_end = 220.0
					m.visibility_range_end_margin = 15.0
				mounted_glb = true

	if not mounted_glb:
		var chassis := MeshInstance3D.new()
		var cm := BoxMesh.new()
		cm.size = Vector3(1.88, 0.58, 4.38)
		chassis.mesh = cm
		chassis.material_override = body_mat
		chassis.position = Vector3(0.0, 0.50, 0.0)
		visual.add_child(chassis)
		var cabin := MeshInstance3D.new()
		var cbm := BoxMesh.new()
		cbm.size = Vector3(1.62, 0.46, 2.05)
		cabin.mesh = cbm
		cabin.material_override = glass_mat
		cabin.position = Vector3(0.0, 0.99, -0.10)
		visual.add_child(cabin)

	# Heavy-duty front police push bumper
	var bumper := MeshInstance3D.new()
	var bpm := BoxMesh.new()
	bpm.size = Vector3(1.52, 0.34, 0.16)
	bumper.mesh = bpm
	bumper.material_override = trim_mat
	bumper.position = Vector3(0.0, 0.48, 2.26)
	visual.add_child(bumper)

	# Left and right "IRON BAY PD" crisp door emblems
	for side: float in [-1.0, 1.0]:
		var lbl := Label3D.new()
		lbl.name = "DoorBadge_%s" % ("L" if side < 0.0 else "R")
		lbl.text = "IRON BAY PD\nINTERCEPTOR"
		lbl.font_size = 24
		lbl.pixel_size = 0.0045
		lbl.modulate = Color(0.96, 0.97, 0.99)
		lbl.outline_modulate = Color(0.03, 0.05, 0.12)
		lbl.outline_size = 6
		lbl.position = Vector3(side * 0.98, 0.64, 0.08)
		lbl.rotation_degrees.y = -90.0 if side < 0.0 else 90.0
		lbl.visibility_range_end = 75.0
		visual.add_child(lbl)

	# 6-segment emergency lightbar (3 red left, center white strobe, 3 blue right)
	_mat_red_bar = _make_bar_mat(Color(1.0, 0.10, 0.08), 7.5)
	_mat_blue_bar = _make_bar_mat(Color(0.08, 0.38, 1.0), 7.5)
	_mat_white_bar = _make_bar_mat(Color(0.95, 0.97, 1.0), 5.0)

	var bar_mount := MeshInstance3D.new()
	var bmm := BoxMesh.new()
	bmm.size = Vector3(1.18, 0.04, 0.24)
	bar_mount.mesh = bmm
	bar_mount.material_override = trim_mat
	bar_mount.position = Vector3(0.0, roof_y + 0.02, -0.05)
	visual.add_child(bar_mount)

	var seg_xs: Array[float] = [-0.48, -0.32, -0.16, 0.0, 0.16, 0.32, 0.48]
	var seg_mesh := BoxMesh.new()
	seg_mesh.size = Vector3(0.145, 0.11, 0.22)
	for i in range(seg_xs.size()):
		var seg := MeshInstance3D.new()
		seg.name = "LightbarSeg_%d" % i
		seg.mesh = seg_mesh
		if i < 3:
			seg.material_override = _mat_red_bar
		elif i == 3:
			seg.material_override = _mat_white_bar
		else:
			seg.material_override = _mat_blue_bar
		seg.position = Vector3(seg_xs[i], roof_y + 0.09, -0.05)
		seg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		visual.add_child(seg)

	# 2 shadowless red/blue road-wash OmniLight3Ds
	_omni_red = OmniLight3D.new()
	_omni_red.name = "RoadWashRed"
	_omni_red.light_color = Color(1.0, 0.14, 0.10)
	_omni_red.omni_range = 10.5
	_omni_red.light_energy = 0.0
	_omni_red.shadow_enabled = false
	_omni_red.position = Vector3(-0.45, roof_y + 0.32, -0.05)
	visual.add_child(_omni_red)

	_omni_blue = OmniLight3D.new()
	_omni_blue.name = "RoadWashBlue"
	_omni_blue.light_color = Color(0.12, 0.42, 1.0)
	_omni_blue.omni_range = 10.5
	_omni_blue.light_energy = 0.0
	_omni_blue.shadow_enabled = false
	_omni_blue.position = Vector3(0.45, roof_y + 0.32, -0.05)
	visual.add_child(_omni_blue)


func _make_bar_mat(col: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	m.roughness = 0.18
	return m


func _compute_local_aabb(root: Node3D) -> AABB:
	var out := AABB()
	var first: bool = true
	var inv: Transform3D = root.transform.affine_inverse()
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			var mi: MeshInstance3D = n as MeshInstance3D
			var rel: Transform3D = Transform3D.IDENTITY
			var cur: Node = mi
			while cur != null and cur != root:
				if cur is Node3D:
					rel = (cur as Node3D).transform * rel
				cur = cur.get_parent()
			var a: AABB = (inv * rel) * mi.get_aabb()
			if first:
				out = a
				first = false
			else:
				out = out.merge(a)
		for c in n.get_children():
			stack.append(c)
	return out


func _build_siren_audio() -> void:
	if DisplayServer.get_name() == "headless":
		return
	_siren_player = AudioStreamPlayer3D.new()
	_siren_player.name = "PV2DopplerSiren"
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = 22050.0
	gen.buffer_length = 0.18
	_siren_player.stream = gen
	_siren_player.unit_size = 16.0
	_siren_player.max_distance = 135.0
	_siren_player.volume_db = -10.0
	_siren_player.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_PHYSICS_STEP
	if AudioServer.get_bus_index(&"Sirens") >= 0:
		_siren_player.bus = &"Sirens"
	_siren_player.position = Vector3(0.0, 1.35, 0.2)
	add_child(_siren_player)


func _process(delta: float) -> void:
	if is_stowed:
		return
	_flash_t += delta
	# Authentic alternating double-flash red/blue lightbar + road wash
	var cyc: float = fmod(_flash_t * 3.2 + float(unit_id) * 0.35, 1.0)
	var red_on: bool = (cyc < 0.16) or (cyc >= 0.22 and cyc < 0.38)
	var blue_on: bool = (cyc >= 0.50 and cyc < 0.66) or (cyc >= 0.72 and cyc < 0.88)
	var white_on: bool = (cyc >= 0.40 and cyc < 0.46) or (cyc >= 0.90 and cyc < 0.96)
	if _mat_red_bar != null:
		_mat_red_bar.emission_energy_multiplier = 9.5 if red_on else 0.45
	if _mat_blue_bar != null:
		_mat_blue_bar.emission_energy_multiplier = 9.5 if blue_on else 0.45
	if _mat_white_bar != null:
		_mat_white_bar.emission_energy_multiplier = 8.0 if white_on else 0.35
	if _omni_red != null:
		_omni_red.light_energy = 2.6 if red_on else 0.0
	if _omni_blue != null:
		_omni_blue.light_energy = 2.6 if blue_on else 0.0
	_pump_siren_audio()


func _pump_siren_audio() -> void:
	if _siren_player == null or not _siren_player.playing:
		return
	if _siren_pb == null:
		_siren_pb = _siren_player.get_stream_playback() as AudioStreamGeneratorPlayback
	if _siren_pb == null:
		return
	var frames: int = _siren_pb.get_frames_available()
	if frames <= 0:
		return
	var sr: float = 22050.0
	var lfo_hz: float = 0.45 if (unit_id % 2 == 0) else 1.55  # wail on unit 0, yelp on unit 1
	for _i in range(frames):
		_siren_lfo = fmod(_siren_lfo + lfo_hz / sr, 1.0)
		var sweep: float = 0.5 - 0.5 * cos(_siren_lfo * TAU)
		var freq: float = lerpf(620.0, 1280.0, sweep)
		_siren_phase = fmod(_siren_phase + freq / sr, 1.0)
		# Soft clipped harmonic siren tone (click-free continuous phase)
		var s: float = sin(_siren_phase * TAU) * 0.72 + sin(_siren_phase * TAU * 2.0) * 0.18
		var amp: float = clampf(s * 0.28, -0.35, 0.35)
		_siren_pb.push_frame(Vector2(amp, amp))


func stow() -> void:
	is_stowed = true
	engine_force = 0.0
	brake = 0.0
	steering = 0.0
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	visible = false
	process_mode = Node.PROCESS_MODE_DISABLED
	if _omni_red != null:
		_omni_red.light_energy = 0.0
	if _omni_blue != null:
		_omni_blue.light_energy = 0.0
	if _siren_player != null and _siren_player.playing:
		_siren_player.stop()
		_siren_pb = null
	set_meta("pv2_state", "stowed")
	if is_inside_tree():
		var xf := Transform3D(Basis.IDENTITY, Vector3(0.0, -60.0 - float(unit_id) * 6.0, 0.0))
		global_transform = xf
		PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, xf)
		PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)
		PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)


func deploy_at(ground_pos: Vector3, face_dir: Vector3) -> void:
	## Place cop on the road facing face_dir (+Z forward). Allowed on unstow/reposition only.
	var dir: Vector3 = Vector3(face_dir.x, 0.0, face_dir.z)
	if dir.length_squared() < 0.001:
		dir = Vector3(0.0, 0.0, 1.0)
	dir = dir.normalized()
	# Basis.looking_at points -Z at target, so pass -dir so +Z faces dir.
	var basis: Basis = Basis.looking_at(-dir, Vector3.UP)
	var spawn_pos: Vector3 = ground_pos + Vector3(0.0, 0.36, 0.0)
	var xf := Transform3D(basis, spawn_pos)

	is_stowed = false
	process_mode = Node.PROCESS_MODE_INHERIT
	engine_force = 0.0
	brake = 0.0
	steering = 0.0
	global_transform = xf
	if is_inside_tree():
		PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, xf)
		PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)
		PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	reset_physics_interpolation()
	visible = true
	if _siren_player != null and not _siren_player.playing:
		_siren_player.play()
		_siren_pb = _siren_player.get_stream_playback() as AudioStreamGeneratorPlayback
	set_meta("pv2_state", "chase")


func tick_cooldowns(delta: float) -> void:
	_reposition_cd = maxf(0.0, _reposition_cd - delta)


func can_reposition() -> bool:
	return _reposition_cd <= 0.0


func mark_repositioned(cooldown_sec: float = 6.0) -> void:
	_reposition_cd = cooldown_sec


func get_forward_dir() -> Vector3:
	var f: Vector3 = global_transform.basis.z
	f.y = 0.0
	if f.length_squared() < 0.0001:
		return Vector3(0.0, 0.0, 1.0)
	return f.normalized()


func get_forward_speed() -> float:
	return linear_velocity.dot(get_forward_dir())


func get_wheels_in_contact() -> int:
	var c: int = 0
	for w in wheels:
		if w.is_in_contact():
			c += 1
	return c


func get_max_slip() -> float:
	var min_skid: float = 1.0
	for w in wheels:
		min_skid = minf(min_skid, w.get_skidinfo())
	return clampf(1.0 - min_skid, 0.0, 1.0)


func reset_wall_hit_count() -> void:
	wall_hit_count = 0


func _on_body_entered(body: Node) -> void:
	if is_stowed or not (body is CollisionObject3D):
		return
	var co: CollisionObject3D = body as CollisionObject3D
	if not co.get_collision_layer_value(1):
		return
	# Ignore floor/road normal contacts — only count impacts while moving > 3 m/s against non-floor or sharp hits
	var spd: float = Vector2(linear_velocity.x, linear_velocity.z).length()
	if spd <= 3.0:
		return
	var now: int = Time.get_ticks_msec()
	if now - _last_wall_hit_msec < 600:
		return
	_last_wall_hit_msec = now
	wall_hit_count += 1
	wall_hit_detected.emit(self, spd)
