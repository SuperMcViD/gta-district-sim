## Iron Bay deterministic benchmark harness module (bench_kit).
## Inert unless "--bench" is passed in OS.get_cmdline_user_args().
## Sets fixed RNG seed (1337), requests Photoreal "day" look, flies an owned Camera3D
## along a fixed city-road loop (15 m height, 20 m/s) for 5 s warm-up + 60 s recording,
## writes per-frame CSV to user://bench/bench_<timestamp>.csv, prints BENCH SUMMARY, and quits.
## 1.1.0 (Claude, Dec 13 2026): --bench-uncapped (V-Sync off, max_fps 0) to measure headroom;
## per-frame GPU/CPU render time, process time, objects, pipeline compilations and camera x/z;
## max/p95/hitch counts and the 10 worst frames (BENCH WORST); --bench-occlusion builds box
## occluders inside DecoBldg/MC_Tower meshes for an occlusion-culling A/B. Bench-only: nothing
## changes unless --bench is passed.
## 1.2.0 (Claude, Dec 13 2026): effects-cost bench. --bench-fx-off=<list> (ssr, ssao, ssil, sdfgi,
## fog, glow, taa, shadows_dir, shadows_pos, shadows, all, none) and --bench-scale=<0.25..2.0>
## switch effects off on the LIVE Environment/Viewport/lights once warm-up ends (after the look
## applies), hold them off every frame (re-asserts are counted), settle 2 s with the camera parked,
## then record; everything is restored before quit. "none" runs the same path as a control.
## Env line and summary add refresh rate, requested/actual V-Sync, window/render size and scale.
## --bench-route=interior flies NS roads x=184/258 between z=-164 and 206 (888 m).
## 1.3.0 (Claude, Dec 13 2026): frame-pacing bench. --bench-vsync=<0..3> (0 off, 1 on, 2 adaptive,
## 3 mailbox) sets V-Sync at start and holds it every frame, because graphics_quality_manager.gd
## turns V-Sync on after the bench starts; if a set never takes, it stops holding (vsync_stuck).
## Summary adds target_ms, sd_ms (frame-time std dev), jitter_ms (mean change between frames),
## on_target_pct (frames within 1 ms of 1000/max_fps), vsync_req, vsync_reasserts, vsync_stuck.
## Runs without --bench-vsync keep the 1.2.0 V-Sync behaviour.
extends "res://scripts/core/activity_module.gd"

enum Phase {
	IDLE,
	WARMUP,
	SETTLE,
	RECORDING,
	DONE,
}

const BENCH_FLAG: String = "--bench"
const BENCH_SEED: int = 1337
const CAM_HEIGHT_M: float = 15.0
const CAM_SPEED_MPS: float = 20.0
const WARMUP_SEC: float = 5.0
const RECORD_SEC: float = 60.0
const LOOKAHEAD_M: float = 25.0
const LOOK_TARGET_Y: float = 7.0
const CAM_FOV: float = 70.0
const CAM_FAR: float = 1200.0
const BYTES_PER_MB: float = 1048576.0
const CSV_DIR: String = "user://bench"
const DAY_LOOK_ID: String = "day"
const BASELINE_ROUTE: String = "baseline"
const EXPANDED_ROUTE: String = "expanded"
const INTERIOR_ROUTE: String = "interior"
const FX_SETTLE_SEC: float = 2.0
const FX_NONE: String = "none"
## Order used for fx_off/fx_was_on output. "shadows" and "all" expand to these names.
const FX_NAMES: PackedStringArray = [
	"ssr", "ssao", "ssil", "sdfgi", "fog", "glow", "taa", "shadows_dir", "shadows_pos",
]
const FX_ENV_PROPS: Dictionary = {
	"ssr": &"ssr_enabled",
	"ssao": &"ssao_enabled",
	"ssil": &"ssil_enabled",
	"sdfgi": &"sdfgi_enabled",
	"fog": &"volumetric_fog_enabled",
	"glow": &"glow_enabled",
}
const VSYNC_SETTING: String = "display/window/vsync/vsync_mode"
const VSYNC_MAX_REASSERTS: int = 20
const ON_TARGET_TOL_MS: float = 1.0
const SLOW_MS: float = 25.0
const HITCH_MS: float = 33.3
const WORST_FRAMES_TO_PRINT: int = 10
const OCC_MIN_HEIGHT_M: float = 10.0
const OCC_MIN_SIDE_M: float = 6.0
const OCC_MAX_SIDE_M: float = 70.0
const OCC_MAX_BASE_Y_M: float = 3.0
const OCC_SHRINK: float = 0.85
const OCC_HEIGHT_SHRINK: float = 0.95
const OCC_MAX_COUNT: int = 400
const PIPELINE_MONITOR_NAMES: PackedStringArray = [
	"PIPELINE_COMPILATIONS_CANVAS",
	"PIPELINE_COMPILATIONS_MESH",
	"PIPELINE_COMPILATIONS_SURFACE",
	"PIPELINE_COMPILATIONS_DRAW",
	"PIPELINE_COMPILATIONS_SPECIALIZATION",
]

## Preserve the original 740 m route so baseline runs remain comparable.
const BASELINE_WAYPOINTS: Array[Vector3] = [
	Vector3(-38.0, CAM_HEIGHT_M, 132.0),
	Vector3(-38.0, CAM_HEIGHT_M, -90.0),
	Vector3(36.0, CAM_HEIGHT_M, -90.0),
	Vector3(36.0, CAM_HEIGHT_M, -16.0),
	Vector3(110.0, CAM_HEIGHT_M, -16.0),
	Vector3(110.0, CAM_HEIGHT_M, 132.0),
	Vector3(-38.0, CAM_HEIGHT_M, 132.0),
]

## Outer road loop spans the expanded layout: x=-38..332, z=-164..206 (1480 m).
const EXPANDED_WAYPOINTS: Array[Vector3] = [
	Vector3(-38.0, CAM_HEIGHT_M, 206.0),
	Vector3(-38.0, CAM_HEIGHT_M, -164.0),
	Vector3(332.0, CAM_HEIGHT_M, -164.0),
	Vector3(332.0, CAM_HEIGHT_M, 206.0),
	Vector3(-38.0, CAM_HEIGHT_M, 206.0),
]

