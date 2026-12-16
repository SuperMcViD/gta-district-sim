## Realistic Sculpted Articulated Human Rig Builder v1.1.0 for Iron Bay Citizens, Astronauts, Engineers & Soldiers.
## Organic anatomical silhouettes (tapered cylinders, capsules, sculpted heads, KneePivot & ForearmPivot stride)
## with grounded urban PBR palettes + shadowless visibility_range culling for 75+ FPS.
extends RefCounted

const SKIN_TONES: Array = [
	Color(0.89, 0.72, 0.60),
	Color(0.80, 0.61, 0.47),
	Color(0.68, 0.48, 0.35),
	Color(0.52, 0.35, 0.24),
	Color(0.35, 0.22, 0.15),
	Color(0.84, 0.66, 0.52),
]

const HAIR_COLORS: Array = [
	Color(0.07, 0.06, 0.06),
	Color(0.19, 0.12, 0.08),
	Color(0.42, 0.29, 0.16),
	Color(0.68, 0.54, 0.30),
	Color(0.36, 0.14, 0.09),
	Color(0.52, 0.54, 0.57),
]

const ARCHETYPES: Array = [
	{"id": "tailored_blazer", "top": Color(0.14, 0.17, 0.24), "inner": Color(0.88, 0.89, 0.91), "pants": Color(0.18, 0.20, 0.24), "shoes": Color(0.12, 0.10, 0.09), "acc": "shades", "hair": "swept", "bag": "briefcase"},
	{"id": "urban_denim", "top": Color(0.20, 0.29, 0.42), "inner": Color(0.86, 0.86, 0.85), "pants": Color(0.12, 0.14, 0.18), "shoes": Color(0.84, 0.84, 0.82), "acc": "cap", "hair": "short", "bag": "backpack"},
	{"id": "olive_field", "top": Color(0.21, 0.26, 0.19), "inner": Color(0.18, 0.18, 0.20), "pants": Color(0.14, 0.16, 0.20), "shoes": Color(0.18, 0.15, 0.12), "acc": "none", "hair": "fade", "bag": "none"},
	{"id": "slate_athleisure", "top": Color(0.24, 0.26, 0.30), "inner": Color(0.13, 0.14, 0.16), "pants": Color(0.11, 0.12, 0.15), "shoes": Color(0.76, 0.77, 0.79), "acc": "headphones", "hair": "afro", "bag": "none"},
	{"id": "coastal_linen", "top": Color(0.84, 0.80, 0.71), "inner": Color(0.32, 0.44, 0.54), "pants": Color(0.26, 0.30, 0.36), "shoes": Color(0.40, 0.28, 0.18), "acc": "sunhat", "hair": "ponytail", "bag": "tote"},
	{"id": "charcoal_exec", "top": Color(0.10, 0.11, 0.13), "inner": Color(0.84, 0.86, 0.89), "pants": Color(0.09, 0.10, 0.12), "shoes": Color(0.07, 0.07, 0.08), "acc": "shades", "hair": "swept", "bag": "briefcase"},
	{"id": "burgundy_bomber", "top": Color(0.36, 0.13, 0.16), "inner": Color(0.16, 0.17, 0.19), "pants": Color(0.13, 0.16, 0.22), "shoes": Color(0.16, 0.16, 0.18), "acc": "shades", "hair": "ponytail", "bag": "none"},
	{"id": "camel_overcoat", "top": Color(0.58, 0.45, 0.31), "inner": Color(0.16, 0.18, 0.22), "pants": Color(0.15, 0.17, 0.21), "shoes": Color(0.22, 0.15, 0.10), "acc": "none", "hair": "short", "bag": "backpack"},
	{"id": "harbor_henley", "top": Color(0.26, 0.34, 0.38), "inner": Color(0.78, 0.77, 0.74), "pants": Color(0.46, 0.41, 0.33), "shoes": Color(0.32, 0.23, 0.16), "acc": "cap", "hair": "swept", "bag": "tote"},
	{"id": "espresso_leather", "top": Color(0.20, 0.14, 0.11), "inner": Color(0.82, 0.81, 0.78), "pants": Color(0.12, 0.15, 0.22), "shoes": Color(0.14, 0.12, 0.11), "acc": "headphones", "hair": "afro", "bag": "backpack"},
]


