# res://modules/police_v2/pv2_officer.gd
## Iron Bay Police v2 — Active On-Foot Police Officer AI (Q2).
## Steps out of PV2Interceptor cruisers, advances tactically, shouts warnings,
## fires visible bursts with 3D gunshot audio, attempts close-range arrests,
## and responds to Arsenal gunfire (take_damage, headshots, stagger, collapse).
extends CharacterBody3D

signal officer_fired(officer: CharacterBody3D, from_pos: Vector3, to_pos: Vector3, hit_player: bool, damage: float)
signal officer_downed(officer: CharacterBody3D)

const MAX_HP_BASE: float = 75.0
const SPRINT_SPEED: float = 5.6
const STRAFE_SPEED: float = 2.6
const GRAVITY: float = 18.0
const ARREST_RANGE_FOOT: float = 3.1
const ARREST_RANGE_CAR: float = 3.9
const FIRE_MIN_RANGE: float = 3.2
const FIRE_MAX_RANGE: float = 36.0
const SFX_RATE: int = 22050

var unit_id: int = 0
var cruiser_slot: int = 0
var seat_side: float = -1.0   # -1 left door, +1 right door
var is_stowed: bool = true
var state: String = "stowed"  # stowed | advance | engage | arrest | return_to_car | downed
var hp: float = MAX_HP_BASE
var max_hp: float = MAX_HP_BASE
var is_arresting: bool = false
var has_visual: bool = false

var _visual: Node3D = null
var _leg_l: Node3D = null
var _leg_r: Node3D = null
var _arm_l: Node3D = null
var _arm_r: Node3D = null
var _muzzle: Marker3D = null
var _flash_mesh: MeshInstance3D = null
var _flash_light: OmniLight3D = null
var _tag_label: Label3D = null
var _collider: CollisionShape3D = null
var _body_meshes: Array[MeshInstance3D] = []
var _orig_mats: Array[Material] = []
var _hit_flash_mat: StandardMaterial3D = null
var _gun_sfx: AudioStreamPlayer3D = null
var _gun_wav: AudioStreamWAV = null

var _rng := RandomNumberGenerator.new()
var _walk_t: float = 0.0
var _flash_t: float = 0.0
var _hit_flash_t: float = 0.0
var _stagger_t: float = 0.0
var _burst_left: int = 0
var _fire_cd: float = 0.6
var _strafe_dir: float = 1.0
var _strafe_t: float = 1.6
var _shout_cd: float = 0.0
var _down_t: float = 0.0
var _respawn_cd: float = 0.0
var _los_cache: bool = false
var _los_t: float = 0.0


func _ready() -> void:
	_rng.randomize()
	add_to_group("police")
	add_to_group("police_officer")

	collision_layer = 0
	collision_mask = 0
	set_collision_layer_value(5, true)  # NPC / shootable
	set_collision_layer_value(6, true)  # Police
	set_collision_mask_value(1, true)   # World + cars
	set_collision_mask_value(2, true)   # Player
	set_collision_mask_value(5, true)
	set_collision_mask_value(6, true)

	_build_collider()
	_build_visual()
	_build_audio()
	stow()


func _exit_tree() -> void:
	if is_instance_valid(_gun_sfx):
		_gun_sfx.stop()
		_gun_sfx.stream = null


func _build_collider() -> void:
	_collider = CollisionShape3D.new()
	_collider.name = "OfficerCollider"
	var cap := CapsuleShape3D.new()
	cap.radius = 0.34
	cap.height = 1.76
	_collider.shape = cap
	_collider.position = Vector3(0.0, 0.88, 0.0)
	add_child(_collider)


