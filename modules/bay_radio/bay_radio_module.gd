## Iron Bay Car Radio v1.0.0 (ported from GTA7 RadioModel.ts).
## Fisher-Yates no-repeat shuffle deck per station, OFF -> 0..N-1 -> OFF dial wrap,
## auto-tunes when boarding any vehicle, cycles stations with Period (.) and Comma (,).
## Plug-in ActivityModule: zero frozen core edits, --disable-module=bay_radio safe.
extends "res://scripts/core/activity_module.gd"

const ConfigScript = preload("res://modules/bay_radio/radio_config.gd")
const VERSION: String = "1.0.0"
const NEXT_ACTION: String = "radio_next_station"
const PREV_ACTION: String = "radio_prev_station"

signal station_changed(station_index: int, station_name: String, track_title: String)

const STATIONS: Array = [
	{
		"freq": "88.5 FM", "name": "NEON SYNTHWAVE", "color": Color(0.98, 0.24, 0.78),
		"bpm": 116.0, "wave": "saw", "root": 146.83,
		"tracks": ["Midnight Causeway", "Art Deco Pulse", "Palm Grid 1986", "Chrome Horizon"],
	},
	{
		"freq": "94.1 FM", "name": "COASTLINE LO-FI", "color": Color(0.24, 0.90, 1.0),
		"bpm": 86.0, "wave": "sine", "root": 174.61,
		"tracks": ["Boardwalk Breeze", "Tidepool Keys", "Golden Pier", "Warm Salt Air"],
	},
	{
		"freq": "101.9 FM", "name": "IRON BAY BASS", "color": Color(1.0, 0.72, 0.14),
		"bpm": 128.0, "wave": "square", "root": 110.00,
		"tracks": ["Turbo Sub Drop", "Harbor Bounce", "Nitro Apex", "Skyline 808"],
	},
	{
		"freq": "106.7 FM", "name": "SUNSET ROCK", "color": Color(1.0, 0.34, 0.22),
		"bpm": 120.0, "wave": "tri", "root": 164.81,
		"tracks": ["Freeway Overdrive", "Riptide Riff", "Neon Highway", "East Loop Thunder"],
	},
]

@export var config: Resource = null

var _station_idx: int = -1   # -1 = Radio OFF
var _decks: Array = []       # Per-station shuffled track index arrays
var _cursors: Array = []     # Per-station deck cursor
var _last_tracks: Array = [] # Anti-repeat across Fisher-Yates reshuffles
var _in_vehicle: bool = false
var _paused: bool = false
var _rng := RandomNumberGenerator.new()

var _player_node: AudioStreamPlayer = null
var _stream_cache: Dictionary = {}   # "s_t" -> AudioStreamWAV
var _hud: CanvasLayer = null
var _toast_panel: PanelContainer = null
var _toast_label: Label = null
var _toast_timer: float = 0.0


func _init() -> void:
	module_id = "bay_radio"
	display_name = "Iron Bay Car Radio"
	version = VERSION


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_rng.randomize()
	if config == null:
		config = ConfigScript.new()
	_reg_key(NEXT_ACTION, KEY_PERIOD)
	_reg_key(PREV_ACTION, KEY_COMMA)
	_init_decks()
	_setup_audio()
	_build_hud()
	print("BayRadio v%s: module loaded (4 FM stations; . / , to tune)" % VERSION)


func register_world_nodes(_root: Node) -> void:
	call_deferred("_bind_signals")


func _bind_signals() -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus == null:
		return
	if bus.has_signal("pause_toggled") and not bus.is_connected("pause_toggled", _on_pause):
		bus.connect("pause_toggled", _on_pause)
	if bus.has_signal("player_entered_vehicle") and not bus.is_connected("player_entered_vehicle", _on_entered_vehicle):
		bus.connect("player_entered_vehicle", _on_entered_vehicle)
	if bus.has_signal("player_exited_vehicle") and not bus.is_connected("player_exited_vehicle", _on_exited_vehicle):
		bus.connect("player_exited_vehicle", _on_exited_vehicle)


func _on_pause(p: bool) -> void:
	_paused = p
	if is_instance_valid(_player_node):
		_player_node.stream_paused = p


