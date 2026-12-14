extends ActivityModule
class_name DrivingJuiceModule

## Plug-and-play micro-reward loop for Iron Bay:
## Tracks Near-Misses, Drifts, and Airtime on active VehicleBody3D nodes.
## Zero external assets required (uses procedural AudioStreamGenerator ticks).

@export var near_miss_radius: float = 3.8
@export var min_near_miss_speed_mps: float = 14.0
@export var min_airtime_sec: float = 0.65
@export var min_drift_sec: float = 0.85
@export var combo_window_sec: float = 4.0

var _combo_count: int = 0
var _combo_timer: float = 0.0
var _pending_cash: int = 0
var _airtime_accum: float = 0.0
var _drift_accum: float = 0.0

var _active_vehicle: VehicleBody3D = null
var _near_miss_area: Area3D = null
var _recent_misses: Dictionary = {} # instance_id -> timestamp_msec

var _hud_layer: CanvasLayer = null
var _combo_label: Label = null
var _sfx_player: AudioStreamPlayer = null

func _ready() -> void:
	_build_overlay_hud()
	_build_procedural_sfx()
	_attach_to_player_vehicle()

func _physics_process(delta: float) -> void:
	if not is_instance_valid(_active_vehicle):
		_attach_to_player_vehicle()
		return

	var now_msec: int = Time.get_ticks_msec()
	for id in _recent_misses.keys():
		if now_msec - _recent_misses[id] > 3000:
			_recent_misses.erase(id)

	if _combo_count > 0:
		_combo_timer -= delta
		if _combo_timer <= 0.0:
			_bank_combo()

	var speed: float = _active_vehicle.linear_velocity.length()
	if speed < 5.0:
		_airtime_accum = 0.0
		_drift_accum = 0.0
		return

	# 1. Airtime check via VehicleWheel3D children
	var wheels_in_contact: int = 0
	var total_wheels: int = 0
	for child in _active_vehicle.get_children():
		if child is VehicleWheel3D:
			total_wheels += 1
			if child.is_in_contact():
				wheels_in_contact += 1

	if total_wheels > 0 and wheels_in_contact == 0:
		_airtime_accum += delta
	else:
		if _airtime_accum >= min_airtime_sec:
			var air_bonus: int = int(round(_airtime_accum * 50.0))
			_register_stunt("AIR TIME", air_bonus)
		_airtime_accum = 0.0

	# 2. Drift slip-angle check
	var forward: Vector3 = -_active_vehicle.global_transform.basis.z
	var vel_dir: Vector3 = _active_vehicle.linear_velocity.normalized()
	var lateral_slip: float = abs(forward.cross(vel_dir).y)
	if wheels_in_contact >= 2 and speed > 10.0 and lateral_slip > 0.32:
		_drift_accum += delta
		if _drift_accum >= min_drift_sec:
			_drift_accum = 0.0
			_register_stunt("DRIFT", 35)
	else:
		_drift_accum = max(0.0, _drift_accum - delta * 2.0)

func _attach_to_player_vehicle() -> void:
	var root: Node = get_tree().current_scene
	if root == null:
		return
	for candidate_name in ["SedanSport01", "PickupUtility01"]:
		var node: Node = root.find_child(candidate_name, true, false)
		if node is VehicleBody3D:
			_bind_vehicle(node)
			return

func _bind_vehicle(vehicle: VehicleBody3D) -> void:
	if _active_vehicle == vehicle and is_instance_valid(_near_miss_area):
		return
	_active_vehicle = vehicle
	if is_instance_valid(_near_miss_area):
		_near_miss_area.queue_free()

	_near_miss_area = Area3D.new()
	_near_miss_area.name = "NearMissDetector"
	_near_miss_area.monitoring = true
	_near_miss_area.monitorable = false

	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = near_miss_radius
	shape.shape = sphere
	_near_miss_area.add_child(shape)
	_active_vehicle.add_child(_near_miss_area)
	_near_miss_area.body_entered.connect(_on_near_miss_body_entered)

