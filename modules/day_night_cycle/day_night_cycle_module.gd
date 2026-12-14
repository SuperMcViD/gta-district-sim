## Iron Bay Dynamic 24-Hour Day/Night Cycle v1.0.0 (ported from OpenCity time-of-day curves).
## Integrates cleanly with Iron Bay's Photoreal & ModernCity without duplicating lighting managers.
## Press F12 to toggle live 24-hour time-of-day progression ON/OFF (starts OFF by default so
## manual Shift+F10 looks & deterministic benchmarks remain 100% untouched).
extends "res://scripts/core/activity_module.gd"

const ConfigScript = preload("res://modules/day_night_cycle/day_night_config.gd")
const VERSION: String = "1.0.0"
const TOGGLE_ACTION: String = "day_night_toggle"

signal time_of_day_changed(hour: float, phase: String)

@export var config: Resource = null

var _active: bool = false
var _hour: float = 10.5
var _last_phase: String = ""
var _paused: bool = false
var _root: Node = null
var _photoreal: Node = null
var _sun: DirectionalLight3D = null
var _hud: CanvasLayer = null
var _clock_lbl: Label = null


func _init() -> void:
	module_id = "day_night_cycle"
	display_name = "Dynamic Day/Night Cycle"
	version = VERSION


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	if config == null:
		config = ConfigScript.new()
	_hour = float(config.get("start_hour"))
	if not InputMap.has_action(TOGGLE_ACTION):
		InputMap.add_action(TOGGLE_ACTION)
		var ev := InputEventKey.new()
		ev.keycode = KEY_F12
		InputMap.action_add_event(TOGGLE_ACTION, ev)
	_build_hud()
	print("DayNightCycle v%s: module loaded (F12 toggles live 24h cycle)" % VERSION)


func register_world_nodes(root: Node) -> void:
	_root = root
	call_deferred("_bind")


func _bind() -> void:
	if not is_inside_tree():
		return
	var reg: Node = get_node_or_null("/root/ModuleRegistry")
	if reg != null and reg.has_method("get_module"):
		_photoreal = reg.call("get_module", "photoreal") as Node
	if is_instance_valid(_root):
		_sun = _root.find_child("Sun*", true, false) as DirectionalLight3D
		if _sun == null:
			_sun = _root.find_child("DirectionalLight3D", true, false) as DirectionalLight3D
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null and bus.has_signal("pause_toggled") and not bus.is_connected("pause_toggled", _on_pause):
		bus.connect("pause_toggled", _on_pause)


func _on_pause(p: bool) -> void:
	_paused = p


func set_cycle_active(on: bool) -> void:
	_active = on
	if is_instance_valid(_clock_lbl):
		_clock_lbl.visible = on
	var eb: Node = get_node_or_null("/root/EventBus")
	if eb != null and eb.has_method("notify"):
		eb.call("notify", "Dynamic 24h Day/Night Cycle: %s [F12]" % ("ON" if on else "OFF (manual Shift+F10)"), 2.8)


func _unhandled_input(event: InputEvent) -> void:
	if _paused:
		return
	if event.is_action_pressed(TOGGLE_ACTION):
		set_cycle_active(not _active)
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not _active or _paused:
		return
	var day_secs: float = maxf(30.0, float(config.get("day_length_minutes")) * 60.0)
	_hour = fmod(_hour + (delta / day_secs) * 24.0, 24.0)
	var phase: String = _phase_for_hour(_hour)
	if phase != _last_phase:
		_last_phase = phase
		time_of_day_changed.emit(_hour, phase)
		_sync_photoreal_look(phase)
	_animate_sun()
	if is_instance_valid(_clock_lbl):
		var hh: int = int(floor(_hour))
		var mm: int = int(floor((_hour - float(hh)) * 60.0))
		_clock_lbl.text = "TIME %02d:%02d  (%s)  [F12]" % [hh, mm, phase.to_upper()]


func _phase_for_hour(h: float) -> String:
	var dawn: float = float(config.get("dawn_hour"))
	var sunset: float = float(config.get("sunset_hour"))
	var night: float = float(config.get("night_hour"))
	if h >= dawn and h < dawn + 1.5:
		return "sunset"
	if h >= dawn + 1.5 and h < sunset:
		return "day"
	if h >= sunset and h < night:
		return "sunset"
	return "night"


func _sync_photoreal_look(phase: String) -> void:
	if not is_instance_valid(_photoreal):
		return
	if "_look_id" in _photoreal and str(_photoreal.get("_look_id")) != phase:
		_photoreal.set("_look_id", phase)
		if _photoreal.has_method("_apply_look"):
			_photoreal.call("_apply_look", false)


func _animate_sun() -> void:
	if not is_instance_valid(_sun):
		return
	var dawn: float = float(config.get("dawn_hour"))
	var night: float = float(config.get("night_hour"))
	if _hour >= dawn and _hour <= night:
		var u: float = clampf((_hour - dawn) / maxf(1.0, night - dawn), 0.0, 1.0)
		var elev: float = sin(u * PI) * float(config.get("max_sun_elev_deg"))
		var yaw: float = lerpf(-155.0, -35.0, u)
		_sun.rotation_degrees = Vector3(-maxf(10.0, elev), yaw, 0.0)
		var noon_c: Color = config.get("noon_sun_color") as Color
		var set_c: Color = config.get("sunset_sun_color") as Color
		_sun.light_color = set_c.lerp(noon_c, clampf(sin(u * PI) * 1.4, 0.0, 1.0))


func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.name = "DayNightCycleHUD"
	_hud.layer = 8
	add_child(_hud)
	_clock_lbl = Label.new()
	_clock_lbl.anchor_left = 0.5
	_clock_lbl.anchor_right = 0.5
	_clock_lbl.offset_left = -150.0
	_clock_lbl.offset_right = 150.0
	_clock_lbl.offset_top = 12.0
	_clock_lbl.offset_bottom = 36.0
	_clock_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_clock_lbl.add_theme_font_size_override("font_size", 14)
	_clock_lbl.add_theme_color_override("font_color", Color(1.0, 0.92, 0.65))
	_clock_lbl.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	_clock_lbl.add_theme_constant_override("outline_size", 4)
	_clock_lbl.visible = false
	_clock_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_clock_lbl)
