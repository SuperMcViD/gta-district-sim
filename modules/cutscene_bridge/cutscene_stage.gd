extends Node3D

## Procedural 3D staging rig + dynamic AnimationPlayer library builder for CutsceneBridgeModule.
## Zero external .glb dependencies: uses lightweight procedural meshes, lights, and non-rigged silhouettes.

const ANIM_LIBRARY_NAME: StringName = &"cutscene_bridge"

var _props_root: Node3D = null
var _camera_rig: Node3D = null
var _camera: Camera3D = null
var _look_target: Marker3D = null
var _anim_player: AnimationPlayer = null
var _accent_light: OmniLight3D = null
var _shots: Array = []
var _active: bool = false


func _init() -> void:
	name = "CutsceneBridgeStage"


func _exit_tree() -> void:
	teardown()


func build_stage(preset: String, anchor: Transform3D, shots: Array) -> bool:
	teardown()
	_shots = shots.duplicate(true)
	global_transform = anchor

	_props_root = Node3D.new()
	_props_root.name = "Props"
	add_child(_props_root)

	_camera_rig = Node3D.new()
	_camera_rig.name = "CameraRig"
	add_child(_camera_rig)

	_camera = Camera3D.new()
	_camera.name = "CutsceneCamera"
	_camera.fov = 50.0
	_camera.near = 0.08
	_camera.far = 900.0
	_camera_rig.add_child(_camera)

	_look_target = Marker3D.new()
	_look_target.name = "LookTarget"
	_look_target.position = Vector3(0.0, 1.0, 0.0)
	add_child(_look_target)

	_anim_player = AnimationPlayer.new()
	_anim_player.name = "CutsceneAnimPlayer"
	add_child(_anim_player)

	match preset:
		"crate_drop":
			_build_crate_drop_props()
		"keys_on_the_hood":
			_build_keys_on_hood_props()
		"coastal_drop_handover":
			_build_coastal_drop_handover_props()
		"harbor_heat_escalation":
			_build_harbor_heat_escalation_props()
		_:
			_build_crate_drop_props()

	_build_animation_library(_shots)
	_active = true
	if not _shots.is_empty():
		prepare_shot(0)
	return true


func get_camera() -> Camera3D:
	return _camera


func get_animation_player() -> AnimationPlayer:
	return _anim_player


func get_shot_animation_name(shot_index: int) -> StringName:
	return StringName("%s/shot_%d" % [String(ANIM_LIBRARY_NAME), shot_index])


func prepare_shot(shot_index: int) -> void:
	if shot_index < 0 or shot_index >= _shots.size():
		return
	var shot: Dictionary = _shots[shot_index] as Dictionary
	var cam_start: Vector3 = _vec3_from(shot.get("cam_start", [-4.0, 2.0, 5.0]), Vector3(-4.0, 2.0, 5.0))
	var look_start: Vector3 = _vec3_from(shot.get("look_start", [0.0, 1.0, 0.0]), Vector3(0.0, 1.0, 0.0))
	var fov: float = clampf(float(shot.get("fov", 50.0)), 22.0, 95.0)
	if is_instance_valid(_camera_rig):
		_camera_rig.position = cam_start
	if is_instance_valid(_look_target):
		_look_target.position = look_start
	if is_instance_valid(_camera):
		_camera.fov = fov
	_orient_camera_now()
	reset_stage_interpolation()


func reset_stage_interpolation() -> void:
	reset_physics_interpolation()
	if is_instance_valid(_camera_rig):
		_camera_rig.reset_physics_interpolation()
	if is_instance_valid(_camera):
		_camera.reset_physics_interpolation()
	if is_instance_valid(_look_target):
		_look_target.reset_physics_interpolation()


func teardown() -> void:
	_active = false
	if is_instance_valid(_anim_player):
		_anim_player.stop()
		_anim_player.queue_free()
		_anim_player = null
	if is_instance_valid(_props_root):
		_props_root.queue_free()
		_props_root = null
	if is_instance_valid(_camera_rig):
		_camera_rig.queue_free()
		_camera_rig = null
	_camera = null
	if is_instance_valid(_look_target):
		_look_target.queue_free()
		_look_target = null
	_accent_light = null
	_shots.clear()


