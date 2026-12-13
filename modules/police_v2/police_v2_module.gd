# res://modules/police_v2/police_v2_module.gd
## Iron Bay Police Cars v2 — Phase Q1 (Real VehicleBody3D physics & pure car-input driver).
## Default ON in Q1; F7 toggles cleanly back to pursuit_director v1.7.
## --oldcops forces OFF for the current run only (does not modify user://police_v2.cfg).
extends "res://scripts/core/activity_module.gd"

const VERSION: String = "Q1.0"
const CFG_PATH: String = "user://police_v2.cfg"
const POOL_SIZE: int = 2
const ESCAPE_COOLDOWN_SEC: float = 15.0
const SIGHTLINE_RADIUS_M: float = 55.0
const LOOKUP_INTERVAL_SEC: float = 0.5
const MIN_REPOS_DIST_M: float = 80.0
const REPOS_COOLDOWN_SEC: float = 6.0

const InterceptorScript = preload("res://modules/police_v2/pv2_interceptor.gd")
const DriverScript = preload("res://modules/police_v2/pv2_driver.gd")
const CheckScript = preload("res://modules/police_v2/pv2_check.gd")

var _enabled: bool = true
var _bound: bool = false
var _bind_root: Node = null
var _oldcops_flag: bool = false
var _copcheck_flag: bool = false
var _copdrive_only_flag: bool = false
var _paused_for_copdrive: bool = false

var _pursuit_director: Node = null
var _v17_saved_state: Dictionary = {}   # instance_id -> {"node": Node, "process_mode": int, "visible": Variant}
var _v17_disabled_by_us: bool = false

var _pool: Array[VehicleBody3D] = []
var _drivers: Array[RefCounted] = []
var _check: Node = null
var _route_pts: Array[Vector3] = []

var _wanted_controller: Node = null
var _player: Node3D = null
var _target_node: Node3D = null
var _target_override: Node3D = null
var _lookup_timer: float = 0.0
var _wanted_level: int = 0
var _pursuit_active: bool = false
var _evade_timer: float = 0.0
var _bounty_awarded_for_heat: bool = false
var _last_target_pos: Vector3 = Vector3.ZERO
var _est_target_vel: Vector3 = Vector3.ZERO
var _have_last_pos: bool = false

var _hud_layer: CanvasLayer = null
var _pursuit_label: Label = null
var _last_hud_text: String = ""


func _init() -> void:
	module_id = "police_v2"
	display_name = "Police Cars v2"
	version = VERSION


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var user_args: PackedStringArray = OS.get_cmdline_user_args()
	_copcheck_flag = user_args.has("--copcheck")
	_copdrive_only_flag = user_args.has("--copdrive-only")
	_oldcops_flag = user_args.has("--oldcops")

	_load_cfg()
	if _oldcops_flag:
		_enabled = false  # Current run only; do not overwrite CFG_PATH.

	print("PoliceV2 %s: module loaded (enabled=%s, oldcops=%s, copcheck=%s, user_dir=%s)" % [
		VERSION, str(_enabled), str(_oldcops_flag), str(_copcheck_flag),
		ProjectSettings.globalize_path("user://")])


func register_world_nodes(root):
	_bind_root = root
	call_deferred("_bind_world_deferred")


func load_state(_data):
	pass


func save_state() -> Dictionary:
	return {"enabled": _enabled, "phase": "Q1"}


func is_police_v2_active() -> bool:
	return _enabled


func get_pool() -> Array[VehicleBody3D]:
	return _pool


func get_drivers() -> Array[RefCounted]:
	return _drivers


func set_paused_for_copdrive(paused: bool) -> void:
	_paused_for_copdrive = paused
	if paused:
		_stow_all_v2()
		_pursuit_active = false
		_hide_label()


func set_target_override(target: Node3D) -> void:
	_target_override = target
	_have_last_pos = false


func set_route_waypoints(pts: Array[Vector3]) -> void:
	_route_pts = pts


