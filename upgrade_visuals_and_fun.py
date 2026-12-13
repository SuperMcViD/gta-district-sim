import re
from pathlib import Path

ROOT = Path.home() / "gta-district-sim"
(ROOT / "scripts/world").mkdir(parents=True, exist_ok=True)
(ROOT / "scripts/ui").mkdir(parents=True, exist_ok=True)

beautifier_gd = """extends Node3D

var _stunt_cd: float = 0.0
var _ramps: Array[Vector3] = []
var _water_mat: StandardMaterial3D = null
var _t: float = 0.0
var _cop: Node3D = null
var _cop_l: MeshInstance3D = null
var _cop_r: MeshInstance3D = null


func _ready() -> void:
	var w: Node3D = get_parent().get_parent() as Node3D
	if w == null:
		return
	_sky(w)
	_roads(w)
	_water(w)
	_skyline(w)
	_props(w)
	_ramps_setup(w)
	_vehicles(w)
	_cop_setup(w)


func _process(delta: float) -> void:
	_t += delta
	if _stunt_cd > 0.0:
		_stunt_cd -= delta
	if _water_mat != null:
		_water_mat.uv1_offset = Vector3(_t * 0.03, _t * 0.02, 0.0)
	_drive_fun()
	_cop_ai(delta)


func _tex_asphalt() -> ImageTexture:
	var img: Image = Image.create_empty(128, 128, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1337
	for y in range(128):
		for x in range(128):
			var c: float = clampf(0.14 + rng.randf_range(-0.04, 0.04), 0.06, 0.24)
			img.set_pixel(x, y, Color(c, c * 1.02, c * 1.08, 1.0))
	return ImageTexture.create_from_image(img)


func _tex_road() -> ImageTexture:
	var img: Image = Image.create_empty(128, 128, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	for y in range(128):
		for x in range(128):
			var b: float = clampf(0.11 + rng.randf_range(-0.03, 0.03), 0.06, 0.18)
			var col := Color(b, b, b * 1.05, 1.0)
			if x < 5 or x > 122:
				col = Color(0.86, 0.86, 0.88, 1.0)
			elif (x >= 60 and x <= 62) or (x >= 65 and x <= 67):
				col = Color(0.95, 0.74, 0.16, 1.0)
			elif ((x >= 30 and x <= 32) or (x >= 95 and x <= 97)) and (y / 16) % 2 == 0:
				col = Color(0.85, 0.85, 0.88, 1.0)
			img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)


func _tex_bldg(sd: int, base_c: Color, glow_c: Color) -> ImageTexture:
	var img: Image = Image.create_empty(64, 128, false, Image.FORMAT_RGBA8)
	for y in range(128):
		for x in range(64):
			var col: Color = base_c
			if (x % 8) >= 2 and (x % 8) <= 6 and (y % 10) >= 2 and (y % 10) <= 7:
				if (((x / 8) * 31 + (y / 10) * 17 + sd) % 11) < 5:
					col = glow_c.lerp(Color(1.0, 0.96, 0.86, 1.0), 0.35)
				else:
					col = base_c.darkened(0.45)
			img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)


func _tex_water() -> ImageTexture:
	var img: Image = Image.create_empty(64, 64, false, Image.FORMAT_RGBA8)
	for y in range(64):
		for x in range(64):
			var wv: float = sin(float(x) * 0.4 + cos(float(y) * 0.3) * 1.4) * 0.5 + 0.5
			img.set_pixel(x, y, Color(lerpf(0.03, 0.1, wv), lerpf(0.22, 0.44, wv), lerpf(0.38, 0.6, wv), 1.0))
	return ImageTexture.create_from_image(img)


func _mat(col: Color, rough: float = 0.6, metal: float = 0.0, emit: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = emit
	return m


func _sky(w: Node3D) -> void:
	var we: WorldEnvironment = w.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if we != null and we.environment != null:
		var env: Environment = we.environment
		var sm := ProceduralSkyMaterial.new()
		sm.sky_top_color = Color(0.09, 0.11, 0.28)
		sm.sky_horizon_color = Color(0.95, 0.44, 0.36)
		sm.ground_bottom_color = Color(0.08, 0.08, 0.14)
		sm.ground_horizon_color = Color(0.65, 0.32, 0.38)
		var sk := Sky.new()
		sk.sky_material = sm
		env.sky = sk
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.ambient_light_energy = 0.72
		env.glow_enabled = true
		env.glow_intensity = 0.75
		env.glow_bloom = 0.24
		env.fog_enabled = true
		env.fog_light_color = Color(0.76, 0.42, 0.46)
		env.fog_density = 0.0018
	var sun: DirectionalLight3D = w.get_node_or_null("DirectionalLight3D") as DirectionalLight3D
	if sun != null:
		sun.light_color = Color(1.0, 0.78, 0.58)
		sun.light_energy = 1.65


func _roads(w: Node3D) -> void:
	var d: Node3D = w.get_node_or_null("District") as Node3D
	if d == null:
		return
	var gm: MeshInstance3D = d.get_node_or_null("Ground/MeshInstance3D") as MeshInstance3D
	if gm != null:
		var m := StandardMaterial3D.new()
		m.albedo_texture = _tex_asphalt()
		m.uv1_scale = Vector3(64, 64, 1)
		m.roughness = 0.88
		gm.set_surface_override_material(0, m)
	var rtex: ImageTexture = _tex_road()
	var rns := StandardMaterial3D.new()
	rns.albedo_texture = rtex
	rns.uv1_scale = Vector3(1, 32, 1)
	rns.roughness = 0.75
	var ns: MeshInstance3D = d.get_node_or_null("RoadNorthSouth") as MeshInstance3D
	if ns != null:
		ns.set_surface_override_material(0, rns)
	var ew: MeshInstance3D = d.get_node_or_null("RoadEastWest") as MeshInstance3D
	if ew != null:
		var rew := StandardMaterial3D.new()
		rew.albedo_texture = rtex
		rew.uv1_scale = Vector3(22, 1, 1)
		rew.roughness = 0.75
		ew.set_surface_override_material(0, rew)
	for xo in [-68.0, 68.0]:
		var av := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(14, 0.09, 440)
		av.mesh = bm
		av.position = Vector3(xo, 0.05, 20)
		av.set_surface_override_material(0, rns)
		d.add_child(av)


func _water(w: Node3D) -> void:
	var d: Node3D = w.get_node_or_null("District") as Node3D
	if d == null:
		return
	var wt: MeshInstance3D = d.get_node_or_null("IronBayWater") as MeshInstance3D
	if wt != null:
		_water_mat = StandardMaterial3D.new()
		_water_mat.albedo_texture = _tex_water()
		_water_mat.uv1_scale = Vector3(24, 48, 1)
		_water_mat.metallic = 0.35
		_water_mat.roughness = 0.14
		wt.set_surface_override_material(0, _water_mat)
	var sw := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(12, 0.6, 560)
	sw.mesh = sm
	sw.position = Vector3(-112, 0.25, 40)
	sw.set_surface_override_material(0, _mat(Color(0.68, 0.62, 0.56), 0.8))
	d.add_child(sw)


func _skyline(w: Node3D) -> void:
	var h := Node3D.new()
	h.name = "IronBaySkyline"
	w.add_child(h)
	var pals: Array[Array] = [
		[Color(0.18, 0.22, 0.30), Color(0.25, 0.85, 1.0)],
		[Color(0.24, 0.20, 0.28), Color(1.0, 0.42, 0.78)],
		[Color(0.26, 0.24, 0.22), Color(1.0, 0.80, 0.42)],
		[Color(0.15, 0.24, 0.28), Color(0.32, 1.0, 0.72)],
	]
	var specs: Array[Array] = [
		[32, -40, 24, 38, 24, 0, "IRON BAY TOWER"],
		[36, 58, 26, 46, 24, 1, "PALMS HOTEL"],
		[36, 124, 22, 30, 22, 2, "HARBOR PLAZA"],
		[-36, -52, 22, 26, 20, 3, "BAYVIEW LOFTS"],
		[-38, 92, 24, 14, 22, 1, "NEON DOCK"],
		[54, -48, 22, 18, 20, 0, "THE VAULT"],
		[-96, 42, 18, 10, 18, 3, "BAYSIDE TIKI"],
		[68, 76, 24, 16, 22, 2, "IRON ROOM"],
		[98, -24, 28, 52, 26, 0, "CROWN CENTER"],
		[98, 44, 24, 36, 24, 1, "OCEANIC SUITES"],
		[-36, 18, 20, 22, 20, 2, "MARINA ARCADE"],
		[34, -104, 24, 32, 22, 3, "PIER EXCHANGE"],
	]
	for i in range(specs.size()):
		var s: Array = specs[i]
		var pal: Array = pals[int(s[5]) % pals.size()]
		var base_col: Color = pal[0] as Color
		var glow_col: Color = pal[1] as Color
		var sb := StaticBody3D.new()
		sb.position = Vector3(float(s[0]), float(s[3]) * 0.5, float(s[1]))
		h.add_child(sb)
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = Vector3(float(s[2]), float(s[3]), float(s[4]))
		cs.shape = sh
		sb.add_child(cs)
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = sh.size
		mi.mesh = bm
		var mat := StandardMaterial3D.new()
		var tx: ImageTexture = _tex_bldg(100 + i * 19, base_col, glow_col)
		mat.albedo_texture = tx
		mat.emission_enabled = true
		mat.emission_texture = tx
		mat.emission_energy_multiplier = 0.58
		mat.uv1_scale = Vector3(maxf(1.0, float(s[2]) / 14.0), maxf(1.0, float(s[3]) / 18.0), 1.0)
		mat.roughness = 0.45
		mi.set_surface_override_material(0, mat)
		sb.add_child(mi)
		var st := MeshInstance3D.new()
		var sm := BoxMesh.new()
		sm.size = Vector3(float(s[2]) + 0.5, 0.7, float(s[4]) + 0.5)
		st.mesh = sm
		st.position = Vector3(0, float(s[3]) * 0.5 - 0.5, 0)
		st.set_surface_override_material(0, _mat(glow_col, 0.3, 0.0, 2.4))
		sb.add_child(st)
		var lb := Label3D.new()
		lb.text = str(s[6])
		lb.font_size = 96
		lb.pixel_size = 0.03
		lb.modulate = glow_col
		lb.position = Vector3(0, float(s[3]) * 0.5 + 2.4, 0)
		lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sb.add_child(lb)


func _props(w: Node3D) -> void:
	var p := Node3D.new()
	p.name = "StreetProps"
	w.add_child(p)
	var tm := _mat(Color(0.42, 0.30, 0.20), 0.9)
	var lm := _mat(Color(0.14, 0.52, 0.24), 0.7)
	var pm := _mat(Color(0.22, 0.24, 0.28), 0.5, 0.4)
	var bm := _mat(Color(1.0, 0.82, 0.48), 0.2, 0.0, 2.8)
	var tr_m := CylinderMesh.new()
	tr_m.top_radius = 0.16
	tr_m.bottom_radius = 0.28
	tr_m.height = 7.2
	var fr_m := BoxMesh.new()
	fr_m.size = Vector3(3.8, 0.15, 0.85)
	var pl_m := CylinderMesh.new()
	pl_m.top_radius = 0.09
	pl_m.bottom_radius = 0.12
	pl_m.height = 6.5
	var bl_m := SphereMesh.new()
	bl_m.radius = 0.32
	for i in range(18):
		var z: float = -130.0 + float(i) * 18.0
		for sx in [-11.5, 11.5]:
			var palm := Node3D.new()
			palm.position = Vector3(sx, 0, z)
			p.add_child(palm)
			var tr := MeshInstance3D.new()
			tr.mesh = tr_m
			tr.position = Vector3(0, 3.6, 0)
			tr.set_surface_override_material(0, tm)
			palm.add_child(tr)
			for a in range(5):
				var fr := MeshInstance3D.new()
				fr.mesh = fr_m
				fr.position = Vector3(0, 7.1, 0)
				fr.rotation = Vector3(0.22, float(a) * (TAU / 5.0), 0.18)
				fr.set_surface_override_material(0, lm)
				palm.add_child(fr)
		if i % 2 == 0:
			var lp := Node3D.new()
			lp.position = Vector3(-9.2, 0, z + 6.0)
			p.add_child(lp)
			var pl := MeshInstance3D.new()
			pl.mesh = pl_m
			pl.position = Vector3(0, 3.25, 0)
			pl.set_surface_override_material(0, pm)
			lp.add_child(pl)
			var bl := MeshInstance3D.new()
			bl.mesh = bl_m
			bl.position = Vector3(0.8, 6.4, 0)
			bl.set_surface_override_material(0, bm)
			lp.add_child(bl)


func _ramps_setup(w: Node3D) -> void:
	var h := Node3D.new()
	h.name = "StuntRamps"
	w.add_child(h)
	var rm := _mat(Color(1.0, 0.56, 0.12), 0.4, 0.1, 0.7)
	for pos in [Vector3(0, 0.4, 38), Vector3(0, 0.4, -36), Vector3(-68, 0.4, 110)]:
		_ramps.append(pos)
		var b := StaticBody3D.new()
		b.position = pos
		b.rotation_degrees = Vector3(-16, 0, 0)
		h.add_child(b)
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = Vector3(6, 0.6, 10)
		cs.shape = sh
		b.add_child(cs)
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = sh.size
		mi.mesh = bm
		mi.set_surface_override_material(0, rm)
		b.add_child(mi)


func _vehicles(w: Node3D) -> void:
	var vr: Node3D = w.get_node_or_null("VehiclesRoot") as Node3D
	if vr == null:
		return
	var s: Node3D = vr.get_node_or_null("SedanSport01") as Node3D
	if s != null:
		_dress_car(s, Color(0.92, 0.12, 0.24), Color(0.10, 0.92, 1.0), false)
	var pk: Node3D = vr.get_node_or_null("PickupUtility01") as Node3D
	if pk != null:
		_dress_car(pk, Color(0.12, 0.48, 0.95), Color(1.0, 0.68, 0.12), true)


func _dress_car(v: Node3D, paint: Color, neon: Color, pickup: bool) -> void:
	var bm := _mat(paint, 0.22, 0.72)
	var gm := _mat(Color(0.08, 0.12, 0.18), 0.1, 0.85)
	var hm := _mat(Color(1.0, 0.96, 0.82), 0.2, 0.0, 3.0)
	var tm := _mat(Color(1.0, 0.08, 0.1), 0.2, 0.0, 2.8)
	var nm := _mat(neon, 0.2, 0.0, 2.4)
	var trm := _mat(Color(0.08, 0.08, 0.10), 0.85)
	var ch: MeshInstance3D = v.get_node_or_null("ChassisMesh") as MeshInstance3D
	if ch != null:
		ch.set_surface_override_material(0, bm)
	var cab := MeshInstance3D.new()
	var cm := BoxMesh.new()
	cm.size = Vector3(1.9, 0.82, 1.75) if pickup else Vector3(1.75, 0.68, 2.05)
	cab.mesh = cm
	cab.position = Vector3(0, 1.52, 0.35 if pickup else -0.25)
	cab.set_surface_override_material(0, gm)
	v.add_child(cab)
	if not pickup:
		var sp := MeshInstance3D.new()
		var spm := BoxMesh.new()
		spm.size = Vector3(1.9, 0.1, 0.38)
		sp.mesh = spm
		sp.position = Vector3(0, 1.55, -2.02)
		sp.set_surface_override_material(0, bm)
		v.add_child(sp)
	var ug := MeshInstance3D.new()
	var ugm := BoxMesh.new()
	ugm.size = Vector3(1.8, 0.08, 3.8)
	ug.mesh = ugm
	ug.position = Vector3(0, 0.24, 0)
	ug.set_surface_override_material(0, nm)
	v.add_child(ug)
	var lm := BoxMesh.new()
	lm.size = Vector3(0.45, 0.2, 0.12)
	var fz: float = 2.52 if pickup else 2.22
	var bz: float = -fz
	for sx in [-0.66, 0.66]:
		var hl := MeshInstance3D.new()
		hl.mesh = lm
		hl.position = Vector3(sx, 0.86, fz)
		hl.set_surface_override_material(0, hm)
		v.add_child(hl)
		var tl := MeshInstance3D.new()
		tl.mesh = lm
		tl.position = Vector3(sx, 0.88, bz)
		tl.set_surface_override_material(0, tm)
		v.add_child(tl)
	var wm_mesh := CylinderMesh.new()
	wm_mesh.top_radius = 0.38
	wm_mesh.bottom_radius = 0.38
	wm_mesh.height = 0.28
	for wn in ["WheelFL", "WheelFR", "WheelRL", "WheelRR"]:
		var wh: Node3D = v.get_node_or_null(wn) as Node3D
		if wh != null:
			var wm := MeshInstance3D.new()
			wm.mesh = wm_mesh
			wm.rotation_degrees = Vector3(0, 0, 90)
			wm.set_surface_override_material(0, trm)
			wh.add_child(wm)


func _cop_setup(w: Node3D) -> void:
	_cop = Node3D.new()
	_cop.name = "IronBayCruiser"
	_cop.position = Vector3(-16, 0.7, -45)
	w.add_child(_cop)
	var b := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(2.0, 1.1, 4.5)
	b.mesh = bm
	b.set_surface_override_material(0, _mat(Color(0.10, 0.12, 0.16), 0.35, 0.5))
	_cop.add_child(b)
	var lm := BoxMesh.new()
	lm.size = Vector3(0.65, 0.22, 0.3)
	_cop_l = MeshInstance3D.new()
	_cop_l.mesh = lm
	_cop_l.position = Vector3(-0.36, 0.72, 0)
	_cop.add_child(_cop_l)
	_cop_r = MeshInstance3D.new()
	_cop_r.mesh = lm
	_cop_r.position = Vector3(0.36, 0.72, 0)
	_cop.add_child(_cop_r)


func _drive_fun() -> void:
	var v: Node3D = get_tree().get_first_node_in_group("player_vehicle") as Node3D
	if v == null or not (v is RigidBody3D):
		return
	var rb: RigidBody3D = v as RigidBody3D
	if InputMap.has_action("sprint") and Input.is_action_pressed("sprint"):
		rb.apply_central_force(rb.global_transform.basis.z.normalized() * 24000.0)
	if _stunt_cd <= 0.0 and rb.linear_velocity.length() > 11.0:
		for rp in _ramps:
			if rb.global_position.distance_to(rp) < 7.5:
				_stunt_cd = 4.0
				rb.apply_central_impulse(Vector3(0, 7200, 0))
				var sm: Node = get_node_or_null("/root/SaveManager")
				if sm != null:
					sm.call("add_cash", 250)
				var eb: Node = get_node_or_null("/root/EventBus")
				if eb != null:
					eb.call("notify", "STUNT JUMP BONUS +$250", 3.0)
				break


func _cop_ai(delta: float) -> void:
	if _cop == null:
		return
	var fl: bool = int(_t * 6.0) % 2 == 0
	if _cop_l != null:
		_cop_l.set_surface_override_material(0, _mat(Color(1, 0.08, 0.08), 0.2, 0.0, 4.0 if fl else 0.4))
	if _cop_r != null:
		_cop_r.set_surface_override_material(0, _mat(Color(0.1, 0.4, 1), 0.2, 0.0, 0.4 if fl else 4.0))
	var wc: Node = get_tree().get_first_node_in_group("wanted_controller")
	var wl: int = int(wc.get("wanted_level")) if wc != null else 0
	var tgt: Node3D = get_tree().get_first_node_in_group("player_vehicle") as Node3D
	if tgt == null:
		tgt = get_tree().get_first_node_in_group("player") as Node3D
	if wl > 0 and tgt != null:
		var d: Vector3 = tgt.global_position - _cop.global_position
		d.y = 0.0
		if d.length() > 7.5:
			var dir: Vector3 = d.normalized()
			_cop.global_position += dir * (16.0 + float(wl) * 2.5) * delta
			if dir.length_squared() > 0.001:
				_cop.look_at(_cop.global_position - dir, Vector3.UP)
"""

