extends "res://scripts/core/activity_module.gd"
class_name PursuitTacticsModule

## Task 2: Multi-Role Pursuit AI & Breakable Exterior Panels v1.0.0.
## Zero frozen core edits; --disable-module=pursuit_tactics safe.
## - Assigns active police units deterministic roles by slot index (0: Interceptor, 1: Flanker, 2: Rammer/Brake-Checker).
## - Spawns 1 pooled 3rd tactical cruiser at 3*+ so all 3 roles operate simultaneously within the 60 FPS / 8 GB RAM budget.
## - Fixed-size 12-slot RigidBody3D exterior panel debris pool (hood, doors, front/rear bumpers) with 8.0s auto-despawn.

const VERSION: String = "1.0.0"
const CONFIG_PATH: String = "res://modules/pursuit_tactics/pursuit_roles.json"
const InterceptorScript = preload("res://modules/police_v2/pv2_interceptor.gd")

var _world: Node = null
var _player: CharacterBody3D = null
var _wanted_ctrl: Node = null
var _police_v2: Node = null
var _pursuit_dir: Node = null

var _cfg: Dictionary = {}
var _roles: Array = []
var _intersections: Array[Vector3] = []
var _panels_cfg: Dictionary = {}

var _wanted_level: int = 0
var _active_player_veh: VehicleBody3D = null
var _support_cruiser: VehicleBody3D = null
var _support_redeploy_cd: float = 0.0

# Fixed-size pooled breakable debris panels (zero runtime node allocation/freeing)
var _debris_holder: Node3D = null
var _debris_pool: Array[Dictionary] = [] # {body, mesh_inst, box_mesh, shape, mat, timer, active}
var _pool_cursor: int = 0

# Tracked vehicle velocities & panel states for impulse detection
var _veh_prev_vel: Dictionary = {}      # instance_id -> Vector3
var _veh_hit_cd: Dictionary = {}        # instance_id -> float
var _veh_detached: Dictionary = {}      # instance_id -> Dictionary(panel_id -> true)
var _initialized: bool = false


func _init() -> void:
	module_id = "pursuit_tactics"
	display_name = "Multi-Role Pursuit AI & Breakable Panels"
	version = VERSION


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	module_init()


func module_init() -> void:
	if _initialized:
		return
	_initialized = true
	_load_config()
	_build_debris_pool()
	var eb: Node = get_node_or_null("/root/EventBus")
	if eb != null:
		if eb.has_signal("wanted_level_changed") and not eb.is_connected("wanted_level_changed", _on_wanted_level_changed):
			eb.connect("wanted_level_changed", _on_wanted_level_changed)
		if eb.has_signal("player_entered_vehicle") and not eb.is_connected("player_entered_vehicle", _on_player_entered_vehicle):
			eb.connect("player_entered_vehicle", _on_player_entered_vehicle)
		if eb.has_signal("player_exited_vehicle") and not eb.is_connected("player_exited_vehicle", _on_player_exited_vehicle):
			eb.connect("player_exited_vehicle", _on_player_exited_vehicle)
	print("PursuitTactics v%s: module loaded (3-role pursuit AI + %d-slot 8s breakable panel pool)" % [VERSION, _debris_pool.size()])


func module_shutdown() -> void:
	if not _initialized:
		return
	_initialized = false
	var eb: Node = get_node_or_null("/root/EventBus")
	if eb != null:
		if eb.has_signal("wanted_level_changed") and eb.is_connected("wanted_level_changed", _on_wanted_level_changed):
			eb.disconnect("wanted_level_changed", _on_wanted_level_changed)
		if eb.has_signal("player_entered_vehicle") and eb.is_connected("player_entered_vehicle", _on_player_entered_vehicle):
			eb.disconnect("player_entered_vehicle", _on_player_entered_vehicle)
		if eb.has_signal("player_exited_vehicle") and eb.is_connected("player_exited_vehicle", _on_player_exited_vehicle):
			eb.disconnect("player_exited_vehicle", _on_player_exited_vehicle)
	if is_instance_valid(_support_cruiser):
		_support_cruiser.queue_free()
		_support_cruiser = null
	if is_instance_valid(_debris_holder):
		_debris_holder.queue_free()
		_debris_holder = null
	_debris_pool.clear()
	_veh_prev_vel.clear()
	_veh_hit_cd.clear()
	_veh_detached.clear()