func toggle_police_v2() -> bool:
	_set_enabled(not _enabled, true)
	return _enabled


func _unhandled_input(event: InputEvent) -> void:
	if not _bound or not (event is InputEventKey):
		return
	var k: InputEventKey = event as InputEventKey
	if not k.pressed or k.echo or k.keycode != KEY_F7:
		return
	get_viewport().set_input_as_handled()
	_set_enabled(not _enabled, true)


func _bind_world_deferred() -> void:
	if _bound:
		return
	var root: Node = _bind_root if is_instance_valid(_bind_root) else get_tree().current_scene
	if root == null:
		return
	_bound = true
	_pursuit_director = _find_pursuit_director()
	_build_overlay_hud()
	_build_pool(root)
	_wire_event_bus()
	_print_compact_audit(root)

	# Apply initial ON/OFF fallback toggle state
	if _enabled:
		_disable_v17_pursuit()
		print("PoliceV2: ON")
	else:
		_stow_all_v2()
		print("PoliceV2: OFF (old cops v1.7)")

	if _check == null:
		_check = CheckScript.new()
		_check.name = "PV2Check"
		add_child(_check)
	_check.call("setup", root, self, _pursuit_director, _copcheck_flag, _copdrive_only_flag)


func _build_pool(root: Node) -> void:
	if not _pool.is_empty():
		return
	var pool_root := Node3D.new()
	pool_root.name = "PoliceV2Pool"
	root.add_child(pool_root)
	for i in range(POOL_SIZE):
		var cop: VehicleBody3D = InterceptorScript.new() as VehicleBody3D
		cop.name = "PV2Interceptor_%02d" % i
		cop.set("unit_id", i)
		pool_root.add_child(cop)
		_pool.append(cop)
		var drv: RefCounted = DriverScript.new()
		_drivers.append(drv)


func _set_enabled(on: bool, persist: bool) -> void:
	if on == _enabled and _bound:
		return
	_enabled = on
	if persist:
		_save_cfg()
	if _enabled:
		_disable_v17_pursuit()
		print("PoliceV2: ON")
		_toast("PoliceV2: ON")
	else:
		_pursuit_active = false
		_stow_all_v2()
		_hide_label()
		_restore_v17_pursuit()
		print("PoliceV2: OFF (old cops v1.7)")
		_toast("PoliceV2: OFF (old cops v1.7)")