## Interior of the new blocks: down NS road x=184, across z=-164, up NS road x=258, back across
## z=206 (888 m, one lap in 44.4 s at 20 m/s). NS_ROAD_XS/EW_ROAD_ZS in iron_bay_beautifier.gd.
const INTERIOR_WAYPOINTS: Array[Vector3] = [
	Vector3(184.0, CAM_HEIGHT_M, 206.0),
	Vector3(184.0, CAM_HEIGHT_M, -164.0),
	Vector3(258.0, CAM_HEIGHT_M, -164.0),
	Vector3(258.0, CAM_HEIGHT_M, 206.0),
	Vector3(184.0, CAM_HEIGHT_M, 206.0),
]

var _enabled_by_cli: bool = false
var _started: bool = false
var _phase: Phase = Phase.IDLE

var _world: Node3D = null
var _cam: Camera3D = null
var _photoreal: Node = null
var _traffic_owner: Node = null
var _day_look_confirmed: bool = false
var _route_name: String = BASELINE_ROUTE
var _traffic_count: int = 8
var _record_sec: float = RECORD_SEC
var _hide_trees: bool = false
var _hidden_tree_count: int = 0
var _tree_visibility: Dictionary = {}
var _actual_traffic_count: int = -1
var _out_path: String = ""
var _uncapped: bool = false
var _prev_max_fps: int = 0
var _occlusion: bool = false
var _occluder_count: int = 0
var _occluder_root: Node3D = null
var _viewport_rid: RID = RID()
var _pipeline_monitor_ids: PackedInt32Array = PackedInt32Array()
var _gpu_ms_samples: PackedFloat64Array = PackedFloat64Array()
var _cpu_render_ms_samples: PackedFloat64Array = PackedFloat64Array()
var _process_ms_sum: float = 0.0
var _objects_sum: float = 0.0
var _pipe_first: float = 0.0
var _pipe_last: float = 0.0
var _pipe_sum: float = 0.0
var _fx_requested: bool = false
var _fx_off: PackedStringArray = PackedStringArray()
var _fx_env_props: Array[StringName] = []
var _fx_scale: float = -1.0
var _fx_active: bool = false
var _fx_was_on: Dictionary = {}
var _fx_reasserts: int = 0
var _fx_env_orig: Dictionary = {}
var _fx_light_orig: Dictionary = {}
var _fx_dir_lights: Array = []
var _fx_vp_orig: Dictionary = {}
var _fx_pos_shadow_lights: int = 0
var _fx_taa: bool = false
var _fx_shadows_dir: bool = false
var _fx_shadows_pos: bool = false
var _vsync_before: int = -1
var _vsync_after_set: int = -1
var _vsync_req: int = -1
var _vsync_hold: bool = false
var _vsync_stuck: bool = false
var _vsync_reasserts: int = 0
var _vsync_reasserts_pre: int = 0
var _target_ms: float = -1.0

var _loop_curve: Curve3D = null
var _loop_len: float = 0.0
var _dist_m: float = 0.0
var _phase_elapsed_sec: float = 0.0
var _last_frame_usec: int = 0

var _frame_count: int = 0
var _frame_ms_samples: PackedFloat64Array = PackedFloat64Array()
var _csv_rows: PackedStringArray = PackedStringArray()
var _draws_sum: float = 0.0
var _prims_sum: float = 0.0
var _vram_mb_sum: float = 0.0
var _physics_ms_sum: float = 0.0


func _init() -> void:
	module_id = "bench_kit"
	display_name = "Bench Kit"
	version = "1.3.0"


func _ready() -> void:
	var user_args: PackedStringArray = OS.get_cmdline_user_args()
	_enabled_by_cli = user_args.has(BENCH_FLAG)
	for arg: String in user_args:
		if arg.begins_with("--bench-route="):
			var requested_route: String = arg.get_slice("=", 1).to_lower()
			if requested_route == EXPANDED_ROUTE:
				_route_name = EXPANDED_ROUTE
			elif requested_route == INTERIOR_ROUTE:
				_route_name = INTERIOR_ROUTE
			elif requested_route == BASELINE_ROUTE:
				_route_name = BASELINE_ROUTE
			else:
				push_warning("BenchKit: unknown route '%s'; using baseline" % requested_route)
		elif arg.begins_with("--bench-traffic="):
			_traffic_count = clampi(arg.get_slice("=", 1).to_int(), 0, 40)
		elif arg.begins_with("--bench-sec="):
			_record_sec = clampf(float(arg.get_slice("=", 1)), 2.0, 600.0)
		elif arg.begins_with("--bench-out="):
			_out_path = arg.get_slice("=", 1)
		elif arg == "--bench-no-trees":
			_hide_trees = true
		elif arg == "--bench-uncapped":
			_uncapped = true
		elif arg == "--bench-occlusion":
			_occlusion = true
		elif arg.begins_with("--bench-fx-off="):
			_fx_requested = true
			_parse_fx_list(arg.get_slice("=", 1))
		elif arg.begins_with("--bench-vsync="):
			_vsync_req = clampi(arg.get_slice("=", 1).to_int(), 0, 3)
		elif arg.begins_with("--bench-scale="):
			_fx_requested = true
			_fx_scale = clampf(float(arg.get_slice("=", 1)), 0.25, 2.0)
	set_physics_process(false)
	set_process_input(false)
	set_process_unhandled_input(false)
	if not _enabled_by_cli:
		set_process(false)
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	seed(BENCH_SEED)
	set_process(true)


func register_world_nodes(root: Node) -> void:
	if not _enabled_by_cli or _started:
		return
	_started = true
	_world = root as Node3D
	_activate_bench()


func _exit_tree() -> void:
	_restore_fx()
	_restore_tree_visibility()
	if _uncapped:
		Engine.max_fps = _prev_max_fps
	if is_instance_valid(_occluder_root):
		_occluder_root.queue_free()
		_occluder_root = null
	if is_instance_valid(_cam):
		_cam.queue_free()
		_cam = null


