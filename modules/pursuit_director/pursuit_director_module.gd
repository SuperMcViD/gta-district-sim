extends ActivityModule
class_name PursuitDirectorModule

## Active Pursuit Escalation & Escape Bounty for Iron Bay:
## - Pre-allocates 2 zero-churn pursuit interceptors (8GB RAM / 60 FPS safe).
## - Activates when WantedController heat/stars >= 1 (or via EventBus signals).
## - Tracks line-of-sight cooldown (15s) and awards an Escape Bounty on evasion.
##
## v1.7 (Claude, 2026-12-12) smoother police cars:
## - Cars are driven with forces and a turn rate instead of overwriting their velocity and
##   snapping them with look_at() every physics tick (that fought the physics engine = glitching).
## - They drive forward and turn like a car, slow down near you instead of shoving you,
##   and ride on rounded capsules with low friction so they don't catch on curbs.
## - Chase target follows the car you are actually driving (any car), via the "player" group.
## - No more whole-scene find_child() three times per physics tick; lookups are cached.
## - Redeploys (when far away, stuck or fallen) snap to the ground with a raycast, skip rooftops,
##   and wait at least 4 s between moves.

const VERSION: String = "1.7"
const INTERCEPTOR_COUNT: int = 2
const ESCAPE_COOLDOWN_SEC: float = 15.0
const SIGHTLINE_RADIUS_M: float = 55.0
const SPAWN_AHEAD_DIST_M: float = 75.0
const INTERCEPTOR_MAX_SPEED: float = 26.0
const REDEPLOY_DIST_M: float = 160.0
const REDEPLOY_COOLDOWN_SEC: float = 4.0
const STUCK_SEC: float = 3.0
const MAX_ACCEL: float = 14.0        # m/s^2 the engine can push
const VEL_GAIN: float = 3.0          # how fast speed follows the wanted speed
const TURN_GAIN: float = 3.5         # how fast heading follows the wanted heading
const MAX_TURN_RATE: float = 2.4     # rad/s
const LOOKUP_INTERVAL_SEC: float = 0.5
const RIDE_RADIUS: float = 0.45

var _interceptors: Array[RigidBody3D] = []
var _redeploy_timer: Array[float] = []
var _stuck_timer: Array[float] = []
var _wanted_level: int = 0
var _evade_timer: float = 0.0
var _pursuit_active: bool = false
var _bounty_awarded_for_heat: bool = false

var _target_node: Node3D = null
var _wanted_controller: Node = null
var _player: Node3D = null
var _lookup_timer: float = 0.0
var _last_target_pos: Vector3 = Vector3.ZERO
var _est_target_vel: Vector3 = Vector3.ZERO
var _have_last_pos: bool = false
var _logged_bind: bool = false

var _hud_layer: CanvasLayer = null
var _pursuit_label: Label = null
var _last_hud_text: String = ""
var _sfx_player: AudioStreamPlayer = null

func _ready() -> void:
	print("PursuitDirector v%s: module loaded" % VERSION)
	_build_interceptor_pool()
	_build_overlay_hud()
	_build_procedural_sfx()
	_wire_event_bus()

