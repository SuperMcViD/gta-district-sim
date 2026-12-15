## Piloteable Watercraft (Jet Skis & Luxury Super-Yachts), Aircraft (Executive Jet, Stealth Jet, Tactical Gunship Chopper),
## and Base Land Vehicles (Main Battle Tank, Tactical Humvee, Starbay 6x6 Lunar Rover) for Iron Bay.
## Clean CharacterBody3D controller: zero jitter, smooth flight/VTOL/water/ground driving.
## Controls: W/S Thrust/Drive, A/D Steer, Shift Boost, Space Climb (Air), I Descend (Air), O Exit.
extends CharacterBody3D

const WATER_Y: float = -0.52

var craft_kind: String = "jetski"      # "jetski", "yacht", "jet", "stealth_jet", "chopper", "tank", "humvee", "rover"
var vehicle_id: String = "jetski"
var display_name: String = "Bay Jet Ski"
var _occupied: bool = false
var _player: CharacterBody3D = null
var _yaw: float = 0.0
var _speed: float = 0.0
var _bob_t: float = 0.0
var _visual: Node3D = null
var _wake: MeshInstance3D = null
var _rotor_main: Node3D = null
var _rotor_tail: Node3D = null
var _home_pos: Vector3 = Vector3.ZERO


func setup(kind: String, title: String, accent: Color, start_yaw: float) -> void:
	craft_kind = kind
	vehicle_id = kind
	display_name = title
	_yaw = start_yaw
	rotation.y = _yaw
	_home_pos = global_position
	collision_layer = 1
	collision_mask = 1
	add_to_group("bay_craft")

	var col := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	match kind:
		"yacht":
			bs.size = Vector3(5.4, 3.2, 18.0)
			col.position = Vector3(0.0, 1.6, 0.0)
		"jet", "stealth_jet":
			bs.size = Vector3(9.0, 2.4, 12.0)
			col.position = Vector3(0.0, 1.4, 0.0)
		"chopper":
			bs.size = Vector3(3.4, 3.0, 9.5)
			col.position = Vector3(0.0, 1.5, 0.0)
		"tank":
			bs.size = Vector3(3.9, 2.4, 7.6)
			col.position = Vector3(0.0, 1.25, 0.0)
		"humvee":
			bs.size = Vector3(2.3, 1.9, 4.9)
			col.position = Vector3(0.0, 1.0, 0.0)
		"rover":
			bs.size = Vector3(2.4, 1.8, 4.6)
			col.position = Vector3(0.0, 0.95, 0.0)
		_:
			bs.size = Vector3(1.2, 0.9, 2.8)
			col.position = Vector3(0.0, 0.45, 0.0)
	col.shape = bs
	add_child(col)

	_visual = Node3D.new()
	add_child(_visual)
	match kind:
		"yacht":
			_build_yacht_mesh(accent)
		"jet":
			_build_jet_mesh(accent)
		"stealth_jet":
			_build_stealth_jet_mesh(accent)
		"chopper":
			_build_chopper_mesh(accent)
		"tank":
			_build_tank_mesh(accent)
		"humvee":
			_build_humvee_mesh(accent)
		"rover":
			_build_rover_mesh(accent)
		_:
			_build_jetski_mesh(accent)


func _is_air() -> bool:
	return craft_kind in ["jet", "stealth_jet", "chopper"]


func _is_land() -> bool:
	return craft_kind in ["tank", "humvee", "rover"]


func _build_jetski_mesh(accent: Color) -> void:
	var white := _mat(Color(0.95, 0.96, 0.98), 0.18, 0.25)
	var seat := _mat(Color(0.10, 0.11, 0.13), 0.72, 0.0)
	var neon := _emissive(accent, 2.6)
	_add_box(_visual, "Hull", Vector3(1.05, 0.42, 2.65), Vector3(0.0, 0.28, 0.0), white)
	_add_box(_visual, "Stripe", Vector3(1.16, 0.12, 2.35), Vector3(0.0, 0.48, -0.05), neon)
	_add_box(_visual, "Seat", Vector3(0.55, 0.28, 1.25), Vector3(0.0, 0.65, -0.35), seat)
	_add_box(_visual, "Handlebar", Vector3(0.86, 0.08, 0.10), Vector3(0.0, 0.96, 0.55), seat)
	_add_box(_visual, "Stem", Vector3(0.14, 0.46, 0.16), Vector3(0.0, 0.72, 0.62), white, Vector3(-0.32, 0.0, 0.0))
	_wake = _make_wake(Vector3(1.4, 0.06, 3.8), Vector3(0.0, 0.05, -2.4))


