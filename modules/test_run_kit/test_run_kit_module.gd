extends "res://scripts/core/activity_module.gd"

## Iron Bay test-run kit (Dec 11 2026):
##  - controls card at launch (hides on any key / click; F1 or H brings it back)
##  - F3 (or `) performance overlay: FPS, frame ms, GPU ms, draw calls, primitives, VRAM, preset, 3D scale
##  - F4 (or G) cycles graphics presets LOW / MEDIUM / HIGH / ULTRA (GraphicsQualityManager)
##  - "Restart Scene" button injected into the HUD's Esc pause overlay (reload_current_scene)
##  - safety respawn to the nearest road: fell below y = -3, car sank in the sea, or car stuck upside down
##  - on-foot WASD follows the orbit camera (Player._yaw synced to IronBayCameraRig every tick)

const BenchScript = preload("res://modules/test_run_kit/trk_bench.gd")
const RESPAWN_Y_FOOT := -3.0
const RESPAWN_Y_VEHICLE := -1.6
const FLIP_RESPAWN_SEC := 3.0
## [x, z_min, z_max] centre lines of the north-south roads (aligned 7x6 grid + 10x Megamap highways)
const NS_ROADS := [[-38.0, -171.0, 213.0], [0.0, -171.0, 213.0], [36.0, -171.0, 213.0], [110.0, -171.0, 213.0], [184.0, -171.0, 213.0], [258.0, -171.0, 213.0], [332.0, -171.0, 213.0], [-680.0, -600.0, 500.0], [-880.0, 520.0, 910.0], [140.0, 420.0, 1060.0], [740.0, 500.0, 1080.0]]
## [z, x_min, x_max] centre lines of the east-west roads (aligned 7x6 grid + causeway + 10x Megamap highways)
const EW_ROADS := [[-164.0, -45.0, 339.0], [-90.0, -45.0, 339.0], [-16.0, -45.0, 339.0],
	[58.0, -45.0, 339.0], [132.0, -45.0, 339.0], [206.0, -45.0, 339.0], [185.0, -74.0, -31.0], [60.0, 520.0, 705.0], [-460.0, -160.0, 445.0], [-620.0, -740.0, -380.0], [-620.0, 420.0, 1140.0], [640.0, -600.0, 620.0]]
const CONTROLS := [
	["Walk / drive", "W A S D", "Left stick"],
	["Accelerate / brake-reverse", "W / S", "RT / LT"],
	["Sprint / nitro", "Shift", "LB  (or click L stick)"],
	["Jump / Handbrake / Parachute (air)", "Space", "A  /  B or RB"],
	["Enter / exit car", "F  or  E", "Y"],
	["Flip car upright", "R", "X"],
	["Camera look / First-Person", "RMB  /  Q", "Right stick"],
	["Fire / Aim / Reload", "LMB / V / T", "RT / LT / X"],
	["Buy & enter buildings", "B", "keyboard only"],
	["Shops / Valet / Directory / Climb", "O", "keyboard only"],
	["Flying EV Hover-Flight / Descend", "P  /  I", "keyboard only"],
	["Mission Board / FPS Zombies", "M  /  Z  (U buy)", "keyboard only"],
	["10x Megamap Outer Ops / Saucer", "=", "keyboard only"],
	["Waterfront Sports (Hoops/QB)", "J  /  N", "keyboard only"],
	["Car Radio / Weather / 24h Cycle", ". ,  /  -  /  F12", "keyboard only"],
	["Day / Sunset / Night looks", "Shift+F10  /  L", "D-pad up"],
	["Performance / Graphics", "F3 (`)  /  F4 (G)", "D-pad down / left"],
	["Clubs & crew menu", "Tab", "D-pad right"],
	["Show this card / Pause", "F1 (H)  /  Esc", "View / Menu"],
	["Police chase / clear wanted", "K / C", "keyboard only"],
]

var _world: Node3D = null
var _player: CharacterBody3D = null
var _state_machine: Node = null
var _card_shown_once: bool = false
var _flip_t: float = 0.0

var _card_layer: CanvasLayer = null
var _card_hint: Label = null
var _card_t: float = 0.0

var _stats_layer: CanvasLayer = null
var _stats_label: Label = null
var _stats_t: float = 0.0
var _frame_acc: float = 0.0
var _frame_n: int = 0
var _bench_node: Node = null