func _activate_bench() -> void:
	seed(BENCH_SEED)
	_silence_competing_bench()
	_disable_camera_rig()
	_request_day_look()
	_configure_traffic_if_exposed()
	_apply_frame_cap_mode()
	_enable_render_timing()
	_resolve_pipeline_monitors()
	if _hide_trees:
		_hidden_tree_count = _set_trees_hidden(true)
		print("BenchKit: hidden %d tree render nodes" % _hidden_tree_count)
	_build_loop_curve()
	_spawn_camera()
	_phase = Phase.WARMUP
	_phase_elapsed_sec = 0.0
	_dist_m = 0.0
	_last_frame_usec = Time.get_ticks_usec()
	_update_camera_pose()
	print("BenchKit: started (seed=%d, height=%.1fm, speed=%.1fm/s, warmup=%.1fs, record=%.1fs)" % [
		BENCH_SEED, CAM_HEIGHT_M, CAM_SPEED_MPS, WARMUP_SEC, _record_sec
	])
	print("BenchKit: route=%s, requested_traffic=%d, no_trees=%s, uncapped=%s, occlusion=%s" % [
		_route_name, _traffic_count, str(_hide_trees), str(_uncapped), str(_occlusion)
	])
	if _fx_requested:
		print("BenchKit: fx bench requested fx_off=%s scale=%s (applied after warm-up, then %.1fs settle)" % [
			_fx_off_label(), ("%.2f" % _fx_scale) if _fx_scale > 0.0 else "unchanged", FX_SETTLE_SEC
		])


func _silence_competing_bench() -> void:
	var registry: Node = get_node_or_null("/root/ModuleRegistry")
	if registry == null or not registry.has_method("get_module"):
		return
	var trk_var: Variant = registry.call("get_module", "test_run_kit")
	if not (trk_var is Node):
		return
	var trk: Node = trk_var as Node
	if not is_instance_valid(trk):
		return
	var existing_bench: Node = trk.get_node_or_null("IronBayBench")
	if existing_bench != null and is_instance_valid(existing_bench):
		existing_bench.set_process(false)
		existing_bench.set_physics_process(false)
		existing_bench.queue_free()
		print("BenchKit: disabled overlapping test_run_kit/IronBayBench for --bench")


func _disable_camera_rig() -> void:
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	var rig: Node = tree.get_first_node_in_group(&"camera_rig")
	if rig == null or not is_instance_valid(rig):
		return
	rig.set_physics_process(false)
	rig.set_process_unhandled_input(false)
	var rig_cam_var: Variant = rig.get("cam")
	if rig_cam_var is Camera3D and is_instance_valid(rig_cam_var):
		(rig_cam_var as Camera3D).current = false


func _request_day_look() -> void:
	var registry: Node = get_node_or_null("/root/ModuleRegistry")
	if registry == null or not registry.has_method("get_module"):
		push_warning("BenchKit: ModuleRegistry unavailable; cannot request Photoreal day look")
		return
	var pr_var: Variant = registry.call("get_module", "photoreal")
	if not (pr_var is Node) or not is_instance_valid(pr_var):
		push_warning("BenchKit: photoreal module not loaded; cannot set day look")
		return
	_photoreal = pr_var as Node
	if _photoreal.has_method("set_look"):
		_photoreal.call("set_look", DAY_LOOK_ID)
		_day_look_confirmed = true
		return
	# Photoreal exposes no public look setter; steer its state without editing photoreal_module.gd.
	if "_enabled" in _photoreal:
		_photoreal.set("_enabled", true)
	if "_look_id" in _photoreal:
		_photoreal.set("_look_id", DAY_LOOK_ID)
	_try_apply_photoreal_day_if_bound()


func _try_apply_photoreal_day_if_bound() -> void:
	if _day_look_confirmed or not is_instance_valid(_photoreal):
		return
	if not ("_bound" in _photoreal):
		_day_look_confirmed = true
		return
	if not bool(_photoreal.get("_bound")):
		return
	var cur_look: String = str(_photoreal.get("_look_id")) if ("_look_id" in _photoreal) else ""
	var cur_enabled: bool = bool(_photoreal.get("_enabled")) if ("_enabled" in _photoreal) else false
	var is_busy: bool = bool(_photoreal.get("_busy")) if ("_busy" in _photoreal) else false
	if cur_look == DAY_LOOK_ID and cur_enabled:
		_day_look_confirmed = true
		return
	if is_busy:
		return
	if "_enabled" in _photoreal:
		_photoreal.set("_enabled", true)
	if "_look_id" in _photoreal:
		_photoreal.set("_look_id", DAY_LOOK_ID)
	if _photoreal.has_method("_apply_look"):
		_photoreal.call("_apply_look", false)
	_day_look_confirmed = true


func _configure_traffic_if_exposed() -> void:
	if not is_instance_valid(_world):
		push_warning("BenchKit: world unavailable; cannot configure traffic")
		return
	_traffic_owner = _find_node_with_method(_world, "set_traffic_count")
	if not is_instance_valid(_traffic_owner):
		push_warning("BenchKit: no set_traffic_count node found; using scene default traffic")
		return
	_traffic_owner.call("set_traffic_count", _traffic_count)
	_actual_traffic_count = _read_traffic_count()
	if _actual_traffic_count != _traffic_count:
		push_warning("BenchKit: requested %d traffic cars, found %d after configuration" % [
			_traffic_count, _actual_traffic_count
		])
	else:
		print("BenchKit: traffic configured at %d vehicles" % _actual_traffic_count)


func _find_node_with_method(node: Node, method_name: String) -> Node:
	if node.has_method(method_name):
		return node
	for child: Node in node.get_children():
		var found: Node = _find_node_with_method(child, method_name)
		if is_instance_valid(found):
			return found
	return null


func _read_traffic_count() -> int:
	if not is_instance_valid(_traffic_owner):
		return -1
	var traffic_root: Node = _traffic_owner.get_node_or_null("IronBayTraffic")
	if not is_instance_valid(traffic_root):
		return 0
	var actual_count: int = 0
	for car: Node in traffic_root.get_children():
		if not car.is_queued_for_deletion():
			actual_count += 1
	return actual_count


func _set_trees_hidden(hidden: bool) -> int:
	if not is_instance_valid(_world):
		return 0
	if not hidden:
		_restore_tree_visibility()
		return 0
	_hide_tree_nodes_recursive(_world)
	return _tree_visibility.size()


func _hide_tree_nodes_recursive(node: Node) -> int:
	var hidden_count: int = 0
	if node is GeometryInstance3D:
		var node_name: String = node.name.to_lower()
		if node_name.begins_with("coastaltree_") or node_name.begins_with("mc_tree_") or node_name == "ironbaypalms":
			var geometry: GeometryInstance3D = node as GeometryInstance3D
			if not _tree_visibility.has(geometry):
				_tree_visibility[geometry] = geometry.visible
				hidden_count += 1
			geometry.visible = false
	for child: Node in node.get_children():
		hidden_count += _hide_tree_nodes_recursive(child)
	return hidden_count


