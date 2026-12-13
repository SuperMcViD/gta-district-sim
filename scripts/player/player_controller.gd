extends CharacterBody3D

@export var walk_speed: float = 5.5
@export var sprint_speed: float = 9.5
@export var jump_velocity: float = 5.4
@export var rotation_speed: float = 10.0
@export var mouse_sensitivity: float = 0.0028
@export var interact_distance: float = 5.0
@export var max_exit_speed_mps: float = 4.5

var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)
var in_vehicle: bool = false
var current_vehicle: Node3D = null
var _nearby_vehicle: Node3D = null
var _last_prompt_visible: bool = false
var _last_prompt_text: String = ""
var _yaw: float = 0.0
var _pitch: float = -0.22
var _walk_cycle: float = 0.0

@onready var camera_pivot: Node3D = get_node_or_null("CameraPivot") as Node3D
@onready var player_camera: Camera3D = get_node_or_null("CameraPivot/SpringArm3D/Camera3D") as Camera3D
@onready var visual_mesh: Node3D = get_node_or_null("Visual") as Node3D
@onready var body_collider: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D


func _ready() -> void:
	add_to_group(&"player_on_foot")
	add_to_group("player")
	collision_layer = 2
	collision_mask = 3
	if visual_mesh != null:
		visual_mesh.visible = false
	if player_camera != null:
		player_camera.current = true
	var registry := get_node_or_null("/root/ModuleRegistry")
	if registry != null and registry.has_method("bind_world"):
		var world_root := get_parent()
		if world_root != null:
			registry.call_deferred("bind_world", world_root)


func _get_active_visual() -> Node3D:
	var hero := get_node_or_null("IronBayHeroVisual") as Node3D
	if hero != null:
		return hero
	return visual_mesh


func _unhandled_input(event: InputEvent) -> void:
	if get_tree().paused:
		return

	if event is InputEventMouseMotion and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		var mm := event as InputEventMouseMotion
		_yaw -= mm.relative.x * mouse_sensitivity
		_pitch = clampf(_pitch - mm.relative.y * mouse_sensitivity, -1.05, 0.45)
		if camera_pivot != null:
			camera_pivot.rotation = Vector3(_pitch, _yaw, 0.0)

	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		if (event as InputEventMouseButton).button_index == MOUSE_BUTTON_RIGHT:
			if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
				Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
			else:
				Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

	# Event-based only (Dec 2026 fix): polling Input.is_action_just_pressed() inside _unhandled_input
	# stayed true for every other event in the same frame (e.g. mouse motion), so one F/E press
	# entered the car and instantly exited it again.
	var interact_pressed := false
	if InputMap.has_action("interact_vehicle"):
		interact_pressed = event.is_action_pressed("interact_vehicle", false)
	if not interact_pressed and event is InputEventKey:
		var ke := event as InputEventKey
		interact_pressed = ke.pressed and not ke.echo and (ke.keycode == KEY_F or ke.keycode == KEY_E)
	if interact_pressed:
		if in_vehicle:
			_try_exit_vehicle()
		elif _nearby_vehicle != null:
			_enter_vehicle(_nearby_vehicle)


func _physics_process(delta: float) -> void:
	if in_vehicle:
		if is_instance_valid(current_vehicle):
			global_position = current_vehicle.global_position + Vector3(0.0, 0.5, 0.0)
			_update_prompt(true, "Press F / E to exit %s" % current_vehicle.name)
		else:
			_force_exit_cleanup()
		return

	_scan_nearby_vehicle()

	if not is_on_floor():
		velocity.y -= gravity * delta
	elif _action_just_pressed("jump"):
		velocity.y = jump_velocity

	var input_vec := Vector2(
		_axis("move_left", "move_right"),
		_axis("move_forward", "move_back")
	)
	var move_dir := Vector3.ZERO
	if input_vec.length_squared() > 0.001:
		var cam_basis := Basis(Vector3.UP, _yaw)
		move_dir = (cam_basis * Vector3(input_vec.x, 0.0, input_vec.y)).normalized()

	var target_speed := sprint_speed if _action_pressed("sprint") else walk_speed
	var hero := _get_active_visual()
	if move_dir != Vector3.ZERO:
		velocity.x = move_dir.x * target_speed
		velocity.z = move_dir.z * target_speed
		if hero != null:
			var target_angle := atan2(move_dir.x, move_dir.z)
			hero.rotation.y = lerp_angle(hero.rotation.y, target_angle, rotation_speed * delta)
			_animate_hero(hero, delta, target_speed)
	else:
		velocity.x = move_toward(velocity.x, 0.0, target_speed * 8.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, target_speed * 8.0 * delta)
		if hero != null:
			_reset_hero(hero, delta)

	move_and_slide()


