# res://modules/police_v2/pv2_driver.gd
## Iron Bay Police Cars v2 — Phase Q1 pure car-input AI driver (Tuning Round 2).
## Rule 7: sets ONLY engine_force, brake and steering on VehicleBody3D.
## Never writes position, rotation, linear_velocity or angular_velocity.
extends RefCounted

# Q1 Round 3 (AWD): Godot applies engine_force per traction wheel, so 4-wheel AWD uses half the RWD per-wheel force.
const MAX_ENGINE_FORCE: float = 2150.0
const REVERSE_ENGINE_FORCE: float = -1600.0
const MAX_BRAKE_FORCE: float = 102.0
const MAX_STEER_RAD: float = 0.55
const STEER_SLEW_RAD_PER_SEC: float = 2.5
const AVOID_MASK_CAR: int = 53    # layers 1 (1) + 3 (4) + 5 (16) + 6 (32)
const AVOID_MASK_FOOT: int = 55   # + layer 2 (2) when player is on foot
const PEDESTRIAN_LAYER_BIT: int = 16

const STUCK_SPEED_MPS: float = 1.0
const STUCK_TRIGGER_SEC: float = 1.5
const REVERSE_MANOEUVRE_SEC: float = 2.0
const MAX_LAT_ACCEL: float = 8.5

var _stuck_t: float = 0.0
var _reverse_t: float = 0.0
var _reverse_steer_sign: float = 1.0
var _failed_unstucks: int = 0
var _smooth_avoid_steer: float = 0.0


func reset() -> void:
	_stuck_t = 0.0
	_reverse_t = 0.0
	_reverse_steer_sign = 1.0
	_failed_unstucks = 0
	_smooth_avoid_steer = 0.0


func needs_reposition(cop: VehicleBody3D, gap_m: float, ref_y: float) -> bool:
	if cop.global_position.y < ref_y - 18.0:
		return true
	if cop.global_transform.basis.y.dot(Vector3.UP) < 0.25:
		return true
	if _failed_unstucks >= 2:
		return true
	if gap_m > 195.0:
		return true
	return false