func _restore_tree_visibility() -> void:
	for node_variant: Variant in _tree_visibility.keys():
		if node_variant is GeometryInstance3D and is_instance_valid(node_variant):
			var geometry: GeometryInstance3D = node_variant as GeometryInstance3D
			geometry.visible = bool(_tree_visibility[node_variant])
	_tree_visibility.clear()


func _build_loop_curve() -> void:
	_loop_curve = Curve3D.new()
	var waypoints: Array[Vector3] = BASELINE_WAYPOINTS
	if _route_name == EXPANDED_ROUTE:
		waypoints = EXPANDED_WAYPOINTS
	elif _route_name == INTERIOR_ROUTE:
		waypoints = INTERIOR_WAYPOINTS
	for pt: Vector3 in waypoints:
		_loop_curve.add_point(pt)
	_loop_len = _loop_curve.get_baked_length()


func _spawn_camera() -> void:
	_cam = Camera3D.new()
	_cam.name = "BenchKitCamera"
	_cam.fov = CAM_FOV
	_cam.far = CAM_FAR
	_cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	if is_instance_valid(_world):
		_world.add_child(_cam)
	else:
		add_child(_cam)
	_cam.make_current()


func _update_camera_pose() -> void:
	if not is_instance_valid(_cam) or _loop_curve == null or _loop_len <= 0.0:
		return
	var d: float = fposmod(_dist_m, _loop_len)
	var pos: Vector3 = _loop_curve.sample_baked(d)
	pos.y = CAM_HEIGHT_M
	var ahead_d: float = fposmod(_dist_m + LOOKAHEAD_M, _loop_len)
	var look_pt: Vector3 = _loop_curve.sample_baked(ahead_d)
	look_pt.y = LOOK_TARGET_Y
	_cam.global_position = pos
	if pos.distance_squared_to(look_pt) > 0.01:
		_cam.look_at(look_pt, Vector3.UP)
	if not _cam.current:
		_cam.make_current()


func _process(delta: float) -> void:
	if _phase == Phase.IDLE or _phase == Phase.DONE:
		return

	var now_usec: int = Time.get_ticks_usec()
	var wall_dt_sec: float = float(now_usec - _last_frame_usec) / 1000000.0
	_last_frame_usec = now_usec
	if wall_dt_sec <= 0.0:
		wall_dt_sec = delta

	if _vsync_hold:
		_hold_vsync()

	# The camera stays parked during the fx settle, so fx runs record the same path as the control.
	if _phase != Phase.SETTLE:
		_dist_m += CAM_SPEED_MPS * delta
	_update_camera_pose()

	if _phase == Phase.WARMUP:
		if not _day_look_confirmed:
			_try_apply_photoreal_day_if_bound()
		_phase_elapsed_sec += wall_dt_sec
		if _phase_elapsed_sec >= WARMUP_SEC:
			if _fx_requested:
				_begin_fx_settle()
			else:
				_begin_recording()
		return

	if _fx_active:
		_fx_reasserts += _enforce_fx()

	if _phase == Phase.SETTLE:
		_phase_elapsed_sec += wall_dt_sec
		if _phase_elapsed_sec >= FX_SETTLE_SEC:
			_begin_recording()
		return

	# Phase.RECORDING
	_phase_elapsed_sec += wall_dt_sec
	var frame_ms: float = wall_dt_sec * 1000.0
	var fps: float = 1000.0 / maxf(frame_ms, 0.001)
	var physics_ms: float = Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
	var draw_calls: float = Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	var prims: float = Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	var vram_mb: float = Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / BYTES_PER_MB
	var process_ms: float = Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	var objects: float = Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)
	var gpu_ms: float = _measured_render_ms("viewport_get_measured_render_time_gpu")
	var cpu_render_ms: float = _measured_render_ms("viewport_get_measured_render_time_cpu")
	var pipe: float = _read_pipeline_compilations()
	var cam_pos: Vector3 = _cam.global_position if is_instance_valid(_cam) else Vector3.ZERO

	_frame_count += 1
	_frame_ms_samples.append(frame_ms)
	_draws_sum += draw_calls
	_prims_sum += prims
	_vram_mb_sum += vram_mb
	_physics_ms_sum += physics_ms
	_process_ms_sum += process_ms
	_objects_sum += objects
	if gpu_ms >= 0.0:
		_gpu_ms_samples.append(gpu_ms)
	if cpu_render_ms >= 0.0:
		_cpu_render_ms_samples.append(cpu_render_ms)
	if _frame_count == 1:
		_pipe_first = pipe
	_pipe_last = pipe
	_pipe_sum += pipe

	_csv_rows.append("%d,%.4f,%.3f,%.2f,%.3f,%.0f,%.0f,%.2f,%.3f,%.3f,%.3f,%.0f,%.0f,%.1f,%.1f" % [
		_frame_count, _phase_elapsed_sec, frame_ms, fps, physics_ms, draw_calls, prims, vram_mb,
		process_ms, gpu_ms, cpu_render_ms, objects, pipe, cam_pos.x, cam_pos.z
	])

	if _phase_elapsed_sec >= _record_sec:
		_finish_benchmark()


func _begin_recording() -> void:
	_phase = Phase.RECORDING
	if _hide_trees:
		_hidden_tree_count = _set_trees_hidden(true)
		print("BenchKit: tree A/B active, hidden_tree_nodes=%d" % _hidden_tree_count)
	_phase_elapsed_sec = 0.0
	_frame_count = 0
	_frame_ms_samples.clear()
	_csv_rows.clear()
	_csv_rows.append("frame,t_sec,frame_ms,fps,physics_ms,draw_calls,prims,vram_mb,process_ms,gpu_ms,cpu_render_ms,objects,pipe_comp,cam_x,cam_z")
	_draws_sum = 0.0
	_prims_sum = 0.0
	_vram_mb_sum = 0.0
	_physics_ms_sum = 0.0
	_process_ms_sum = 0.0
	_objects_sum = 0.0
	_gpu_ms_samples.clear()
	_cpu_render_ms_samples.clear()
	_pipe_first = 0.0
	_pipe_last = 0.0
	_pipe_sum = 0.0
	if _occlusion and not is_instance_valid(_occluder_root):
		_occluder_count = _build_bench_occluders()
	if _fx_active:
		print("BenchKit: fx settle done, re-asserts during settle=%d" % _fx_reasserts)
		_fx_reasserts = 0
	_vsync_reasserts = 0
	_target_ms = 1000.0 / float(Engine.max_fps) if Engine.max_fps > 0 else -1.0
	_print_env()
	_last_frame_usec = Time.get_ticks_usec()
	print("BenchKit: warm-up complete, recording %.1fs" % _record_sec)