func _exit_tree() -> void:
	module_shutdown()


func register_world_nodes(root: Node) -> void:
	_world = root
	call_deferred("_bind_world")


func _bind_world() -> void:
	if not is_inside_tree():
		return
	var tree := get_tree()
	if tree == null:
		return
	_player = tree.get_first_node_in_group("player") as CharacterBody3D
	_wanted_ctrl = tree.get_first_node_in_group("wanted_controller")
	var reg: Node = get_node_or_null("/root/ModuleRegistry")
	if reg != null and reg.has_method("get_module"):
		_police_v2 = reg.call("get_module", "police_v2") as Node
		_pursuit_dir = reg.call("get_module", "pursuit_director") as Node
	if _wanted_ctrl != null and ("wanted_level" in _wanted_ctrl):
		_wanted_level = int(_wanted_ctrl.get("wanted_level"))
	_ensure_support_cruiser()
	if is_instance_valid(_player) and bool(_player.get("in_vehicle")):
		var cv: Variant = _player.get("current_vehicle")
		if cv is VehicleBody3D:
			_active_player_veh = cv as VehicleBody3D


func _load_config() -> void:
	_cfg = {
		"max_tactical_units": 3,
		"debris_pool_size": 12,
		"debris_despawn_sec": 8.0,
		"panel_impulse_threshold_ns": 8200.0,
		"panel_hit_cooldown_sec": 0.65,
	}
	if FileAccess.file_exists(CONFIG_PATH):
		var f: FileAccess = FileAccess.open(CONFIG_PATH, FileAccess.READ)
		if f != null:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				_cfg = parsed as Dictionary
	_roles = _cfg.get("roles", []) as Array
	_panels_cfg = _cfg.get("panels", {}) as Dictionary

	_intersections.clear()
	var grid: Dictionary = _cfg.get("road_grid", {}) as Dictionary
	var xs: Array = grid.get("ns_xs", [-38.0, 36.0, 110.0, 176.0, 250.0]) as Array
	var zs: Array = grid.get("ew_zs", [-105.0, -16.0, 58.0, 145.0]) as Array
	for rx in xs:
		for rz in zs:
			_intersections.append(Vector3(float(rx), 0.2, float(rz)))


func _ensure_support_cruiser() -> void:
	if is_instance_valid(_support_cruiser) or not is_instance_valid(_world):
		return
	var cruiser: VehicleBody3D = InterceptorScript.new()
	cruiser.name = "PursuitTacticsUnit_02"
	cruiser.unit_id = 2
	cruiser.set_meta("tactical_role", "rammer")
	_world.add_child(cruiser)
	if cruiser.has_method("stow"):
		cruiser.call("stow")
	_support_cruiser = cruiser


