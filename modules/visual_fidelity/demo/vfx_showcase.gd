## Visual Fidelity showcase (Claude, 2026-12-11). Open demo/vfx_showcase.tscn and press F6.
## Builds a small wet harbour street from primitives so the look can be judged without the full world.
## Keys: 1/2/3 Low/Medium/High, F11 before/after, H headlights, [ ] render scale,
## R cycles weather, mouse drag orbits, wheel zooms.
extends Node3D

const ModuleScript = preload("res://modules/visual_fidelity/visual_fidelity_module.gd")
const WEATHERS: PackedStringArray = ["after_rain", "drizzle", "rain", "storm", "dry"]

var _vfx: Node = null
var _cam: Camera3D = null
var _yaw: float = 0.6
var _pitch: float = -0.22
var _dist: float = 26.0
var _dragging: bool = false
var _cars: Array[Node3D] = []
var _weather_i: int = 0
var _hud: Label = null


func _ready() -> void:
	_build_world()
	_build_cars()
	_build_camera()
	_build_hud()
	var registry: Node = get_tree().root.find_child("ModuleRegistry", true, false)
	if registry != null:
		_vfx = registry.get_node_or_null("visual_fidelity")
	if _vfx == null:
		_vfx = ModuleScript.new()
		_vfx.name = "visual_fidelity"
		add_child(_vfx)
		_vfx.call("register_world_nodes", self)


func _process(delta: float) -> void:
	for i in range(_cars.size()):
		var car: Node3D = _cars[i]
		var lane_dir: float = 1.0 if i % 2 == 0 else -1.0
		car.position.z -= lane_dir * 9.0 * delta
		if car.position.z < -70.0:
			car.position.z = 70.0
		elif car.position.z > 70.0:
			car.position.z = -70.0
	_cam.position = Vector3(cos(_pitch) * sin(_yaw), -sin(_pitch), cos(_pitch) * cos(_yaw)) * _dist + Vector3(0, 2, 0)
	_cam.look_at(Vector3(0, 1.5, 0), Vector3.UP)
	if _vfx != null and _vfx.has_method("get_status"):
		var s: Dictionary = _vfx.call("get_status")
		_hud.text = "Preset %s | FX %s | scale %d%% | %d FPS | weather %s\n1/2/3 preset  F11 compare  H lights  [ ] scale  R weather" % [
			str(s.get("preset", "")).to_upper(), "ON" if bool(s.get("enabled", true)) else "OFF",
			int(round(float(s.get("render_scale", 1.0)) * 100.0)), Engine.get_frames_per_second(), WEATHERS[_weather_i]]


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and _vfx != null:
		match event.keycode:
			KEY_1: _vfx.call("apply_preset", "low")
			KEY_2: _vfx.call("apply_preset", "medium")
			KEY_3: _vfx.call("apply_preset", "high")
			KEY_R:
				_weather_i = (_weather_i + 1) % WEATHERS.size()
				_vfx.call("set_weather_id", WEATHERS[_weather_i])
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT or event.button_index == MOUSE_BUTTON_LEFT:
			_dragging = event.pressed
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_dist = maxf(6.0, _dist - 1.5)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_dist = minf(80.0, _dist + 1.5)
	elif event is InputEventMouseMotion and _dragging:
		_yaw -= event.relative.x * 0.006
		_pitch = clampf(_pitch - event.relative.y * 0.004, -1.2, -0.03)


func _build_world() -> void:
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.shadow_enabled = true
	sun.rotation_degrees = Vector3(-40, 30, 0)
	add_child(sun)
	_box("Road_Main", Vector3(0, -0.05, 0), Vector3(12, 0.1, 160), Color(0.5, 0.5, 0.5), "Asphalt")
	_box("Sidewalk_L", Vector3(-8, 0.08, 0), Vector3(4, 0.26, 160), Color(0.62, 0.6, 0.58), "Concrete")
	_box("Sidewalk_R", Vector3(8, 0.08, 0), Vector3(4, 0.26, 160), Color(0.62, 0.6, 0.58), "Concrete")
	var water := _box("Ocean", Vector3(40, -1.0, 0), Vector3(50, 0.1, 200), Color(0.1, 0.2, 0.25), "Water")
	water.name = "Ocean"
	var heights: Array[float] = [14.0, 22.0, 9.0, 30.0, 12.0, 18.0, 26.0, 11.0]
	for i in range(8):
		var z: float = -60.0 + float(i) * 17.0
		var h: float = heights[i]
		_box("Building_%d" % i, Vector3(-17, h * 0.5, z), Vector3(12, h, 14), Color(0.32, 0.3, 0.33), "Brick")
		for row in range(int(h / 4.0)):
			_box("Window_Glass_%d_%d" % [i, row], Vector3(-10.95, 2.5 + row * 4.0, z), Vector3(0.1, 1.6, 10), Color(0.2, 0.25, 0.3), "Glass")
		var anchor := Marker3D.new()
		anchor.name = "vfx_neon_%d" % i
		anchor.position = Vector3(-10.7, 4.2 + float(i % 3), z + 3.0)
		anchor.rotation_degrees = Vector3(0, 90, 0)
		add_child(anchor)
	for i in range(6):
		_box("StreetLamp_Metal_%d" % i, Vector3(5.8, 3.0, -50.0 + i * 20.0), Vector3(0.18, 6.0, 0.18), Color(0.2, 0.2, 0.22), "Metal")


func _build_cars() -> void:
	var paints: Array[Color] = [Color(0.6, 0.05, 0.08), Color(0.05, 0.12, 0.4), Color(0.85, 0.85, 0.8), Color(0.1, 0.1, 0.1), Color(0.9, 0.55, 0.1)]
	for i in range(5):
		var car := Node3D.new()
		car.name = "Car_%d" % i
		car.add_to_group("drivable_vehicle")
		car.position = Vector3(-2.8 if i % 2 == 0 else 2.8, 0.0, -60.0 + i * 28.0)
		if i % 2 == 1:
			car.rotation_degrees = Vector3(0, 180, 0)
		add_child(car)
		var body := _box("CarBody_Paint", Vector3(0, 0.7, 0), Vector3(1.9, 0.8, 4.4), paints[i], "Paint", car)
		body.name = "CarBody_Paint"
		_box("Cabin_Glass", Vector3(0, 1.35, 0.2), Vector3(1.7, 0.55, 2.2), Color(0.08, 0.1, 0.12), "Glass", car)
		_cars.append(car)


func _box(node_name: String, pos: Vector3, size: Vector3, col: Color, mat_name: String, parent: Node = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var bm := BoxMesh.new()
	bm.size = size
	var m := StandardMaterial3D.new()
	m.resource_name = mat_name
	m.albedo_color = col
	m.roughness = 0.85
	bm.material = m
	mi.mesh = bm
	mi.position = pos
	(parent if parent != null else self).add_child(mi)
	return mi


func _build_camera() -> void:
	_cam = Camera3D.new()
	_cam.name = "OrbitCamera"
	_cam.far = 600.0
	_cam.fov = 62.0
	add_child(_cam)
	_cam.make_current()


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_hud = Label.new()
	_hud.position = Vector2(16, 12)
	_hud.add_theme_font_size_override("font_size", 16)
	_hud.add_theme_color_override("font_outline_color", Color.BLACK)
	_hud.add_theme_constant_override("outline_size", 5)
	layer.add_child(_hud)
