## Iron Bay Intro Video & Cinematic Title Splash (v1.0.0).
## - If res://assets/video/intro.ogv exists, plays it full-screen via Godot 4.8 VideoStreamPlayer.
## - Otherwise runs a 7.5s widescreen in-engine aerial flyover of Iron Bay with title card & version badge.
## - Press any key, click, or gamepad button to skip cleanly at any time.
## - Auto-skips in headless, --bench, --lookcheck, --gfxshot, --copcheck, --copdrive, or --skip-intro runs.
extends "res://scripts/core/activity_module.gd"

const VERSION: String = "1.0.0"
const GAME_VERSION: String = "v2.0"
const VIDEO_PATH: String = "res://assets/video/intro.ogv"
const FLYOVER_SEC: float = 7.5
const SKIP_GUARD_SEC: float = 0.45

# Smooth aerial establishing shot: coastal bay -> palm boulevard -> modern glass skyline.
const CAM_START_POS := Vector3(-72.0, 22.0, 128.0)
const CAM_MID_POS := Vector3(-34.0, 14.0, 24.0)
const CAM_END_POS := Vector3(14.0, 10.5, -36.0)
const LOOK_START := Vector3(-22.0, 12.0, 28.0)
const LOOK_END := Vector3(4.0, 8.0, 12.0)

var _world: Node3D = null
var _played_once: bool = false
var _active: bool = false
var _mode: String = "none"   # "video" or "flyover"
var _t: float = 0.0

var _layer: CanvasLayer = null
var _backdrop: ColorRect = null
var _video_player: VideoStreamPlayer = null
var _top_bar: ColorRect = null
var _bot_bar: ColorRect = null
var _title_box: VBoxContainer = null
var _skip_label: Label = null
var _intro_cam: Camera3D = null
var _prev_cam: Camera3D = null


func _init() -> void:
	module_id = "intro_video"
	display_name = "Intro Video"


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	print("IntroVideo v%s: module loaded" % VERSION)


func register_world_nodes(root: Node) -> void:
	_world = root as Node3D
	if _played_once:
		return
	_played_once = true
	if _should_auto_skip():
		print("IntroVideo v%s: skipped (automated/headless mode)" % VERSION)
		return
	call_deferred("_start_intro")


func _should_auto_skip() -> bool:
	if DisplayServer.get_name() == "headless":
		return true
	var args: PackedStringArray = OS.get_cmdline_user_args()
	for flag in ["--skip-intro", "--bench", "--qa-bench", "--lookcheck", "--gfxshot", "--copcheck", "--copdrive"]:
		if args.has(flag):
			return true
	return false


func _start_intro() -> void:
	if _active:
		return
	_active = true
	_t = 0.0

	_layer = CanvasLayer.new()
	_layer.name = "IntroVideoLayer"
	_layer.layer = 120
	add_child(_layer)

	if ResourceLoader.exists(VIDEO_PATH):
		var stream: VideoStream = load(VIDEO_PATH) as VideoStream
		if stream != null:
			_start_video_mode(stream)
			return
		push_warning("IntroVideo v%s: failed to load %s, falling back to flyover" % [VERSION, VIDEO_PATH])
	_start_flyover_mode()


func _start_video_mode(stream: VideoStream) -> void:
	_mode = "video"
	_backdrop = ColorRect.new()
	_backdrop.color = Color.BLACK
	_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_layer.add_child(_backdrop)

	_video_player = VideoStreamPlayer.new()
	_video_player.name = "IntroVideoPlayer"
	_video_player.stream = stream
	_video_player.expand = true
	_video_player.set_anchors_preset(Control.PRESET_FULL_RECT)
	_video_player.finished.connect(_end_intro)
	_layer.add_child(_video_player)
	_video_player.play()

	_add_skip_hint()
	print("IntroVideo v%s: playing %s" % [VERSION, VIDEO_PATH])


