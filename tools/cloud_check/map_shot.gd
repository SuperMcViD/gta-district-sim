## Cloud-only top-down map renderer (not part of the game).
extends Node

var _t: float = 0.0
var _phase: int = 0
var _svp: SubViewport = null
var _shots: Array = []
var _idx: int = 0
var _out: String = "/tmp/map"

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--map-out="):
			_out = a.get_slice("=", 1)
	# full map, then close-ups: [centre x, centre z, metres wide, pixels]
	_shots = [
		[147.0, 21.0, 520.0, 4096, "full"],
		[36.0, -98.0, 70.0, 1400, "double_road_west_z-98"],
		[110.0, -98.0, 70.0, 1400, "junction_x110_z-98"],
		[110.0, 140.0, 70.0, 1400, "junction_x110_z140"],
		[110.0, -8.0, 70.0, 1400, "junction_x110_z-8"],
		[36.0, 58.0, 50.0, 1400, "intersection_x36_z58"],
		[184.0, -200.0, 80.0, 1400, "stub_x184_south"],
		[-38.0, 92.0, 50.0, 1400, "coast_z92"],
	]

func _process(delta: float) -> void:
	_t += delta
	if _phase == 0 and _t > 10.0:
		_phase = 1
		_svp = SubViewport.new()
		_svp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		add_child(_svp)
		var cam := Camera3D.new()
		cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		cam.far = 1000.0
		_svp.add_child(cam)
		_setup(0)
		_t = 0.0
	elif _phase == 1 and _t > 1.5:
		var img: Image = _svp.get_texture().get_image()
		img.save_png("%s_%s.png" % [_out, str(_shots[_idx][4])])
		print("MAPSHOT %s" % _shots[_idx][4])
		_idx += 1
		if _idx >= _shots.size():
			get_tree().quit(0)
			return
		_setup(_idx)
		_t = 0.0

func _setup(i: int) -> void:
	var s: Array = _shots[i]
	_svp.size = Vector2i(int(s[3]), int(s[3]))
	var cam: Camera3D = _svp.get_child(0) as Camera3D
	cam.size = float(s[2])
	cam.global_transform = Transform3D(Basis.from_euler(Vector3(-PI / 2.0, 0.0, 0.0)), Vector3(float(s[0]), 300.0, float(s[1])))
	cam.current = true
