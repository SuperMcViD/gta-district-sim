class_name CutsceneBridgeModule
extends "res://scripts/core/activity_module.gd"

## Iron Bay Cutscene Bridge Module (v1.0.0).
## Self-contained cinematic bridge providing optional startup intro video playback
## and procedural 3D in-engine cutscenes ("Crate Drop" / "Keys on the Hood") with
## zero edits to core scripts, zero .glb dependencies, and zero protected hotkey bindings.

signal intro_started(video_path: String)
signal intro_finished(skipped: bool)
signal cutscene_started(cutscene_id: String)
signal cutscene_shot_changed(cutscene_id: String, shot_index: int, subtitle: String)
signal cutscene_finished(cutscene_id: String, skipped: bool)
signal cinematic_audio_ducking_changed(active: bool, duck_db: float)
signal _step_done

const VERSION: String = "1.1.0"
const DATA_PATH: String = "res://modules/cutscene_bridge/data/cutscenes.json"
const SAVE_SECTION: String = "cutscene_bridge"
const DEFAULT_SETTLE_BEAT_SEC: float = 0.25
const DEFAULT_DUCK_DB: float = -14.0
const DEFAULT_FADE_SEC: float = 0.28
const DEFAULT_LETTERBOX_RATIO: float = 0.11
const AMBIENCE_BUS_NAMES: Array[String] = [
	"Ambience",
	"CityAmbience",
	"Ambient",
	"Environment",
	"WorldAmbience",
]

const OverlayScript := preload("res://modules/cutscene_bridge/cutscene_overlay.gd")
const StageScript := preload("res://modules/cutscene_bridge/cutscene_stage.gd")

var _data: Dictionary = {}
var _aliases: Dictionary = {}
var _persisted: Dictionary = {
	"skip_intro": false,
	"intro_seen": false,
	"replay_intro": false,
	"intro_video_path": "",
	"seen_arsenal": false,
	"seen_pink_slip_sprint": false,
	"seen_m01_coastal_drop_to_m02": false,
	"seen_m02_to_m03_harbor_getaway": false,
}

var _overlay: CanvasLayer = null
var _stage: Node3D = null
var _world: Node3D = null

var _playing: bool = false
var _active_mode: String = "" # "intro" | "cutscene"
var _active_cutscene_id: String = ""
var _session_id: int = 0
var _skip_requested: bool = false
var _startup_intro_checked: bool = false

var _shot_tween: Tween = null
var _duck_tween: Tween = null
var _audio_ducked: bool = false
var _saved_bus_db: Dictionary = {} # bus_index: int -> float

var _prev_camera: Camera3D = null
var _locked_player: Node = null
var _player_prev_physics: bool = true
var _player_prev_unhandled: bool = true
var _locked_vehicle: Node = null
var _vehicle_prev_controlled: bool = false
var _controls_locked: bool = false

var _eb_signal_arities: Dictionary = {}
var _eb_connected: bool = false


func _init() -> void:
	module_id = "cutscene_bridge"
	display_name = "Cutscene Bridge"
	version = VERSION


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_READY:
			_on_module_ready()
		NOTIFICATION_EXIT_TREE:
			_on_module_exit_tree()


func _on_module_ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	reload_cutscene_data()
	_load_persisted_from_save_manager()
	_ensure_overlay()
	_connect_event_bus()
	print("CutsceneBridge v%s: module loaded (cutscenes=%d)" % [VERSION, get_available_cutscenes().size()])


func _on_module_exit_tree() -> void:
	_session_id += 1
	_kill_shot_tween()
	_restore_audio_ducking(true)
	_teardown_stage()
	_restore_gameplay_camera()
	_unlock_player_controls()
	if is_instance_valid(_overlay):
		_overlay.call("deactivate")
	_playing = false
	_active_mode = ""
	_active_cutscene_id = ""


func register_world_nodes(root: Node) -> void:
	_world = root as Node3D
	_ensure_overlay()
	_connect_event_bus()
	if not _startup_intro_checked:
		_startup_intro_checked = true
		call_deferred("_maybe_play_startup_intro")


func get_hud_summary() -> Dictionary:
	return {
		"module_id": module_id,
		"display_name": display_name,
		"version": VERSION,
		"status": "playing" if _playing else "ready",
		"active_cutscene": _active_cutscene_id,
	}


func save_state() -> Dictionary:
	return _persisted.duplicate(true)