func _build_yacht_mesh(accent: Color) -> void:
	var hull := _mat(Color(0.96, 0.97, 0.98), 0.16, 0.22)
	var teak := _mat(Color(0.52, 0.36, 0.20), 0.68, 0.0)
	var glass := _mat(Color(0.06, 0.10, 0.16), 0.06, 0.78)
	var glow := _emissive(accent, 3.2)
	_add_box(_visual, "Hull", Vector3(5.2, 1.75, 18.5), Vector3(0.0, 0.95, 0.0), hull)
	_add_box(_visual, "Bow", Vector3(3.4, 1.55, 4.2), Vector3(0.0, 1.05, 10.6), hull)
	_add_box(_visual, "TeakDeck", Vector3(4.8, 0.12, 17.6), Vector3(0.0, 1.92, -0.2), teak)
	_add_box(_visual, "MainSalon", Vector3(4.1, 1.85, 10.5), Vector3(0.0, 2.85, -1.2), hull)
	_add_box(_visual, "SalonGlass", Vector3(4.32, 1.15, 9.2), Vector3(0.0, 2.95, -0.8), glass)
	_add_box(_visual, "Flybridge", Vector3(3.2, 1.25, 6.2), Vector3(0.0, 4.35, -0.4), hull)
	_add_box(_visual, "BridgeGlass", Vector3(3.0, 0.75, 1.6), Vector3(0.0, 4.45, 2.2), glass)
	_add_box(_visual, "UnderLED", Vector3(5.45, 0.14, 16.5), Vector3(0.0, 0.16, 0.0), glow)
	_wake = _make_wake(Vector3(5.2, 0.08, 9.5), Vector3(0.0, 0.08, -12.5))


func _build_jet_mesh(accent: Color) -> void:
	var white := _mat(Color(0.95, 0.96, 0.98), 0.18, 0.45)
	var stripe := _mat(accent, 0.25, 0.55)
	var glass := _mat(Color(0.05, 0.08, 0.14), 0.05, 0.85)
	var metal := _mat(Color(0.24, 0.26, 0.30), 0.35, 0.80)
	_add_box(_visual, "Fuselage", Vector3(1.65, 1.65, 11.2), Vector3(0.0, 1.55, 0.0), white)
	_add_box(_visual, "Nose", Vector3(1.20, 1.15, 2.6), Vector3(0.0, 1.45, 6.4), white)
	_add_box(_visual, "Cockpit", Vector3(1.32, 0.72, 2.1), Vector3(0.0, 2.12, 4.4), glass)
	_add_box(_visual, "Stripe", Vector3(1.80, 0.20, 10.6), Vector3(0.0, 1.55, -0.2), stripe)
	_add_box(_visual, "WingL", Vector3(5.2, 0.18, 2.2), Vector3(-3.2, 1.25, -0.6), white, Vector3(0.0, -0.26, 0.0))
	_add_box(_visual, "WingR", Vector3(5.2, 0.18, 2.2), Vector3(3.2, 1.25, -0.6), white, Vector3(0.0, 0.26, 0.0))
	_add_box(_visual, "TailFin", Vector3(0.18, 2.4, 2.2), Vector3(0.0, 3.15, -4.5), stripe)
	_add_box(_visual, "TailPlane", Vector3(4.2, 0.14, 1.2), Vector3(0.0, 4.15, -4.8), white)
	_add_box(_visual, "EngineL", Vector3(0.62, 0.62, 2.0), Vector3(-1.25, 1.85, -3.5), metal)
	_add_box(_visual, "EngineR", Vector3(0.62, 0.62, 2.0), Vector3(1.25, 1.85, -3.5), metal)