func _build_visual() -> void:
	_visual = Node3D.new()
	_visual.name = "OfficerVisual"
	add_child(_visual)

	var uniform_top := _mat(Color(0.08, 0.14, 0.28), 0.72, 0.05)
	var uniform_pants := _mat(Color(0.05, 0.08, 0.16), 0.78, 0.05)
	var vest_mat := _mat(Color(0.06, 0.07, 0.09), 0.65, 0.12)
	var badge_mat := _mat(Color(0.95, 0.78, 0.24), 0.24, 0.90)
	var skin_mat := _mat(Color(0.76, 0.58, 0.46), 0.70, 0.0)
	var boot_mat := _mat(Color(0.05, 0.05, 0.06), 0.45, 0.15)
	var gun_mat := _mat(Color(0.10, 0.11, 0.13), 0.35, 0.78)
	_hit_flash_mat = _mat(Color(1.0, 0.32, 0.24), 0.4, 0.0)
	_hit_flash_mat.emission_enabled = true
	_hit_flash_mat.emission = Color(1.0, 0.25, 0.18)
	_hit_flash_mat.emission_energy_multiplier = 2.2

	# Torso + tactical vest + gold badge + duty belt
	_add_part(_visual, "Torso", _box(Vector3(0.42, 0.56, 0.24)), Vector3(0.0, 1.18, 0.0), uniform_top)
	_add_part(_visual, "Vest", _box(Vector3(0.45, 0.42, 0.28)), Vector3(0.0, 1.19, 0.0), vest_mat)
	_add_part(_visual, "Badge", _box(Vector3(0.08, 0.09, 0.03)), Vector3(0.11, 1.29, 0.145), badge_mat)
	_add_part(_visual, "Belt", _box(Vector3(0.44, 0.09, 0.27)), Vector3(0.0, 0.91, 0.0), boot_mat)
	_add_part(_visual, "Buckle", _box(Vector3(0.08, 0.07, 0.03)), Vector3(0.0, 0.91, 0.145), badge_mat)

	# Head + Police Cap + Visor
	_add_part(_visual, "Head", _sphere(0.12, 0.24), Vector3(0.0, 1.60, 0.0), skin_mat)
	_add_part(_visual, "CapCrown", _cyl(0.132, 0.122, 0.10), Vector3(0.0, 1.71, -0.01), uniform_top)
	_add_part(_visual, "CapVisor", _box(Vector3(0.22, 0.024, 0.14)), Vector3(0.0, 1.675, 0.11), boot_mat)
	_add_part(_visual, "CapBadge", _box(Vector3(0.045, 0.045, 0.02)), Vector3(0.0, 1.715, 0.125), badge_mat)

	# Legs
	_leg_l = Node3D.new()
	_leg_l.name = "LegL"
	_leg_l.position = Vector3(0.11, 0.86, 0.0)
	_visual.add_child(_leg_l)
	_add_part(_leg_l, "LegMeshL", _cyl(0.078, 0.064, 0.72), Vector3(0.0, -0.36, 0.0), uniform_pants)
	_add_part(_leg_l, "BootL", _box(Vector3(0.12, 0.12, 0.24)), Vector3(0.0, -0.78, 0.04), boot_mat)

	_leg_r = Node3D.new()
	_leg_r.name = "LegR"
	_leg_r.position = Vector3(-0.11, 0.86, 0.0)
	_visual.add_child(_leg_r)
	_add_part(_leg_r, "LegMeshR", _cyl(0.078, 0.064, 0.72), Vector3(0.0, -0.36, 0.0), uniform_pants)
	_add_part(_leg_r, "BootR", _box(Vector3(0.12, 0.12, 0.24)), Vector3(0.0, -0.78, 0.04), boot_mat)

	# Left Arm
	_arm_l = Node3D.new()
	_arm_l.name = "ArmL"
	_arm_l.position = Vector3(0.27, 1.38, 0.0)
	_visual.add_child(_arm_l)
	_add_part(_arm_l, "ArmMeshL", _cyl(0.056, 0.048, 0.52), Vector3(0.0, -0.24, 0.0), uniform_top)
	_add_part(_arm_l, "HandL", _sphere(0.045, 0.09), Vector3(0.0, -0.52, 0.0), skin_mat)

	# Right Arm + Police Sidearm / Carbine + Muzzle
	_arm_r = Node3D.new()
	_arm_r.name = "ArmR"
	_arm_r.position = Vector3(-0.27, 1.38, 0.0)
	_visual.add_child(_arm_r)
	_add_part(_arm_r, "ArmMeshR", _cyl(0.056, 0.048, 0.52), Vector3(0.0, -0.24, 0.0), uniform_top)
	_add_part(_arm_r, "HandR", _sphere(0.045, 0.09), Vector3(0.0, -0.52, 0.0), skin_mat)
	# Weapon mounted perpendicular so when ArmR rotates -85 deg on X, barrel points straight along +Z
	_add_part(_arm_r, "GunSlide", _box(Vector3(0.05, 0.36, 0.07)), Vector3(0.0, -0.66, -0.05), gun_mat)
	_add_part(_arm_r, "GunGrip", _box(Vector3(0.045, 0.08, 0.12)), Vector3(0.0, -0.52, 0.01), boot_mat)

	_muzzle = Marker3D.new()
	_muzzle.name = "Muzzle"
	_muzzle.position = Vector3(0.0, -0.86, -0.05)
	_arm_r.add_child(_muzzle)

	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.albedo_color = Color(1.0, 0.85, 0.36)
	fm.emission_enabled = true
	fm.emission = Color(1.0, 0.72, 0.22)
	fm.emission_energy_multiplier = 5.0
	_flash_mesh = MeshInstance3D.new()
	_flash_mesh.mesh = _sphere(0.11, 0.22)
	_flash_mesh.material_override = fm
	_flash_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flash_mesh.visible = false
	_muzzle.add_child(_flash_mesh)

	_flash_light = OmniLight3D.new()
	_flash_light.light_color = Color(1.0, 0.76, 0.32)
	_flash_light.omni_range = 4.5
	_flash_light.light_energy = 2.6
	_flash_light.shadow_enabled = false
	_flash_light.visible = false
	_muzzle.add_child(_flash_light)

	_tag_label = Label3D.new()
	_tag_label.name = "OfficerTag"
	_tag_label.text = ""
	_tag_label.font_size = 22
	_tag_label.pixel_size = 0.0055
	_tag_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_tag_label.modulate = Color(0.92, 0.96, 1.0)
	_tag_label.outline_modulate = Color(0.05, 0.08, 0.18)
	_tag_label.outline_size = 6
	_tag_label.position = Vector3(0.0, 2.08, 0.0)
	_tag_label.visibility_range_end = 42.0
	_tag_label.visible = false
	add_child(_tag_label)


