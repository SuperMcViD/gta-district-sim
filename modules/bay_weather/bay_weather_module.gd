## Iron Bay Coastal Weather & Wet-Road Grip v1.0.0 (ported from OpenCity weather_hazards.js).
## Starts CLEAR by default (0 overhead, deterministic benchmarks).
## Press Minus (-) to cycle: CLEAR -> LIGHT RAIN -> TROPICAL STORM.
## Exposes get_road_grip_multiplier() (1.0 dry -> 0.60 storm) consumed by motorsport vehicles.
extends "res://scripts/core/activity_module.gd"

const ConfigScript = preload("res://modules/bay_weather/weather_config.gd")
const VERSION: String = "1.0.0"
const CYCLE_ACTION: String = "weather_cycle"

signal weather_changed(state_name: String, wetness: float, grip_multiplier: float)

const STATES: Array = [
	{"id": "clear", "label": "CLEAR SKIES", "target_wet": 0.0},
	{"id": "rain", "label": "COASTAL RAIN", "target_wet": 0.50},
	{"id": "storm", "label": "TROPICAL STORM", "target_wet": 1.0},
]

@export var config: Resource = null

var _state_idx: int = 0
var _wetness: float = 0.0
var _paused: bool = false
var _root: Node = null
var _holder: Node3D = null
var _rain_mmi: MultiMeshInstance3D = null
var _rain_offsets: PackedVector3Array = PackedVector3Array()
var _bolt_mesh: MeshInstance3D = null
var _bolt_timer: float = 0.0
var _lightning_cd: float = 8.0
var _flash_alpha: float = 0.0
var _rng := RandomNumberGenerator.new()

var _world_env: WorldEnvironment = null
var _saved_fog_density: float = -1.0
var _thunder_player: AudioStreamPlayer = null
var _thunder_wav: AudioStreamWAV = null

var _hud: CanvasLayer = null
var _flash_rect: ColorRect = null
var _badge_lbl: Label = null


func _init() -> void:
	module_id = "bay_weather"
	display_name = "Iron Bay Coastal Weather"
	version = VERSION


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_rng.randomize()
	if config == null:
		config = ConfigScript.new()
	if not InputMap.has_action(CYCLE_ACTION):
		InputMap.add_action(CYCLE_ACTION)
		var ev := InputEventKey.new()
		ev.keycode = KEY_MINUS
		InputMap.action_add_event(CYCLE_ACTION, ev)
	_build_hud()
	_setup_audio()
	print("BayWeather v%s: module loaded (Minus '-' cycles Clear / Rain / Tropical Storm)" % VERSION)


func register_world_nodes(root: Node) -> void:
	_root = root
	call_deferred("_bind")


func _bind() -> void:
	if not is_inside_tree() or not is_instance_valid(_root):
		return
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null and bus.has_signal("pause_toggled") and not bus.is_connected("pause_toggled", _on_pause):
		bus.connect("pause_toggled", _on_pause)
	_world_env = _root.find_child("WorldEnvironment", true, false) as WorldEnvironment
	_build_rain_rig()


func _on_pause(p: bool) -> void:
	_paused = p


func get_road_grip_multiplier() -> float:
	var pen: float = float(config.get("max_grip_penalty")) if config != null else 0.40
	return clampf(1.0 - _wetness * pen, 0.50, 1.0)


func set_weather_index(idx: int) -> void:
	_state_idx = posmod(idx, STATES.size())
	var st: Dictionary = STATES[_state_idx] as Dictionary
	var label: String = str(st["label"])
	var target_wet: float = float(st["target_wet"])
	if is_instance_valid(_badge_lbl):
		_badge_lbl.visible = _state_idx > 0
		_badge_lbl.text = "WEATHER: %s  (Grip %d%%)  [-]" % [label, int(round((1.0 - target_wet * float(config.get("max_grip_penalty"))) * 100.0))]
	if _state_idx == 2:
		_lightning_cd = 2.5
	var eb: Node = get_node_or_null("/root/EventBus")
	if eb != null and eb.has_method("notify"):
		eb.call("notify", "Weather: %s — Road Grip %d%% [-]" % [label, int(round((1.0 - target_wet * float(config.get("max_grip_penalty"))) * 100.0))], 3.0)
	weather_changed.emit(str(st["id"]), target_wet, 1.0 - target_wet * float(config.get("max_grip_penalty")))