func _build_stealth_jet_mesh(accent: Color) -> void:
	var slate := _mat(Color(0.18, 0.20, 0.23), 0.58, 0.42)
	var dark := _mat(Color(0.10, 0.11, 0.13), 0.48, 0.65)
	var canopy := _mat(Color(0.85, 0.64, 0.18), 0.08, 0.85)
	var burner := _emissive(accent, 4.8)
	_add_box(_visual, "Body", Vector3(2.4, 0.95, 13.8), Vector3(0.0, 1.35, 0.0), slate)
	_add_box(_visual, "NoseCone", Vector3(1.25, 0.68, 3.4), Vector3(0.0, 1.30, 7.8), dark)
	_add_box(_visual, "Canopy", Vector3(1.12, 0.68, 3.1), Vector3(0.0, 1.96, 3.2), canopy)
	_add_box(_visual, "DeltaWingL", Vector3(5.6, 0.16, 4.8), Vector3(-3.6, 1.24, -1.2), slate, Vector3(0.0, -0.42, 0.0))
	_add_box(_visual, "DeltaWingR", Vector3(5.6, 0.16, 4.8), Vector3(3.6, 1.24, -1.2), slate, Vector3(0.0, 0.42, 0.0))
	_add_box(_visual, "CantedTailL", Vector3(0.18, 2.2, 2.5), Vector3(-1.35, 2.55, -5.2), dark, Vector3(0.0, 0.0, 0.36))
	_add_box(_visual, "CantedTailR", Vector3(0.18, 2.2, 2.5), Vector3(1.35, 2.55, -5.2), dark, Vector3(0.0, 0.0, -0.36))
	_add_box(_visual, "BurnerL", Vector3(0.65, 0.42, 0.5), Vector3(-0.68, 1.32, -7.0), burner)
	_add_box(_visual, "BurnerR", Vector3(0.65, 0.42, 0.5), Vector3(0.68, 1.32, -7.0), burner)
	# Landing gear struts
	for gx in [-1.5, 1.5]:
		_add_box(_visual, "Gear", Vector3(0.22, 0.9, 0.22), Vector3(float(gx), 0.45, -1.0), dark)
	_add_box(_visual, "NoseGear", Vector3(0.20, 0.9, 0.20), Vector3(0.0, 0.45, 4.5), dark)


func _build_chopper_mesh(accent: Color) -> void:
	var olive := _mat(Color(0.20, 0.24, 0.18), 0.68, 0.22)
	var dark := _mat(Color(0.10, 0.11, 0.12), 0.45, 0.65)
	var glass := _mat(Color(0.08, 0.14, 0.20), 0.08, 0.78)
	var nav := _emissive(accent, 3.6)
	_add_box(_visual, "Cabin", Vector3(2.2, 1.75, 5.4), Vector3(0.0, 1.55, 0.6), olive)
	_add_box(_visual, "CockpitGlass", Vector3(1.95, 1.05, 1.8), Vector3(0.0, 1.78, 3.0), glass, Vector3(0.26, 0.0, 0.0))
	_add_box(_visual, "TailBoom", Vector3(0.55, 0.62, 5.4), Vector3(0.0, 1.85, -4.4), olive)
	_add_box(_visual, "TailFin", Vector3(0.18, 1.7, 1.1), Vector3(0.0, 2.35, -6.9), olive)
	_add_box(_visual, "StubWing", Vector3(4.8, 0.22, 0.95), Vector3(0.0, 1.35, 0.4), dark)
	_add_box(_visual, "RocketPodL", Vector3(0.45, 0.45, 1.5), Vector3(-2.1, 1.15, 0.5), dark)
	_add_box(_visual, "RocketPodR", Vector3(0.45, 0.45, 1.5), Vector3(2.1, 1.15, 0.5), dark)
	_add_box(_visual, "SkidL", Vector3(0.14, 0.14, 4.6), Vector3(-1.15, 0.12, 0.5), dark)
	_add_box(_visual, "SkidR", Vector3(0.14, 0.14, 4.6), Vector3(1.15, 0.12, 0.5), dark)
	_add_box(_visual, "Mast", Vector3(0.32, 0.95, 0.32), Vector3(0.0, 2.85, 0.5), dark)
	_add_box(_visual, "NavBeacon", Vector3(0.24, 0.24, 0.24), Vector3(0.0, 3.3, -6.9), nav)
	_rotor_main = Node3D.new()
	_rotor_main.position = Vector3(0.0, 3.32, 0.5)
	_visual.add_child(_rotor_main)
	_add_box(_rotor_main, "BladeA", Vector3(10.8, 0.06, 0.32), Vector3.ZERO, dark)
	_add_box(_rotor_main, "BladeB", Vector3(0.32, 0.06, 10.8), Vector3.ZERO, dark)
	_rotor_tail = Node3D.new()
	_rotor_tail.position = Vector3(0.28, 2.45, -6.95)
	_visual.add_child(_rotor_tail)
	_add_box(_rotor_tail, "TBlade", Vector3(0.06, 1.9, 0.18), Vector3.ZERO, dark)