func _build_debris_pool() -> void:
	if is_instance_valid(_debris_holder):
		_debris_holder.queue_free()
	_debris_pool.clear()
	_debris_holder = Node3D.new()
	_debris_holder.name = "BreakablePanelPool"
	add_child(_debris_holder)

	var pool_n: int = clampi(int(_cfg.get("debris_pool_size", 12)), 4, 24)
	for i in range(pool_n):
		var rb := RigidBody3D.new()
		rb.name = "DetachedPanel_%02d" % i
		rb.mass = 24.0
		rb.collision_layer = 0
		rb.collision_mask = 1 # World ground/walls only; never trips player or vehicles
		rb.linear_damp = 0.35
		rb.angular_damp = 0.65
		rb.freeze = true
		rb.visible = false
		rb.position = Vector3(0.0, -95.0, 0.0)

		var bshape := BoxShape3D.new()
		bshape.size = Vector3(1.4, 0.12, 1.0)
		var col := CollisionShape3D.new()
		col.shape = bshape
		rb.add_child(col)

		var bmesh := BoxMesh.new()
		bmesh.size = Vector3(1.4, 0.12, 1.0)
		var pmat := StandardMaterial3D.new()
		pmat.albedo_color = Color(0.14, 0.16, 0.20)
		pmat.roughness = 0.22
		pmat.metallic = 0.62
		pmat.clearcoat_enabled = true
		pmat.clearcoat = 1.0
		pmat.clearcoat_roughness = 0.04

		var mi := MeshInstance3D.new()
		mi.mesh = bmesh
		mi.material_override = pmat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 150.0
		rb.add_child(mi)

		_debris_holder.add_child(rb)
		_debris_pool.append({
			"body": rb,
			"mesh_inst": mi,
			"box_mesh": bmesh,
			"shape": bshape,
			"mat": pmat,
			"timer": 0.0,
			"active": false,
		})


func _on_wanted_level_changed(level: int, _heat: float) -> void:
	_wanted_level = level
	if _wanted_level < 3 and is_instance_valid(_support_cruiser) and not bool(_support_cruiser.get("is_stowed")):
		if _support_cruiser.has_method("stow"):
			_support_cruiser.call("stow")


func _on_player_entered_vehicle(vehicle: Node) -> void:
	if vehicle is VehicleBody3D:
		_active_player_veh = vehicle as VehicleBody3D
		_veh_prev_vel[_active_player_veh.get_instance_id()] = _active_player_veh.linear_velocity


func _on_player_exited_vehicle(_vehicle: Node) -> void:
	_active_player_veh = null


func _physics_process(delta: float) -> void:
	_tick_debris_pool(delta)
	_refresh_wanted_and_player_veh()

	var tracked_vehicles: Array[RigidBody3D] = []
	if is_instance_valid(_active_player_veh):
		tracked_vehicles.append(_active_player_veh)

	var active_cops: Array[RigidBody3D] = _collect_active_police_units()
	for cop in active_cops:
		tracked_vehicles.append(cop)

	# 1. Multi-role deterministic steering tactics during active wanted heat
	if _wanted_level > 0:
		var target_node: Node3D = _active_player_veh if is_instance_valid(_active_player_veh) else (_player as Node3D)
		if is_instance_valid(target_node):
			var t_pos: Vector3 = target_node.global_position
			var t_vel: Vector3 = _get_actor_velocity(target_node)
			var t_yaw_rate: float = _active_player_veh.angular_velocity.y if is_instance_valid(_active_player_veh) else 0.0
			_update_support_cruiser(t_pos, t_vel, delta)
			active_cops = _collect_active_police_units()
			var cap: int = mini(active_cops.size(), int(_cfg.get("max_tactical_units", 3)))
			for slot in range(cap):
				_apply_role_tactics(active_cops[slot], slot, t_pos, t_vel, t_yaw_rate, delta)
	elif is_instance_valid(_support_cruiser) and not bool(_support_cruiser.get("is_stowed")):
		if _support_cruiser.has_method("stow"):
			_support_cruiser.call("stow")

	# 2. Impulse-threshold exterior panel detachment check on player + active pursuit units
	_monitor_vehicle_impacts(tracked_vehicles, delta)


# ======================================================================
# Multi-Role Pursuit AI (Slot 0: Interceptor | Slot 1: Flanker | Slot 2: Rammer)
# ======================================================================

