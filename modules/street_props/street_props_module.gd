extends ActivityModule
class_name StreetPropsModule

## Zero-churn 24-prop pool for Iron Bay (optimized for 8GB RAM / GTX 1660 Ti Max-Q).
## Spawns coastal hydrants/crates along road shoulders; launches on vehicle impact
## and resets cleanly after 12 seconds without runtime allocation.

const POOL_SIZE: int = 24
const RESET_DELAY_SEC: float = 12.0

const SPAWN_POINTS: Array[Vector3] = [
	Vector3(6.0, 0.6, 12.0), Vector3(-6.0, 0.6, 28.0), Vector3(12.0, 0.6, 45.0),
	Vector3(-18.0, 0.6, 65.0), Vector3(-35.0, 0.6, 95.0), Vector3(-55.0, 0.6, 130.0),
	Vector3(-72.0, 0.6, 165.0), Vector3(-80.0, 0.6, 185.0), Vector3(14.0, 0.6, -20.0),
	Vector3(24.0, 0.6, -48.0), Vector3(34.0, 0.6, -80.0), Vector3(40.0, 0.6, -108.0),
	Vector3(18.0, 0.6, 8.0), Vector3(-12.0, 0.6, -14.0), Vector3(28.0, 0.6, 22.0),
	Vector3(-28.0, 0.6, 40.0), Vector3(48.0, 0.6, -60.0), Vector3(-48.0, 0.6, 75.0),
	Vector3(60.0, 0.6, -90.0), Vector3(-64.0, 0.6, 110.0), Vector3(10.0, 0.6, 85.0),
	Vector3(-15.0, 0.6, 120.0), Vector3(30.0, 0.6, -30.0), Vector3(-40.0, 0.6, -50.0)
]

var _pool: Array[RigidBody3D] = []
var _home_transforms: Array[Transform3D] = []
var _smashed_flags: Array[bool] = []
var _reset_timers: Array[float] = []

func _ready() -> void:
	_build_pool()

func _physics_process(delta: float) -> void:
	for i in range(_pool.size()):
		if _smashed_flags[i]:
			_reset_timers[i] -= delta
			if _reset_timers[i] <= 0.0:
				_restore_prop(i)

func _build_pool() -> void:
	var shared_mesh := CylinderMesh.new()
	shared_mesh.top_radius = 0.28
	shared_mesh.bottom_radius = 0.34
	shared_mesh.height = 1.1

	var hydrant_mat := StandardMaterial3D.new()
	hydrant_mat.albedo_color = Color(0.95, 0.22, 0.28)
	hydrant_mat.roughness = 0.35

	var shared_shape := CylinderShape3D.new()
	shared_shape.radius = 0.34
	shared_shape.height = 1.1

	for i in range(POOL_SIZE):
		var rb := RigidBody3D.new()
		rb.name = "StreetProp_%02d" % i
		rb.mass = 18.0
		rb.freeze = true
		rb.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		rb.contact_monitor = true
		rb.max_contacts_reported = 2

		var col := CollisionShape3D.new()
		col.shape = shared_shape
		rb.add_child(col)

		var mesh_inst := MeshInstance3D.new()
		mesh_inst.mesh = shared_mesh
		mesh_inst.material_override = hydrant_mat
		rb.add_child(mesh_inst)

		var pos: Vector3 = SPAWN_POINTS[i % SPAWN_POINTS.size()]
		var xform := Transform3D(Basis.IDENTITY, pos)
		rb.transform = xform

		add_child(rb)
		_pool.append(rb)
		_home_transforms.append(xform)
		_smashed_flags.append(false)
		_reset_timers.append(0.0)

		rb.body_entered.connect(_on_prop_hit.bind(i))

func _on_prop_hit(body: Node, index: int) -> void:
	if _smashed_flags[index]:
		return
	if not (body is VehicleBody3D or body is RigidBody3D):
		return

	var rb: RigidBody3D = _pool[index]
	_smashed_flags[index] = true
	_reset_timers[index] = RESET_DELAY_SEC

	rb.set_deferred("freeze", false)
	var impact_vel: Vector3 = Vector3.UP * 8.0
	if body is RigidBody3D:
		impact_vel = body.linear_velocity * 1.15 + Vector3.UP * 6.5

	rb.call_deferred("apply_central_impulse", impact_vel * rb.mass)
	rb.call_deferred("apply_torque_impulse", Vector3(12.0, 8.0, -10.0))

	_trigger_camera_impact_kick()

func _restore_prop(index: int) -> void:
	var rb: RigidBody3D = _pool[index]
	rb.freeze = true
	rb.linear_velocity = Vector3.ZERO
	rb.angular_velocity = Vector3.ZERO
	rb.transform = _home_transforms[index]
	_smashed_flags[index] = false

func _trigger_camera_impact_kick() -> void:
	var root: Node = get_tree().current_scene
	if root == null:
		return
	var cam_rig: Node = root.find_child("IronBayCameraRig", true, false)
	if cam_rig == null:
		return
	if cam_rig.has_method("add_trauma"):
		cam_rig.call("add_trauma", 0.35)
	elif cam_rig.has_method("shake"):
		cam_rig.call("shake", 0.25)
