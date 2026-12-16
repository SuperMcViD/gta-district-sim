extends "res://scripts/core/activity_module.gd"
class_name DriftVectoringModule

## Task 1: Vehicle Drift Vectoring, Speed Camera Feel & Clean Enter/Exit State Handoff v1.0.0.
## Zero frozen core edits; --disable-module=drift_vectoring safe.
## - Blends velocity vector toward controllable lateral slip angle during handbrake (handbrake / ui_select)
##   so powerslides sustain forward momentum without stalling.
## - Coordinates rear RL/RR wheel-spin GPUParticles3D above 8.0 m/s.
## - Interpolates speed-based chase-camera lag & FOV without touching cockpit (FPS) or photo/compare modes (F10/F11).
## - Uses EventBus player_entered_vehicle / player_exited_vehicle for zero-churn state handoff.

const VERSION: String = "1.0.0"
const PROFILES_PATH: String = "res://modules/drift_vectoring/drift_profiles.json"

var _world: Node = null
var _player: CharacterBody3D = null
var _cam_rig: Node3D = null
var _active_vehicle: VehicleBody3D = null
var _profiles: Dictionary = {}
var _default_profile: Dictionary = {}
var _saved_rear_grip: Dictionary = {} # instance_id -> float
var _saved_cam_defaults: Dictionary = {}
var _photo_mode_cached: bool = false
var _is_drifting: bool = false
var _current_slip_rad: float = 0.0
var _initialized: bool = false


func _init() -> void:
	module_id = "drift_vectoring"
	display_name = "Drift Vectoring & Camera Feel"
	version = VERSION


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	module_init()


func module_init() -> void:
	if _initialized:
		return
	_initialized = true
	_load_profiles()
	var eb: Node = get_node_or_null("/root/EventBus")
	if eb != null:
		if eb.has_signal("player_entered_vehicle") and not eb.is_connected("player_entered_vehicle", _on_player_entered_vehicle):
			eb.connect("player_entered_vehicle", _on_player_entered_vehicle)
		if eb.has_signal("player_exited_vehicle") and not eb.is_connected("player_exited_vehicle", _on_player_exited_vehicle):
			eb.connect("player_exited_vehicle", _on_player_exited_vehicle)
	print("DriftVectoring v%s: module loaded (handbrake velocity-vector powerslides + speed camera feel)" % VERSION)


func module_shutdown() -> void:
	if not _initialized:
		return
	_initialized = false
	var eb: Node = get_node_or_null("/root/EventBus")
	if eb != null:
		if eb.has_signal("player_entered_vehicle") and eb.is_connected("player_entered_vehicle", _on_player_entered_vehicle):
			eb.disconnect("player_entered_vehicle", _on_player_entered_vehicle)
		if eb.has_signal("player_exited_vehicle") and eb.is_connected("player_exited_vehicle", _on_player_exited_vehicle):
			eb.disconnect("player_exited_vehicle", _on_player_exited_vehicle)
	_restore_active_vehicle_grip()
	_restore_camera_defaults()
	_active_vehicle = null


func _exit_tree() -> void:
	module_shutdown()


func register_world_nodes(root: Node) -> void:
	_world = root
	call_deferred("_bind_world_nodes")


func _bind_world_nodes() -> void:
	if not is_inside_tree():
		return
	var tree := get_tree()
	if tree == null:
		return
	_player = tree.get_first_node_in_group("player") as CharacterBody3D
	_cam_rig = tree.get_first_node_in_group(&"camera_rig") as Node3D
	if _cam_rig == null and is_instance_valid(_world):
		_cam_rig = _world.find_child("IronBayCameraRig", true, false) as Node3D
	if is_instance_valid(_cam_rig) and _saved_cam_defaults.is_empty():
		_saved_cam_defaults = {
			"arm_car": float(_cam_rig.get("arm_car")),
			"stiffness": float(_cam_rig.get("stiffness")),
			"lookahead": float(_cam_rig.get("lookahead")),
			"fov_kick": float(_cam_rig.get("fov_kick")),
		}
	if is_instance_valid(_player) and bool(_player.get("in_vehicle")):
		var cv: Variant = _player.get("current_vehicle")
		if cv is VehicleBody3D:
			_on_player_entered_vehicle(cv as Node)


