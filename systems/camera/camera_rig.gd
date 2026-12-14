class_name IronBayCameraRig
extends Node3D

@export var vehicle_forward_sign: float = 1.0
@export var height_foot: float = 1.65
@export var height_car: float = 1.75
@export var arm_foot: float = 3.6
@export var arm_car: float = 6.2
@export var stiffness: float = 9.0
@export var lookahead: float = 0.22
@export var base_fov: float = 70.0
@export var fov_kick: float = 14.0
@export var fov_kick_at: float = 40.0
@export var mouse_sens: float = 0.0028
@export var recenter_delay: float = 1.5
@export var recenter_rate: float = 2.5

var yaw: Node3D
var pitch: Node3D
var arm: SpringArm3D
var cam: Camera3D

var target: Node3D
var _idle: float = 0.0
var _shake: float = 0.0
var _rmb_held: bool = false
var _external_camera_override: bool = false

func _ready() -> void:
	top_level = true
	add_to_group(&"camera_rig")
	yaw = get_node_or_null("Yaw") as Node3D
	if yaw == null:
		yaw = Node3D.new()
		yaw.name = "Yaw"
		add_child(yaw)
	pitch = yaw.get_node_or_null("Pitch") as Node3D
	if pitch == null:
		pitch = Node3D.new()
		pitch.name = "Pitch"
		pitch.rotation.x = deg_to_rad(-12.0)
		yaw.add_child(pitch)
	arm = pitch.get_node_or_null("SpringArm3D") as SpringArm3D
	if arm == null:
		arm = SpringArm3D.new()
		arm.name = "SpringArm3D"
		arm.collision_mask = 1
		var sp := SphereShape3D.new()
		sp.radius = 0.3
		arm.shape = sp
		arm.spring_length = arm_foot
		pitch.add_child(arm)
	cam = arm.get_node_or_null("Camera3D") as Camera3D
	if cam == null:
		cam = Camera3D.new()
		cam.name = "Camera3D"
		cam.fov = base_fov
		cam.far = 900.0
		arm.add_child(cam)
	cam.current = true

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseButton:
		var mb: InputEventMouseButton = e as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			_rmb_held = mb.pressed
	elif e is InputEventMouseMotion:
		var mm: InputEventMouseMotion = e as InputEventMouseMotion
		if _rmb_held or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			yaw.rotate_y(-mm.relative.x * mouse_sens)
			pitch.rotation.x = clampf(pitch.rotation.x - mm.relative.y * mouse_sens, deg_to_rad(-55.0), deg_to_rad(20.0))
			_idle = 0.0
	elif e is InputEventKey:
		var ek: InputEventKey = e as InputEventKey
		if ek.pressed and ek.keycode == KEY_ESCAPE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func set_external_camera_override(enabled: bool) -> void:
	_external_camera_override = enabled

func add_shake(amount: float) -> void:
	_shake = clampf(_shake + amount, 0.0, 1.0)

func _resolve_target() -> Node3D:
	var sm: Node = get_tree().root.find_child("StateMachine", true, false)
	if sm:
		var cur_state: Variant = sm.get("current_state")
		var active_veh: Variant = sm.get("active_vehicle")
		if typeof(cur_state) == TYPE_INT and int(cur_state) == 1 and active_veh is Node3D:
			var veh: Node3D = active_veh as Node3D
			for old_v in get_tree().get_nodes_in_group(&"player_vehicle"):
				if not (old_v == veh):
					old_v.remove_from_group(&"player_vehicle")
			if not veh.is_in_group(&"player_vehicle"):
				veh.add_to_group(&"player_vehicle")
			return veh
		else:
			for old_v in get_tree().get_nodes_in_group(&"player_vehicle"):
				old_v.remove_from_group(&"player_vehicle")
	var v_node: Node3D = get_tree().get_first_node_in_group(&"player_vehicle") as Node3D
	if v_node:
		return v_node
	var p_node: Node3D = get_tree().get_first_node_in_group(&"player_on_foot") as Node3D
	if p_node:
		return p_node
	return get_tree().root.find_child("Player", true, false) as Node3D

func _physics_process(dt: float) -> void:
	if cam and not cam.current and not _external_camera_override:
		cam.current = true
	var t: Node3D = _resolve_target()
	if t == null:
		return
	if not (t == target):
		if target is CollisionObject3D:
			arm.remove_excluded_object((target as CollisionObject3D).get_rid())
		target = t
		if target is CollisionObject3D:
			arm.add_excluded_object((target as CollisionObject3D).get_rid())
	var vel: Vector3 = Vector3.ZERO
	if target is RigidBody3D:
		vel = (target as RigidBody3D).linear_velocity
	elif target is CharacterBody3D:
		vel = (target as CharacterBody3D).velocity
	var in_car: bool = target is VehicleBody3D
	var h: float = height_car if in_car else height_foot
	var goal: Vector3 = target.global_position + Vector3.UP * h + vel * lookahead
	if global_position.distance_to(goal) > 40.0:
		global_position = goal
	else:
		global_position = global_position.lerp(goal, 1.0 - exp(-stiffness * dt))
	arm.spring_length = lerpf(arm.spring_length, arm_car if in_car else arm_foot, 1.0 - exp(-3.5 * dt))
	var speed: float = vel.length()
	cam.fov = lerpf(cam.fov, base_fov + fov_kick * clampf(speed / fov_kick_at, 0.0, 1.0), 1.0 - exp(-4.0 * dt))
	_idle += dt
	if in_car and _idle > recenter_delay and speed > 3.0:
		var flat_v: Vector3 = Vector3(vel.x, 0.0, vel.z)
		var f: Vector3 = target.global_basis.z * vehicle_forward_sign
		if flat_v.length_squared() > 9.0:
			var align_dot: float = flat_v.normalized().dot(f.normalized())
			if align_dot > 0.25:
				f = flat_v.normalized()
		yaw.rotation.y = lerp_angle(yaw.rotation.y, atan2(-f.x, -f.z), 1.0 - exp(-recenter_rate * dt))
		pitch.rotation.x = lerpf(pitch.rotation.x, deg_to_rad(-12.0), 1.0 - exp(-recenter_rate * dt))
	if _shake > 0.0:
		cam.h_offset = randf_range(-1.0, 1.0) * _shake * 0.15
		cam.v_offset = randf_range(-1.0, 1.0) * _shake * 0.15
		_shake = maxf(_shake - dt * 2.5, 0.0)
	else:
		cam.h_offset = 0.0
		cam.v_offset = 0.0