func _physics_process(delta: float) -> void:
	_lookup_timer -= delta
	if _lookup_timer <= 0.0:
		_lookup_timer = LOOKUP_INTERVAL_SEC
		_refresh_lookups()
	_read_wanted_level()
	_resolve_player_target()
	_update_target_velocity(delta)

	if _wanted_level <= 0 or _target_node == null:
		if _pursuit_active:
			_end_pursuit(false)
		return

	if not _pursuit_active:
		_start_pursuit()
	else:
		_top_up_interceptors()

	var any_visual: bool = false
	var target_pos: Vector3 = _target_node.global_position
	var target_vel: Vector3 = _get_target_velocity()

	for i in range(_interceptors.size()):
		var cop: RigidBody3D = _interceptors[i]
		if not cop.visible:
			continue
		_redeploy_timer[i] = maxf(0.0, _redeploy_timer[i] - delta)

		var to_target: Vector3 = target_pos - cop.global_position
		var dist: float = to_target.length()

		# Too far behind, fallen under the map, or stuck against something: move it, at most every 4 s.
		var horiz_speed: float = Vector2(cop.linear_velocity.x, cop.linear_velocity.z).length()
		if horiz_speed < 1.5 and dist > 20.0:
			_stuck_timer[i] += delta
		else:
			_stuck_timer[i] = 0.0
		var fallen: bool = cop.global_position.y < target_pos.y - 20.0
		if _redeploy_timer[i] <= 0.0 and (dist > REDEPLOY_DIST_M or fallen or _stuck_timer[i] > STUCK_SEC):
			_deploy_interceptor_ahead(cop, i, target_pos, target_vel)
			to_target = target_pos - cop.global_position
			dist = to_target.length()

		if dist <= SIGHTLINE_RADIUS_M:
			any_visual = true

		_drive_interceptor(cop, target_pos, target_vel, dist, delta)

	if any_visual:
		_evade_timer = ESCAPE_COOLDOWN_SEC
		_update_hud("PURSUIT ACTIVE (%d★) — BREAK SIGHTLINE!" % _wanted_level, Color(1.0, 0.25, 0.35))
	else:
		_evade_timer -= delta
		_update_hud("EVADING (%d★) — %.1fs" % [_wanted_level, max(0.0, _evade_timer)], Color(0.25, 0.9, 1.0))
		if _evade_timer <= 0.0:
			_end_pursuit(true)

## Car-like steering: turn toward the predicted target, push forward along the car's own nose.
func _drive_interceptor(cop: RigidBody3D, target_pos: Vector3, target_vel: Vector3, dist: float, delta: float) -> void:
	var lead_pos: Vector3 = target_pos + target_vel * clampf(dist / 30.0, 0.0, 0.65)
	var steer_dir: Vector3 = lead_pos - cop.global_position
	steer_dir.y = 0.0
	if steer_dir.length_squared() < 0.01:
		return
	steer_dir = steer_dir.normalized()

	var fwd: Vector3 = -cop.global_transform.basis.z
	fwd.y = 0.0
	if fwd.length_squared() < 0.0001:
		fwd = steer_dir
	fwd = fwd.normalized()

	# Turn with angular velocity (yaw only; x/z rotation are locked).
	var want_yaw: float = atan2(-steer_dir.x, -steer_dir.z)
	var cur_yaw: float = atan2(-fwd.x, -fwd.z)
	var yaw_err: float = wrapf(want_yaw - cur_yaw, -PI, PI)
	cop.angular_velocity = Vector3(0.0, clampf(yaw_err * TURN_GAIN, -MAX_TURN_RATE, MAX_TURN_RATE), 0.0)

	# Speed: full speed when facing the target, slow while turning, ease off when close.
	var top: float = INTERCEPTOR_MAX_SPEED + float(_wanted_level) * 2.0
	var facing: float = clampf((fwd.dot(steer_dir) + 0.3) / 1.3, 0.15, 1.0)
	var speed: float = top * facing
	speed = minf(speed, maxf(2.0, (dist - 5.0) * 1.6))
	var desired: Vector3 = fwd * speed

	var cur: Vector3 = cop.linear_velocity
	var err: Vector3 = desired - Vector3(cur.x, 0.0, cur.z)
	var accel: Vector3 = err * VEL_GAIN
	if accel.length() > MAX_ACCEL:
		accel = accel.normalized() * MAX_ACCEL
	cop.apply_central_force(accel * cop.mass)