func _build_audio() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var n: int = int(SFX_RATE * 0.22)
	var data := PackedByteArray()
	data.resize(n * 2)
	var prev: float = 0.0
	var phase: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SFX_RATE)
		var env: float = exp(-t * 21.0)
		var noise: float = _rng.randf_range(-1.0, 1.0)
		prev = lerpf(prev, noise, 0.48)
		phase += TAU * lerpf(58.0, 195.0, exp(-t * 26.0)) / float(SFX_RATE)
		var sample: float = (prev * env + sin(phase) * exp(-t * 26.0) * 0.45) * 1.1
		data.encode_s16(i * 2, int(clampf(tanh(sample), -1.0, 1.0) * 32767.0))
	_gun_wav = AudioStreamWAV.new()
	_gun_wav.format = AudioStreamWAV.FORMAT_16_BITS
	_gun_wav.mix_rate = SFX_RATE
	_gun_wav.stereo = false
	_gun_wav.data = data

	_gun_sfx = AudioStreamPlayer3D.new()
	_gun_sfx.name = "OfficerGunSFX"
	_gun_sfx.stream = _gun_wav
	_gun_sfx.unit_size = 14.0
	_gun_sfx.max_distance = 90.0
	_gun_sfx.volume_db = -3.0
	if AudioServer.get_bus_index(&"Weapons") >= 0:
		_gun_sfx.bus = &"Weapons"
	add_child(_gun_sfx)


