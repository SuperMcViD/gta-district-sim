## Area-52 Flyable Prototype Saucer & 3*+ Police Air-Support Pursuit Chopper for bay_outer_expansion v1.1.0.
## Zero frozen core edits, shadowless meshes, zero idle cost when stowed/parked.
extends RefCounted


func build_saucer(parent: Node3D, start_pos: Vector3) -> Dictionary:
	var root := Node3D.new()
	root.name = "Area52PrototypeSaucer"
	root.position = start_pos
	parent.add_child(root)

	var alloy := _mat(Color(0.62, 0.68, 0.76), 0.22, 0.88)
	var dark := _mat(Color(0.14, 0.17, 0.22), 0.35, 0.72)
	var cyan := _emissive(Color(0.14, 0.96, 1.0), 4.6)
	var lime := _emissive(Color(0.28, 1.0, 0.56), 3.6)

	var disc := MeshInstance3D.new()
	var dc := CylinderMesh.new()
	dc.top_radius = 1.6
	dc.bottom_radius = 4.2
	dc.height = 0.75
	dc.radial_segments = 24
	disc.mesh = dc
	disc.material_override = alloy
	disc.position = Vector3(0.0, 0.55, 0.0)
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(disc)

	var under := MeshInstance3D.new()
	var uc := CylinderMesh.new()
	uc.top_radius = 3.8
	uc.bottom_radius = 1.2
	uc.height = 0.55
	uc.radial_segments = 24
	under.mesh = uc
	under.material_override = dark
	under.position = Vector3(0.0, 0.0, 0.0)
	under.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(under)

	var canopy := MeshInstance3D.new()
	var sp := SphereMesh.new()
	sp.radius = 1.65
	sp.height = 1.8
	canopy.mesh = sp
	canopy.material_override = cyan
	canopy.position = Vector3(0.0, 1.05, 0.0)
	canopy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(canopy)

	var rim := Node3D.new()
	rim.name = "SaucerRim"
	rim.position = Vector3(0.0, 0.42, 0.0)
	root.add_child(rim)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 3.85
	tm.outer_radius = 4.28
	tm.rings = 28
	tm.ring_segments = 6
	ring.mesh = tm
	ring.material_override = cyan
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rim.add_child(ring)
	for i in range(4):
		var a: float = float(i) * PI * 0.5
		_add_box(rim, "Pod_%d" % i, Vector3(0.65, 0.24, 0.65), Vector3(cos(a) * 3.9, 0.14, sin(a) * 3.9), lime)

	var lbl := Label3D.new()
	lbl.text = "AREA-52 PROTOTYPE SAUCER\nPILOT [B] / [=]"
	lbl.font_size = 38
	lbl.outline_size = 10
	lbl.modulate = Color(0.18, 0.96, 1.0)
	lbl.position = Vector3(0.0, 3.2, 0.0)
	lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	root.add_child(lbl)

	return {
		"root": root,
		"rim": rim,
		"label": lbl,
		"home_pos": start_pos,
		"vel": Vector3.ZERO,
		"yaw": 0.0,
		"occupied": false,
	}


func build_police_chopper(parent: Node3D) -> Dictionary:
	var root := Node3D.new()
	root.name = "PoliceAirSupportChopper"
	root.visible = false
	root.position = Vector3(0.0, -90.0, 0.0)
	parent.add_child(root)

	var body_m := _mat(Color(0.08, 0.10, 0.15), 0.30, 0.55)
	var stripe_m := _mat(Color(0.94, 0.96, 0.98), 0.35, 0.20)
	var glass_m := _mat(Color(0.10, 0.24, 0.38), 0.12, 0.65)
	var red_m := _emissive(Color(1.0, 0.16, 0.16), 5.0)
	var blue_m := _emissive(Color(0.14, 0.48, 1.0), 5.0)

	# Fuselage, cockpit, skids, tail boom
	_add_box(root, "Hull", Vector3(2.2, 1.8, 5.4), Vector3(0.0, 0.0, 0.0), body_m)
	_add_box(root, "Stripe", Vector3(2.26, 0.36, 4.4), Vector3(0.0, -0.1, 0.1), stripe_m)
	_add_box(root, "Canopy", Vector3(1.9, 1.1, 1.8), Vector3(0.0, 0.25, 2.3), glass_m)
	_add_box(root, "TailBoom", Vector3(0.55, 0.55, 6.2), Vector3(0.0, 0.25, -5.4), body_m)
	_add_box(root, "TailFin", Vector3(0.24, 1.9, 1.1), Vector3(0.0, 0.9, -8.2), body_m)
	_add_box(root, "SkidL", Vector3(0.18, 0.18, 4.6), Vector3(-1.25, -1.25, 0.2), stripe_m)
	_add_box(root, "SkidR", Vector3(0.18, 0.18, 4.6), Vector3(1.25, -1.25, 0.2), stripe_m)
	_add_box(root, "StrobeR", Vector3(0.32, 0.22, 0.32), Vector3(-1.15, 0.6, -0.5), red_m)
	_add_box(root, "StrobeB", Vector3(0.32, 0.22, 0.32), Vector3(1.15, 0.6, -0.5), blue_m)

	# Spinning Main Rotor + Tail Rotor
	var main_rotor := Node3D.new()
	main_rotor.position = Vector3(0.0, 1.25, 0.0)
	root.add_child(main_rotor)
	_add_box(main_rotor, "BladeA", Vector3(11.4, 0.08, 0.36), Vector3.ZERO, body_m)
	_add_box(main_rotor, "BladeB", Vector3(0.36, 0.08, 11.4), Vector3.ZERO, body_m)

	var tail_rotor := Node3D.new()
	tail_rotor.position = Vector3(0.32, 1.1, -8.3)
	root.add_child(tail_rotor)
	_add_box(tail_rotor, "TailBlade", Vector3(0.08, 2.1, 0.22), Vector3.ZERO, stripe_m)

	# Volumetric translucent searchlight beam pointing down toward target
	var beam_piv := Node3D.new()
	beam_piv.position = Vector3(0.0, -0.95, 2.1)
	root.add_child(beam_piv)
	var beam_m := StandardMaterial3D.new()
	beam_m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam_m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beam_m.albedo_color = Color(0.85, 0.94, 1.0, 0.16)
	beam_m.emission_enabled = true
	beam_m.emission = Color(0.85, 0.95, 1.0)
	beam_m.emission_energy_multiplier = 2.2
	var cone := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.35
	cm.bottom_radius = 6.2
	cm.height = 36.0
	cm.radial_segments = 16
	cone.mesh = cm
	cone.material_override = beam_m
	cone.position = Vector3(0.0, -18.0, 0.0)
	cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam_piv.add_child(cone)

	return {
		"root": root,
		"main_rotor": main_rotor,
		"tail_rotor": tail_rotor,
		"beam": beam_piv,
		"red_m": red_m,
		"blue_m": blue_m,
		"angle": 0.0,
		"active": false,
	}