func _on_near_miss_body_entered(body: Node) -> void:
	if body == _active_vehicle or not is_instance_valid(_active_vehicle):
		return
	if not (body is RigidBody3D or body is CharacterBody3D):
		return
	var speed: float = _active_vehicle.linear_velocity.length()
	if speed < min_near_miss_speed_mps:
		return

	var id: int = body.get_instance_id()
	if _recent_misses.has(id):
		return
	_recent_misses[id] = Time.get_ticks_msec()
	_register_stunt("NEAR MISS", 50)

func _register_stunt(label_text: String, base_cash: int) -> void:
	_combo_count += 1
	_combo_timer = combo_window_sec
	var earned: int = base_cash * _combo_count
	_pending_cash += earned

	_update_hud("%s x%d  +$%d" % [label_text, _combo_count, _pending_cash], Color(0.2, 0.95, 0.85))
	_play_tick(440.0 + min(_combo_count * 55.0, 440.0))

	if Engine.has_singleton("EventBus") or get_node_or_null("/root/EventBus") != null:
		var bus: Node = get_node("/root/EventBus")
		if bus.has_signal("stunt_completed"):
			bus.emit_signal("stunt_completed", label_text, earned, _combo_count)

func _bank_combo() -> void:
	if _pending_cash > 0:
		_update_hud("BANKED +$%d" % _pending_cash, Color(1.0, 0.85, 0.25))
		var save_mgr: Node = get_node_or_null("/root/SaveManager")
		if save_mgr != null and save_mgr.has_method("add_cash"):
			save_mgr.call("add_cash", _pending_cash)
	_combo_count = 0
	_pending_cash = 0

	var tween := create_tween()
	tween.tween_interval(1.2)
	tween.tween_callback(func():
		if _combo_count == 0 and is_instance_valid(_combo_label):
			_combo_label.visible = false
	)

func _build_overlay_hud() -> void:
	_hud_layer = CanvasLayer.new()
	_hud_layer.layer = 15
	add_child(_hud_layer)

	_combo_label = Label.new()
	_combo_label.visible = false
	_combo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_combo_label.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_combo_label.offset_top = 56.0
	_combo_label.add_theme_font_size_override("font_size", 22)
	_combo_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_combo_label.add_theme_constant_override("outline_size", 4)
	_hud_layer.add_child(_combo_label)

func _update_hud(text: String, color: Color) -> void:
	if not is_instance_valid(_combo_label):
		return
	_combo_label.text = text
	_combo_label.add_theme_color_override("font_color", color)
	_combo_label.visible = true
	_combo_label.scale = Vector2(1.15, 1.15)
	var tween := create_tween()
	tween.tween_property(_combo_label, "scale", Vector2.ONE, 0.14)

func _exit_tree() -> void:
	if is_instance_valid(_sfx_player):
		_sfx_player.stop()
		_sfx_player.stream = null


func _build_procedural_sfx() -> void:
	_sfx_player = AudioStreamPlayer.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = 22050.0
	gen.buffer_length = 0.08
	_sfx_player.stream = gen
	_sfx_player.volume_db = -10.0
	add_child(_sfx_player)

func _play_tick(freq_hz: float) -> void:
	if not is_instance_valid(_sfx_player):
		return
	_sfx_player.play()
	var playback := _sfx_player.get_stream_playback() as AudioStreamGeneratorPlayback
	if playback == null:
		return
	var frames: int = playback.get_frames_available()
	var sample_rate: float = 22050.0
	for i in range(frames):
		var t: float = float(i) / sample_rate
		var env: float = 1.0 - (float(i) / max(1.0, float(frames)))
		var sample: float = sin(TAU * freq_hz * t) * env * 0.45
		playback.push_frame(Vector2(sample, sample))