func stow() -> void:
	is_stowed = true
	state = "stowed"
	is_arresting = false
	has_visual = false
	velocity = Vector3.ZERO
	visible = false
	if is_instance_valid(_collider):
		_collider.disabled = true
	if is_instance_valid(_flash_mesh):
		_flash_mesh.visible = false
	if is_instance_valid(_flash_light):
		_flash_light.visible = false
	if is_instance_valid(_tag_label):
		_tag_label.visible = false
	_restore_materials()
	process_mode = Node.PROCESS_MODE_DISABLED
	if is_inside_tree():
		global_position = Vector3(0.0, -80.0 - float(unit_id) * 4.0, 0.0)
		reset_physics_interpolation()


func deploy_from_cruiser(cruiser: Node3D, target_pos: Vector3, wanted_level: int) -> void:
	if not is_instance_valid(cruiser):
		return
	var side_vec: Vector3 = cruiser.global_transform.basis.x * seat_side
	side_vec.y = 0.0
	if side_vec.length_squared() < 0.01:
		side_vec = Vector3(seat_side, 0.0, 0.0)
	side_vec = side_vec.normalized()

	var spawn_pos: Vector3 = cruiser.global_position + side_vec * 1.75 + Vector3(0.0, 0.12, 0.0)
	# Ground snap cleanly via short raycast
	if is_inside_tree() and get_world_3d() != null and get_world_3d().direct_space_state != null:
		var q := PhysicsRayQueryParameters3D.create(spawn_pos + Vector3(0.0, 2.5, 0.0), spawn_pos - Vector3(0.0, 4.0, 0.0), 1)
		var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			spawn_pos.y = (hit["position"] as Vector3).y + 0.04

	max_hp = MAX_HP_BASE + float(maxi(0, wanted_level - 2)) * 12.0
	hp = max_hp
	is_stowed = false
	state = "advance"
	is_arresting = false
	has_visual = true
	_down_t = 0.0
	_stagger_t = 0.0
	_hit_flash_t = 0.0
	_flash_t = 0.0
	_fire_cd = _rng.randf_range(0.45, 0.95)
	_burst_left = 0
	_strafe_dir = 1.0 if (unit_id % 2 == 0) else -1.0
	_strafe_t = _rng.randf_range(1.2, 2.2)
	_shout_cd = 0.0
	_los_t = 0.0
	velocity = Vector3.ZERO

	process_mode = Node.PROCESS_MODE_INHERIT
	if is_instance_valid(_collider):
		_collider.disabled = false
	if is_instance_valid(_visual):
		_visual.rotation = Vector3.ZERO
	_restore_materials()

	global_position = spawn_pos
	var to_t: Vector3 = target_pos - spawn_pos
	to_t.y = 0.0
	if to_t.length_squared() > 0.01:
		rotation.y = atan2(to_t.x, to_t.z)
	reset_physics_interpolation()
	visible = true
	_show_tag("IRON BAY PD! FREEZE!", Color(0.75, 0.88, 1.0))


func is_ready_to_redeploy() -> bool:
	return is_stowed and _respawn_cd <= 0.0


func tick_stowed_cooldown(delta: float) -> void:
	if _respawn_cd > 0.0:
		_respawn_cd = maxf(0.0, _respawn_cd - delta)


func take_damage(amount: float, _source: Node = null) -> void:
	if is_stowed or state == "downed":
		return
	hp = maxf(0.0, hp - maxf(0.0, amount))
	_hit_flash_t = 0.14
	_stagger_t = 0.22
	_apply_hit_flash()

	if hp <= 0.0:
		state = "downed"
		is_arresting = false
		has_visual = false
		_down_t = 4.5
		_respawn_cd = 9.0
		velocity = Vector3.ZERO
		if is_instance_valid(_collider):
			_collider.disabled = true
		_show_tag("OFFICER DOWN", Color(1.0, 0.32, 0.25))
		officer_downed.emit(self)
	else:
		var pct: int = int(round((hp / maxf(1.0, max_hp)) * 100.0))
		_show_tag("OFFICER %d%%" % pct, Color(1.0, 0.72, 0.26))


