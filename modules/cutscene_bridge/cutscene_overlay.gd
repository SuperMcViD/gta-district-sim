extends CanvasLayer

## Typed cinematic overlay for CutsceneBridgeModule (layer = 90).
## Handles optional VideoStreamPlayer intro playback, letterbox bars, speaker/subtitle panel,
## fade curtain, and strictly scoped skip input (ui_cancel / KEY_SPACE only while active).

signal skip_requested
signal video_finished

const OVERLAY_LAYER: int = 90
const SKIP_GUARD_SEC: float = 0.18

var _active: bool = false
var _skippable: bool = true
var _elapsed: float = 0.0
var _video_mode: bool = false

var _root: Control = null
var _video_backdrop: ColorRect = null
var _video_player: VideoStreamPlayer = null
var _top_bar: ColorRect = null
var _bottom_bar: ColorRect = null
var _title_center: CenterContainer = null
var _title_box: VBoxContainer = null
var _title_label: Label = null
var _tagline_label: Label = null
var _subtitle_panel: PanelContainer = null
var _speaker_label: Label = null
var _subtitle_label: Label = null
var _skip_hint: Label = null
var _fade_curtain: ColorRect = null

var _fade_tween: Tween = null
var _bar_tween: Tween = null


func _init() -> void:
	name = "CutsceneBridgeOverlay"
	layer = OVERLAY_LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	_build_ui()
	visible = false


func _exit_tree() -> void:
	_kill_tweens()
	stop_video()


