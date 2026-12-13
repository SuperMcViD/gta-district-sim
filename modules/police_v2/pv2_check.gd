# res://modules/police_v2/pv2_check.gd
## Iron Bay Police Cars v2 — v1.1 Test Harness:
## - COPDRIVE (0->27 m/s accel + 27->0 m/s brake on longest straight)
## - T1 COPCHECK (level 0 30 s baseline + levels 1, 3, 5 at 80 s each)
## - T2 Free-chase telemetry CSV at 10 Hz (including "player" row)
## - T4 Toggle verification (F7 OFF -> ON clean handoff)
extends Node

const ROUTES_PATH: String = "user://police_v2_routes.json"
const TELEMETRY_PATH: String = "user://police_telemetry.csv"
const COPCHECK_LEVELS: Array[int] = [0, 1, 3, 5]
const LEVEL0_DURATION_SEC: float = 30.0
const LEVEL_DURATION_SEC: float = 80.0
const WARMUP_SEC: float = 4.5
const LEVEL_GAP_SEC: float = 1.5
const WANTED_REFRESH_SEC: float = 4.0
const TELEMETRY_INTERVAL_SEC: float = 0.1  # 10 Hz (v1.1 Section 3)

const DriverScript = preload("res://modules/police_v2/pv2_driver.gd")

var _world_root: Node = null
var _pv2_module: Node = null
var _pursuit_director: Node = null
var _wanted_controller: Node = null
var _player: Node3D = null

var _routes: Dictionary = {}
var _routes_saved: bool = false
var _copcheck_requested: bool = false
var _copdrive_only: bool = false
var _phase: String = "idle"  # idle, warmup, copdrive, gap, level, t4, done
var _warmup_t: float = 0.0

# COPDRIVE state
var _cd_stage: String = "accel"  # accel, brake
var _cd_t: float = 0.0
var _cd_accel_s: float = -1.0
var _cd_top_speed: float = 0.0
var _cd_brake_start: Vector3 = Vector3.ZERO
var _cd_brake_m: float = -1.0
var _cd_cop: VehicleBody3D = null
var _cd_passed: bool = false

# COPCHECK state
var _level_idx: int = -1
var _level_t: float = 0.0
var _gap_t: float = 0.0
var _wanted_refresh_t: float = 0.0
var _level0_fps: float = 60.0
var _level0_low1: float = 50.0
var _level0_draw: float = 0.0

# Rabbit (v1.1: RigidBody3D on layer 3, gravity_scale 0, angular axes locked)
var _rabbit: RigidBody3D = null
var _rabbit_waypoints: Array[Vector3] = []
var _rabbit_wp_idx: int = 0
var _rabbit_dir: Vector3 = Vector3(0.0, 0.0, -1.0)
var _rabbit_curvature: float = 0.0
var _saved_player_pos: Vector3 = Vector3.ZERO
var _saved_player_in_veh: bool = false
var _saved_player_veh: Variant = null

# Per-level metrics
var _max_cops: int = 0
var _speed_sum: float = 0.0
var _speed_n: int = 0
var _max_speed: float = 0.0
var _gap18_sum: float = 0.0
var _gap18_n: int = 0
var _gap28_sum: float = 0.0
var _gap28_n: int = 0
var _gap_min: float = 99999.0
var _box_s: float = -1.0
var _stuck_events: int = 0
var _unstuck_ok: int = 0
var _teleports_seen: int = 0
var _teleports_hidden: int = 0
var _flips: int = 0
var _airborne_s: float = 0.0
var _yaw_rate_sum: float = 0.0
var _yaw_rate_sq_sum: float = 0.0
var _yaw_rate_n: int = 0
var _frame_deltas: PackedFloat32Array = PackedFloat32Array()
var _fps_sum: float = 0.0
var _fps_n: int = 0
var _phys_ms_sum: float = 0.0
var _phys_ms_n: int = 0
var _draw_sum: float = 0.0
var _draw_n: int = 0
var _cop_state: Dictionary = {}  # instance_id -> Dictionary

# T4 state
var _t4_step: int = 0
var _t4_t: float = 0.0
var _t4_ok: bool = true

# T2 free-chase telemetry (10 Hz)
var _telemetry_file: FileAccess = null
var _telemetry_t: float = 0.0
var _telemetry_elapsed: float = 0.0


func setup(world_root: Node, pv2_module: Node, pursuit_director: Node, copcheck_flag: bool, copdrive_only_flag: bool) -> void:
	_world_root = world_root
	_pv2_module = pv2_module
	_pursuit_director = pursuit_director
	_copcheck_requested = copcheck_flag
	_copdrive_only = copdrive_only_flag
	process_mode = Node.PROCESS_MODE_ALWAYS
	_refresh_refs()
	record_routes()
	if _copcheck_requested or _copdrive_only:
		_phase = "warmup"
		_warmup_t = 0.0
		print("PoliceV2 Check: %s armed (warmup %.1f s)" % [
			"--copdrive-only" if _copdrive_only else "--copcheck", WARMUP_SEC])


func _exit_tree() -> void:
	_close_telemetry()
	_cleanup_rabbit()