func step_ai(
	player_pos: Vector3,
	player_in_vehicle: bool,
	player_speed: float,
	wanted_level: int,
	lethal_authorized: bool,
	cruiser: Node3D,
	cruiser_rids: Array[RID],
	delta: float
) -> void:
	if is_stowed:
		tick_stowed_cooldown(delta)
		return

	_tick_fx(delta)

	if state == "downed":
		_down_t -= delta
		if is_instance_valid(_visual):
			_visual.rotation.x = move_toward(_visual.rotation.x, deg_to_rad(-86.0), delta * 6.5)
			_visual.position.y = move_toward(_visual.position.y, 0.16, delta * 1.4)
		if _down_t <= 0.0:
			if is_instance_valid(_visual):
				_visual.position.y = 0.0
			stow()
		return

	if _stagger_t > 0.0:
		_stagger_t -= delta
	if _shout_cd > 0.0:
		_shout_cd -= delta
	if _fire_cd > 0.0:
		_fire_cd -= delta
	_strafe_t -= delta
	if _strafe_t <= 0.0:
		_strafe_dir = -_strafe_dir
		_strafe_t = _rng.randf_range(1.4, 2.8)

	var to_player: Vector3 = player_pos - global_position
	var flat_to: Vector3 = Vector3(to_player.x, 0.0, to_player.z)
	var dist: float = flat_to.length()
	var dir_to: Vector3 = flat_to / maxf(dist, 0.001)

	# Periodically check line of sight (every 0.18s)
	_los_t -= delta
	if _los_t <= 0.0:
		_los_t = 0.18
		_los_cache = _check_los(player_pos, cruiser_rids)
	has_visual = _los_cache and dist <= 52.0

	# If player ran/drove far away, return to cruiser to resume vehicle pursuit
	if dist > 44.0 or (player_in_vehicle and player_speed > 9.0 and dist > 22.0):
		state = "return_to_car"
		is_arresting = false
		if is_instance_valid(cruiser):
			var to_car: Vector3 = cruiser.global_position - global_position
			to_car.y = 0.0
			if to_car.length() < 3.6 or dist > 58.0:
				stow()
				return
			_move_horizontal(to_car.normalized(), SPRINT_SPEED * 0.95, delta)
			_face_dir(to_car.normalized(), delta)
		else:
			stow()
		return

	# Always face the suspect during combat / arrest
	_face_dir(dir_to, delta)

	var arrest_dist: float = ARREST_RANGE_CAR if player_in_vehicle else ARREST_RANGE_FOOT
	var can_arrest_now: bool = (dist <= arrest_dist) and (not player_in_vehicle or player_speed < 2.2) and _los_cache

	if can_arrest_now:
		state = "arrest"
		is_arresting = true
		_move_horizontal(Vector3.ZERO, 0.0, delta)
		_pose_arms(true, delta)
		if _shout_cd <= 0.0:
			_shout_cd = 2.4
			_show_tag("HANDS UP! ARRESTING!", Color(1.0, 0.28, 0.30))
		return

	is_arresting = false

	# Decide whether to advance or engage/fire
	var want_fire: bool = lethal_authorized and _los_cache and dist >= FIRE_MIN_RANGE and dist <= FIRE_MAX_RANGE
	var ideal_min: float = 11.0 if lethal_authorized else 2.2
	var ideal_max: float = 21.0 if lethal_authorized else 3.0

	if _stagger_t > 0.0:
		_move_horizontal(Vector3.ZERO, 0.0, delta)
	elif not _los_cache or dist > ideal_max:
		state = "advance"
		var side_nudge: Vector3 = dir_to.cross(Vector3.UP) * (_strafe_dir * 0.28)
		_move_horizontal((dir_to + side_nudge).normalized(), SPRINT_SPEED, delta)
	elif dist < ideal_min:
		# Close in to arrest when nearby or at 1 star
		state = "advance"
		_move_horizontal(dir_to, SPRINT_SPEED * (0.95 if not lethal_authorized else 0.72), delta)
	else:
		state = "engage"
		var strafe_vec: Vector3 = dir_to.cross(Vector3.UP) * _strafe_dir
		_move_horizontal(strafe_vec, STRAFE_SPEED, delta)

	_pose_arms(want_fire or dist < 14.0, delta)

	if want_fire and _fire_cd <= 0.0 and _stagger_t <= 0.0:
		_fire_at_player(player_pos, player_in_vehicle, wanted_level, cruiser_rids)
	elif not lethal_authorized and _shout_cd <= 0.0 and dist < 20.0:
		_shout_cd = 3.5
		_show_tag("IRON BAY PD! STOP!", Color(0.55, 0.82, 1.0))


