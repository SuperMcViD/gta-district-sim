## Race Car (GT3 Drift) & Superbike Motorcycle Controller with separated Simulation & Visual layers.
## Driven by RaceVehicleTuning Resource: Space = Handbrake Drift (Cars), Shift = Turbo Boost / Wheelie (Bikes), O = Exit.
extends CharacterBody3D

const TuningScript = preload("res://modules/bay_motorsport/race_vehicle_tuning.gd")

@export var tuning: Resource = null

var craft_kind: String = "racecar"     # "racecar" | "motorcycle"
var vehicle_id: String = "racecar"
var display_name: String = "Apex GT-R"
var max_road_speed: float = 52.0

# Pure simulation state (decoupled from visual mesh updates per GTA7 pattern)
var _occupied: bool = false
var _player: CharacterBody3D = null
var _sim_yaw: float = 0.0
var _sim_vel_xz := Vector2.ZERO
var _sim_steer: float = 0.0
var _sim_drifting: bool = false
var _sim_accel_g: float = 0.0
var _vehicle_hp: float = 100.0
var _weather_mod: Node = null
var _weather_checked: bool = false

# Visual layer references
var _visual: Node3D = null
var _drift_sparks: MeshInstance3D = null
var _vis_lean: float = 0.0
var _vis_pitch: float = 0.0


func setup(kind: String, title: String, body_col: Color, accent_col: Color, start_yaw: float) -> void:
	craft_kind = kind
	display_name = title
	_sim_yaw = start_yaw
	rotation.y = start_yaw
	if tuning == null:
		tuning = TuningScript.new()
		if kind == "motorcycle":
			tuning.set("max_speed_mps", 56.0)
			tuning.set("accel_rate", 40.0)
			tuning.set("steer_rate_rad", 2.85)
			tuning.set("lateral_grip", 12.5)
			tuning.set("handbrake_drift_grip", 4.2)
		else:
			tuning.set("max_speed_mps", 54.0)
	max_road_speed = float(tuning.get("max_speed_mps"))
	collision_layer = 1
	collision_mask = 1
	add_to_group("race_vehicles")

	var col := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	if kind == "motorcycle":
		bs.size = Vector3(0.85, 1.15, 2.35)
		col.position = Vector3(0.0, 0.60, 0.0)
	else:
		bs.size = Vector3(2.10, 1.12, 4.65)
		col.position = Vector3(0.0, 0.65, 0.0)
	col.shape = bs
	add_child(col)

	_visual = Node3D.new()
	add_child(_visual)
	if kind == "motorcycle":
		_build_bike_mesh(body_col, accent_col)
	else:
		_build_racecar_mesh(body_col, accent_col)


func _build_racecar_mesh(body_col: Color, accent_col: Color) -> void:
	var paint := _mat(body_col, 0.14, 0.58)
	paint.clearcoat_enabled = true
	paint.clearcoat = 1.0
	var stripe := _mat(accent_col, 0.18, 0.50)
	var carbon := _mat(Color(0.08, 0.09, 0.11), 0.45, 0.55)
	var glass := _mat(Color(0.05, 0.07, 0.12), 0.05, 0.80)
	var head := _emissive(Color(0.96, 0.98, 1.0), 4.0)
	var tail := _emissive(Color(1.0, 0.12, 0.10), 3.8)
	_add_box(_visual, "Chassis", Vector3(2.06, 0.48, 4.55), Vector3(0.0, 0.48, 0.0), paint)
	_add_box(_visual, "RaceStripe", Vector3(0.42, 0.50, 4.58), Vector3(0.0, 0.49, 0.0), stripe)
	_add_box(_visual, "Cabin", Vector3(1.52, 0.44, 1.95), Vector3(0.0, 0.90, -0.15), glass)
	_add_box(_visual, "Roof", Vector3(1.40, 0.10, 1.25), Vector3(0.0, 1.14, -0.22), paint)
	_add_box(_visual, "Splitter", Vector3(2.14, 0.10, 4.72), Vector3(0.0, 0.24, 0.0), carbon)
	_add_box(_visual, "GTWing", Vector3(2.16, 0.08, 0.44), Vector3(0.0, 1.12, -2.14), carbon)
	_add_box(_visual, "HeadLight", Vector3(1.80, 0.10, 0.10), Vector3(0.0, 0.52, 2.30), head)
	_add_box(_visual, "TailLight", Vector3(1.84, 0.10, 0.10), Vector3(0.0, 0.58, -2.28), tail)
	for sx in [-0.96, 0.96]:
		for sz in [-1.38, 1.38]:
			_add_wheel(_visual, Vector3(float(sx), 0.34, float(sz)), 0.34, 0.28, carbon)
	_drift_sparks = _add_box_ret(_visual, "DriftGlow", Vector3(1.9, 0.08, 0.65), Vector3(0.0, 0.12, -1.75), _emissive(Color(1.0, 0.58, 0.14), 4.5))
	_drift_sparks.visible = false