func _collect_active_police_units() -> Array[RigidBody3D]:
	var units: Array[RigidBody3D] = []
	if is_instance_valid(_police_v2) and _police_v2.has_method("is_police_v2_active") and bool(_police_v2.call("is_police_v2_active")):
		var pool: Variant = _police_v2.call("get_pool")
		if pool is Array:
			for c in (pool as Array):
				if c is VehicleBody3D and is_instance_valid(c) and not bool(c.get("is_stowed")):
					units.append(c as RigidBody3D)
	elif is_instance_valid(_pursuit_dir) and ("_interceptors" in _pursuit_dir):
		var pd_pool: Variant = _pursuit_dir.get("_interceptors")
		if pd_pool is Array:
			for c in (pd_pool as Array):
				if c is RigidBody3D and is_instance_valid(c) and (c as Node3D).visible:
					units.append(c as RigidBody3D)
	if is_instance_valid(_support_cruiser) and not bool(_support_cruiser.get("is_stowed")):
		units.append(_support_cruiser)
	return units


func _update_support_cruiser(target_pos: Vector3, target_vel: Vector3, delta: float) -> void:
	if not is_instance_valid(_support_cruiser):
		return
	_support_redeploy_cd = maxf(0.0, _support_redeploy_cd - delta)
	if _wanted_level < 3 or not is_instance_valid(_active_player_veh):
		if not bool(_support_cruiser.get("is_stowed")) and _support_cruiser.has_method("stow"):
			_support_cruiser.call("stow")
		return
	var stowed: bool = bool(_support_cruiser.get("is_stowed"))
	var gap: float = _support_cruiser.global_position.distance_to(target_pos)
	var tipped: bool = _support_cruiser.global_transform.basis.y.dot(Vector3.UP) < 0.25
	if (stowed or gap > 175.0 or tipped) and _support_redeploy_cd <= 0.0:
		_support_redeploy_cd = 6.0
		var dir: Vector3 = Vector3(target_vel.x, 0.0, target_vel.z)
		if dir.length_squared() < 1.0:
			dir = Vector3(0.0, 0.0, 1.0)
		else:
			dir = dir.normalized()
		var spawn_pos: Vector3 = target_pos - dir * 32.0 + Vector3(-dir.z, 0.0, dir.x) * 3.8
		spawn_pos.x = maxf(spawn_pos.x, -44.0)
		spawn_pos.y = maxf(target_pos.y, 0.10)
		if _support_cruiser.has_method("deploy_at"):
			_support_cruiser.call("deploy_at", spawn_pos, dir)


