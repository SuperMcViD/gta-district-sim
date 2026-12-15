## Drivable Luxury Supercar & Flyable AeroVolt Sky-Roadster (IP-safe flying EV hypercar).
## Zero-jitter CharacterBody3D chassis with smooth road driving + optional Hover-Flight mode [P].
## Controls while seated: W/S Thrust, A/D Steer, Shift Turbo, P Toggle Hover-Flight, Space Climb, I Descend, O Exit.
extends CharacterBody3D

var car_id: String = "aerovolt"
var vehicle_id: String = "aerovolt"
var display_name: String = "AeroVolt Sky-Roadster"
var can_fly: bool = false
var max_road_speed: float = 42.0
var max_fly_speed: float = 54.0

var _occupied: bool = false
var _flying: bool = false
var _player: CharacterBody3D = null
var _yaw: float = 0.0
var _speed: float = 0.0
var _thrusters: Array[MeshInstance3D] = []
var _thruster_light: OmniLight3D = null
var _visual: Node3D = null


func setup(spec: Dictionary, start_yaw: float = 0.0) -> void:
	car_id = str(spec.get("id", "aerovolt"))
	vehicle_id = car_id
	display_name = str(spec.get("name", "AeroVolt Sky-Roadster"))
	can_fly = bool(spec.get("can_fly", false))
	max_road_speed = float(spec.get("speed", 42.0))
	_yaw = start_yaw
	rotation.y = _yaw
	collision_layer = 1
	collision_mask = 1
	add_to_group("exotic_vehicles")

	var col := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(2.15, 1.18, 4.75)
	col.shape = bs
	col.position = Vector3(0.0, 0.72, 0.0)
	add_child(col)

	_build_body(spec)


func _build_body(spec: Dictionary) -> void:
	_visual = Node3D.new()
	add_child(_visual)

	var body_col: Color = spec.get("color", Color(0.92, 0.94, 0.98)) as Color
	var accent_col: Color = spec.get("accent", Color(0.14, 0.92, 1.0)) as Color
	var paint := _mat(body_col, 0.16, 0.62)
	paint.clearcoat_enabled = true
	paint.clearcoat = 1.0
	paint.clearcoat_roughness = 0.08
	var glass := _mat(Color(0.05, 0.07, 0.11), 0.06, 0.75)
	var carbon := _mat(Color(0.08, 0.09, 0.11), 0.42, 0.55)
	var head_m := _mat(Color.WHITE, 0.2, 0.0)
	head_m.emission_enabled = true
	head_m.emission = Color(0.92, 0.96, 1.0)
	head_m.emission_energy_multiplier = 4.2
	var tail_m := _mat(Color(1.0, 0.12, 0.12), 0.2, 0.0)
	tail_m.emission_enabled = true
	tail_m.emission = Color(1.0, 0.14, 0.10)
	tail_m.emission_energy_multiplier = 3.8
	var thrust_m := _mat(accent_col, 0.15, 0.0)
	thrust_m.emission_enabled = true
	thrust_m.emission = accent_col
	thrust_m.emission_energy_multiplier = 5.0

	# Low-slung aerodynamic hypercar silhouette (forward is +Z)
	_add_box(_visual, "Chassis", Vector3(2.08, 0.52, 4.65), Vector3(0.0, 0.54, 0.0), paint)
	_add_box(_visual, "NoseWedge", Vector3(1.94, 0.34, 1.35), Vector3(0.0, 0.46, 1.85), paint, Vector3(0.14, 0.0, 0.0))
	_add_box(_visual, "Cabin", Vector3(1.56, 0.46, 2.05), Vector3(0.0, 0.96, -0.15), glass)
	_add_box(_visual, "Roof", Vector3(1.42, 0.12, 1.30), Vector3(0.0, 1.20, -0.22), paint)
	_add_box(_visual, "Splitter", Vector3(2.12, 0.10, 4.78), Vector3(0.0, 0.28, 0.0), carbon)
	_add_box(_visual, "Spoiler", Vector3(2.04, 0.08, 0.38), Vector3(0.0, 1.02, -2.18), carbon)
	_add_box(_visual, "WingPostL", Vector3(0.08, 0.24, 0.16), Vector3(-0.68, 0.88, -2.12), carbon)
	_add_box(_visual, "WingPostR", Vector3(0.08, 0.24, 0.16), Vector3(0.68, 0.88, -2.12), carbon)
	_add_box(_visual, "HeadLightBar", Vector3(1.82, 0.08, 0.10), Vector3(0.0, 0.58, 2.38), head_m)
	_add_box(_visual, "TailLightBar", Vector3(1.88, 0.10, 0.10), Vector3(0.0, 0.66, -2.33), tail_m)

	# 4 Wheels + 4 Hover Thruster Pods (for flying EV)
	for sx in [-0.98, 0.98]:
		for sz in [-1.42, 1.42]:
			var w := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.36
			cm.bottom_radius = 0.36
			cm.height = 0.28
			cm.radial_segments = 14
			w.mesh = cm
			w.rotation.z = PI * 0.5
			w.position = Vector3(float(sx), 0.36, float(sz))
			w.material_override = carbon
			w.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_visual.add_child(w)

			if can_fly:
				var pod := MeshInstance3D.new()
				var pm := CylinderMesh.new()
				pm.top_radius = 0.24
				pm.bottom_radius = 0.32
				pm.height = 0.14
				pm.radial_segments = 12
				pod.mesh = pm
				pod.position = Vector3(float(sx) * 0.92, 0.22, float(sz))
				pod.material_override = thrust_m
				pod.visible = false
				pod.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				_visual.add_child(pod)
				_thrusters.append(pod)

	if can_fly:
		_thruster_light = OmniLight3D.new()
		_thruster_light.light_color = accent_col
		_thruster_light.omni_range = 10.0
		_thruster_light.light_energy = 3.2
		_thruster_light.shadow_enabled = false
		_thruster_light.position = Vector3(0.0, 0.15, 0.0)
		_thruster_light.visible = false
		_visual.add_child(_thruster_light)