func _init() -> void:
	module_id = "test_run_kit"
	display_name = "Test Run Kit"


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_stats_overlay()
	_build_controls_card()


func register_world_nodes(root: Node) -> void:
	_world = root as Node3D
	_player = root.get_node_or_null("Player") as CharacterBody3D
	_state_machine = root.get_node_or_null("Systems/StateMachine")
	_flip_t = 0.0
	_inject_restart_button(root)
	var user_args: PackedStringArray = OS.get_cmdline_user_args()
	if user_args.has("--bench") or user_args.has("--qa-bench"):
		_card_shown_once = true
		_set_card_visible(false)
		if user_args.has("--bench") and not is_instance_valid(_bench_node):
			_bench_node = BenchScript.new()
			_bench_node.name = "IronBayBench"
			add_child(_bench_node)
			_bench_node.call("configure", _world, user_args)
	elif not _card_shown_once:
		_card_shown_once = true
		_set_card_visible(true)


# ---------------------------------------------------------------- input

func _input(event: InputEvent) -> void:
	var key_down: bool = event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo
	if is_instance_valid(_card_layer) and _card_layer.visible:
		var click: bool = event is InputEventMouseButton and (event as InputEventMouseButton).pressed
		if event is InputEventJoypadButton and (event as InputEventJoypadButton).pressed:
			# View is handled by gamepad_bridge as F1 (toggles the card itself)
			click = click or (event as InputEventJoypadButton).button_index != JOY_BUTTON_BACK
		var kc0: int = (event as InputEventKey).keycode if key_down else 0
		if (key_down and kc0 != KEY_F1 and kc0 != KEY_H) or click:
			_set_card_visible(false)
	if not key_down:
		return
	# Mac keyboards send F1-F4 as media keys unless Fn is held, so each has a letter alternative.
	match (event as InputEventKey).keycode:
		KEY_F1, KEY_H:
			_set_card_visible(not _card_layer.visible)
			get_viewport().set_input_as_handled()
		KEY_F3, KEY_QUOTELEFT:
			_stats_layer.visible = not _stats_layer.visible
			_stats_t = 0.0
			get_viewport().set_input_as_handled()
		KEY_F4, KEY_G:
			var qm: Node = get_tree().get_first_node_in_group(&"graphics_quality")
			if qm and qm.has_method("cycle_quality"):
				var qname: String = str(qm.call("cycle_quality"))
				_toast("Graphics preset: %s" % qname, 2.0)
				_stats_t = 0.0
			get_viewport().set_input_as_handled()


# ---------------------------------------------------------------- per-frame

func _process(delta: float) -> void:
	if is_instance_valid(_card_layer) and _card_layer.visible:
		_card_t += delta
		_card_hint.modulate.a = 0.55 + 0.45 * sin(_card_t * 4.0)
	if is_instance_valid(_stats_layer) and _stats_layer.visible:
		_frame_acc += delta
		_frame_n += 1
		_stats_t -= delta
		if _stats_t <= 0.0:
			_stats_t = 0.25
			_refresh_stats()


func _physics_process(delta: float) -> void:
	if get_tree().paused or not is_instance_valid(_player):
		return
	_sync_walk_yaw_to_camera()
	_check_safety(delta)


func _sync_walk_yaw_to_camera() -> void:
	if bool(_player.get("in_vehicle")):
		return
	var rig: Node = get_tree().get_first_node_in_group(&"camera_rig")
	if rig == null:
		return
	var yaw_node: Variant = rig.get("yaw")
	if is_instance_valid(yaw_node) and yaw_node is Node3D:
		_player.set("_yaw", (yaw_node as Node3D).global_rotation.y)


func _check_safety(delta: float) -> void:
	var veh: VehicleBody3D = _active_vehicle()
	if veh != null:
		var up_dot: float = veh.global_transform.basis.y.dot(Vector3.UP)
		if up_dot < 0.25 and veh.linear_velocity.length() < 3.0:
			_flip_t += delta
		else:
			_flip_t = 0.0
		if veh.global_position.y < RESPAWN_Y_VEHICLE or _flip_t > FLIP_RESPAWN_SEC:
			_flip_t = 0.0
			_respawn_vehicle(veh)
		return
	_flip_t = 0.0
	if _player.global_position.y < RESPAWN_Y_FOOT:
		var r: Dictionary = _nearest_road_point(_player.global_position)
		_player.global_position = (r["pos"] as Vector3) + Vector3(0.0, 0.3, 0.0)
		_player.velocity = Vector3.ZERO
		_player.reset_physics_interpolation()
		_toast("Respawned at the nearest road", 2.0)