func _disable_v17_pursuit() -> void:
	if _v17_disabled_by_us:
		return
	if not is_instance_valid(_pursuit_director):
		_pursuit_director = _find_pursuit_director()
	if not is_instance_valid(_pursuit_director):
		print("PoliceV2: pursuit_director not found; continuing without fallback disable")
		return

	_v17_saved_state.clear()
	var targets: Array[Node] = [_pursuit_director]

	var arr: Variant = _pursuit_director.get("_interceptors")
	if arr is Array:
		for item in (arr as Array):
			if item is Node and is_instance_valid(item):
				targets.append(item as Node)

	# Also scan scene for any PursuitInterceptor_* body wherever parented
	var stack: Array[Node] = [get_tree().root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n.name.begins_with("PursuitInterceptor_") and not targets.has(n):
			targets.append(n)
		for c in n.get_children():
			stack.append(c)

	var lbl: Variant = _pursuit_director.get("_pursuit_label")
	if lbl is CanvasItem and is_instance_valid(lbl):
		targets.append(lbl as Node)

	for node in targets:
		if not is_instance_valid(node):
			continue
		var entry: Dictionary = {
			"node": node,
			"process_mode": node.process_mode,
			"has_visible": ("visible" in node),
			"visible": node.get("visible") if ("visible" in node) else null,
		}
		_v17_saved_state[node.get_instance_id()] = entry
		node.process_mode = Node.PROCESS_MODE_DISABLED
		if "visible" in node:
			node.set("visible", false)

	_v17_disabled_by_us = true


func _restore_v17_pursuit() -> void:
	if not _v17_disabled_by_us:
		return
	for id in _v17_saved_state.keys():
		var entry: Dictionary = _v17_saved_state[id] as Dictionary
		var node: Variant = entry.get("node")
		if is_instance_valid(node) and node is Node:
			var n: Node = node as Node
			n.process_mode = int(entry.get("process_mode", Node.PROCESS_MODE_INHERIT))
			if bool(entry.get("has_visible", false)) and "visible" in n:
				n.set("visible", entry.get("visible"))
	_v17_saved_state.clear()
	_v17_disabled_by_us = false


func _stow_all_v2() -> void:
	for i in range(_pool.size()):
		if is_instance_valid(_pool[i]):
			_pool[i].call("stow")
		if i < _drivers.size():
			_drivers[i].call("reset")


# ======================================================================
# Physics loop (Q1: 2-car cap, pure car-input driving, out-of-view reposition)
# ======================================================================

func _physics_process(delta: float) -> void:
	if not _bound or not _enabled or _paused_for_copdrive:
		return

	_lookup_timer -= delta
	if _lookup_timer <= 0.0:
		_lookup_timer = LOOKUP_INTERVAL_SEC
		_refresh_lookups()

	_read_wanted_level()
	_resolve_target()
	_update_target_velocity(delta)

	if _wanted_level <= 0 or not is_instance_valid(_target_node):
		if _pursuit_active:
			_end_pursuit(false)
		return

	if not _pursuit_active:
		_start_pursuit()
	else:
		_top_up_pool()

	var target_pos: Vector3 = _target_node.global_position
	var target_vel: Vector3 = _get_target_velocity()
	var player_on_foot: bool = (_target_override == null and is_instance_valid(_player) and _target_node == _player)
	var target_rid: RID = (_target_node as CollisionObject3D).get_rid() if _target_node is CollisionObject3D else RID()
	var top_speed: float = 36.0 + float(_wanted_level) * 1.5
	var any_visual: bool = false

	for i in range(_pool.size()):
		var cop: VehicleBody3D = _pool[i]
		if not is_instance_valid(cop) or bool(cop.get("is_stowed")):
			continue
		cop.call("tick_cooldowns", delta)
		var gap: float = cop.global_position.distance_to(target_pos)
		if gap <= SIGHTLINE_RADIUS_M:
			any_visual = true

		var drv: RefCounted = _drivers[i]
		if bool(cop.call("can_reposition")) and bool(drv.call("needs_reposition", cop, gap, target_pos.y)):
			_try_reposition_out_of_view(cop, i, target_pos, target_vel)

		drv.call("drive_step", cop, target_pos, target_vel, top_speed, player_on_foot, target_rid, _route_pts, delta)

	if any_visual:
		_evade_timer = ESCAPE_COOLDOWN_SEC
		_update_hud("PURSUIT ACTIVE (%d★) — BREAK SIGHTLINE!" % _wanted_level, Color(1.0, 0.25, 0.35))
	else:
		_evade_timer -= delta
		_update_hud("EVADING (%d★) — %.1fs" % [_wanted_level, maxf(0.0, _evade_timer)], Color(0.25, 0.9, 1.0))
		if _evade_timer <= 0.0:
			_end_pursuit(true)


func _start_pursuit() -> void:
	_pursuit_active = true
	_bounty_awarded_for_heat = false
	_evade_timer = ESCAPE_COOLDOWN_SEC
	var target_pos: Vector3 = _target_node.global_position
	var target_vel: Vector3 = _get_target_velocity()
	var active_count: int = clampi(_wanted_level, 1, POOL_SIZE)
	for i in range(POOL_SIZE):
		if i < active_count:
			_deploy_cop_initial(_pool[i], i, target_pos, target_vel)
		else:
			_pool[i].call("stow")
			_drivers[i].call("reset")


func _top_up_pool() -> void:
	var active_count: int = clampi(_wanted_level, 1, POOL_SIZE)
	var target_pos: Vector3 = _target_node.global_position
	var target_vel: Vector3 = _get_target_velocity()
	for i in range(POOL_SIZE):
		if i < active_count:
			if bool(_pool[i].get("is_stowed")):
				_deploy_cop_initial(_pool[i], i, target_pos, target_vel)
		else:
			if not bool(_pool[i].get("is_stowed")):
				_pool[i].call("stow")
				_drivers[i].call("reset")


func _deploy_cop_initial(cop: VehicleBody3D, slot: int, target_pos: Vector3, target_vel: Vector3) -> void:
	var spot: Dictionary = _find_spawn_spot(cop, slot, target_pos, target_vel, true)
	if not bool(spot.get("ok", false)):
		spot = _find_spawn_spot(cop, slot, target_pos, target_vel, false)
	var pos: Vector3 = spot.get("pos", target_pos + Vector3(0.0, 0.1, 85.0)) as Vector3
	var face: Vector3 = spot.get("dir", target_pos - pos) as Vector3
	_drivers[slot].call("reset")
	cop.call("deploy_at", pos, face)
	cop.call("mark_repositioned", REPOS_COOLDOWN_SEC)


func _try_reposition_out_of_view(cop: VehicleBody3D, slot: int, target_pos: Vector3, target_vel: Vector3) -> void:
	var cam: Camera3D = get_viewport().get_camera_3d() if get_viewport() != null else null
	if cam != null:
		# Rule: BOTH old and new spot must be out of frustum AND >= 80 m from camera
		if not _is_hidden_and_far(cam, cop.global_position):
			return
	var spot: Dictionary = _find_spawn_spot(cop, slot, target_pos, target_vel, true)
	if not bool(spot.get("ok", false)):
		return
	var new_pos: Vector3 = spot["pos"] as Vector3
	if cam != null and not _is_hidden_and_far(cam, new_pos):
		return
	var face: Vector3 = spot["dir"] as Vector3
	_drivers[slot].call("reset")
	cop.call("deploy_at", new_pos, face)
	cop.call("mark_repositioned", REPOS_COOLDOWN_SEC)


func _is_hidden_and_far(cam: Camera3D, world_pos: Vector3) -> bool:
	var d: float = cam.global_position.distance_to(world_pos)
	if d < MIN_REPOS_DIST_M:
		return false
	if d <= 250.0 and cam.is_position_in_frustum(world_pos):
		return false
	return true


func _find_spawn_spot(cop: VehicleBody3D, slot: int, target_pos: Vector3, target_vel: Vector3, require_hidden: bool) -> Dictionary:
	var cam: Camera3D = get_viewport().get_camera_3d() if get_viewport() != null else null
	var fwd: Vector3 = Vector3(target_vel.x, 0.0, target_vel.z)
	if fwd.length_squared() < 4.0:
		fwd = -_target_node.global_transform.basis.z
		fwd.y = 0.0
	if fwd.length_squared() < 0.01:
		fwd = Vector3(0.0, 0.0, -1.0)
	fwd = fwd.normalized()
	var side: Vector3 = fwd.cross(Vector3.UP).normalized()
	var lat: float = -2.2 if slot == 0 else 2.2

	# Each candidate is {"pos": Vector3, "dir": Vector3} so route spawns align with the road tangent!
	var candidates: Array[Dictionary] = []
	if _route_pts.size() >= 6:
		var n_pts: int = _route_pts.size()
		var best_behind: Array[Dictionary] = []
		var best_other: Array[Dictionary] = []
		for i in range(n_pts):
			var rp: Vector3 = _route_pts[i]
			var next_rp: Vector3 = _route_pts[(i + 1) % n_pts]
			var tang: Vector3 = Vector3(next_rp.x - rp.x, 0.0, next_rp.z - rp.z)
			if tang.length_squared() < 0.01:
				tang = fwd
			else:
				tang = tang.normalized()
			var rside: Vector3 = tang.cross(Vector3.UP).normalized()
			var cand_pos: Vector3 = rp + rside * lat
			var d: float = cand_pos.distance_to(target_pos)
			if d >= 82.0 and d <= 135.0:
				var rel: Vector3 = (cand_pos - target_pos).normalized()
				var item: Dictionary = {"pos": cand_pos, "dir": tang, "dist": d}
				if rel.dot(fwd) < 0.05:
					best_behind.append(item)
				else:
					best_other.append(item)
		best_behind.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return absf(float(a["dist"]) - 86.0) < absf(float(b["dist"]) - 86.0))
		candidates.append_array(best_behind)
		candidates.append_array(best_other)

	# Geometric fallback behind & beside target
	candidates.append({"pos": target_pos - fwd * 86.0 + side * lat, "dir": fwd})
	candidates.append({"pos": target_pos - fwd * 102.0 - side * lat, "dir": fwd})
	candidates.append({"pos": target_pos + side * (86.0 if slot == 0 else -86.0), "dir": -side if slot == 0 else side})
	candidates.append({"pos": target_pos - fwd * 85.0 + side * (lat * 1.5), "dir": fwd})

	for item in candidates:
		var c: Vector3 = item["pos"] as Vector3
		var face: Vector3 = item["dir"] as Vector3
		if _too_close_to_other_cop(cop, c, 9.0):
			continue
		var ground: Variant = _ground_point(cop, c, target_pos.y)
		if not (ground is Vector3):
			continue
		var gp: Vector3 = ground as Vector3
		if require_hidden and cam != null and not _is_hidden_and_far(cam, gp):
			continue
		face.y = 0.0
		if face.length_squared() < 0.01:
			face = fwd
		return {"ok": true, "pos": gp, "dir": face.normalized()}

	return {"ok": false}