func _build_tank_mesh(accent: Color) -> void:
	var armor := _mat(Color(0.24, 0.29, 0.20), 0.72, 0.20)
	var steel := _mat(Color(0.15, 0.16, 0.18), 0.48, 0.70)
	var light_m := _emissive(accent, 3.2)
	_add_box(_visual, "Hull", Vector3(3.4, 1.15, 6.8), Vector3(0.0, 0.98, 0.0), armor)
	_add_box(_visual, "TrackL", Vector3(0.72, 0.95, 7.2), Vector3(-1.75, 0.48, 0.0), steel)
	_add_box(_visual, "TrackR", Vector3(0.72, 0.95, 7.2), Vector3(1.75, 0.48, 0.0), steel)
	_add_box(_visual, "Turret", Vector3(2.6, 0.98, 3.6), Vector3(0.0, 2.02, -0.2), armor)
	_add_box(_visual, "Hatch", Vector3(0.9, 0.25, 0.9), Vector3(-0.45, 2.62, -0.6), steel)
	_add_box(_visual, "Cannon", Vector3(0.28, 0.28, 5.4), Vector3(0.0, 2.08, 3.9), steel)
	_add_box(_visual, "MuzzleBrake", Vector3(0.42, 0.42, 0.55), Vector3(0.0, 2.08, 6.5), steel)
	_add_box(_visual, "HeadLampL", Vector3(0.32, 0.22, 0.12), Vector3(-1.15, 1.25, 3.46), light_m)
	_add_box(_visual, "HeadLampR", Vector3(0.32, 0.22, 0.12), Vector3(1.15, 1.25, 3.46), light_m)


func _build_humvee_mesh(accent: Color) -> void:
	var olive := _mat(Color(0.28, 0.32, 0.22), 0.74, 0.12)
	var dark := _mat(Color(0.11, 0.12, 0.13), 0.60, 0.40)
	var glass := _mat(Color(0.08, 0.12, 0.16), 0.10, 0.65)
	var lamp := _emissive(accent, 3.4)
	_add_box(_visual, "Chassis", Vector3(2.15, 0.85, 4.7), Vector3(0.0, 0.82, 0.0), olive)
	_add_box(_visual, "Cab", Vector3(2.05, 0.78, 2.55), Vector3(0.0, 1.60, -0.35), olive)
	_add_box(_visual, "Windshield", Vector3(1.86, 0.54, 0.16), Vector3(0.0, 1.58, 0.98), glass)
	_add_box(_visual, "RoofRack", Vector3(1.9, 0.12, 2.2), Vector3(0.0, 2.06, -0.35), dark)
	_add_box(_visual, "HeadLightBar", Vector3(1.6, 0.16, 0.16), Vector3(0.0, 1.02, 2.40), lamp)
	for wx in [-1.05, 1.05]:
		for wz in [-1.45, 1.45]:
			_add_box(_visual, "Wheel", Vector3(0.42, 0.88, 0.88), Vector3(float(wx), 0.44, float(wz)), dark)