func _apply_role_tactics(cop: RigidBody3D, slot_idx: int, target_pos: Vector3, target_vel: Vector3, target_yaw_rate: float, delta: float) -> void:
	if not is_instance_valid(cop) or _roles.is_empty():
		return
	var role: Dictionary = _roles[slot_idx % _roles.size()] as Dictionary
	var role_id: String = str(role.get("id", "interceptor"))
	cop.set_meta("pursuit_role", role_id)

	# Skip steering override if police_v2 cruiser is executing unstuck reverse or parked for foot arrest
	var pv2_state: String = str(cop.get_meta("pv2_state", ""))
	if pv2_state == "unstuck_rev" or pv2_state == "dismounted" or pv2_state == "tactical_stop":
		return

	var horiz_vel := Vector3(target_vel.x, 0.0, target_vel.z)
	var t_speed: float = horiz_vel.length()
	var t_fwd: Vector3 = horiz_vel.normalized() if t_speed > 1.5 else Vector3(0.0, 0.0, 1.0)
	var t_right := Vector3(-t_fwd.z, 0.0, t_fwd.x)
	var cop_pos: Vector3 = cop.global_position
	var aim_point: Vector3 = target_pos
	var force_brake_check: bool = false

	match role_id:
		"interceptor":
			# Project ahead along velocity vector toward the closest upcoming road intersection
			var lead_sec: float = float(role.get("lead_time_sec", 2.1))
			var projected: Vector3 = target_pos + horiz_vel * lead_sec
			var snap_r: float = float(role.get("intersection_snap_radius_m", 46.0))
			var best_pt: Vector3 = projected
			var best_d: float = snap_r
			for inter in _intersections:
				if (inter - target_pos).dot(t_fwd) > 4.0:
					var d: float = projected.distance_to(inter)
					if d < best_d:
						best_d = d
						best_pt = inter
			aim_point = best_pt

		"flanker":
			# Angle inward laterally to cut off turns
			var side_sign: float = 1.0 if (slot_idx % 2 == 1) else -1.0
			if absf(target_yaw_rate) > 0.22:
				side_sign = -signf(target_yaw_rate)
			var base_lat: float = float(role.get("lateral_offset_m", 7.2))
			var cut_in: float = clampf(1.0 - absf(target_yaw_rate) * 0.35, 0.25, 1.0)
			var lead_f: float = float(role.get("lead_time_sec", 1.15))
			aim_point = target_pos + horiz_vel * lead_f + t_right * (side_sign * base_lat * cut_in)

		"rammer":
			# Apply rear pressure when behind, or pull ahead and brake-check to slow the player
			var rel: Vector3 = cop_pos - target_pos
			var ahead_dist: float = rel.dot(t_fwd)
			var lat_off: float = absf(rel.dot(t_right))
			if ahead_dist > 5.0 and ahead_dist < 16.0 and lat_off < 3.6 and t_speed > 10.0:
				aim_point = target_pos + t_fwd * (ahead_dist + 4.0)
				force_brake_check = true
			elif ahead_dist >= -2.0 and t_speed > 8.0:
				var ahead_m: float = float(role.get("brake_check_ahead_m", 10.5))
				aim_point = target_pos + t_fwd * ahead_m
			else:
				var rear_off: float = float(role.get("rear_pressure_offset_m", -2.4))
				aim_point = target_pos + t_fwd * rear_off + t_right * clampf(rel.dot(t_right), -1.1, 1.1)

	if cop is VehicleBody3D:
		var vc := cop as VehicleBody3D
		var cop_fwd := Vector3(vc.global_transform.basis.z.x, 0.0, vc.global_transform.basis.z.z)
		if cop_fwd.length_squared() < 0.001:
			return
		cop_fwd = cop_fwd.normalized()
		var to_aim := Vector3(aim_point.x - cop_pos.x, 0.0, aim_point.z - cop_pos.z)
		if to_aim.length_squared() < 0.25:
			return
		var want_dir: Vector3 = to_aim.normalized()
		var angle_err: float = cop_fwd.signed_angle_to(want_dir, Vector3.UP)
		var want_steer: float = clampf(angle_err * 0.95, -0.52, 0.52)
		var blend: float = float(role.get("steer_blend", 0.58))
		if cop == _support_cruiser:
			vc.steering = move_toward(vc.steering, want_steer, 2.6 * delta)
		else:
			vc.steering = lerpf(vc.steering, want_steer, clampf(blend * delta * 8.0, 0.0, 0.65))

		if force_brake_check:
			vc.engine_force = 0.0
			vc.brake = float(role.get("brake_check_force", 88.0))
		elif cop == _support_cruiser:
			var cop_spd: float = Vector2(vc.linear_velocity.x, vc.linear_velocity.z).length()
			var max_spd: float = (26.0 + float(_wanted_level) * 2.5) * float(role.get("speed_boost_mult", 1.12))
			vc.brake = 0.0 if absf(angle_err) < 0.85 else 24.0
			vc.engine_force = 2250.0 if cop_spd < max_spd else 0.0


# ======================================================================
# Pooled Breakable Exterior Panels (hood, doors, front/rear bumpers)
# ======================================================================