func _finish_benchmark() -> void:
	_phase = Phase.DONE
	set_process(false)
	_actual_traffic_count = _read_traffic_count()

	var n: int = _frame_ms_samples.size()
	var avg_ms: float = 0.0
	var p99_ms: float = 0.0
	if n > 0:
		var total_ms: float = 0.0
		for v: float in _frame_ms_samples:
			total_ms += v
		avg_ms = total_ms / float(n)
		var sorted: PackedFloat64Array = _frame_ms_samples.duplicate()
		sorted.sort()
		var p99_idx: int = clampi(int(ceil(float(n) * 0.99)) - 1, 0, n - 1)
		p99_ms = sorted[p99_idx]

	var avg_fps: float = 1000.0 / maxf(avg_ms, 0.001)
	var low1_fps: float = 1000.0 / maxf(p99_ms, 0.001)
	var denom: float = float(maxi(n, 1))
	var avg_draws: float = _draws_sum / denom
	var avg_prims: float = _prims_sum / denom
	var avg_vram_mb: float = _vram_mb_sum / denom
	var avg_physics_ms: float = _physics_ms_sum / denom
	var max_ms: float = 0.0
	var p95_ms: float = 0.0
	var slow_count: int = 0
	var hitch_count: int = 0
	if n > 0:
		var sorted_all: PackedFloat64Array = _frame_ms_samples.duplicate()
		sorted_all.sort()
		max_ms = sorted_all[n - 1]
		p95_ms = sorted_all[clampi(int(ceil(float(n) * 0.95)) - 1, 0, n - 1)]
		for v: float in _frame_ms_samples:
			if v > SLOW_MS:
				slow_count += 1
			if v > HITCH_MS:
				hitch_count += 1
	var gpu_stats: Vector2 = _avg_and_p99(_gpu_ms_samples)
	var cpu_stats: Vector2 = _avg_and_p99(_cpu_render_ms_samples)
	var avg_process_ms: float = _process_ms_sum / denom
	var avg_objects: float = _objects_sum / denom
	var pace: Vector3 = _pacing_stats(avg_ms)

	_write_csv()

	print(("BENCH SUMMARY avg_fps=%.2f low1_fps=%.2f avg_ms=%.2f p99_ms=%.2f draw_calls=%.0f prims=%.0f vram_mb=%.1f physics_ms=%.3f route=%s traffic_requested=%d traffic_actual=%d hidden_trees=%d " +
		"max_ms=%.2f p95_ms=%.2f slow25=%d hitch33=%d gpu_ms=%.2f gpu_p99_ms=%.2f cpu_render_ms=%.2f cpu_render_p99_ms=%.2f " +
		"process_ms=%.3f objects=%.0f pipe_comp_delta=%.0f pipe_comp_sum=%.0f frames=%d uncapped=%s occlusion=%s occluders=%d physics_engine=%s " +
		"fx_off=%s fx_was_on=%s fx_reasserts=%d scale=%.2f render_px=%s refresh_hz=%.1f vsync=%d " +
		"target_ms=%.2f sd_ms=%.2f jitter_ms=%.2f on_target_pct=%.1f vsync_req=%d vsync_reasserts=%d vsync_stuck=%s") % [
		avg_fps, low1_fps, avg_ms, p99_ms, avg_draws, avg_prims, avg_vram_mb, avg_physics_ms,
		_route_name, _traffic_count, _actual_traffic_count, _hidden_tree_count,
		max_ms, p95_ms, slow_count, hitch_count, gpu_stats.x, gpu_stats.y, cpu_stats.x, cpu_stats.y,
		avg_process_ms, avg_objects, _pipe_last - _pipe_first, _pipe_sum, n, str(_uncapped), str(_occlusion),
		_occluder_count, _physics_engine_label(),
		_fx_off_label(), _fx_was_on_label(), _fx_reasserts, _live_scale(), _render_px_label(),
		DisplayServer.screen_get_refresh_rate(), int(DisplayServer.window_get_vsync_mode()),
		_target_ms, pace.x, pace.y, pace.z, _vsync_req, _vsync_reasserts, str(_vsync_stuck)
	])
	_print_worst_frames()
	_restore_fx()

	var tree: SceneTree = get_tree()
	if tree != null:
		tree.quit(0)


func _write_csv() -> void:
	var csv_path: String = _out_path
	if csv_path.is_empty():
		var stamp: String = Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "_")
		csv_path = "%s/bench_%s.csv" % [ProjectSettings.globalize_path(CSV_DIR), stamp]
	elif not csv_path.is_absolute_path():
		csv_path = ProjectSettings.globalize_path(csv_path)
	var abs_dir: String = csv_path.get_base_dir()
	var mk_err: Error = DirAccess.make_dir_recursive_absolute(abs_dir)
	if mk_err != OK and not DirAccess.dir_exists_absolute(abs_dir):
		push_warning("BenchKit: failed to create directory %s (err=%d)" % [abs_dir, int(mk_err)])
		return
	var f: FileAccess = FileAccess.open(csv_path, FileAccess.WRITE)
	if f == null:
		push_warning("BenchKit: failed to open %s for writing (err=%d)" % [csv_path, int(FileAccess.get_open_error())])
		return
	f.store_string("\n".join(_csv_rows) + "\n")
	f.close()
	print("BenchKit: wrote %d frames to %s (%s)" % [_frame_count, csv_path, ProjectSettings.globalize_path(csv_path)])


func _apply_frame_cap_mode() -> void:
	_prev_max_fps = Engine.max_fps
	_vsync_before = int(DisplayServer.window_get_vsync_mode())
	_vsync_after_set = _vsync_before
	if _uncapped:
		Engine.max_fps = 0
		if _vsync_req < 0:
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	if _vsync_req >= 0:
		DisplayServer.window_set_vsync_mode(_vsync_req as DisplayServer.VSyncMode)
		_vsync_hold = true
	_vsync_after_set = int(DisplayServer.window_get_vsync_mode())
	if _vsync_hold and _vsync_after_set != _vsync_req:
		_stop_vsync_hold("V-Sync mode %d did not take (reads %d)" % [_vsync_req, _vsync_after_set])


