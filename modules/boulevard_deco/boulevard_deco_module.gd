extends Node3D
## Iron Bay plug-in module: Art Deco Boulevard & Storefronts (Option A)
## Zero edits to core scripts/scenes/systems. Supports F9 & --disable-module=boulevard_deco.

const MODULE_NAME := "boulevard_deco"

const STOREFRONTS := [
	{"name": "IRON BAY DINER", "pos": Vector3(-18.0, 4.2, -12.0), "color": Color(0.15, 0.95, 0.92), "size": Vector3(6.8, 1.0, 0.25)},
	{"name": "GROOVE COAST RECORDS", "pos": Vector3(-6.0, 4.2, -12.0), "color": Color(1.0, 0.28, 0.72), "size": Vector3(7.4, 1.0, 0.25)},
	{"name": "BOARDWALK", "pos": Vector3(7.0, 4.6, -12.0), "color": Color(1.0, 0.72, 0.18), "size": Vector3(6.2, 1.1, 0.25)},
	{"name": "PAWN & GUN", "pos": Vector3(19.0, 4.0, -12.0), "color": Color(1.0, 0.22, 0.22), "size": Vector3(5.6, 0.95, 0.25)},
]

const VERDIGRIS := Color(0.24, 0.48, 0.44)
const BRASS := Color(0.76, 0.59, 0.25)
const CREAM_STONE := Color(0.86, 0.83, 0.76)

var _root: Node3D = null
var _enabled := true


func _ready() -> void:
	if _is_disabled_by_arg():
		_enabled = false
		return
	_build_boulevard()


func _is_disabled_by_arg() -> bool:
	var args: PackedStringArray = OS.get_cmdline_args()
	args.append_array(OS.get_cmdline_user_args())
	var target := "--disable-module=%s" % MODULE_NAME
	for arg in args:
		if arg == target:
			return true
	return false


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F9:
			_enabled = not _enabled
			if _root != null:
				_root.visible = _enabled


func _build_boulevard() -> void:
	_root = Node3D.new()
	_root.name = "BoulevardDecoRoot"
	add_child(_root)

	_build_storefront_signs()
	_build_planters_and_lamps()
	_build_seawall_balustrade()


func _make_emissive_mat(col: Color, energy: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = energy
	mat.roughness = 0.25
	return mat


func _make_pbr_mat(col: Color, rough: float, metallic: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = rough
	mat.metallic = metallic
	return mat


func _build_storefront_signs() -> void:
	var backing_mat := _make_pbr_mat(Color(0.09, 0.11, 0.14), 0.45, 0.65)
	for info in STOREFRONTS:
		var sign_root := Node3D.new()
		sign_root.name = "Sign_%s" % String(info["name"]).replace(" ", "_").replace("&", "AND")
		sign_root.position = info["pos"]
		_root.add_child(sign_root)

		var sz: Vector3 = info["size"]
		var box := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = sz
		box.mesh = mesh
		box.material_override = backing_mat
		sign_root.add_child(box)

		# Streamline Moderne neon trim bar
		var neon_bar := MeshInstance3D.new()
		var bar_mesh := BoxMesh.new()
		bar_mesh.size = Vector3(sz.x + 0.15, 0.12, 0.08)
		neon_bar.mesh = bar_mesh
		neon_bar.position = Vector3(0.0, sz.y * 0.5 + 0.08, sz.z * 0.5 + 0.02)
		neon_bar.material_override = _make_emissive_mat(info["color"], 3.2)
		sign_root.add_child(neon_bar)

		var label := Label3D.new()
		label.text = info["name"]
		label.position = Vector3(0.0, 0.0, sz.z * 0.5 + 0.06)
		label.font_size = 44
		label.pixel_size = 0.011
		label.modulate = info["color"]
		label.outline_size = 4
		label.outline_modulate = Color(0.02, 0.03, 0.05)
		sign_root.add_child(label)

		var glow := OmniLight3D.new()
		glow.light_color = info["color"]
		glow.light_energy = 1.8
		glow.omni_range = 7.5
		glow.position = Vector3(0.0, -0.2, 1.4)
		sign_root.add_child(glow)


func _build_planters_and_lamps() -> void:
	var stone_mat := _make_pbr_mat(CREAM_STONE, 0.72, 0.05)
	var brass_mat := _make_pbr_mat(BRASS, 0.3, 0.85)
	var verdigris_mat := _make_pbr_mat(VERDIGRIS, 0.42, 0.78)
	var bulb_mat := _make_emissive_mat(Color(1.0, 0.84, 0.56), 2.8)
	var hydrant_mat := _make_pbr_mat(Color(0.72, 0.16, 0.14), 0.38, 0.35)

	for i in range(-2, 3):
		var x: float = float(i) * 10.5
		# Octagonal palm planter with brass plaque
		var planter := MeshInstance3D.new()
		var oct := CylinderMesh.new()
		oct.radial_segments = 8
		oct.top_radius = 1.35
		oct.bottom_radius = 1.2
		oct.height = 0.75
		planter.mesh = oct
		planter.material_override = stone_mat
		planter.position = Vector3(x, 0.375, -5.5)
		_root.add_child(planter)

		var plaque := MeshInstance3D.new()
		var p_mesh := BoxMesh.new()
		p_mesh.size = Vector3(0.55, 0.28, 0.05)
		plaque.mesh = p_mesh
		plaque.material_override = brass_mat
		plaque.position = Vector3(x, 0.42, -4.22)
		_root.add_child(plaque)

		# Verdigris Ocean Drive / Marina Blvd lamp post
		var pole := MeshInstance3D.new()
		var pole_mesh := CylinderMesh.new()
		pole_mesh.top_radius = 0.08
		pole_mesh.bottom_radius = 0.14
		pole_mesh.height = 4.8
		pole.mesh = pole_mesh
		pole.material_override = verdigris_mat
		pole.position = Vector3(x + 4.0, 2.4, -4.2)
		_root.add_child(pole)

		var globe := MeshInstance3D.new()
		var g_mesh := SphereMesh.new()
		g_mesh.radius = 0.26
		g_mesh.height = 0.48
		globe.mesh = g_mesh
		globe.material_override = bulb_mat
		globe.position = Vector3(x + 4.0, 4.95, -4.2)
		_root.add_child(globe)

		if i == -1 or i == 1:
			var hydrant := MeshInstance3D.new()
			var h_mesh := CylinderMesh.new()
			h_mesh.top_radius = 0.12
			h_mesh.bottom_radius = 0.15
			h_mesh.height = 0.68
			hydrant.mesh = h_mesh
			hydrant.material_override = hydrant_mat
			hydrant.position = Vector3(x + 2.2, 0.34, -4.1)
			_root.add_child(hydrant)


func _build_seawall_balustrade() -> void:
	var stone_mat := _make_pbr_mat(CREAM_STONE, 0.75, 0.05)
	var rail := MeshInstance3D.new()
	var rail_mesh := BoxMesh.new()
	rail_mesh.size = Vector3(52.0, 0.22, 0.48)
	rail.mesh = rail_mesh
	rail.material_override = stone_mat
	rail.position = Vector3(0.0, 0.95, 6.2)
	_root.add_child(rail)

	for i in range(-12, 13):
		var post := MeshInstance3D.new()
		var p_mesh := CylinderMesh.new()
		p_mesh.top_radius = 0.11
		p_mesh.bottom_radius = 0.14
		p_mesh.height = 0.92
		post.mesh = p_mesh
		post.material_override = stone_mat
		post.position = Vector3(float(i) * 2.0, 0.46, 6.2)
		_root.add_child(post)