func _build_bike_mesh(body_col: Color, accent_col: Color) -> void:
	var paint := _mat(body_col, 0.16, 0.62)
	paint.clearcoat_enabled = true
	paint.clearcoat = 1.0
	var dark := _mat(Color(0.10, 0.11, 0.13), 0.48, 0.55)
	var accent := _emissive(accent_col, 2.8)
	var head := _emissive(Color(0.95, 0.98, 1.0), 4.6)
	_add_box(_visual, "Fairing", Vector3(0.46, 0.56, 1.62), Vector3(0.0, 0.72, 0.15), paint)
	_add_box(_visual, "Tank", Vector3(0.44, 0.28, 0.65), Vector3(0.0, 0.98, 0.18), paint)
	_add_box(_visual, "Seat", Vector3(0.34, 0.14, 0.72), Vector3(0.0, 0.86, -0.42), dark)
	_add_box(_visual, "WindScreen", Vector3(0.36, 0.34, 0.26), Vector3(0.0, 1.12, 0.72), _mat(Color(0.06, 0.10, 0.16), 0.08, 0.7), Vector3(-0.55, 0.0, 0.0))
	_add_box(_visual, "HandleBar", Vector3(0.76, 0.06, 0.08), Vector3(0.0, 1.06, 0.62), dark)
	_add_box(_visual, "NeonTrim", Vector3(0.50, 0.08, 1.25), Vector3(0.0, 0.66, 0.05), accent)
	_add_box(_visual, "HeadLamp", Vector3(0.24, 0.14, 0.10), Vector3(0.0, 0.88, 0.98), head)
	_add_wheel(_visual, Vector3(0.0, 0.34, 0.82), 0.34, 0.16, dark)
	_add_wheel(_visual, Vector3(0.0, 0.34, -0.82), 0.34, 0.20, dark)


func board(player: CharacterBody3D) -> void:
	if _occupied or not is_instance_valid(player):
		return
	_occupied = true
	_player = player
	_player.set("in_vehicle", true)
	_player.set("current_vehicle", self)
	var hero: Node3D = _player.get_node_or_null("IronBayHeroVisual") as Node3D
	if hero != null:
		hero.visible = false
	var bc: CollisionShape3D = _player.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if bc != null:
		bc.disabled = true
	add_to_group("player_vehicle")
	var eb: Node = get_node_or_null("/root/EventBus")
	if eb != null:
		eb.emit_signal("player_entered_vehicle", self)
		if craft_kind == "motorcycle":
			eb.call("notify", "Riding %s — W/S Throttle | A/D Lean | Shift Turbo Wheelie | O Dismount" % display_name, 3.8)
		else:
			eb.call("notify", "Driving %s — W/S Throttle | Space Handbrake Drift | Shift Nitro | O Exit" % display_name, 3.8)


func dismount() -> void:
	if not _occupied:
		return
	_occupied = false
	_sim_drifting = false
	if is_in_group("player_vehicle"):
		remove_from_group("player_vehicle")
	if is_instance_valid(_player):
		var out_p: Vector3 = global_position + global_transform.basis.x * 2.2 + Vector3(0.0, 0.5, 0.0)
		_player.set("in_vehicle", false)
		_player.set("current_vehicle", null)
		_player.global_position = out_p
		_player.velocity = Vector3.ZERO
		_player.reset_physics_interpolation()
		var hero: Node3D = _player.get_node_or_null("IronBayHeroVisual") as Node3D
		if hero != null:
			hero.visible = true
		var bc: CollisionShape3D = _player.get_node_or_null("CollisionShape3D") as CollisionShape3D
		if bc != null:
			bc.disabled = false
	var eb: Node = get_node_or_null("/root/EventBus")
	if eb != null:
		eb.emit_signal("player_exited_vehicle", self)
	_player = null


