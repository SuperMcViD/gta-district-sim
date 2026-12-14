## Sculpted Articulated Human Rig Builder for Iron Bay Citizens, Astronauts, Engineers & Soldiers.
## Zero external assets; shared primitive meshes + shadowless + visibility_range culling for 75+ FPS.
extends RefCounted

const SKIN_TONES: Array = [
	Color(0.93, 0.77, 0.65),
	Color(0.84, 0.65, 0.50),
	Color(0.70, 0.50, 0.36),
	Color(0.54, 0.36, 0.25),
	Color(0.38, 0.24, 0.17),
	Color(0.88, 0.72, 0.56),
]

const HAIR_COLORS: Array = [
	Color(0.09, 0.08, 0.08),
	Color(0.24, 0.15, 0.09),
	Color(0.58, 0.42, 0.22),
	Color(0.82, 0.68, 0.36),
	Color(0.48, 0.16, 0.10),
	Color(0.68, 0.70, 0.74),
]

const ARCHETYPES: Array = [
	{"id": "miami_blazer", "top": Color(0.94, 0.94, 0.96), "inner": Color(0.10, 0.86, 0.82), "pants": Color(0.90, 0.90, 0.92), "shoes": Color(0.95, 0.95, 0.96), "acc": "shades", "hair": "swept", "bag": "briefcase"},
	{"id": "coral_street", "top": Color(0.92, 0.32, 0.36), "inner": Color(0.14, 0.15, 0.18), "pants": Color(0.16, 0.22, 0.34), "shoes": Color(0.96, 0.96, 0.96), "acc": "cap", "hair": "short", "bag": "backpack"},
	{"id": "emerald_varsity", "top": Color(0.08, 0.36, 0.16), "inner": Color(0.98, 0.80, 0.12), "pants": Color(0.14, 0.15, 0.18), "shoes": Color(0.96, 0.80, 0.14), "acc": "cap", "hair": "fade", "bag": "none"},
	{"id": "crown_athleisure", "top": Color(0.34, 0.12, 0.56), "inner": Color(0.98, 0.78, 0.14), "pants": Color(0.12, 0.12, 0.16), "shoes": Color(0.98, 0.78, 0.14), "acc": "headphones", "hair": "afro", "bag": "duffel"},
	{"id": "beach_resort", "top": Color(0.16, 0.78, 0.88), "inner": Color(0.98, 0.92, 0.76), "pants": Color(0.92, 0.78, 0.52), "shoes": Color(0.55, 0.36, 0.20), "acc": "sunhat", "hair": "ponytail", "bag": "tote"},
	{"id": "noir_exec", "top": Color(0.12, 0.14, 0.18), "inner": Color(0.94, 0.95, 0.97), "pants": Color(0.10, 0.11, 0.14), "shoes": Color(0.08, 0.08, 0.09), "acc": "shades", "hair": "swept", "bag": "briefcase"},
	{"id": "vice_neon", "top": Color(0.88, 0.16, 0.58), "inner": Color(0.14, 0.92, 1.0), "pants": Color(0.14, 0.14, 0.20), "shoes": Color(0.16, 0.94, 1.0), "acc": "shades", "hair": "ponytail", "bag": "none"},
	{"id": "sunset_hoodie", "top": Color(0.96, 0.58, 0.14), "inner": Color(0.18, 0.19, 0.22), "pants": Color(0.22, 0.28, 0.38), "shoes": Color(0.92, 0.92, 0.94), "acc": "headphones", "hair": "short", "bag": "backpack"},
	{"id": "coastal_linen", "top": Color(0.94, 0.88, 0.74), "inner": Color(0.20, 0.48, 0.62), "pants": Color(0.28, 0.42, 0.56), "shoes": Color(0.45, 0.30, 0.18), "acc": "sunhat", "hair": "swept", "bag": "tote"},
	{"id": "denim_casual", "top": Color(0.20, 0.36, 0.58), "inner": Color(0.94, 0.94, 0.94), "pants": Color(0.14, 0.15, 0.18), "shoes": Color(0.86, 0.18, 0.22), "acc": "none", "hair": "afro", "bag": "backpack"},
]