static func build_citizen(seed_idx: int, role: String = "civilian") -> Node3D:
	var root := Node3D.new()
	root.name = "ArticulatedHumanRig"
	var height_scale: float = 0.93 + float(seed_idx % 6) * 0.026
	var build_w: float = 0.94 + float((seed_idx * 5) % 5) * 0.032
	root.scale = Vector3(height_scale * build_w, height_scale, height_scale)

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
		top_col = Color(0.92, 0.94, 0.96)
		inner_col = Color(0.14, 0.56, 0.88)
		pants_col = Color(0.90, 0.92, 0.95)
		shoe_col = Color(0.22, 0.24, 0.28)
		acc = "eva_helmet"
		bag = "life_pack"
	elif role == "space_engineer":
		top_col = Color(0.86, 0.46, 0.12)
		inner_col = Color(0.14, 0.18, 0.24)
		pants_col = Color(0.15, 0.19, 0.26)
		shoe_col = Color(0.16, 0.16, 0.18)
		acc = "hardhat"
		bag = "none"
	elif role == "mil_soldier":
		top_col = Color(0.22, 0.27, 0.18)
		inner_col = Color(0.16, 0.20, 0.14)
		pants_col = Color(0.23, 0.28, 0.19)
		shoe_col = Color(0.11, 0.10, 0.09)
		acc = "tac_helmet"
		bag = "tac_pack"
	elif role == "mil_officer":
		top_col = Color(0.18, 0.22, 0.16)
		inner_col = Color(0.72, 0.68, 0.54)
		pants_col = Color(0.15, 0.19, 0.15)
		shoe_col = Color(0.08, 0.08, 0.09)
		acc = "beret"
		bag = "none"

	var skin_m := _mat(skin_col, 0.50, 0.0)
	skin_m.rim_enabled = true
	skin_m.rim = 0.24
	skin_m.rim_tint = 0.65
	var hair_m := _mat(hair_col, 0.68, 0.05)
	var top_m := _mat(top_col, 0.62, 0.05)
	var inner_m := _mat(inner_col, 0.72, 0.02)
	var pants_m := _mat(pants_col, 0.76, 0.02)
	var shoe_m := _mat(shoe_col, 0.46, 0.06)
	var dark_m := _mat(Color(0.05, 0.06, 0.08), 0.18, 0.55)
	var gold_m := _mat(Color(0.88, 0.70, 0.22), 0.14, 0.88)

	# Organic Articulated Torso Pivot (rounded capsule pelvis, tapered cylinder torso, rounded shoulders)
	var torso := Node3D.new()
	torso.name = "TorsoPivot"
	torso.position = Vector3(0.0, 0.92, 0.0)
	root.add_child(torso)

	_add_capsule(torso, "Pelvis", 0.148, 0.32, Vector3(0.0, -0.02, 0.0), pants_m, Vector3(0.0, 0.0, PI * 0.5), Vector3(0.84, 1.0, 0.76))
	_add_cyl(torso, "Belt", 0.158, 0.158, 0.042, Vector3(0.0, 0.055, 0.0), dark_m, Vector3.ZERO, Vector3(1.06, 1.0, 0.72))
	_add_cyl(torso, "JacketTorso", 0.188, 0.152, 0.46, Vector3(0.0, 0.28, -0.005), top_m, Vector3.ZERO, Vector3(1.06, 1.0, 0.68))
	_add_cyl(torso, "ShirtFront", 0.135, 0.120, 0.43, Vector3(0.0, 0.28, 0.032), inner_m, Vector3.ZERO, Vector3(0.58, 1.0, 0.60))
	_add_capsule(torso, "Shoulders", 0.092, 0.43, Vector3(0.0, 0.475, -0.004), top_m, Vector3(0.0, 0.0, PI * 0.5), Vector3(1.0, 1.0, 0.86))
	_add_cyl(torso, "Collar", 0.088, 0.102, 0.058, Vector3(0.0, 0.52, -0.008), top_m, Vector3.ZERO, Vector3(1.04, 1.0, 0.90))
	_add_cyl(torso, "Neck", 0.050, 0.058, 0.115, Vector3(0.0, 0.57, 0.0), skin_m)

	# Rounded Backpacks / EVA Packs
	if bag == "backpack" or bag == "tac_pack":
		var bp_col: Color = Color(0.16, 0.20, 0.14) if bag == "tac_pack" else Color(0.14, 0.16, 0.20)
		_add_capsule(torso, "Backpack", 0.115, 0.34, Vector3(0.0, 0.29, -0.145), _mat(bp_col, 0.68, 0.04), Vector3.ZERO, Vector3(1.12, 1.0, 0.62))
	elif bag == "life_pack":
		_add_capsule(torso, "EVAPack", 0.135, 0.42, Vector3(0.0, 0.31, -0.165), _mat(Color(0.90, 0.92, 0.95), 0.32, 0.25), Vector3.ZERO, Vector3(1.12, 1.0, 0.68))

	# Sculpted Head Pivot (oval cranium, jawline, brow, natural nose bridge, rounded eyes & eyewear)
	var head := Node3D.new()
	head.name = "HeadPivot"
	head.position = Vector3(0.0, 0.63, 0.0)
	torso.add_child(head)

	if acc == "eva_helmet":
		_add_sphere(head, "HelmetShell", 0.158, Vector3(0.0, 0.115, 0.0), _mat(Color(0.95, 0.96, 0.98), 0.18, 0.30))
		_add_sphere(head, "GoldVisor", 0.136, Vector3(0.0, 0.115, 0.052), gold_m)
	else:
		_add_sphere(head, "Cranium", 0.104, Vector3(0.0, 0.118, -0.004), skin_m, Vector3(0.90, 1.06, 0.98))
		_add_capsule(head, "Jaw", 0.062, 0.118, Vector3(0.0, 0.064, 0.010), skin_m, Vector3(0.20, 0.0, 0.0), Vector3(0.98, 0.90, 0.96))
		_add_capsule(head, "Nose", 0.013, 0.045, Vector3(0.0, 0.106, 0.096), skin_m, Vector3(-0.22, 0.0, 0.0))
		_add_sphere(head, "EyeL", 0.011, Vector3(-0.034, 0.126, 0.092), dark_m, Vector3(1.1, 0.8, 0.5))
		_add_sphere(head, "EyeR", 0.011, Vector3(0.034, 0.126, 0.092), dark_m, Vector3(1.1, 0.8, 0.5))

		match hair_style:
			"ponytail":
				_add_sphere(head, "HairTop", 0.108, Vector3(0.0, 0.152, -0.012), hair_m, Vector3(0.95, 0.88, 1.04))
				_add_cyl(head, "Ponytail", 0.036, 0.020, 0.21, Vector3(0.0, 0.08, -0.125), hair_m, Vector3(0.35, 0.0, 0.0))
			"afro":
				_add_sphere(head, "Afro", 0.134, Vector3(0.0, 0.165, -0.010), hair_m, Vector3(1.0, 0.96, 1.02))
			"fade":
				_add_sphere(head, "FadeTop", 0.102, Vector3(0.0, 0.168, -0.006), hair_m, Vector3(0.92, 0.66, 1.02))
			_:
				_add_sphere(head, "SweptHair", 0.108, Vector3(0.0, 0.158, -0.010), hair_m, Vector3(0.95, 0.82, 1.06))

		match acc:
			"shades":
				_add_sphere(head, "LensL", 0.026, Vector3(-0.036, 0.126, 0.098), dark_m, Vector3(1.05, 0.68, 0.28))
				_add_sphere(head, "LensR", 0.026, Vector3(0.036, 0.126, 0.098), dark_m, Vector3(1.05, 0.68, 0.28))
			"cap":
				_add_sphere(head, "CapCrown", 0.112, Vector3(0.0, 0.166, -0.005), top_m, Vector3(0.96, 0.68, 1.04))
				_add_cyl(head, "CapBrim", 0.092, 0.096, 0.014, Vector3(0.0, 0.156, 0.075), top_m, Vector3(0.12, 0.0, 0.0), Vector3(0.92, 1.0, 1.18))
			"sunhat":
				var straw_m := _mat(Color(0.84, 0.76, 0.58), 0.78, 0.0)
				_add_cyl(head, "HatBrim", 0.20, 0.21, 0.016, Vector3(0.0, 0.175, 0.0), straw_m)
				_add_cyl(head, "HatCrown", 0.104, 0.112, 0.085, Vector3(0.0, 0.218, 0.0), straw_m)
			"headphones":
				_add_cyl(head, "EarL", 0.036, 0.036, 0.026, Vector3(-0.106, 0.122, 0.0), dark_m, Vector3(0.0, 0.0, PI * 0.5))
				_add_cyl(head, "EarR", 0.036, 0.036, 0.026, Vector3(0.106, 0.122, 0.0), dark_m, Vector3(0.0, 0.0, PI * 0.5))
			"hardhat":
				_add_sphere(head, "HardHat", 0.122, Vector3(0.0, 0.168, 0.0), _mat(Color(0.94, 0.78, 0.14), 0.28, 0.15), Vector3(0.98, 0.72, 1.08))
			"tac_helmet":
				_add_sphere(head, "TacHelmet", 0.126, Vector3(0.0, 0.158, -0.005), _mat(Color(0.18, 0.22, 0.15), 0.62, 0.18), Vector3(1.0, 0.82, 1.06))
			"beret":
				_add_cyl(head, "Beret", 0.116, 0.108, 0.048, Vector3(0.018, 0.198, 0.0), _mat(Color(0.58, 0.10, 0.12), 0.75, 0.0), Vector3(0.0, 0.0, -0.22))

	# Articulated Arms with ForearmPivot (deltoid, tapered upper sleeve, elbow bend, hand, optional bag)
	for side_i in [-1, 1]:
		var s: float = float(side_i)
		var arm := Node3D.new()
		arm.name = "ArmL" if side_i < 0 else "ArmR"
		arm.position = Vector3(s * 0.232, 0.455, 0.0)
		torso.add_child(arm)
		_add_sphere(arm, "Deltoid", 0.058, Vector3(0.0, -0.01, 0.0), top_m, Vector3(0.94, 1.05, 0.96))
		_add_cyl(arm, "UpperArm", 0.056, 0.046, 0.27, Vector3(0.0, -0.14, 0.0), top_m)

		var forearm := Node3D.new()
		forearm.name = "ForearmPivot"
		forearm.position = Vector3(0.0, -0.27, 0.0)
		forearm.rotation.x = -0.18
		arm.add_child(forearm)
		_add_cyl(forearm, "ForeArm", 0.044, 0.034, 0.24, Vector3(0.0, -0.12, 0.0), skin_m if role == "civilian" else top_m)
		_add_capsule(forearm, "Hand", 0.032, 0.082, Vector3(0.0, -0.255, 0.005), skin_m if role != "astronaut" else top_m, Vector3.ZERO, Vector3(0.75, 1.0, 0.95))
		if side_i > 0 and bag == "briefcase":
			_add_capsule(forearm, "Briefcase", 0.045, 0.32, Vector3(0.045, -0.35, 0.0), dark_m, Vector3(PI * 0.5, 0.0, 0.0), Vector3(0.65, 1.0, 1.8))
		elif side_i > 0 and bag == "tote":
			_add_capsule(forearm, "ToteBag", 0.065, 0.28, Vector3(0.055, -0.33, 0.0), inner_m, Vector3.ZERO, Vector3(0.75, 1.0, 1.35))
		elif side_i > 0 and role == "mil_soldier":
			_add_cyl(forearm, "Rifle", 0.024, 0.028, 0.72, Vector3(-0.035, -0.18, 0.26), dark_m, Vector3(1.32, 0.0, 0.0))

	# Articulated Legs with KneePivot (tapered thigh, knee, calf/shin, rounded leather shoe)
	for side_i in [-1, 1]:
		var s: float = float(side_i)
		var leg := Node3D.new()
		leg.name = "LegL" if side_i < 0 else "LegR"
		leg.position = Vector3(s * 0.098, 0.86, 0.0)
		root.add_child(leg)
		_add_cyl(leg, "Thigh", 0.076, 0.060, 0.41, Vector3(0.0, -0.205, 0.0), pants_m)
		_add_sphere(leg, "Knee", 0.058, Vector3(0.0, -0.405, 0.004), pants_m)

		var knee := Node3D.new()
		knee.name = "KneePivot"
		knee.position = Vector3(0.0, -0.41, 0.0)
		leg.add_child(knee)
		_add_cyl(knee, "Shin", 0.057, 0.044, 0.38, Vector3(0.0, -0.19, 0.0), pants_m)
		_add_capsule(knee, "Shoe", 0.048, 0.225, Vector3(0.0, -0.405, 0.038), shoe_m, Vector3(PI * 0.5, 0.0, 0.0), Vector3(0.98, 1.0, 0.58))

	return root


