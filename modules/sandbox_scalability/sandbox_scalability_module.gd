extends "res://scripts/core/activity_module.gd"

const MAX_POOLED_PEDS := 10
const MAX_POOLED_TRAFFIC := 8
const TARGET_PHYSICS_HZ := 30
const TARGET_MAX_FPS := 60
const RECYCLE_RADIUS := 115.0

var _ped_pool: Array[Node3D] = []
var _traffic_pool: Array[Node3D] = []
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	module_id = "sandbox_scalability"
	display_name = "Sandbox Scalability & Pools"
	version = "1.0.0"


func _ready() -> void:
	_rng.seed = 4082026
	Engine.physics_ticks_per_second = TARGET_PHYSICS_HZ
	Engine.max_fps = TARGET_MAX_FPS
	if get_tree() != null and "physics_interpolation" in get_tree():
		get_tree().set("physics_interpolation", true)


func register_world_nodes(root: Node) -> void:
	if root == null or root.get_node_or_null("AmbientPools") != null:
		return
	var holder := Node3D.new()
	holder.name = "AmbientPools"
	root.add_child(holder)

	var ped_mesh := CapsuleMesh.new()
	ped_mesh.radius = 0.34
	ped_mesh.height = 1.68

	var car_mesh := BoxMesh.new()
	car_mesh.size = Vector3(1.9, 1.2, 4.1)

	for i in range(MAX_POOLED_PEDS):
		var ped := MeshInstance3D.new()
		ped.name = "PedPool_%02d" % i
		ped.mesh = ped_mesh
		var angle := (TAU / float(MAX_POOLED_PEDS)) * float(i)
		ped.position = Vector3(cos(angle) * 24.0, 0.9, sin(angle) * 24.0)
		holder.add_child(ped)
		_ped_pool.append(ped)

	for j in range(MAX_POOLED_TRAFFIC):
		var car := MeshInstance3D.new()
		car.name = "TrafficPool_%02d" % j
		car.mesh = car_mesh
		var lane_x := -4.0 if (j % 2 == 0) else 4.0
		car.position = Vector3(lane_x, 0.7, -90.0 + float(j) * 28.0)
		holder.add_child(car)
		_traffic_pool.append(car)


func _physics_process(delta: float) -> void:
	if world_root == null:
		return
	var player := get_tree().get_first_node_in_group("player") as Node3D
	var center := player.global_position if player != null else Vector3.ZERO

	for i in range(_ped_pool.size()):
		var ped := _ped_pool[i]
		if not is_instance_valid(ped):
			continue
		var dir := 1.0 if (i % 2 == 0) else -1.0
		ped.position.z += dir * 1.4 * delta
		if ped.position.distance_to(center) > RECYCLE_RADIUS:
			var a := _rng.randf_range(0.0, TAU)
			ped.position = Vector3(center.x + cos(a) * 42.0, 0.9, center.z + sin(a) * 42.0)

	for j in range(_traffic_pool.size()):
		var car := _traffic_pool[j]
		if not is_instance_valid(car):
			continue
		var speed := 9.5 if (j % 2 == 0) else -9.5
		car.position.z += speed * delta
		if absf(car.position.z - center.z) > RECYCLE_RADIUS:
			car.position.z = center.z - signf(speed) * (RECYCLE_RADIUS - 10.0)
