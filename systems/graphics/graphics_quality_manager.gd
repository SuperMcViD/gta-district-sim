class_name GraphicsQualityManager
extends Node

## Iron Bay graphics presets: LOW / MEDIUM / HIGH / ULTRA (F4 cycles them in-game).
## Dec 2026 60 FPS pass:
##  - SDFGI and volumetric fog moved off HIGH into the opt-in ULTRA preset. On HIGH they pushed the
##    Apple M4 frame past 16.6 ms; HIGH now relies on PSSM sun shadows, sky ambient + reflections,
##    SSAO, SSR, ACES + glow and depth fog.
##  - HIGH / ULTRA run dynamic resolution: measured GPU time steers the 3D render scale (FSR 1 below
##    100 %) so frame time stays inside the 60 FPS budget on Retina / 4K outputs.
##  - MEDIUM (GTX 1660 Ti Max-Q default) keeps FSR 2 at 77 % and drops to 2 shadow splits.

enum Quality { LOW, MEDIUM, HIGH, ULTRA, LAPTOP }
const QUALITY_NAMES: Array[String] = ["LOW", "MEDIUM", "HIGH", "ULTRA", "LAPTOP"]
const SAVE_KEY := "graphics/quality"
const GPU_BUDGET_HIGH_MS := 14.0
const GPU_BUDGET_LOW_MS := 10.5
const DYN_SCALE_MIN := 0.6
const DYN_SCALE_STEP := 0.05
const SSR_STEPS: Array[int] = [16, 24, 40, 64, 0]
const SHADOW_DISTANCES: Array[float] = [90.0, 140.0, 200.0, 240.0, 120.0]

## Survives Esc > Restart Scene so an F4 choice sticks for the session.
static var session_quality: int = -1

@export var world_env: WorldEnvironment
@export var sun: DirectionalLight3D
@export var force_quality: int = -1

var current_quality: int = Quality.HIGH
var dynamic_resolution: bool = false
var render_scale: float = 1.0
var gpu_ms: float = 0.0
var _gpu_acc: float = 0.0
var _gpu_frames: int = 0
var _gpu_window: float = 0.0
var _vp_rid: RID = RID()


func _ready() -> void:
	add_to_group(&"graphics_quality")
	if DisplayServer.get_name() == "headless":
		set_process(false)
		return
	call_deferred("_apply_initial")


func _apply_initial() -> void:
	var vp: Viewport = get_viewport()
	if vp:
		_vp_rid = vp.get_viewport_rid()
		RenderingServer.viewport_set_measure_render_time(_vp_rid, true)
	apply(_pick_quality())


func _pick_quality() -> int:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--preset="):
			var wanted: String = a.get_slice("=", 1).to_upper()
			var idx: int = QUALITY_NAMES.find(wanted)
			if idx >= 0:
				return idx
	if force_quality >= 0:
		return force_quality
	if session_quality >= 0:
		return session_quality
	var sm: Node = get_node_or_null("/root/SaveManager")
	if sm and sm.has_method("get_value"):
		var saved: Variant = sm.call("get_value", SAVE_KEY, -1)
		if typeof(saved) == TYPE_INT and int(saved) >= 0:
			return int(saved)
	var gpu: String = RenderingServer.get_video_adapter_name().to_lower()
	if gpu.contains("apple"):
		return Quality.HIGH
	if gpu.contains("1660") or gpu.contains("max-q") or OS.get_name() == "Windows":
		return Quality.LAPTOP
	return Quality.MEDIUM


func cycle_quality() -> String:
	apply((current_quality + 1) % QUALITY_NAMES.size())
	return get_quality_name()


func get_quality_name() -> String:
	return QUALITY_NAMES[clampi(current_quality, 0, QUALITY_NAMES.size() - 1)]


func get_stats() -> Dictionary:
	var sdfgi_on: bool = false
	var vol_on: bool = false
	if world_env and world_env.environment:
		sdfgi_on = world_env.environment.sdfgi_enabled
		vol_on = world_env.environment.volumetric_fog_enabled
	return {
		"quality": get_quality_name(),
		"render_scale": render_scale,
		"gpu_ms": gpu_ms,
		"dynamic": dynamic_resolution,
		"sdfgi": sdfgi_on,
		"volumetric_fog": vol_on,
	}