func load_state(data: Dictionary) -> void:
	if data.is_empty():
		return
	for key in data.keys():
		_persisted[str(key)] = data[key]


# ==============================================================================
# PUBLIC API — INTRO
# ==============================================================================

func play_intro(force_replay: bool = false) -> bool:
	if _playing:
		return false
	var video_path: String = _resolve_intro_video_path()
	if video_path.is_empty():
		return false
	var should_replay: bool = force_replay or bool(_read_pref("replay_intro", false))
	if not should_replay:
		if bool(_read_pref("skip_intro", false)) or bool(_read_pref("intro_seen", false)):
			return false
		if _is_automated_or_headless():
			return false
	if not ResourceLoader.exists(video_path):
		push_warning("CutsceneBridge v%s: intro video not found at %s (skipping without blocking)" % [VERSION, video_path])
		return false
	var stream: VideoStream = load(video_path) as VideoStream
	if stream == null:
		push_warning("CutsceneBridge v%s: failed to load VideoStream at %s" % [VERSION, video_path])
		return false

	_write_pref("replay_intro", false)
	_session_id += 1
	var my_session: int = _session_id
	_playing = true
	_active_mode = "intro"
	_active_cutscene_id = "intro"
	_skip_requested = false

	_run_intro_sequence(my_session, video_path, stream)
	return true


func configure_intro_video_path(path: String) -> void:
	_write_pref("intro_video_path", path.strip_edges())


func set_skip_intro(enabled: bool) -> void:
	_write_pref("skip_intro", enabled)


func get_skip_intro() -> bool:
	return bool(_read_pref("skip_intro", false))


func request_intro_replay() -> void:
	_write_pref("replay_intro", true)


func mark_intro_seen(seen: bool = true) -> void:
	_write_pref("intro_seen", seen)


# ==============================================================================
# PUBLIC API — SEQUENCER
# ==============================================================================

func play_cutscene(cutscene_id: String, context: Dictionary = {}) -> bool:
	if _playing:
		return false
	var resolved_id: String = _resolve_cutscene_id(cutscene_id)
	if resolved_id.is_empty():
		push_warning("CutsceneBridge v%s: unknown cutscene '%s'" % [VERSION, cutscene_id])
		return false
	var cutscenes: Dictionary = _data.get("cutscenes", {}) as Dictionary
	var def: Dictionary = (cutscenes.get(resolved_id, {}) as Dictionary).duplicate(true)
	var shots: Array = def.get("shots", []) as Array
	if shots.is_empty():
		push_warning("CutsceneBridge v%s: cutscene '%s' has no shots" % [VERSION, resolved_id])
		return false

	_session_id += 1
	var my_session: int = _session_id
	_playing = true
	_active_mode = "cutscene"
	_active_cutscene_id = resolved_id
	_skip_requested = false

	_run_cutscene_sequence(my_session, resolved_id, def, context)
	return true


func skip_active() -> void:
	if not _playing:
		return
	_skip_requested = true
	_kill_shot_tween()
	if is_instance_valid(_stage):
		var ap: AnimationPlayer = _stage.call("get_animation_player") as AnimationPlayer
		if is_instance_valid(ap):
			ap.stop()
	if is_instance_valid(_overlay) and _active_mode == "intro":
		_overlay.call("stop_video")
	_step_done.emit()


func is_playing() -> bool:
	return _playing


func has_cutscene(cutscene_id: String) -> bool:
	return not _resolve_cutscene_id(cutscene_id).is_empty()


func has_seen_cutscene(cutscene_id: String) -> bool:
	var resolved_id: String = _resolve_cutscene_id(cutscene_id)
	if resolved_id.is_empty():
		resolved_id = cutscene_id.strip_edges().to_lower()
	return bool(_read_pref("seen_%s" % resolved_id, false))


func set_cutscene_seen(cutscene_id: String, seen: bool) -> void:
	var resolved_id: String = _resolve_cutscene_id(cutscene_id)
	if resolved_id.is_empty():
		resolved_id = cutscene_id.strip_edges().to_lower()
	if not resolved_id.is_empty():
		_write_pref("seen_%s" % resolved_id, seen)


func get_available_cutscenes() -> PackedStringArray:
	var out := PackedStringArray()
	var cutscenes: Variant = _data.get("cutscenes", {})
	if cutscenes is Dictionary:
		var keys: Array = (cutscenes as Dictionary).keys()
		keys.sort()
		for k in keys:
			out.append(str(k))
	return out