func drive_step(
	cop: VehicleBody3D,
	target_pos: Vector3,
	target_vel: Vector3,
	top_speed_mps: float,
	player_on_foot: bool,
	target_rid: RID,
	route_pts: Array[Vector3],
	delta: float
) -> void:
	if delta <= 0.0:
		return

	var pos: Vector3 = cop.global_position
	var fwd: Vector3 = cop.global_transform.basis.z
	fwd.y = 0.0
	if fwd.length_squared() < 0.0001:
		fwd = Vector3(0.0, 0.0, 1.0)
	fwd = fwd.normalized()

	var vel: Vector3 = cop.linear_velocity
	var horiz_speed: float = Vector2(vel.x, vel.z).length()
	var fwd_speed: float = vel.dot(fwd)
	var gap: float = pos.distance_to(target_pos)

	# 1. Active reverse-and-turn unstuck manoeuvre
	if _reverse_t > 0.0:
		_reverse_t -= delta
		cop.set_meta("pv2_state", "unstuck_rev")
		var rev_steer: float = clampf(_reverse_steer_sign * 0.52, -MAX_STEER_RAD, MAX_STEER_RAD)
		cop.steering = move_toward(cop.steering, rev_steer, STEER_SLEW_RAD_PER_SEC * delta)
		if fwd_speed > 0.5:
			cop.engine_force = 0.0
			cop.brake = MAX_BRAKE_FORCE
		else:
			cop.brake = 0.0
			cop.engine_force = REVERSE_ENGINE_FORCE
		if _reverse_t <= 0.0 and horiz_speed < 0.8:
			_failed_unstucks += 1
		return

	# 2. Stuck detector (triggers 2 s reverse-and-turn before any reposition)
	if horiz_speed < STUCK_SPEED_MPS and gap > 10.0:
		_stuck_t += delta
		if _stuck_t >= STUCK_TRIGGER_SEC:
			_stuck_t = 0.0
			_reverse_t = REVERSE_MANOEUVRE_SEC
			_reverse_steer_sign = _pick_reverse_steer_sign(cop, fwd, player_on_foot, target_rid)
			return
	else:
		_stuck_t = 0.0
		if horiz_speed > 3.5:
			_failed_unstucks = 0

	# 3. Continuous polyline Pure Pursuit lookahead (8 to 22 m scaled by speed) + corner preview
	var lookahead_m: float = clampf(8.0 + maxf(fwd_speed, 0.0) * 0.55, 8.0, 22.0)
	var path_info: Dictionary = _compute_path_lookahead(pos, target_pos, target_vel, gap, lookahead_m, route_pts)
	var aim_pos: Vector3 = path_info["aim"] as Vector3
	var preview_curv: float = float(path_info["curvature"])

	var to_aim: Vector3 = aim_pos - pos
	to_aim.y = 0.0
	if to_aim.length_squared() < 0.01:
		cop.engine_force = 0.0
		cop.brake = MAX_BRAKE_FORCE * 0.6
		cop.steering = move_toward(cop.steering, 0.0, STEER_SLEW_RAD_PER_SEC * delta)
		return

	var steer_dir: Vector3 = to_aim.normalized()
	var heading_err: float = fwd.signed_angle_to(steer_dir, Vector3.UP)
	var yaw_rate: float = cop.angular_velocity.y

	# 4. Three forward avoidance rays (centre, +20 deg, -20 deg, 6..25 m by speed)
	var avoid: Dictionary = _scan_avoidance(cop, fwd, maxf(fwd_speed, 0.0), player_on_foot, target_rid)
	_smooth_avoid_steer = lerpf(_smooth_avoid_steer, float(avoid["steer"]), clampf(delta * 6.0, 0.0, 1.0))
	var avoid_speed_cap: float = float(avoid["speed_cap"])
	var emergency_brake: bool = bool(avoid["emergency_brake"])

	# 5. PD steering controller (heavily damped at speed for rock-steady straights)
	var speed_norm: float = clampf(maxf(fwd_speed, 0.0) / 34.0, 0.0, 1.0)
	var kp: float = lerpf(0.95, 0.30, speed_norm)
	var kd: float = lerpf(0.30, 0.58, speed_norm)
	var eff_err: float = heading_err
	if absf(eff_err) < 0.015 and absf(_smooth_avoid_steer) < 0.01:
		eff_err = 0.0
	var max_steer_now: float = lerpf(MAX_STEER_RAD, 0.16, clampf((fwd_speed - 12.0) / 22.0, 0.0, 1.0))
	var want_steer: float = clampf(kp * eff_err - kd * yaw_rate + _smooth_avoid_steer, -max_steer_now, max_steer_now)
	cop.steering = move_toward(cop.steering, want_steer, STEER_SLEW_RAD_PER_SEC * delta)

	# 6. Curvature-based speed controller (brakes smoothly before 90-deg turns, full pace on straights)
	var immediate_curv: float = absf(heading_err) / maxf(lookahead_m, 8.0)
	var eff_curv: float = maxf(immediate_curv, preview_curv)
	var corner_speed: float = sqrt(MAX_LAT_ACCEL / maxf(eff_curv, 0.002))
	var target_speed: float = minf(top_speed_mps, minf(corner_speed, avoid_speed_cap))

	# Ease off when very close to target in Q1 (don't shove at 1 star)
	if gap < 10.0:
		var target_spd: float = Vector2(target_vel.x, target_vel.z).length()
		var close_cap: float = maxf(target_spd, (gap - 3.5) * 2.4)
		target_speed = minf(target_speed, maxf(0.0, close_cap))

	if absf(heading_err) > 1.75 and fwd_speed < 6.0:
		target_speed = minf(target_speed, 7.0)

	cop.set_meta("pv2_state", "avoid" if absf(_smooth_avoid_steer) > 0.05 else "chase")

	if emergency_brake or (target_speed <= 0.5 and fwd_speed > 0.4):
		cop.engine_force = 0.0
		cop.brake = MAX_BRAKE_FORCE
	elif fwd_speed < -0.5:
		cop.engine_force = MAX_ENGINE_FORCE * 0.8
		cop.brake = 0.0
	elif fwd_speed < target_speed - 0.3:
		var spd_err: float = target_speed - fwd_speed
		# Q1 Round 3: steering-proportional traction control reduces drive torque in hard turns
		var steer_frac: float = clampf(absf(cop.steering) / MAX_STEER_RAD, 0.0, 1.0)
		var tc_scale: float = lerpf(1.0, 0.42, steer_frac)
		cop.brake = 0.0
		cop.engine_force = clampf((spd_err * 650.0 + 1200.0) * tc_scale, 0.0, MAX_ENGINE_FORCE)
	elif fwd_speed > target_speed + 1.0:
		var over: float = fwd_speed - target_speed
		cop.engine_force = 0.0
		cop.brake = clampf(over * 15.0, 10.0, MAX_BRAKE_FORCE)
	else:
		cop.engine_force = 0.0
		cop.brake = 1.5