func _build_ui() -> void:
	if _root != null:
		return

	_root = Control.new()
	_root.name = "OverlayRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_video_backdrop = ColorRect.new()
	_video_backdrop.name = "VideoBackdrop"
	_video_backdrop.color = Color(0.0, 0.0, 0.0, 1.0)
	_video_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_video_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_video_backdrop.visible = false
	_root.add_child(_video_backdrop)

	_video_player = VideoStreamPlayer.new()
	_video_player.name = "IntroVideoPlayer"
	_video_player.expand = true
	_video_player.set_anchors_preset(Control.PRESET_FULL_RECT)
	_video_player.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_video_player.visible = false
	_video_player.finished.connect(_on_video_finished)
	_root.add_child(_video_player)

	_top_bar = ColorRect.new()
	_top_bar.name = "LetterboxTop"
	_top_bar.color = Color(0.015, 0.015, 0.02, 0.98)
	_top_bar.anchor_left = 0.0
	_top_bar.anchor_right = 1.0
	_top_bar.anchor_top = 0.0
	_top_bar.anchor_bottom = 0.0
	_top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_top_bar)

	_bottom_bar = ColorRect.new()
	_bottom_bar.name = "LetterboxBottom"
	_bottom_bar.color = Color(0.015, 0.015, 0.02, 0.98)
	_bottom_bar.anchor_left = 0.0
	_bottom_bar.anchor_right = 1.0
	_bottom_bar.anchor_top = 1.0
	_bottom_bar.anchor_bottom = 1.0
	_bottom_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_bottom_bar)

	_title_center = CenterContainer.new()
	_title_center.name = "TitleCenter"
	_title_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_title_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_center.visible = false
	_root.add_child(_title_center)

	_title_box = VBoxContainer.new()
	_title_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_title_box.add_theme_constant_override("separation", 8)
	_title_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_center.add_child(_title_box)

	_title_label = Label.new()
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_label.add_theme_font_size_override("font_size", 56)
	_title_label.add_theme_color_override("font_color", Color(0.97, 0.94, 0.86))
	_title_label.add_theme_color_override("font_outline_color", Color(0.04, 0.04, 0.06, 0.95))
	_title_label.add_theme_constant_override("outline_size", 10)
	_title_box.add_child(_title_label)

	_tagline_label = Label.new()
	_tagline_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tagline_label.add_theme_font_size_override("font_size", 22)
	_tagline_label.add_theme_color_override("font_color", Color(0.94, 0.72, 0.36))
	_tagline_label.add_theme_color_override("font_outline_color", Color(0.04, 0.04, 0.06, 0.9))
	_tagline_label.add_theme_constant_override("outline_size", 6)
	_title_box.add_child(_tagline_label)

	_subtitle_panel = PanelContainer.new()
	_subtitle_panel.name = "SubtitlePanel"
	_subtitle_panel.anchor_left = 0.16
	_subtitle_panel.anchor_right = 0.84
	_subtitle_panel.anchor_top = 0.80
	_subtitle_panel.anchor_bottom = 0.89
	_subtitle_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_subtitle_panel.visible = false
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.03, 0.04, 0.06, 0.78)
	panel_style.border_color = Color(0.92, 0.70, 0.32, 0.65)
	panel_style.set_border_width_all(1)
	panel_style.set_corner_radius_all(6)
	panel_style.content_margin_left = 20.0
	panel_style.content_margin_right = 20.0
	panel_style.content_margin_top = 10.0
	panel_style.content_margin_bottom = 10.0
	_subtitle_panel.add_theme_stylebox_override("panel", panel_style)
	_root.add_child(_subtitle_panel)

	var sub_vbox := VBoxContainer.new()
	sub_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	sub_vbox.add_theme_constant_override("separation", 4)
	sub_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_subtitle_panel.add_child(sub_vbox)

	_speaker_label = Label.new()
	_speaker_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_speaker_label.add_theme_font_size_override("font_size", 16)
	_speaker_label.add_theme_color_override("font_color", Color(0.96, 0.74, 0.34))
	sub_vbox.add_child(_speaker_label)

	_subtitle_label = Label.new()
	_subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_subtitle_label.add_theme_font_size_override("font_size", 22)
	_subtitle_label.add_theme_color_override("font_color", Color(0.96, 0.96, 0.98))
	sub_vbox.add_child(_subtitle_label)

	_skip_hint = Label.new()
	_skip_hint.name = "SkipHint"
	_skip_hint.text = "SPACE / ESC  —  Skip"
	_skip_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_skip_hint.anchor_left = 0.65
	_skip_hint.anchor_right = 0.97
	_skip_hint.anchor_top = 0.925
	_skip_hint.anchor_bottom = 0.975
	_skip_hint.add_theme_font_size_override("font_size", 17)
	_skip_hint.add_theme_color_override("font_color", Color(0.86, 0.88, 0.94, 0.82))
	_skip_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_skip_hint.visible = false
	_root.add_child(_skip_hint)

	_fade_curtain = ColorRect.new()
	_fade_curtain.name = "FadeCurtain"
	_fade_curtain.color = Color(0.0, 0.0, 0.0, 0.0)
	_fade_curtain.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade_curtain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_fade_curtain)


func is_overlay_active() -> bool:
	return _active


func activate_cinematic(title_text: String = "", letterbox_ratio: float = 0.11, skippable: bool = true) -> void:
	_build_ui()
	_kill_tweens()
	stop_video()
	_active = true
	_video_mode = false
	_skippable = skippable
	_elapsed = 0.0
	visible = true

	var ratio: float = clampf(letterbox_ratio, 0.0, 0.22)
	_top_bar.visible = true
	_bottom_bar.visible = true
	_bar_tween = create_tween()
	_bar_tween.set_parallel(true)
	_bar_tween.tween_property(_top_bar, "anchor_bottom", ratio, 0.24)
	_bar_tween.tween_property(_bottom_bar, "anchor_top", 1.0 - ratio, 0.24)

	set_subtitle("", "")
	set_title_card(title_text, "", not title_text.is_empty())
	_skip_hint.visible = _skippable


func set_subtitle(speaker: String, subtitle: String) -> void:
	_build_ui()
	var has_text: bool = not subtitle.strip_edges().is_empty()
	_subtitle_panel.visible = has_text
	if has_text:
		_speaker_label.text = speaker.strip_edges().to_upper()
		_speaker_label.visible = not _speaker_label.text.is_empty()
		_subtitle_label.text = subtitle