func _process(_delta: float) -> void:
	if not _active:
		return
	_orient_camera_now()


func _orient_camera_now() -> void:
	if not is_instance_valid(_camera) or not is_instance_valid(_look_target):
		return
	if not _camera.is_inside_tree() or not _look_target.is_inside_tree():
		return
	var cam_pos: Vector3 = _camera.global_position
	var tgt_pos: Vector3 = _look_target.global_position
	if cam_pos.distance_squared_to(tgt_pos) < 0.0004:
		return
	var dir: Vector3 = (tgt_pos - cam_pos).normalized()
	var up_vec: Vector3 = Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.98 else Vector3.FORWARD
	_camera.look_at(tgt_pos, up_vec)


func _build_animation_library(shots: Array) -> void:
	if not is_instance_valid(_anim_player):
		return
	var lib := AnimationLibrary.new()
	for i in range(shots.size()):
		var shot: Dictionary = shots[i] as Dictionary
		var dur: float = maxf(0.15, float(shot.get("duration", 2.5)))
		var cam_start: Vector3 = _vec3_from(shot.get("cam_start", [-4.0, 2.0, 5.0]), Vector3(-4.0, 2.0, 5.0))
		var cam_end: Vector3 = _vec3_from(shot.get("cam_end", cam_start), cam_start)
		var look_start: Vector3 = _vec3_from(shot.get("look_start", [0.0, 1.0, 0.0]), Vector3(0.0, 1.0, 0.0))
		var look_end: Vector3 = _vec3_from(shot.get("look_end", look_start), look_start)
		var fov_start: float = clampf(float(shot.get("fov", 50.0)), 22.0, 95.0)
		var fov_end: float = clampf(fov_start - 1.5, 22.0, 95.0)

		var anim := Animation.new()
		anim.length = dur
		anim.loop_mode = Animation.LOOP_NONE

		var t_cam: int = anim.add_track(Animation.TYPE_VALUE)
		anim.track_set_path(t_cam, NodePath("CameraRig:position"))
		anim.track_set_interpolation_type(t_cam, Animation.INTERPOLATION_CUBIC)
		anim.track_insert_key(t_cam, 0.0, cam_start)
		anim.track_insert_key(t_cam, dur, cam_end)

		var t_look: int = anim.add_track(Animation.TYPE_VALUE)
		anim.track_set_path(t_look, NodePath("LookTarget:position"))
		anim.track_set_interpolation_type(t_look, Animation.INTERPOLATION_CUBIC)
		anim.track_insert_key(t_look, 0.0, look_start)
		anim.track_insert_key(t_look, dur, look_end)

		var t_fov: int = anim.add_track(Animation.TYPE_VALUE)
		anim.track_set_path(t_fov, NodePath("CameraRig/CutsceneCamera:fov"))
		anim.track_insert_key(t_fov, 0.0, fov_start)
		anim.track_insert_key(t_fov, dur, fov_end)

		if is_instance_valid(_accent_light):
			var base_e: float = _accent_light.light_energy
			var t_light: int = anim.add_track(Animation.TYPE_VALUE)
			anim.track_set_path(t_light, NodePath("Props/AccentLight:light_energy"))
			anim.track_insert_key(t_light, 0.0, base_e * 0.85)
			anim.track_insert_key(t_light, dur * 0.5, base_e * 1.25)
			anim.track_insert_key(t_light, dur, base_e * 0.92)

		lib.add_animation(StringName("shot_%d" % i), anim)

	if _anim_player.has_animation_library(ANIM_LIBRARY_NAME):
		_anim_player.remove_animation_library(ANIM_LIBRARY_NAME)
	_anim_player.add_animation_library(ANIM_LIBRARY_NAME, lib)