func _compute_path_lookahead(
	cop_pos: Vector3,
	target_pos: Vector3,
	target_vel: Vector3,
	gap: float,
	lookahead_m: float,
	route_pts: Array[Vector3]
) -> Dictionary:
	if route_pts.size() >= 6 and gap > 14.0:
		var cop_proj: Dictionary = _project_onto_loop(cop_pos, route_pts)
		var tgt_proj: Dictionary = _project_onto_loop(target_pos, route_pts)
		if float(cop_proj["dist"]) < 26.0 and float(tgt_proj["dist"]) < 28.0:
			var total_len: float = float(cop_proj["total_len"])
			var cs: float = float(cop_proj["s"])
			var ts: float = float(tgt_proj["s"])
			var fwd_d: float = fposmod(ts - cs, total_len)
			var bwd_d: float = fposmod(cs - ts, total_len)
			var dir_sign: float = 1.0 if fwd_d <= bwd_d else -1.0
			var along_gap: float = minf(fwd_d, bwd_d)
			if along_gap > 10.0:
				var sample_step: float = minf(lookahead_m, along_gap)
				var aim_pt: Vector3 = _sample_loop_at_s(route_pts, fposmod(cs + dir_sign * sample_step, total_len), total_len)
				# Preview bend 14 m to 28 m ahead (tight braking window before 90-deg turns)
				var p0: Vector3 = _sample_loop_at_s(route_pts, cs, total_len)
				var p1: Vector3 = _sample_loop_at_s(route_pts, fposmod(cs + dir_sign * 14.0, total_len), total_len)
				var p2: Vector3 = _sample_loop_at_s(route_pts, fposmod(cs + dir_sign * 28.0, total_len), total_len)
				var v1: Vector3 = Vector3(p1.x - p0.x, 0.0, p1.z - p0.z)
				var v2: Vector3 = Vector3(p2.x - p1.x, 0.0, p2.z - p1.z)
				var curv: float = 0.0
				if v1.length() > 1.0 and v2.length() > 1.0:
					curv = absf(v1.normalized().signed_angle_to(v2.normalized(), Vector3.UP)) / 24.0
				return {"aim": aim_pt, "curvature": curv}

	var lead_t: float = clampf(gap / 40.0, 0.0, 0.65)
	var lead_pos: Vector3 = target_pos + Vector3(target_vel.x, 0.0, target_vel.z) * lead_t
	var to_lead: Vector3 = lead_pos - cop_pos
	to_lead.y = 0.0
	var aim: Vector3 = (cop_pos + to_lead.normalized() * lookahead_m) if to_lead.length() > lookahead_m else lead_pos
	return {"aim": aim, "curvature": 0.0}


func _project_onto_loop(pos: Vector3, pts: Array[Vector3]) -> Dictionary:
	var n: int = pts.size()
	var cum: float = 0.0
	var best_s: float = 0.0
	var best_d2: float = INF
	var p2 := Vector2(pos.x, pos.z)
	for i in range(n):
		var a3: Vector3 = pts[i]
		var b3: Vector3 = pts[(i + 1) % n]
		var a := Vector2(a3.x, a3.z)
		var b := Vector2(b3.x, b3.z)
		var ab: Vector2 = b - a
		var len_sq: float = ab.length_squared()
		var seg_len: float = sqrt(len_sq)
		var t: float = clampf((p2 - a).dot(ab) / maxf(len_sq, 0.0001), 0.0, 1.0)
		var q: Vector2 = a + ab * t
		var d2: float = p2.distance_squared_to(q)
		if d2 < best_d2:
			best_d2 = d2
			best_s = cum + t * seg_len
		cum += seg_len
	return {"s": best_s, "dist": sqrt(best_d2), "total_len": maxf(cum, 1.0)}


func _sample_loop_at_s(pts: Array[Vector3], s_target: float, total_len: float) -> Vector3:
	var s: float = fposmod(s_target, total_len)
	var n: int = pts.size()
	var cum: float = 0.0
	for i in range(n):
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[(i + 1) % n]
		var seg_len: float = Vector2(b.x - a.x, b.z - a.z).length()
		if cum + seg_len >= s and seg_len > 0.001:
			var t: float = clampf((s - cum) / seg_len, 0.0, 1.0)
			return a.lerp(b, t)
		cum += seg_len
	return pts[0]


