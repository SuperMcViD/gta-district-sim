## Iron Bay frame pacing module (frame_pacing).
## 1.0.0 (Claude, Dec 13 2026). With the 60 FPS cap on a 120 Hz Mac display, V-Sync makes frame
## times alternate between 13-15 ms and 17-19 ms (bench suite 20261213_172654: 11% of frames within
## 1 ms of 16.67 ms with V-Sync on, 73% with it off). While a frame cap is set (Engine.max_fps > 0)
## on a platform listed in module.json, this module turns V-Sync off, and turns it off again after
## systems/graphics/graphics_quality_manager.gd switches it on (its apply() runs at startup and on F4).
## No core file changes and no new input. It stops if another script keeps changing V-Sync
## (8 times in 10 s), and stays inert in headless runs and when BenchKit gets --bench-vsync.
## Turn it off with "enabled": false in module.json or --disable-module=frame_pacing.
extends "res://scripts/core/activity_module.gd"

const VERSION: String = "1.0.0"
const MODULE_ID: String = "frame_pacing"
const MANIFEST_PATH: String = "res://modules/frame_pacing/module.json"
const VSYNC_SETTING: String = "display/window/vsync/vsync_mode"
const BENCH_VSYNC_ARG: String = "--bench-vsync="
const FIGHT_LIMIT: int = 8
const FIGHT_WINDOW_SEC: float = 10.0

var _active: bool = false
var _enabled: bool = true
var _want_mode: int = DisplayServer.VSYNC_DISABLED
var _interval_sec: float = 0.5
var _since_check_sec: float = 0.0
var _applied_once: bool = false
var _reset_times: Array[float] = []
var _status: String = "starting"


func _init() -> void:
	module_id = MODULE_ID
	display_name = "Frame Pacing"
	version = VERSION


func _ready() -> void:
	set_physics_process(false)
	set_process_input(false)
	set_process_unhandled_input(false)
	process_mode = Node.PROCESS_MODE_ALWAYS
	var settings: Dictionary = _read_settings()
	_want_mode = clampi(int(settings.get("vsync_mode_when_capped", DisplayServer.VSYNC_DISABLED)), 0, 3)
	_interval_sec = clampf(float(settings.get("check_interval_sec", 0.5)), 0.1, 5.0)
	var platforms: PackedStringArray = PackedStringArray(["macOS"])
	var raw_platforms: Variant = settings.get("platforms", null)
	if raw_platforms is Array:
		platforms = PackedStringArray()
		for p: Variant in (raw_platforms as Array):
			platforms.append(str(p))
	var reason: String = ""
	if not bool(settings.get("enabled", true)):
		reason = "disabled in module.json"
	elif DisplayServer.get_name() == "headless":
		reason = "headless run"
	elif not platforms.has(OS.get_name()):
		reason = "platform %s is not in %s" % [OS.get_name(), ", ".join(platforms)]
	elif _bench_vsync_requested():
		reason = "BenchKit --bench-vsync controls V-Sync in this run"
	_active = reason.is_empty()
	if _active:
		_status = "watching"
		print("FramePacing %s: active (V-Sync %d while capped, platform %s)" % [VERSION, _want_mode, OS.get_name()])
		_check()
	else:
		_status = "inactive: " + reason
		print("FramePacing %s: inactive (%s)" % [VERSION, reason])
	set_process(_active)


func _process(delta: float) -> void:
	_since_check_sec += delta
	if _since_check_sec < _interval_sec:
		return
	_since_check_sec = 0.0
	_check()


## One read per check; a set only when the mode differs. Uncapped play (max_fps 0) is left alone,
## because V-Sync off without a cap means unlimited FPS.
func _check() -> void:
	if not (_active and _enabled):
		return
	if Engine.max_fps <= 0:
		return
	var cur: int = int(DisplayServer.window_get_vsync_mode())
	if cur == _want_mode:
		return
	DisplayServer.window_set_vsync_mode(_want_mode as DisplayServer.VSyncMode)
	var now_mode: int = int(DisplayServer.window_get_vsync_mode())
	if now_mode != _want_mode:
		_stop("V-Sync mode %d did not take (reads %d)" % [_want_mode, now_mode])
		return
	if not _applied_once:
		_applied_once = true
		_status = "V-Sync %d (cap %d FPS)" % [_want_mode, Engine.max_fps]
		print("FramePacing %s: V-Sync %d -> %d (frame cap %d FPS)" % [VERSION, cur, _want_mode, Engine.max_fps])
		return
	var now_sec: float = float(Time.get_ticks_msec()) / 1000.0
	_reset_times.append(now_sec)
	while not _reset_times.is_empty() and now_sec - _reset_times[0] > FIGHT_WINDOW_SEC:
		_reset_times.pop_front()
	print("FramePacing %s: another script set V-Sync to %d; set back to %d" % [VERSION, cur, _want_mode])
	if _reset_times.size() >= FIGHT_LIMIT:
		_stop("another script changed V-Sync %d times in %.0f s" % [_reset_times.size(), FIGHT_WINDOW_SEC])


func _stop(reason: String) -> void:
	_active = false
	_status = "stopped: " + reason
	set_process(false)
	push_warning("FramePacing %s: %s; V-Sync left as it is" % [VERSION, reason])


## Called by ModuleRegistry.set_module_enabled(). Disabling hands V-Sync back to the project setting.
func set_enabled(enabled: bool) -> void:
	_enabled = enabled
	set_process(_active and _enabled)
	if not enabled and _applied_once:
		DisplayServer.window_set_vsync_mode(int(ProjectSettings.get_setting(VSYNC_SETTING, 1)) as DisplayServer.VSyncMode)
		_applied_once = false
		_status = "disabled"


func get_hud_summary() -> Dictionary:
	return {
		"module_id": module_id,
		"display_name": display_name,
		"status": _status,
	}


func _bench_vsync_requested() -> bool:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with(BENCH_VSYNC_ARG):
			return true
	return false


func _read_settings() -> Dictionary:
	var registry: Node = get_node_or_null("/root/ModuleRegistry")
	var manifest: Dictionary = {}
	if registry != null and registry.has_method("get_manifest"):
		var m: Variant = registry.call("get_manifest", MODULE_ID)
		if m is Dictionary:
			manifest = m as Dictionary
	if manifest.is_empty() and FileAccess.file_exists(MANIFEST_PATH):
		var f: FileAccess = FileAccess.open(MANIFEST_PATH, FileAccess.READ)
		if f != null:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				manifest = parsed as Dictionary
	var settings: Variant = manifest.get("settings", {})
	return settings as Dictionary if settings is Dictionary else {}