func _too_close_to_other_cop(self_cop: VehicleBody3D, pos: Vector3, min_dist: float) -> bool:
	for other in _pool:
		if other == self_cop or not is_instance_valid(other) or bool(other.get("is_stowed")):
			continue
		if other.global_position.distance_to(pos) < min_dist:
			return true
	return false


func _ground_point(cop: VehicleBody3D, at: Vector3, ref_y: float) -> Variant:
	if not cop.is_inside_tree():
		return null
	var w3d: World3D = cop.get_world_3d()
	if w3d == null or w3d.direct_space_state == null:
		return null
	var excl: Array[RID] = []
	for other in _pool:
		if is_instance_valid(other):
			excl.append(other.get_rid())
	if is_instance_valid(_target_node) and _target_node is CollisionObject3D:
		excl.append((_target_node as CollisionObject3D).get_rid())
	var q := PhysicsRayQueryParameters3D.create(
		Vector3(at.x, ref_y + 40.0, at.z),
		Vector3(at.x, ref_y - 40.0, at.z),
		1,
		excl
	)
	var hit: Dictionary = w3d.direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return null
	var hit_obj: Variant = hit.get("collider")
	if hit_obj is RigidBody3D or hit_obj is CharacterBody3D:
		return null
	var p: Vector3 = hit["position"] as Vector3
	var n: Vector3 = hit["normal"] as Vector3
	if n.y < 0.7 or absf(p.y - ref_y) > 2.5:
		return null
	return p


