extends Node
class_name IronBayBenchHelpers

@export var duration_sec := 15.0
var _elapsed := 0.0
var _samples: Array[float] = []
var _phys_usec: Array[float] = []
var _draw_calls: Array[int] = []
var _written := false

static func safe_set_instance_shader_param(node: GeometryInstance3D, param: StringName, value: Variant) -> bool:
	if node == null or not is_instance_valid(node):
		return false
	var mat := node.material_override
	if mat == null and node.mesh != null and node.mesh.get_surface_count() > 0:
		mat = node.mesh.surface_get_material(0)
	if mat == null:
		return false
	node.set_instance_shader_parameter(param, value)
	return true

func _process(delta: float) -> void:
	if _written or delta <= 0.0:
		return
	_elapsed += delta
	_samples.append(1.0 / delta)
	_phys_usec.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1_000_000.0)
	_draw_calls.append(int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
	if _elapsed >= duration_sec:
		_write_report()

func _write_report() -> void:
	_written = true
	_samples.sort()
	var n := _samples.size()
	var sum := 0.0
	for v in _samples:
		sum += v
	var p1_idx := maxi(0, int(floor(float(n - 1) * 0.01)))
	var payload := {
		"fps_avg": (sum / float(n)) if n > 0 else 0.0,
		"fps_p1": _samples[p1_idx] if n > 0 else 0.0,
		"physics_usec_avg": _avg_float(_phys_usec),
		"draw_calls_avg": _avg_int(_draw_calls),
		"is_headless": DisplayServer.get_name() == "headless",
		"samples": n,
	}
	var f := FileAccess.open("user://bench_latest.json", FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(payload, "\t"))
		f.close()

func _avg_float(arr: Array[float]) -> float:
	if arr.is_empty():
		return 0.0
	var s := 0.0
	for v in arr:
		s += v
	return s / float(arr.size())

func _avg_int(arr: Array[int]) -> float:
	if arr.is_empty():
		return 0.0
	var s := 0.0
	for v in arr:
		s += v
	return float(s) / float(arr.size())
