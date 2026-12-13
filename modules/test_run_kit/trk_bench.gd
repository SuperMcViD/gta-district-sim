## Iron Bay deterministic benchmark harness (Top 100 #5 & #6).
## Activated only when "--bench" is passed in OS.get_cmdline_user_args().
## Flies a fixed camera path at a fixed RNG seed and logs frame ms, avg FPS, 1% low,
## draw calls, primitives, VRAM MB, and physics ms to CSV, then quits cleanly.
extends Node

const SETTLE_SEC: float = 4.5
const DEFAULT_RUN_SEC: float = 12.0
const BENCH_SEED: int = 133742

# Fixed camera waypoints: [position, look_at] spanning coast arterial (beautifier trees),
# downtown skyline (ModernCity sidewalk trees), main intersection, and bay overlook.
const WAYPOINTS: Array = [
	[Vector3(-42.0, 5.5, -100.0), Vector3(-56.0, 4.0, -40.0)],
	[Vector3(-36.0, 6.0, 10.0), Vector3(-56.0, 4.5, 80.0)],
	[Vector3(-12.0, 10.0, 80.0), Vector3(36.0, 14.0, 10.0)],
	[Vector3(38.0, 8.5, -18.0), Vector3(-4.0, 12.0, -90.0)],
	[Vector3(-25.0, 26.0, -110.0), Vector3(18.0, 6.0, 20.0)],
]

var _world: Node3D = null
var _cam: Camera3D = null
var _run_sec: float = DEFAULT_RUN_SEC
var _hide_beautifier_trees: bool = false
var _out_path: String = ""

var _phase: int = 0   # 0 = wait/settle, 1 = flying & recording, 2 = done
var _t: float = 0.0
var _frame_idx: int = 0
var _hidden_trees: int = 0

var _rows: PackedStringArray = PackedStringArray()
var _frame_ms_list: PackedFloat64Array = PackedFloat64Array()
var _draws_sum: float = 0.0
var _prims_sum: float = 0.0
var _prims_max: float = 0.0
var _phys_sum: float = 0.0
var _vram_last: float = 0.0


func configure(world: Node3D, user_args: PackedStringArray) -> void:
	_world = world
	seed(BENCH_SEED)
	_hide_beautifier_trees = user_args.has("--bench-no-trees")
	for a in user_args:
		if a.begins_with("--bench-sec="):
			_run_sec = maxf(2.0, float(a.get_slice("=", 1)))
		elif a.begins_with("--bench-out="):
			_out_path = a.get_slice("=", 1)
	if _out_path.is_empty():
		var dt: String = Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "_")
		var suffix: String = "_notrees" if _hide_beautifier_trees else ""
		_out_path = ProjectSettings.globalize_path("res://logs/bench_%s%s.csv" % [dt, suffix])
	process_mode = Node.PROCESS_MODE_ALWAYS
	print("IronBayBench: armed (seed=%d, settle=%.1fs, run=%.1fs, hide_beautifier_trees=%s, out=%s)" % [
		BENCH_SEED, SETTLE_SEC, _run_sec, str(_hide_beautifier_trees), _out_path])


func _process(delta: float) -> void:
	if _phase == 2:
		return
	_t += delta
	if _phase == 0:
		if _t < SETTLE_SEC:
			return
		_start_flight()
		return

	# Phase 1: fly fixed spline & sample frame metrics
	var frac: float = clampf(_t / _run_sec, 0.0, 1.0)
	_position_camera(frac)

	var frame_ms: float = delta * 1000.0
	var fps: float = 1000.0 / maxf(frame_ms, 0.001)
	var draws: float = Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	var prims: float = Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	var vram_mb: float = Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0
	var phys_ms: float = Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0

	_frame_idx += 1
	_frame_ms_list.append(frame_ms)
	_draws_sum += draws
	_prims_sum += prims
	_prims_max = maxf(_prims_max, prims)
	_phys_sum += phys_ms
	_vram_last = vram_mb

	_rows.append("%d,%.4f,%.3f,%.2f,%.0f,%.0f,%.1f,%.3f" % [
		_frame_idx, _t, frame_ms, fps, draws, prims, vram_mb, phys_ms])

	if _t >= _run_sec:
		_finish()