## Holds --bench-vsync against other scripts (graphics_quality_manager.gd sets V-Sync on after the
## bench starts). One cheap read per frame; a set only when the mode differs.
func _hold_vsync() -> void:
	var cur: int = int(DisplayServer.window_get_vsync_mode())
	if cur == _vsync_req:
		return
	DisplayServer.window_set_vsync_mode(_vsync_req as DisplayServer.VSyncMode)
	if _phase == Phase.RECORDING:
		_vsync_reasserts += 1
	else:
		_vsync_reasserts_pre += 1
	var now_mode: int = int(DisplayServer.window_get_vsync_mode())
	if now_mode != _vsync_req:
		_stop_vsync_hold("V-Sync mode %d did not take (reads %d)" % [_vsync_req, now_mode])
	elif _vsync_reasserts + _vsync_reasserts_pre >= VSYNC_MAX_REASSERTS:
		_stop_vsync_hold("V-Sync was changed back %d times" % (_vsync_reasserts + _vsync_reasserts_pre))


func _stop_vsync_hold(reason: String) -> void:
	_vsync_hold = false
	_vsync_stuck = true
	push_warning("BenchKit: %s; no longer holding --bench-vsync=%d" % [reason, _vsync_req])


## Frame pacing: x = std dev of frame_ms, y = mean absolute change between consecutive frames,
## z = % of frames within ON_TARGET_TOL_MS of the cap's frame time (-1 when uncapped).
func _pacing_stats(mean_ms: float) -> Vector3:
	var n: int = _frame_ms_samples.size()
	if n < 2:
		return Vector3(-1.0, -1.0, -1.0)
	var sq_sum: float = 0.0
	var jitter_sum: float = 0.0
	var on_target: int = 0
	var prev: float = _frame_ms_samples[0]
	for i: int in range(n):
		var v: float = _frame_ms_samples[i]
		sq_sum += (v - mean_ms) * (v - mean_ms)
		if i > 0:
			jitter_sum += absf(v - prev)
		prev = v
		if _target_ms > 0.0 and absf(v - _target_ms) <= ON_TARGET_TOL_MS:
			on_target += 1
	var on_pct: float = 100.0 * float(on_target) / float(n) if _target_ms > 0.0 else -1.0
	return Vector3(sqrt(sq_sum / float(n)), jitter_sum / float(n - 1), on_pct)


func _enable_render_timing() -> void:
	var vp: Viewport = get_viewport()
	if vp == null or not RenderingServer.has_method("viewport_set_measure_render_time"):
		_viewport_rid = RID()
		return
	_viewport_rid = vp.get_viewport_rid()
	RenderingServer.call("viewport_set_measure_render_time", _viewport_rid, true)


func _measured_render_ms(method_name: String) -> float:
	if not _viewport_rid.is_valid() or not RenderingServer.has_method(method_name):
		return -1.0
	return float(RenderingServer.call(method_name, _viewport_rid))


func _resolve_pipeline_monitors() -> void:
	_pipeline_monitor_ids.clear()
	for monitor_name: String in PIPELINE_MONITOR_NAMES:
		if ClassDB.class_has_integer_constant(&"Performance", monitor_name):
			_pipeline_monitor_ids.append(ClassDB.class_get_integer_constant(&"Performance", monitor_name))


func _read_pipeline_compilations() -> float:
	var total: float = 0.0
	for monitor_id: int in _pipeline_monitor_ids:
		total += float(Performance.call("get_monitor", monitor_id))
	return total


func _physics_engine_label() -> String:
	return str(ProjectSettings.get_setting("physics/3d/physics_engine", "DEFAULT")).replace(" ", "_")


func _print_env() -> void:
	var vp: Viewport = get_viewport()
	var vp_occlusion: bool = vp.use_occlusion_culling if vp != null else false
	print("BenchKit: env physics_engine=%s max_fps=%d vsync_mode=%d occlusion_project=%s occlusion_viewport=%s occluders=%d pipeline_monitors=%d render_timing=%s" % [
		_physics_engine_label(), Engine.max_fps, int(DisplayServer.window_get_vsync_mode()),
		str(ProjectSettings.get_setting("rendering/occlusion_culling/use_occlusion_culling", false)),
		str(vp_occlusion), _occluder_count, _pipeline_monitor_ids.size(), str(_viewport_rid.is_valid())
	])
	# V-Sync: project setting, value read before the bench touched it, right after the set, and now.
	var screen_size: Vector2i = DisplayServer.screen_get_size()
	var win_size: Vector2i = DisplayServer.window_get_size()
	print("BenchKit: env display refresh_hz=%.2f vsync_project=%d vsync_before=%d vsync_after_set=%d vsync_actual=%d screen=%dx%d screen_scale=%.2f window=%dx%d render_px=%s scaling_mode=%d scale=%.2f taa=%s msaa_3d=%d screen_aa=%d driver=%s method=%s vsync_req=%d vsync_hold=%s vsync_reasserts_before_rec=%d max_fps=%d target_ms=%.2f" % [
		DisplayServer.screen_get_refresh_rate(), int(ProjectSettings.get_setting(VSYNC_SETTING, 1)),
		_vsync_before, _vsync_after_set, int(DisplayServer.window_get_vsync_mode()),
		screen_size.x, screen_size.y, DisplayServer.screen_get_scale(), win_size.x, win_size.y,
		_render_px_label(), int(vp.scaling_3d_mode) if vp != null else -1, _live_scale(),
		str(vp.use_taa) if vp != null else "-", int(vp.msaa_3d) if vp != null else -1,
		int(vp.screen_space_aa) if vp != null else -1, _rendering_info("get_current_rendering_driver_name"),
		_rendering_info("get_current_rendering_method"), _vsync_req, str(_vsync_hold), _vsync_reasserts_pre,
		Engine.max_fps, _target_ms
	])
	if _fx_active:
		var env: Environment = _live_env()
		print("BenchKit: env fx fx_off=%s fx_was_on=%s live_env=%s pos_shadow_lights=%d dir_lights=%d pos_shadow_atlas=%d" % [
			_fx_off_label(), _fx_was_on_label(), _env_label(env), _fx_pos_shadow_lights, _fx_dir_lights.size(), int(vp.positional_shadow_atlas_size) if vp != null else -1
		])


