# res://modules/hero_look/hero_look_module.gd
## Iron Bay — Hero Character Visual Upgrade v1.1 (toggleable with F6).
## Replaces the fallback capsule mannequin inside IronBayHeroVisual with an athletic,
## sculpted Miami-noir protagonist (tapered bomber jacket, collar/lapels, sculpted head,
## swept hair, reflective aviators, belt, tapered jeans, two-tone sneakers) and mounts
## Arsenal's weapon cleanly in the true right hand (-X when facing +Z) pointing forward.
## Yields automatically if a rigged .glb is dropped into res://assets/models/characters/.
extends "res://scripts/core/activity_module.gd"

const VERSION: String = "1.2"
const CFG_PATH: String = "user://hero_look.cfg"

var _enabled: bool = true
var _bound: bool = false
var _bind_root: Node = null
var _player: CharacterBody3D = null
var _orig_hero: Node3D = null
var _new_hero: Node3D = null
var _weapon_mount: Node3D = null
var _hand_gun: Node3D = null
var _arsenal: Node = null
var _arsenal_gun: MeshInstance3D = null
var _orig_arsenal_gun_scale: Vector3 = Vector3.ONE

var _idle_t: float = 0.0
var _aim_blend: float = 0.0
var _recheck_t: float = 0.0


func _init() -> void:
	module_id = "hero_look"
	display_name = "Hero Look"
	version = VERSION


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_cfg()
	print("HeroLook v%s: module loaded (enabled=%s, toggle F6)" % [VERSION, str(_enabled)])


func register_world_nodes(root):
	_bind_root = root
	call_deferred("_bind_deferred")


func load_state(_data):
	pass


func save_state() -> Dictionary:
	return {"enabled": _enabled}


func set_hero_look_enabled(on: bool) -> void:
	_enabled = on
	_save_cfg()
	_apply_visibility()
	print("HeroLook v%s: %s" % [VERSION, "ON" if _enabled else "OFF (original capsule)"])


func _unhandled_input(event: InputEvent) -> void:
	if not _bound or not (event is InputEventKey):
		return
	var k: InputEventKey = event as InputEventKey
	if not k.pressed or k.echo or k.keycode != KEY_F6:
		return
	get_viewport().set_input_as_handled()
	set_hero_look_enabled(not _enabled)
	_toast("Hero Look: %s" % ("ON" if _enabled else "OFF"))


func _bind_deferred() -> void:
	if _bound:
		return
	var root: Node = _bind_root if is_instance_valid(_bind_root) else get_tree().current_scene
	if root == null:
		return
	_bound = true
	_recheck_t = 0.0
	_try_upgrade_player()


func _process(delta: float) -> void:
	if not _bound:
		return
	if not is_instance_valid(_new_hero):
		_recheck_t += delta
		if _recheck_t >= 0.4:
			_recheck_t = 0.0
			_try_upgrade_player()
		return
	_sync_hero_pose_and_weapon(delta)


func _try_upgrade_player() -> void:
	if not is_inside_tree():
		return
	var p: Node = get_tree().get_first_node_in_group("player")
	if p == null and get_tree().current_scene != null:
		p = get_tree().current_scene.find_child("Player", true, false)
	if not (p is CharacterBody3D):
		return
	_player = p as CharacterBody3D

	var existing: Node3D = _player.get_node_or_null("IronBayHeroVisual") as Node3D
	if existing == null:
		return

	if _has_rigged_skeleton(existing):
		print("HeroLook v%s: rigged character GLB detected; yielding to GLB" % VERSION)
		return

	_orig_hero = existing
	_orig_hero.name = "IronBayHeroVisual_Orig"
	_orig_hero.visible = false

	_new_hero = _build_stylized_hero()
	_new_hero.name = "IronBayHeroVisual"
	_new_hero.rotation = _orig_hero.rotation
	_player.add_child(_new_hero)

	_find_arsenal_gun()
	_apply_visibility()
	print("HeroLook v%s: upgraded player protagonist + right-hand weapon mount" % VERSION)


