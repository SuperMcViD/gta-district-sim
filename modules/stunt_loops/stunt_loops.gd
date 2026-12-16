extends "res://scripts/core/activity_module.gd"
class_name StuntLoopsModule

## Task 4: District Stunt & Time-Trial Checkpoint Loops v1.0.0.
## Zero frozen core edits; --disable-module=stunt_loops safe; zero inline signal lambdas.
## - Reuses MissionRunner's step_id -> next_step_id + DataLoader.arr_to_vec3 zone_id lookup pattern.
## - All zones strictly enforce x >= -47.0 so trimmed coastal geometry and m01..m03 missions are untouched.
## - Press "'" (Apostrophe / stunt_loops_menu) to pick any loop or abort an active run; pooled 3D checkpoint ring.

const VERSION: String = "1.0.0"
const COURSES_PATH: String = "res://modules/stunt_loops/stunt_courses.json"
const MENU_ACTION: String = "stunt_loops_menu"
const MIN_ALLOWED_X: float = -47.0

var _world: Node = null
var _player: CharacterBody3D = null
var _state_machine: Node = null

var _zones: Dictionary = {}
var _courses: Array = []
var _best_times: Dictionary = {}   # course_id -> float (seconds)

var _active_course: Dictionary = {}
var _steps: Array = []
var _current_index: int = -1
var _elapsed_sec: float = 0.0
var _time_remaining: float = 0.0
var _air_bonus_sec: float = 0.0
var _airborne_t: float = 0.0
var _is_running: bool = false

# Pooled zero-churn 3D checkpoint markers + start beacons
var _markers_holder: Node3D = null
var _active_gate: Node3D = null
var _active_gate_lbl: Label3D = null
var _next_preview_gate: Node3D = null

# UI elements
var _hud: CanvasLayer = null
var _timer_panel: PanelContainer = null
var _timer_lbl: Label = null
var _modal: PanelContainer = null
var _modal_rows: VBoxContainer = null
var _menu_open: bool = false
var _initialized: bool = false


func _init() -> void:
	module_id = "stunt_loops"
	display_name = "District Stunt & Time-Trial Loops"
	version = VERSION


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	module_init()


func module_init() -> void:
	if _initialized:
		return
	_initialized = true
	_ensure_input_action()
	_load_courses_json()
	_load_from_save_manager()
	_build_hud()
	print("StuntLoops v%s: module loaded (%d courses, all zones x >= -47; press [ ' ] for Time-Trial Menu)" % [VERSION, _courses.size()])


func module_shutdown() -> void:
	if not _initialized:
		return
	_initialized = false
	_is_running = false
	if is_instance_valid(_markers_holder):
		_markers_holder.queue_free()
		_markers_holder = null
	if is_instance_valid(_hud):
		_hud.queue_free()
		_hud = null


func _exit_tree() -> void:
	module_shutdown()


func register_world_nodes(root: Node) -> void:
	_world = root
	call_deferred("_bind_world")


func save_state() -> Dictionary:
	return {"best_times": _best_times.duplicate(true)}


func load_state(data: Dictionary) -> void:
	if data.get("best_times") is Dictionary:
		_best_times = (data["best_times"] as Dictionary).duplicate(true)


func _bind_world() -> void:
	if not is_inside_tree() or not is_instance_valid(_world):
		return
	var tree := get_tree()
	if tree == null:
		return
	_player = tree.get_first_node_in_group("player") as CharacterBody3D
	_state_machine = tree.get_first_node_in_group("game_state_machine")
	_build_world_markers()


func _ensure_input_action() -> void:
	if not InputMap.has_action(MENU_ACTION):
		InputMap.add_action(MENU_ACTION)
		var ev := InputEventKey.new()
		ev.keycode = KEY_APOSTROPHE
		InputMap.action_add_event(MENU_ACTION, ev)