static func animate_stride(rig: Node3D, phase: float, speed_ratio: float) -> void:
	if not is_instance_valid(rig):
		return
	var amp: float = clampf(speed_ratio, 0.0, 1.2)
	var s_val: float = sin(phase)
	var swing: float = s_val * 0.50 * amp
	var torso: Node3D = rig.get_node_or_null("TorsoPivot") as Node3D
	if torso != null:
		torso.position.y = 0.92 - absf(s_val) * 0.022 * amp
		torso.rotation.y = -s_val * 0.09 * amp
		torso.rotation.x = 0.035 * amp
		var arm_l: Node3D = torso.get_node_or_null("ArmL") as Node3D
		var arm_r: Node3D = torso.get_node_or_null("ArmR") as Node3D
		var head: Node3D = torso.get_node_or_null("HeadPivot") as Node3D
		if arm_l != null:
			arm_l.rotation.x = -swing * 0.78
			var el: Node3D = arm_l.get_node_or_null("ForearmPivot") as Node3D
			if el != null:
				el.rotation.x = -0.16 - maxf(0.0, -arm_l.rotation.x) * 0.65
		if arm_r != null:
			arm_r.rotation.x = swing * 0.78
			var er: Node3D = arm_r.get_node_or_null("ForearmPivot") as Node3D
			if er != null:
				er.rotation.x = -0.16 - maxf(0.0, -arm_r.rotation.x) * 0.65
		if head != null:
			head.rotation.y = sin(phase * 0.25) * 0.14
	var leg_l: Node3D = rig.get_node_or_null("LegL") as Node3D
	var leg_r: Node3D = rig.get_node_or_null("LegR") as Node3D
	if leg_l != null:
		leg_l.rotation.x = swing
		var kl: Node3D = leg_l.get_node_or_null("KneePivot") as Node3D
		if kl != null:
			kl.rotation.x = clampf(maxf(0.0, swing) * 1.15 + 0.08 * amp, 0.03, 0.82)
	if leg_r != null:
		leg_r.rotation.x = -swing
		var kr: Node3D = leg_r.get_node_or_null("KneePivot") as Node3D
		if kr != null:
			kr.rotation.x = clampf(maxf(0.0, -swing) * 1.15 + 0.08 * amp, 0.03, 0.82)