func _monitor_vehicle_impacts(vehicles: Array[RigidBody3D], delta: float) -> void:
	for k in _veh_hit_cd.keys():
		var rem: float = float(_veh_hit_cd[k]) - delta
		if rem <= 0.0:
			_veh_hit_cd.erase(k)
		else:
			_veh_hit_cd[k] = rem

	var base_thresh: float = float(_cfg.get("panel_impulse_threshold_ns", 8200.0))
	var cd_sec: float = float(_cfg.get("panel_hit_cooldown_sec", 0.65))

	for veh in vehicles:
		if not is_instance_valid(veh):
			continue
		var iid: int = veh.get_instance_id()
		var cur_vel: Vector3 = veh.linear_velocity
		if not _veh_prev_vel.has(iid):
			_veh_prev_vel[iid] = cur_vel
			continue
		var prev_vel: Vector3 = _veh_prev_vel[iid] as Vector3
		_veh_prev_vel[iid] = cur_vel

		if _veh_hit_cd.has(iid):
			continue
		var dv: Vector3 = cur_vel - prev_vel
		var dv_horiz: float = Vector2(dv.x, dv.z).length()
		if dv_horiz < 4.8:
			continue
		var armor_mult: float = float(veh.get_meta("garage_armor_mult", 1.0))
		var impulse_ns: float = dv_horiz * maxf(veh.mass, 1200.0)
		if impulse_ns < base_thresh * armor_mult:
			continue

		_veh_hit_cd[iid] = cd_sec
		_detach_panel_from_impact(veh, -dv)


func _detach_panel_from_impact(veh: RigidBody3D, impact_dir_world: Vector3) -> void:
	var iid: int = veh.get_instance_id()
	var detached: Dictionary = _veh_detached.get(iid, {}) as Dictionary
	var local_dir: Vector3 = veh.global_transform.basis.inverse() * impact_dir_world
	local_dir.y = 0.0
	if local_dir.length_squared() < 0.001:
		local_dir = Vector3(0.0, 0.0, 1.0)
	local_dir = local_dir.normalized()

	var order: Array[String] = []
	if local_dir.z > 0.45:
		order = ["bumper_front", "hood", "door_l", "door_r", "bumper_rear"]
	elif local_dir.z < -0.45:
		order = ["bumper_rear", "door_l", "door_r", "hood", "bumper_front"]
	elif local_dir.x >= 0.0:
		order = ["door_l", "hood", "bumper_front", "bumper_rear", "door_r"]
	else:
		order = ["door_r", "hood", "bumper_front", "bumper_rear", "door_l"]

	var chosen_id: String = ""
	for pid in order:
		if not detached.has(pid) and _panels_cfg.has(pid):
			chosen_id = pid
			break
	if chosen_id.is_empty():
		return

	detached[chosen_id] = true
	_veh_detached[iid] = detached
	veh.set_meta("detached_panels", detached.keys())

	var pspec: Dictionary = _panels_cfg[chosen_id] as Dictionary
	var subs: Array = pspec.get("submeshes", []) as Array
	if not subs.is_empty():
		_set_vehicle_submeshes_visible(veh, subs, false)

	_spawn_pooled_debris(veh, pspec, impact_dir_world)


func repair_vehicle_panels(veh: Node) -> void:
	if not is_instance_valid(veh):
		return
	var iid: int = veh.get_instance_id()
	_veh_detached.erase(iid)
	if veh.has_meta("detached_panels"):
		veh.remove_meta("detached_panels")
	for pid in _panels_cfg.keys():
		var pspec: Dictionary = _panels_cfg[pid] as Dictionary
		var subs: Array = pspec.get("submeshes", []) as Array
		if not subs.is_empty():
			_set_vehicle_submeshes_visible(veh, subs, true)


func _set_vehicle_submeshes_visible(veh: Node, sub_names: Array, vis: bool) -> void:
	for mi in veh.find_children("*", "MeshInstance3D", true, false):
		var nm: String = str(mi.name).to_lower()
		for target_nm in sub_names:
			if nm == str(target_nm).to_lower():
				(mi as MeshInstance3D).visible = vis