func record_routes() -> Dictionary:
	var loops_spec: Dictionary = {
		"coast_perimeter": [
			Vector3(-34.5, 0.1, 145.0),
			Vector3(-34.5, 0.1, -105.0),
			Vector3(113.5, 0.1, -105.0),
			Vector3(113.5, 0.1, 145.0),
		],
		"avenue_cross": [
			Vector3(-34.5, 0.1, 145.0),
			Vector3(-34.5, 0.1, 61.5),
			Vector3(39.5, 0.1, 61.5),
			Vector3(39.5, 0.1, -105.0),
			Vector3(113.5, 0.1, -105.0),
			Vector3(113.5, 0.1, 54.5),
			Vector3(32.5, 0.1, 54.5),
			Vector3(32.5, 0.1, 145.0),
		],
		"plaza_coast_circuit": [
			Vector3(-60.0, 0.1, 175.0),
			Vector3(-38.0, 0.1, 145.0),
			Vector3(-38.0, 0.1, -16.0),
			Vector3(36.0, 0.1, -16.0),
			Vector3(36.0, 0.1, 132.0),
			Vector3(-38.0, 0.1, 132.0),
			Vector3(-38.0, 0.1, 145.0),
		],
	}

	var space: PhysicsDirectSpaceState3D = null
	if _world_root is Node3D and (_world_root as Node3D).is_inside_tree():
		var w3d: World3D = (_world_root as Node3D).get_world_3d()
		if w3d != null:
			space = w3d.direct_space_state

	var out_loops: Dictionary = {}
	var loop_stats: Dictionary = {}
	var total_pts: int = 0
	var grounded_pts: int = 0
	var coast_pts: Array[Vector3] = []

	for loop_name in loops_spec.keys():
		var corners: Array = loops_spec[loop_name] as Array
		var sampled: Array = []
		var n_corners: int = corners.size()
		var total_len: float = 0.0
		var longest_straight: float = 0.0
		for i in range(n_corners):
			var a: Vector3 = corners[i] as Vector3
			var b: Vector3 = corners[(i + 1) % n_corners] as Vector3
			var seg_len: float = a.distance_to(b)
			total_len += seg_len
			if seg_len > longest_straight:
				longest_straight = seg_len
			var steps: int = maxi(1, int(floor(seg_len / 18.0)))
			for s in range(steps):
				var t: float = float(s) / float(steps)
				var p: Vector3 = a.lerp(b, t)
				var grounded: bool = false
				if space != null:
					var q := PhysicsRayQueryParameters3D.create(
						Vector3(p.x, 45.0, p.z),
						Vector3(p.x, -25.0, p.z),
						1
					)
					var hit: Dictionary = space.intersect_ray(q)
					if not hit.is_empty():
						var hp: Vector3 = hit["position"] as Vector3
						var hn: Vector3 = hit["normal"] as Vector3
						if hn.y >= 0.7 and hp.y >= -1.0 and hp.y <= 8.0:
							p.y = hp.y
							grounded = true
				sampled.append({
					"x": snappedf(p.x, 0.01),
					"y": snappedf(p.y, 0.01),
					"z": snappedf(p.z, 0.01),
					"grounded": grounded,
				})
				if loop_name == "coast_perimeter":
					coast_pts.append(p)
				total_pts += 1
				if grounded:
					grounded_pts += 1
		out_loops[loop_name] = sampled
		loop_stats[loop_name] = {
			"length_m": snappedf(total_len, 0.1),
			"longest_straight_m": snappedf(longest_straight, 0.1),
			"waypoints": sampled.size(),
		}

	_routes = {
		"version": 2,
		"source": "iron_bay_road_raycast",
		"total_waypoints": total_pts,
		"grounded_waypoints": grounded_pts,
		"stats": loop_stats,
		"loops": out_loops,
	}

	if is_instance_valid(_pv2_module) and _pv2_module.has_method("set_route_waypoints"):
		_pv2_module.call("set_route_waypoints", coast_pts)

	var f: FileAccess = FileAccess.open(ROUTES_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(_routes, "\t"))
		f.close()
		_routes_saved = true
		print("PoliceV2 Routes: %d waypoints (%d grounded) -> %s | stats=%s" % [
			total_pts, grounded_pts, ProjectSettings.globalize_path(ROUTES_PATH), str(loop_stats)])
	return _routes


func _process(delta: float) -> void:
	if _phase == "level" and _level_t >= 5.0 and delta > 0.0:
		_frame_deltas.append(delta)
		_fps_sum += Engine.get_frames_per_second()
		_fps_n += 1
		_draw_sum += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		_draw_n += 1


func _physics_process(delta: float) -> void:
	if _phase == "idle" or _phase == "done":
		_tick_free_telemetry(delta)
		return
	match _phase:
		"warmup":
			_warmup_t += delta
			if _warmup_t >= WARMUP_SEC:
				_refresh_refs()
				if is_instance_valid(_pv2_module) and bool(_pv2_module.call("is_police_v2_active")):
					_start_copdrive()
				else:
					_start_copcheck_levels()
		"copdrive":
			_tick_copdrive(delta)
		"gap":
			_gap_t -= delta
			if _gap_t <= 0.0:
				_begin_next_level()
		"level":
			_tick_level(delta)
		"t4":
			_tick_t4(delta)


# ======================================================================
# COPDRIVE (0 -> 27 m/s accel + 27 -> 0 m/s brake on Lane_Coast_N straight)
# ======================================================================

func _start_copdrive() -> void:
	_phase = "copdrive"
	_cd_stage = "accel"
	_cd_t = 0.0
	_cd_accel_s = -1.0
	_cd_top_speed = 0.0
	_cd_brake_m = -1.0
	_cd_passed = false

	_clear_wanted()
	_pv2_module.call("set_paused_for_copdrive", true)
	var pool: Array = _pv2_module.call("get_pool") as Array
	if pool.is_empty():
		print("COPDRIVE accel_0_27_s=-1.00 brake_27_0_m=-1.00 top_speed=0.00 FAIL")
		_finish_copdrive()
		return

	_cd_cop = pool[0] as VehicleBody3D
	# Coast road west lane (x=-41.5 is clear of Lane_Coast_N traffic at x=-34.5)
	var ground_y: float = _ray_ground_y(-41.5, 135.0)
	_cd_cop.call("deploy_at", Vector3(-41.5, ground_y, 135.0), Vector3(0.0, 0.0, -1.0))
	print("PoliceV2 Check: COPDRIVE started on Coast Road clear lane (x=-41.5, z=135 -> -105)")