func _apply_visibility() -> void:
	if not is_instance_valid(_player):
		return
	var in_veh: bool = ("in_vehicle" in _player) and bool(_player.get("in_vehicle"))
	if is_instance_valid(_new_hero) and is_instance_valid(_orig_hero):
		if _enabled:
			_new_hero.name = "IronBayHeroVisual"
			_orig_hero.name = "IronBayHeroVisual_Orig"
			_new_hero.visible = not in_veh
			_orig_hero.visible = false
		else:
			_new_hero.name = "IronBayHeroVisual_Upgraded"
			_orig_hero.name = "IronBayHeroVisual"
			_new_hero.visible = false
			_orig_hero.visible = not in_veh
			if is_instance_valid(_arsenal_gun):
				_arsenal_gun.scale = _orig_arsenal_gun_scale


func _sync_hero_pose_and_weapon(delta: float) -> void:
	if not _enabled or not is_instance_valid(_player) or not is_instance_valid(_new_hero):
		return
	var in_veh: bool = ("in_vehicle" in _player) and bool(_player.get("in_vehicle"))
	var fps_hidden: bool = _player.has_meta("fps_hide_hero") and bool(_player.get_meta("fps_hide_hero"))
	if in_veh or fps_hidden:
		_new_hero.visible = false
		return
	_new_hero.visible = true

	if not is_instance_valid(_arsenal_gun):
		_find_arsenal_gun()

	var weapon_drawn: bool = false
	if is_instance_valid(_arsenal_gun):
		weapon_drawn = _arsenal_gun.visible
		_arsenal_gun.scale = Vector3(0.0001, 0.0001, 0.0001) if weapon_drawn else _orig_arsenal_gun_scale

	if is_instance_valid(_hand_gun):
		_hand_gun.visible = weapon_drawn

	_idle_t += delta
	var hspeed: float = Vector2(_player.velocity.x, _player.velocity.z).length()
	var move_ratio: float = clampf(hspeed / 7.5, 0.0, 1.25)
	var leg_l: Node3D = _new_hero.get_node_or_null("LegL") as Node3D
	var leg_r: Node3D = _new_hero.get_node_or_null("LegR") as Node3D
	var leg_l_rot: float = leg_l.rotation.x if leg_l != null else 0.0
	var leg_r_rot: float = leg_r.rotation.x if leg_r != null else 0.0

	# Natural human knee flexion (+X rotation folds shin backward toward -Z in +Z-forward space)
	if leg_l != null:
		var knee_l: Node3D = leg_l.get_node_or_null("KneePivot") as Node3D
		if knee_l != null:
			var bend_l: float = clampf(maxf(0.0, leg_l_rot) * 1.15 + move_ratio * 0.16, 0.04, 0.92) if hspeed > 0.25 else 0.04
			knee_l.rotation.x = lerpf(knee_l.rotation.x, bend_l, clampf(delta * 14.0, 0.0, 1.0))
	if leg_r != null:
		var knee_r: Node3D = leg_r.get_node_or_null("KneePivot") as Node3D
		if knee_r != null:
			var bend_r: float = clampf(maxf(0.0, leg_r_rot) * 1.15 + move_ratio * 0.16, 0.04, 0.92) if hspeed > 0.25 else 0.04
			knee_r.rotation.x = lerpf(knee_r.rotation.x, bend_r, clampf(delta * 14.0, 0.0, 1.0))

	var torso: Node3D = _new_hero.get_node_or_null("UpperBody") as Node3D
	if torso != null:
		var breath: float = sin(_idle_t * 2.1) * 0.005
		var stride_bob: float = absf(leg_l_rot) * 0.038 * clampf(move_ratio, 0.0, 1.0)
		torso.position.y = 0.93 + breath - stride_bob * 0.35
		torso.rotation.x = lerpf(torso.rotation.x, clampf(hspeed * 0.015, 0.0, 0.14), clampf(delta * 8.0, 0.0, 1.0))
		torso.rotation.y = lerpf(torso.rotation.y, clampf(-leg_l_rot * 0.20, -0.14, 0.14), clampf(delta * 10.0, 0.0, 1.0))

	var target_aim: float = 1.0 if weapon_drawn else 0.0
	_aim_blend = lerpf(_aim_blend, target_aim, clampf(delta * 10.0, 0.0, 1.0))

	var arm_r: Node3D = _new_hero.get_node_or_null("ArmR") as Node3D
	if arm_r != null:
		var elbow_r: Node3D = arm_r.get_node_or_null("ForearmPivot") as Node3D
		if _aim_blend > 0.02:
			# Relaxed tactical ready pose: shoulder -36 deg, elbow -48 deg -> forearm aims cleanly forward (+Z)
			arm_r.rotation.x = lerpf(arm_r.rotation.x, deg_to_rad(-36.0), _aim_blend)
			arm_r.rotation.y = lerpf(arm_r.rotation.y, deg_to_rad(6.0), _aim_blend)
			arm_r.rotation.z = lerpf(arm_r.rotation.z, deg_to_rad(-4.5), _aim_blend)
			if elbow_r != null:
				elbow_r.rotation.x = lerpf(deg_to_rad(-14.0), deg_to_rad(-48.0), _aim_blend)
		else:
			arm_r.rotation.y = lerpf(arm_r.rotation.y, 0.0, clampf(delta * 8.0, 0.0, 1.0))
			arm_r.rotation.z = lerpf(arm_r.rotation.z, deg_to_rad(-3.8), clampf(delta * 8.0, 0.0, 1.0))
			if elbow_r != null:
				var r_bend: float = deg_to_rad(-12.0 - clampf(maxf(0.0, -arm_r.rotation.x) * 32.0 + hspeed * 2.2, 0.0, 34.0))
				elbow_r.rotation.x = lerpf(elbow_r.rotation.x, r_bend, clampf(delta * 10.0, 0.0, 1.0))

	var arm_l: Node3D = _new_hero.get_node_or_null("ArmL") as Node3D
	if arm_l != null:
		arm_l.rotation.z = lerpf(arm_l.rotation.z, deg_to_rad(3.8), clampf(delta * 8.0, 0.0, 1.0))
		var elbow_l: Node3D = arm_l.get_node_or_null("ForearmPivot") as Node3D
		if elbow_l != null:
			var want_bend: float = deg_to_rad(-12.0 - clampf(maxf(0.0, -arm_l.rotation.x) * 32.0 + hspeed * 2.2, 0.0, 34.0))
			elbow_l.rotation.x = lerpf(elbow_l.rotation.x, want_bend, clampf(delta * 10.0, 0.0, 1.0))