func _on_entered_vehicle(_veh: Variant) -> void:
	_in_vehicle = true
	if bool(config.get("auto_tune_on_enter")) and _station_idx < 0:
		tune_in_random()
	elif _station_idx >= 0:
		_play_current_station()


func _on_exited_vehicle(_veh: Variant) -> void:
	_in_vehicle = false
	if is_instance_valid(_player_node):
		_player_node.stop()


func _init_decks() -> void:
	_decks.clear()
	_cursors.clear()
	_last_tracks.clear()
	for i in range(STATIONS.size()):
		var tracks: Array = (STATIONS[i] as Dictionary)["tracks"] as Array
		_decks.append(_fisher_yates(tracks.size(), -1))
		_cursors.append(0)
		_last_tracks.append(-1)


## Ported from GTA7 RadioModel.ts: Fisher-Yates shuffle with anti-repeat head swap.
func _fisher_yates(count: int, avoid_first: int) -> Array[int]:
	var arr: Array[int] = []
	for i in range(count):
		arr.append(i)
	for i in range(count - 1, 0, -1):
		var j: int = _rng.randi_range(0, i)
		var tmp: int = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
	if count > 1 and avoid_first >= 0 and arr[0] == avoid_first:
		var swap_idx: int = _rng.randi_range(1, count - 1)
		var tmp2: int = arr[0]
		arr[0] = arr[swap_idx]
		arr[swap_idx] = tmp2
	return arr


func tune_in_random() -> void:
	_station_idx = _rng.randi_range(0, STATIONS.size() - 1)
	_play_current_station()


func cycle_station(dir: int) -> void:
	# OFF (-1) -> 0 .. N-1 -> OFF (-1)
	var total: int = STATIONS.size() + 1
	var shifted: int = (_station_idx + 1 + dir + total) % total
	_station_idx = shifted - 1
	if _station_idx < 0:
		if is_instance_valid(_player_node):
			_player_node.stop()
		station_changed.emit(-1, "RADIO OFF", "")
		_show_toast("RADIO OFF  [. / ,]", Color(0.68, 0.72, 0.78))
		return
	_play_current_station()


func _next_track_for(si: int) -> int:
	var deck: Array = _decks[si] as Array
	var cur: int = int(_cursors[si])
	if cur >= deck.size():
		deck = _fisher_yates(deck.size(), int(_last_tracks[si]))
		_decks[si] = deck
		cur = 0
	var track_i: int = int(deck[cur])
	_cursors[si] = cur + 1
	_last_tracks[si] = track_i
	return track_i


func _play_current_station() -> void:
	if _station_idx < 0 or _station_idx >= STATIONS.size():
		return
	var st: Dictionary = STATIONS[_station_idx] as Dictionary
	var tracks: Array = st["tracks"] as Array
	var ti: int = _next_track_for(_station_idx)
	var title: String = str(tracks[ti])
	var wav: AudioStreamWAV = _get_or_synth_track(_station_idx, ti, st)
	if is_instance_valid(_player_node) and wav != null:
		_player_node.stream = wav
		_player_node.volume_db = float(config.get("volume_db"))
		_player_node.play()
	station_changed.emit(_station_idx, str(st["name"]), title)
	_show_toast("%s  •  %s  —  \"%s\"  [. / ,]" % [str(st["freq"]), str(st["name"]), title], st["color"] as Color)


