class_name PedestrianAgent
extends CharacterBody3D

@export var walk_speed: float = 1.4
@export var run_speed: float = 4.0

var path: Path3D
var path_offset: float = 0.0
var direction_sign: float = 1.0
var lateral_offset: float = 0.0
var half_width: float = 1.2
var road_side: float = 1.0

var _flee_timer: float = 0.0
var _down_timer: float = 0.0
var _visual_root: Node3D
var _danger_area: Area3D
var _anim_player: AnimationPlayer
var _walk_t: float = 0.0
var _leg_l: Node3D
var _leg_r: Node3D
var _arm_l: Node3D
var _arm_r: Node3D

func _ready() -> void:
	collision_layer = 16
	collision_mask = 1 | 16
	add_to_group(&"pedestrian")
	_visual_root = get_node_or_null("Visual") as Node3D
	_danger_area = get_node_or_null("DangerSense") as Area3D
	if _visual_root:
		_anim_player = _visual_root.find_child("AnimationPlayer", true, false) as AnimationPlayer
		_leg_l = _visual_root.get_node_or_null("LegL") as Node3D
		_leg_r = _visual_root.get_node_or_null("LegR") as Node3D
		_arm_l = _visual_root.get_node_or_null("ArmL") as Node3D
		_arm_r = _visual_root.get_node_or_null("ArmR") as Node3D

func setup_on_path(p: Path3D, start_offset: float, dir_sign: float = 1.0) -> void:
	path = p
	path_offset = start_offset
	direction_sign = dir_sign
	half_width = float(path.get_meta("half_width", 1.2))
	road_side = float(path.get_meta("road_side", 1.0))
	lateral_offset = clampf(randf_range(-0.4, 0.4), -(half_width - 0.4), half_width - 0.4)
	_place_from_path()

func _place_from_path() -> void:
	if path == null:
		return
	var curve: Curve3D = path.curve
	var length: float = maxf(curve.get_baked_length(), 1.0)
	path_offset = fposmod(path_offset, length)
	var xf: Transform3D = path.global_transform * curve.sample_baked_with_rotation(path_offset)
	var side_vec: Vector3 = xf.basis.x.normalized()
	global_position = xf.origin + side_vec * lateral_offset + Vector3.UP * 0.05

func _physics_process(dt: float) -> void:
	if path == null:
		return
	if _down_timer > 0.0:
		_down_timer = maxf(_down_timer - dt, 0.0)
		if _visual_root:
			_visual_root.rotation.x = lerpf(_visual_root.rotation.x, deg_to_rad(80.0), minf(dt * 8.0, 1.0))
		if _down_timer <= 0.0:
			if _visual_root:
				_visual_root.rotation.x = 0.0
			path_offset += 25.0
			_place_from_path()
		return

	_check_danger(dt)
	var cur_speed: float = run_speed if _flee_timer > 0.0 else walk_speed
	if _flee_timer > 0.0:
		_flee_timer = maxf(_flee_timer - dt, 0.0)
		var safe_side: float = -road_side * (half_width - 0.4)
		lateral_offset = move_toward(lateral_offset, safe_side, 2.5 * dt)

	var blocked_by_ped: bool = false
	for other in get_tree().get_nodes_in_group(&"pedestrian"):
		if other == self or not (other is Node3D):
			continue
		var onode: Node3D = other as Node3D
		var delta: Vector3 = onode.global_position - global_position
		if delta.length() < 1.5:
			var fwd: Vector3 = -global_basis.z
			if delta.dot(fwd) > 0.3:
				blocked_by_ped = true
				break
	if blocked_by_ped:
		cur_speed *= 0.25

	var curve: Curve3D = path.curve
	var length: float = maxf(curve.get_baked_length(), 1.0)
	var next_off: float = fposmod(path_offset + direction_sign * cur_speed * dt, length)
	var xf: Transform3D = path.global_transform * curve.sample_baked_with_rotation(next_off)
	var side_vec: Vector3 = xf.basis.x.normalized()
	lateral_offset = clampf(lateral_offset, -(half_width - 0.4), half_width - 0.4)
	var target_pos: Vector3 = xf.origin + side_vec * lateral_offset
	var move_vec: Vector3 = target_pos - global_position
	move_vec.y = 0.0

	if move_vec.length_squared() > 0.0004:
		var look_dir: Vector3 = move_vec.normalized()
		rotation.y = lerp_angle(rotation.y, atan2(-look_dir.x, -look_dir.z), minf(dt * 8.0, 1.0))

	velocity = Vector3(move_vec.x / maxf(dt, 0.001), -9.8 if not is_on_floor() else 0.0, move_vec.z / maxf(dt, 0.001))
	move_and_slide()
	path_offset = next_off

	for i in get_slide_collision_count():
		var col: KinematicCollision3D = get_slide_collision(i)
		var collider: Object = col.get_collider()
		if collider is RigidBody3D:
			var spd: float = (collider as RigidBody3D).linear_velocity.length()
			if spd > 6.0:
				_down_timer = 3.0
				return

	_animate(cur_speed, dt)

func _check_danger(_dt: float) -> void:
	if _danger_area == null:
		return
	for body in _danger_area.get_overlapping_bodies():
		if body is RigidBody3D:
			var rb: RigidBody3D = body as RigidBody3D
			var spd: float = rb.linear_velocity.length()
			if spd > 3.0:
				var to_ped: Vector3 = global_position - rb.global_position
				to_ped.y = 0.0
				if to_ped.length_squared() > 0.01:
					var approach: float = rb.linear_velocity.dot(to_ped.normalized())
					if approach > 0.7 * spd:
						_flee_timer = 2.0
						if rb.linear_velocity.dot(-global_basis.z) < 0.0:
							direction_sign *= -1.0
						break

func _animate(speed: float, dt: float) -> void:
	if _anim_player:
		var list: PackedStringArray = _anim_player.get_animation_list()
		var want: String = "Run" if speed > 2.5 else ("Walk" if speed > 0.3 else "Idle")
		for anim_name in list:
			if anim_name.to_lower().contains(want.to_lower()):
				if not (_anim_player.current_animation == anim_name):
					_anim_player.play(anim_name)
				return
	_walk_t += dt * speed * 3.8
	var swing: float = sin(_walk_t) * (0.55 if speed > 2.5 else 0.35)
	if _leg_l:
		_leg_l.rotation.x = swing
	if _leg_r:
		_leg_r.rotation.x = -swing
	if _arm_l:
		_arm_l.rotation.x = -swing * 0.8
	if _arm_r:
		_arm_r.rotation.x = swing * 0.8