empire_gd = """extends CanvasLayer

var _panel: PanelContainer = null
var _box: VBoxContainer = null
var _stat: Label = null
var _open: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	var hint := Label.new()
	hint.text = "[TAB] Clubs & Crew Menu  |  [SHIFT] Car Nitro  |  [K] Police Chase  |  [C] Clear Wanted  |  [F/E] Enter/Exit Car"
	hint.position = Vector2(20, 112)
	hint.add_theme_font_size_override("font_size", 15)
	hint.modulate = Color(1.0, 0.88, 0.45)
	root.add_child(hint)

	_panel = PanelContainer.new()
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.custom_minimum_size = Vector2(640, 460)
	_panel.position = Vector2(-320, -230)
	_panel.visible = false
	root.add_child(_panel)

	var mg := MarginContainer.new()
	mg.add_theme_constant_override("margin_left", 16)
	mg.add_theme_constant_override("margin_right", 16)
	mg.add_theme_constant_override("margin_top", 14)
	mg.add_theme_constant_override("margin_bottom", 14)
	_panel.add_child(mg)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	mg.add_child(vb)

	var ttl := Label.new()
	ttl.text = "IRON BAY EMPIRE — CLUBS, SAFES & CREW (TAB to close)"
	ttl.add_theme_font_size_override("font_size", 20)
	vb.add_child(ttl)

	_stat = Label.new()
	vb.add_child(_stat)

	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(sc)

	_box = VBoxContainer.new()
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_box.add_theme_constant_override("separation", 8)
	sc.add_child(_box)

	var ft := HBoxContainer.new()
	ft.add_theme_constant_override("separation", 10)
	vb.add_child(ft)

	var b1 := Button.new()
	b1.text = "Advance Day (+Safe Income)"
	b1.pressed.connect(func():
		var sm: Node = get_node_or_null("/root/SaveManager")
		if sm != null:
			sm.call("advance_day")
		_refresh()
	)
	ft.add_child(b1)

	var b2 := Button.new()
	b2.text = "Street Job (+$1500)"
	b2.pressed.connect(func():
		var sm: Node = get_node_or_null("/root/SaveManager")
		if sm != null:
			sm.call("add_cash", 1500)
		_refresh()
	)
	ft.add_child(b2)

	var b3 := Button.new()
	b3.text = "Close"
	b3.pressed.connect(_toggle)
	ft.add_child(b3)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var kc: int = (event as InputEventKey).physical_keycode
		if kc == KEY_TAB:
			_toggle()
			get_viewport().set_input_as_handled()
		elif kc == KEY_K:
			var wc: Node = get_tree().get_first_node_in_group("wanted_controller")
			if wc != null:
				wc.call("add_heat", 120.0)
				var eb: Node = get_node_or_null("/root/EventBus")
				if eb != null:
					eb.call("notify", "POLICE CHASE STARTED - Press C to clear wanted", 3.5)
		elif kc == KEY_C:
			var wc2: Node = get_tree().get_first_node_in_group("wanted_controller")
			if wc2 != null:
				wc2.call("clear_wanted")


func _toggle() -> void:
	_open = not _open
	_panel.visible = _open
	if _open:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		_refresh()


func _refresh() -> void:
	for c in _box.get_children():
		c.queue_free()
	var sm: Node = get_node_or_null("/root/SaveManager")
	var reg: Node = get_node_or_null("/root/ModuleRegistry")
	var cash: int = int(sm.call("get_cash")) if sm != null else 0
	var day: int = int(sm.call("get_day")) if sm != null else 1
	_stat.text = "Cash: $%d  |  Day %d  |  Buy clubs, collect safes, upgrade tiers & hire crew." % [cash, day]
	if reg == null:
		return
	var nl: Node = reg.call("get_module", "nightlife_empire") as Node
	if nl != null:
		var venues: Dictionary = nl.get("venues") as Dictionary
		for vid in venues.keys():
			var v: Dictionary = venues[vid]
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 8)
			_box.add_child(row)
			var lb := Label.new()
			lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var own: bool = bool(v["owned"])
			lb.text = ("%s (T%d) Safe: $%d (%d/3d)" % [str(v["name"]), int(v["tier"]), int(v["safe_cash"]), int(v["uncollected_days"])]) if own else ("%s (%s) — $%d" % [str(v["name"]), str(v["district"]), int(v["cost"])])
			row.add_child(lb)
			var k: String = str(vid)
			if not own:
				var bb := Button.new()
				bb.text = "Buy"
				bb.pressed.connect(func():
					nl.call("purchase_venue", k)
					_refresh()
				)
				row.add_child(bb)
			else:
				var cb := Button.new()
				cb.text = "Collect"
				cb.pressed.connect(func():
					nl.call("collect_safe", k)
					_refresh()
				)
				row.add_child(cb)
				var ub := Button.new()
				ub.text = "Upgrade"
				ub.pressed.connect(func():
					nl.call("upgrade_venue", k)
					_refresh()
				)
				row.add_child(ub)
				var jb := Button.new()
				jb.text = "Book DJ"
				jb.pressed.connect(func():
					nl.call("run_venue_job", k, "book_dj")
					_refresh()
				)
				row.add_child(jb)
	var cr: Node = reg.call("get_module", "nightlife_crew") as Node
	if cr != null:
		var ros: Dictionary = cr.get("roster") as Dictionary
		for cid in ros.keys():
			var m: Dictionary = ros[cid]
			var r2 := HBoxContainer.new()
			_box.add_child(r2)
			var l2 := Label.new()
			l2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			l2.text = "Crew: %s (%s) — %s" % [str(m["name"]), str(m["role"]), "HIRED" if bool(m["hired"]) else "$%d" % int(m["hire_cost"])]
			r2.add_child(l2)
			if not bool(m["hired"]):
				var ck: String = str(cid)
				var hb := Button.new()
				hb.text = "Hire"
				hb.pressed.connect(func():
					cr.call("hire_member", ck)
					_refresh()
				)
				r2.add_child(hb)
"""