func _scan_avoidance(
	cop: VehicleBody3D,
	fwd: Vector3,
	speed: float,
	player_on_foot: bool,
	target_rid: RID
) -> Dictionary:
	var res: Dictionary = {"steer": 0.0, "speed_cap": 999.0, "emergency_brake": false}
	if not cop.is_inside_tree():
		return res
	var w3d: World3D = cop.get_world_3d()
	if w3d == null or w3d.direct_space_state == null:
		return res

	var space: PhysicsDirectSpaceState3D = w3d.direct_space_state
	var ray_len: float = clampf(6.0 + speed * 0.60, 6.0, 25.0)
	var mask: int = AVOID_MASK_FOOT if player_on_foot else AVOID_MASK_CAR
	var origin: Vector3 = cop.global_position + Vector3(0.0, 0.85, 0.0) + fwd * 2.25
	var excl: Array[RID] = [cop.get_rid()]
	if target_rid.is_valid():
		excl.append(target_rid)

	var left_dir: Vector3 = fwd.rotated(Vector3.UP, deg_to_rad(20.0))
	var right_dir: Vector3 = fwd.rotated(Vector3.UP, deg_to_rad(-20.0))

	var hit_c: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(origin, origin + fwd * ray_len, mask, excl))
	var hit_l: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(origin, origin + left_dir * (ray_len * 0.78), mask, excl))
	var hit_r: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(origin, origin + right_dir * (ray_len * 0.78), mask, excl))

	var dc: float = origin.distance_to(hit_c["position"] as Vector3) if not hit_c.is_empty() else ray_len
	var dl: float = origin.distance_to(hit_l["position"] as Vector3) if not hit_l.is_empty() else ray_len
	var dr: float = origin.distance_to(hit_r["position"] as Vector3) if not hit_r.is_empty() else ray_len

	var ped_c: bool = _is_pedestrian_hit(hit_c)
	var ped_l: bool = _is_pedestrian_hit(hit_l)
	var ped_r: bool = _is_pedestrian_hit(hit_r)

	var steer: float = 0.0
	var speed_cap: float = 999.0
	var emergency: bool = false

	# Never steer into a pedestrian
	if ped_l and not ped_r:
		steer -= 0.42
		speed_cap = minf(speed_cap, 9.0)
	elif ped_r and not ped_l:
		steer += 0.42
		speed_cap = minf(speed_cap, 9.0)
	elif ped_c:
		emergency = true
		steer += 0.38 if dl > dr else -0.38

	# Only react to side rays when close (< 13 m) so roadside poles don't cause straight-line wobble
	if not hit_l.is_empty() and not ped_l and dl < 13.0:
		var w_l: float = clampf(1.0 - dl / 13.0, 0.0, 1.0)
		steer -= w_l * 0.28
	if not hit_r.is_empty() and not ped_r and dr < 13.0:
		var w_r: float = clampf(1.0 - dr / 13.0, 0.0, 1.0)
		steer += w_r * 0.28

	if not hit_c.is_empty():
		var w_c: float = clampf(1.0 - dc / ray_len, 0.0, 1.0)
		var is_car: bool = hit_c.get("collider") is RigidBody3D
		if dc < 4.5 and (not is_car or (dl < 7.0 and dr < 7.0)):
			emergency = true
		elif not is_car:
			speed_cap = minf(speed_cap, lerpf(20.0, 5.0, w_c))
		else:
			# Traffic car ahead: overtake smoothly into the clearer lane
			speed_cap = minf(speed_cap, lerpf(24.0, 11.0, w_c))
		if dl > dr + 0.8 and not ped_l:
			steer += 0.40 * w_c
		elif dr > dl + 0.8 and not ped_r:
			steer -= 0.40 * w_c
		else:
			steer += (-0.36 if ped_l else 0.36) * w_c

	res["steer"] = clampf(steer, -MAX_STEER_RAD, MAX_STEER_RAD)
	res["speed_cap"] = speed_cap
	res["emergency_brake"] = emergency
	return res


func _pick_reverse_steer_sign(
	cop: VehicleBody3D,
	fwd: Vector3,
	player_on_foot: bool,
	target_rid: RID
) -> float:
	if not cop.is_inside_tree():
		return 1.0
	var w3d: World3D = cop.get_world_3d()
	if w3d == null or w3d.direct_space_state == null:
		return 1.0
	var space: PhysicsDirectSpaceState3D = w3d.direct_space_state
	var mask: int = AVOID_MASK_FOOT if player_on_foot else AVOID_MASK_CAR
	var origin: Vector3 = cop.global_position + Vector3(0.0, 0.85, 0.0)
	var excl: Array[RID] = [cop.get_rid()]
	if target_rid.is_valid():
		excl.append(target_rid)
	var left_dir: Vector3 = fwd.rotated(Vector3.UP, deg_to_rad(30.0))
	var right_dir: Vector3 = fwd.rotated(Vector3.UP, deg_to_rad(-30.0))
	var hit_l: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(origin, origin + left_dir * 8.0, mask, excl))
	var hit_r: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(origin, origin + right_dir * 8.0, mask, excl))
	var dl: float = origin.distance_to(hit_l["position"] as Vector3) if not hit_l.is_empty() else 8.0
	var dr: float = origin.distance_to(hit_r["position"] as Vector3) if not hit_r.is_empty() else 8.0
	return 1.0 if dl < dr else -1.0


func _is_pedestrian_hit(hit: Dictionary) -> bool:
	if hit.is_empty():
		return false
	var col: Variant = hit.get("collider")
	if col is CollisionObject3D:
		return ((col as CollisionObject3D).collision_layer & PEDESTRIAN_LAYER_BIT) != 0
	return false
