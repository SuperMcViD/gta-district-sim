# res://modules/police_v2/pv2_interceptor.gd
## Iron Bay Police Cars v2 — Phase Q1 real VehicleBody3D police interceptor.
## Local forward is +Z (VehicleBody3D convention). Origin sits low for stability.
extends VehicleBody3D

signal wall_hit_detected(cop: VehicleBody3D, speed_mps: float)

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
const WHEEL_X: float = 0.90
const WHEEL_Y: float = 0.16
const WHEEL_Z_FRONT: float = 1.42
const WHEEL_Z_REAR: float = -1.42

var unit_id: int = 0
var is_stowed: bool = true
var wheels: Array[VehicleWheel3D] = []
var wall_hit_count: int = 0

var _last_wall_hit_msec: int = 0
var _reposition_cd: float = 0.0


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
	_build_q1_placeholder_visual()

	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)

	stow()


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
	wheel_mat.albedo_color = Color(0.08, 0.08, 0.09)
	wheel_mat.roughness = 0.85

	var rim_mat := StandardMaterial3D.new()
	rim_mat.albedo_color = Color(0.72, 0.75, 0.78)
	rim_mat.metallic = 0.75
	rim_mat.roughness = 0.30

	var tire_mesh := CylinderMesh.new()
	tire_mesh.top_radius = WHEEL_RADIUS_M
	tire_mesh.bottom_radius = WHEEL_RADIUS_M
	tire_mesh.height = 0.24
	tire_mesh.radial_segments = 16

	var rim_mesh := CylinderMesh.new()
	rim_mesh.top_radius = WHEEL_RADIUS_M * 0.58
	rim_mesh.bottom_radius = WHEEL_RADIUS_M * 0.58
	rim_mesh.height = 0.255
	rim_mesh.radial_segments = 12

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

		var tire := MeshInstance3D.new()
		tire.name = "TireMesh"
		tire.mesh = tire_mesh
		tire.material_override = wheel_mat
		tire.rotation_degrees = Vector3(0.0, 0.0, 90.0)
		w.add_child(tire)

		var rim := MeshInstance3D.new()
		rim.name = "RimMesh"
		rim.mesh = rim_mesh
		rim.material_override = rim_mat
		rim.rotation_degrees = Vector3(0.0, 0.0, 90.0)
		w.add_child(rim)

		add_child(w)
		wheels.append(w)


func _build_q1_placeholder_visual() -> void:
	## Minimal Q1 cruiser silhouette (full model/livery/lightbar arrive in Q3).
	var visual := Node3D.new()
	visual.name = "PV2VisualQ1"
	add_child(visual)

	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.05, 0.07, 0.11)
	body_mat.roughness = 0.35
	body_mat.metallic = 0.60
	body_mat.clearcoat_enabled = true
	body_mat.clearcoat = 1.0
	body_mat.clearcoat_roughness = 0.05

	var white_mat := StandardMaterial3D.new()
	white_mat.albedo_color = Color(0.92, 0.93, 0.95)
	white_mat.roughness = 0.30
	white_mat.clearcoat_enabled = true
	white_mat.clearcoat = 1.0
	white_mat.clearcoat_roughness = 0.05

	var glass_mat := StandardMaterial3D.new()
	glass_mat.albedo_color = Color(0.06, 0.09, 0.13)
	glass_mat.roughness = 0.08
	glass_mat.metallic = 0.25

	var red_mat := StandardMaterial3D.new()
	red_mat.albedo_color = Color(1.0, 0.12, 0.10)
	red_mat.emission_enabled = true
	red_mat.emission = Color(1.0, 0.12, 0.10)
	red_mat.emission_energy_multiplier = 4.0

	var blue_mat := StandardMaterial3D.new()
	blue_mat.albedo_color = Color(0.10, 0.35, 1.0)
	blue_mat.emission_enabled = true
	blue_mat.emission = Color(0.10, 0.35, 1.0)
	blue_mat.emission_energy_multiplier = 4.0

	var chassis := MeshInstance3D.new()
	var cm := BoxMesh.new()
	cm.size = Vector3(1.88, 0.58, 4.38)
	chassis.mesh = cm
	chassis.material_override = body_mat
	chassis.position = Vector3(0.0, 0.50, 0.0)
	visual.add_child(chassis)

	var doors := MeshInstance3D.new()
	var dm := BoxMesh.new()
	dm.size = Vector3(1.90, 0.52, 1.85)
	doors.mesh = dm
	doors.material_override = white_mat
	doors.position = Vector3(0.0, 0.51, 0.05)
	visual.add_child(doors)

	var cabin := MeshInstance3D.new()
	var cbm := BoxMesh.new()
	cbm.size = Vector3(1.62, 0.46, 2.05)
	cabin.mesh = cbm
	cabin.material_override = glass_mat
	cabin.position = Vector3(0.0, 0.99, -0.10)
	visual.add_child(cabin)

	var roof := MeshInstance3D.new()
	var rfm := BoxMesh.new()
	rfm.size = Vector3(1.56, 0.06, 1.75)
	roof.mesh = rfm
	roof.material_override = white_mat
	roof.position = Vector3(0.0, 1.24, -0.10)
	visual.add_child(roof)

	var bar_l := MeshInstance3D.new()
	var blm := BoxMesh.new()
	blm.size = Vector3(0.55, 0.12, 0.24)
	bar_l.mesh = blm
	bar_l.material_override = red_mat
	bar_l.position = Vector3(-0.30, 1.33, -0.05)
	visual.add_child(bar_l)

	var bar_r := MeshInstance3D.new()
	var brm := BoxMesh.new()
	brm.size = Vector3(0.55, 0.12, 0.24)
	bar_r.mesh = brm
	brm.size = Vector3(0.55, 0.12, 0.24)
	bar_r.material_override = blue_mat
	bar_r.position = Vector3(0.30, 1.33, -0.05)
	visual.add_child(bar_r)


func stow() -> void:
	is_stowed = true
	engine_force = 0.0
	brake = 0.0
	steering = 0.0
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	visible = false
	process_mode = Node.PROCESS_MODE_DISABLED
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