func _build_interceptor_pool() -> void:
	var body_mesh := BoxMesh.new()
	body_mesh.size = Vector3(1.9, 0.85, 4.3)

	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.08, 0.1, 0.16)
	body_mat.roughness = 0.3

	var lightbar_mesh := BoxMesh.new()
	lightbar_mesh.size = Vector3(1.1, 0.18, 0.32)

	var lightbar_mat := StandardMaterial3D.new()
	lightbar_mat.albedo_color = Color(0.15, 0.45, 1.0)
	lightbar_mat.emission_enabled = true
	lightbar_mat.emission = Color(0.2, 0.5, 1.0)
	lightbar_mat.emission_energy_multiplier = 2.5

	# Two rounded "runners" along the car instead of one sharp box: slides over curbs and bumps.
	var ride_shape := CapsuleShape3D.new()
	ride_shape.radius = RIDE_RADIUS
	ride_shape.height = 4.3

	var slick := PhysicsMaterial.new()
	slick.friction = 0.05
	slick.bounce = 0.0

	for i in range(INTERCEPTOR_COUNT):
		var rb := RigidBody3D.new()
		rb.name = "PursuitInterceptor_%02d" % i
		rb.mass = 1450.0
		rb.freeze = true
		rb.visible = false
		rb.can_sleep = false
		rb.continuous_cd = true
		rb.physics_material_override = slick
		rb.linear_damp = 0.2
		rb.angular_damp = 2.0
		rb.axis_lock_angular_x = true
		rb.axis_lock_angular_z = true

		for side_x in [-0.5, 0.5]:
			var col := CollisionShape3D.new()
			col.shape = ride_shape
			col.rotation_degrees = Vector3(90.0, 0.0, 0.0)
			col.position = Vector3(float(side_x), 0.0, 0.0)
			rb.add_child(col)

		var mesh_inst := MeshInstance3D.new()
		mesh_inst.mesh = body_mesh
		mesh_inst.material_override = body_mat
		rb.add_child(mesh_inst)

		var bar_inst := MeshInstance3D.new()
		bar_inst.mesh = lightbar_mesh
		bar_inst.material_override = lightbar_mat
		bar_inst.position = Vector3(0.0, 0.52, 0.0)
		rb.add_child(bar_inst)

		rb.transform = Transform3D(Basis.IDENTITY, Vector3(0.0, -50.0, 0.0))
		add_child(rb)
		_interceptors.append(rb)
		_redeploy_timer.append(0.0)
		_stuck_timer.append(0.0)

func _start_pursuit() -> void:
	_pursuit_active = true
	_bounty_awarded_for_heat = false
	_evade_timer = ESCAPE_COOLDOWN_SEC

	var target_pos: Vector3 = _target_node.global_position
	var target_vel: Vector3 = _get_target_velocity()
	var active_count: int = clampi(_wanted_level, 1, INTERCEPTOR_COUNT)

	for i in range(INTERCEPTOR_COUNT):
		var cop: RigidBody3D = _interceptors[i]
		if i < active_count:
			_deploy_interceptor_ahead(cop, i, target_pos, target_vel)
		else:
			_stow_interceptor(cop)

	_play_tone(580.0)

## If the wanted level goes up during a chase, bring in the second car too.
func _top_up_interceptors() -> void:
	var active_count: int = clampi(_wanted_level, 1, INTERCEPTOR_COUNT)
	for i in range(active_count):
		var cop: RigidBody3D = _interceptors[i]
		if not cop.visible:
			_deploy_interceptor_ahead(cop, i, _target_node.global_position, _get_target_velocity())

