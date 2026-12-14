## Cloud-only perspective shots of the city_blocks buildings (not part of the game).
## Needs a renderer: xvfb-run ... godot --rendering-driver opengl3 --rendering-method gl_compatibility
extends Node
var _t: float = 0.0
var _i: int = -1
var _svp: SubViewport = null
var _cam: Camera3D = null
var _shots: Array = [
	["aerial_sw_day", Vector3(60.0, 170.0, -300.0), Vector3(240.0, 0.0, 10.0), false],
	["aerial_ne_day", Vector3(420.0, 150.0, 330.0), Vector3(200.0, 0.0, 0.0), false],
	["street_x184_day", Vector3(184.0, 7.0, -150.0), Vector3(184.0, 25.0, 120.0), false],
	["street_z58_day", Vector3(120.0, 6.0, 58.0), Vector3(330.0, 30.0, 58.0), false],
	["west_rows_day", Vector3(-20.0, 40.0, -230.0), Vector3(40.0, 0.0, -130.0), false],
	["aerial_sw_dusk", Vector3(60.0, 170.0, -300.0), Vector3(240.0, 0.0, 10.0), true],
	["street_x258_dusk", Vector3(258.0, 7.0, -150.0), Vector3(258.0, 30.0, 120.0), true],
]
func _process(delta: float) -> void:
	_t += delta
	if _i == -1 and _t > 12.0:
		_svp = SubViewport.new()
		_svp.size = Vector2i(1280, 720)
		_svp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		add_child(_svp)
		_cam = Camera3D.new()
		_cam.fov = 60.0
		_cam.far = 2500.0
		_svp.add_child(_cam)
		_i = 0
		_setup()
		_t = 0.0
	elif _i >= 0 and _t > 3.0:
		_svp.get_texture().get_image().save_png("/tmp/maps/cb_%s.png" % str(_shots[_i][0]))
		print("CBSHOT ", _shots[_i][0])
		_i += 1
		if _i >= _shots.size():
			get_tree().quit(0)
			return
		_setup()
		_t = 0.0
func _setup() -> void:
	var s: Array = _shots[_i]
	_cam.look_at_from_position(s[1], s[2], Vector3.UP)
	_cam.current = true
	var reg: Node = get_node("/root/ModuleRegistry")
	var mc: Node = reg.call("get_module", "modern_city")
	var b: Node = mc.get("_beautifier")
	var dusk: bool = bool(s[3])
	if b != null and b.has_method("_apply_lighting_preset"):
		b.set("_is_dusk", dusk)
		b.call("_apply_lighting_preset", dusk)
	mc.set("_night", 1.0 if dusk else 0.12)
	mc.call("_update_glow", true)