func _fire_at_player(player_pos: Vector3, player_in_vehicle: bool, wanted_level: int, cruiser_rids: Array[RID]) -> void:
	if _burst_left <= 0:
		_burst_left = 2 + mini(2, wanted_level / 2)

	var from_pos: Vector3 = _muzzle.global_position if is_instance_valid(_muzzle) else (global_position + Vector3(0.0, 1.38, 0.0))
	var aim_pos: Vector3 = player_pos + Vector3(0.0, 1.15 if not player_in_vehicle else 0.85, 0.0)
	var base_dir: Vector3 = (aim_pos - from_pos).normalized()
	if base_dir.length_squared() < 0.001:
		base_dir = global_transform.basis.z

	# Fair tactical spread: tense gunfights without instant unfair aimbot
	var spread_deg: float = clampf(5.2 - float(wanted_level) * 0.5, 2.8, 5.2)
	var up_ref: Vector3 = Vector3.UP if absf(base_dir.dot(Vector3.UP)) < 0.98 else Vector3.FORWARD
	var right: Vector3 = base_dir.cross(up_ref).normalized()
	var up: Vector3 = right.cross(base_dir).normalized()
	var r: float = deg_to_rad(spread_deg) * sqrt(_rng.randf())
	var ang: float = _rng.randf() * TAU
	var shot_dir: Vector3 = (base_dir + right * tan(r) * cos(ang) + up * tan(r) * sin(ang)).normalized()

	var end_pos: Vector3 = from_pos + shot_dir * 45.0
	var hit_player: bool = false
	var dmg: float = 9.0 + float(maxi(0, wanted_level - 1)) * 1.5
	if player_in_vehicle:
		dmg *= 0.55

	if is_inside_tree() and get_world_3d() != null and get_world_3d().direct_space_state != null:
		var excl: Array[RID] = [get_rid()]
		excl.append_array(cruiser_rids)
		var q := PhysicsRayQueryParameters3D.create(from_pos, end_pos)
		q.exclude = excl
		q.collide_with_areas = false
		var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			end_pos = hit["position"] as Vector3
			var col: Object = hit.get("collider")
			if col is Node:
				var cn: Node = col as Node
				if cn.is_in_group("player") or cn.is_in_group("player_on_foot") or cn.is_in_group("player_vehicle"):
					hit_player = true

	# Visual muzzle flash + 3D gunshot audio
	if is_instance_valid(_flash_mesh):
		_flash_mesh.visible = true
	if is_instance_valid(_flash_light):
		_flash_light.visible = true
	_flash_t = 0.06
	if is_instance_valid(_gun_sfx):
		_gun_sfx.pitch_scale = _rng.randf_range(0.92, 1.08)
		_gun_sfx.play()

	officer_fired.emit(self, from_pos, end_pos, hit_player, dmg)

	_burst_left -= 1
	if _burst_left > 0:
		_fire_cd = _rng.randf_range(0.28, 0.42)
	else:
		_fire_cd = _rng.randf_range(1.05, 1.65)