func _build_stylized_hero() -> Node3D:
	## Realistic 7.5-head athletic GTA protagonist with PBR skin rim/scatter warmth, micro-grain
	## leather/denim textures, sculpted facial bone structure, and articulated KneePivot/ForearmPivot.
	## Facing +Z: Character RIGHT is -X, Character LEFT is +X.
	var root := Node3D.new()

	var grain_norm: Texture2D = null
	var norm_path := "res://assets/textures/concrete_pavement_02/concrete_pavement_02_nor_gl_2k.jpg"
	if ResourceLoader.exists(norm_path):
		grain_norm = load(norm_path) as Texture2D

	var skin := _mat(Color(0.73, 0.53, 0.41), 0.48, 0.0)
	skin.rim_enabled = true
	skin.rim = 0.26
	skin.rim_tint = 0.65

	var stubble := _mat(Color(0.36, 0.26, 0.20), 0.72, 0.0)
	var hair := _mat(Color(0.065, 0.05, 0.042), 0.64, 0.06)
	var eye_white := _mat(Color(0.92, 0.91, 0.89), 0.25, 0.0)
	var eye_iris := _mat(Color(0.11, 0.08, 0.06), 0.12, 0.10)

	var jacket := _mat(Color(0.085, 0.095, 0.115), 0.38, 0.10)
	jacket.clearcoat_enabled = true
	jacket.clearcoat = 0.28
	jacket.clearcoat_roughness = 0.34
	if grain_norm != null:
		jacket.normal_enabled = true
		jacket.normal_texture = grain_norm
		jacket.normal_scale = 0.16
		jacket.uv1_triplanar = true
		jacket.uv1_scale = Vector3(16.0, 16.0, 16.0)

	var jacket_trim := _mat(Color(0.045, 0.05, 0.062), 0.54, 0.12)
	var tee := _mat(Color(0.19, 0.21, 0.24), 0.84, 0.0)
	var pants := _mat(Color(0.10, 0.135, 0.20), 0.78, 0.02)
	if grain_norm != null:
		pants.normal_enabled = true
		pants.normal_texture = grain_norm
		pants.normal_scale = 0.14
		pants.uv1_triplanar = true
		pants.uv1_scale = Vector3(22.0, 22.0, 22.0)

	var belt_mat := _mat(Color(0.11, 0.08, 0.06), 0.40, 0.08)
	var metal_steel := _mat(Color(0.72, 0.74, 0.78), 0.20, 0.92)
	var shade_lens := _mat(Color(0.02, 0.025, 0.035), 0.05, 0.88)
	shade_lens.clearcoat_enabled = true
	shade_lens.clearcoat = 1.0
	shade_lens.clearcoat_roughness = 0.03
	var shoe_upper := _mat(Color(0.09, 0.095, 0.11), 0.44, 0.08)
	var shoe_sole := _mat(Color(0.20, 0.21, 0.23), 0.68, 0.0)

	# Rounded Anatomical Pelvis, Glutes & Leather Belt
	_add_mesh(root, "Pelvis", _capsule(0.158, 0.34), Vector3(0.0, 0.90, -0.005), pants, Vector3(0.0, 0.0, deg_to_rad(90.0)), Vector3(0.84, 1.0, 0.76))
	_add_mesh(root, "Belt", _cyl(0.168, 0.168, 0.044), Vector3(0.0, 0.968, -0.004), belt_mat, Vector3.ZERO, Vector3(1.08, 1.0, 0.74))
	_add_mesh(root, "BeltBuckle", _box(Vector3(0.048, 0.044, 0.018)), Vector3(0.0, 0.968, 0.122), metal_steel)

	# UpperBody (anatomical athletic V-taper with chest, lats, traps & tailored leather jacket)
	var upper := Node3D.new()
	upper.name = "UpperBody"
	upper.position = Vector3(0.0, 0.93, 0.0)
	root.add_child(upper)

	_add_mesh(upper, "JacketTorso", _cyl(0.198, 0.158, 0.49), Vector3(0.0, 0.265, -0.008), jacket, Vector3.ZERO, Vector3(1.06, 1.0, 0.68))
	_add_mesh(upper, "ChestContour", _capsule(0.118, 0.38), Vector3(0.0, 0.37, 0.025), jacket, Vector3(0.0, 0.0, deg_to_rad(90.0)), Vector3(0.95, 0.96, 0.86))
	_add_mesh(upper, "JacketHem", _cyl(0.164, 0.166, 0.05), Vector3(0.0, 0.042, -0.006), jacket_trim, Vector3.ZERO, Vector3(1.08, 1.0, 0.71))
	_add_mesh(upper, "TeeFront", _cyl(0.145, 0.128, 0.45), Vector3(0.0, 0.268, 0.036), tee, Vector3.ZERO, Vector3(0.62, 1.0, 0.62))
	_add_mesh(upper, "ZipperTrack", _box(Vector3(0.010, 0.42, 0.010)), Vector3(0.056, 0.26, 0.125), metal_steel)
	# Natural sloped trapezius & rounded shoulders
	_add_mesh(upper, "Shoulders", _capsule(0.098, 0.45), Vector3(0.0, 0.47, -0.006), jacket, Vector3(0.0, 0.0, deg_to_rad(90.0)), Vector3(1.0, 1.0, 0.88))
	_add_mesh(upper, "Traps", _capsule(0.072, 0.28), Vector3(0.0, 0.515, -0.016), jacket, Vector3(0.0, 0.0, deg_to_rad(90.0)), Vector3(0.92, 1.0, 0.85))
	_add_mesh(upper, "Collar", _cyl(0.096, 0.112, 0.068), Vector3(0.0, 0.522, -0.012), jacket_trim, Vector3.ZERO, Vector3(1.05, 1.0, 0.92))
	_add_mesh(upper, "LapelL", _capsule(0.020, 0.16), Vector3(0.068, 0.41, 0.116), jacket_trim, Vector3(deg_to_rad(8.0), deg_to_rad(12.0), deg_to_rad(-14.0)))
	_add_mesh(upper, "LapelR", _capsule(0.020, 0.16), Vector3(-0.068, 0.41, 0.116), jacket_trim, Vector3(deg_to_rad(8.0), deg_to_rad(-12.0), deg_to_rad(14.0)))

	# Muscular Neck & Realistic Sculpted Head
	_add_mesh(upper, "Neck", _cyl(0.052, 0.060, 0.125), Vector3(0.0, 0.568, -0.004), skin)
	var head := Node3D.new()
	head.name = "HeadPivot"
	head.position = Vector3(0.0, 0.70, 0.004)
	upper.add_child(head)

	_add_mesh(head, "Cranium", _sphere(0.102, 0.215), Vector3(0.0, 0.018, -0.006), skin, Vector3.ZERO, Vector3(0.90, 1.05, 1.0))
	_add_mesh(head, "Jaw", _capsule(0.064, 0.122), Vector3(0.0, -0.044, 0.012), skin, Vector3(deg_to_rad(12.0), 0.0, 0.0), Vector3(1.0, 0.90, 0.98))
	_add_mesh(head, "StubbleShadow", _capsule(0.065, 0.118), Vector3(0.0, -0.050, 0.015), stubble, Vector3(deg_to_rad(14.0), 0.0, 0.0), Vector3(0.98, 0.86, 0.97))
	_add_mesh(head, "BrowRidge", _capsule(0.022, 0.115), Vector3(0.0, 0.032, 0.084), skin, Vector3(0.0, 0.0, deg_to_rad(90.0)), Vector3(0.75, 1.0, 0.75))
	_add_mesh(head, "NoseBridge", _capsule(0.013, 0.048), Vector3(0.0, 0.002, 0.098), skin, Vector3(deg_to_rad(-14.0), 0.0, 0.0))
	_add_mesh(head, "MouthLine", _capsule(0.010, 0.044), Vector3(0.0, -0.034, 0.090), stubble, Vector3(0.0, 0.0, deg_to_rad(90.0)), Vector3(0.65, 1.0, 0.7))
	_add_mesh(head, "EarL", _sphere(0.021, 0.046), Vector3(0.094, -0.004, -0.006), skin, Vector3.ZERO, Vector3(0.50, 1.0, 0.78))
	_add_mesh(head, "EarR", _sphere(0.021, 0.046), Vector3(-0.094, -0.004, -0.006), skin, Vector3.ZERO, Vector3(0.50, 1.0, 0.78))

	# Natural inset eyes + sleek low-profile wrap shades (organic curved lenses, not cartoon boxes)
	for es: float in [-1.0, 1.0]:
		var s_tag: String = "R" if es < 0.0 else "L"
		_add_mesh(head, "Sclera" + s_tag, _sphere(0.014, 0.022), Vector3(0.034 * es, 0.015, 0.088), eye_white, Vector3.ZERO, Vector3(1.1, 0.78, 0.65))
		_add_mesh(head, "Iris" + s_tag, _sphere(0.008, 0.014), Vector3(0.034 * es, 0.015, 0.094), eye_iris, Vector3.ZERO, Vector3(1.0, 1.0, 0.5))
		_add_mesh(head, "Lens" + s_tag, _sphere(0.028, 0.034), Vector3(0.036 * es, 0.014, 0.098), shade_lens, Vector3(0.0, deg_to_rad(-8.0 * es), 0.0), Vector3(1.05, 0.68, 0.30))
	_add_mesh(head, "Bridge", _cyl(0.004, 0.004, 0.026), Vector3(0.0, 0.020, 0.102), metal_steel, Vector3(0.0, 0.0, deg_to_rad(90.0)))

	# Multi-layered tapered espresso haircut
	_add_mesh(head, "HairCrown", _sphere(0.105, 0.142), Vector3(0.0, 0.060, -0.014), hair, Vector3(deg_to_rad(-8.0), 0.0, 0.0), Vector3(0.95, 0.90, 1.06))
	_add_mesh(head, "HairTopWave", _capsule(0.042, 0.145), Vector3(0.0, 0.094, 0.028), hair, Vector3(deg_to_rad(8.0), 0.0, deg_to_rad(90.0)), Vector3(0.82, 1.0, 1.05))
	_add_mesh(head, "HairBackTaper", _cyl(0.090, 0.072, 0.115), Vector3(0.0, 0.002, -0.054), hair, Vector3.ZERO, Vector3(0.94, 1.0, 0.70))

	# Articulated Legs with KneePivot (facing +Z: LegR is -X, LegL is +X)
	for side_cfg in [["LegR", -1.0], ["LegL", 1.0]]:
		var leg_name: String = str(side_cfg[0])
		var s: float = float(side_cfg[1])
		var leg := Node3D.new()
		leg.name = leg_name
		leg.position = Vector3(0.102 * s, 0.87, 0.0)
		root.add_child(leg)
		_add_mesh(leg, "Thigh", _cyl(0.084, 0.066, 0.42), Vector3(0.0, -0.21, 0.004), pants, Vector3.ZERO, Vector3(0.96, 1.0, 1.04))
		_add_mesh(leg, "KneeCap", _sphere(0.064, 0.125), Vector3(0.0, -0.415, 0.008), pants)

		var knee := Node3D.new()
		knee.name = "KneePivot"
		knee.position = Vector3(0.0, -0.42, 0.0)
		leg.add_child(knee)
		_add_mesh(knee, "CalfUpper", _capsule(0.062, 0.24), Vector3(0.0, -0.11, -0.008), pants, Vector3.ZERO, Vector3(0.94, 1.0, 1.05))
		_add_mesh(knee, "Shin", _cyl(0.060, 0.048, 0.39), Vector3(0.0, -0.195, -0.004), pants)
		_add_mesh(knee, "DenimCuff", _cyl(0.052, 0.053, 0.036), Vector3(0.0, -0.375, -0.004), jacket_trim)
		# Grounded matte-leather street boot/sneaker (subtle dark charcoal sole, zero cartoon stripes)
		_add_mesh(knee, "BootSole", _capsule(0.052, 0.245), Vector3(0.0, -0.432, 0.044), shoe_sole, Vector3(deg_to_rad(90.0), 0.0, 0.0), Vector3(1.02, 1.0, 0.36))
		_add_mesh(knee, "BootUpper", _capsule(0.048, 0.22), Vector3(0.0, -0.402, 0.035), shoe_upper, Vector3(deg_to_rad(90.0), 0.0, 0.0), Vector3(0.98, 1.0, 0.62))
		_add_mesh(knee, "BootCollar", _cyl(0.050, 0.052, 0.052), Vector3(0.0, -0.378, -0.004), shoe_upper)

	# Articulated Arms (facing +Z: ArmR is -X, ArmL is +X)
	for side_cfg in [["ArmR", -1.0], ["ArmL", 1.0]]:
		var arm_name: String = str(side_cfg[0])
		var s: float = float(side_cfg[1])
		var arm := Node3D.new()
		arm.name = arm_name
		arm.position = Vector3(0.238 * s, 1.40, -0.006)
		arm.rotation.z = deg_to_rad(3.8 * s)
		root.add_child(arm)
		_add_mesh(arm, "Deltoid", _sphere(0.066, 0.138), Vector3(0.0, -0.015, 0.0), jacket, Vector3.ZERO, Vector3(0.94, 1.05, 0.98))
		_add_mesh(arm, "UpperSleeve", _cyl(0.062, 0.052, 0.285), Vector3(0.0, -0.145, 0.0), jacket)
		_add_mesh(arm, "SleeveCuff", _cyl(0.054, 0.054, 0.034), Vector3(0.0, -0.276, 0.0), jacket_trim)

		var forearm := Node3D.new()
		forearm.name = "ForearmPivot"
		forearm.position = Vector3(0.0, -0.288, 0.0)
		forearm.rotation.x = deg_to_rad(-12.0)
		arm.add_child(forearm)
		_add_mesh(forearm, "Forearm", _cyl(0.047, 0.036, 0.255), Vector3(0.0, -0.128, 0.0), skin)
		if arm_name == "ArmL":
			_add_mesh(forearm, "Watch", _cyl(0.040, 0.040, 0.022), Vector3(0.0, -0.228, 0.0), metal_steel)
		_add_mesh(forearm, "Hand", _capsule(0.034, 0.092), Vector3(0.0, -0.282, 0.006), skin, Vector3.ZERO, Vector3(0.76, 1.0, 0.96))

		if arm_name == "ArmR":
			_weapon_mount = Node3D.new()
			_weapon_mount.name = "WeaponMount"
			_weapon_mount.position = Vector3(0.0, -0.295, 0.012)
			# Forearm points along local -Y; rotate +84 deg on X so weapon's +Z barrel aligns horizontally forward!
			_weapon_mount.rotation = Vector3(deg_to_rad(84.0), 0.0, 0.0)
			forearm.add_child(_weapon_mount)
			_hand_gun = _build_detailed_weapon()
			_hand_gun.visible = false
			_weapon_mount.add_child(_hand_gun)

	return root