func _tick_copdrive(delta: float) -> void:
	if not is_instance_valid(_cd_cop):
		_finish_copdrive()
		return
	_cd_t += delta
	var fwd_speed: float = float(_cd_cop.call("get_forward_speed"))
	if fwd_speed > _cd_top_speed:
		_cd_top_speed = fwd_speed

	if _cd_stage == "accel":
		_cd_cop.steering = 0.0
		_cd_cop.brake = 0.0
		_cd_cop.engine_force = DriverScript.MAX_ENGINE_FORCE
		if fwd_speed >= 27.0:
			_cd_accel_s = _cd_t
			_cd_stage = "brake"
			_cd_t = 0.0
			_cd_brake_start = _cd_cop.global_position
		elif _cd_t >= 14.0 or _cd_cop.global_position.z < -85.0:
			_cd_accel_s = _cd_t if fwd_speed >= 27.0 else -1.0
			_cd_stage = "brake"
			_cd_t = 0.0
			_cd_brake_start = _cd_cop.global_position
	elif _cd_stage == "brake":
		_cd_cop.steering = 0.0
		_cd_cop.engine_force = 0.0
		_cd_cop.brake = DriverScript.MAX_BRAKE_FORCE
		if fwd_speed <= 0.35 or _cd_t >= 10.0:
			_cd_brake_m = _cd_cop.global_position.distance_to(_cd_brake_start)
			_cd_passed = (
				_cd_accel_s >= 5.0 and _cd_accel_s <= 8.0
				and _cd_brake_m >= 35.0 and _cd_brake_m <= 55.0
			)
			print("COPDRIVE accel_0_27_s=%.2f brake_27_0_m=%.2f top_speed=%.2f %s" % [
				_cd_accel_s, _cd_brake_m, _cd_top_speed, "PASS" if _cd_passed else "FAIL"])
			_finish_copdrive()


func _finish_copdrive() -> void:
	if is_instance_valid(_cd_cop):
		_cd_cop.call("stow")
	_cd_cop = null
	if is_instance_valid(_pv2_module):
		_pv2_module.call("set_paused_for_copdrive", false)
	if _copdrive_only:
		_phase = "done"
		print("PoliceV2 Check: COPDRIVE-ONLY COMPLETE")
		get_tree().quit(0)
		return
	_start_copcheck_levels()


# ======================================================================
# T1 COPCHECK Levels (0, 1, 3, 5)
# ======================================================================

func _start_copcheck_levels() -> void:
	_level_idx = -1
	_phase = "gap"
	_gap_t = 0.8
	_spawn_rabbit()
	print("PoliceV2 Check: COPCHECK started (rabbit RigidBody3D layer 3, %d waypoints)" % _rabbit_waypoints.size())


func _spawn_rabbit() -> void:
	_rabbit_waypoints.clear()
	var loops: Dictionary = _routes.get("loops", {}) as Dictionary
	var loop_arr: Array = loops.get("coast_perimeter", []) as Array
	for item in loop_arr:
		if item is Dictionary:
			var d: Dictionary = item as Dictionary
			_rabbit_waypoints.append(Vector3(float(d.get("x", 0.0)), float(d.get("y", 0.1)) + 0.65, float(d.get("z", 0.0))))
	if _rabbit_waypoints.is_empty():
		_rabbit_waypoints = [
			Vector3(-34.5, 0.75, 145.0),
			Vector3(-34.5, 0.75, -105.0),
			Vector3(113.5, 0.75, -105.0),
			Vector3(113.5, 0.75, 145.0),
		]

	_rabbit = RigidBody3D.new()
	_rabbit.name = "PV2_CopcheckRabbit"
	_rabbit.mass = 1350.0
	_rabbit.gravity_scale = 0.0
	_rabbit.can_sleep = false
	_rabbit.axis_lock_angular_x = true
	_rabbit.axis_lock_angular_y = true
	_rabbit.axis_lock_angular_z = true
	_rabbit.collision_layer = 0
	_rabbit.collision_mask = 0
	_rabbit.set_collision_layer_value(3, true)  # layer 3 (bit 4) per Section 3

	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.9, 1.2, 4.4)
	col.shape = box
	_rabbit.add_child(col)

	if is_instance_valid(_world_root):
		_world_root.add_child(_rabbit)
	else:
		add_child(_rabbit)

	_reset_rabbit_to_start()

	if is_instance_valid(_pv2_module) and _pv2_module.has_method("set_target_override"):
		_pv2_module.call("set_target_override", _rabbit)

	if is_instance_valid(_player):
		_saved_player_pos = _player.global_position
		if "in_vehicle" in _player:
			_saved_player_in_veh = bool(_player.get("in_vehicle"))
			_player.set("in_vehicle", true)
		if "current_vehicle" in _player:
			_saved_player_veh = _player.get("current_vehicle")
			_player.set("current_vehicle", _rabbit)
		_player.global_position = _rabbit.global_position + Vector3(0.0, 0.5, 0.0)