func _load_courses_json() -> void:
	if not FileAccess.file_exists(COURSES_PATH):
		return
	var f: FileAccess = FileAccess.open(COURSES_PATH, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if not (parsed is Dictionary):
		return
	var d := parsed as Dictionary
	var raw_zones: Variant = d.get("zones", {})
	if raw_zones is Dictionary:
		_zones.clear()
		for zid in (raw_zones as Dictionary).keys():
			var zspec: Dictionary = (raw_zones[zid] as Dictionary).duplicate(true)
			var parr: Variant = zspec.get("pos", [0.0, 0.4, 0.0])
			var pt: Vector3 = DataLoader.arr_to_vec3(parr, Vector3.ZERO)
			# Hard constraint enforcement: clamp every zone to x >= -47.0
			pt.x = maxf(pt.x, MIN_ALLOWED_X)
			zspec["vec3"] = pt
			_zones[str(zid)] = zspec
	var raw_courses: Variant = d.get("courses", [])
	if raw_courses is Array:
		_courses = (raw_courses as Array).duplicate(true)


func _load_from_save_manager() -> void:
	var sm: Node = get_node_or_null("/root/SaveManager")
	if sm != null and sm.has_method("get_module_state"):
		var st: Dictionary = sm.call("get_module_state", module_id, {}) as Dictionary
		load_state(st)


func _persist_to_save_manager() -> void:
	var sm: Node = get_node_or_null("/root/SaveManager")
	if sm != null:
		if sm.has_method("set_module_state"):
			sm.call("set_module_state", module_id, save_state())
		if sm.has_method("save_game"):
			sm.call("save_game")


# ======================================================================
# Course Lifecycle (MissionRunner step_id -> next_step_id + zone_id pattern)
# ======================================================================

func start_course(course_id: String, teleport_to_start: bool = true) -> bool:
	var found: Dictionary = {}
	for c in _courses:
		if c is Dictionary and str((c as Dictionary).get("course_id", "")) == course_id:
			found = c as Dictionary
			break
	if found.is_empty():
		return false
	var raw_steps: Variant = found.get("steps", [])
	if not (raw_steps is Array) or (raw_steps as Array).is_empty():
		return false

	_active_course = found
	_steps = raw_steps as Array
	_current_index = 0
	_elapsed_sec = 0.0
	_air_bonus_sec = 0.0
	_airborne_t = 0.0
	_time_remaining = float(found.get("time_limit_sec", 90.0))
	_is_running = true

	if teleport_to_start:
		var start_zid: String = str(found.get("start_zone_id", ""))
		var start_zone: Dictionary = _lookup_zone(start_zid)
		var first_zone: Dictionary = _lookup_zone(str((_steps[0] as Dictionary).get("zone_id", "")))
		if not start_zone.is_empty():
			_place_actor_at_start(start_zone["vec3"] as Vector3, first_zone.get("vec3", Vector3.FORWARD) as Vector3)

	_sync_checkpoint_visuals()
	if is_instance_valid(_timer_panel):
		_timer_panel.visible = true

	var eb: Node = get_node_or_null("/root/EventBus")
	if eb != null:
		if eb.has_signal("activity_started"):
			eb.emit_signal("activity_started", module_id, str(found.get("title", course_id)))
		if eb.has_method("notify"):
			eb.call("notify", "TIME-TRIAL STARTED: %s! Hit all %d checkpoints!" % [str(found.get("title", course_id)), _steps.size()], 3.2)
	return true


func abort_course(reason: String = "Aborted") -> void:
	if not _is_running:
		return
	_is_running = false
	if is_instance_valid(_active_gate):
		_active_gate.visible = false
	if is_instance_valid(_next_preview_gate):
		_next_preview_gate.visible = false
	if is_instance_valid(_timer_panel):
		_timer_panel.visible = false
	var eb: Node = get_node_or_null("/root/EventBus")
	if eb != null and eb.has_method("notify"):
		eb.call("notify", "Time-Trial ended (%s)" % reason, 2.5)


func _unhandled_input(event: InputEvent) -> void:
	if not is_inside_tree():
		return
	var toggle_hit: bool = false
	if InputMap.has_action(MENU_ACTION) and event.is_action_pressed(MENU_ACTION, false):
		toggle_hit = true
	elif event is InputEventKey:
		var ek := event as InputEventKey
		if ek.pressed and not ek.echo and ek.keycode == KEY_APOSTROPHE:
			toggle_hit = true
		elif _menu_open and ek.pressed and not ek.echo and ek.keycode == KEY_ESCAPE:
			_set_menu_open(false)
			get_viewport().set_input_as_handled()
			return
	if toggle_hit:
		_set_menu_open(not _menu_open)
		get_viewport().set_input_as_handled()


func _physics_process(delta: float) -> void:
	if get_tree().paused or not _is_running:
		return
	if _current_index < 0 or _current_index >= _steps.size():
		return

	_elapsed_sec += delta
	_time_remaining = maxf(0.0, _time_remaining - delta)
	if is_zero_approx(_time_remaining):
		abort_course("Time expired")
		return

	var actor: Node3D = _get_active_actor()
	if actor == null:
		return

	# Track stunt airtime split-time reduction (-0.5s clock bonus per 0.6s jump!)
	if actor is VehicleBody3D:
		var airborne: bool = _is_vehicle_airborne(actor as VehicleBody3D)
		if airborne:
			_airborne_t += delta
		else:
			if _airborne_t >= 0.60:
				var bonus: float = minf(2.5, roundf(_airborne_t * 0.85 * 10.0) / 10.0)
				_air_bonus_sec += bonus
				var eb: Node = get_node_or_null("/root/EventBus")
				if eb != null and eb.has_method("notify"):
					eb.call("notify", "STUNT AIR BONUS: -%.1fs split time!" % bonus, 1.8)
			_airborne_t = 0.0

	if is_instance_valid(_active_gate):
		_active_gate.rotation.y += delta * 1.4

	var step: Dictionary = _steps[_current_index] as Dictionary
	var zone: Dictionary = _lookup_zone(str(step.get("zone_id", "")))
	if zone.is_empty():
		abort_course("Missing zone_id")
		return

	var target_pos: Vector3 = zone["vec3"] as Vector3
	var radius_m: float = float(zone.get("radius_m", 8.5))
	var dist: float = actor.global_position.distance_to(target_pos)

	_update_timer_hud(str(zone.get("label", "Checkpoint")), dist)

	if dist <= radius_m:
		_advance_step()


func _advance_step() -> void:
	var cur_step: Dictionary = _steps[_current_index] as Dictionary
	var next_id: Variant = cur_step.get("next_step_id", null)
	if next_id == null or str(next_id).is_empty():
		_complete_course()
		return

	var found_idx: int = -1
	for i in range(_steps.size()):
		if str((_steps[i] as Dictionary).get("step_id", "")) == str(next_id):
			found_idx = i
			break
	if found_idx == -1:
		abort_course("Invalid next_step_id")
		return

	_current_index = found_idx
	_sync_checkpoint_visuals()


func _complete_course() -> void:
	_is_running = false
	if is_instance_valid(_active_gate):
		_active_gate.visible = false
	if is_instance_valid(_next_preview_gate):
		_next_preview_gate.visible = false
	if is_instance_valid(_timer_panel):
		_timer_panel.visible = false

	var cid: String = str(_active_course.get("course_id", "course"))
	var title: String = str(_active_course.get("title", cid))
	var net_time: float = maxf(5.0, _elapsed_sec - _air_bonus_sec)
	var gold_sec: float = float(_active_course.get("gold_sec", 48.0))
	var is_gold: bool = net_time <= gold_sec
	var reward: int = int(_active_course.get("reward_cash", 1200)) + (int(_active_course.get("gold_bonus_cash", 600)) if is_gold else 0)

	var prev_best: float = float(_best_times.get(cid, 99999.0))
	var new_pb: bool = net_time < prev_best
	if new_pb:
		_best_times[cid] = snappedf(net_time, 0.01)
		_persist_to_save_manager()

	var sm: Node = get_node_or_null("/root/SaveManager")
	if sm != null and sm.has_method("add_cash"):
		sm.call("add_cash", reward)

	var eb: Node = get_node_or_null("/root/EventBus")
	if eb != null:
		if eb.has_signal("activity_completed"):
			eb.emit_signal("activity_completed", module_id, cid, reward)
		if eb.has_method("notify"):
			var medal: String = "GOLD" if is_gold else "CLEAR"
			var pb_tag: String = " [NEW PB!]" if new_pb else ""
			eb.call("notify", "%s! %s in %.2fs%s (+$%d)" % [medal, title, net_time, pb_tag, reward], 4.2)


func _lookup_zone(zone_id: String) -> Dictionary:
	if _zones.has(zone_id) and _zones[zone_id] is Dictionary:
		return _zones[zone_id] as Dictionary
	return {}


func _get_active_actor() -> Node3D:
	if is_instance_valid(_state_machine) and int(_state_machine.get("current_state")) == 1:
		var av: Variant = _state_machine.get("active_vehicle")
		if av is Node3D and is_instance_valid(av):
			return av as Node3D
	if is_instance_valid(_player) and bool(_player.get("in_vehicle")):
		var cv: Variant = _player.get("current_vehicle")
		if cv is Node3D and is_instance_valid(cv):
			return cv as Node3D
	return _player


func _place_actor_at_start(start_pos: Vector3, look_target: Vector3) -> void:
	var actor: Node3D = _get_active_actor()
	if actor == null:
		return
	var safe_pos := Vector3(maxf(start_pos.x, MIN_ALLOWED_X), maxf(start_pos.y, 0.55), start_pos.z)
	var dir := Vector3(look_target.x - safe_pos.x, 0.0, look_target.z - safe_pos.z)
	if dir.length_squared() < 0.01:
		dir = Vector3(0.0, 0.0, 1.0)
	dir = dir.normalized()
	var yaw: float = atan2(dir.x, dir.z)
	var xf := Transform3D(Basis(Vector3.UP, yaw), safe_pos)
	actor.global_transform = xf
	if actor is RigidBody3D:
		var rb := actor as RigidBody3D
		rb.linear_velocity = Vector3.ZERO
		rb.angular_velocity = Vector3.ZERO
		PhysicsServer3D.body_set_state(rb.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, xf)
		PhysicsServer3D.body_set_state(rb.get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)
		PhysicsServer3D.body_set_state(rb.get_rid(), PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
	elif actor is CharacterBody3D:
		(actor as CharacterBody3D).velocity = Vector3.ZERO
	actor.reset_physics_interpolation()


func _is_vehicle_airborne(veh: VehicleBody3D) -> bool:
	var total: int = 0
	var touching: int = 0
	for c in veh.get_children():
		if c is VehicleWheel3D:
			total += 1
			if (c as VehicleWheel3D).is_in_contact():
				touching += 1
	return total > 0 and touching == 0


# ======================================================================
# Pooled 3D Checkpoint Markers & Iron Bay UI (zero lambdas!)
# ======================================================================

func _build_world_markers() -> void:
	if is_instance_valid(_markers_holder):
		_markers_holder.queue_free()
	_markers_holder = Node3D.new()
	_markers_holder.name = "StuntLoopsMarkers"
	_world.add_child(_markers_holder)

	var gold_mat := StandardMaterial3D.new()
	gold_mat.albedo_color = Color(1.0, 0.78, 0.14, 0.85)
	gold_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gold_mat.emission_enabled = true
	gold_mat.emission = Color(1.0, 0.72, 0.12)
	gold_mat.emission_energy_multiplier = 3.2

	var cyan_mat := StandardMaterial3D.new()
	cyan_mat.albedo_color = Color(0.14, 0.88, 1.0, 0.55)
	cyan_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cyan_mat.emission_enabled = true
	cyan_mat.emission = Color(0.14, 0.88, 1.0)
	cyan_mat.emission_energy_multiplier = 2.0

	_active_gate = _make_gate_ring("ActiveCheckpointGate", 4.8, 7.5, gold_mat)
	_active_gate.visible = false
	_markers_holder.add_child(_active_gate)

	_active_gate_lbl = Label3D.new()
	_active_gate_lbl.font_size = 42
	_active_gate_lbl.pixel_size = 0.014
	_active_gate_lbl.modulate = Color(1.0, 0.90, 0.40)
	_active_gate_lbl.outline_size = 12
	_active_gate_lbl.position = Vector3(0.0, 8.6, 0.0)
	_active_gate_lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	_active_gate.add_child(_active_gate_lbl)

	_next_preview_gate = _make_gate_ring("NextCheckpointPreview", 3.4, 4.5, cyan_mat)
	_next_preview_gate.visible = false
	_markers_holder.add_child(_next_preview_gate)


func _make_gate_ring(nm: String, radius: float, beam_h: float, mat: Material) -> Node3D:
	var g := Node3D.new()
	g.name = nm
	var torus := TorusMesh.new()
	torus.inner_radius = radius - 0.25
	torus.outer_radius = radius
	torus.rings = 24
	torus.ring_segments = 12
	var ring_mi := MeshInstance3D.new()
	ring_mi.mesh = torus
	ring_mi.material_override = mat
	ring_mi.position = Vector3(0.0, 0.25, 0.0)
	ring_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	g.add_child(ring_mi)

	for sx: float in [-radius, radius]:
		var pillar := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.14
		cyl.bottom_radius = 0.22
		cyl.height = beam_h
		cyl.radial_segments = 10
		pillar.mesh = cyl
		pillar.material_override = mat
		pillar.position = Vector3(sx, beam_h * 0.5, 0.0)
		pillar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		g.add_child(pillar)
	return g


func _sync_checkpoint_visuals() -> void:
	if not is_instance_valid(_active_gate) or _current_index < 0 or _current_index >= _steps.size():
		return
	var cur_step: Dictionary = _steps[_current_index] as Dictionary
	var cur_zone: Dictionary = _lookup_zone(str(cur_step.get("zone_id", "")))
	if not cur_zone.is_empty():
		_active_gate.position = cur_zone["vec3"] as Vector3
		_active_gate.visible = true
		if is_instance_valid(_active_gate_lbl):
			_active_gate_lbl.text = "CP %d/%d — %s" % [_current_index + 1, _steps.size(), str(cur_zone.get("label", ""))]

	var next_id: Variant = cur_step.get("next_step_id", null)
	if is_instance_valid(_next_preview_gate):
		if next_id != null and not str(next_id).is_empty():
			var next_zone: Dictionary = {}
			for s in _steps:
				if s is Dictionary and str((s as Dictionary).get("step_id", "")) == str(next_id):
					next_zone = _lookup_zone(str((s as Dictionary).get("zone_id", "")))
					break
			if not next_zone.is_empty():
				_next_preview_gate.position = next_zone["vec3"] as Vector3
				_next_preview_gate.visible = true
			else:
				_next_preview_gate.visible = false
		else:
			_next_preview_gate.visible = false


func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.name = "StuntLoopsHUD"
	_hud.layer = 31
	add_child(_hud)

	var card_style := StyleBoxFlat.new()
	card_style.bg_color = Color(0.05, 0.07, 0.11, 0.90)
	card_style.border_color = Color(1.0, 0.78, 0.18, 0.90)
	card_style.set_border_width_all(2)
	card_style.set_corner_radius_all(8)
	card_style.set_content_margin_all(12)

	_timer_panel = PanelContainer.new()
	_timer_panel.visible = false
	_timer_panel.anchor_left = 0.5
	_timer_panel.anchor_right = 0.5
	_timer_panel.offset_left = -230.0
	_timer_panel.offset_right = 230.0
	_timer_panel.offset_top = 18.0
	_timer_panel.offset_bottom = 78.0
	_timer_panel.add_theme_stylebox_override("panel", card_style)
	_hud.add_child(_timer_panel)

	_timer_lbl = Label.new()
	_timer_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_timer_lbl.add_theme_font_size_override("font_size", 16)
	_timer_lbl.add_theme_color_override("font_color", Color(1.0, 0.92, 0.58))
	_timer_panel.add_child(_timer_lbl)

	_modal = PanelContainer.new()
	_modal.visible = false
	_modal.anchor_left = 0.5
	_modal.anchor_top = 0.5
	_modal.anchor_right = 0.5
	_modal.anchor_bottom = 0.5
	_modal.offset_left = -320.0
	_modal.offset_top = -200.0
	_modal.offset_right = 320.0
	_modal.offset_bottom = 200.0
	_modal.add_theme_stylebox_override("panel", card_style)
	_hud.add_child(_modal)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 10)
	_modal.add_child(outer)

	var hdr := HBoxContainer.new()
	outer.add_child(hdr)
	var title := Label.new()
	title.text = "DISTRICT STUNT & TIME-TRIAL LOOPS"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 19)
	title.add_theme_color_override("font_color", Color(1.0, 0.82, 0.22))
	hdr.add_child(title)

	var close_btn := Button.new()
	close_btn.text = "Close [ ' ]"
	close_btn.pressed.connect(_on_close_menu)
	hdr.add_child(close_btn)

	_modal_rows = VBoxContainer.new()
	_modal_rows.add_theme_constant_override("separation", 8)
	outer.add_child(_modal_rows)