func _deploy_interceptor_ahead(cop: RigidBody3D, slot: int, target_pos: Vector3, target_vel: Vector3) -> void:
	var forward: Vector3 = target_vel if target_vel.length_squared() > 4.0 else -_target_node.global_transform.basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.01:
		forward = Vector3.FORWARD
	forward = forward.normalized()
	var side: Vector3 = forward.cross(Vector3.UP).normalized()
	var lateral: float = -4.5 if slot == 0 else 4.5

	# Try ahead first (as before), then behind, then nearer spots, then to the sides.
	var candidates: Array[Vector3] = [
		target_pos + forward * SPAWN_AHEAD_DIST_M + side * lateral,
		target_pos - forward * 60.0 + side * lateral,
		target_pos + forward * 40.0 + side * lateral,
		target_pos - forward * 35.0 + side * lateral,
		target_pos + side * (lateral * 10.0),
	]
	var spawn_pos: Vector3 = Vector3(candidates[0].x, maxf(target_pos.y + 0.5, 1.0), candidates[0].z)
	for c in candidates:
		var ground: Variant = _ground_point(cop, c, target_pos.y)
		if ground is Vector3:
			spawn_pos = (ground as Vector3) + Vector3(0.0, RIDE_RADIUS + 0.15, 0.0)
			break

	var face: Vector3 = target_pos - spawn_pos
	face.y = 0.0
	var basis: Basis = Basis.IDENTITY
	if face.length_squared() > 0.01:
		basis = Basis.looking_at(face.normalized(), Vector3.UP)
	var xf := Transform3D(basis, spawn_pos)

	cop.freeze = true
	cop.global_transform = xf
	PhysicsServer3D.body_set_state(cop.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, xf)
	PhysicsServer3D.body_set_state(cop.get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)
	PhysicsServer3D.body_set_state(cop.get_rid(), PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
	cop.linear_velocity = Vector3.ZERO
	cop.angular_velocity = Vector3.ZERO
	cop.reset_physics_interpolation()
	cop.freeze = false
	cop.visible = true
	_redeploy_timer[slot] = REDEPLOY_COOLDOWN_SEC
	_stuck_timer[slot] = 0.0

## Ray straight down; returns the ground point, or null for rooftops / nothing under it.
func _ground_point(cop: RigidBody3D, at: Vector3, ref_y: float) -> Variant:
	if not cop.is_inside_tree():
		return null
	var space: PhysicsDirectSpaceState3D = cop.get_world_3d().direct_space_state
	if space == null:
		return null
	var excl: Array[RID] = []
	for other in _interceptors:
		excl.append(other.get_rid())
	if _target_node is CollisionObject3D:
		excl.append((_target_node as CollisionObject3D).get_rid())
	var q := PhysicsRayQueryParameters3D.create(Vector3(at.x, ref_y + 40.0, at.z), Vector3(at.x, ref_y - 40.0, at.z), 4294967295, excl)
	var hit: Dictionary = space.intersect_ray(q)
	if hit.is_empty():
		return null
	var hit_obj: Variant = hit.get("collider")
	if hit_obj is RigidBody3D or hit_obj is CharacterBody3D:
		return null  # landed on a car or a person, not the road
	var p: Vector3 = hit["position"]
	var n: Vector3 = hit["normal"]
	if n.y < 0.7 or absf(p.y - ref_y) > 2.5:
		return null
	return p

func _stow_interceptor(cop: RigidBody3D) -> void:
	cop.freeze = true
	cop.visible = false
	cop.linear_velocity = Vector3.ZERO
	cop.angular_velocity = Vector3.ZERO
	cop.global_position = Vector3(0.0, -50.0, 0.0)

func _end_pursuit(escaped: bool) -> void:
	_pursuit_active = false
	for cop in _interceptors:
		_stow_interceptor(cop)

	if escaped and not _bounty_awarded_for_heat:
		_bounty_awarded_for_heat = true
		var bounty: int = max(1, _wanted_level) * 250
		_update_hud("HEAT EVADED! ESCAPE BOUNTY +$%d" % bounty, Color(0.3, 1.0, 0.45))
		_play_tone(880.0)

		var save_mgr: Node = get_node_or_null("/root/SaveManager")
		if save_mgr != null and save_mgr.has_method("add_cash"):
			save_mgr.call("add_cash", bounty)

		if is_instance_valid(_wanted_controller):
			if _wanted_controller.has_method("clear_wanted"):
				_wanted_controller.call("clear_wanted")
			elif _wanted_controller.has_method("set_wanted_level"):
				_wanted_controller.call("set_wanted_level", 0)
			elif "wanted_level" in _wanted_controller:
				_wanted_controller.set("wanted_level", 0)

		var tween := create_tween()
		tween.tween_interval(2.0)
		tween.tween_callback(_hide_label_if_idle)
	else:
		_hide_label()

func _hide_label_if_idle() -> void:
	if not _pursuit_active:
		_hide_label()

func _hide_label() -> void:
	_last_hud_text = ""
	if is_instance_valid(_pursuit_label):
		_pursuit_label.visible = false

## Cheap lookups, twice a second: groups first, whole-scene search only as a fallback.
func _refresh_lookups() -> void:
	if not is_inside_tree():
		return
	var tree: SceneTree = get_tree()
	if not is_instance_valid(_wanted_controller):
		_wanted_controller = tree.get_first_node_in_group("wanted_controller")
		if _wanted_controller == null and tree.current_scene != null:
			_wanted_controller = tree.current_scene.find_child("WantedController", true, false)
	if not is_instance_valid(_player):
		var p: Node = tree.get_first_node_in_group("player")
		if p == null and tree.current_scene != null:
			p = tree.current_scene.find_child("Player", true, false)
		_player = p as Node3D
		if _player != null and not _logged_bind:
			_logged_bind = true
			print("PursuitDirector v%s: tracking %s (wanted controller %s)" % [VERSION, _player.name, "found" if _wanted_controller != null else "missing"])

func _read_wanted_level() -> void:
	if not is_instance_valid(_wanted_controller):
		return
	if _wanted_controller.has_method("get_wanted_level"):
		_wanted_level = int(_wanted_controller.call("get_wanted_level"))
	elif "wanted_level" in _wanted_controller:
		_wanted_level = int(_wanted_controller.get("wanted_level"))
	elif "heat_level" in _wanted_controller:
		_wanted_level = int(_wanted_controller.get("heat_level"))

## Chase the car the player is driving (any car), else the player on foot.
func _resolve_player_target() -> void:
	var new_target: Node3D = null
	if is_instance_valid(_player):
		new_target = _player
		if "in_vehicle" in _player and bool(_player.get("in_vehicle")) and "current_vehicle" in _player:
			var v: Variant = _player.get("current_vehicle")
			if is_instance_valid(v) and v is Node3D:
				new_target = v as Node3D
	if new_target != _target_node:
		_target_node = new_target
		_have_last_pos = false

func _update_target_velocity(delta: float) -> void:
	if _target_node == null or not is_instance_valid(_target_node) or delta <= 0.0:
		_target_node = null
		_have_last_pos = false
		return
	var p: Vector3 = _target_node.global_position
	if _have_last_pos:
		var v: Vector3 = (p - _last_target_pos) / delta
		if v.length() > 80.0:
			v = Vector3.ZERO  # teleport, not real motion
		_est_target_vel = _est_target_vel.lerp(v, clampf(delta * 6.0, 0.0, 1.0))
	else:
		_est_target_vel = Vector3.ZERO
	_last_target_pos = p
	_have_last_pos = true

func _get_target_velocity() -> Vector3:
	if _target_node is RigidBody3D:
		return (_target_node as RigidBody3D).linear_velocity
	if _target_node is CharacterBody3D:
		var cv: Vector3 = (_target_node as CharacterBody3D).velocity
		if cv.length_squared() > 0.01:
			return cv
	return _est_target_vel

func _wire_event_bus() -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus == null:
		return
	if bus.has_signal("wanted_level_changed"):
		bus.connect("wanted_level_changed", _on_wanted_level_changed)

func _on_wanted_level_changed(new_level: int, _extra: Variant = null) -> void:
	_wanted_level = new_level

func _build_overlay_hud() -> void:
	_hud_layer = CanvasLayer.new()
	_hud_layer.layer = 16
	add_child(_hud_layer)

	_pursuit_label = Label.new()
	_pursuit_label.visible = false
	_pursuit_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pursuit_label.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_pursuit_label.offset_top = 88.0
	_pursuit_label.add_theme_font_size_override("font_size", 20)
	_pursuit_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_pursuit_label.add_theme_constant_override("outline_size", 4)
	_hud_layer.add_child(_pursuit_label)

func _update_hud(text: String, color: Color) -> void:
	if not is_instance_valid(_pursuit_label):
		return
	if text == _last_hud_text and _pursuit_label.visible:
		return
	_last_hud_text = text
	_pursuit_label.text = text
	_pursuit_label.add_theme_color_override("font_color", color)
	_pursuit_label.visible = true

func _exit_tree() -> void:
	if is_instance_valid(_sfx_player):
		_sfx_player.stop()
		_sfx_player.stream = null


func _build_procedural_sfx() -> void:
	_sfx_player = AudioStreamPlayer.new()
	_sfx_player.volume_db = -9.0
	if AudioServer.get_bus_index(&"UI") >= 0:
		_sfx_player.bus = &"UI"
	add_child(_sfx_player)


func _play_tone(freq_hz: float) -> void:
	if not is_instance_valid(_sfx_player) or DisplayServer.get_name() == "headless":
		return
	var sample_rate: int = 22050
	var frames: int = int(sample_rate * 0.12)
	var data := PackedByteArray()
	data.resize(frames * 2)
	for i in range(frames):
		var t: float = float(i) / float(sample_rate)
		var env: float = 1.0 - (float(i) / maxf(1.0, float(frames)))
		var sample: float = sin(TAU * freq_hz * t) * env * 0.45
		data.encode_s16(i * 2, int(clampf(sample, -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sample_rate
	wav.data = data
	_sfx_player.stream = wav
	_sfx_player.play()
