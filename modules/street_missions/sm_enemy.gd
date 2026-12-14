## Reusable 3D Zombie & Tactical Hostile NPC for Iron Bay Street Missions.
## Works natively with Arsenal v1.4 (group "zombie" / "hostile_npc" + take_damage() -> 2x headshots,
## crimson hitmarkers, blood impact mist, and firearm SFX).
extends CharacterBody3D

signal eliminated(enemy: Node3D, is_zombie: bool, pos: Vector3)
signal attacked_player(damage: float)

var is_zombie: bool = true
var archetype: String = "shambler"   # shambler, sprinter, brute, syndicate
var max_hp: float = 80.0
var hp: float = 80.0
var move_speed: float = 3.2
var attack_damage: float = 14.0
var attack_range: float = 1.9
var damage_mult: float = 1.0
var target_player: Node3D = null

var _dead: bool = false
var _dead_t: float = 0.0
var _atk_cd: float = 0.0
var _walk_t: float = 0.0
var _hit_flash_t: float = 0.0
var _visual: Node3D = null
var _hp_bar_bg: MeshInstance3D = null
var _hp_bar_fill: MeshInstance3D = null
var _arm_l: Node3D = null
var _arm_r: Node3D = null
var _leg_l: Node3D = null
var _leg_r: Node3D = null
var _torso_mat: StandardMaterial3D = null
var _base_torso_col: Color = Color(0.24, 0.34, 0.24)


func setup(kind: String, wave_scale: float, player: Node3D) -> void:
	archetype = kind
	target_player = player
	is_zombie = (kind != "syndicate")
	collision_layer = 16
	collision_mask = 1 | 2
	if is_zombie:
		add_to_group("zombie")
	else:
		add_to_group("hostile_npc")

	var body_scale: float = 1.0
	match kind:
		"sprinter":
			max_hp = 58.0 * wave_scale
			move_speed = 6.2
			attack_damage = 11.0
			body_scale = 0.96
			_base_torso_col = Color(0.32, 0.20, 0.18)
		"brute":
			max_hp = 190.0 * wave_scale
			move_speed = 2.6
			attack_damage = 24.0
			body_scale = 1.24
			_base_torso_col = Color(0.18, 0.16, 0.22)
		"syndicate":
			max_hp = 95.0
			move_speed = 4.2
			attack_damage = 9.0
			attack_range = 18.0
			body_scale = 1.02
			_base_torso_col = Color(0.14, 0.14, 0.18)
		_:
			max_hp = 82.0 * wave_scale
			move_speed = 3.3
			attack_damage = 14.0
			body_scale = 1.0
			_base_torso_col = Color(0.22, 0.30, 0.22)
	hp = max_hp

	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.38 * body_scale
	cap.height = 1.85 * body_scale
	col.shape = cap
	col.position = Vector3(0.0, 0.92 * body_scale, 0.0)
	add_child(col)

	_build_visual(body_scale)


func _build_visual(sc: float) -> void:
	_visual = Node3D.new()
	_visual.scale = Vector3.ONE * sc
	add_child(_visual)

	var skin_col: Color = Color(0.42, 0.54, 0.38) if is_zombie else Color(0.74, 0.56, 0.44)
	if archetype == "brute":
		skin_col = Color(0.34, 0.40, 0.32)
	var skin := _mat(skin_col, 0.72, 0.0)
	_torso_mat = _mat(_base_torso_col, 0.76, 0.06)
	var pants := _mat(Color(0.13, 0.14, 0.16), 0.84, 0.0)
	var eye_mat := _mat(Color.BLACK, 0.2, 0.0)
	eye_mat.emission_enabled = true
	eye_mat.emission = Color(1.0, 0.18, 0.10) if archetype != "sprinter" else Color(1.0, 0.62, 0.10)
	if not is_zombie:
		eye_mat.emission = Color(1.0, 0.85, 0.25)
	eye_mat.emission_energy_multiplier = 4.5

	# Torso & Head
	_add_box(_visual, "Torso", Vector3(0.46, 0.62, 0.26), Vector3(0.0, 1.18, 0.0), _torso_mat)
	_add_box(_visual, "Head", Vector3(0.26, 0.28, 0.26), Vector3(0.0, 1.66, 0.02), skin)
	# Glowing eyes facing +Z
	_add_box(_visual, "EyeL", Vector3(0.055, 0.035, 0.03), Vector3(0.065, 1.69, 0.145), eye_mat)
	_add_box(_visual, "EyeR", Vector3(0.055, 0.035, 0.03), Vector3(-0.065, 1.69, 0.145), eye_mat)

	# Arms (zombies reach straight forward!)
	_arm_l = Node3D.new()
	_arm_l.position = Vector3(0.31, 1.42, 0.0)
	_visual.add_child(_arm_l)
	_add_box(_arm_l, "ArmLMesh", Vector3(0.14, 0.56, 0.14), Vector3(0.0, -0.25, 0.0), _torso_mat)
	_add_box(_arm_l, "HandL", Vector3(0.12, 0.12, 0.12), Vector3(0.0, -0.54, 0.0), skin)

	_arm_r = Node3D.new()
	_arm_r.position = Vector3(-0.31, 1.42, 0.0)
	_visual.add_child(_arm_r)
	_add_box(_arm_r, "ArmRMesh", Vector3(0.14, 0.56, 0.14), Vector3(0.0, -0.25, 0.0), _torso_mat)
	_add_box(_arm_r, "HandR", Vector3(0.12, 0.12, 0.12), Vector3(0.0, -0.54, 0.0), skin)
	if is_zombie:
		_arm_l.rotation.x = deg_to_rad(-82.0)
		_arm_r.rotation.x = deg_to_rad(-78.0)
	else:
		_arm_r.rotation.x = deg_to_rad(-72.0)
		_add_box(_arm_r, "Carbine", Vector3(0.06, 0.08, 0.48), Vector3(0.0, -0.52, 0.22), _mat(Color(0.08, 0.09, 0.11), 0.35, 0.8))

	# Legs
	_leg_l = Node3D.new()
	_leg_l.position = Vector3(0.12, 0.86, 0.0)
	_visual.add_child(_leg_l)
	_add_box(_leg_l, "LegLMesh", Vector3(0.16, 0.84, 0.18), Vector3(0.0, -0.42, 0.0), pants)

	_leg_r = Node3D.new()
	_leg_r.position = Vector3(-0.12, 0.86, 0.0)
	_visual.add_child(_leg_r)
	_add_box(_leg_r, "LegRMesh", Vector3(0.16, 0.84, 0.18), Vector3(0.0, -0.42, 0.0), pants)

	# Compact overhead health bar (appears once damaged)
	var bg_m := _mat(Color(0.08, 0.08, 0.10), 0.9, 0.0)
	var fg_m := _mat(Color(0.95, 0.20, 0.18), 0.3, 0.0)
	fg_m.emission_enabled = true
	fg_m.emission = Color(1.0, 0.24, 0.18)
	fg_m.emission_energy_multiplier = 1.8
	_hp_bar_bg = _add_box_ret(_visual, "HpBg", Vector3(0.68, 0.07, 0.03), Vector3(0.0, 2.02, 0.0), bg_m)
	_hp_bar_fill = _add_box_ret(_visual, "HpFill", Vector3(0.64, 0.055, 0.04), Vector3(0.0, 2.02, 0.0), fg_m)
	_hp_bar_bg.visible = false
	_hp_bar_fill.visible = false