func is_occupied() -> bool:
	return _occupied


func _physics_process(delta: float) -> void:
	_sim_step(delta)
	_sync_visuals(delta)


## Pure deterministic simulation step (lateral friction curve, handbrake drift slip, counter-steer damping).
func _sim_step(delta: float) -> void:
	if not _occupied:
		_sim_vel_xz = _sim_vel_xz.move_toward(Vector2.ZERO, delta * 24.0)
		velocity.x = _sim_vel_xz.x
		velocity.z = _sim_vel_xz.y
		velocity.y = 0.0 if is_on_floor() else (velocity.y - 20.0 * delta)
		move_and_slide()
		return

	var thr: float = 0.0
	if Input.is_action_pressed("move_forward") or Input.is_action_pressed("accelerate"):
		thr += 1.0
	if Input.is_action_pressed("move_back") or Input.is_action_pressed("brake_reverse"):
		thr -= 1.0
	var steer_in: float = 0.0
	if Input.is_action_pressed("move_left") or Input.is_action_pressed("steer_left"):
		steer_in += 1.0
	if Input.is_action_pressed("move_right") or Input.is_action_pressed("steer_right"):
		steer_in -= 1.0
	var turbo: float = float(tuning.get("turbo_multiplier")) if Input.is_action_pressed("sprint") else 1.0
	var handbrake: bool = Input.is_action_pressed("handbrake") or Input.is_action_pressed("jump")

	var fwd3: Vector3 = global_transform.basis.z
	var right3: Vector3 = global_transform.basis.x
	var fwd2 := Vector2(fwd3.x, fwd3.z).normalized()
	var right2 := Vector2(right3.x, right3.z).normalized()

	var v_fwd: float = _sim_vel_xz.dot(fwd2)
	var v_lat: float = _sim_vel_xz.dot(right2)

	# Steering + counter-steer damping + GTA7 non-inverting drift reverse guard
	_sim_steer = move_toward(_sim_steer, steer_in, delta * float(tuning.get("counter_steer_damping")))
	var speed_factor: float = clampf(absf(v_fwd) / 7.5, 0.25, 1.0)
	var turn_sign: float = -1.0 if (v_fwd < -0.5 and not handbrake) else 1.0
	var drift_boost: float = 1.28 if (handbrake and absf(v_fwd) > 10.0) else 1.0
	_sim_yaw += _sim_steer * float(tuning.get("steer_rate_rad")) * speed_factor * drift_boost * turn_sign * delta
	rotation.y = _sim_yaw

	# Recompute basis after yaw update
	fwd3 = global_transform.basis.z
	right3 = global_transform.basis.x
	fwd2 = Vector2(fwd3.x, fwd3.z).normalized()
	right2 = Vector2(right3.x, right3.z).normalized()

	var top_spd: float = max_road_speed * turbo
	var prev_fwd: float = v_fwd
	var air_k: float = float(tuning.get("air_drag"))
	var roll_k: float = float(tuning.get("rolling_drag"))
	var hb_k: float = float(tuning.get("handbrake_drag"))
	if thr > 0.0:
		v_fwd += float(tuning.get("accel_rate")) * turbo * delta
	elif thr < 0.0:
		if v_fwd > 1.0:
			v_fwd = maxf(0.0, v_fwd - float(tuning.get("brake_rate")) * delta)
		else:
			v_fwd = maxf(-top_spd * 0.35, v_fwd - float(tuning.get("accel_rate")) * 0.65 * delta)
	else:
		v_fwd = move_toward(v_fwd, 0.0, roll_k * delta)
	# Quadratic aerodynamic drag + optional handbrake longitudinal bleed
	v_fwd -= air_k * v_fwd * absf(v_fwd) * delta
	if handbrake:
		v_fwd = move_toward(v_fwd, 0.0, hb_k * delta)
	v_fwd = clampf(v_fwd, -top_spd * 0.35, top_spd)
	_sim_accel_g = (v_fwd - prev_fwd) / maxf(delta, 0.001)

	# GTA7 frame-rate-independent exponential lateral grip decay * OpenCity wet-road grip multiplier
	var grip_base: float = float(tuning.get("handbrake_drift_grip")) if handbrake else float(tuning.get("lateral_grip"))
	var grip: float = grip_base * _get_weather_grip_mult()
	v_lat *= exp(-grip * delta)
	_sim_drifting = (handbrake or grip_base * _get_weather_grip_mult() < 6.5) and absf(v_fwd) > 12.0 and absf(v_lat) > 2.2

	var pre_vel_xz: Vector2 = fwd2 * v_fwd + right2 * v_lat
	_sim_vel_xz = pre_vel_xz
	velocity.x = _sim_vel_xz.x
	velocity.z = _sim_vel_xz.y
	velocity.y = 0.0 if is_on_floor() else (velocity.y - 22.0 * delta)
	move_and_slide()
	_sim_vel_xz = Vector2(velocity.x, velocity.z)
	# GTA7 saturated crash impact damage (> 12 m/s free threshold, capped at 30% per hit)
	var impact_dv: float = (pre_vel_xz - _sim_vel_xz).length()
	var free_thresh: float = float(tuning.get("impact_free_speed"))
	if impact_dv > free_thresh:
		var dmg: float = minf(float(tuning.get("impact_max_damage")), (impact_dv - free_thresh) * 1.45)
		_vehicle_hp = maxf(10.0, _vehicle_hp - dmg)
		var eb_hit: Node = get_node_or_null("/root/EventBus")
		if eb_hit != null and eb_hit.has_method("notify"):
			eb_hit.call("notify", "%s impact! Chassis %.0f%% (visit Iron Bay Customs to repair)" % [display_name, _vehicle_hp], 2.2)
	if is_instance_valid(_player):
		_player.global_position = global_position + Vector3(0.0, 0.85, 0.0)