func _load_profiles() -> void:
	_default_profile = {
		"drift_slip_grip_rear": 0.95,
		"normal_grip_rear": 2.85,
		"momentum_keep_force_n": 6400.0,
		"target_slip_deg": 24.0,
		"lateral_blend_rate": 5.8,
		"yaw_assist_torque": 2600.0,
		"max_drift_yaw_rad_s": 2.25,
		"smoke_min_speed_mps": 8.0,
		"cam_base_arm": 6.2,
		"cam_high_speed_arm": 7.15,
		"cam_base_stiffness": 9.0,
		"cam_drift_stiffness": 6.6,
		"cam_base_lookahead": 0.22,
		"cam_speed_lookahead": 0.11,
		"cam_fov_kick": 15.5,
	}
	if not FileAccess.file_exists(PROFILES_PATH):
		return
	var f: FileAccess = FileAccess.open(PROFILES_PATH, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if parsed is Dictionary:
		var d := parsed as Dictionary
		if d.get("default") is Dictionary:
			for k in (d["default"] as Dictionary).keys():
				_default_profile[k] = d["default"][k]
		if d.get("vehicles") is Dictionary:
			_profiles = (d["vehicles"] as Dictionary).duplicate(true)


# ======================================================================
# Clean EventBus Enter / Exit State Handoff (zero node instantiation/churn)
# ======================================================================

func _on_player_entered_vehicle(vehicle: Node) -> void:
	if not (vehicle is VehicleBody3D):
		_restore_active_vehicle_grip()
		_active_vehicle = null
		return
	if _active_vehicle != null and _active_vehicle != vehicle:
		_restore_active_vehicle_grip()
	_active_vehicle = vehicle as VehicleBody3D
	_is_drifting = false
	_current_slip_rad = 0.0
	_cache_vehicle_rear_grip(_active_vehicle)

	# Ensure clean input/group state handoff without instantiating or freeing nodes
	if not _active_vehicle.is_in_group(&"player_vehicle"):
		_active_vehicle.add_to_group(&"player_vehicle")
	_active_vehicle.set_physics_process(true)
	if is_instance_valid(_cam_rig) and not _is_cockpit_or_photo_active():
		_cam_rig.set("target", _active_vehicle)


func _on_player_exited_vehicle(vehicle: Node) -> void:
	_restore_active_vehicle_grip()
	if is_instance_valid(vehicle) and vehicle.is_in_group(&"player_vehicle"):
		vehicle.remove_from_group(&"player_vehicle")
	_set_rear_wheel_smoke(_active_vehicle, false)
	_active_vehicle = null
	_is_drifting = false
	_current_slip_rad = 0.0
	_restore_camera_defaults()
	if is_instance_valid(_cam_rig) and is_instance_valid(_player) and not _is_cockpit_or_photo_active():
		_cam_rig.set("target", _player)


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var ek := event as InputEventKey
	if ek.pressed and not ek.echo and ek.keycode == KEY_F11:
		_photo_mode_cached = not _photo_mode_cached


func _physics_process(delta: float) -> void:
	if not is_instance_valid(_active_vehicle):
		if is_instance_valid(_player) and bool(_player.get("in_vehicle")):
			var cv: Variant = _player.get("current_vehicle")
			if cv is VehicleBody3D:
				_on_player_entered_vehicle(cv as Node)
		return

	if not bool(_active_vehicle.get("driver_occupied")):
		return

	var prof: Dictionary = _profile_for_vehicle(_active_vehicle)
	var can_drift: bool = _vehicle_can_drift(_active_vehicle)
	var vel: Vector3 = _active_vehicle.linear_velocity
	var horiz_vel := Vector3(vel.x, 0.0, vel.z)
	var speed: float = horiz_vel.length()

	var hb_pressed: bool = (
		(InputMap.has_action("handbrake") and Input.is_action_pressed("handbrake"))
		or (InputMap.has_action("ui_select") and Input.is_action_pressed("ui_select"))
		or Input.is_key_pressed(KEY_SPACE)
	)
	var steer_input: float = _read_steer_input()
	var throttle_input: float = _read_throttle_input()

	# GameVehicle3D local +Z is forward nose, +X is left side when facing +Z (basis.x)
	var basis: Basis = _active_vehicle.global_transform.basis
	var fwd := Vector3(basis.z.x, 0.0, basis.z.z).normalized()
	var side := Vector3(basis.x.x, 0.0, basis.x.z).normalized()
	var fwd_speed: float = horiz_vel.dot(fwd)
	var lat_speed: float = horiz_vel.dot(side)
	_current_slip_rad = atan2(lat_speed, maxf(absf(fwd_speed), 1.5))

	var wheels_grounded: int = _count_rear_wheels_grounded(_active_vehicle)
	var drift_balance: float = float(_active_vehicle.get_meta("garage_drift_balance", 1.0))

	if can_drift and hb_pressed and speed > 5.5 and fwd_speed > 3.0 and wheels_grounded >= 1:
		_is_drifting = true
		# Prevent core handbrake from killing forward momentum: soften brake and blend velocity vector!
		_active_vehicle.brake = minf(_active_vehicle.brake, 1250.0)

		var slip_sign: float = signf(steer_input)
		if is_zero_approx(slip_sign):
			slip_sign = signf(lat_speed) if absf(lat_speed) > 0.6 else 0.0

		var max_slip_rad: float = deg_to_rad(float(prof.get("target_slip_deg", 24.0)) * clampf(drift_balance, 0.65, 1.45))
		var desired_slip: float = -slip_sign * max_slip_rad
		var desired_dir: Vector3 = (fwd * cos(desired_slip) + side * sin(desired_slip)).normalized()

		var blend_rate: float = float(prof.get("lateral_blend_rate", 5.8))
		var target_speed: float = maxf(speed * (1.0 - 0.06 * delta), 7.5) if throttle_input >= 0.0 else speed * (1.0 - 0.35 * delta)
		var blended_horiz: Vector3 = horiz_vel.lerp(desired_dir * target_speed, clampf(blend_rate * delta, 0.0, 0.35))
		_active_vehicle.linear_velocity = Vector3(blended_horiz.x, vel.y, blended_horiz.z)

		# Apply forward momentum-sustaining thrust when throttle is held during powerslide
		if throttle_input > 0.05:
			var keep_force: float = float(prof.get("momentum_keep_force_n", 6400.0)) * throttle_input
			_active_vehicle.apply_central_force(desired_dir * keep_force)

		# Controlled yaw torque toward powerslide angle with spin-out cap
		if not is_zero_approx(slip_sign):
			var yaw_torque: float = float(prof.get("yaw_assist_torque", 2600.0)) * slip_sign
			_active_vehicle.apply_torque(Vector3(0.0, yaw_torque, 0.0))
		var max_yaw: float = float(prof.get("max_drift_yaw_rad_s", 2.25))
		_active_vehicle.angular_velocity.y = clampf(_active_vehicle.angular_velocity.y, -max_yaw, max_yaw)

		var drift_grip: float = float(prof.get("drift_slip_grip_rear", 0.95)) / clampf(drift_balance, 0.7, 1.4)
		_set_rear_wheel_grip(_active_vehicle, drift_grip)
	else:
		if _is_drifting:
			_is_drifting = false
		var base_grip: float = float(_saved_rear_grip.get(_active_vehicle.get_instance_id(), float(prof.get("normal_grip_rear", 2.85))))
		var grip_tune: float = float(_active_vehicle.get_meta("garage_grip_mult", 1.0))
		_set_rear_wheel_grip(_active_vehicle, lerpf(_get_current_rear_grip(_active_vehicle, base_grip), base_grip * grip_tune, clampf(delta * 7.5, 0.0, 1.0)))

	# Coordinate RL / RR wheel-spin GPUParticles3D smoke above 8.0 m/s during slip or handbrake powerslide
	var smoke_min_spd: float = float(prof.get("smoke_min_speed_mps", 8.0))
	var emit_smoke: bool = wheels_grounded >= 1 and speed > smoke_min_spd and (_is_drifting or absf(_current_slip_rad) > 0.24)
	_set_rear_wheel_smoke(_active_vehicle, emit_smoke)

	# Speed-based chase camera lag & FOV interpolation (yields cleanly to cockpit & photo/compare modes)
	_update_chase_camera_feel(speed, prof, delta)


func _update_chase_camera_feel(speed: float, prof: Dictionary, delta: float) -> void:
	if not is_instance_valid(_cam_rig):
		var tree := get_tree()
		if tree != null:
			_cam_rig = tree.get_first_node_in_group(&"camera_rig") as Node3D
		if not is_instance_valid(_cam_rig):
			return
	if _is_cockpit_or_photo_active():
		return

	var speed_t: float = clampf(speed / 42.0, 0.0, 1.0)
	var drift_t: float = clampf(absf(_current_slip_rad) / 0.45, 0.0, 1.0) if _is_drifting else 0.0

	var base_arm: float = float(prof.get("cam_base_arm", 6.2))
	var hi_arm: float = float(prof.get("cam_high_speed_arm", 7.15))
	var want_arm: float = lerpf(base_arm, hi_arm, speed_t) + drift_t * 0.35

	var base_stiff: float = float(prof.get("cam_base_stiffness", 9.0))
	var drift_stiff: float = float(prof.get("cam_drift_stiffness", 6.6))
	var want_stiff: float = lerpf(base_stiff, drift_stiff, maxf(speed_t * 0.55, drift_t))

	var base_look: float = float(prof.get("cam_base_lookahead", 0.22))
	var spd_look: float = float(prof.get("cam_speed_lookahead", 0.11))
	var want_look: float = lerpf(base_look, spd_look, speed_t)

	var want_fov_kick: float = float(prof.get("cam_fov_kick", 15.5)) + drift_t * 2.2

	var blend: float = clampf(delta * 4.5, 0.0, 1.0)
	_cam_rig.set("arm_car", lerpf(float(_cam_rig.get("arm_car")), want_arm, blend))
	_cam_rig.set("stiffness", lerpf(float(_cam_rig.get("stiffness")), want_stiff, blend))
	_cam_rig.set("lookahead", lerpf(float(_cam_rig.get("lookahead")), want_look, blend))
	_cam_rig.set("fov_kick", lerpf(float(_cam_rig.get("fov_kick")), want_fov_kick, blend))


func _is_cockpit_or_photo_active() -> bool:
	if is_instance_valid(_cam_rig) and bool(_cam_rig.get("_external_camera_override")):
		return true
	if is_instance_valid(_player) and _player.has_meta("fps_hide_hero") and bool(_player.get_meta("fps_hide_hero")):
		return true
	if (InputMap.has_action("pho_toggle") and Input.is_action_pressed("pho_toggle")) or _photo_mode_cached:
		return true
	var reg: Node = get_node_or_null("/root/ModuleRegistry")
	if reg != null and reg.has_method("get_module"):
		var fps_mod: Variant = reg.call("get_module", "first_person")
		if fps_mod is Node and is_instance_valid(fps_mod) and fps_mod.has_method("is_fps_enabled") and bool(fps_mod.call("is_fps_enabled")):
			return true
	var vp := get_viewport()
	var rig_cam: Camera3D = _cam_rig.get("cam") as Camera3D if is_instance_valid(_cam_rig) else null
	if vp != null and rig_cam != null and vp.get_camera_3d() != rig_cam:
		return true
	return false


func _vehicle_can_drift(veh: VehicleBody3D) -> bool:
	if veh.has_meta("capability_flags"):
		var flags: Variant = veh.get_meta("capability_flags")
		if flags is Dictionary:
			return bool((flags as Dictionary).get("can_drift", true))
	return true


func _profile_for_vehicle(veh: VehicleBody3D) -> Dictionary:
	var vid: String = str(veh.get("vehicle_id")) if ("vehicle_id" in veh) else ""
	var out: Dictionary = _default_profile.duplicate()
	if _profiles.has(vid) and _profiles[vid] is Dictionary:
		for k in (_profiles[vid] as Dictionary).keys():
			out[k] = _profiles[vid][k]
	elif str(veh.name).to_lower().contains("pickup"):
		if _profiles.has("pickup_utility_01"):
			for k in (_profiles["pickup_utility_01"] as Dictionary).keys():
				out[k] = _profiles["pickup_utility_01"][k]
	elif _profiles.has("sedan_sport_01"):
		for k in (_profiles["sedan_sport_01"] as Dictionary).keys():
			out[k] = _profiles["sedan_sport_01"][k]
	return out


func _cache_vehicle_rear_grip(veh: VehicleBody3D) -> void:
	if not is_instance_valid(veh):
		return
	var iid: int = veh.get_instance_id()
	if _saved_rear_grip.has(iid):
		return
	for wn in ["WheelRL", "WheelRR"]:
		var w := veh.get_node_or_null(wn) as VehicleWheel3D
		if w != null:
			_saved_rear_grip[iid] = w.wheel_friction_slip
			return


func _restore_active_vehicle_grip() -> void:
	if not is_instance_valid(_active_vehicle):
		return
	var iid: int = _active_vehicle.get_instance_id()
	if _saved_rear_grip.has(iid):
		_set_rear_wheel_grip(_active_vehicle, float(_saved_rear_grip[iid]))


func _restore_camera_defaults() -> void:
	if not is_instance_valid(_cam_rig) or _saved_cam_defaults.is_empty():
		return
	for k in _saved_cam_defaults.keys():
		_cam_rig.set(str(k), _saved_cam_defaults[k])


func _get_current_rear_grip(veh: VehicleBody3D, fallback: float) -> float:
	var rl := veh.get_node_or_null("WheelRL") as VehicleWheel3D
	return rl.wheel_friction_slip if rl != null else fallback


func _set_rear_wheel_grip(veh: VehicleBody3D, grip_val: float) -> void:
	for wn in ["WheelRL", "WheelRR"]:
		var w := veh.get_node_or_null(wn) as VehicleWheel3D
		if w != null:
			w.wheel_friction_slip = grip_val


func _count_rear_wheels_grounded(veh: VehicleBody3D) -> int:
	var count: int = 0
	for wn in ["WheelRL", "WheelRR"]:
		var w := veh.get_node_or_null(wn) as VehicleWheel3D
		if w != null and w.is_in_contact():
			count += 1
	return count


func _set_rear_wheel_smoke(veh: VehicleBody3D, active: bool) -> void:
	if not is_instance_valid(veh):
		return
	var vf: Node = veh.get_node_or_null("VehicleFeel")
	if vf != null:
		for dn in ["DustL", "DustR"]:
			var p := vf.get_node_or_null(dn) as GPUParticles3D
			if p != null and active:
				p.emitting = true


func _read_steer_input() -> float:
	var v: float = 0.0
	if InputMap.has_action("steer_right") and Input.is_action_pressed("steer_right"):
		v -= 1.0
	elif InputMap.has_action("move_right") and Input.is_action_pressed("move_right"):
		v -= 1.0
	if InputMap.has_action("steer_left") and Input.is_action_pressed("steer_left"):
		v += 1.0
	elif InputMap.has_action("move_left") and Input.is_action_pressed("move_left"):
		v += 1.0
	return clampf(v, -1.0, 1.0)


func _read_throttle_input() -> float:
	var v: float = 0.0
	if (InputMap.has_action("accelerate") and Input.is_action_pressed("accelerate")) or (InputMap.has_action("move_forward") and Input.is_action_pressed("move_forward")):
		v += 1.0
	if (InputMap.has_action("brake_reverse") and Input.is_action_pressed("brake_reverse")) or (InputMap.has_action("move_back") and Input.is_action_pressed("move_back")):
		v -= 1.0
	return v