func _respawn_vehicle(veh: VehicleBody3D) -> void:
	var r: Dictionary = _nearest_road_point(veh.global_position)
	var dir: Vector3 = r["dir"] as Vector3
	var fwd: Vector3 = veh.global_transform.basis.z
	if Vector2(fwd.x, fwd.z).dot(Vector2(dir.x, dir.z)) < 0.0:
		dir = -dir
	var pos: Vector3 = r["pos"] as Vector3
	veh.global_transform = Transform3D(Basis(Vector3.UP, atan2(dir.x, dir.z)), Vector3(pos.x, 0.45, pos.z))
	veh.linear_velocity = Vector3.ZERO
	veh.angular_velocity = Vector3.ZERO
	veh.reset_physics_interpolation()
	_toast("Car recovered to the nearest road", 2.0)


func _nearest_road_point(p: Vector3) -> Dictionary:
	var best_d: float = INF
	var best_pos := Vector3.ZERO
	var best_dir := Vector3(0.0, 0.0, 1.0)
	for r in NS_ROADS:
		var z: float = clampf(p.z, float(r[1]), float(r[2]))
		var d: float = Vector2(p.x - float(r[0]), p.z - z).length()
		if d < best_d:
			best_d = d
			best_pos = Vector3(float(r[0]), 0.0, z)
			best_dir = Vector3(0.0, 0.0, 1.0)
	for r in EW_ROADS:
		var x: float = clampf(p.x, float(r[1]), float(r[2]))
		var d: float = Vector2(p.x - x, p.z - float(r[0])).length()
		if d < best_d:
			best_d = d
			best_pos = Vector3(x, 0.0, float(r[0]))
			best_dir = Vector3(1.0, 0.0, 0.0)
	return {"pos": best_pos, "dir": best_dir}


func _active_vehicle() -> VehicleBody3D:
	if not is_instance_valid(_state_machine):
		return null
	if int(_state_machine.get("current_state")) != 1:
		return null
	var v: Variant = _state_machine.get("active_vehicle")
	if is_instance_valid(v) and v is VehicleBody3D:
		return v as VehicleBody3D
	return null


# ---------------------------------------------------------------- pause restart

func _inject_restart_button(root: Node) -> void:
	var vbox: Node = root.get_node_or_null("UI/HUDMinimal/Root/PauseOverlay/Center/Panel/VBox")
	if vbox == null or vbox.get_node_or_null("RestartButton") != null:
		return
	var btn := Button.new()
	btn.name = "RestartButton"
	btn.text = "Restart Scene"
	btn.process_mode = Node.PROCESS_MODE_ALWAYS
	btn.pressed.connect(_restart_scene)
	vbox.add_child(btn)
	var resume: Node = vbox.get_node_or_null("ResumeButton")
	if resume:
		vbox.move_child(btn, resume.get_index() + 1)


func _restart_scene() -> void:
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var eb: Node = get_node_or_null("/root/EventBus")
	if eb:
		eb.emit_signal("pause_toggled", false)
	get_tree().call_deferred("reload_current_scene")


# ---------------------------------------------------------------- stats overlay

func _build_stats_overlay() -> void:
	_stats_layer = CanvasLayer.new()
	_stats_layer.name = "PerfOverlay"
	_stats_layer.layer = 40
	_stats_layer.visible = false
	add_child(_stats_layer)
	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	panel.offset_left = -330.0
	panel.offset_right = -16.0
	panel.offset_top = 60.0
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _panel_style(Color(0.03, 0.04, 0.08, 0.82), Color(0.1, 0.9, 1.0, 0.8), 8))
	_stats_layer.add_child(panel)
	_stats_label = Label.new()
	_stats_label.add_theme_font_size_override("font_size", 15)
	_stats_label.add_theme_constant_override("line_spacing", 2)
	panel.add_child(_stats_label)