func _reset_rabbit_to_start() -> void:
	var start_i: int = 5 if _rabbit_waypoints.size() > 6 else 0
	_rabbit_wp_idx = (start_i + 1) % _rabbit_waypoints.size()
	if not is_instance_valid(_rabbit) or _rabbit_waypoints.is_empty():
		return
	var start_pos: Vector3 = _rabbit_waypoints[start_i]
	var next_pt: Vector3 = _rabbit_waypoints[_rabbit_wp_idx]
	var d: Vector3 = next_pt - start_pos
	d.y = 0.0
	_rabbit_dir = d.normalized() if d.length_squared() > 0.001 else Vector3(0.0, 0.0, -1.0)
	var xf := Transform3D(Basis.looking_at(_rabbit_dir, Vector3.UP), start_pos)
	_rabbit.global_transform = xf
	PhysicsServer3D.body_set_state(_rabbit.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, xf)
	PhysicsServer3D.body_set_state(_rabbit.get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)
	_rabbit.linear_velocity = Vector3.ZERO
	_rabbit.angular_velocity = Vector3.ZERO
	if is_instance_valid(_player):
		_player.global_position = start_pos + Vector3(0.0, 0.5, 0.0)


func _begin_next_level() -> void:
	_level_idx += 1
	if _level_idx >= COPCHECK_LEVELS.size():
		_start_t4_check()
		return

	_level_t = 0.0
	_wanted_refresh_t = 0.0
	_phase = "level"

	_max_cops = 0
	_speed_sum = 0.0
	_speed_n = 0
	_max_speed = 0.0
	_gap18_sum = 0.0
	_gap18_n = 0
	_gap28_sum = 0.0
	_gap28_n = 0
	_gap_min = 99999.0
	_box_s = -1.0
	_stuck_events = 0
	_unstuck_ok = 0
	_teleports_seen = 0
	_teleports_hidden = 0
	_flips = 0
	_airborne_s = 0.0
	_yaw_rate_sum = 0.0
	_yaw_rate_sq_sum = 0.0
	_yaw_rate_n = 0
	_frame_deltas.clear()
	_fps_sum = 0.0
	_fps_n = 0
	_phys_ms_sum = 0.0
	_phys_ms_n = 0
	_draw_sum = 0.0
	_draw_n = 0
	_cop_state.clear()

	# Reset wall-hit counters on all v2 cops
	if is_instance_valid(_pv2_module):
		for c in (_pv2_module.call("get_pool") as Array):
			if is_instance_valid(c) and c.has_method("reset_wall_hit_count"):
				c.call("reset_wall_hit_count")

	_reset_rabbit_to_start()

	var lvl: int = COPCHECK_LEVELS[_level_idx]
	if lvl == 0:
		_clear_wanted()
		print("PoliceV2 Check: starting level=0 baseline (%.0f s, no cops)" % LEVEL0_DURATION_SEC)
	else:
		_set_wanted_level(lvl)
		print("PoliceV2 Check: starting level=%d (%.0f s)" % [lvl, LEVEL_DURATION_SEC])


func _tick_level(delta: float) -> void:
	var lvl: int = COPCHECK_LEVELS[_level_idx]
	var dur: float = LEVEL0_DURATION_SEC if lvl == 0 else LEVEL_DURATION_SEC
	_level_t += delta

	if lvl > 0:
		_wanted_refresh_t += delta
		if _wanted_refresh_t >= WANTED_REFRESH_SEC:
			_wanted_refresh_t = 0.0
			_set_wanted_level(lvl)

	# Speed profile: 0..30s -> 18 m/s, 30..55s -> 28 m/s, 55..80s -> 0 m/s
	var target_speed: float = 0.0
	if lvl == 0:
		target_speed = 18.0
	elif _level_t < 30.0:
		target_speed = 18.0
	elif _level_t < 55.0:
		target_speed = 28.0
	else:
		target_speed = 0.0

	_advance_rabbit(target_speed, delta)
	if lvl > 0:
		_sample_cops(delta)
	_phys_ms_sum += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
	_phys_ms_n += 1

	if _level_t >= dur:
		_finish_current_level()


func _advance_rabbit(speed: float, delta: float) -> void:
	if not is_instance_valid(_rabbit) or _rabbit_waypoints.is_empty():
		return
	var pos: Vector3 = _rabbit.global_position
	var goal: Vector3 = _rabbit_waypoints[_rabbit_wp_idx]
	var to_goal: Vector3 = goal - pos
	var flat_dist: float = Vector2(to_goal.x, to_goal.z).length()
	if flat_dist < 3.0:
		_rabbit_wp_idx = (_rabbit_wp_idx + 1) % _rabbit_waypoints.size()
		goal = _rabbit_waypoints[_rabbit_wp_idx]
		to_goal = goal - pos
		flat_dist = Vector2(to_goal.x, to_goal.z).length()

	# Estimate path curvature ahead for straight-segment yaw_wobble gating
	var next_wp: Vector3 = _rabbit_waypoints[(_rabbit_wp_idx + 1) % _rabbit_waypoints.size()]
	var seg1: Vector3 = Vector3(goal.x - pos.x, 0.0, goal.z - pos.z)
	var seg2: Vector3 = Vector3(next_wp.x - goal.x, 0.0, next_wp.z - goal.z)
	if seg1.length() > 0.5 and seg2.length() > 0.5:
		var ang: float = absf(seg1.normalized().signed_angle_to(seg2.normalized(), Vector3.UP))
		_rabbit_curvature = ang / maxf(seg1.length(), 1.0)
	else:
		_rabbit_curvature = 0.0

	if speed <= 0.01 or flat_dist < 0.05:
		_rabbit.linear_velocity = Vector3.ZERO
	else:
		var dir: Vector3 = Vector3(to_goal.x, 0.0, to_goal.z).normalized()
		_rabbit_dir = dir
		var ground_y: float = _ray_ground_y(pos.x, pos.z) + 0.65
		var vy: float = clampf((ground_y - pos.y) * 6.0, -4.0, 4.0)
		_rabbit.linear_velocity = Vector3(dir.x * speed, vy, dir.z * speed)
		var xf := Transform3D(Basis.looking_at(dir, Vector3.UP), pos)
		_rabbit.global_transform = xf

	# Keep camera rig behind rabbit so frustum checks reflect real driving
	var cam_rig: Node = get_tree().get_first_node_in_group(&"camera_rig")
	if is_instance_valid(cam_rig) and "yaw" in cam_rig:
		var yaw_node: Variant = cam_rig.get("yaw")
		if yaw_node is Node3D and is_instance_valid(yaw_node):
			var want_yaw: float = atan2(-_rabbit_dir.x, -_rabbit_dir.z)
			(yaw_node as Node3D).rotation.y = lerp_angle((yaw_node as Node3D).rotation.y, want_yaw, clampf(delta * 3.0, 0.0, 1.0))