func _animate_hero(hero: Node3D, delta: float, speed: float) -> void:
	_walk_cycle += delta * speed * 2.2
	var swing := sin(_walk_cycle) * 0.52
	var leg_l := hero.get_node_or_null("LegL") as Node3D
	var leg_r := hero.get_node_or_null("LegR") as Node3D
	var arm_l := hero.get_node_or_null("ArmL") as Node3D
	var arm_r := hero.get_node_or_null("ArmR") as Node3D
	if leg_l:
		leg_l.rotation.x = swing
	if leg_r:
		leg_r.rotation.x = -swing
	if arm_l:
		arm_l.rotation.x = -swing * 0.75
	if arm_r:
		arm_r.rotation.x = swing * 0.75


func _reset_hero(hero: Node3D, delta: float) -> void:
	for part_name in ["LegL", "LegR", "ArmL", "ArmR"]:
		var part := hero.get_node_or_null(part_name) as Node3D
		if part:
			part.rotation.x = move_toward(part.rotation.x, 0.0, delta * 8.0)


func _scan_nearby_vehicle() -> void:
	var best: Node3D = null
	var best_dist := interact_distance
	for node in get_tree().get_nodes_in_group("vehicles"):
		if not (node is Node3D):
			continue
		var v := node as Node3D
		var d := global_position.distance_to(v.global_position)
		if d <= best_dist:
			best_dist = d
			best = v
	_nearby_vehicle = best
	if _nearby_vehicle != null:
		_update_prompt(true, "Press F / E to enter %s" % _nearby_vehicle.name)
	else:
		_update_prompt(false, "")


func _enter_vehicle(vehicle: Node3D) -> void:
	in_vehicle = true
	current_vehicle = vehicle
	velocity = Vector3.ZERO
	var hero := _get_active_visual()
	if hero != null:
		hero.visible = false
	if body_collider != null:
		body_collider.disabled = true

	vehicle.add_to_group("player_vehicle")
	if vehicle.has_method("set_player_controlled"):
		vehicle.call("set_player_controlled", true)
	elif vehicle.has_method("set_active"):
		vehicle.call("set_active", true)
	elif "is_player_controlled" in vehicle:
		vehicle.set("is_player_controlled", true)

	var veh_cam := vehicle.get_node_or_null("VehicleCamera") as Camera3D
	if veh_cam != null:
		veh_cam.current = true
	elif player_camera != null:
		player_camera.current = true

	var eb := get_node_or_null("/root/EventBus")
	if eb != null:
		eb.player_entered_vehicle.emit(vehicle)


func _try_exit_vehicle() -> void:
	if not is_instance_valid(current_vehicle):
		_force_exit_cleanup()
		return

	var speed := 0.0
	if current_vehicle is RigidBody3D:
		speed = (current_vehicle as RigidBody3D).linear_velocity.length()
	if speed > max_exit_speed_mps:
		var eb := get_node_or_null("/root/EventBus")
		if eb != null:
			eb.notify("Slow down below 4.5 m/s to exit vehicle.", 2.0)
		return

	var exited := current_vehicle
	var exit_pos := exited.global_position + (-exited.global_transform.basis.x * 2.3) + Vector3(0.0, 0.7, 0.0)
	_release_vehicle(exited)
	global_position = exit_pos
	_force_exit_cleanup()

	var eb2 := get_node_or_null("/root/EventBus")
	if eb2 != null:
		eb2.player_exited_vehicle.emit(exited)


func _release_vehicle(vehicle: Node3D) -> void:
	if not is_instance_valid(vehicle):
		return
	if vehicle.is_in_group("player_vehicle"):
		vehicle.remove_from_group("player_vehicle")
	if vehicle.has_method("set_player_controlled"):
		vehicle.call("set_player_controlled", false)
	elif vehicle.has_method("set_active"):
		vehicle.call("set_active", false)
	elif "is_player_controlled" in vehicle:
		vehicle.set("is_player_controlled", false)
	if vehicle.has_method("apply_parked_state"):
		vehicle.call("apply_parked_state")


func _force_exit_cleanup() -> void:
	in_vehicle = false
	current_vehicle = null
	var hero := _get_active_visual()
	if hero != null:
		hero.visible = true
	if body_collider != null:
		body_collider.disabled = false
	if player_camera != null:
		player_camera.current = true
	_update_prompt(false, "")


func _update_prompt(is_visible: bool, text: String) -> void:
	if is_visible == _last_prompt_visible and text == _last_prompt_text:
		return
	_last_prompt_visible = is_visible
	_last_prompt_text = text
	var eb := get_node_or_null("/root/EventBus")
	if eb != null:
		eb.vehicle_prompt_changed.emit(is_visible, text)


func _action_pressed(action_name: String) -> bool:
	return InputMap.has_action(action_name) and Input.is_action_pressed(action_name)


func _action_just_pressed(action_name: String) -> bool:
	return InputMap.has_action(action_name) and Input.is_action_just_pressed(action_name)


func _axis(neg_action: String, pos_action: String) -> float:
	var val := 0.0
	if _action_pressed(neg_action):
		val -= 1.0
	if _action_pressed(pos_action):
		val += 1.0
	return val

var _knockback_stun: float = 0.0

func apply_knockback(v: Vector3) -> void:
	velocity += v
	_knockback_stun = 0.6