func reload_cutscene_data() -> bool:
	_data = {}
	_aliases = {}
	if not FileAccess.file_exists(DATA_PATH):
		push_warning("CutsceneBridge v%s: missing %s" % [VERSION, DATA_PATH])
		return false
	var f: FileAccess = FileAccess.open(DATA_PATH, FileAccess.READ)
	if f == null:
		push_warning("CutsceneBridge v%s: unable to open %s" % [VERSION, DATA_PATH])
		return false
	var raw: String = f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		push_warning("CutsceneBridge v%s: invalid JSON in %s" % [VERSION, DATA_PATH])
		return false
	_data = parsed as Dictionary
	var cutscenes: Variant = _data.get("cutscenes", {})
	if cutscenes is Dictionary:
		for key in (cutscenes as Dictionary).keys():
			var cid: String = str(key).strip_edges().to_lower()
			_aliases[cid] = str(key)
			var entry: Variant = (cutscenes as Dictionary)[key]
			if entry is Dictionary:
				var al: Variant = (entry as Dictionary).get("aliases", [])
				if al is Array:
					for a in (al as Array):
						_aliases[str(a).strip_edges().to_lower()] = str(key)
	return true


# ==============================================================================
# PUBLIC API — AUDIO DUCKING
# ==============================================================================

func set_cinematic_audio_ducking(active: bool, duck_db_override: float = NAN) -> void:
	var defaults: Dictionary = _data.get("defaults", {}) as Dictionary
	var duck_db: float = float(defaults.get("audio_duck_db", DEFAULT_DUCK_DB))
	if not is_nan(duck_db_override):
		duck_db = duck_db_override

	if active:
		_apply_audio_ducking(duck_db)
	else:
		_restore_audio_ducking(false)


func _apply_audio_ducking(duck_db: float) -> void:
	if is_instance_valid(_duck_tween):
		_duck_tween.kill()
		_duck_tween = null

	var targets: Array[int] = _find_ambience_bus_indices()
	for idx in targets:
		if not _saved_bus_db.has(idx):
			_saved_bus_db[idx] = AudioServer.get_bus_volume_db(idx)

	_audio_ducked = true
	var tree: SceneTree = get_tree()
	if tree != null:
		tree.set_meta(&"cinematic_audio_ducking", true)

	if not targets.is_empty() and is_inside_tree():
		_duck_tween = create_tween()
		_duck_tween.set_parallel(true)
		for idx in targets:
			var base_db: float = float(_saved_bus_db[idx])
			var target_db: float = base_db + duck_db
			_duck_tween.tween_method(
				func(val: float) -> void:
					if idx >= 0 and idx < AudioServer.bus_count:
						AudioServer.set_bus_volume_db(idx, val),
				AudioServer.get_bus_volume_db(idx),
				target_db,
				0.22
			)

	cinematic_audio_ducking_changed.emit(true, duck_db)
	_emit_event_bus("cinematic_audio_ducking", [true, duck_db])


func _restore_audio_ducking(immediate: bool) -> void:
	if is_instance_valid(_duck_tween):
		_duck_tween.kill()
		_duck_tween = null

	var was_ducked: bool = _audio_ducked
	_audio_ducked = false
	var tree: SceneTree = get_tree()
	if tree != null:
		tree.set_meta(&"cinematic_audio_ducking", false)

	if immediate or not is_inside_tree() or _saved_bus_db.is_empty():
		for idx_var in _saved_bus_db.keys():
			var idx: int = int(idx_var)
			if idx >= 0 and idx < AudioServer.bus_count:
				AudioServer.set_bus_volume_db(idx, float(_saved_bus_db[idx_var]))
		_saved_bus_db.clear()
	else:
		var saved_copy: Dictionary = _saved_bus_db.duplicate()
		_saved_bus_db.clear()
		_duck_tween = create_tween()
		_duck_tween.set_parallel(true)
		for idx_var in saved_copy.keys():
			var idx: int = int(idx_var)
			if idx >= 0 and idx < AudioServer.bus_count:
				var restore_db: float = float(saved_copy[idx_var])
				_duck_tween.tween_method(
					func(val: float) -> void:
						if idx >= 0 and idx < AudioServer.bus_count:
							AudioServer.set_bus_volume_db(idx, val),
					AudioServer.get_bus_volume_db(idx),
					restore_db,
					0.24
				)

	if was_ducked:
		cinematic_audio_ducking_changed.emit(false, 0.0)
		_emit_event_bus("cinematic_audio_ducking", [false, 0.0])