func _update_timer_hud(zone_label: String, dist_m: float) -> void:
	if not is_instance_valid(_timer_lbl):
		return
	var net_t: float = maxf(0.0, _elapsed_sec - _air_bonus_sec)
	_timer_lbl.text = "%s | CP %d/%d: %s (%.0fm)\nTime: %.2fs (Air Bonus: -%.1fs | Limit: %.0fs)" % [
		str(_active_course.get("title", "Time-Trial")),
		_current_index + 1,
		_steps.size(),
		zone_label,
		dist_m,
		net_t,
		_air_bonus_sec,
		_time_remaining,
	]


func _set_menu_open(open: bool) -> void:
	_menu_open = open
	if is_instance_valid(_modal):
		_modal.visible = open
	if open:
		_refresh_modal()
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	else:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func _on_close_menu() -> void:
	_set_menu_open(false)


func _refresh_modal() -> void:
	if not is_instance_valid(_modal_rows):
		return
	for ch in _modal_rows.get_children():
		ch.queue_free()

	for c in _courses:
		if not (c is Dictionary):
			continue
		var cd := c as Dictionary
		var cid: String = str(cd.get("course_id", ""))
		var ctitle: String = str(cd.get("title", cid))
		var gold_s: float = float(cd.get("gold_sec", 48.0))
		var rew: int = int(cd.get("reward_cash", 1200))
		var pb_txt: String = ("PB: %.2fs" % float(_best_times[cid])) if _best_times.has(cid) else "PB: --"

		var btn := Button.new()
		btn.text = "%s — Gold <= %.0fs | $%d | %s" % [ctitle, gold_s, rew, pb_txt]
		btn.pressed.connect(_on_course_button_pressed.bind(cid))
		_modal_rows.add_child(btn)

	if _is_running:
		var abort_btn := Button.new()
		abort_btn.text = "Abort Current Time-Trial"
		abort_btn.pressed.connect(_on_abort_pressed)
		_modal_rows.add_child(abort_btn)


func _on_course_button_pressed(course_id: String) -> void:
	_set_menu_open(false)
	start_course(course_id, true)


func _on_abort_pressed() -> void:
	_set_menu_open(false)
	abort_course("Cancelled")
