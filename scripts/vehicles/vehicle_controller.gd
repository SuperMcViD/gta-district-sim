class_name GameVehicle3D
extends VehicleBody3D

@export var vehicle_id: String = "sedan_sport_01"
@export var data_loader_path: NodePath

@onready var wheel_fl: VehicleWheel3D = get_node_or_null("WheelFL")
@onready var wheel_fr: VehicleWheel3D = get_node_or_null("WheelFR")
@onready var wheel_rl: VehicleWheel3D = get_node_or_null("WheelRL")
@onready var wheel_rr: VehicleWheel3D = get_node_or_null("WheelRR")
@onready var driver_seat: Marker3D = get_node_or_null("DriverSeat")

var max_speed_mps: float = 62.0
var engine_force_n: float = 7800.0
var brake_force_n: float = 9500.0
var max_steer_rad: float = deg_to_rad(34.0)
var grip_lateral: float = 1.85
var camera_distance_m: float = 6.2
var driver_occupied: bool = false
var is_player_controlled: bool = false:
	set(val):
		is_player_controlled = val
		driver_occupied = val

var _throttle: float = 0.0
var _steer: float = 0.0
var _handbrake: bool = false
var _tipped_timer: float = 0.0
var _r_was_down: bool = false

func _ready() -> void:
	var loader := get_node_or_null(data_loader_path) as DataLoader
	if loader != null:
		apply_spec(loader.get_vehicle(vehicle_id))
	_configure_wheels_and_stability()
	if global_position.y > 1.2:
		global_position.y = 0.55
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO

func set_player_controlled(active: bool) -> void:
	driver_occupied = active
	is_player_controlled = active
	if not active:
		apply_parked_state()

func set_active(active: bool) -> void:
	set_player_controlled(active)

func apply_parked_state() -> void:
	_throttle = 0.0
	_steer = 0.0
	_handbrake = false
	engine_force = 0.0
	brake = brake_force_n * 0.4

func apply_spec(spec: Dictionary) -> void:
	if spec.is_empty():
		return
	mass = float(spec.get("mass_kg", mass))
	max_speed_mps = float(spec.get("max_speed_mps", max_speed_mps))
	engine_force_n = float(spec.get("engine_force_n", engine_force_n))
	brake_force_n = float(spec.get("brake_force_n", brake_force_n))
	max_steer_rad = deg_to_rad(float(spec.get("max_steer_deg", rad_to_deg(max_steer_rad))))
	grip_lateral = float(spec.get("grip_lateral", grip_lateral))
	camera_distance_m = float(spec.get("camera_distance_m", camera_distance_m))
	var seats: Variant = spec.get("seat_offsets", {})
	if typeof(seats) == TYPE_DICTIONARY and driver_seat != null:
		driver_seat.position = DataLoader.arr_to_vec3(seats.get("driver"), driver_seat.position)

func _configure_wheels_and_stability() -> void:
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0.0, -0.38, 0.0)
	var min_force_per_wheel := maxf(mass * 1.5, 3600.0)
	for w in [wheel_fl, wheel_fr, wheel_rl, wheel_rr]:
		if w == null:
			continue
		w.suspension_max_force = maxf(w.suspension_max_force, min_force_per_wheel)
		w.suspension_stiffness = 62.0
		w.suspension_travel = 0.22
		w.wheel_friction_slip = grip_lateral

func _physics_process(delta: float) -> void:
	var up_dot := global_transform.basis.y.dot(Vector3.UP)
	# R (or controller X) is edge-triggered (Dec 2026 fix): polling is_key_pressed re-ran the
	# upright every tick while held, adding 0.9 m per tick and launching the car into the air.
	var r_down: bool = driver_occupied and Input.is_key_pressed(KEY_R)
	var r_tap: bool = r_down and not _r_was_down
	_r_was_down = r_down
	if up_dot < 0.45:
		_tipped_timer += delta
		if _tipped_timer > 1.2 or r_tap:
			_upright_vehicle()
	else:
		_tipped_timer = 0.0
		if r_tap and linear_velocity.length() < 2.0:
			_upright_vehicle()

	if driver_occupied:
		var fwd := _read_axis("brake_reverse", "accelerate")
		if is_zero_approx(fwd):
			fwd = _read_axis("move_back", "move_forward")
		var str_val := _read_axis("steer_right", "steer_left")
		if is_zero_approx(str_val):
			str_val = _read_axis("move_right", "move_left")
		_throttle = fwd
		_steer = str_val
		_handbrake = (InputMap.has_action("handbrake") and Input.is_action_pressed("handbrake")) or Input.is_key_pressed(KEY_SPACE)
	else:
		_throttle = 0.0
		_steer = 0.0
		_handbrake = false

	steering = move_toward(steering, _steer * max_steer_rad, delta * 6.5)
	var current_speed := linear_velocity.length()
	var forward_speed := global_transform.basis.z.dot(linear_velocity)

	if _handbrake:
		engine_force = 0.0
		brake = brake_force_n * 0.9
	elif _throttle > 0.0 and current_speed < max_speed_mps:
		if forward_speed < -1.0:
			brake = brake_force_n
			engine_force = 0.0
		else:
			brake = 0.0
			engine_force = _throttle * engine_force_n
	elif _throttle < 0.0 and current_speed < max_speed_mps * 0.45:
		if forward_speed > 1.0:
			brake = brake_force_n
			engine_force = 0.0
		else:
			brake = 0.0
			engine_force = _throttle * engine_force_n * 0.7
	else:
		engine_force = 0.0
		brake = brake_force_n * 0.25 if absf(_throttle) < 0.05 else 0.0

func _upright_vehicle() -> void:
	_tipped_timer = 0.0
	global_rotation = Vector3(0.0, global_rotation.y, 0.0)
	global_position.y += 0.9
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO

func _read_axis(neg_action: String, pos_action: String) -> float:
	var v := 0.0
	if InputMap.has_action(neg_action) and Input.is_action_pressed(neg_action):
		v -= 1.0
	if InputMap.has_action(pos_action) and Input.is_action_pressed(pos_action):
		v += 1.0
	return v
