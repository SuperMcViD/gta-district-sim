## Piloteable Watercraft (Jet Skis & Luxury Super-Yachts) and Flyable Private Jet for Iron Bay.
## Clean CharacterBody3D controller: zero jitter, smooth ocean wave bob, wake foam, or runway takeoff!
## Controls: W/S Thrust, A/D Steer, Shift Boost, Space Climb (Jet), I Descend (Jet), O Exit.
extends CharacterBody3D

const WATER_Y: float = -0.52

var craft_kind: String = "jetski"      # "jetski", "yacht", "jet"
var display_name: String = "Bay Jet Ski"
var _occupied: bool = false
var _player: CharacterBody3D = null
var _yaw: float = 0.0
var _speed: float = 0.0
var _bob_t: float = 0.0
var _visual: Node3D = null
var _wake: MeshInstance3D = null
var _home_pos: Vector3 = Vector3.ZERO


func setup(kind: String, title: String, accent: Color, start_yaw: float) -> void:
	craft_kind = kind
	display_name = title
	_yaw = start_yaw
	rotation.y = _yaw
	_home_pos = global_position
	collision_layer = 1
	collision_mask = 1
	add_to_group("bay_craft")

	var col := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	if kind == "yacht":
		bs.size = Vector3(5.4, 3.2, 18.0)
		col.position = Vector3(0.0, 1.6, 0.0)
	elif kind == "jet":
		bs.size = Vector3(9.0, 2.4, 11.5)
		col.position = Vector3(0.0, 1.4, 0.0)
	else:
		bs.size = Vector3(1.2, 0.9, 2.8)
		col.position = Vector3(0.0, 0.45, 0.0)
	col.shape = bs
	add_child(col)

	_visual = Node3D.new()
	add_child(_visual)
	if kind == "yacht":
		_build_yacht_mesh(accent)
	elif kind == "jet":
		_build_jet_mesh(accent)
	else:
		_build_jetski_mesh(accent)


func _build_jetski_mesh(accent: Color) -> void:
	var white := _mat(Color(0.95, 0.96, 0.98), 0.18, 0.25)
	var seat := _mat(Color(0.10, 0.11, 0.13), 0.72, 0.0)
	var neon := _mat(accent, 0.2, 0.0)
	neon.emission_enabled = true
	neon.emission = accent
	neon.emission_energy_multiplier = 2.6
	_add_box(_visual, "Hull", Vector3(1.05, 0.42, 2.65), Vector3(0.0, 0.28, 0.0), white)
	_add_box(_visual, "Stripe", Vector3(1.10, 0.12, 2.35), Vector3(0.0, 0.48, -0.05), neon)
	_add_box(_visual, "Seat", Vector3(0.55, 0.28, 1.25), Vector3(0.0, 0.65, -0.35), seat)
	_add_box(_visual, "Handlebar", Vector3(0.86, 0.08, 0.10), Vector3(0.0, 0.96, 0.55), seat)
	_add_box(_visual, "Stem", Vector3(0.14, 0.46, 0.16), Vector3(0.0, 0.72, 0.62), white, Vector3(-0.32, 0.0, 0.0))
	_wake = _make_wake(Vector3(1.4, 0.06, 3.8), Vector3(0.0, 0.05, -2.4))


func _build_yacht_mesh(accent: Color) -> void:
	var hull := _mat(Color(0.96, 0.97, 0.98), 0.16, 0.22)
	var teak := _mat(Color(0.52, 0.36, 0.20), 0.68, 0.0)
	var glass := _mat(Color(0.06, 0.10, 0.16), 0.06, 0.78)
	var glow := _mat(accent, 0.2, 0.0)
	glow.emission_enabled = true
	glow.emission = accent
	glow.emission_energy_multiplier = 3.2
	_add_box(_visual, "Hull", Vector3(5.2, 1.75, 18.5), Vector3(0.0, 0.95, 0.0), hull)
	_add_box(_visual, "Bow", Vector3(3.4, 1.55, 4.2), Vector3(0.0, 1.05, 10.6), hull)
	_add_box(_visual, "TeakDeck", Vector3(4.8, 0.12, 17.6), Vector3(0.0, 1.88, -0.2), teak)
	_add_box(_visual, "MainSalon", Vector3(4.1, 1.85, 10.5), Vector3(0.0, 2.85, -1.2), hull)
	_add_box(_visual, "SalonGlass", Vector3(4.2, 1.15, 9.2), Vector3(0.0, 2.95, -0.8), glass)
	_add_box(_visual, "Flybridge", Vector3(3.2, 1.25, 6.2), Vector3(0.0, 4.35, -0.4), hull)
	_add_box(_visual, "BridgeGlass", Vector3(3.0, 0.75, 1.6), Vector3(0.0, 4.45, 2.1), glass)
	_add_box(_visual, "UnderLED", Vector3(5.35, 0.14, 16.5), Vector3(0.0, 0.16, 0.0), glow)
	_wake = _make_wake(Vector3(5.2, 0.08, 9.5), Vector3(0.0, 0.08, -12.5))