func _build_detailed_weapon() -> Node3D:
	## Compact tactical sidearm/carbine held cleanly in the right hand, barrel pointing along +Z.
	var gun := Node3D.new()
	gun.name = "HeroWeaponMesh"
	var gunmetal := _mat(Color(0.09, 0.10, 0.12), 0.34, 0.78)
	var steel := _mat(Color(0.30, 0.32, 0.36), 0.24, 0.88)
	var grip_mat := _mat(Color(0.14, 0.12, 0.10), 0.78, 0.05)

	_add_mesh(gun, "Slide", _box(Vector3(0.036, 0.046, 0.24)), Vector3(0.0, 0.038, 0.08), gunmetal)
	_add_mesh(gun, "Barrel", _cyl(0.011, 0.011, 0.16), Vector3(0.0, 0.042, 0.22), steel, Vector3(deg_to_rad(90.0), 0.0, 0.0))
	_add_mesh(gun, "Grip", _box(Vector3(0.032, 0.105, 0.048)), Vector3(0.0, -0.022, -0.01), grip_mat, Vector3(deg_to_rad(-18.0), 0.0, 0.0))
	_add_mesh(gun, "Sight", _box(Vector3(0.016, 0.012, 0.04)), Vector3(0.0, 0.064, 0.16), steel)
	return gun