func _sample_cops(delta: float) -> void:
	if not is_instance_valid(_rabbit) or delta <= 0.0:
		return
	var cops: Array[Node3D] = _get_active_cops()
	_max_cops = maxi(_max_cops, cops.size())
	var cam: Camera3D = get_viewport().get_camera_3d() if get_viewport() != null else null
	var rpos: Vector3 = _rabbit.global_position
	var seen_ids: Dictionary = {}

	var ahead_close: bool = false
	var behind_close: bool = false

	for cop in cops:
		var id: int = cop.get_instance_id()
		seen_ids[id] = true
		var pos: Vector3 = cop.global_position
		var vel: Vector3 = _get_body_velocity(cop)
		var hspeed: float = Vector2(vel.x, vel.z).length()
		var gap: float = pos.distance_to(rpos)

		_speed_sum += hspeed
		_speed_n += 1
		if hspeed > _max_speed:
			_max_speed = hspeed
		if gap < _gap_min:
			_gap_min = gap
		if _level_t >= 10.0 and _level_t < 30.0:
			_gap18_sum += gap
			_gap18_n += 1
		elif _level_t >= 40.0 and _level_t < 55.0:
			_gap28_sum += gap
			_gap28_n += 1

		# Box check after rabbit stops (t >= 55 s)
		if _level_t >= 55.0 and _box_s < 0.0 and gap <= 8.0:
			var rel: Vector3 = pos - rpos
			var proj: float = rel.dot(_rabbit_dir)
			if proj >= 0.0:
				ahead_close = true
			else:
				behind_close = true

		var fwd: Vector3 = cop.global_transform.basis.z if cop is VehicleBody3D else -cop.global_transform.basis.z
		fwd.y = 0.0
		var cur_yaw: float = atan2(fwd.x, fwd.z) if fwd.length_squared() > 0.0001 else 0.0

		var st: Dictionary = _cop_state.get(id, {}) as Dictionary
		if st.is_empty():
			st = {
				"prev_pos": pos,
				"prev_yaw": cur_yaw,
				"stuck_t": 0.0,
				"in_stuck": false,
				"recover_t": 0.0,
				"flip_t": 0.0,
				"flip_counted": false,
			}
			# Initial spawn: check if spawned visibly within 250 m or within 80 m of camera
			if cam != null:
				if _is_teleport_seen(cam, pos):
					_teleports_seen += 1
				elif _level_t > 2.0:
					_teleports_hidden += 1
			_cop_state[id] = st
			continue

		var prev_pos: Vector3 = st["prev_pos"] as Vector3
		var teleported: bool = pos.distance_to(prev_pos) > 12.0
		if teleported:
			var seen: bool = false
			if cam != null:
				seen = _is_teleport_seen(cam, prev_pos) or _is_teleport_seen(cam, pos)
			if seen:
				_teleports_seen += 1
			else:
				_teleports_hidden += 1
			st["in_stuck"] = false
			st["stuck_t"] = 0.0
			st["recover_t"] = 0.0
		else:
			# Stuck: < 1 m/s for 2 s while gap > 10 m
			if hspeed < 1.0 and gap > 10.0:
				st["stuck_t"] = float(st["stuck_t"]) + delta
				if float(st["stuck_t"]) >= 2.0 and not bool(st["in_stuck"]):
					st["in_stuck"] = true
					st["recover_t"] = 0.0
					_stuck_events += 1
			else:
				st["stuck_t"] = 0.0
				if bool(st["in_stuck"]):
					st["recover_t"] = float(st["recover_t"]) + delta
					if hspeed > 2.5:
						_unstuck_ok += 1
						st["in_stuck"] = false
					elif float(st["recover_t"]) > 6.0:
						st["in_stuck"] = false

			# Flip: up dot < 0.3 for >= 1 s
			if cop.global_transform.basis.y.dot(Vector3.UP) < 0.3:
				st["flip_t"] = float(st["flip_t"]) + delta
				if float(st["flip_t"]) >= 1.0 and not bool(st["flip_counted"]):
					_flips += 1
					st["flip_counted"] = true
			else:
				st["flip_t"] = 0.0
				st["flip_counted"] = false

			# Airborne: < 3 wheels in contact
			if _is_cop_airborne(cop):
				_airborne_s += delta

	# Yaw wobble on straights (cop's own path ahead curvature < 0.01 / m)
			if _route_curvature_at(pos) < 0.01 and hspeed > 6.0 and gap > 12.0 and _level_t < 55.0:
				var dyaw: float = wrapf(cur_yaw - float(st["prev_yaw"]), -PI, PI) / delta
				_yaw_rate_sum += dyaw
				_yaw_rate_sq_sum += dyaw * dyaw
				_yaw_rate_n += 1

		st["prev_pos"] = pos
		st["prev_yaw"] = cur_yaw

	if _level_t >= 55.0 and _box_s < 0.0 and ahead_close and behind_close:
		_box_s = _level_t - 55.0

	for existing_id in _cop_state.keys():
		if not seen_ids.has(existing_id):
			_cop_state.erase(existing_id)


