## Cloud-only perspective shots of the skyline (not part of the game).
extends Node
var _t: float = 0.0
var _i: int = -1
var _svp: SubViewport = null
var _cam: Camera3D = null
var _shots: Array = [
	["from_east_edge_day", Vector3(330.0, 25.0, 30.0), Vector3(800.0, 160.0, 60.0), 0.12],
	["from_downtown_day", Vector3(110.0, 40.0, 140.0), Vector3(800.0, 170.0, 40.0), 0.12],
	["from_east_edge_night", Vector3(330.0, 25.0, 30.0), Vector3(800.0, 160.0, 60.0), 1.0],
	["from_coast_night", Vector3(-40.0, 30.0, -60.0), Vector3(800.0, 150.0, 80.0), 1.0],
]
func _process(delta: float) -> void:
	_t += delta
	if _i == -1 and _t > 12.0:
		_svp = SubViewport.new()
		_svp.size = Vector2i(1600, 900)
		_svp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		add_child(_svp)
		_cam = Camera3D.new()
		_cam.fov = 55.0
		_cam.far = 2500.0
		_svp.add_child(_cam)
		_i = 0
		_setup()
		_t = 0.0
	elif _i >= 0 and _t > 2.0:
		_svp.get_texture().get_image().save_png("/tmp/maps/sky_%s.png" % str(_shots[_i][0]))
		print("SKYSHOT ", _shots[_i][0])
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
	var sky: Node = reg.call("get_module", "skyline")
	sky.set_process(false)
	(sky.get("_tower_mat") as ShaderMaterial).set_shader_parameter("night", float(s[3]))