## Synthesizes a clean 4-second seamless musical loop per station/track (cached).
func _get_or_synth_track(si: int, ti: int, st: Dictionary) -> AudioStreamWAV:
	var key: String = "%d_%d" % [si, ti]
	if _stream_cache.has(key):
		return _stream_cache[key] as AudioStreamWAV
	var sr: int = 16000
	var dur: float = 3.2
	var samples: int = int(sr * dur)
	var buf := PackedByteArray()
	buf.resize(samples * 2)
	var root_hz: float = float(st["root"]) * (1.0 + float(ti) * 0.06)
	var wave_kind: String = str(st["wave"])
	var bpm: float = float(st["bpm"])
	var beat_sec: float = 60.0 / bpm
	var scale_ratios: Array[float] = [1.0, 1.189, 1.335, 1.498, 1.782, 2.0]
	for i in range(samples):
		var t: float = float(i) / float(sr)
		var beat_idx: int = int(floor(t / (beat_sec * 0.5)))
		var step_phase: float = fmod(t, beat_sec * 0.5) / (beat_sec * 0.5)
		var env: float = clampf(1.0 - step_phase * 0.72, 0.12, 1.0)
		var note_ratio: float = scale_ratios[(beat_idx + ti * 2 + (beat_idx / 4)) % scale_ratios.size()]
		var f: float = root_hz * note_ratio
		var bass_f: float = root_hz * (0.5 if ((beat_idx / 4) % 2 == 0) else 0.5946)
		var lead: float = _osc(wave_kind, t * f)
		var bass: float = sin(TAU * bass_f * t)
		var kick_t: float = fmod(t, beat_sec)
		var kick: float = sin(TAU * (95.0 - kick_t * 180.0) * kick_t) * exp(-kick_t * 22.0) if kick_t < 0.14 else 0.0
		var fade_edge: float = minf(1.0, minf(t * 25.0, (dur - t) * 25.0))
		var v: float = (lead * 0.20 * env + bass * 0.24 + kick * 0.30) * fade_edge
		var s16: int = clampi(int(v * 26000.0), -32767, 32767)
		buf[i * 2] = s16 & 0xFF
		buf[i * 2 + 1] = (s16 >> 8) & 0xFF
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sr
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = samples
	wav.data = buf
	_stream_cache[key] = wav
	return wav


func _osc(kind: String, cyc: float) -> float:
	var p: float = cyc - floor(cyc)
	match kind:
		"saw":
			return 2.0 * p - 1.0
		"square":
			return 1.0 if p < 0.5 else -1.0
		"tri":
			return 4.0 * absf(p - 0.5) - 1.0
		_:
			return sin(TAU * p)


func _setup_audio() -> void:
	_player_node = AudioStreamPlayer.new()
	_player_node.name = "BayRadioAudio"
	var bus_name: StringName = config.get("audio_bus_name") as StringName
	if AudioServer.get_bus_index(bus_name) >= 0:
		_player_node.bus = bus_name
	add_child(_player_node)


func _unhandled_input(event: InputEvent) -> void:
	if _paused:
		return
	if event.is_action_pressed(NEXT_ACTION):
		cycle_station(1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(PREV_ACTION):
		cycle_station(-1)
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer = maxf(0.0, _toast_timer - delta)
		if _toast_timer <= 0.0 and is_instance_valid(_toast_panel):
			_toast_panel.visible = false


func _show_toast(msg: String, col: Color) -> void:
	if not is_instance_valid(_toast_panel) or not is_instance_valid(_toast_label):
		return
	_toast_label.text = msg
	_toast_label.add_theme_color_override("font_color", col)
	_toast_panel.visible = true
	_toast_timer = float(config.get("toast_duration_sec"))


func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.name = "BayRadioHUD"
	_hud.layer = 19
	add_child(_hud)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.06, 0.10, 0.88)
	sb.border_color = Color(0.98, 0.34, 0.78, 0.82)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 14.0
	sb.content_margin_right = 14.0
	sb.content_margin_top = 6.0
	sb.content_margin_bottom = 6.0
	_toast_panel = PanelContainer.new()
	_toast_panel.anchor_left = 0.5
	_toast_panel.anchor_right = 0.5
	_toast_panel.anchor_top = 0.0
	_toast_panel.anchor_bottom = 0.0
	_toast_panel.offset_left = -260.0
	_toast_panel.offset_right = 260.0
	_toast_panel.offset_top = 56.0
	_toast_panel.offset_bottom = 92.0
	_toast_panel.visible = false
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.add_theme_stylebox_override("panel", sb)
	_hud.add_child(_toast_panel)
	_toast_label = Label.new()
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.add_theme_font_size_override("font_size", 14)
	_toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.add_child(_toast_label)


func _reg_key(act: String, key: Key) -> void:
	if InputMap.has_action(act):
		return
	InputMap.add_action(act)
	var ev := InputEventKey.new()
	ev.keycode = key
	InputMap.action_add_event(act, ev)


func _exit_tree() -> void:
	if is_instance_valid(_player_node):
		_player_node.stop()
		_player_node.stream = null
	_stream_cache.clear()