func repair_chassis() -> void:
	_vehicle_hp = 100.0


func _get_weather_grip_mult() -> float:
	if not _weather_checked:
		_weather_checked = true
		var reg: Node = get_node_or_null("/root/ModuleRegistry")
		if reg != null and reg.has_method("get_module"):
			_weather_mod = reg.call("get_module", "bay_weather") as Node
	if is_instance_valid(_weather_mod) and _weather_mod.has_method("get_road_grip_multiplier"):
		return clampf(float(_weather_mod.call("get_road_grip_multiplier")), 0.45, 1.0)
	return 1.0


## Pure rendering layer sync (bike banking lean, suspension squat/dive, drift sparks).
func _sync_visuals(delta: float) -> void:
	if not is_instance_valid(_visual):
		return
	var target_lean: float = 0.0
	if craft_kind == "motorcycle":
		target_lean = -_sim_steer * deg_to_rad(float(tuning.get("max_bike_lean_deg"))) * clampf(_sim_vel_xz.length() / 16.0, 0.0, 1.0)
	else:
		target_lean = _sim_steer * deg_to_rad(4.5) * clampf(_sim_vel_xz.length() / 22.0, 0.0, 1.0)
	var target_pitch: float = clampf(-_sim_accel_g * 0.0035, -0.22, 0.14)
	if craft_kind == "motorcycle" and Input.is_action_pressed("sprint") and _sim_vel_xz.length() > 14.0 and _occupied:
		target_pitch = -0.22
	_vis_lean = lerpf(_vis_lean, target_lean, clampf(delta * 9.0, 0.0, 1.0))
	_vis_pitch = lerpf(_vis_pitch, target_pitch, clampf(delta * 8.0, 0.0, 1.0))
	_visual.rotation.z = _vis_lean
	_visual.rotation.x = _vis_pitch
	if is_instance_valid(_drift_sparks):
		_drift_sparks.visible = _sim_drifting


func _mat(col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	return m


func _emissive(col: Color, energy: float) -> StandardMaterial3D:
	var m := _mat(col, 0.2, 0.0)
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	return m


func _add_box(parent: Node3D, nm: String, sz: Vector3, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> void:
	_add_box_ret(parent, nm, sz, pos, mat, rot)


func _add_box_ret(parent: Node3D, nm: String, sz: Vector3, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = nm
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _add_wheel(parent: Node3D, pos: Vector3, radius: float, width: float, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = width
	cm.radial_segments = 14
	mi.mesh = cm
	mi.rotation.z = PI * 0.5
	mi.position = pos
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