func take_damage(amount: float, _attacker: Variant = null) -> void:
	if _dead:
		return
	hp -= amount * maxf(1.0, damage_mult)
	_hit_flash_t = 0.12
	if _torso_mat != null:
		_torso_mat.albedo_color = Color(0.95, 0.22, 0.18)
	if is_instance_valid(_hp_bar_bg) and is_instance_valid(_hp_bar_fill):
		var frac: float = clampf(hp / maxf(max_hp, 1.0), 0.0, 1.0)
		_hp_bar_bg.visible = frac > 0.0
		_hp_bar_fill.visible = frac > 0.0
		_hp_bar_fill.scale.x = maxf(0.02, frac)
	if hp <= 0.0:
		_dead = true
		_dead_t = 1.6
		if is_instance_valid(_hp_bar_bg):
			_hp_bar_bg.visible = false
		if is_instance_valid(_hp_bar_fill):
			_hp_bar_fill.visible = false
		collision_layer = 0
		collision_mask = 0
		eliminated.emit(self, is_zombie, global_position)


func _physics_process(delta: float) -> void:
	if _hit_flash_t > 0.0:
		_hit_flash_t -= delta
		if _hit_flash_t <= 0.0 and _torso_mat != null:
			_torso_mat.albedo_color = _base_torso_col

	if _dead:
		_dead_t -= delta
		if is_instance_valid(_visual):
			_visual.rotation.x = lerpf(_visual.rotation.x, -PI * 0.48, clampf(delta * 8.0, 0.0, 1.0))
			_visual.position.y = lerpf(_visual.position.y, 0.18, clampf(delta * 6.0, 0.0, 1.0))
		if _dead_t <= 0.0:
			queue_free()
		return

	if not is_on_floor():
		velocity.y -= 18.0 * delta
	else:
		velocity.y = 0.0

	_atk_cd = maxf(0.0, _atk_cd - delta)
	if not is_instance_valid(target_player):
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
		return

	var to_p: Vector3 = target_player.global_position - global_position
	var flat := Vector3(to_p.x, 0.0, to_p.z)
	var dist: float = flat.length()
	if dist > 0.05:
		var dir: Vector3 = flat / dist
		var yaw: float = atan2(dir.x, dir.z)
		if is_instance_valid(_visual):
			_visual.rotation.y = lerp_angle(_visual.rotation.y, yaw, clampf(delta * 9.0, 0.0, 1.0))
		var stop_dist: float = 1.45 if is_zombie else 10.5
		if dist > stop_dist:
			velocity.x = dir.x * move_speed
			velocity.z = dir.z * move_speed
			_walk_t += delta * move_speed * 2.4
			var sw: float = sin(_walk_t) * 0.55
			if is_instance_valid(_leg_l):
				_leg_l.rotation.x = sw
			if is_instance_valid(_leg_r):
				_leg_r.rotation.x = -sw
			if is_zombie and is_instance_valid(_arm_l) and is_instance_valid(_arm_r):
				_arm_l.rotation.x = deg_to_rad(-82.0) + sw * 0.22
				_arm_r.rotation.x = deg_to_rad(-78.0) - sw * 0.22
		else:
			velocity.x = move_toward(velocity.x, 0.0, delta * 12.0)
			velocity.z = move_toward(velocity.z, 0.0, delta * 12.0)

		if dist <= attack_range and _atk_cd <= 0.0:
			_atk_cd = 1.15 if is_zombie else 1.55
			attacked_player.emit(attack_damage)
			if is_zombie and is_instance_valid(_arm_l) and is_instance_valid(_arm_r):
				_arm_l.rotation.x = deg_to_rad(-115.0)
				_arm_r.rotation.x = deg_to_rad(-115.0)

	move_and_slide()


func _mat(col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	return m


func _add_box(parent: Node3D, nm: String, sz: Vector3, pos: Vector3, mat: Material) -> void:
	_add_box_ret(parent, nm, sz, pos, mat)


func _add_box_ret(parent: Node3D, nm: String, sz: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = nm
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi
