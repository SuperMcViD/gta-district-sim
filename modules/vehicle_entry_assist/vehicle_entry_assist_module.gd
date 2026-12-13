extends ActivityModule
class_name VehicleEntryAssistModule

## Vehicle exit assist for Iron Bay (rewritten Dec 11 2026).
## The old version keyed off Player.visible, which never changes (player_controller hides the hero
## mesh, not the Player node), so its exit roll never ran and its door "magnet" fired on every F/E
## press, tweening the player 1.35 m from the car centre (half inside the body) right after exiting.
## Now: on the in_vehicle -> on-foot transition, find the first clear spot around the car
## (driver side, passenger side, rear, front, roof), place the player there and give a gentle
## outward step. No upward launch, no clipping into walls, palms or the car.

@export var exit_step_speed: float = 1.4
@export var side_offset_m: float = 2.3
@export var end_offset_m: float = 3.5

var _player: CharacterBody3D = null
var _was_in_vehicle: bool = false
var _last_vehicle: VehicleBody3D = null


func _physics_process(_delta: float) -> void:
	if not is_instance_valid(_player):
		_cache_player()
		return
	var in_veh: bool = bool(_player.get("in_vehicle"))
	if in_veh:
		var v: Variant = _player.get("current_vehicle")
		if is_instance_valid(v) and v is VehicleBody3D:
			_last_vehicle = v as VehicleBody3D
	elif _was_in_vehicle:
		_settle_exit()
	_was_in_vehicle = in_veh


func _cache_player() -> void:
	var root: Node = get_tree().current_scene
	if root == null:
		return
	_player = root.get_node_or_null("Player") as CharacterBody3D
	_was_in_vehicle = false
	_last_vehicle = null


func _settle_exit() -> void:
	if not is_instance_valid(_last_vehicle):
		return
	var veh: VehicleBody3D = _last_vehicle
	var b: Basis = veh.global_transform.basis
	var side: Vector3 = Vector3(b.x.x, 0.0, b.x.z).normalized()
	var fwd: Vector3 = Vector3(b.z.x, 0.0, b.z.z).normalized()
	var base: Vector3 = veh.global_position
	var ground_y: float = maxf(base.y - 0.3, -0.05)
	var candidates: Array[Vector3] = [
		base - side * side_offset_m,
		base + side * side_offset_m,
		base - fwd * end_offset_m,
		base + fwd * end_offset_m,
	]
	var space: PhysicsDirectSpaceState3D = _player.get_world_3d().direct_space_state
	var cap := CapsuleShape3D.new()
	cap.radius = 0.42
	cap.height = 1.78
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = cap
	q.collision_mask = 1
	q.exclude = [_player.get_rid()]
	for c in candidates:
		var spot := Vector3(c.x, ground_y + 0.05, c.z)
		q.transform = Transform3D(Basis.IDENTITY, spot + Vector3(0.0, 0.95, 0.0))
		if space.intersect_shape(q, 1).is_empty():
			_place(spot, (spot - base) * Vector3(1.0, 0.0, 1.0))
			return
	# boxed in on all four sides: stand on the roof
	_place(base + Vector3(0.0, 1.9, 0.0), Vector3.ZERO)


func _place(spot: Vector3, outward: Vector3) -> void:
	_player.global_position = spot
	var step: Vector3 = Vector3.ZERO
	if outward.length_squared() > 0.01:
		step = outward.normalized() * exit_step_speed
	_player.velocity = step
	_player.reset_physics_interpolation()
