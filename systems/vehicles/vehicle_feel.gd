class_name VehicleFeel
extends Node

@export var forward_sign: float = 1.0
@export var downforce: float = 2.2
@export var anti_roll: float = 9000.0
@export var handbrake_rear_grip: float = 0.35
@export var handbrake_brake: float = 40.0
@export var nitro_force: float = 9000.0
@export var top_speed: float = 45.0
@export var low_speed_max_steer: float = 0.42
@export var high_speed_max_steer: float = 0.16
@export var countersteer_assist: bool = true
@export var countersteer_strength: float = 0.28
@export var max_yaw_spin_rad_s: float = 2.8

var car: VehicleBody3D
var wheels: Array[VehicleWheel3D] = []
var base_slip: Dictionary = {}
var nitro: float = 100.0
var _hb_was: bool = false
var _was_parked: bool = true

var engine_audio: AudioStreamPlayer3D
var skid_audio: AudioStreamPlayer3D
var impact_audio: AudioStreamPlayer3D
var dust_l: GPUParticles3D
var dust_r: GPUParticles3D

func _ready() -> void:
	car = get_parent() as VehicleBody3D
	if car == null:
		return
	for w in car.get_children():
		if w is VehicleWheel3D:
			var vw: VehicleWheel3D = w as VehicleWheel3D
			wheels.append(vw)
			base_slip[vw] = vw.wheel_friction_slip
	car.contact_monitor = true
	car.max_contacts_reported = 4
	if not car.body_entered.is_connected(_on_hit):
		car.body_entered.connect(_on_hit)

	engine_audio = _ensure_audio("EngineAudio", "res://assets/audio/vehicles/engine.ogg", true, -8.0)
	skid_audio = _ensure_audio("SkidAudio", "res://assets/audio/vehicles/skid.ogg", true, -40.0)
	impact_audio = _ensure_audio("ImpactAudio", "res://assets/audio/vehicles/impact.ogg", false, -4.0)
	dust_l = _ensure_dust("DustL", Vector3(-0.9, 0.2, -1.3))
	dust_r = _ensure_dust("DustR", Vector3(0.9, 0.2, -1.3))

func _ensure_audio(node_name: String, res_path: String, auto_play: bool, db: float) -> AudioStreamPlayer3D:
	var a: AudioStreamPlayer3D = get_node_or_null(node_name) as AudioStreamPlayer3D
	if a == null:
		a = AudioStreamPlayer3D.new()
		a.name = node_name
		a.unit_size = 8.0
		a.volume_db = db
		if AudioServer.get_bus_index(&"Vehicles") >= 0:
			a.bus = &"Vehicles"
		add_child(a)
	if a.stream == null and ResourceLoader.exists(res_path):
		var st: AudioStream = load(res_path) as AudioStream
		if st:
			if st is AudioStreamOggVorbis and auto_play:
				(st as AudioStreamOggVorbis).loop = true
			a.stream = st
	if auto_play and a.stream and not DisplayServer.get_name() == "headless":
		a.play()
	return a

func _ensure_dust(node_name: String, pos: Vector3) -> GPUParticles3D:
	var p: GPUParticles3D = get_node_or_null(node_name) as GPUParticles3D
	if p == null:
		p = GPUParticles3D.new()
		p.name = node_name
		p.position = pos
		p.amount = 18
		p.lifetime = 0.55
		p.emitting = false
		var pm := ParticleProcessMaterial.new()
		pm.direction = Vector3(0.0, 0.5, -1.0)
		pm.spread = 35.0
		pm.initial_velocity_min = 1.0
		pm.initial_velocity_max = 3.0
		pm.gravity = Vector3(0.0, 1.2, 0.0)
		pm.scale_min = 0.4
		pm.scale_max = 1.1
		pm.color = Color(0.85, 0.84, 0.80, 0.45)
		p.process_material = pm
		var quad := QuadMesh.new()
		quad.size = Vector2(0.7, 0.7)
		var mat := StandardMaterial3D.new()
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		if ResourceLoader.exists("res://assets/vfx/smoke.png"):
			mat.albedo_texture = load("res://assets/vfx/smoke.png") as Texture2D
		quad.material = mat
		p.draw_pass_1 = quad
		add_child(p)
	return p