(ROOT / "scripts/world/iron_bay_beautifier.gd").write_text(beautifier_gd.lstrip("\n"), encoding="utf-8")
(ROOT / "scripts/ui/empire_menu.gd").write_text(empire_gd.lstrip("\n"), encoding="utf-8")
print("[WRITE] scripts/world/iron_bay_beautifier.gd")
print("[WRITE] scripts/ui/empire_menu.gd")

sp = ROOT / "scenes/main/vertical_slice_world.tscn"
scn = sp.read_text(encoding="utf-8")
if 'id="8_beautifier"' not in scn:
    scn = scn.replace(
        'id="7_gsm"]',
        'id="7_gsm"]\n[ext_resource type="Script" path="res://scripts/world/iron_bay_beautifier.gd" id="8_beautifier"]\n[ext_resource type="Script" path="res://scripts/ui/empire_menu.gd" id="9_empire"]',
    )
if 'name="WorldBeautifier"' not in scn:
    scn = scn.replace(
        '[node name="WantedController" type="Node" parent="Systems"]',
        '[node name="WorldBeautifier" type="Node3D" parent="Systems"]\nscript = ExtResource("8_beautifier")\n\n[node name="WantedController" type="Node" parent="Systems"]',
    )
if 'name="EmpireMenu"' not in scn:
    scn = scn.rstrip() + '\n\n[node name="EmpireMenu" type="CanvasLayer" parent="UI"]\nscript = ExtResource("9_empire")\n'
steps = len(re.findall(r"^\[ext_resource ", scn, re.M)) + len(re.findall(r"^\[sub_resource ", scn, re.M)) + 1
scn = re.sub(r"load_steps=\d+", f"load_steps={steps}", scn, count=1)
sp.write_text(scn, encoding="utf-8")
print("[PATCH] Wired WorldBeautifier and EmpireMenu into vertical_slice_world.tscn")