func _find_ambience_bus_indices() -> Array[int]:
	var indices: Array[int] = []
	for bus_name in AMBIENCE_BUS_NAMES:
		var idx: int = AudioServer.get_bus_index(bus_name)
		if idx >= 0 and not indices.has(idx):
			indices.append(idx)
	return indices


# ==============================================================================
# INTERNAL SEQUENCERS
# ==============================================================================

func _maybe_play_startup_intro() -> void:
	var video_path: String = _resolve_intro_video_path()
	if video_path.is_empty():
		return
	play_intro(false)


func _run_intro_sequence(my_session: int, video_path: String, stream: VideoStream) -> void:
	_ensure_overlay()
	var intro_cfg: Dictionary = _data.get("intro", {}) as Dictionary
	var title_text: String = str(intro_cfg.get("title", "Iron Bay: Districts Expanding."))
	var tagline_text: String = str(intro_cfg.get("subtitle", ""))
	var skippable: bool = bool(intro_cfg.get("skippable", true))
	var fade_in_sec: float = maxf(0.0, float(intro_cfg.get("fade_in_sec", 0.35)))
	var fade_out_sec: float = maxf(0.0, float(intro_cfg.get("fade_out_sec", 0.35)))
	var duck_db: float = float(intro_cfg.get("audio_duck_db", DEFAULT_DUCK_DB))
	var settle_sec: float = _get_default_settle_beat()

	_lock_player_controls()
	set_cinematic_audio_ducking(true, duck_db)
	intro_started.emit(video_path)
	_emit_event_bus("intro_started", [video_path])

	_overlay.call("set_fade_alpha", 1.0)
	_overlay.call("start_video", stream, title_text, tagline_text, skippable)
	if fade_in_sec > 0.0:
		_overlay.call("fade_to", 0.0, fade_in_sec)
	else:
		_overlay.call("set_fade_alpha", 0.0)

	# Await either video natural finish or skip_active()
	await _step_done
	if my_session != _session_id or not is_inside_tree():
		return

	var was_skipped: bool = _skip_requested
	if not was_skipped and fade_out_sec > 0.0:
		var ft: Tween = _overlay.call("fade_to", 1.0, fade_out_sec) as Tween
		if is_instance_valid(ft):
			await ft.finished
	if my_session != _session_id or not is_inside_tree():
		return

	_overlay.call("deactivate")
	mark_intro_seen(true)
	_restore_audio_ducking(was_skipped)
	_reset_actors_interpolation()

	# Hold control lock across settle beat before unlocking player input
	if settle_sec > 0.0 and is_inside_tree():
		var settle_tw: Tween = create_tween()
		settle_tw.tween_interval(settle_sec)
		await settle_tw.finished
	if my_session != _session_id or not is_inside_tree():
		return

	_unlock_player_controls()
	_playing = false
	_active_mode = ""
	_active_cutscene_id = ""
	intro_finished.emit(was_skipped)
	_emit_event_bus("intro_finished", [was_skipped])