func _end_pursuit(escaped: bool) -> void:
	_pursuit_active = false
	_stow_all_v2()

	if escaped and not _bounty_awarded_for_heat:
		_bounty_awarded_for_heat = true
		var bounty: int = maxi(1, _wanted_level) * 250
		_update_hud("HEAT EVADED! ESCAPE BOUNTY +$%d" % bounty, Color(0.3, 1.0, 0.45))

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


# ======================================================================
# Lookups, HUD, EventBus, Config, Compact Audit
# ======================================================================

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


func _read_wanted_level() -> void:
	if not is_instance_valid(_wanted_controller):
		return
	if _wanted_controller.has_method("get_wanted_level"):
		_wanted_level = int(_wanted_controller.call("get_wanted_level"))
	elif "wanted_level" in _wanted_controller:
		_wanted_level = int(_wanted_controller.get("wanted_level"))
	elif "heat_level" in _wanted_controller:
		_wanted_level = int(_wanted_controller.get("heat_level"))


func _resolve_target() -> void:
	var new_target: Node3D = null
	if is_instance_valid(_target_override):
		new_target = _target_override
	elif is_instance_valid(_player):
		new_target = _player
		if "in_vehicle" in _player and bool(_player.get("in_vehicle")) and "current_vehicle" in _player:
			var v: Variant = _player.get("current_vehicle")
			if is_instance_valid(v) and v is Node3D:
				new_target = v as Node3D
	if new_target != _target_node:
		_target_node = new_target
		_have_last_pos = false