func _build_crate_drop_props() -> void:
	# Wooden shipping pallet + olive military supply crate + steel straps
	_add_box("Pallet", Vector3(0.0, 0.08, 0.0), Vector3(2.2, 0.16, 1.5), Color(0.30, 0.22, 0.14), 0.9, 0.0)
	_add_box("CrateBody", Vector3(0.0, 0.56, 0.0), Vector3(1.85, 0.80, 1.12), Color(0.18, 0.24, 0.16), 0.72, 0.15)
	_add_box("CrateLid", Vector3(0.0, 1.01, -0.04), Vector3(1.92, 0.12, 1.18), Color(0.21, 0.28, 0.18), 0.68, 0.20, Vector3(-12.0, 0.0, 0.0))
	for sx: float in [-0.62, 0.62]:
		_add_box("Strap_%s" % str(sx), Vector3(sx, 0.56, 0.0), Vector3(0.09, 0.84, 1.16), Color(0.14, 0.15, 0.17), 0.45, 0.72)
	_add_box("Latch", Vector3(0.0, 0.86, 0.58), Vector3(0.24, 0.16, 0.06), Color(0.74, 0.62, 0.24), 0.35, 0.85)

	# Glowing red tactical road flare + warm crimson spill light
	_add_cylinder("RoadFlare", Vector3(-1.35, 0.06, 0.85), 0.045, 0.32, Color(0.75, 0.12, 0.10), 0.55, 0.1, Vector3(0.0, 22.0, 90.0))
	var tip_mat := StandardMaterial3D.new()
	tip_mat.albedo_color = Color(1.0, 0.28, 0.18)
	tip_mat.emission_enabled = true
	tip_mat.emission = Color(1.0, 0.20, 0.12)
	tip_mat.emission_energy_multiplier = 7.5
	var tip := MeshInstance3D.new()
	tip.name = "FlareTip"
	var sp := SphereMesh.new()
	sp.radius = 0.08
	sp.height = 0.16
	tip.mesh = sp
	tip.material_override = tip_mat
	tip.position = Vector3(-1.18, 0.08, 0.90)
	_props_root.add_child(tip)

	_accent_light = OmniLight3D.new()
	_accent_light.name = "AccentLight"
	_accent_light.light_color = Color(1.0, 0.26, 0.16)
	_accent_light.light_energy = 3.2
	_accent_light.omni_range = 9.5
	_accent_light.position = Vector3(-1.15, 0.32, 0.92)
	_props_root.add_child(_accent_light)

	# Non-rigged fixer silhouette standing beside the crate
	_add_silhouette("FixerSilhouette", Vector3(1.55, 0.0, -0.55), -32.0)


func _build_keys_on_hood_props() -> void:
	# Two low-slung procedural street-racer cars angled toward the center strip
	_add_procedural_car("RivalCarLeft", Vector3(-2.35, 0.0, -0.55), 14.0, Color(0.10, 0.11, 0.14), true)
	_add_procedural_car("RivalCarRight", Vector3(2.35, 0.0, -0.35), -16.0, Color(0.58, 0.10, 0.14), true)

	# Metallic key fob + chrome ring resting on the left car's hood
	var key_anchor := Vector3(-1.90, 1.02, 0.35)
	_add_box("KeyFob", key_anchor, Vector3(0.08, 0.025, 0.13), Color(0.08, 0.08, 0.10), 0.25, 0.70, Vector3(0.0, 28.0, 0.0))
	_add_box("KeyBlade", key_anchor + Vector3(0.06, 0.004, 0.09), Vector3(0.022, 0.008, 0.10), Color(0.86, 0.88, 0.92), 0.18, 0.95, Vector3(0.0, 28.0, 0.0))
	_add_cylinder("KeyRing", key_anchor + Vector3(-0.04, 0.006, -0.07), 0.032, 0.01, Color(0.92, 0.82, 0.48), 0.20, 0.95)

	# Warm glint light highlighting the keys on the hood
	_accent_light = OmniLight3D.new()
	_accent_light.name = "AccentLight"
	_accent_light.light_color = Color(1.0, 0.84, 0.58)
	_accent_light.light_energy = 1.8
	_accent_light.omni_range = 4.5
	_accent_light.position = key_anchor + Vector3(0.0, 0.55, 0.25)
	_props_root.add_child(_accent_light)

	# Two non-rigged driver silhouettes flanking the grid
	_add_silhouette("DriverSilhouetteLeft", Vector3(-3.65, 0.0, 0.55), 42.0)
	_add_silhouette("DriverSilhouetteRight", Vector3(3.60, 0.0, 0.65), -40.0)


