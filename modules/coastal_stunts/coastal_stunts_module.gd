extends ActivityModule
class_name CoastalStuntsModule

## Coastal Stunt Jumps & Speed Traps for Iron Bay:
## - Builds 4 zero-churn coastal/dockside stunt ramps + takeoff triggers.
## - Dilates Engine.time_scale briefly at >20 m/s takeoff and measures flight distance.
## - Places 2 radar speed-trap gates that record personal bests and award cash.

const MIN_JUMP_SPEED_MPS: float = 20.0
const MIN_LANDING_DIST_M: float = 12.0
const SLOWMO_SCALE: float = 0.65
const SLOWMO_DURATION_REAL_SEC: float = 0.75

const RAMP_CONFIGS: Array[Dictionary] = [
	{"id": "pier_launch", "name": "NEON PIER JUMP", "pos": Vector3(-32.0, 0.0, 88.0), "yaw_deg": -25.0},
	{"id": "dock_container_leap", "name": "DOCKSIDE CONTAINER LEAP", "pos": Vector3(26.0, 0.0, -68.0), "yaw_deg": 155.0},
	{"id": "boardwalk_gap", "name": "BOARDWALK GAP", "pos": Vector3(-62.0, 0.0, 148.0), "yaw_deg": -35.0},
	{"id": "harbor_overpass", "name": "HARBOR OVERPASS JUMP", "pos": Vector3(14.0, 0.0, 32.0), "yaw_deg": 10.0}
]

const SPEED_TRAPS: Array[Dictionary] = [
	{"id": "ocean_drive_radar", "name": "OCEAN DRIVE SPEED TRAP", "pos": Vector3(-48.0, 1.2, 118.0), "target_mph": 68.0},
	{"id": "industrial_straight_radar", "name": "DOCK STRAIGHT SPEED TRAP", "pos": Vector3(32.0, 1.2, -92.0), "target_mph": 74.0}
]

var _active_jump_vehicle: VehicleBody3D = null
var _jump_origin: Vector3 = Vector3.ZERO
var _jump_name: String = ""
var _jump_airborne_started: bool = false
var _jump_elapsed: float = 0.0
var _best_distances: Dictionary = {}
var _best_trap_speeds: Dictionary = {}
var _trap_cooldowns: Dictionary = {}

var _hud_layer: CanvasLayer = null
var _banner_label: Label = null
var _sfx_player: AudioStreamPlayer = null

func _ready() -> void:
	_build_ramps()
	_build_speed_traps()
	_build_overlay_hud()
	_build_procedural_sfx()

func _physics_process(delta: float) -> void:
	if _active_jump_vehicle == null or not is_instance_valid(_active_jump_vehicle):
		return

	_jump_elapsed += delta
	var wheels_touching: int = 0
	var total_wheels: int = 0
	for child in _active_jump_vehicle.get_children():
		if child is VehicleWheel3D:
			total_wheels += 1
			if child.is_in_contact():
				wheels_touching += 1

	if total_wheels > 0 and wheels_touching == 0:
		_jump_airborne_started = true
	elif _jump_airborne_started and wheels_touching >= 2:
		_complete_stunt_jump()
	elif _jump_elapsed > 6.0:
		_cancel_stunt_jump()

func _build_ramps() -> void:
	var ramp_mat := StandardMaterial3D.new()
	ramp_mat.albedo_color = Color(0.98, 0.72, 0.15)
	ramp_mat.roughness = 0.4

	var wedge_mesh := PrismMesh.new()
	wedge_mesh.left_to_right = 1.0
	wedge_mesh.size = Vector3(5.2, 1.6, 8.5)

	var box_shape := BoxShape3D.new()
	box_shape.size = Vector3(5.2, 0.35, 8.8)

	var trigger_shape := BoxShape3D.new()
	trigger_shape.size = Vector3(5.6, 2.6, 2.5)

	for cfg in RAMP_CONFIGS:
		var root_node := Node3D.new()
		root_node.name = "StuntRamp_%s" % cfg["id"]
		root_node.position = cfg["pos"]
		root_node.rotation_degrees.y = float(cfg["yaw_deg"])
		add_child(root_node)

		var body := StaticBody3D.new()
		body.position = Vector3(0.0, 0.65, 0.0)
		body.rotation_degrees.x = -11.0
		root_node.add_child(body)

		var col := CollisionShape3D.new()
		col.shape = box_shape
		body.add_child(col)

		var mesh_inst := MeshInstance3D.new()
		mesh_inst.mesh = wedge_mesh
		mesh_inst.material_override = ramp_mat
		mesh_inst.position = Vector3(0.0, 0.15, 0.0)
		mesh_inst.rotation_degrees.x = 11.0
		body.add_child(mesh_inst)

		var lip_area := Area3D.new()
		lip_area.position = Vector3(0.0, 1.8, -3.6)
		lip_area.monitoring = true
		lip_area.monitorable = false
		root_node.add_child(lip_area)

		var lip_col := CollisionShape3D.new()
		lip_col.shape = trigger_shape
		lip_area.add_child(lip_col)

		lip_area.body_entered.connect(_on_ramp_lip_entered.bind(cfg["name"]))