func _unhandled_input(event: InputEvent) -> void:
	if _paused:
		return
	if event.is_action_pressed(CYCLE_ACTION):
		set_weather_index(_state_idx + 1)
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _paused:
		return
	var target_wet: float = float((STATES[_state_idx] as Dictionary)["target_wet"])
	_wetness = move_toward(_wetness, target_wet, delta * 0.45)

	if is_instance_valid(_rain_mmi):
		var show_rain: bool = _wetness > 0.04
		_rain_mmi.visible = show_rain
		if show_rain:
			_update_rain(delta)

	_update_storm_fog()
	_update_lightning(delta)


func _build_rain_rig() -> void:
	if is_instance_valid(_holder):
		_holder.queue_free()
	_holder = Node3D.new()
	_holder.name = "IronBayWeatherRig"
	_root.add_child(_holder)

	var count: int = int(config.get("rain_drop_count"))
	var rad: float = float(config.get("rain_radius_m"))
	_rain_offsets.resize(count)
	for i in range(count):
		_rain_offsets[i] = Vector3(
			_rng.randf_range(-rad, rad),
			_rng.randf_range(0.0, 26.0),
			_rng.randf_range(-rad, rad)
		)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.instance_count = count
	var bm := BoxMesh.new()
	bm.size = Vector3(0.025, 0.95, 0.025)
	mm.mesh = bm

	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = Color(0.76, 0.86, 0.98, 0.48)
	rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rmat.cull_mode = BaseMaterial3D.CULL_DISABLED

	_rain_mmi = MultiMeshInstance3D.new()
	_rain_mmi.name = "RainStreaks"
	_rain_mmi.multimesh = mm
	_rain_mmi.material_override = rmat
	_rain_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rain_mmi.visible = false
	_holder.add_child(_rain_mmi)

	# Pooled lightning bolt cylinder
	_bolt_mesh = MeshInstance3D.new()
	_bolt_mesh.name = "LightningBolt"
	var cm := CylinderMesh.new()
	cm.top_radius = 0.25
	cm.bottom_radius = 0.65
	cm.height = 140.0
	cm.radial_segments = 6
	_bolt_mesh.mesh = cm
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(0.92, 0.96, 1.0)
	bmat.emission_enabled = true
	bmat.emission = Color(0.84, 0.94, 1.0)
	bmat.emission_energy_multiplier = 9.0
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_bolt_mesh.material_override = bmat
	_bolt_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bolt_mesh.visible = false
	_holder.add_child(_bolt_mesh)


func _update_rain(delta: float) -> void:
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null or _rain_mmi.multimesh == null:
		return
	var center: Vector3 = cam.global_position
	var spd: float = float(config.get("rain_fall_speed")) * (0.75 + _wetness * 0.5)
	var wind_x: float = 3.5 * _wetness
	var tilt := Basis(Vector3(0.0, 0.0, 1.0), -0.14 * _wetness)
	var mm: MultiMesh = _rain_mmi.multimesh
	var active_n: int = clampi(int(float(_rain_offsets.size()) * (0.45 + _wetness * 0.55)), 1, _rain_offsets.size())
	var zero_xf := Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3(0.0, -50.0, 0.0))
	for i in range(_rain_offsets.size()):
		if i >= active_n:
			mm.set_instance_transform(i, zero_xf)
			continue
		var o: Vector3 = _rain_offsets[i]
		o.y -= spd * delta
		o.x += wind_x * delta
		if o.y < -3.0:
			o.y = 24.0 + _rng.randf_range(0.0, 4.0)
			var rad: float = float(config.get("rain_radius_m"))
			o.x = _rng.randf_range(-rad, rad)
			o.z = _rng.randf_range(-rad, rad)
		_rain_offsets[i] = o
		mm.set_instance_transform(i, Transform3D(tilt, center + o))


func _update_storm_fog() -> void:
	if not is_instance_valid(_world_env) or _world_env.environment == null:
		return
	var env: Environment = _world_env.environment
	if _wetness > 0.02:
		if _saved_fog_density < 0.0:
			_saved_fog_density = env.fog_density
		env.fog_enabled = true
		env.fog_density = maxf(_saved_fog_density, lerpf(_saved_fog_density, float(config.get("storm_fog_density")), _wetness))
	elif _saved_fog_density >= 0.0:
		env.fog_density = _saved_fog_density
		_saved_fog_density = -1.0