func _run_cutscene_sequence(my_session: int, resolved_id: String, def: Dictionary, context: Dictionary) -> void:
	_ensure_overlay()
	var defaults: Dictionary = _data.get("defaults", {}) as Dictionary
	var title_text: String = str(def.get("title", resolved_id.capitalize()))
	var preset: String = str(def.get("stage_preset", "crate_drop"))
	var shots: Array = def.get("shots", []) as Array
	var settle_sec: float = maxf(0.0, float(def.get("settle_beat_sec", defaults.get("settle_beat_sec", DEFAULT_SETTLE_BEAT_SEC))))
	var duck_db: float = float(def.get("audio_duck_db", defaults.get("audio_duck_db", DEFAULT_DUCK_DB)))
	var fade_sec: float = maxf(0.0, float(def.get("fade_sec", defaults.get("fade_sec", DEFAULT_FADE_SEC))))
	var letterbox_ratio: float = float(defaults.get("letterbox_ratio", DEFAULT_LETTERBOX_RATIO))

	_capture_gameplay_camera()
	_lock_player_controls()
	set_cinematic_audio_ducking(true, duck_db)

	var anchor: Transform3D = _compute_stage_anchor(context)
	_stage = StageScript.new() as Node3D
	var stage_parent: Node = _world if is_instance_valid(_world) else self
	stage_parent.add_child(_stage)
	_stage.call("build_stage", preset, anchor, shots)

	var cut_cam: Camera3D = _stage.call("get_camera") as Camera3D
	if is_instance_valid(cut_cam):
		cut_cam.make_current()
	_reset_actors_interpolation()

	_overlay.call("set_fade_alpha", 1.0)
	_overlay.call("activate_cinematic", title_text, letterbox_ratio, true)
	cutscene_started.emit(resolved_id)
	_emit_event_bus("cutscene_started", [resolved_id])
	if fade_sec > 0.0:
		_overlay.call("fade_to", 0.0, fade_sec)
	else:
		_overlay.call("set_fade_alpha", 0.0)

	var anim_player: AnimationPlayer = _stage.call("get_animation_player") as AnimationPlayer

	for i in range(shots.size()):
		if _skip_requested or my_session != _session_id or not is_inside_tree():
			break
		var shot: Dictionary = shots[i] as Dictionary
		var dur: float = maxf(0.15, float(shot.get("duration", 2.5)))
		var speaker: String = str(shot.get("speaker", ""))
		var subtitle: String = str(shot.get("subtitle", ""))

		_stage.call("prepare_shot", i)
		_reset_actors_interpolation()
		_overlay.call("set_title_card", title_text, "", i == 0)
		_overlay.call("set_subtitle", speaker, subtitle)
		cutscene_shot_changed.emit(resolved_id, i, subtitle)
		_emit_event_bus("cutscene_shot_changed", [resolved_id, i, subtitle])

		var anim_name: StringName = _stage.call("get_shot_animation_name", i) as StringName
		if is_instance_valid(anim_player) and anim_player.has_animation(anim_name):
			anim_player.play(anim_name)
			_await_animation_with_timeout(anim_player, dur + 0.5)
			await _step_done
		else:
			_await_interval(dur)
			await _step_done

		if my_session != _session_id or not is_inside_tree():
			return

	var was_skipped: bool = _skip_requested
	_kill_shot_tween()
	if not was_skipped and fade_sec > 0.0 and is_instance_valid(_overlay):
		var ft: Tween = _overlay.call("fade_to", 1.0, fade_sec * 0.8) as Tween
		if is_instance_valid(ft):
			await ft.finished
	if my_session != _session_id or not is_inside_tree():
		return

	# Restore gameplay camera IMMEDIATELY on end/skip & clear physics interpolation smear
	_teardown_stage()
	_restore_gameplay_camera()
	_reset_actors_interpolation()
	_overlay.call("deactivate")
	_write_pref("seen_%s" % resolved_id, true)
	_restore_audio_ducking(was_skipped)

	# Hold control lock across settle_beat_sec (0.25s) before unlocking player controls
	if settle_sec > 0.0 and is_inside_tree():
		var settle_tw: Tween = create_tween()
		settle_tw.tween_interval(settle_sec)
		await settle_tw.finished
	if my_session != _session_id or not is_inside_tree():
		return

	_unlock_player_controls()
	_reset_actors_interpolation()
	_playing = false
	_active_mode = ""
	_active_cutscene_id = ""
	cutscene_finished.emit(resolved_id, was_skipped)
	_emit_event_bus("cutscene_finished", [resolved_id, was_skipped])


func _await_animation_with_timeout(anim_player: AnimationPlayer, timeout_sec: float) -> void:
	_kill_shot_tween()
	_shot_tween = create_tween()
	# Godot 4.8 Tween.tween_await() with timeout safeguard
	if _shot_tween.has_method("tween_await"):
		var awaiter: Variant = _shot_tween.call("tween_await", anim_player.animation_finished)
		if awaiter != null and awaiter.has_method("set_timeout"):
			awaiter.call("set_timeout", timeout_sec)
	else:
		_shot_tween.tween_interval(timeout_sec)
	_shot_tween.finished.connect(_on_shot_tween_finished, CONNECT_ONE_SHOT)


func _await_interval(duration: float) -> void:
	_kill_shot_tween()
	_shot_tween = create_tween()
	_shot_tween.tween_interval(duration)
	_shot_tween.finished.connect(_on_shot_tween_finished, CONNECT_ONE_SHOT)


func _on_shot_tween_finished() -> void:
	_shot_tween = null
	_step_done.emit()


func _kill_shot_tween() -> void:
	if is_instance_valid(_shot_tween):
		if _shot_tween.finished.is_connected(_on_shot_tween_finished):
			_shot_tween.finished.disconnect(_on_shot_tween_finished)
		_shot_tween.kill()
		_shot_tween = null