func _find_arsenal_gun() -> void:
	var reg: Node = get_node_or_null("/root/ModuleRegistry")
	if reg != null and reg.has_method("get_module"):
		var a: Variant = reg.call("get_module", "arsenal")
		if a is Node and is_instance_valid(a):
			_arsenal = a as Node
			var g: Variant = _arsenal.get("_gun")
			if g is MeshInstance3D and is_instance_valid(g):
				_arsenal_gun = g as MeshInstance3D
				_orig_arsenal_gun_scale = _arsenal_gun.scale


func _has_rigged_skeleton(node: Node) -> bool:
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Skeleton3D:
			return true
		for c in n.get_children():
			stack.append(c)
	return false


func _mat(col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	return m


func _box(sz: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = sz
	return m


func _cyl(r_top: float, r_bot: float, h: float) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = r_top
	m.bottom_radius = r_bot
	m.height = h
	m.radial_segments = 16
	return m


func _capsule(r: float, h: float) -> CapsuleMesh:
	var m := CapsuleMesh.new()
	m.radius = r
	m.height = h
	m.radial_segments = 14
	return m


func _sphere(r: float, h: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = h
	m.radial_segments = 16
	m.rings = 10
	return m


func _add_mesh(parent: Node3D, nm: String, mesh: Mesh, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO, scl: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = nm
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.scale = scl
	parent.add_child(mi)
	return mi


func _toast(text: String) -> void:
	var eb: Node = get_node_or_null("/root/EventBus")
	if eb != null and eb.has_method("notify"):
		eb.call("notify", text, 2.5)


func _load_cfg() -> void:
	var cf := ConfigFile.new()
	if cf.load(CFG_PATH) != OK:
		return
	_enabled = bool(cf.get_value("hero_look", "enabled", true))


func _save_cfg() -> void:
	var cf := ConfigFile.new()
	cf.set_value("hero_look", "enabled", _enabled)
	cf.save(CFG_PATH)