func _update_lightning(delta: float) -> void:
	if _flash_alpha > 0.0:
		_flash_alpha = maxf(0.0, _flash_alpha - delta * 2.6)
		if is_instance_valid(_flash_rect):
			_flash_rect.color = Color(0.88, 0.94, 1.0, _flash_alpha * 0.34)
	if _bolt_timer > 0.0:
		_bolt_timer = maxf(0.0, _bolt_timer - delta)
		if _bolt_timer <= 0.0 and is_instance_valid(_bolt_mesh):
			_bolt_mesh.visible = false

	if _state_idx != 2:
		return
	_lightning_cd -= delta
	if _lightning_cd <= 0.0:
		_lightning_cd = _rng.randf_range(float(config.get("storm_lightning_min_sec")), float(config.get("storm_lightning_max_sec")))
		_trigger_lightning_strike()


func _trigger_lightning_strike() -> void:
	var cam: Camera3D = get_viewport().get_camera_3d()
	var origin: Vector3 = cam.global_position if cam != null else Vector3.ZERO
	var ang: float = _rng.randf_range(0.0, TAU)
	var dist: float = _rng.randf_range(42.0, 120.0)
	var strike_pos := Vector3(origin.x + cos(ang) * dist, 70.0, origin.z + sin(ang) * dist)
	if is_instance_valid(_bolt_mesh):
		_bolt_mesh.global_position = strike_pos
		_bolt_mesh.visible = true
		_bolt_timer = 0.16
	_flash_alpha = 1.0
	if is_instance_valid(_thunder_player) and _thunder_wav != null:
		_thunder_player.stream = _thunder_wav
		_thunder_player.pitch_scale = _rng.randf_range(0.82, 1.12)
		_thunder_player.play()


func _setup_audio() -> void:
	_thunder_player = AudioStreamPlayer.new()
	_thunder_player.name = "BayWeatherThunder"
	_thunder_player.volume_db = -6.0
	if AudioServer.get_bus_index(&"SFX") >= 0:
		_thunder_player.bus = &"SFX"
	add_child(_thunder_player)
	# Synthesize 1.4s low-pass thunder rumble once
	var sr: int = 12000
	var samples: int = int(sr * 1.4)
	var buf := PackedByteArray()
	buf.resize(samples * 2)
	var lp: float = 0.0
	for i in range(samples):
		var t: float = float(i) / float(sr)
		var env: float = minf(1.0, t * 24.0) * exp(-t * 2.2)
		var n: float = _rng.randf_range(-1.0, 1.0)
		lp = lp * 0.88 + n * 0.12
		var crack: float = sin(TAU * 52.0 * t) * exp(-t * 6.0) * 0.45
		var s16: int = clampi(int((lp * 1.8 + crack) * env * 28000.0), -32767, 32767)
		buf[i * 2] = s16 & 0xFF
		buf[i * 2 + 1] = (s16 >> 8) & 0xFF
	_thunder_wav = AudioStreamWAV.new()
	_thunder_wav.format = AudioStreamWAV.FORMAT_16_BITS
	_thunder_wav.mix_rate = sr
	_thunder_wav.stereo = false
	_thunder_wav.data = buf


func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.name = "BayWeatherHUD"
	_hud.layer = 16
	add_child(_hud)
	_flash_rect = ColorRect.new()
	_flash_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash_rect.color = Color(0.88, 0.94, 1.0, 0.0)
	_flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_flash_rect)

	_badge_lbl = Label.new()
	_badge_lbl.anchor_left = 0.5
	_badge_lbl.anchor_right = 0.5
	_badge_lbl.anchor_top = 0.0
	_badge_lbl.anchor_bottom = 0.0
	_badge_lbl.offset_left = -210.0
	_badge_lbl.offset_right = 210.0
	_badge_lbl.offset_top = 34.0
	_badge_lbl.offset_bottom = 54.0
	_badge_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_badge_lbl.add_theme_font_size_override("font_size", 13)
	_badge_lbl.add_theme_color_override("font_color", Color(0.72, 0.90, 1.0))
	_badge_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_badge_lbl.visible = false
	_hud.add_child(_badge_lbl)


func _exit_tree() -> void:
	if is_instance_valid(_thunder_player):
		_thunder_player.stop()
		_thunder_player.stream = null
	_thunder_wav = null