func _spawn_pooled_debris(veh: RigidBody3D, pspec: Dictionary, impact_dir_world: Vector3) -> void:
	if _debris_pool.is_empty():
		return
	var slot: Dictionary = _debris_pool[_pool_cursor % _debris_pool.size()]
	_pool_cursor = (_pool_cursor + 1) % _debris_pool.size()

	var rb: RigidBody3D = slot["body"] as RigidBody3D
	var bmesh: BoxMesh = slot["box_mesh"] as BoxMesh
	var bshape: BoxShape3D = slot["shape"] as BoxShape3D
	var pmat: StandardMaterial3D = slot["mat"] as StandardMaterial3D

	var off_arr: Array = pspec.get("offset", [0.0, 0.6, 1.4]) as Array
	var sz_arr: Array = pspec.get("size", [1.4, 0.12, 1.0]) as Array
	var local_off := Vector3(float(off_arr[0]), float(off_arr[1]), float(off_arr[2]))
	var sz := Vector3(float(sz_arr[0]), float(sz_arr[1]), float(sz_arr[2]))

	bmesh.size = sz
	bshape.size = sz
	pmat.albedo_color = _sample_vehicle_paint_color(veh)

	var spawn_xf := Transform3D(veh.global_transform.basis, veh.global_transform * local_off)
	rb.freeze = false
	rb.visible = true
	rb.global_transform = spawn_xf
	PhysicsServer3D.body_set_state(rb.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, spawn_xf)

	var pop_dir: Vector3 = (impact_dir_world.normalized() if impact_dir_world.length_squared() > 0.01 else Vector3.UP)
	var launch_vel: Vector3 = veh.linear_velocity * 0.55 + Vector3(pop_dir.x, 0.0, pop_dir.z) * 4.5 + Vector3(0.0, 3.8, 0.0)
	var spin_vel := Vector3(randf_range(-4.5, 4.5), randf_range(-3.5, 3.5), randf_range(-4.5, 4.5))
	rb.linear_velocity = launch_vel
	rb.angular_velocity = spin_vel
	PhysicsServer3D.body_set_state(rb.get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, launch_vel)
	PhysicsServer3D.body_set_state(rb.get_rid(), PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, spin_vel)

	slot["timer"] = float(_cfg.get("debris_despawn_sec", 8.0))
	slot["active"] = true


func _tick_debris_pool(delta: float) -> void:
	for slot in _debris_pool:
		if not bool(slot["active"]):
			continue
		var rem: float = float(slot["timer"]) - delta
		slot["timer"] = rem
		if rem <= 0.0:
			var rb: RigidBody3D = slot["body"] as RigidBody3D
			if is_instance_valid(rb):
				rb.linear_velocity = Vector3.ZERO
				rb.angular_velocity = Vector3.ZERO
				rb.freeze = true
				rb.visible = false
				var stow_xf := Transform3D(Basis.IDENTITY, Vector3(0.0, -95.0, 0.0))
				rb.global_transform = stow_xf
				PhysicsServer3D.body_set_state(rb.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, stow_xf)
			slot["active"] = false


func _sample_vehicle_paint_color(veh: Node) -> Color:
	if veh.is_in_group("police"):
		return Color(0.05, 0.06, 0.09)
	for mi in veh.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if not m.visible:
			continue
		var nm: String = m.name.to_lower()
		if nm.contains("body") or nm.contains("hood") or nm.contains("chassis"):
			var mat: Material = m.material_override
			if mat == null and m.mesh != null and m.mesh.get_surface_count() > 0:
				mat = m.get_active_material(0)
			if mat is BaseMaterial3D:
				return (mat as BaseMaterial3D).albedo_color
	return Color(0.68, 0.12, 0.16)


func _refresh_wanted_and_player_veh() -> void:
	if is_instance_valid(_wanted_ctrl) and ("wanted_level" in _wanted_ctrl):
		_wanted_level = int(_wanted_ctrl.get("wanted_level"))
	if not is_instance_valid(_active_player_veh) and is_instance_valid(_player) and bool(_player.get("in_vehicle")):
		var cv: Variant = _player.get("current_vehicle")
		if cv is VehicleBody3D:
			_active_player_veh = cv as VehicleBody3D


func _get_actor_velocity(actor: Node3D) -> Vector3:
	if actor is RigidBody3D:
		return (actor as RigidBody3D).linear_velocity
	if actor is CharacterBody3D:
		return (actor as CharacterBody3D).velocity
	return Vector3.ZERO