func _build_rover_mesh(accent: Color) -> void:
	var white := _mat(Color(0.93, 0.95, 0.98), 0.22, 0.35)
	var gold := _mat(Color(0.88, 0.68, 0.18), 0.18, 0.88)
	var dark := _mat(Color(0.12, 0.14, 0.18), 0.55, 0.55)
	var glass := _mat(Color(0.10, 0.24, 0.36), 0.06, 0.80)
	var glow := _emissive(accent, 3.8)
	_add_box(_visual, "Hull", Vector3(2.1, 0.82, 4.4), Vector3(0.0, 0.88, 0.0), white)
	_add_box(_visual, "GoldFoil", Vector3(1.9, 0.55, 1.4), Vector3(0.0, 1.48, -1.25), gold)
	_add_box(_visual, "VisorCab", Vector3(1.95, 0.72, 1.9), Vector3(0.0, 1.52, 0.75), glass)
	_add_box(_visual, "LightBar", Vector3(1.85, 0.14, 0.16), Vector3(0.0, 1.15, 2.25), glow)
	_add_box(_visual, "CommsDish", Vector3(0.95, 0.12, 0.95), Vector3(0.0, 2.08, -1.3), white, Vector3(0.4, 0.0, 0.0))
	for wx in [-1.15, 1.15]:
		for wz in [-1.55, 0.0, 1.55]:
			_add_box(_visual, "RoverWheel", Vector3(0.38, 0.82, 0.82), Vector3(float(wx), 0.41, float(wz)), dark)


func _make_wake(sz: Vector3, pos: Vector3) -> MeshInstance3D:
	var wm := _mat(Color(0.85, 0.95, 1.0, 0.55), 0.3, 0.0)
	wm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = wm
	mi.position = pos
	mi.visible = false
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_visual.add_child(mi)
	return mi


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
		if _is_air():
			eb.call("notify", "Piloting %s — W Thrust | Space Takeoff/Climb | I Descend | Shift Boost | O Exit" % display_name, 4.5)
		elif _is_land():
			eb.call("notify", "Driving %s — W/S Throttle | A/D Steer | Shift Turbo | O Exit" % display_name, 3.8)
		else:
			eb.call("notify", "Piloting %s — W/S Throttle | A/D Steer | Shift Boost | O Dismount" % display_name, 3.8)