func _build_speed_traps() -> void:
	var post_mesh := CylinderMesh.new()
	post_mesh.top_radius = 0.14
	post_mesh.bottom_radius = 0.16
	post_mesh.height = 3.2

	var beacon_mat := StandardMaterial3D.new()
	beacon_mat.albedo_color = Color(0.15, 0.95, 0.95)
	beacon_mat.emission_enabled = true
	beacon_mat.emission = Color(0.15, 0.95, 0.95)
	beacon_mat.emission_energy_multiplier = 2.0

	var gate_shape := BoxShape3D.new()
	gate_shape.size = Vector3(11.0, 3.0, 2.5)

	for trap in SPEED_TRAPS:
		var area := Area3D.new()
		area.name = "SpeedTrap_%s" % trap["id"]
		area.position = trap["pos"]
		area.monitoring = true
		area.monitorable = false
		add_child(area)

		var col := CollisionShape3D.new()
		col.shape = gate_shape
		area.add_child(col)

		for side_x in [-5.4, 5.4]:
			var post := MeshInstance3D.new()
			post.mesh = post_mesh
			post.material_override = beacon_mat
			post.position = Vector3(side_x, 0.4, 0.0)
			area.add_child(post)

		area.body_entered.connect(_on_speed_trap_entered.bind(trap["id"], trap["name"], float(trap["target_mph"])))

func _on_ramp_lip_entered(body: Node, ramp_name: String) -> void:
	if not (body is VehicleBody3D):
		return
	if _active_jump_vehicle != null:
		return
	var speed: float = body.linear_velocity.length()
	if speed < MIN_JUMP_SPEED_MPS:
		return

	_active_jump_vehicle = body
	_jump_origin = body.global_position
	_jump_name = ramp_name
	_jump_airborne_started = false
	_jump_elapsed = 0.0

	_show_banner("%s!" % ramp_name, Color(0.25, 0.95, 1.0))
	_play_chime(520.0)
	_trigger_brief_slowmo()

func _trigger_brief_slowmo() -> void:
	Engine.time_scale = SLOWMO_SCALE
	var timer := get_tree().create_timer(SLOWMO_DURATION_REAL_SEC, true, false, true)
	timer.timeout.connect(func():
		Engine.time_scale = 1.0
	)

func _complete_stunt_jump() -> void:
	Engine.time_scale = 1.0
	var dist_m: float = _jump_origin.distance_to(_active_jump_vehicle.global_position)
	var prev_best: float = float(_best_distances.get(_jump_name, 0.0))

	if dist_m >= MIN_LANDING_DIST_M:
		var is_pb: bool = dist_m > prev_best
		if is_pb:
			_best_distances[_jump_name] = dist_m
		var reward: int = int(round(dist_m * 8.0)) + (150 if is_pb else 0)
		var tag: String = "NEW RECORD! " if is_pb else ""
		_show_banner("%s%s: %.1fm (+$%d)" % [tag, _jump_name, dist_m, reward], Color(1.0, 0.85, 0.25))
		_play_chime(880.0)
		_award_cash(reward)

	_active_jump_vehicle = null
	_jump_airborne_started = false

func _cancel_stunt_jump() -> void:
	Engine.time_scale = 1.0
	_active_jump_vehicle = null
	_jump_airborne_started = false

func _on_speed_trap_entered(body: Node, trap_id: String, trap_name: String, target_mph: float) -> void:
	if not (body is VehicleBody3D):
		return
	var now_msec: int = Time.get_ticks_msec()
	if now_msec - int(_trap_cooldowns.get(trap_id, 0)) < 4000:
		return
	_trap_cooldowns[trap_id] = now_msec

	var mph: float = body.linear_velocity.length() * 2.23694
	var prev_mph: float = float(_best_trap_speeds.get(trap_id, 0.0))
	var is_pb: bool = mph > prev_mph
	if is_pb:
		_best_trap_speeds[trap_id] = mph

	if mph >= target_mph:
		var reward: int = 200 if is_pb else 100
		_show_banner("%s: %.0f MPH (TARGET %.0f) +$%d" % [trap_name, mph, target_mph, reward], Color(0.3, 1.0, 0.5))
		_play_chime(780.0)
		_award_cash(reward)
	else:
		_show_banner("%s: %.0f / %.0f MPH" % [trap_name, mph, target_mph], Color(0.95, 0.55, 0.25))
		_play_chime(360.0)

func _award_cash(amount: int) -> void:
	var save_mgr: Node = get_node_or_null("/root/SaveManager")
	if save_mgr != null and save_mgr.has_method("add_cash"):
		save_mgr.call("add_cash", amount)

func _build_overlay_hud() -> void:
	_hud_layer = CanvasLayer.new()
	_hud_layer.layer = 17
	add_child(_hud_layer)

	_banner_label = Label.new()
	_banner_label.visible = false
	_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_label.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_banner_label.offset_top = 120.0
	_banner_label.add_theme_font_size_override("font_size", 21)
	_banner_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_banner_label.add_theme_constant_override("outline_size", 4)
	_hud_layer.add_child(_banner_label)

func _show_banner(text: String, color: Color) -> void:
	if not is_instance_valid(_banner_label):
		return
	_banner_label.text = text
	_banner_label.add_theme_color_override("font_color", color)
	_banner_label.visible = true
	var tween := create_tween()
	tween.tween_interval(2.4)
	tween.tween_callback(func():
		if is_instance_valid(_banner_label):
			_banner_label.visible = false
	)

func _exit_tree() -> void:
	if is_instance_valid(_sfx_player):
		_sfx_player.stop()
		_sfx_player.stream = null


func _build_procedural_sfx() -> void:
	_sfx_player = AudioStreamPlayer.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = 22050.0
	gen.buffer_length = 0.10
	_sfx_player.stream = gen
	_sfx_player.volume_db = -10.0
	add_child(_sfx_player)

func _play_chime(freq_hz: float) -> void:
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