func _build_coastal_drop_handover_props() -> void:
	# Rain-slicked Art Deco plaza pad + pastel cream/brass Coastal Drop neon arch
	_add_box("PlazaApron", Vector3(0.0, 0.02, 0.0), Vector3(9.6, 0.04, 9.6), Color(0.08, 0.10, 0.13), 0.16, 0.25)
	for px: float in [-3.4, 3.4]:
		_add_box("ArchPillar_%s" % str(px), Vector3(px, 2.1, -2.4), Vector3(0.58, 4.2, 0.58), Color(0.88, 0.84, 0.76), 0.55, 0.08)
		_add_box("ArchBrass_%s" % str(px), Vector3(px, 1.1, -2.08), Vector3(0.42, 2.0, 0.06), Color(0.76, 0.62, 0.30), 0.28, 0.85)
	_add_box("ArchHeader", Vector3(0.0, 4.35, -2.4), Vector3(7.6, 0.52, 0.68), Color(0.16, 0.36, 0.38), 0.45, 0.22)
	_add_emissive_box("NeonStripMagenta", Vector3(0.0, 4.52, -2.02), Vector3(6.8, 0.10, 0.08), Color(1.0, 0.22, 0.68), 5.5)
	_add_emissive_box("NeonStripCyan", Vector3(0.0, 4.18, -2.02), Vector3(6.4, 0.08, 0.08), Color(0.18, 0.92, 1.0), 5.0)

	# Delivered red Sedan Sport + payout envelope on hood + phone amber indicator
	_add_procedural_car("DeliveredSedanSport", Vector3(0.0, 0.0, 0.0), 12.0, Color(0.74, 0.11, 0.16), true)
	_add_box("PayoutEnvelope", Vector3(0.52, 0.92, 0.82), Vector3(0.22, 0.03, 0.13), Color(0.93, 0.89, 0.78), 0.65, 0.05, Vector3(0.0, 18.0, 0.0))
	_add_emissive_box("PhoneCallGlow", Vector3(-1.26, 1.24, 0.18), Vector3(0.07, 0.12, 0.03), Color(1.0, 0.72, 0.24), 4.8)

	_accent_light = OmniLight3D.new()
	_accent_light.name = "AccentLight"
	_accent_light.light_color = Color(1.0, 0.34, 0.74)
	_accent_light.light_energy = 2.8
	_accent_light.omni_range = 10.5
	_accent_light.position = Vector3(0.0, 2.8, -1.2)
	_props_root.add_child(_accent_light)

	_add_silhouette("VinceSilhouette", Vector3(-1.42, 0.0, 0.15), 68.0)
	_add_silhouette("BuyerSilhouette", Vector3(1.65, 0.0, 1.05), -48.0)


func _build_harbor_heat_escalation_props() -> void:
	# Wet harbor loading apron + weathered teal & rust containers + Delivery Bay lamp
	_add_box("DockApron", Vector3(0.0, 0.02, 0.0), Vector3(10.5, 0.04, 10.5), Color(0.07, 0.08, 0.10), 0.18, 0.22)
	_add_box("ContainerTeal", Vector3(-3.8, 1.35, -3.4), Vector3(2.45, 2.7, 5.8), Color(0.12, 0.30, 0.34), 0.68, 0.35, Vector3(0.0, 8.0, 0.0))
	_add_box("ContainerAmber", Vector3(3.9, 1.35, -3.8), Vector3(2.45, 2.7, 5.8), Color(0.46, 0.24, 0.12), 0.70, 0.32, Vector3(0.0, -6.0, 0.0))
	_add_cylinder("BayLampPole", Vector3(-2.6, 2.3, 2.4), 0.08, 4.6, Color(0.20, 0.22, 0.25), 0.45, 0.75)
	_add_emissive_box("BaySodiumHead", Vector3(-2.2, 4.55, 2.4), Vector3(0.75, 0.14, 0.32), Color(1.0, 0.74, 0.30), 6.0)

	# Pickup Hauler with tarp-covered cargo bed & locked tie-down straps
	_add_procedural_hauler("PickupHauler", Vector3(0.0, 0.0, 0.0), -8.0, Color(0.20, 0.32, 0.40))

	# Distant red/blue Harbor Patrol warning bars sweeping across the fence line
	_add_emissive_box("PatrolBarRed", Vector3(-1.35, 1.52, -6.4), Vector3(0.52, 0.14, 0.16), Color(1.0, 0.14, 0.18), 7.0)
	_add_emissive_box("PatrolBarBlue", Vector3(-0.75, 1.52, -6.4), Vector3(0.52, 0.14, 0.16), Color(0.16, 0.48, 1.0), 7.0)

	_accent_light = OmniLight3D.new()
	_accent_light.name = "AccentLight"
	_accent_light.light_color = Color(1.0, 0.62, 0.26)
	_accent_light.light_energy = 2.9
	_accent_light.omni_range = 11.0
	_accent_light.position = Vector3(-1.6, 3.2, 1.6)
	_props_root.add_child(_accent_light)

	_add_silhouette("VinceSilhouette", Vector3(-1.48, 0.0, 0.42), 55.0)
	_add_silhouette("DevonSilhouette", Vector3(1.85, 0.0, -0.85), -62.0)