func _avg_and_p99(samples: PackedFloat64Array) -> Vector2:
	var count: int = samples.size()
	if count == 0:
		return Vector2(-1.0, -1.0)
	var total: float = 0.0
	for v: float in samples:
		total += v
	var sorted_samples: PackedFloat64Array = samples.duplicate()
	sorted_samples.sort()
	var idx: int = clampi(int(ceil(float(count) * 0.99)) - 1, 0, count - 1)
	return Vector2(total / float(count), sorted_samples[idx])


func _print_worst_frames() -> void:
	var n: int = _frame_ms_samples.size()
	if n == 0 or _csv_rows.size() < n + 1:
		return
	var order: Array = range(n)
	order.sort_custom(func(a: int, b: int) -> bool: return _frame_ms_samples[a] > _frame_ms_samples[b])
	print("BENCH WORST columns=%s" % _csv_rows[0])
	for k: int in range(mini(WORST_FRAMES_TO_PRINT, n)):
		var idx: int = int(order[k])
		var prev_row: String = _csv_rows[idx] if idx > 0 else "-"
		print("BENCH WORST #%d %s | prev %s" % [k + 1, _csv_rows[idx + 1], prev_row])


## ---------------------------------------------------------------------------------------------
## Effects-cost bench (1.2.0). Reads the live Environment (camera, else World3D), the root Viewport
## and the DirectionalLight3Ds; never swaps objects, so Photoreal/VisualFidelity do not re-take.
## ---------------------------------------------------------------------------------------------

func _parse_fx_list(raw: String) -> void:
	for part: String in raw.to_lower().split(",", false):
		var fx_name: String = part.strip_edges()
		if fx_name.is_empty() or fx_name == FX_NONE:
			continue
		var names: PackedStringArray = PackedStringArray()
		if fx_name == "all":
			names = FX_NAMES
		elif fx_name == "shadows":
			names = PackedStringArray(["shadows_dir", "shadows_pos"])
		elif FX_NAMES.has(fx_name):
			names = PackedStringArray([fx_name])
		else:
			push_warning("BenchKit: unknown --bench-fx-off name '%s' (use %s, shadows, all or none)" % [
				fx_name, ", ".join(FX_NAMES)
			])
			continue
		for n: String in names:
			if not _fx_off.has(n):
				_fx_off.append(n)
	var ordered: PackedStringArray = PackedStringArray()
	for n: String in FX_NAMES:
		if _fx_off.has(n):
			ordered.append(n)
	_fx_off = ordered
	_fx_env_props.clear()
	for n: String in _fx_off:
		if FX_ENV_PROPS.has(n):
			_fx_env_props.append(FX_ENV_PROPS[n] as StringName)
	_fx_taa = _fx_off.has("taa")
	_fx_shadows_dir = _fx_off.has("shadows_dir")
	_fx_shadows_pos = _fx_off.has("shadows_pos")


func _begin_fx_settle() -> void:
	_apply_fx()
	_phase = Phase.SETTLE
	_phase_elapsed_sec = 0.0
	_last_frame_usec = Time.get_ticks_usec()


func _apply_fx() -> void:
	var vp: Viewport = get_viewport()
	var env: Environment = _live_env()
	var tree: SceneTree = get_tree()
	_fx_dir_lights.clear()
	_fx_pos_shadow_lights = 0
	if tree != null and tree.root != null:
		# One tree search, here only; lights added later are caught by node_added.
		for node: Node in tree.root.find_children("*", "Light3D", true, false):
			var light: Light3D = node as Light3D
			if light == null:
				continue
			if light is DirectionalLight3D:
				_fx_dir_lights.append(light)
			elif light.shadow_enabled and light.is_visible_in_tree():
				_fx_pos_shadow_lights += 1
		if _fx_shadows_dir and not tree.node_added.is_connected(_on_fx_node_added):
			tree.node_added.connect(_on_fx_node_added)
	_fx_was_on.clear()
	for fx_name: String in _fx_off:
		_fx_was_on[fx_name] = _fx_is_on(fx_name, env, vp)
	if vp != null:
		if _fx_taa:
			_fx_vp_orig["use_taa"] = vp.use_taa
		if _fx_shadows_pos:
			_fx_vp_orig["positional_shadow_atlas_size"] = vp.positional_shadow_atlas_size
		if _fx_scale > 0.0:
			_fx_vp_orig["scaling_3d_scale"] = vp.scaling_3d_scale
	_fx_active = true
	_fx_reasserts = 0
	var changes: int = _enforce_fx()
	print("BenchKit: fx applied fx_off=%s fx_was_on=%s scale=%.2f changes=%d live_env=%s day_look_confirmed=%s" % [
		_fx_off_label(), _fx_was_on_label(), _live_scale(), changes, _env_label(env), str(_day_look_confirmed)
	])


func _fx_is_on(fx_name: String, env: Environment, vp: Viewport) -> bool:
	if FX_ENV_PROPS.has(fx_name):
		return env != null and bool(env.get(FX_ENV_PROPS[fx_name]))
	if fx_name == "taa":
		return vp != null and vp.use_taa
	if fx_name == "shadows_pos":
		return vp != null and vp.positional_shadow_atlas_size > 0 and _fx_pos_shadow_lights > 0
	if fx_name == "shadows_dir":
		for lv: Variant in _fx_dir_lights:
			if not is_instance_valid(lv):
				continue
			var light: DirectionalLight3D = lv as DirectionalLight3D
			if light.shadow_enabled and light.is_visible_in_tree():
				return true
	return false


## Holds the requested effects off. Property reads on cached objects only (no tree search).
## Returns how many values it had to switch off on this call.
func _enforce_fx() -> int:
	var fixes: int = 0
	if not _fx_env_props.is_empty():
		var env: Environment = _live_env()
		if env != null:
			if not _fx_env_orig.has(env):
				var orig: Dictionary = {}
				for prop: StringName in _fx_env_props:
					orig[prop] = bool(env.get(prop))
				_fx_env_orig[env] = orig
			for prop: StringName in _fx_env_props:
				if bool(env.get(prop)):
					env.set(prop, false)
					fixes += 1
	var vp: Viewport = get_viewport()
	if vp != null:
		if _fx_taa and vp.use_taa:
			vp.use_taa = false
			fixes += 1
		if _fx_shadows_pos and vp.positional_shadow_atlas_size != 0:
			vp.positional_shadow_atlas_size = 0
			fixes += 1
		if _fx_scale > 0.0 and not is_equal_approx(vp.scaling_3d_scale, _fx_scale):
			vp.scaling_3d_scale = _fx_scale
			fixes += 1
	if _fx_shadows_dir:
		for lv: Variant in _fx_dir_lights:
			if not is_instance_valid(lv):
				continue
			var light: DirectionalLight3D = lv as DirectionalLight3D
			if not _fx_light_orig.has(light):
				_fx_light_orig[light] = light.shadow_enabled
			if light.shadow_enabled:
				light.shadow_enabled = false
				fixes += 1
	return fixes