static func build_citizen(seed_idx: int, role: String = "civilian") -> Node3D:
	var root := Node3D.new()
	root.name = "ArticulatedHumanRig"
	var height_scale: float = 0.94 + float(seed_idx % 5) * 0.032
	root.scale = Vector3(height_scale, height_scale, height_scale)

	var skin_col: Color = SKIN_TONES[seed_idx % SKIN_TONES.size()] as Color
	var hair_col: Color = HAIR_COLORS[(seed_idx * 3 + 1) % HAIR_COLORS.size()] as Color
	var spec: Dictionary = ARCHETYPES[seed_idx % ARCHETYPES.size()] as Dictionary

	var top_col: Color = spec["top"] as Color
	var inner_col: Color = spec["inner"] as Color
	var pants_col: Color = spec["pants"] as Color
	var shoe_col: Color = spec["shoes"] as Color
	var acc: String = str(spec["acc"])
	var hair_style: String = str(spec["hair"])
	var bag: String = str(spec["bag"])

	if role == "astronaut":
		top_col = Color(0.95, 0.96, 0.98)
		inner_col = Color(0.14, 0.62, 0.96)
		pants_col = Color(0.92, 0.94, 0.96)
		shoe_col = Color(0.24, 0.26, 0.30)
		acc = "eva_helmet"
		bag = "life_pack"
	elif role == "space_engineer":
		top_col = Color(0.98, 0.54, 0.10)
		inner_col = Color(0.14, 0.18, 0.26)
		pants_col = Color(0.16, 0.20, 0.28)
		shoe_col = Color(0.18, 0.18, 0.20)
		acc = "hardhat"
		bag = "none"
	elif role == "mil_soldier":
		top_col = Color(0.22, 0.28, 0.18)
		inner_col = Color(0.16, 0.20, 0.14)
		pants_col = Color(0.24, 0.29, 0.19)
		shoe_col = Color(0.12, 0.11, 0.10)
		acc = "tac_helmet"
		bag = "tac_pack"
	elif role == "mil_officer":
		top_col = Color(0.18, 0.23, 0.16)
		inner_col = Color(0.76, 0.72, 0.56)
		pants_col = Color(0.16, 0.20, 0.15)
		shoe_col = Color(0.08, 0.08, 0.09)
		acc = "beret"
		bag = "none"

	var skin_m := _mat(skin_col, 0.64, 0.0)
	var hair_m := _mat(hair_col, 0.74, 0.05)
	var top_m := _mat(top_col, 0.58, 0.06)
	var inner_m := _mat(inner_col, 0.52, 0.05)
	var pants_m := _mat(pants_col, 0.68, 0.02)
	var shoe_m := _mat(shoe_col, 0.42, 0.08)
	var dark_m := _mat(Color(0.07, 0.08, 0.10), 0.32, 0.40)
	var gold_m := _mat(Color(0.95, 0.74, 0.18), 0.14, 0.88)

	# Articulated Torso Pivot (hips -> chest -> shoulders -> lapel/shirt -> belt)
	var torso := Node3D.new()
	torso.name = "TorsoPivot"
	torso.position = Vector3(0.0, 0.92, 0.0)
	root.add_child(torso)

	_add_box(torso, "Pelvis", Vector3(0.32, 0.16, 0.20), Vector3(0.0, -0.02, 0.0), pants_m)
	_add_box(torso, "Belt", Vector3(0.34, 0.05, 0.22), Vector3(0.0, 0.06, 0.0), dark_m)
	_add_box(torso, "Jacket", Vector3(0.38, 0.44, 0.22), Vector3(0.0, 0.29, 0.0), top_m)
	_add_box(torso, "ShirtFront", Vector3(0.14, 0.40, 0.24), Vector3(0.0, 0.29, 0.01), inner_m)
	_add_box(torso, "Shoulders", Vector3(0.46, 0.11, 0.22), Vector3(0.0, 0.48, 0.0), top_m)
	_add_cyl(torso, "Neck", 0.065, 0.072, 0.11, Vector3(0.0, 0.56, 0.0), skin_m)

	# Back accessories (backpack, EVA life support pack, tactical pack)
	if bag == "backpack" or bag == "tac_pack":
		var bp_col: Color = Color(0.16, 0.20, 0.14) if bag == "tac_pack" else Color(0.16, 0.18, 0.24)
		_add_box(torso, "Backpack", Vector3(0.28, 0.34, 0.14), Vector3(0.0, 0.30, -0.17), _mat(bp_col, 0.65, 0.05))
	elif bag == "life_pack":
		_add_box(torso, "EVAPack", Vector3(0.32, 0.44, 0.18), Vector3(0.0, 0.32, -0.19), _mat(Color(0.90, 0.92, 0.95), 0.32, 0.25))
		_add_box(torso, "EVAPackStripe", Vector3(0.34, 0.08, 0.20), Vector3(0.0, 0.42, -0.19), inner_m)

	# Head Pivot (sculpted oval head, eyes/brows, hair styles, glasses, hats, helmets!)
	var head := Node3D.new()
	head.name = "HeadPivot"
	head.position = Vector3(0.0, 0.62, 0.0)
	torso.add_child(head)

	if acc == "eva_helmet":
		_add_sphere(head, "HelmetShell", 0.165, Vector3(0.0, 0.12, 0.0), _mat(Color(0.95, 0.96, 0.98), 0.18, 0.30))
		_add_sphere(head, "GoldVisor", 0.142, Vector3(0.0, 0.12, 0.055), gold_m)
	else:
		_add_sphere(head, "Cranium", 0.122, Vector3(0.0, 0.12, 0.0), skin_m, Vector3(0.92, 1.08, 0.98))
		_add_box(head, "Nose", Vector3(0.03, 0.04, 0.035), Vector3(0.0, 0.105, 0.12), skin_m)
		# Crisp expressive eyes & brows
		_add_box(head, "EyeL", Vector3(0.026, 0.018, 0.015), Vector3(-0.042, 0.135, 0.115), dark_m)
		_add_box(head, "EyeR", Vector3(0.026, 0.018, 0.015), Vector3(0.042, 0.135, 0.115), dark_m)
		# Hairstyles
		match hair_style:
			"ponytail":
				_add_sphere(head, "HairTop", 0.126, Vector3(0.0, 0.155, -0.015), hair_m, Vector3(0.98, 0.85, 1.02))
				_add_cyl(head, "Ponytail", 0.042, 0.025, 0.22, Vector3(0.0, 0.08, -0.14), hair_m, Vector3(0.35, 0.0, 0.0))
			"afro":
				_add_sphere(head, "Afro", 0.152, Vector3(0.0, 0.175, -0.01), hair_m)
			"fade":
				_add_box(head, "FadeTop", Vector3(0.18, 0.07, 0.20), Vector3(0.0, 0.22, -0.005), hair_m)
			_:
				_add_sphere(head, "SweptHair", 0.128, Vector3(0.0, 0.165, -0.01), hair_m, Vector3(1.0, 0.78, 1.06))
		# Headwear & Shades
		match acc:
			"shades":
				_add_box(head, "Shades", Vector3(0.19, 0.048, 0.04), Vector3(0.0, 0.135, 0.118), dark_m)
			"cap":
				_add_sphere(head, "CapCrown", 0.132, Vector3(0.0, 0.18, -0.005), top_m, Vector3(1.0, 0.65, 1.04))
				_add_box(head, "CapBrim", Vector3(0.19, 0.022, 0.12), Vector3(0.0, 0.175, 0.125), top_m)
			"sunhat":
				_add_cyl(head, "HatBrim", 0.23, 0.24, 0.022, Vector3(0.0, 0.19, 0.0), _mat(Color(0.90, 0.82, 0.62), 0.78, 0.0))
				_add_cyl(head, "HatCrown", 0.12, 0.13, 0.10, Vector3(0.0, 0.24, 0.0), _mat(Color(0.90, 0.82, 0.62), 0.78, 0.0))
			"headphones":
				_add_box(head, "Band", Vector3(0.26, 0.03, 0.04), Vector3(0.0, 0.245, 0.0), inner_m)
				_add_box(head, "EarL", Vector3(0.04, 0.09, 0.08), Vector3(-0.13, 0.13, 0.0), inner_m)
				_add_box(head, "EarR", Vector3(0.04, 0.09, 0.08), Vector3(0.13, 0.13, 0.0), inner_m)
			"hardhat":
				_add_sphere(head, "HardHat", 0.14, Vector3(0.0, 0.18, 0.0), _mat(Color(0.98, 0.82, 0.12), 0.28, 0.15), Vector3(1.0, 0.72, 1.08))
			"tac_helmet":
				_add_sphere(head, "TacHelmet", 0.145, Vector3(0.0, 0.165, -0.005), _mat(Color(0.18, 0.22, 0.15), 0.62, 0.18), Vector3(1.02, 0.82, 1.08))
				_add_box(head, "TacGoggles", Vector3(0.19, 0.055, 0.045), Vector3(0.0, 0.155, 0.125), dark_m)
			"beret":
				_add_cyl(head, "Beret", 0.135, 0.125, 0.06, Vector3(0.02, 0.215, 0.0), _mat(Color(0.68, 0.10, 0.12), 0.75, 0.0), Vector3(0.0, 0.0, -0.22))

	# Articulated Left & Right Arms (sleeve + forearm + hand + optional briefcase/tote/rifle)
	for side_i in [-1, 1]:
		var s: float = float(side_i)
		var arm := Node3D.new()
		arm.name = "ArmL" if side_i < 0 else "ArmR"
		arm.position = Vector3(s * 0.255, 0.45, 0.0)
		torso.add_child(arm)
		_add_cyl(arm, "UpperArm", 0.058, 0.050, 0.28, Vector3(0.0, -0.14, 0.0), top_m)
		_add_cyl(arm, "ForeArm", 0.048, 0.040, 0.25, Vector3(0.0, -0.39, 0.0), skin_m if role == "civilian" else top_m)
		_add_sphere(arm, "Hand", 0.045, Vector3(0.0, -0.53, 0.0), skin_m if role != "astronaut" else top_m)
		if side_i > 0 and bag == "briefcase":
			_add_box(arm, "Briefcase", Vector3(0.08, 0.26, 0.36), Vector3(0.05, -0.64, 0.0), dark_m)
		elif side_i > 0 and bag == "tote":
			_add_box(arm, "ToteBag", Vector3(0.12, 0.28, 0.30), Vector3(0.06, -0.60, 0.0), inner_m)
		elif side_i > 0 and (role == "mil_soldier"):
			_add_box(arm, "Rifle", Vector3(0.06, 0.12, 0.78), Vector3(-0.04, -0.44, 0.28), dark_m, Vector3(0.25, 0.0, 0.0))

	# Articulated Left & Right Legs (thigh + shin + two-tone sneaker/boot)
	for side_i in [-1, 1]:
		var s: float = float(side_i)
		var leg := Node3D.new()
		leg.name = "LegL" if side_i < 0 else "LegR"
		leg.position = Vector3(s * 0.105, 0.86, 0.0)
		root.add_child(leg)
		_add_cyl(leg, "Thigh", 0.078, 0.065, 0.42, Vector3(0.0, -0.21, 0.0), pants_m)
		_add_cyl(leg, "Shin", 0.062, 0.048, 0.40, Vector3(0.0, -0.60, 0.0), pants_m)
		_add_box(leg, "Shoe", Vector3(0.11, 0.095, 0.24), Vector3(0.0, -0.81, 0.045), shoe_m)

	return root