func enter_car(player: CharacterBody3D) -> void:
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
		if can_fly:
			eb.call("notify", "%s: W/S Drive | P = HOVER FLIGHT | Space Climb | I Descend | Shift Turbo | O Exit" % display_name, 4.8)
		else:
			eb.call("notify", "Driving %s — W/S Drive | Shift Turbo | O Exit" % display_name, 3.5)


func exit_car() -> void:
	if not _occupied:
		return
	_occupied = false
	_flying = false
	_set_thrusters(false)
	if is_in_group("player_vehicle"):
		remove_from_group("player_vehicle")
	if is_instance_valid(_player):
		var out_pos: Vector3 = global_position + global_transform.basis.x * 2.5 + Vector3(0.0, 0.5, 0.0)
		_player.set("in_vehicle", false)
		_player.set("current_vehicle", null)
		_player.global_position = out_pos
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


func toggle_flight() -> void:
	if not _occupied or not can_fly:
		return
	_flying = not _flying
	_set_thrusters(_flying)
	if _flying and global_position.y < 2.0:
		velocity.y = 8.0
	var eb: Node = get_node_or_null("/root/EventBus")
	if eb != null:
		eb.call("notify", "%s: %s" % [display_name, "HOVER-FLIGHT ENGAGED! (Space=Up, I=Down, Shift=Boost)" if _flying else "ROAD MODE"], 2.8)


func is_occupied() -> bool:
	return _occupied


func _set_thrusters(on: bool) -> void:
	for t in _thrusters:
		if is_instance_valid(t):
			t.visible = on
	if is_instance_valid(_thruster_light):
		_thruster_light.visible = on


func _physics_process(delta: float) -> void:
	if not _occupied:
		if not is_on_floor():
			velocity.y -= 18.0 * delta
		else:
			velocity.y = 0.0
		velocity.x = move_toward(velocity.x, 0.0, delta * 18.0)
		velocity.z = move_toward(velocity.z, 0.0, delta * 18.0)
		move_and_slide()
		return

	var fwd_in: float = 0.0
	if Input.is_action_pressed("move_forward") or Input.is_action_pressed("accelerate"):
		fwd_in += 1.0
	if Input.is_action_pressed("move_back") or Input.is_action_pressed("brake_reverse"):
		fwd_in -= 1.0
	var steer_in: float = 0.0
	if Input.is_action_pressed("move_left") or Input.is_action_pressed("steer_left"):
		steer_in += 1.0
	if Input.is_action_pressed("move_right") or Input.is_action_pressed("steer_right"):
		steer_in -= 1.0
	var turbo: float = 1.45 if Input.is_action_pressed("sprint") else 1.0

	var turn_rate: float = 2.1 if _flying else (2.3 * clampf(absf(_speed) / 8.0, 0.35, 1.0))
	var turn_sign: float = -1.0 if (not _flying and _speed < -1.0) else 1.0
	_yaw += steer_in * turn_rate * turn_sign * delta
	rotation.y = _yaw

	var fwd: Vector3 = global_transform.basis.z
	var top: float = (max_fly_speed if _flying else max_road_speed) * turbo
	if absf(fwd_in) > 0.01:
		_speed = move_toward(_speed, fwd_in * top, delta * (36.0 if _flying else 28.0) * turbo)
	else:
		_speed = move_toward(_speed, 0.0, delta * (14.0 if _flying else 22.0))

	velocity.x = fwd.x * _speed
	velocity.z = fwd.z * _speed

	if _flying:
		var vert: float = 0.0
		if Input.is_action_pressed("jump") or Input.is_action_pressed("handbrake"):
			vert += 18.0 * turbo
		if InputMap.has_action("flight_descend") and Input.is_action_pressed("flight_descend"):
			vert -= 18.0 * turbo
		velocity.y = lerpf(velocity.y, vert, clampf(delta * 6.0, 0.0, 1.0))
		if global_position.y > 210.0 and velocity.y > 0.0:
			velocity.y = 0.0
		if is_instance_valid(_visual):
			_visual.rotation.z = lerpf(_visual.rotation.z, -steer_in * 0.24, clampf(delta * 6.0, 0.0, 1.0))
			_visual.rotation.x = lerpf(_visual.rotation.x, clampf(fwd_in * 0.08, -0.15, 0.15), clampf(delta * 6.0, 0.0, 1.0))
	else:
		if not is_on_floor():
			velocity.y -= 20.0 * delta
		else:
			velocity.y = 0.0
		if is_instance_valid(_visual):
			_visual.rotation.z = lerpf(_visual.rotation.z, 0.0, clampf(delta * 8.0, 0.0, 1.0))
			_visual.rotation.x = lerpf(_visual.rotation.x, 0.0, clampf(delta * 8.0, 0.0, 1.0))

	move_and_slide()
	if is_instance_valid(_player):
		_player.global_position = global_position + Vector3(0.0, 0.85, 0.0)


func _mat(col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	return m


func _add_box(parent: Node3D, nm: String, sz: Vector3, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> void:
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