func _finish_current_level() -> void:
	var lvl: int = COPCHECK_LEVELS[_level_idx]
	var dur: float = LEVEL0_DURATION_SEC if lvl == 0 else LEVEL_DURATION_SEC
	var dur_min: float = dur / 60.0
	_phase = "gap"
	_gap_t = LEVEL_GAP_SEC

	var avg_speed: float = (_speed_sum / float(_speed_n)) if _speed_n > 0 else 0.0
	var gap18: float = (_gap18_sum / float(_gap18_n)) if _gap18_n > 0 else 0.0
	var gap28: float = (_gap28_sum / float(_gap28_n)) if _gap28_n > 0 else 0.0
	var gap_min_val: float = _gap_min if _gap_min < 99990.0 else 0.0
	var unstuck_pct: float = 100.0 if _stuck_events == 0 else (100.0 * float(_unstuck_ok) / float(_stuck_events))

	var yaw_wobble: float = 0.0
	if _yaw_rate_n > 2:
		var m: float = _yaw_rate_sum / float(_yaw_rate_n)
		yaw_wobble = sqrt(maxf(0.0, (_yaw_rate_sq_sum / float(_yaw_rate_n)) - m * m))

	var fps: float = (_fps_sum / float(_fps_n)) if _fps_n > 0 else 0.0
	var low1: float = 0.0
	var fn: int = _frame_deltas.size()
	if fn >= 5:
		var sorted: PackedFloat32Array = _frame_deltas.duplicate()
		sorted.sort()
		var p99_dt: float = sorted[mini(fn - 1, int(float(fn) * 0.99))]
		low1 = 1.0 / maxf(p99_dt, 0.0001)
	var phys_ms: float = (_phys_ms_sum / float(_phys_ms_n)) if _phys_ms_n > 0 else 0.0
	var draw_avg: float = (_draw_sum / float(_draw_n)) if _draw_n > 0 else 0.0

	var airborne_per_min: float = (_airborne_s / maxf(dur_min, 0.01)) / float(maxi(1, _max_cops))
	var total_wall_hits: int = 0
	if is_instance_valid(_pv2_module) and bool(_pv2_module.call("is_police_v2_active")):
		for c in (_pv2_module.call("get_pool") as Array):
			if is_instance_valid(c):
				total_wall_hits += int(c.get("wall_hit_count"))
	var wall_hits_per_min: float = (float(total_wall_hits) / maxf(dur_min, 0.01)) / float(maxi(1, _max_cops))

	var verdict: String = "PASS"
	if lvl == 0:
		_level0_fps = fps
		_level0_low1 = low1
		_level0_draw = draw_avg
		verdict = "PASS"
	else:
		var fps_ok: bool = (fps >= 45.0 and low1 >= 38.0)
		if not fps_ok and _level0_fps < 47.0 and _level0_fps > 1.0 and fps > 1.0 and low1 > 1.0 and _level0_low1 > 1.0:
			var avg_delta_ms: float = (1000.0 / fps) - (1000.0 / _level0_fps)
			var low1_delta_ms: float = (1000.0 / low1) - (1000.0 / _level0_low1)
			fps_ok = (avg_delta_ms <= 2.0 and low1_delta_ms <= 3.0)
		var passed: bool = (
			_max_cops >= 1
			and _teleports_seen == 0
			and _flips == 0
			and airborne_per_min < 1.0
			and yaw_wobble < 0.15
			and unstuck_pct >= 80.0
			and gap18 < 45.0
			and fps_ok
			and phys_ms < 3.0
		)
		verdict = "PASS" if passed else "FAIL"

	print("COPCHECK level=%d cops=%d avg_speed=%.2f max_speed=%.2f gap18=%.2f gap28=%.2f gap_min=%.2f box_s=%.1f stuck_events=%d unstuck_ok=%.0f%% teleports_seen=%d teleports_hidden=%d flips=%d airborne_s_per_min=%.2f yaw_wobble=%.3f wall_hits_per_min=%.2f fps=%.1f low1=%.1f phys_ms=%.2f draw=%.0f %s" % [
		lvl, _max_cops, avg_speed, _max_speed, gap18, gap28, gap_min_val, _box_s,
		_stuck_events, unstuck_pct, _teleports_seen, _teleports_hidden,
		_flips, airborne_per_min, yaw_wobble, wall_hits_per_min, fps, low1, phys_ms, draw_avg, verdict
	])

	_clear_wanted()


# ======================================================================
# T4 Automated Toggle Check (OFF -> verify v1.7 only -> ON -> verify v2 only)
# ======================================================================

func _start_t4_check() -> void:
	_phase = "t4"
	_t4_step = 0
	_t4_t = 0.0
	_t4_ok = true
	_set_wanted_level(2)