# ==============================================================================
# CAMERA, STAGE & PLAYER CONTROL LOCKING
# ==============================================================================

func _ensure_overlay() -> void:
	if is_instance_valid(_overlay):
		return
	_overlay = OverlayScript.new() as CanvasLayer
	add_child(_overlay)
	if _overlay.has_signal("skip_requested"):
		_overlay.connect("skip_requested", skip_active)
	if _overlay.has_signal("video_finished"):
		_overlay.connect("video_finished", _on_overlay_video_finished)


func _on_overlay_video_finished() -> void:
	if _playing and _active_mode == "intro":
		_step_done.emit()


func _teardown_stage() -> void:
	if is_instance_valid(_stage):
		_stage.call("teardown")
		_stage.queue_free()
		_stage = null


func _capture_gameplay_camera() -> void:
	_prev_camera = null
	var vp: Viewport = get_viewport()
	if vp != null:
		_prev_camera = vp.get_camera_3d()


func _restore_gameplay_camera() -> void:
	if is_instance_valid(_prev_camera):
		_prev_camera.make_current()
		_prev_camera.reset_physics_interpolation()
		_prev_camera = null
		return
	var player: Node = _find_player()
	if is_instance_valid(player):
		var pcam: Camera3D = player.get_node_or_null("CameraPivot/SpringArm3D/Camera3D") as Camera3D
		if is_instance_valid(pcam):
			pcam.make_current()
			pcam.reset_physics_interpolation()


func _lock_player_controls() -> void:
	if _controls_locked:
		return
	_controls_locked = true
	var player: Node = _find_player()
	if is_instance_valid(player):
		_locked_player = player
		_player_prev_physics = player.is_physics_processing()
		_player_prev_unhandled = player.is_processing_unhandled_input()
		player.set_physics_process(false)
		player.set_process_unhandled_input(false)
		if player is CharacterBody3D:
			(player as CharacterBody3D).velocity = Vector3.ZERO
		var veh: Variant = player.get("current_vehicle")
		if veh is Node and is_instance_valid(veh as Node):
			_locked_vehicle = veh as Node
			_vehicle_prev_controlled = bool(_locked_vehicle.get("is_player_controlled"))
			if _locked_vehicle.has_method("set_player_controlled"):
				_locked_vehicle.call("set_player_controlled", false)
			elif _locked_vehicle.has_method("apply_parked_state"):
				_locked_vehicle.call("apply_parked_state")
	_emit_event_bus("player_control_locked", [true])


func _unlock_player_controls() -> void:
	if not _controls_locked:
		return
	_controls_locked = false
	if is_instance_valid(_locked_player):
		_locked_player.set_physics_process(_player_prev_physics)
		_locked_player.set_process_unhandled_input(_player_prev_unhandled)
	_locked_player = null
	if is_instance_valid(_locked_vehicle):
		if _vehicle_prev_controlled and _locked_vehicle.has_method("set_player_controlled"):
			_locked_vehicle.call("set_player_controlled", true)
	_locked_vehicle = null
	_vehicle_prev_controlled = false
	_emit_event_bus("player_control_locked", [false])


func _reset_actors_interpolation() -> void:
	if is_instance_valid(_stage):
		_stage.call("reset_stage_interpolation")
	if is_instance_valid(_prev_camera):
		_prev_camera.reset_physics_interpolation()
	var player: Node = _locked_player if is_instance_valid(_locked_player) else _find_player()
	if is_instance_valid(player) and player is Node3D:
		(player as Node3D).reset_physics_interpolation()
		var pcam: Node = player.get_node_or_null("CameraPivot/SpringArm3D/Camera3D")
		if pcam is Node3D:
			(pcam as Node3D).reset_physics_interpolation()
	var veh: Node = _locked_vehicle
	if not is_instance_valid(veh) and is_instance_valid(player):
		var v: Variant = player.get("current_vehicle")
		if v is Node and is_instance_valid(v as Node):
			veh = v as Node
	if is_instance_valid(veh) and veh is Node3D:
		(veh as Node3D).reset_physics_interpolation()


