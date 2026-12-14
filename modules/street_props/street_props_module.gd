extends ActivityModule
class_name StreetPropsModule

## Zero-churn 24-prop pool for Iron Bay (optimized for 8GB RAM / GTX 1660 Ti Max-Q & Apple M4).
## Spawns modern sidewalk trash cans and brushed-steel urban bollards along real sidewalk edges;
## launches cleanly on vehicle impact and resets after 12 seconds with physics interpolation reset.

const POOL_SIZE: int = 24
const RESET_DELAY_SEC: float = 12.0

# Placed cleanly along actual sidewalk curbs (road centers at x=-38,36,110 and z=-90,-16,58,132; curb at ±7.8 m).
const SPAWN_POINTS: Array[Vector3] = [
	# Coast Boulevard east sidewalk (x = -30.0)
	Vector3(-30.0, 0.0, -68.0), Vector3(-30.0, 0.0, -38.0), Vector3(-30.0, 0.0, 14.0),
	Vector3(-30.0, 0.0, 38.0), Vector3(-30.0, 0.0, 82.0), Vector3(-30.0, 0.0, 112.0),
	# Downtown Main Avenue sidewalks (x = 28.0 / 44.0)
	Vector3(28.0, 0.0, -66.0), Vector3(44.0, 0.0, -40.0), Vector3(28.0, 0.0, 16.0),
	Vector3(44.0, 0.0, 36.0), Vector3(28.0, 0.0, 84.0), Vector3(44.0, 0.0, 108.0),
	# Midtown Avenue sidewalks (x = 102.0 / 118.0)
	Vector3(102.0, 0.0, -62.0), Vector3(118.0, 0.0, -34.0), Vector3(102.0, 0.0, 18.0),
	Vector3(118.0, 0.0, 40.0), Vector3(102.0, 0.0, 86.0), Vector3(118.0, 0.0, 110.0),
	# Cross-street curbs (Central St z=-24/-8, Midtown Cross z=50/66, South Waterfront z=124/140)
	Vector3(-12.0, 0.0, -24.0), Vector3(12.0, 0.0, -8.0), Vector3(62.0, 0.0, 50.0),
	Vector3(84.0, 0.0, 66.0), Vector3(-12.0, 0.0, 124.0), Vector3(64.0, 0.0, 136.4),  # Dec 13 (Claude): was z=140, inside the z=145 loop road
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
	var trash_mesh: ArrayMesh = _build_trash_can_mesh()
	var bollard_mesh: ArrayMesh = _build_bollard_mesh()

	var trash_shape := CylinderShape3D.new()
	trash_shape.radius = 0.28
	trash_shape.height = 1.05

	var bollard_shape := CylinderShape3D.new()
	bollard_shape.radius = 0.13
	bollard_shape.height = 0.92

	for i in range(POOL_SIZE):
		var is_trash: bool = (i % 2 == 0)
		var rb := RigidBody3D.new()
		rb.name = ("StreetTrashBin_%02d" if is_trash else "StreetBollard_%02d") % i
		rb.mass = 22.0 if is_trash else 28.0
		rb.freeze = true
		rb.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		rb.contact_monitor = true
		rb.max_contacts_reported = 2

		var col := CollisionShape3D.new()
		col.shape = trash_shape if is_trash else bollard_shape
		col.position = Vector3(0.0, 0.525 if is_trash else 0.46, 0.0)
		rb.add_child(col)

		var mesh_inst := MeshInstance3D.new()
		mesh_inst.mesh = trash_mesh if is_trash else bollard_mesh
		mesh_inst.visibility_range_end = 130.0
		mesh_inst.visibility_range_end_margin = 15.0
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


func _add_cyl(st: SurfaceTool, y0: float, y1: float, r0: float, r1: float, seg: int = 12, cap_top: bool = true) -> void:
	for i in range(seg):
		var a0: float = TAU * float(i) / float(seg)
		var a1: float = TAU * float(i + 1) / float(seg)
		var n0 := Vector3(cos(a0), 0.0, sin(a0))
		var n1 := Vector3(cos(a1), 0.0, sin(a1))
		var p00 := Vector3(n0.x * r0, y0, n0.z * r0)
		var p01 := Vector3(n0.x * r1, y1, n0.z * r1)
		var p11 := Vector3(n1.x * r1, y1, n1.z * r1)
		var p10 := Vector3(n1.x * r0, y0, n1.z * r0)
		st.set_normal(n0); st.add_vertex(p00)
		st.set_normal(n1); st.add_vertex(p10)
		st.set_normal(n1); st.add_vertex(p11)
		st.set_normal(n0); st.add_vertex(p00)
		st.set_normal(n1); st.add_vertex(p11)
		st.set_normal(n0); st.add_vertex(p01)
		if cap_top:
			st.set_normal(Vector3.UP); st.add_vertex(Vector3(0.0, y1, 0.0))
			st.set_normal(Vector3.UP); st.add_vertex(p11)
			st.set_normal(Vector3.UP); st.add_vertex(p01)


func _build_trash_can_mesh() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	# Surface 0: Dark brushed charcoal steel body + plinth + hooded dome
	var body := SurfaceTool.new()
	body.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_cyl(body, 0.0, 0.08, 0.28, 0.26, 12, false)
	_add_cyl(body, 0.08, 0.80, 0.25, 0.26, 12, true)
	_add_cyl(body, 0.94, 1.04, 0.27, 0.16, 12, true)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, body.commit_to_arrays())
	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.16, 0.18, 0.20)
	body_mat.metallic = 0.65
	body_mat.roughness = 0.42
	mesh.surface_set_material(0, body_mat)

	# Surface 1: Brushed stainless steel rim + dark recessed chute collar
	var rim := SurfaceTool.new()
	rim.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_cyl(rim, 0.78, 0.84, 0.275, 0.275, 12, true)
	_add_cyl(rim, 0.84, 0.95, 0.20, 0.20, 10, false)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, rim.commit_to_arrays())
	var rim_mat := StandardMaterial3D.new()
	rim_mat.albedo_color = Color(0.62, 0.65, 0.68)
	rim_mat.metallic = 0.82
	rim_mat.roughness = 0.28
	mesh.surface_set_material(1, rim_mat)
	return mesh


func _build_bollard_mesh() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	# Surface 0: Matte architectural dark-steel bollard post
	var post := SurfaceTool.new()
	post.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_cyl(post, 0.0, 0.07, 0.15, 0.12, 10, false)
	_add_cyl(post, 0.07, 0.86, 0.105, 0.105, 10, false)
	_add_cyl(post, 0.86, 0.92, 0.105, 0.04, 10, true)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, post.commit_to_arrays())
	var post_mat := StandardMaterial3D.new()
	post_mat.albedo_color = Color(0.14, 0.15, 0.17)
	post_mat.metallic = 0.75
	post_mat.roughness = 0.36
	mesh.surface_set_material(0, post_mat)

	# Surface 1: Brushed reflective stainless safety collar
	var band := SurfaceTool.new()
	band.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_cyl(band, 0.70, 0.78, 0.112, 0.112, 10, false)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, band.commit_to_arrays())
	var band_mat := StandardMaterial3D.new()
	band_mat.albedo_color = Color(0.84, 0.86, 0.88)
	band_mat.metallic = 0.90
	band_mat.roughness = 0.20
	mesh.surface_set_material(1, band_mat)
	return mesh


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
	rb.reset_physics_interpolation()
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