func dismount() -> void:
	if not _occupied:
		return
	_occupied = false
	if is_instance_valid(_wake):
		_wake.visible = false
	if is_in_group("player_vehicle"):
		remove_from_group("player_vehicle")
	if is_instance_valid(_player):
		var out_p: Vector3
		if _is_air() or _is_land():
			var side_d: float = 4.6 if _is_air() else 3.2
			out_p = global_position + global_transform.basis.x * side_d + Vector3(0.0, 0.5, 0.0)
		else:
			out_p = Vector3(-99.0, 0.5, -55.0)
			if global_position.x > -125.0:
				out_p = Vector3(maxf(global_position.x + 3.0, -104.0), 0.5, global_position.z)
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
	_bob_t += delta
	if is_instance_valid(_rotor_main):
		var rspd: float = 18.0 if _occupied else 3.5
		_rotor_main.rotation.y += delta * rspd
	if is_instance_valid(_rotor_tail):
		_rotor_tail.rotation.x += delta * (24.0 if _occupied else 5.0)

	if not _is_air() and not _is_land():
		var bob: float = sin(_bob_t * 2.2) * (0.09 if craft_kind == "jetski" else 0.05)
		if is_instance_valid(_visual):
			_visual.position.y = bob

	if not _occupied:
		if (_is_air() or _is_land()) and not is_on_floor():
			velocity.y -= 18.0 * delta
			velocity.x = move_toward(velocity.x, 0.0, delta * 12.0)
			velocity.z = move_toward(velocity.z, 0.0, delta * 12.0)
			move_and_slide()
		return

	var thr: float = 0.0
	if Input.is_action_pressed("move_forward") or Input.is_action_pressed("accelerate"):
		thr += 1.0
	if Input.is_action_pressed("move_back") or Input.is_action_pressed("brake_reverse"):
		thr -= 1.0
	var steer: float = 0.0
	if Input.is_action_pressed("move_left") or Input.is_action_pressed("steer_left"):
		steer += 1.0
	if Input.is_action_pressed("move_right") or Input.is_action_pressed("steer_right"):
		steer -= 1.0
	var boost: float = 1.5 if Input.is_action_pressed("sprint") else 1.0

	if _is_air():
		var turn_r: float = 1.75 if craft_kind == "chopper" else 1.55
		_yaw += steer * turn_r * delta
		rotation.y = _yaw
		var top: float = (82.0 if craft_kind == "stealth_jet" else (44.0 if craft_kind == "chopper" else 68.0)) * boost
		var min_rev: float = -18.0 if craft_kind == "chopper" else -12.0
		_speed = move_toward(_speed, thr * top if thr >= 0.0 else maxf(min_rev, thr * 20.0), delta * 32.0 * boost)
		var fwd: Vector3 = global_transform.basis.z
		velocity.x = fwd.x * _speed
		velocity.z = fwd.z * _speed
		var vert: float = 0.0
		if Input.is_action_pressed("jump") or Input.is_action_pressed("handbrake"):
			vert = 18.0 if craft_kind == "chopper" else (24.0 if absf(_speed) > 8.0 else 7.0)
		elif InputMap.has_action("flight_descend") and Input.is_action_pressed("flight_descend"):
			vert = -20.0
		elif craft_kind != "chopper" and not is_on_floor() and absf(_speed) < 6.0:
			vert = -6.0
		velocity.y = lerpf(velocity.y, vert, clampf(delta * 5.0, 0.0, 1.0))
		if global_position.y > 240.0 and velocity.y > 0.0:
			velocity.y = 0.0
		if is_instance_valid(_visual):
			_visual.rotation.z = lerpf(_visual.rotation.z, -steer * 0.36, clampf(delta * 5.0, 0.0, 1.0))
			var pitch_t: float = clampf(-velocity.y * 0.015, -0.35, 0.35) if craft_kind != "chopper" else clampf(thr * 0.16, -0.20, 0.20)
			_visual.rotation.x = lerpf(_visual.rotation.x, pitch_t, clampf(delta * 5.0, 0.0, 1.0))
		move_and_slide()
	elif _is_land():
		var top_l: float = (22.0 if craft_kind == "tank" else (34.0 if craft_kind == "humvee" else 38.0)) * boost
		var turn_l: float = 1.45 if craft_kind == "tank" else 2.15
		_yaw += steer * turn_l * delta
		rotation.y = _yaw
		_speed = move_toward(_speed, thr * top_l, delta * (20.0 if craft_kind == "tank" else 30.0) * boost)
		var fwd: Vector3 = global_transform.basis.z
		velocity.x = fwd.x * _speed
		velocity.z = fwd.z * _speed
		velocity.y = 0.0 if is_on_floor() else (velocity.y - 22.0 * delta)
		move_and_slide()
	else:
		# Ocean watercraft (Jet Ski & Yacht)
		var top_w: float = (30.0 if craft_kind == "jetski" else 18.0) * boost
		var turn_w: float = 2.4 if craft_kind == "jetski" else 1.15
		_yaw += steer * turn_w * delta
		rotation.y = _yaw
		_speed = move_toward(_speed, thr * top_w, delta * (24.0 if craft_kind == "jetski" else 12.0))
		var fwd: Vector3 = global_transform.basis.z
		var next_p: Vector3 = global_position + fwd * _speed * delta
		next_p.x = clampf(next_p.x, -1240.0, 1240.0)
		next_p.z = clampf(next_p.z, -1240.0, 1240.0)
		next_p.y = WATER_Y
		global_position = next_p
		if is_instance_valid(_visual):
			_visual.rotation.z = lerpf(_visual.rotation.z, -steer * (0.30 if craft_kind == "jetski" else 0.08), clampf(delta * 6.0, 0.0, 1.0))
		if is_instance_valid(_wake):
			_wake.visible = absf(_speed) > 2.0

	if is_instance_valid(_player):
		var seat_y: float = 3.2 if craft_kind == "yacht" else (2.0 if craft_kind == "tank" else 1.3)
		_player.global_position = global_position + Vector3(0.0, seat_y, 0.0)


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