func _refresh_stats() -> void:
	var fps: float = Performance.get_monitor(Performance.TIME_FPS)
	var frame_ms: float = 1000.0 * _frame_acc / float(maxi(_frame_n, 1))
	_frame_acc = 0.0
	_frame_n = 0
	var draws: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var prims: float = Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	var vram_mb: float = Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0
	var lines := PackedStringArray()
	lines.append("FPS  %d      frame  %.1f ms" % [int(round(fps)), frame_ms])
	var qm: Node = get_tree().get_first_node_in_group(&"graphics_quality")
	if qm and qm.has_method("get_stats"):
		var st: Dictionary = qm.call("get_stats")
		lines.append("GPU  %.1f ms      3D scale  %d%%" % [float(st.get("gpu_ms", 0.0)), int(round(float(st.get("render_scale", 1.0)) * 100.0))])
		lines.append("Preset  %s   SDFGI %s   VolFog %s" % [str(st.get("quality", "?")), "on" if bool(st.get("sdfgi", false)) else "off", "on" if bool(st.get("volumetric_fog", false)) else "off"])
	lines.append("Draw calls  %d      prims  %.2f M" % [draws, prims / 1000000.0])
	lines.append("VRAM  %d MB      (F3/` hide, F4/G preset)" % int(vram_mb))
	_stats_label.text = "\n".join(lines)
	var col := Color(0.35, 1.0, 0.55)
	if fps < 45.0:
		col = Color(1.0, 0.35, 0.35)
	elif fps < 58.0:
		col = Color(1.0, 0.85, 0.3)
	_stats_label.add_theme_color_override("font_color", col)


# ---------------------------------------------------------------- controls card

func _build_controls_card() -> void:
	_card_layer = CanvasLayer.new()
	_card_layer.name = "ControlsCard"
	_card_layer.layer = 35
	_card_layer.visible = false
	add_child(_card_layer)
	var dim := ColorRect.new()
	dim.color = Color(0.0, 0.0, 0.0, 0.35)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_layer.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_layer.add_child(center)
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _panel_style(Color(0.05, 0.04, 0.12, 0.93), Color(1.0, 0.36, 0.72, 0.95), 18))
	center.add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	panel.add_child(vb)
	var title := Label.new()
	title.text = "IRON BAY  -  TEST RUN"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 30)
	title.add_theme_color_override("font_color", Color(1.0, 0.42, 0.76))
	vb.add_child(title)
	var sub := Label.new()
	sub.text = "Follow the glowing beacon: Coastal Strip Run, then Dockside Hauler Pickup"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 15)
	sub.add_theme_color_override("font_color", Color(0.55, 0.92, 1.0))
	vb.add_child(sub)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 28)
	grid.add_theme_constant_override("v_separation", 4)
	vb.add_child(grid)
	var head_cols: Array[Color] = [Color(0.7, 0.72, 0.8), Color(1.0, 0.84, 0.3), Color(0.45, 1.0, 0.6)]
	var headers: Array[String] = ["ACTION", "KEYBOARD", "XBOX CONTROLLER"]
	for i in range(3):
		var h := Label.new()
		h.text = headers[i]
		h.add_theme_font_size_override("font_size", 13)
		h.add_theme_color_override("font_color", head_cols[i])
		grid.add_child(h)
	for row in CONTROLS:
		var row_cols: Array[Color] = [Color(0.96, 0.96, 0.94), Color(1.0, 0.84, 0.3), Color(0.45, 1.0, 0.6)]
		for i in range(3):
			var cell := Label.new()
			cell.text = str(row[i])
			cell.add_theme_font_size_override("font_size", 16)
			cell.add_theme_color_override("font_color", row_cols[i])
			grid.add_child(cell)
	_card_hint = Label.new()
	_card_hint.text = "Press any key or controller button to start"
	_card_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_card_hint.add_theme_font_size_override("font_size", 18)
	_card_hint.add_theme_color_override("font_color", Color(0.4, 1.0, 0.65))
	vb.add_child(_card_hint)


func _set_card_visible(v: bool) -> void:
	if is_instance_valid(_card_layer):
		_card_layer.visible = v
		_card_t = 0.0


func _panel_style(bg: Color, border: Color, pad: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(12)
	sb.content_margin_left = pad + 6
	sb.content_margin_right = pad + 6
	sb.content_margin_top = pad
	sb.content_margin_bottom = pad
	return sb


func _toast(msg: String, secs: float) -> void:
	var eb: Node = get_node_or_null("/root/EventBus")
	if eb and eb.has_method("notify"):
		eb.call("notify", msg, secs)