func _add_procedural_hauler(car_name: String, pos: Vector3, yaw_deg: float, paint: Color) -> void:
	var truck := Node3D.new()
	truck.name = car_name
	truck.position = pos
	truck.rotation_degrees.y = yaw_deg
	_props_root.add_child(truck)

	_add_box_to(truck, "Chassis", Vector3(0.0, 0.62, 0.0), Vector3(2.12, 0.62, 5.10), paint, 0.34, 0.48)
	_add_box_to(truck, "Cab", Vector3(0.0, 1.28, 0.95), Vector3(1.88, 0.72, 1.85), Color(0.06, 0.08, 0.11), 0.16, 0.25)
	_add_box_to(truck, "CargoTarp", Vector3(0.0, 1.24, -1.15), Vector3(1.94, 0.74, 2.45), Color(0.22, 0.26, 0.20), 0.84, 0.06)
	for sz: float in [-1.85, -1.15, -0.45]:
		_add_box_to(truck, "TarpStrap_%s" % str(sz), Vector3(0.0, 1.25, sz), Vector3(1.98, 0.78, 0.07), Color(0.72, 0.58, 0.24), 0.38, 0.78)
	for wx: float in [-1.02, 1.02]:
		for wz: float in [-1.62, 1.55]:
			_add_cylinder_to(truck, "Wheel_%s_%s" % [str(wx), str(wz)], Vector3(wx, 0.38, wz), 0.38, 0.28, Color(0.07, 0.07, 0.08), 0.88, 0.05, Vector3(0.0, 0.0, 90.0))
	_add_emissive_box_to(truck, "HeadlightL", Vector3(-0.74, 0.72, 2.56), Vector3(0.36, 0.16, 0.08), Color(0.95, 0.96, 1.0), 5.5)
	_add_emissive_box_to(truck, "HeadlightR", Vector3(0.74, 0.72, 2.56), Vector3(0.36, 0.16, 0.08), Color(0.95, 0.96, 1.0), 5.5)


func _add_emissive_box(node_name: String, pos: Vector3, sz: Vector3, emit_col: Color, energy: float) -> MeshInstance3D:
	return _add_emissive_box_to(_props_root, node_name, pos, sz, emit_col, energy)


func _add_emissive_box_to(parent: Node3D, node_name: String, pos: Vector3, sz: Vector3, emit_col: Color, energy: float) -> MeshInstance3D:
	var mi := _add_box_to(parent, node_name, pos, sz, emit_col, 0.2, 0.1)
	var mat := mi.material_override as StandardMaterial3D
	if mat != null:
		mat.emission_enabled = true
		mat.emission = emit_col
		mat.emission_energy_multiplier = energy
	return mi