func _on_fx_node_added(node: Node) -> void:
	if node is DirectionalLight3D and not _fx_dir_lights.has(node):
		_fx_dir_lights.append(node)


func _restore_fx() -> void:
	if not _fx_active:
		return
	_fx_active = false
	var tree: SceneTree = get_tree()
	if tree != null and tree.node_added.is_connected(_on_fx_node_added):
		tree.node_added.disconnect(_on_fx_node_added)
	for env_v: Variant in _fx_env_orig.keys():
		if not (env_v is Environment):
			continue
		var env: Environment = env_v as Environment
		var orig: Dictionary = _fx_env_orig[env_v]
		for prop_v: Variant in orig.keys():
			env.set(prop_v as StringName, bool(orig[prop_v]))
	_fx_env_orig.clear()
	for lv: Variant in _fx_light_orig.keys():
		if is_instance_valid(lv):
			(lv as DirectionalLight3D).shadow_enabled = bool(_fx_light_orig[lv])
	_fx_light_orig.clear()
	_fx_dir_lights.clear()
	var vp: Viewport = get_viewport()
	if vp != null:
		if _fx_vp_orig.has("use_taa"):
			vp.use_taa = bool(_fx_vp_orig["use_taa"])
		if _fx_vp_orig.has("positional_shadow_atlas_size"):
			vp.positional_shadow_atlas_size = int(_fx_vp_orig["positional_shadow_atlas_size"])
		if _fx_vp_orig.has("scaling_3d_scale"):
			vp.scaling_3d_scale = float(_fx_vp_orig["scaling_3d_scale"])
	_fx_vp_orig.clear()
	print("BenchKit: fx restored")


func _live_env() -> Environment:
	var vp: Viewport = get_viewport()
	if vp == null:
		return null
	var cam: Camera3D = vp.get_camera_3d()
	if cam != null and cam.environment != null:
		return cam.environment
	var world: World3D = vp.find_world_3d()
	if world == null:
		return null
	return world.environment if world.environment != null else world.fallback_environment


func _env_label(env: Environment) -> String:
	if env == null:
		return "null"
	if not env.resource_path.is_empty():
		return env.resource_path.replace(" ", "_")
	return "id%d" % env.get_instance_id()


func _fx_off_label() -> String:
	if not _fx_requested:
		return "-"
	return FX_NONE if _fx_off.is_empty() else ",".join(_fx_off)


func _fx_was_on_label() -> String:
	if _fx_was_on.is_empty():
		return "-"
	var parts: PackedStringArray = PackedStringArray()
	for fx_name: String in _fx_off:
		parts.append("%s:%d" % [fx_name, 1 if bool(_fx_was_on.get(fx_name, false)) else 0])
	return ",".join(parts)


func _live_scale() -> float:
	var vp: Viewport = get_viewport()
	return vp.scaling_3d_scale if vp != null else -1.0


## 3D render size: the root window's pixel size times scaling_3d_scale.
func _render_px_label() -> String:
	var vp: Viewport = get_viewport()
	if vp == null:
		return "-"
	var base: Vector2 = Vector2((vp as Window).size) if vp is Window else vp.get_visible_rect().size
	var px: Vector2 = base * vp.scaling_3d_scale
	return "%dx%d" % [roundi(px.x), roundi(px.y)]


func _rendering_info(method_name: String) -> String:
	if RenderingServer.has_method(method_name):
		return str(RenderingServer.call(method_name)).replace(" ", "_")
	if OS.has_method(method_name):
		return str(OS.call(method_name)).replace(" ", "_")
	return "-"


## Bench-only occlusion A/B: a box occluder inside each building body (DecoBldg holders) and each
## MC_Tower mesh, shrunk so it never pokes outside the visible shell. Freed when the bench exits.
func _build_bench_occluders() -> int:
	if not is_instance_valid(_world):
		return 0
	_occluder_root = Node3D.new()
	_occluder_root.name = "BenchKitOccluders"
	_world.add_child(_occluder_root)
	var built: int = 0
	for node: Node in _world.find_children("*", "MeshInstance3D", true, false):
		if built >= OCC_MAX_COUNT:
			break
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi == null or mi.mesh == null or not mi.is_visible_in_tree():
			continue
		var is_tower: bool = String(mi.name).to_lower().begins_with("mc_tower_")
		if not is_tower and not _is_building_body(mi):
			continue
		var local_box: AABB = mi.get_aabb()
		var world_box: AABB = mi.global_transform * local_box
		if world_box.size.y < OCC_MIN_HEIGHT_M:
			continue
		if not is_tower and world_box.position.y > OCC_MAX_BASE_Y_M:
			continue
		if world_box.size.x < OCC_MIN_SIDE_M or world_box.size.z < OCC_MIN_SIDE_M:
			continue
		if world_box.size.x > OCC_MAX_SIDE_M or world_box.size.z > OCC_MAX_SIDE_M:
			continue
		var shape: BoxOccluder3D = BoxOccluder3D.new()
		shape.size = local_box.size * Vector3(OCC_SHRINK, OCC_HEIGHT_SHRINK, OCC_SHRINK)
		var occ: OccluderInstance3D = OccluderInstance3D.new()
		occ.name = "Occ_%s" % String(mi.name)
		occ.occluder = shape
		_occluder_root.add_child(occ)
		var drop: Vector3 = Vector3(0.0, local_box.size.y * (1.0 - OCC_HEIGHT_SHRINK) * 0.5, 0.0)
		occ.global_transform = mi.global_transform * Transform3D(Basis.IDENTITY, local_box.get_center() - drop)
		built += 1
	var vp: Viewport = get_viewport()
	if vp != null:
		vp.use_occlusion_culling = true
	print("BenchKit: built %d bench occluders" % built)
	return built


func _is_building_body(mi: MeshInstance3D) -> bool:
	if String(mi.name).to_lower().begins_with("mc_"):
		return false
	var p: Node = mi.get_parent()
	var depth: int = 0
	while p != null and depth < 4:
		if String(p.name).to_lower().begins_with("decobldg"):
			return true
		p = p.get_parent()
		depth += 1
	return false