func _update_target_velocity(delta: float) -> void:
	if not is_instance_valid(_target_node) or delta <= 0.0:
		_have_last_pos = false
		return
	var p: Vector3 = _target_node.global_position
	if _have_last_pos:
		var v: Vector3 = (p - _last_target_pos) / delta
		if v.length() > 80.0:
			v = Vector3.ZERO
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
	if bus != null and bus.has_signal("wanted_level_changed"):
		if not bus.is_connected("wanted_level_changed", _on_wanted_level_changed):
			bus.connect("wanted_level_changed", _on_wanted_level_changed)


func _on_wanted_level_changed(new_level: int, _extra: Variant = null) -> void:
	_wanted_level = new_level


func _build_overlay_hud() -> void:
	if _hud_layer != null:
		return
	_hud_layer = CanvasLayer.new()
	_hud_layer.layer = 17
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


func _hide_label_if_idle() -> void:
	if not _pursuit_active:
		_hide_label()


func _hide_label() -> void:
	_last_hud_text = ""
	if is_instance_valid(_pursuit_label):
		_pursuit_label.visible = false


func _find_pursuit_director() -> Node:
	var reg: Node = get_node_or_null("/root/ModuleRegistry")
	if reg != null and reg.has_method("get_module"):
		var m: Variant = reg.call("get_module", "pursuit_director")
		if m is Node and is_instance_valid(m):
			return m as Node
	var stack: Array[Node] = [get_tree().root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		var sc: Script = n.get_script() as Script
		if sc != null and (sc.get_global_name() == &"PursuitDirectorModule" or sc.resource_path.ends_with("pursuit_director_module.gd")):
			return n
		for c in n.get_children():
			stack.append(c)
	return null


func _print_compact_audit(root: Node) -> void:
	var phys_eng: String = str(ProjectSettings.get_setting("physics/3d/physics_engine", "DEFAULT"))
	var phys_hz: int = int(ProjectSettings.get_setting("physics/common/physics_ticks_per_second", 60))
	var layer6: String = str(ProjectSettings.get_setting("layer_names/3d_physics/layer_6", ""))
	print("=== POLICE_V2 AUDIT BEGIN ===")
	print("Q1 runtime: physics_engine=%s ticks=%d layer_6='%s' pool=%d" % [phys_eng, phys_hz, layer6, _pool.size()])
	print("pursuit_director=%s bound_root=%s" % [
		str(_pursuit_director.get_path()) if is_instance_valid(_pursuit_director) else "MISSING",
		root.name])
	print("=== POLICE_V2 AUDIT END ===")


func _toast(text: String) -> void:
	var eb: Node = get_node_or_null("/root/EventBus")
	if eb != null and eb.has_method("notify"):
		eb.call("notify", text, 2.5)


func _load_cfg() -> void:
	var cf := ConfigFile.new()
	if cf.load(CFG_PATH) != OK:
		_enabled = true
		return
	_enabled = bool(cf.get_value("police_v2", "enabled", true))


func _save_cfg() -> void:
	var cf := ConfigFile.new()
	cf.set_value("police_v2", "enabled", _enabled)
	cf.save(CFG_PATH)