func _tick_t4(delta: float) -> void:
	_t4_t += delta
	if _t4_step == 0 and _t4_t >= 1.0:
		# Currently ON: toggle OFF
		_pv2_module.call("toggle_police_v2")
		_t4_step = 1
		_t4_t = 0.0
	elif _t4_step == 1 and _t4_t >= 1.2:
		var v2_vis: int = _count_visible_v2()
		var v17_vis: int = _count_visible_v17()
		var v17_active: bool = is_instance_valid(_pursuit_director) and _pursuit_director.process_mode != Node.PROCESS_MODE_DISABLED
		print("T4_TOGGLE step=OFF v2_visible=%d v17_visible=%d v17_active=%s" % [v2_vis, v17_vis, str(v17_active)])
		if v2_vis != 0 or not v17_active:
			_t4_ok = false
		# Toggle back ON
		_pv2_module.call("toggle_police_v2")
		_t4_step = 2
		_t4_t = 0.0
	elif _t4_step == 2 and _t4_t >= 1.2:
		var v2_vis2: int = _count_visible_v2()
		var v17_vis2: int = _count_visible_v17()
		var v17_disabled: bool = (not is_instance_valid(_pursuit_director)) or _pursuit_director.process_mode == Node.PROCESS_MODE_DISABLED
		print("T4_TOGGLE step=ON v2_visible=%d v17_visible=%d v17_disabled=%s" % [v2_vis2, v17_vis2, str(v17_disabled)])
		if v17_vis2 != 0 or not v17_disabled:
			_t4_ok = false
		print("T4_TOGGLE %s" % ("PASS" if _t4_ok else "FAIL"))
		_finish_all()


func _finish_all() -> void:
	_phase = "done"
	_clear_wanted()
	_cleanup_rabbit()
	if is_instance_valid(_pv2_module) and _pv2_module.has_method("set_target_override"):
		_pv2_module.call("set_target_override", null)
	print("PoliceV2 Check: COPCHECK COMPLETE")
	get_tree().quit(0)


# ======================================================================
# T2 Free-chase telemetry CSV (10 Hz, includes "player" row)
# ======================================================================

func _tick_free_telemetry(delta: float) -> void:
	_telemetry_t += delta
	if _telemetry_t < TELEMETRY_INTERVAL_SEC:
		return
	_telemetry_t = 0.0
	var cops: Array[Node3D] = _get_active_cops()
	var player_target: Node3D = _get_live_target_node()
	if cops.is_empty():
		return
	if _telemetry_file == null:
		_telemetry_file = FileAccess.open(TELEMETRY_PATH, FileAccess.WRITE)
		if _telemetry_file != null:
			_telemetry_file.store_line("time,cop_id,state,speed,gap,wheels_in_contact,slip")
			_telemetry_elapsed = 0.0
	if _telemetry_file == null:
		return

	_telemetry_elapsed += TELEMETRY_INTERVAL_SEC
	var target_pos: Vector3 = player_target.global_position if is_instance_valid(player_target) else Vector3.ZERO
	if is_instance_valid(player_target):
		var pvel: Vector3 = _get_body_velocity(player_target)
		var pspd: float = Vector2(pvel.x, pvel.z).length()
		var pw: int = _count_wheels_in_contact(player_target)
		var pslip: float = _measure_slip(player_target, pvel)
		_telemetry_file.store_line("%.2f,player,drive,%.2f,0.00,%d,%.3f" % [
			_telemetry_elapsed, pspd, pw, pslip])

	for cop in cops:
		var vel: Vector3 = _get_body_velocity(cop)
		var spd: float = Vector2(vel.x, vel.z).length()
		var gap: float = cop.global_position.distance_to(target_pos)
		var wheels_in: int = _count_wheels_in_contact(cop)
		var slip: float = _measure_slip(cop, vel)
		var state_str: String = str(cop.get_meta("pv2_state", "chase"))
		_telemetry_file.store_line("%.2f,%s,%s,%.2f,%.2f,%d,%.3f" % [
			_telemetry_elapsed, cop.name, state_str, spd, gap, wheels_in, slip])
	_telemetry_file.flush()


func _close_telemetry() -> void:
	if _telemetry_file != null:
		_telemetry_file.close()
		_telemetry_file = null


# ======================================================================
# Helpers
# ======================================================================

func _is_teleport_seen(cam: Camera3D, p: Vector3) -> bool:
	var d: float = cam.global_position.distance_to(p)
	if d <= 80.0:
		return true
	return d <= 250.0 and cam.is_position_in_frustum(p)


func _route_curvature_at(pos: Vector3) -> float:
	if _rabbit_waypoints.size() < 4:
		return 0.0
	var n: int = _rabbit_waypoints.size()
	var best_i: int = 0
	var best_d2: float = INF
	for i in range(n):
		var dx: float = pos.x - _rabbit_waypoints[i].x
		var dz: float = pos.z - _rabbit_waypoints[i].z
		var d2: float = dx * dx + dz * dz
		if d2 < best_d2:
			best_d2 = d2
			best_i = i
	var p0: Vector3 = _rabbit_waypoints[(best_i - 1 + n) % n]
	var p1: Vector3 = _rabbit_waypoints[best_i]
	var p2: Vector3 = _rabbit_waypoints[(best_i + 1) % n]
	var p3: Vector3 = _rabbit_waypoints[(best_i + 2) % n]
	var v1: Vector3 = Vector3(p1.x - p0.x, 0.0, p1.z - p0.z)
	var v2: Vector3 = Vector3(p2.x - p1.x, 0.0, p2.z - p1.z)
	var v3: Vector3 = Vector3(p3.x - p2.x, 0.0, p3.z - p2.z)
	var c1: float = absf(v1.normalized().signed_angle_to(v2.normalized(), Vector3.UP)) / maxf(v1.length(), 1.0) if (v1.length() > 1.0 and v2.length() > 1.0) else 0.0
	var c2: float = absf(v2.normalized().signed_angle_to(v3.normalized(), Vector3.UP)) / maxf(v2.length(), 1.0) if (v2.length() > 1.0 and v3.length() > 1.0) else 0.0
	return maxf(c1, c2)


