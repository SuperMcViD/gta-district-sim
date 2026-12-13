class_name TrafficCar
extends RigidBody3D

signal wrecked(car: TrafficCar)

@export var cruise_kmh: float = 40.0
@export var accel: float = 3.2
@export var brake: float = 7.5
@export var stop_gap: float = 3.0
@export var sensor_min: float = 6.5
@export var sensor_per_mps: float = 1.4
@export var knock_speed: float = 7.0

var sensor: ShapeCast3D
var horn: AudioStreamPlayer3D
var engine_audio: AudioStreamPlayer3D
var on_screen: VisibleOnScreenNotifier3D

var lane: Path3D
var _target_speed: float = 0.0
var _stun: float = 0.0
var _player_block_t: float = 0.0
var _horn_cd: float = 0.0
var _wreck: bool = false

func _ready() -> void:
	collision_layer = 1
	collision_mask = 1 | 2 | 16
	mass = 1250.0
	can_sleep = false
	contact_monitor = true
	max_contacts_reported = 4
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0.0, 0.35, 0.0)

	sensor = get_node_or_null("SensorFront") as ShapeCast3D
	horn = get_node_or_null("Horn") as AudioStreamPlayer3D
	engine_audio = get_node_or_null("Engine") as AudioStreamPlayer3D
	on_screen = get_node_or_null("OnScreen") as VisibleOnScreenNotifier3D

	if sensor:
		sensor.add_exception(self)
		sensor.collide_with_areas = true
		sensor.collision_mask = 1 | 2 | 8 | 16
	body_entered.connect(_on_body_entered)
	if engine_audio and engine_audio.stream and DisplayServer.get_name() != "headless":
		engine_audio.play()

func _exit_tree() -> void:
	if engine_audio:
		engine_audio.stop()
		engine_audio.stream = null
	if horn:
		horn.stop()
		horn.stream = null

func spawn_on(new_lane: Path3D, offset: float) -> void:
	lane = new_lane
	_wreck = false
	_stun = 0.0
	_player_block_t = 0.0
	var xform: Transform3D = lane.global_transform * lane.curve.sample_baked_with_rotation(offset)
	xform.origin.y = maxf(xform.origin.y, 0.12)
	global_transform = xform
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	show()

func _physics_process(dt: float) -> void:
	if lane == null:
		return
	_stun = maxf(_stun - dt, 0.0)
	_horn_cd = maxf(_horn_cd - dt, 0.0)
	var fwd: Vector3 = -global_basis.z
	var speed: float = linear_velocity.dot(fwd)
	if engine_audio:
		engine_audio.pitch_scale = lerpf(0.75, 1.6, clampf(absf(speed) / 18.0, 0.0, 1.0))
	if _wreck:
		if on_screen == null or not on_screen.is_on_screen():
			wrecked.emit(self)
		return
	if _stun == 0.0 and (global_basis.y.dot(Vector3.UP) < 0.3 or _lane_distance() > 4.5):
		_wreck = true
		return
	_target_speed = _sense(speed, dt)

func _sense(speed: float, dt: float) -> float:
	var sf: float = float(lane.get_meta("speed_factor", 1.0))
	var limit: float = (cruise_kmh / 3.6) * sf
	if sensor == null:
		return limit
	sensor.target_position = Vector3(0.0, 0.0, -(sensor_min + sensor_per_mps * maxf(speed, 0.0)))
	var by_player: bool = false
	for i in sensor.get_collision_count():
		var c: Object = sensor.get_collider(i)
		if c is Area3D:
			# Only stop-zone areas carry is_red. Any other Area3D returns null, and bool(null)
			# raised "Nonexistent 'bool' constructor" here. Treat anything but a true bool as not red.
			var red_val: Variant = c.get("is_red")
			if not (red_val is bool and red_val):
				continue
		var dist: float = global_position.distance_to(sensor.get_collision_point(i)) - stop_gap
		limit = minf(limit, sqrt(2.0 * brake * maxf(dist, 0.0)))
		if c is Node:
			var cn: Node = c as Node
			if cn.is_in_group("player_on_foot") or cn.is_in_group("player_vehicle"):
				by_player = true
	if by_player and speed < 0.5:
		_player_block_t += dt
	else:
		_player_block_t = 0.0
	if _player_block_t > 1.2 and _horn_cd == 0.0:
		if horn and horn.stream:
			horn.play()
		_horn_cd = randf_range(2.0, 3.5)
	return limit

func _integrate_forces(st: PhysicsDirectBodyState3D) -> void:
	if lane == null or _wreck or _stun > 0.0:
		return
	var curve: Curve3D = lane.curve
	var s: float = curve.get_closest_offset(lane.to_local(st.transform.origin))
	var total_len: float = curve.get_baked_length()
	if s > total_len - 2.5:
		_advance_lane()
		return
	var look: Vector3 = lane.global_transform * curve.sample_baked(minf(s + 6.5, total_len))
	var dir: Vector3 = look - st.transform.origin
	dir.y = 0.0
	if dir.length_squared() < 0.001:
		return
	dir = dir.normalized()
	var fwd: Vector3 = -st.transform.basis.z
	fwd.y = 0.0
	if fwd.length_squared() < 0.001:
		return
	fwd = fwd.normalized()
	var v: Vector3 = st.linear_velocity
	var speed: float = v.dot(fwd)
	var rate: float = accel if _target_speed > speed else brake
	var new_speed: float = move_toward(speed, _target_speed, rate * st.step)
	var want: Vector3 = fwd.slerp(dir, 0.35) * new_speed
	st.linear_velocity = Vector3(want.x, v.y, want.z)
	var yaw_err: float = fwd.signed_angle_to(dir, Vector3.UP)
	st.angular_velocity = Vector3(st.angular_velocity.x * 0.8, yaw_err * 3.0, st.angular_velocity.z * 0.8)

func _advance_lane() -> void:
	var nexts: Variant = lane.get_meta("next_lanes", [])
	if nexts is Array and not (nexts as Array).is_empty():
		var arr: Array = nexts as Array
		var picked: Variant = arr.pick_random()
		if picked is NodePath:
			var next_lane: Path3D = lane.get_node_or_null(picked as NodePath) as Path3D
			if next_lane:
				lane = next_lane
				return
	_wreck = true

func _lane_distance() -> float:
	var p: Vector3 = lane.to_local(global_position)
	return p.distance_to(lane.curve.get_closest_point(p))

func _on_body_entered(body: Node) -> void:
	var other_v: Vector3 = Vector3.ZERO
	if body is RigidBody3D:
		other_v = (body as RigidBody3D).linear_velocity
	elif body is CharacterBody3D:
		other_v = (body as CharacterBody3D).velocity
	var rel: float = (linear_velocity - other_v).length()
	if rel > knock_speed:
		_stun = 2.5
	if body.is_in_group("player_on_foot") and rel > 3.0 and body.has_method("apply_knockback"):
		var push_dir: Vector3 = (body.global_position - global_position)
		push_dir.y = 0.0
		if push_dir.length_squared() > 0.001:
			push_dir = push_dir.normalized()
		else:
			push_dir = Vector3.RIGHT
		body.call("apply_knockback", push_dir * rel * 0.6 + Vector3.UP * 3.0)