func _compute_stage_anchor(context: Dictionary) -> Transform3D:
	var ctx_xf: Variant = context.get("anchor_transform", null)
	if ctx_xf is Transform3D:
		return ctx_xf as Transform3D
	var ctx_pos: Variant = context.get("anchor_position", null)
	if ctx_pos is Vector3:
		return Transform3D(Basis.IDENTITY, ctx_pos as Vector3)
	var player: Node = _find_player()
	if is_instance_valid(player) and player is Node3D:
		var p3: Node3D = player as Node3D
		var fwd: Vector3 = -p3.global_basis.z
		fwd.y = 0.0
		if fwd.length_squared() < 0.001:
			fwd = Vector3.FORWARD
		fwd = fwd.normalized()
		var origin: Vector3 = p3.global_position + fwd * 14.0
		origin.y = maxf(0.0, p3.global_position.y - 0.1)
		return Transform3D(Basis.IDENTITY, origin)
	return Transform3D(Basis.IDENTITY, Vector3(-24.0, 0.0, 18.0))


func _find_player() -> Node:
	var tree: SceneTree = get_tree()
	if tree == null:
		return null
	var p: Node = tree.get_first_node_in_group("player")
	if is_instance_valid(p):
		return p
	p = tree.get_first_node_in_group("player_on_foot")
	if is_instance_valid(p):
		return p
	if is_instance_valid(_world):
		return _world.get_node_or_null("Player")
	return null


# ==============================================================================
# EVENTBUS INTEGRATION (GUARDED + ARITY-CHECKED)
# ==============================================================================

func _connect_event_bus() -> void:
	if _eb_connected:
		return
	var eb: Node = get_node_or_null("/root/EventBus")
	if eb == null:
		return
	_eb_connected = true
	_eb_signal_arities.clear()
	for sig_info in eb.get_signal_list():
		if sig_info is Dictionary:
			var sig_name: String = str((sig_info as Dictionary).get("name", ""))
			var sig_args: Variant = (sig_info as Dictionary).get("args", [])
			var arity: int = (sig_args as Array).size() if sig_args is Array else 0
			_eb_signal_arities[sig_name] = arity

	_connect_eb_signal(eb, "cutscene_requested", true)
	_connect_eb_signal(eb, "play_cutscene", true)
	_connect_eb_signal(eb, "mission_started", false)
	_connect_eb_signal(eb, "activity_started", false)


func _connect_eb_signal(eb: Node, sig_name: String, force_even_if_seen: bool) -> void:
	if not _eb_signal_arities.has(sig_name):
		return
	var arity: int = int(_eb_signal_arities[sig_name])
	var cb: Callable
	if force_even_if_seen:
		match arity:
			1:
				cb = _on_eb_explicit_1
			2:
				cb = _on_eb_explicit_2
			3:
				cb = _on_eb_explicit_3
			_:
				return
	else:
		match arity:
			1:
				cb = _on_eb_auto_1
			2:
				cb = _on_eb_auto_2
			3:
				cb = _on_eb_auto_3
			_:
				return
	if not eb.is_connected(sig_name, cb):
		eb.connect(sig_name, cb)


func _on_eb_explicit_1(a: Variant) -> void:
	_handle_eb_trigger(str(a), {}, true)


func _on_eb_explicit_2(a: Variant, b: Variant) -> void:
	var ctx: Dictionary = b as Dictionary if b is Dictionary else {"secondary": b}
	_handle_eb_trigger(str(a), ctx, true)


func _on_eb_explicit_3(a: Variant, b: Variant, c: Variant) -> void:
	var ctx: Dictionary = c as Dictionary if c is Dictionary else {"secondary": b, "tertiary": c}
	_handle_eb_trigger(str(a), ctx, true)


func _on_eb_auto_1(a: Variant) -> void:
	_handle_eb_trigger(str(a), {}, false)


func _on_eb_auto_2(a: Variant, b: Variant) -> void:
	if not _handle_eb_trigger(str(a), {"label": str(b)}, false):
		_handle_eb_trigger(str(b), {"source": str(a)}, false)


func _on_eb_auto_3(a: Variant, b: Variant, c: Variant) -> void:
	if not _handle_eb_trigger(str(a), {"label": str(b), "extra": c}, false):
		_handle_eb_trigger(str(b), {"source": str(a), "extra": c}, false)


func _handle_eb_trigger(candidate: String, context: Dictionary, force_even_if_seen: bool) -> bool:
	var resolved_id: String = _resolve_cutscene_id(candidate)
	if resolved_id.is_empty():
		return false
	if not force_even_if_seen and (has_seen_cutscene(resolved_id) or _is_automated_or_headless()):
		return false
	return play_cutscene(resolved_id, context)