func _start_flyover_mode() -> void:
	_mode = "flyover"
	var vp: Viewport = get_viewport()
	if vp != null:
		_prev_cam = vp.get_camera_3d()
	_intro_cam = Camera3D.new()
	_intro_cam.name = "IronBayIntroCamera"
	_intro_cam.fov = 58.0
	_intro_cam.far = 1200.0
	if is_instance_valid(_world):
		_world.add_child(_intro_cam)
	else:
		add_child(_intro_cam)
	_update_flyover_camera(0.0)
	_intro_cam.make_current()

	# Fade curtain (starts black, fades to transparent, then fades cleanly out)
	_backdrop = ColorRect.new()
	_backdrop.color = Color(0.0, 0.0, 0.0, 1.0)
	_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_backdrop)

	# 2.39:1 widescreen cinematic letterbox bars
	_top_bar = ColorRect.new()
	_top_bar.color = Color(0.02, 0.02, 0.03, 0.96)
	_top_bar.anchor_left = 0.0
	_top_bar.anchor_right = 1.0
	_top_bar.anchor_top = 0.0
	_top_bar.anchor_bottom = 0.11
	_top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_top_bar)

	_bot_bar = ColorRect.new()
	_bot_bar.color = Color(0.02, 0.02, 0.03, 0.96)
	_bot_bar.anchor_left = 0.0
	_bot_bar.anchor_right = 1.0
	_bot_bar.anchor_top = 0.89
	_bot_bar.anchor_bottom = 1.0
	_bot_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_bot_bar)

	# Centered stylized title block
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(center)

	_title_box = VBoxContainer.new()
	_title_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_title_box.modulate.a = 0.0
	_title_box.add_theme_constant_override("separation", 10)
	center.add_child(_title_box)

	var title := Label.new()
	title.text = "I R O N   B A Y"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 84)
	title.add_theme_color_override("font_color", Color(0.98, 0.94, 0.84))
	title.add_theme_color_override("font_outline_color", Color(0.05, 0.06, 0.10, 0.92))
	title.add_theme_constant_override("outline_size", 12)
	_title_box.add_child(title)

	var sub := Label.new()
	sub.text = "INDUSTRIAL WATERFRONT  •  %s  •  GODOT 4.8" % GAME_VERSION
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 22)
	sub.add_theme_color_override("font_color", Color(0.95, 0.72, 0.36))
	sub.add_theme_color_override("font_outline_color", Color(0.04, 0.04, 0.08, 0.90))
	sub.add_theme_constant_override("outline_size", 6)
	_title_box.add_child(sub)

	_add_skip_hint()
	print("IntroVideo v%s: playing built-in %.1fs cinematic flyover (drop %s for custom video)" % [VERSION, FLYOVER_SEC, VIDEO_PATH])


func _add_skip_hint() -> void:
	_skip_label = Label.new()
	_skip_label.text = "Press any key or click to skip  |  %s" % GAME_VERSION
	_skip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_skip_label.anchor_left = 0.5
	_skip_label.anchor_right = 0.97
	_skip_label.anchor_top = 0.92
	_skip_label.anchor_bottom = 0.98
	_skip_label.add_theme_font_size_override("font_size", 18)
	_skip_label.add_theme_color_override("font_color", Color(0.88, 0.90, 0.95, 0.85))
	_skip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_skip_label)


func _input(event: InputEvent) -> void:
	if not _active or _t < SKIP_GUARD_SEC:
		return
	var skip: bool = false
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		skip = true
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		skip = true
	elif event is InputEventJoypadButton and (event as InputEventJoypadButton).pressed:
		skip = true
	if skip:
		get_viewport().set_input_as_handled()
		_end_intro()


func _process(delta: float) -> void:
	if not _active:
		return
	_t += delta
	if is_instance_valid(_skip_label):
		_skip_label.modulate.a = 0.55 + 0.40 * sin(_t * 3.5)
	if _mode != "flyover":
		return

	var frac: float = clampf(_t / FLYOVER_SEC, 0.0, 1.0)
	_update_flyover_camera(frac)

	# Fade in from black (0..1.1s), hold clear, fade smoothly into gameplay (6.5..7.5s)
	if is_instance_valid(_backdrop):
		var fade_in: float = clampf(1.0 - _t / 1.1, 0.0, 1.0)
		var fade_out: float = clampf((_t - (FLYOVER_SEC - 0.85)) / 0.85, 0.0, 1.0)
		_backdrop.color.a = maxf(fade_in, fade_out * 0.75)

	# Title card fade in (0.9..2.0s) and fade out (5.4..6.6s)
	if is_instance_valid(_title_box):
		var ta_in: float = clampf((_t - 0.9) / 1.1, 0.0, 1.0)
		var ta_out: float = clampf(1.0 - (_t - 5.4) / 1.2, 0.0, 1.0)
		_title_box.modulate.a = minf(ta_in, ta_out)

	if _t >= FLYOVER_SEC:
		_end_intro()


func _update_flyover_camera(frac: float) -> void:
	if not is_instance_valid(_intro_cam):
		return
	# Smooth quadratic Bezier sweep over the coastline and skyline
	var s: float = frac * frac * (3.0 - 2.0 * frac)
	var a: Vector3 = CAM_START_POS.lerp(CAM_MID_POS, s)
	var b: Vector3 = CAM_MID_POS.lerp(CAM_END_POS, s)
	_intro_cam.global_position = a.lerp(b, s)
	_intro_cam.look_at(LOOK_START.lerp(LOOK_END, s), Vector3.UP)


func _end_intro() -> void:
	if not _active:
		return
	_active = false
	if is_instance_valid(_video_player):
		_video_player.stop()
	if is_instance_valid(_prev_cam):
		_prev_cam.make_current()
	if is_instance_valid(_intro_cam):
		_intro_cam.queue_free()
		_intro_cam = null
	if is_instance_valid(_layer):
		_layer.visible = false
		_layer.queue_free()
		_layer = null
	print("IntroVideo v%s: finished (mode=%s, elapsed=%.1fs)" % [VERSION, _mode, _t])