func build_sky_helipad(parent: Node3D, pad_pos: Vector3) -> Node3D:
	var pad := Node3D.new()
	pad.name = "SkylineRooftopHelipad"
	pad.position = pad_pos
	parent.add_child(pad)

	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	pad.add_child(body)

	var deck_m := _mat(Color(0.14, 0.16, 0.20), 0.55, 0.45)
	var trim_m := _emissive(Color(0.16, 0.94, 1.0), 3.4)
	var gold_m := _emissive(Color(1.0, 0.80, 0.18), 3.6)

	_add_solid_box(pad, body, "HeliDeck", Vector3(20.0, 1.0, 20.0), Vector3(0.0, -0.5, 0.0), deck_m)
	_add_box(pad, "TrimN", Vector3(20.2, 0.22, 0.24), Vector3(0.0, 0.14, -10.0), trim_m)
	_add_box(pad, "TrimS", Vector3(20.2, 0.22, 0.24), Vector3(0.0, 0.14, 10.0), trim_m)
	_add_box(pad, "TrimW", Vector3(0.24, 0.22, 20.2), Vector3(-10.0, 0.14, 0.0), trim_m)
	_add_box(pad, "TrimE", Vector3(0.24, 0.22, 20.2), Vector3(10.0, 0.14, 0.0), trim_m)
	# Glowing H-mark
	_add_box(pad, "HLeft", Vector3(0.8, 0.06, 7.6), Vector3(-2.6, 0.05, 0.0), gold_m)
	_add_box(pad, "HRight", Vector3(0.8, 0.06, 7.6), Vector3(2.6, 0.05, 0.0), gold_m)
	_add_box(pad, "HBar", Vector3(5.6, 0.06, 0.8), Vector3(0.0, 0.05, 0.0), gold_m)
	var lbl := Label3D.new()
	lbl.text = "SKYLINE ROOFTOP HELIPAD & SKY-GARAGE\nPRESS [=] FOR SAUCER / SPACE TO BASE-JUMP!"
	lbl.font_size = 36
	lbl.outline_size = 10
	lbl.modulate = Color(0.20, 0.96, 1.0)
	lbl.position = Vector3(0.0, 4.0, -7.5)
	lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	pad.add_child(lbl)
	return pad


func build_rival_racer(parent: Node3D, idx: int, accent: Color) -> Node3D:
	var car := Node3D.new()
	car.name = "AIRivalRacer_%02d" % idx
	parent.add_child(car)
	var paint := _mat(accent, 0.20, 0.65)
	var dark := _mat(Color(0.08, 0.10, 0.14), 0.18, 0.72)
	var glow := _emissive(accent, 4.2)
	var head := _emissive(Color(1.0, 0.98, 0.88), 3.6)

	_add_box(car, "Body", Vector3(2.05, 0.72, 4.55), Vector3(0.0, 0.56, 0.0), paint)
	_add_box(car, "Cabin", Vector3(1.68, 0.56, 2.0), Vector3(0.0, 1.12, -0.15), dark)
	_add_box(car, "Spoiler", Vector3(1.95, 0.12, 0.40), Vector3(0.0, 1.12, -2.05), dark)
	_add_box(car, "Underglow", Vector3(1.85, 0.06, 3.8), Vector3(0.0, 0.14, 0.0), glow)
	_add_box(car, "Heads", Vector3(1.65, 0.16, 0.10), Vector3(0.0, 0.60, 2.30), head)
	var lbl := Label3D.new()
	lbl.text = "AI RIVAL #%d" % (idx + 1)
	lbl.font_size = 34
	lbl.outline_size = 8
	lbl.modulate = accent
	lbl.position = Vector3(0.0, 2.25, 0.0)
	lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	car.add_child(lbl)
	return car


func _add_solid_box(parent: Node3D, body: StaticBody3D, nm: String, sz: Vector3, pos: Vector3, mat: Material) -> void:
	_add_box(parent, nm, sz, pos, mat)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = sz
	cs.shape = bs
	cs.position = pos
	body.add_child(cs)


func _mat(col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	return m


func _emissive(col: Color, energy: float) -> StandardMaterial3D:
	var m := _mat(col, 0.2, 0.0)
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	return m


func _add_box(parent: Node3D, nm: String, sz: Vector3, pos: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.name = nm
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