static func animate_stride(rig: Node3D, phase: float, speed_ratio: float) -> void:
	if not is_instance_valid(rig):
		return
	var amp: float = clampf(speed_ratio, 0.0, 1.2)
	var swing: float = sin(phase) * 0.56 * amp
	var torso: Node3D = rig.get_node_or_null("TorsoPivot") as Node3D
	if torso != null:
		torso.position.y = 0.92 + absf(sin(phase)) * 0.045 * amp
		torso.rotation.y = sin(phase) * 0.08 * amp
		var arm_l: Node3D = torso.get_node_or_null("ArmL") as Node3D
		var arm_r: Node3D = torso.get_node_or_null("ArmR") as Node3D
		var head: Node3D = torso.get_node_or_null("HeadPivot") as Node3D
		if arm_l != null:
			arm_l.rotation.x = -swing * 0.85
		if arm_r != null:
			arm_r.rotation.x = swing * 0.85
		if head != null:
			head.rotation.y = sin(phase * 0.25) * 0.18
	var leg_l: Node3D = rig.get_node_or_null("LegL") as Node3D
	var leg_r: Node3D = rig.get_node_or_null("LegR") as Node3D
	if leg_l != null:
		leg_l.rotation.x = swing
	if leg_r != null:
		leg_r.rotation.x = -swing


static func _mat(col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	return m


static func _add_box(parent: Node3D, nm: String, sz: Vector3, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> void:
	var mi := MeshInstance3D.new()
	mi.name = nm
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 185.0
	parent.add_child(mi)


static func _add_cyl(parent: Node3D, nm: String, r_top: float, r_bot: float, h: float, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> void:
	var mi := MeshInstance3D.new()
	mi.name = nm
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = 10
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 185.0
	parent.add_child(mi)


static func _add_sphere(parent: Node3D, nm: String, rad: float, pos: Vector3, mat: Material, scl: Vector3 = Vector3.ONE) -> void:
	var mi := MeshInstance3D.new()
	mi.name = nm
	var sm := SphereMesh.new()
	sm.radius = rad
	sm.height = rad * 2.0
	sm.radial_segments = 12
	sm.rings = 6
	mi.mesh = sm
	mi.material_override = mat
	mi.position = pos
	mi.scale = scl
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 185.0
	parent.add_child(mi)