func _build_jet_mesh(accent: Color) -> void:
	var white := _mat(Color(0.95, 0.96, 0.98), 0.18, 0.45)
	var stripe := _mat(accent, 0.25, 0.55)
	var glass := _mat(Color(0.05, 0.08, 0.14), 0.05, 0.85)
	var metal := _mat(Color(0.24, 0.26, 0.30), 0.35, 0.80)
	_add_box(_visual, "Fuselage", Vector3(1.65, 1.65, 11.2), Vector3(0.0, 1.55, 0.0), white)
	_add_box(_visual, "Nose", Vector3(1.20, 1.15, 2.6), Vector3(0.0, 1.45, 6.4), white)
	_add_box(_visual, "Cockpit", Vector3(1.32, 0.72, 2.1), Vector3(0.0, 2.08, 4.4), glass)
	_add_box(_visual, "Stripe", Vector3(1.72, 0.20, 10.6), Vector3(0.0, 1.55, -0.2), stripe)
	_add_box(_visual, "WingL", Vector3(5.2, 0.18, 2.2), Vector3(-3.2, 1.25, -0.6), white, Vector3(0.0, -0.26, 0.0))
	_add_box(_visual, "WingR", Vector3(5.2, 0.18, 2.2), Vector3(3.2, 1.25, -0.6), white, Vector3(0.0, 0.26, 0.0))
	_add_box(_visual, "TailFin", Vector3(0.18, 2.4, 2.2), Vector3(0.0, 3.15, -4.5), stripe)
	_add_box(_visual, "TailPlane", Vector3(4.2, 0.14, 1.2), Vector3(0.0, 4.15, -4.8), white)
	_add_box(_visual, "EngineL", Vector3(0.62, 0.62, 2.0), Vector3(-1.25, 1.85, -3.5), metal)
	_add_box(_visual, "EngineR", Vector3(0.62, 0.62, 2.0), Vector3(1.25, 1.85, -3.5), metal)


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
		if craft_kind == "jet":
			eb.call("notify", "Piloting %s — W Thrust | Space Takeoff/Climb | I Descend | Shift Boost | O Exit" % display_name, 4.5)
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
		var out_p: Vector3 = Vector3(-99.0, 0.5, -55.0) if craft_kind != "jet" else (global_position + global_transform.basis.x * 5.0 + Vector3(0.0, 0.5, 0.0))
		if craft_kind != "jet" and global_position.x > -125.0:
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
	if craft_kind != "jet":
		var bob: float = sin(_bob_t * 2.2) * (0.09 if craft_kind == "jetski" else 0.05)
		if is_instance_valid(_visual):
			_visual.position.y = bob
	if not _occupied:
		if craft_kind == "jet" and not is_on_floor():
			velocity.y -= 18.0 * delta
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

	if craft_kind == "jet":
		_yaw += steer * 1.45 * delta
		rotation.y = _yaw
		var top: float = 68.0 * boost
		_speed = move_toward(_speed, maxf(0.0, thr * top) if thr >= 0.0 else maxf(-12.0, thr * 15.0), delta * 28.0 * boost)
		var fwd: Vector3 = global_transform.basis.z
		velocity.x = fwd.x * _speed
		velocity.z = fwd.z * _speed
		var vert: float = 0.0
		if Input.is_action_pressed("jump") or Input.is_action_pressed("handbrake"):
			vert = 22.0 if absf(_speed) > 8.0 else 6.0
		elif InputMap.has_action("flight_descend") and Input.is_action_pressed("flight_descend"):
			vert = -20.0
		elif not is_on_floor() and absf(_speed) < 6.0:
			vert = -6.0
		velocity.y = lerpf(velocity.y, vert, clampf(delta * 5.0, 0.0, 1.0))
		if global_position.y > 240.0 and velocity.y > 0.0:
			velocity.y = 0.0
		if is_instance_valid(_visual):
			_visual.rotation.z = lerpf(_visual.rotation.z, -steer * 0.38, clampf(delta * 5.0, 0.0, 1.0))
			_visual.rotation.x = lerpf(_visual.rotation.x, clampf(-velocity.y * 0.015, -0.35, 0.35), clampf(delta * 5.0, 0.0, 1.0))
		move_and_slide()
	else:
		# Ocean watercraft (Jet Ski & Yacht) — stays smoothly on the bay water west of beach!
		var top_w: float = (30.0 if craft_kind == "jetski" else 18.0) * boost
		var turn_w: float = 2.4 if craft_kind == "jetski" else 1.15
		_yaw += steer * turn_w * delta
		rotation.y = _yaw
		_speed = move_toward(_speed, thr * top_w, delta * (24.0 if craft_kind == "jetski" else 12.0))
		var fwd: Vector3 = global_transform.basis.z
		var next_p: Vector3 = global_position + fwd * _speed * delta
		next_p.x = clampf(next_p.x, -460.0, -104.0)
		next_p.z = clampf(next_p.z, -380.0, 360.0)
		next_p.y = WATER_Y
		global_position = next_p
		if is_instance_valid(_visual):
			_visual.rotation.z = lerpf(_visual.rotation.z, -steer * (0.30 if craft_kind == "jetski" else 0.08), clampf(delta * 6.0, 0.0, 1.0))
		if is_instance_valid(_wake):
			_wake.visible = absf(_speed) > 2.0

	if is_instance_valid(_player):
		_player.global_position = global_position + Vector3(0.0, 1.2 if craft_kind != "yacht" else 3.2, 0.0)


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