static func _mat(col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	return m


static func _add_capsule(parent: Node3D, nm: String, rad: float, h: float, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO, scl: Vector3 = Vector3.ONE) -> void:
	var mi := MeshInstance3D.new()
	mi.name = nm
	var cm := CapsuleMesh.new()
	cm.radius = rad
	cm.height = h
	cm.radial_segments = 12
	cm.rings = 6
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.scale = scl
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 185.0
	parent.add_child(mi)


static func _add_cyl(parent: Node3D, nm: String, r_top: float, r_bot: float, h: float, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO, scl: Vector3 = Vector3.ONE) -> void:
	var mi := MeshInstance3D.new()
	mi.name = nm
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = 12
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.scale = scl
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 185.0
	parent.add_child(mi)


static func _add_sphere(parent: Node3D, nm: String, rad: float, pos: Vector3, mat: Material, scl: Vector3 = Vector3.ONE) -> void:
	var mi := MeshInstance3D.new()
	mi.name = nm
	var sm := SphereMesh.new()
	sm.radius = rad
	sm.height = rad * 2.0
	sm.radial_segments = 14
	sm.rings = 8
	mi.mesh = sm
	mi.material_override = mat
	mi.position = pos
	mi.scale = scl
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 185.0
	parent.add_child(mi)