func _add_procedural_car(car_name: String, pos: Vector3, yaw_deg: float, paint: Color, headlights_on: bool) -> void:
	var car := Node3D.new()
	car.name = car_name
	car.position = pos
	car.rotation_degrees.y = yaw_deg
	_props_root.add_child(car)

	_add_box_to(car, "Chassis", Vector3(0.0, 0.56, 0.0), Vector3(1.92, 0.58, 4.35), paint, 0.24, 0.58)
	_add_box_to(car, "Cabin", Vector3(0.0, 1.06, -0.35), Vector3(1.56, 0.50, 2.05), Color(0.05, 0.07, 0.10), 0.12, 0.25)
	_add_box_to(car, "HoodAccent", Vector3(0.0, 0.87, 1.05), Vector3(1.55, 0.06, 1.45), paint.lightened(0.06), 0.20, 0.65)
	for wx: float in [-0.94, 0.94]:
		for wz: float in [-1.35, 1.35]:
			_add_cylinder_to(car, "Wheel_%s_%s" % [str(wx), str(wz)], Vector3(wx, 0.34, wz), 0.34, 0.26, Color(0.07, 0.07, 0.08), 0.88, 0.05, Vector3(0.0, 0.0, 90.0))

	if headlights_on:
		var hl_mat := StandardMaterial3D.new()
		hl_mat.albedo_color = Color(0.96, 0.97, 1.0)
		hl_mat.emission_enabled = true
		hl_mat.emission = Color(0.92, 0.96, 1.0)
		hl_mat.emission_energy_multiplier = 6.0
		for hx: float in [-0.66, 0.66]:
			var lens := MeshInstance3D.new()
			lens.name = "HeadlightLens_%s" % str(hx)
			var b := BoxMesh.new()
			b.size = Vector3(0.36, 0.14, 0.08)
			lens.mesh = b
			lens.material_override = hl_mat
			lens.position = Vector3(hx, 0.66, 2.18)
			car.add_child(lens)

		var beam := SpotLight3D.new()
		beam.name = "HeadlightBeam"
		beam.light_color = Color(0.94, 0.97, 1.0)
		beam.light_energy = 4.0
		beam.spot_range = 16.0
		beam.spot_angle = 36.0
		beam.position = Vector3(0.0, 0.72, 2.25)
		beam.rotation_degrees = Vector3(-8.0, 180.0, 0.0)
		car.add_child(beam)


func _add_silhouette(sil_name: String, pos: Vector3, yaw_deg: float) -> void:
	var fig := Node3D.new()
	fig.name = sil_name
	fig.position = pos
	fig.rotation_degrees.y = yaw_deg
	_props_root.add_child(fig)
	var col := Color(0.07, 0.08, 0.10)
	_add_cylinder_to(fig, "Legs", Vector3(0.0, 0.45, 0.0), 0.16, 0.90, col, 0.85, 0.05)
	_add_box_to(fig, "Torso", Vector3(0.0, 1.18, 0.0), Vector3(0.48, 0.62, 0.24), col, 0.82, 0.05)
	var head := MeshInstance3D.new()
	head.name = "Head"
	var sp := SphereMesh.new()
	sp.radius = 0.135
	sp.height = 0.27
	head.mesh = sp
	var hm := StandardMaterial3D.new()
	hm.albedo_color = col
	hm.roughness = 0.82
	head.material_override = hm
	head.position = Vector3(0.0, 1.66, 0.0)
	fig.add_child(head)


func _add_box(node_name: String, pos: Vector3, sz: Vector3, col: Color, rough: float, metal: float, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	return _add_box_to(_props_root, node_name, pos, sz, col, rough, metal, rot_deg)


func _add_box_to(parent: Node3D, node_name: String, pos: Vector3, sz: Vector3, col: Color, rough: float, metal: float, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = rough
	mat.metallic = metal
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)
	return mi


func _add_cylinder(node_name: String, pos: Vector3, radius: float, height: float, col: Color, rough: float, metal: float, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	return _add_cylinder_to(_props_root, node_name, pos, radius, height, col, rough, metal, rot_deg)


func _add_cylinder_to(parent: Node3D, node_name: String, pos: Vector3, radius: float, height: float, col: Color, rough: float, metal: float, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = 12
	mi.mesh = cm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = rough
	mat.metallic = metal
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)
	return mi


func _vec3_from(v: Variant, fallback: Vector3) -> Vector3:
	if v is Vector3:
		return v as Vector3
	if v is Array:
		var arr := v as Array
		if arr.size() >= 3:
			return Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
	return fallback