func _check_los(player_pos: Vector3, cruiser_rids: Array[RID]) -> bool:
	if not is_inside_tree() or get_world_3d() == null or get_world_3d().direct_space_state == null:
		return false
	var from_p: Vector3 = global_position + Vector3(0.0, 1.48, 0.0)
	var to_p: Vector3 = player_pos + Vector3(0.0, 1.10, 0.0)
	var excl: Array[RID] = [get_rid()]
	excl.append_array(cruiser_rids)
	var q := PhysicsRayQueryParameters3D.create(from_p, to_p)
	q.exclude = excl
	q.collide_with_areas = false
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return true
	var col: Object = hit.get("collider")
	if col is Node:
		var cn: Node = col as Node
		if cn.is_in_group("player") or cn.is_in_group("player_on_foot") or cn.is_in_group("player_vehicle"):
			return true
	return false


func _move_horizontal(dir: Vector3, spd: float, delta: float) -> void:
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	else:
		velocity.y = -0.5
	var want: Vector3 = dir * spd
	velocity.x = move_toward(velocity.x, want.x, delta * 18.0)
	velocity.z = move_toward(velocity.z, want.z, delta * 18.0)
	move_and_slide()

	var hspd: float = Vector2(velocity.x, velocity.z).length()
	if hspd > 0.4:
		_walk_t += delta * hspd * 2.1
		var swing: float = sin(_walk_t) * 0.55
		if is_instance_valid(_leg_l):
			_leg_l.rotation.x = swing
		if is_instance_valid(_leg_r):
			_leg_r.rotation.x = -swing
	else:
		if is_instance_valid(_leg_l):
			_leg_l.rotation.x = move_toward(_leg_l.rotation.x, 0.0, delta * 8.0)
		if is_instance_valid(_leg_r):
			_leg_r.rotation.x = move_toward(_leg_r.rotation.x, 0.0, delta * 8.0)


func _face_dir(dir: Vector3, delta: float) -> void:
	if dir.length_squared() < 0.001:
		return
	var target_yaw: float = atan2(dir.x, dir.z)
	rotation.y = lerp_angle(rotation.y, target_yaw, clampf(delta * 12.0, 0.0, 1.0))


func _pose_arms(aiming_weapon: bool, delta: float) -> void:
	var want_r: float = deg_to_rad(-86.0) if aiming_weapon else 0.0
	var want_l: float = deg_to_rad(-62.0) if aiming_weapon else 0.0
	if is_instance_valid(_arm_r):
		_arm_r.rotation.x = lerpf(_arm_r.rotation.x, want_r, clampf(delta * 12.0, 0.0, 1.0))
	if is_instance_valid(_arm_l):
		_arm_l.rotation.x = lerpf(_arm_l.rotation.x, want_l, clampf(delta * 10.0, 0.0, 1.0))


func _tick_fx(delta: float) -> void:
	if _flash_t > 0.0:
		_flash_t -= delta
		if _flash_t <= 0.0:
			if is_instance_valid(_flash_mesh):
				_flash_mesh.visible = false
			if is_instance_valid(_flash_light):
				_flash_light.visible = false
	if _hit_flash_t > 0.0:
		_hit_flash_t -= delta
		if _hit_flash_t <= 0.0:
			_restore_materials()


func _apply_hit_flash() -> void:
	if _hit_flash_mat == null:
		return
	for m in _body_meshes:
		if is_instance_valid(m):
			m.material_override = _hit_flash_mat


func _restore_materials() -> void:
	for i in range(mini(_body_meshes.size(), _orig_mats.size())):
		if is_instance_valid(_body_meshes[i]):
			_body_meshes[i].material_override = _orig_mats[i]


func _show_tag(text: String, col: Color) -> void:
	if not is_instance_valid(_tag_label):
		return
	_tag_label.text = text
	_tag_label.modulate = col
	_tag_label.visible = not text.is_empty()


func _add_part(parent: Node3D, part_name: String, mesh: Mesh, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = part_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.visibility_range_end = 130.0
	parent.add_child(mi)
	_body_meshes.append(mi)
	_orig_mats.append(mat)
	return mi


func _mat(col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	return m


func _box(sz: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = sz
	return b


func _cyl(r_top: float, r_bot: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r_top
	c.bottom_radius = r_bot
	c.height = h
	c.radial_segments = 10
	return c


func _sphere(r: float, h: float) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = h
	s.radial_segments = 10
	s.rings = 6
	return s