func _physics_process(dt: float) -> void:
	if car == null:
		return
	var speed: float = car.linear_velocity.length()
	var occupied: Variant = car.get("driver_occupied")
	var active: bool = car.is_in_group(&"player_vehicle") or (occupied is bool and occupied)
	if not active:
		# Keep unoccupied parked cars rock-solid; prevents VehicleBody3D wheel-contact & anti-roll creep.
		_was_parked = true
		car.engine_force = 0.0
		car.brake = 9500.0
		for w in wheels:
			w.brake = 9500.0
		if speed < 0.45:
			car.linear_velocity = Vector3.ZERO
			car.angular_velocity = Vector3.ZERO
			if engine_audio and engine_audio.playing:
				engine_audio.stop()
			if skid_audio:
				skid_audio.volume_db = -60.0
			if dust_l:
				dust_l.emitting = false
			if dust_r:
				dust_r.emitting = false
			return
	elif _was_parked:
		_was_parked = false
		car.brake = 0.0
		for w in wheels:
			w.brake = 0.0
	car.apply_central_force(-car.global_basis.y * downforce * speed * speed)
	var roll: float = car.global_basis.x.dot(Vector3.UP)
	car.apply_torque(-car.global_basis.z * roll * anti_roll)

	var speed_t: float = clampf(speed / 38.0, 0.0, 1.0)
	var curved_t: float = speed_t * (2.0 - speed_t)
	var max_steer: float = lerpf(low_speed_max_steer, high_speed_max_steer, curved_t)
	var target_steer: float = clampf(car.steering, -max_steer, max_steer)
	if countersteer_assist and speed > 6.0:
		var fwd_speed: float = car.linear_velocity.dot(car.global_basis.z * forward_sign)
		if fwd_speed > 5.0:
			var lat_speed: float = car.linear_velocity.dot(car.global_basis.x)
			var slip_rad: float = atan2(lat_speed, maxf(fwd_speed, 3.0))
			if absf(slip_rad) > 0.08:
				var assist: float = clampf(-slip_rad * countersteer_strength, -0.18, 0.18)
				target_steer = clampf(target_steer + assist, -max_steer, max_steer)
	car.steering = target_steer

	# Cap extreme impact spin-outs so curb/bumper hits feel weighty rather than launching into wild spins.
	var av: Vector3 = car.angular_velocity
	if absf(av.y) > max_yaw_spin_rad_s or absf(av.x) > 2.2 or absf(av.z) > 2.2:
		car.angular_velocity = Vector3(
			clampf(av.x, -2.2, 2.2),
			clampf(av.y, -max_yaw_spin_rad_s, max_yaw_spin_rad_s),
			clampf(av.z, -2.2, 2.2)
		)

	var hb: bool = active and InputMap.has_action(&"handbrake") and Input.is_action_pressed(&"handbrake")
	if not (hb == _hb_was):
		for w in wheels:
			if not w.use_as_steering:
				w.wheel_friction_slip = float(base_slip[w]) * (handbrake_rear_grip if hb else 1.0)
				w.brake = handbrake_brake if hb else 0.0
		_hb_was = hb

	var boost: bool = active and InputMap.has_action(&"nitro") and Input.is_action_pressed(&"nitro")
	if boost and nitro > 0.0:
		car.apply_central_force(car.global_basis.z * forward_sign * nitro_force)
		nitro = maxf(nitro - 30.0 * dt, 0.0)
	else:
		nitro = minf(nitro + 8.0 * dt, 100.0)

	var skid: float = 0.0
	for w in wheels:
		skid = maxf(skid, 1.0 - w.get_skidinfo())
	if skid_audio:
		skid_audio.volume_db = linear_to_db(clampf(skid * 1.5, 0.001, 1.0) if speed > 3.0 else 0.001)
	var show_dust: bool = skid > 0.35 and speed > 4.0
	if dust_l:
		dust_l.emitting = show_dust
	if dust_r:
		dust_r.emitting = show_dust
	if engine_audio:
		# parked cars stay silent (7+ parked engines idled at once near spawn); runs while driven or rolling
		if engine_audio.stream and not DisplayServer.get_name() == "headless":
			var want_engine: bool = active or speed > 1.5
			if want_engine != engine_audio.playing:
				if want_engine:
					engine_audio.play()
				else:
					engine_audio.stop()
		var throttle: float = 1.0 if absf(car.engine_force) > 1.0 else 0.0
		engine_audio.pitch_scale = lerpf(0.7, 2.1, clampf(speed / top_speed + throttle * 0.12, 0.0, 1.0))

func _on_hit(_body: Node) -> void:
	if car == null:
		return
	var s: float = car.linear_velocity.length()
	if s < 4.0:
		return
	if impact_audio and impact_audio.stream:
		impact_audio.volume_db = linear_to_db(clampf(s / 25.0, 0.2, 1.0))
		impact_audio.play()
	var rig: Node = get_tree().get_first_node_in_group(&"camera_rig")
	if rig and rig.has_method("add_shake"):
		rig.call("add_shake", minf(s / 30.0, 1.0))