func _emit_event_bus(sig_name: String, args: Array) -> void:
	var eb: Node = get_node_or_null("/root/EventBus")
	if eb == null:
		return
	if not _eb_signal_arities.has(sig_name):
		return
	var expected: int = int(_eb_signal_arities[sig_name])
	if expected != args.size():
		return
	match args.size():
		0:
			eb.emit_signal(sig_name)
		1:
			eb.emit_signal(sig_name, args[0])
		2:
			eb.emit_signal(sig_name, args[0], args[1])
		3:
			eb.emit_signal(sig_name, args[0], args[1], args[2])


# ==============================================================================
# SAVEMANAGER INTEGRATION (GUARDED + 2-ARG/3-ARG SAFE)
# ==============================================================================

func _load_persisted_from_save_manager() -> void:
	var sm: Node = get_node_or_null("/root/SaveManager")
	if sm == null:
		return
	if sm.has_method("get_module_state"):
		var stored: Variant = sm.call("get_module_state", SAVE_SECTION, {})
		if stored is Dictionary:
			for k in (stored as Dictionary).keys():
				_persisted[str(k)] = (stored as Dictionary)[k]
		return
	if sm.has_method("get_value"):
		var arity: int = _get_method_arg_count(sm, "get_value")
		for k in _persisted.keys():
			var key_str: String = str(k)
			if arity >= 3:
				_persisted[key_str] = sm.call("get_value", SAVE_SECTION, key_str, _persisted[key_str])
			elif arity == 2:
				_persisted[key_str] = sm.call("get_value", "%s/%s" % [SAVE_SECTION, key_str], _persisted[key_str])


func _read_pref(key: String, default_value: Variant) -> Variant:
	var sm: Node = get_node_or_null("/root/SaveManager")
	if sm != null:
		if sm.has_method("get_module_state"):
			var stored: Variant = sm.call("get_module_state", SAVE_SECTION, {})
			if stored is Dictionary and (stored as Dictionary).has(key):
				return (stored as Dictionary)[key]
		elif sm.has_method("get_value"):
			var arity: int = _get_method_arg_count(sm, "get_value")
			if arity >= 3:
				return sm.call("get_value", SAVE_SECTION, key, _persisted.get(key, default_value))
			elif arity == 2:
				return sm.call("get_value", "%s/%s" % [SAVE_SECTION, key], _persisted.get(key, default_value))
	return _persisted.get(key, default_value)


func _write_pref(key: String, value: Variant) -> void:
	_persisted[key] = value
	var sm: Node = get_node_or_null("/root/SaveManager")
	if sm == null:
		return
	if sm.has_method("set_module_state"):
		sm.call("set_module_state", SAVE_SECTION, _persisted.duplicate(true))
	elif sm.has_method("set_value"):
		var arity: int = _get_method_arg_count(sm, "set_value")
		if arity >= 3:
			sm.call("set_value", SAVE_SECTION, key, value)
		elif arity == 2:
			sm.call("set_value", "%s/%s" % [SAVE_SECTION, key], value)


func _get_method_arg_count(obj: Object, method_name: String) -> int:
	for m in obj.get_method_list():
		if m is Dictionary and str((m as Dictionary).get("name", "")) == method_name:
			var args: Variant = (m as Dictionary).get("args", [])
			return (args as Array).size() if args is Array else 0
	return 0


# ==============================================================================
# HELPERS
# ==============================================================================

func _resolve_cutscene_id(raw_id: String) -> String:
	var key: String = raw_id.strip_edges().to_lower()
	if key.is_empty():
		return ""
	return str(_aliases.get(key, ""))


func _resolve_intro_video_path() -> String:
	var pref_path: String = str(_read_pref("intro_video_path", "")).strip_edges()
	if not pref_path.is_empty():
		return pref_path
	var intro_cfg: Dictionary = _data.get("intro", {}) as Dictionary
	return str(intro_cfg.get("video_path", "")).strip_edges()


func _get_default_settle_beat() -> float:
	var defaults: Dictionary = _data.get("defaults", {}) as Dictionary
	return maxf(0.0, float(defaults.get("settle_beat_sec", DEFAULT_SETTLE_BEAT_SEC)))


func _is_automated_or_headless() -> bool:
	if DisplayServer.get_name() == "headless":
		return true
	var args: PackedStringArray = OS.get_cmdline_user_args()
	for flag in ["--skip-intro", "--bench", "--qa-bench", "--lookcheck", "--gfxshot", "--copcheck", "--copdrive"]:
		if args.has(flag):
			return true
	return false