func _ray_ground_y(x: float, z: float) -> float:
	if _world_root is Node3D and (_world_root as Node3D).is_inside_tree():
		var w3d: World3D = (_world_root as Node3D).get_world_3d()
		if w3d != null and w3d.direct_space_state != null:
			var q := PhysicsRayQueryParameters3D.create(Vector3(x, 45.0, z), Vector3(x, -25.0, z), 1)
			var hit: Dictionary = w3d.direct_space_state.intersect_ray(q)
			if not hit.is_empty():
				var hp: Vector3 = hit["position"] as Vector3
				var hn: Vector3 = hit["normal"] as Vector3
				if hn.y >= 0.7 and hp.y >= -1.0 and hp.y <= 8.0:
					return hp.y
	return 0.1


func _refresh_refs() -> void:
	if not is_inside_tree():
		return
	var tree: SceneTree = get_tree()
	_wanted_controller = tree.get_first_node_in_group("wanted_controller")
	if _wanted_controller == null and tree.current_scene != null:
		_wanted_controller = tree.current_scene.find_child("WantedController", true, false)
	var p: Node = tree.get_first_node_in_group("player")
	if p == null and tree.current_scene != null:
		p = tree.current_scene.find_child("Player", true, false)
	_player = p as Node3D


func _get_active_cops() -> Array[Node3D]:
	var out: Array[Node3D] = []
	if is_instance_valid(_pv2_module) and bool(_pv2_module.call("is_police_v2_active")):
		for c in (_pv2_module.call("get_pool") as Array):
			if c is Node3D and is_instance_valid(c):
				var n3: Node3D = c as Node3D
				if n3.visible and not bool(n3.get("is_stowed")):
					out.append(n3)
		return out
	if is_instance_valid(_pursuit_director):
		var arr: Variant = _pursuit_director.get("_interceptors")
		if arr is Array:
			for item in (arr as Array):
				if item is Node3D and is_instance_valid(item):
					var c3: Node3D = item as Node3D
					if c3.visible and c3.global_position.y > -20.0:
						out.append(c3)
	return out


func _count_visible_v2() -> int:
	var n: int = 0
	if is_instance_valid(_pv2_module):
		for c in (_pv2_module.call("get_pool") as Array):
			if c is Node3D and is_instance_valid(c) and (c as Node3D).visible:
				n += 1
	return n


func _count_visible_v17() -> int:
	var n: int = 0
	if is_instance_valid(_pursuit_director):
		var arr: Variant = _pursuit_director.get("_interceptors")
		if arr is Array:
			for item in (arr as Array):
				if item is Node3D and is_instance_valid(item) and (item as Node3D).visible:
					n += 1
	return n


func _is_cop_airborne(cop: Node3D) -> bool:
	if cop is VehicleBody3D:
		var wc: int = 0
		var cc: int = 0
		for ch in cop.get_children():
			if ch is VehicleWheel3D:
				wc += 1
				if (ch as VehicleWheel3D).is_in_contact():
					cc += 1
		if wc >= 4:
			return cc < 3
	return false


func _get_body_velocity(n: Node3D) -> Vector3:
	if n is RigidBody3D:
		return (n as RigidBody3D).linear_velocity
	if n is CharacterBody3D:
		return (n as CharacterBody3D).velocity
	return Vector3.ZERO


func _count_wheels_in_contact(node: Node3D) -> int:
	var c: int = 0
	for ch in node.get_children():
		if ch is VehicleWheel3D and (ch as VehicleWheel3D).is_in_contact():
			c += 1
	return c


func _measure_slip(node: Node3D, vel: Vector3) -> float:
	if node is VehicleBody3D:
		var min_s: float = 1.0
		var found: bool = false
		for ch in node.get_children():
			if ch is VehicleWheel3D:
				found = true
				min_s = minf(min_s, (ch as VehicleWheel3D).get_skidinfo())
		if found:
			return clampf(1.0 - min_s, 0.0, 1.0)
	var spd: float = Vector2(vel.x, vel.z).length()
	if spd < 0.5:
		return 0.0
	var right: Vector3 = node.global_transform.basis.x
	right.y = 0.0
	if right.length_squared() < 0.0001:
		return 0.0
	return absf(vel.dot(right.normalized())) / spd


func _get_live_target_node() -> Node3D:
	if is_instance_valid(_player):
		if "in_vehicle" in _player and bool(_player.get("in_vehicle")) and "current_vehicle" in _player:
			var v: Variant = _player.get("current_vehicle")
			if is_instance_valid(v) and v is Node3D:
				return v as Node3D
		return _player
	return null


func _set_wanted_level(level: int) -> void:
	if not is_instance_valid(_wanted_controller):
		_refresh_refs()
	if not is_instance_valid(_wanted_controller):
		return
	if _wanted_controller.has_method("set_wanted_level"):
		_wanted_controller.call("set_wanted_level", level)
	elif "wanted_level" in _wanted_controller:
		_wanted_controller.set("wanted_level", level)


func _clear_wanted() -> void:
	if not is_instance_valid(_wanted_controller):
		return
	if _wanted_controller.has_method("clear_wanted"):
		_wanted_controller.call("clear_wanted")
	elif _wanted_controller.has_method("set_wanted_level"):
		_wanted_controller.call("set_wanted_level", 0)


func _cleanup_rabbit() -> void:
	if is_instance_valid(_player) and is_instance_valid(_rabbit):
		if "current_vehicle" in _player and _player.get("current_vehicle") == _rabbit:
			_player.set("current_vehicle", _saved_player_veh)
		if "in_vehicle" in _player:
			_player.set("in_vehicle", _saved_player_in_veh)
		_player.global_position = _saved_player_pos
	if is_instance_valid(_rabbit):
		_rabbit.queue_free()
		_rabbit = null