func _start_flight() -> void:
	_phase = 1
	_t = 0.0
	_rows.clear()
	_rows.append("frame,t_sec,frame_ms,fps,draws,primitives,vram_mb,physics_ms")
	if _hide_beautifier_trees and is_instance_valid(_world):
		_hidden_trees = _hide_polyhaven_trees(_world)
		print("IronBayBench: hid %d Poly Haven beautifier trees" % _hidden_trees)
	_cam = Camera3D.new()
	_cam.name = "IronBayBenchCamera"
	_cam.fov = 70.0
	_cam.far = 1200.0
	if is_instance_valid(_world):
		_world.add_child(_cam)
	else:
		add_child(_cam)
	_position_camera(0.0)
	_cam.make_current()
	print("IronBayBench: flight started (%.1fs)" % _run_sec)


func _position_camera(frac: float) -> void:
	if not is_instance_valid(_cam):
		return
	var seg_count: int = WAYPOINTS.size() - 1
	var scaled: float = frac * float(seg_count)
	var idx: int = mini(int(floor(scaled)), seg_count - 1)
	var u: float = clampf(scaled - float(idx), 0.0, 1.0)
	var s: float = u * u * (3.0 - 2.0 * u)   # smoothstep easing between waypoints
	var p0: Vector3 = WAYPOINTS[idx][0] as Vector3
	var l0: Vector3 = WAYPOINTS[idx][1] as Vector3
	var p1: Vector3 = WAYPOINTS[idx + 1][0] as Vector3
	var l1: Vector3 = WAYPOINTS[idx + 1][1] as Vector3
	var pos: Vector3 = p0.lerp(p1, s)
	var look_pt: Vector3 = l0.lerp(l1, s)
	_cam.global_position = pos
	_cam.look_at(look_pt, Vector3.UP)


func _hide_polyhaven_trees(root: Node) -> int:
	var n: int = 0
	for child in root.get_children():
		var nm: String = child.name.to_lower()
		var sf: String = ""
		if child.scene_file_path != null:
			sf = child.scene_file_path.to_lower()
		if (nm.contains("island_tree") or nm.contains("jacaranda") or sf.contains("island_tree") or sf.contains("jacaranda")) and child is Node3D:
			(child as Node3D).visible = false
			n += 1
		else:
			n += _hide_polyhaven_trees(child)
	return n


func _finish() -> void:
	_phase = 2
	var n: int = _frame_ms_list.size()
	var avg_ms: float = 0.0
	var p99_ms: float = 0.0
	if n > 0:
		var total_ms: float = 0.0
		for v in _frame_ms_list:
			total_ms += v
		avg_ms = total_ms / float(n)
		var sorted: PackedFloat64Array = _frame_ms_list.duplicate()
		sorted.sort()
		p99_ms = sorted[mini(n - 1, int(floor(float(n) * 0.99)))]
	var avg_fps: float = 1000.0 / maxf(avg_ms, 0.001)
	var low_1pct_fps: float = 1000.0 / maxf(p99_ms, 0.001)
	var avg_draws: float = _draws_sum / float(maxi(n, 1))
	var avg_prims: float = _prims_sum / float(maxi(n, 1))
	var avg_phys: float = _phys_sum / float(maxi(n, 1))

	var summary: String = "IronBayBench SUMMARY: frames=%d avg_fps=%.1f low_1pct_fps=%.1f avg_ms=%.2f p99_ms=%.2f avg_draws=%.0f avg_prims=%.0f max_prims=%.0f vram_mb=%.1f avg_phys_ms=%.2f hidden_trees=%d" % [
		n, avg_fps, low_1pct_fps, avg_ms, p99_ms, avg_draws, avg_prims, _prims_max, _vram_last, avg_phys, _hidden_trees]
	print(summary)
	_rows.append("# " + summary)

	var dir_path: String = _out_path.get_base_dir()
	if not dir_path.is_empty():
		DirAccess.make_dir_recursive_absolute(dir_path)
	var f: FileAccess = FileAccess.open(_out_path, FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(_rows) + "\n")
		f.close()
		print("IronBayBench: wrote %s" % _out_path)
	else:
		push_warning("IronBayBench: failed to write CSV at %s" % _out_path)
	get_tree().quit(0)