func set_title_card(title_text: String, tagline_text: String = "", visible_flag: bool = true) -> void:
	_build_ui()
	_title_label.text = title_text
	_tagline_label.text = tagline_text
	_tagline_label.visible = not tagline_text.strip_edges().is_empty()
	_title_center.visible = visible_flag and not title_text.strip_edges().is_empty()


func start_video(stream: VideoStream, title_text: String = "", tagline_text: String = "", skippable: bool = true) -> bool:
	_build_ui()
	if stream == null:
		return false
	_kill_tweens()
	_active = true
	_video_mode = true
	_skippable = skippable
	_elapsed = 0.0
	visible = true

	_top_bar.visible = false
	_bottom_bar.visible = false
	_subtitle_panel.visible = false
	_video_backdrop.visible = true
	_video_player.visible = true
	_video_player.stream = stream
	_video_player.play()
	set_title_card(title_text, tagline_text, not title_text.is_empty())
	_skip_hint.visible = _skippable
	return true


func stop_video() -> void:
	if is_instance_valid(_video_player):
		if _video_player.is_playing():
			_video_player.stop()
		_video_player.stream = null
		_video_player.visible = false
	if is_instance_valid(_video_backdrop):
		_video_backdrop.visible = false
	_video_mode = false


func set_fade_alpha(alpha: float) -> void:
	_build_ui()
	if is_instance_valid(_fade_tween):
		_fade_tween.kill()
		_fade_tween = null
	_fade_curtain.color.a = clampf(alpha, 0.0, 1.0)


func fade_to(target_alpha: float, duration: float = 0.25) -> Tween:
	_build_ui()
	if is_instance_valid(_fade_tween):
		_fade_tween.kill()
	var clamped: float = clampf(target_alpha, 0.0, 1.0)
	if duration <= 0.001:
		_fade_curtain.color.a = clamped
		return null
	_fade_tween = create_tween()
	_fade_tween.tween_property(_fade_curtain, "color:a", clamped, duration)
	return _fade_tween


func deactivate() -> void:
	_active = false
	_skippable = true
	_elapsed = 0.0
	_kill_tweens()
	stop_video()
	if is_instance_valid(_top_bar):
		_top_bar.anchor_bottom = 0.0
		_top_bar.visible = false
	if is_instance_valid(_bottom_bar):
		_bottom_bar.anchor_top = 1.0
		_bottom_bar.visible = false
	if is_instance_valid(_subtitle_panel):
		_subtitle_panel.visible = false
	if is_instance_valid(_title_center):
		_title_center.visible = false
	if is_instance_valid(_skip_hint):
		_skip_hint.visible = false
	if is_instance_valid(_fade_curtain):
		_fade_curtain.color.a = 0.0
	visible = false


func _process(delta: float) -> void:
	if not _active:
		return
	_elapsed += delta
	if is_instance_valid(_skip_hint) and _skip_hint.visible:
		_skip_hint.modulate.a = 0.55 + 0.35 * sin(_elapsed * 3.2)


func _input(event: InputEvent) -> void:
	if not _active or not _skippable or _elapsed < SKIP_GUARD_SEC:
		return
	var triggered: bool = false
	if InputMap.has_action("ui_cancel") and event.is_action_pressed("ui_cancel", false):
		triggered = true
	elif event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo and ke.keycode == KEY_SPACE:
			triggered = true
	if triggered:
		var vp: Viewport = get_viewport()
		if vp != null:
			vp.set_input_as_handled()
		skip_requested.emit()


func _on_video_finished() -> void:
	if not _video_mode:
		return
	video_finished.emit()


func _kill_tweens() -> void:
	if is_instance_valid(_fade_tween):
		_fade_tween.kill()
		_fade_tween = null
	if is_instance_valid(_bar_tween):
		_bar_tween.kill()
		_bar_tween = null