func apply(q: int) -> void:
	var cq: int = clampi(q, Quality.LOW, Quality.LAPTOP)
	current_quality = cq
	session_quality = cq
	if DisplayServer.get_name() == "headless":
		return
	var is_laptop: bool = cq == Quality.LAPTOP
	var ultra: bool = cq == Quality.ULTRA
	var high_up: bool = cq == Quality.HIGH or cq == Quality.ULTRA
	if world_env and world_env.environment:
		var env: Environment = world_env.environment
		env.sdfgi_enabled = ultra
		env.volumetric_fog_enabled = ultra
		env.ssr_enabled = (cq == Quality.MEDIUM or high_up)
		env.ssr_max_steps = SSR_STEPS[cq]
		env.ssao_enabled = (cq != Quality.LOW)
		env.ssil_enabled = false
		env.glow_enabled = true
		env.fog_enabled = true
	RenderingServer.directional_shadow_atlas_set_size(4096 if high_up else 2048, true)
	var soft_modes: Array[int] = [
		RenderingServer.SHADOW_QUALITY_SOFT_LOW,
		RenderingServer.SHADOW_QUALITY_SOFT_LOW,
		RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM,
		RenderingServer.SHADOW_QUALITY_SOFT_HIGH,
		RenderingServer.SHADOW_QUALITY_SOFT_LOW,
	]
	RenderingServer.directional_soft_shadow_filter_set_quality(soft_modes[cq])
	if sun:
		sun.directional_shadow_max_distance = SHADOW_DISTANCES[cq]
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if high_up else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	var vp: Viewport = get_viewport()
	if vp:
		dynamic_resolution = high_up
		# Trim mip/LOD pressure on 8 GB RAM / Laptop GPUs while keeping crisp detail on M4 HIGH/ULTRA.
		vp.mesh_lod_threshold = 1.6 if (is_laptop or cq == Quality.LOW) else 1.0
		vp.texture_mipmap_bias = 0.5 if is_laptop else (0.75 if cq == Quality.LOW else 0.0)
		if high_up:
			vp.use_taa = true
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
			_set_render_scale(1.0)
		elif is_laptop or cq == Quality.LOW:
			# Spatial FSR 1 + FXAA avoids FSR 2's temporal buffer VRAM/TAA overhead on 8 GB laptops.
			vp.use_taa = false
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
			vp.fsr_sharpness = 0.35
			render_scale = 0.80 if is_laptop else 0.67
			vp.scaling_3d_scale = render_scale
		else:
			# FSR 2 does its own temporal AA; TAA on top only blurs
			vp.use_taa = false
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
			render_scale = 0.77
			vp.scaling_3d_scale = render_scale
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus and bus.has_signal("graphics_quality_changed"):
		bus.emit_signal("graphics_quality_changed", cq)


func _set_render_scale(s: float) -> void:
	var vp: Viewport = get_viewport()
	if vp == null:
		return
	render_scale = clampf(s, DYN_SCALE_MIN, 1.0)
	vp.scaling_3d_scale = render_scale
	if render_scale >= 0.999:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	else:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
		vp.fsr_sharpness = 0.35


func _process(delta: float) -> void:
	if not _vp_rid.is_valid():
		return
	_gpu_acc += RenderingServer.viewport_get_measured_render_time_gpu(_vp_rid)
	_gpu_frames += 1
	_gpu_window += delta
	if _gpu_window < 0.75:
		return
	gpu_ms = _gpu_acc / float(maxi(_gpu_frames, 1))
	_gpu_acc = 0.0
	_gpu_frames = 0
	_gpu_window = 0.0
	if not dynamic_resolution:
		return
	if gpu_ms > GPU_BUDGET_HIGH_MS and render_scale > DYN_SCALE_MIN + 0.001:
		_set_render_scale(render_scale - DYN_SCALE_STEP)
	elif gpu_ms < GPU_BUDGET_LOW_MS and render_scale < 0.999:
		_set_render_scale(render_scale + DYN_SCALE_STEP)
