extends ActivityModule
class_name VehicleEntryAssistModule

## Universal Vehicle Entry & Exit Assist v1.1.0 for Iron Bay.
## Plug-in ActivityModule: zero frozen core edits, --disable-module=vehicle_entry_assist safe.
##
## Features:
##  1. Smooth Exit Settle: on in_vehicle -> on-foot transition, places the player at the first
##     unobstructed spot around the car (sides, ends, or roof) with a gentle outward step.
##  2. Universal F / E Entry & Exit:
##     - Extends core VehicleBody3D ("vehicles") entry radius to 6.8m (bumper-friendly!).
##     - Lets F / E enter & exit bay_shops Exotics (AeroVolt Flying EV), bay_motorsport GT-Rs &
##       Superbikes, bay_world_expansions Tanks/Humvee/Jets/Yachts, and bay_outer_expansion Saucer!
##     - GTA Street Carjack: pressing F / E near any TrafficCar in IronBayTraffic converts it on
##       the spot into a drivable GameVehicle3D and puts the player straight in the driver's seat!
##  3. Null-material hygiene: assigns a clean fallback material to frozen AmbientPools placeholder
##     meshes that lack a surface material, preventing renderer null-material warnings.

const VERSION: String = "1.1.0"

@export var exit_step_speed: float = 1.4
@export var side_offset_m: float = 2.3
@export var end_offset_m: float = 3.5

var _world: Node = null
var _player: CharacterBody3D = null
var _was_in_vehicle: bool = false
var _exit_cooldown_t: float = 0.0
var _last_vehicle: VehicleBody3D = null
var _near_assist: Dictionary = {}      # {kind, node, mod, name}
var _assist_prompt_shown: bool = false
var _hijack_pool_idx: int = 0
var _hijacked_cars: Array[VehicleBody3D] = []


func _init() -> void:
	module_id = "vehicle_entry_assist"
	display_name = "Universal Vehicle Entry & Exit Assist"
	version = VERSION


func register_world_nodes(root: Node) -> void:
	_world = root
	_player = null
	_was_in_vehicle = false
	_last_vehicle = null
	_near_assist = {}
	_hijacked_cars.clear()
	call_deferred("_post_bind")


func _post_bind() -> void:
	_cache_player()
	_fix_ambient_pool_null_materials()
	_upgrade_traffic_car_visuals()


func _physics_process(delta: float) -> void:
	if _exit_cooldown_t > 0.0:
		_exit_cooldown_t = maxf(0.0, _exit_cooldown_t - delta)
	if not is_instance_valid(_player):
		_cache_player()
		return
	var in_veh: bool = bool(_player.get("in_vehicle"))
	if in_veh:
		var v: Variant = _player.get("current_vehicle")
		if is_instance_valid(v) and v is VehicleBody3D:
			_last_vehicle = v as VehicleBody3D
		_clear_assist_prompt()
	elif _was_in_vehicle:
		_exit_cooldown_t = 0.40
		_settle_exit()
	_was_in_vehicle = in_veh

	if not in_veh and not _is_in_special_craft():
		_scan_universal_targets()
	else:
		_near_assist = {}
		_clear_assist_prompt()


func _unhandled_input(event: InputEvent) -> void:
	if get_tree().paused or not is_instance_valid(_player):
		return
	var pressed: bool = false
	if InputMap.has_action("interact_vehicle"):
		pressed = event.is_action_pressed("interact_vehicle", false)
	if not pressed and event is InputEventKey:
		var ke := event as InputEventKey
		pressed = ke.pressed and not ke.echo and (ke.keycode == KEY_F or ke.keycode == KEY_E)
	if not pressed:
		return

	# 1. If piloting a special plug-in craft, F/E dismounts cleanly!
	if _try_exit_special_craft():
		get_viewport().set_input_as_handled()
		return

	# 2. If already in a core vehicle OR just exited one on this exact keypress, let player_controller own it!
	if bool(_player.get("in_vehicle")) or _was_in_vehicle or _exit_cooldown_t > 0.0:
		return

	# 3. If player_controller already found a core vehicle within 5.0m, let it handle entry
	var core_near: Variant = _player.get("_nearby_vehicle")
	if is_instance_valid(core_near):
		return

	# 4. Otherwise enter our nearest universal target (extended core car, exotic, motorsport, base craft, saucer, or traffic car!)
	_scan_universal_targets()
	if not _near_assist.is_empty():
		if _enter_assist_target(_near_assist):
			get_viewport().set_input_as_handled()


# ======================================================================
# Universal Vehicle Scanning & Entry (F / E works on EVERY car!)
# ======================================================================

func _mod(mid: String) -> Node:
	var reg: Node = get_node_or_null("/root/ModuleRegistry")
	if reg != null and reg.has_method("get_module"):
		return reg.call("get_module", mid) as Node
	return null


func _is_in_special_craft() -> bool:
	var shops: Node = _mod("bay_shops")
	if is_instance_valid(shops):
		var ex: Variant = shops.get("_active_exotic")
		if is_instance_valid(ex) and ex.has_method("is_occupied") and bool(ex.call("is_occupied")):
			return true
	for mid in ["bay_motorsport", "bay_world_expansions"]:
		var m: Node = _mod(mid)
		if is_instance_valid(m):
			var ac: Variant = m.get("_active_craft")
			if is_instance_valid(ac) and ac.has_method("is_occupied") and bool(ac.call("is_occupied")):
				return true
	var ox: Node = _mod("bay_outer_expansion")
	if is_instance_valid(ox) and ("_saucer" in ox):
		var sd: Variant = ox.get("_saucer")
		if sd is Dictionary and bool((sd as Dictionary).get("occupied", false)):
			return true
	return false


func _try_exit_special_craft() -> bool:
	var shops: Node = _mod("bay_shops")
	if is_instance_valid(shops):
		var ex: Variant = shops.get("_active_exotic")
		if is_instance_valid(ex) and ex.has_method("is_occupied") and bool(ex.call("is_occupied")):
			ex.call("exit_car")
			shops.set("_active_exotic", null)
			return true
	for mid in ["bay_motorsport", "bay_world_expansions"]:
		var m: Node = _mod(mid)
		if is_instance_valid(m):
			var ac: Variant = m.get("_active_craft")
			if is_instance_valid(ac) and ac.has_method("is_occupied") and bool(ac.call("is_occupied")):
				ac.call("dismount")
				m.set("_active_craft", null)
				return true
	var ox: Node = _mod("bay_outer_expansion")
	if is_instance_valid(ox) and ("_saucer" in ox):
		var sd: Variant = ox.get("_saucer")
		if sd is Dictionary and bool((sd as Dictionary).get("occupied", false)):
			ox.call("_exit_saucer")
			return true
	return false


func _scan_universal_targets() -> void:
	_near_assist = {}
	if not is_instance_valid(_player):
		return
	if is_instance_valid(_player.get("_nearby_vehicle")):
		_clear_assist_prompt()
		return

	var ppos: Vector3 = _player.global_position
	var best_d: float = 999.0

	# A. Extended bumper-friendly check for core "vehicles" (5.0m..6.8m)
	for n in get_tree().get_nodes_in_group("vehicles"):
		if n is Node3D:
			var nd := n as Node3D
			var d: float = ppos.distance_to(nd.global_position)
			if d <= 6.8 and d < best_d:
				best_d = d
				_near_assist = {"kind": "core", "node": nd, "name": nd.name}

	# B. BayShops Exotic / Flying EV cars
	var shops: Node = _mod("bay_shops")
	if is_instance_valid(shops) and ("_spawned_cars" in shops):
		var sc: Variant = shops.get("_spawned_cars")
		if sc is Array:
			for c in (sc as Array):
				if is_instance_valid(c) and c is Node3D:
					var nd := c as Node3D
					var d: float = ppos.distance_to(nd.global_position)
					if d <= 5.8 and d < best_d:
						best_d = d
						_near_assist = {"kind": "exotic", "node": nd, "mod": shops, "name": str(nd.get("display_name"))}

	# C. BayMotorsport GT-Rs & Superbikes + BayWorldExpansions Tanks/Jets/Yachts
	for mid in ["bay_motorsport", "bay_world_expansions"]:
		var m: Node = _mod(mid)
		if is_instance_valid(m) and ("_craft_list" in m):
			var cl: Variant = m.get("_craft_list")
			if cl is Array:
				var lim: float = 7.2 if mid == "bay_world_expansions" else 5.8
				for c in (cl as Array):
					if is_instance_valid(c) and c is Node3D:
						var nd := c as Node3D
						var d: float = ppos.distance_to(nd.global_position)
						if d <= lim and d < best_d:
							best_d = d
							_near_assist = {"kind": "craft", "node": nd, "mod": m, "name": str(nd.get("display_name"))}

	# D. BayOuterExpansion Area-52 Prototype Saucer
	var ox: Node = _mod("bay_outer_expansion")
	if is_instance_valid(ox) and ("_saucer" in ox):
		var sd: Variant = ox.get("_saucer")
		if sd is Dictionary and (sd as Dictionary).has("root"):
			var sn: Variant = (sd as Dictionary)["root"]
			if is_instance_valid(sn) and sn is Node3D:
				var d: float = ppos.distance_to((sn as Node3D).global_position)
				if d <= 6.5 and d < best_d:
					best_d = d
					_near_assist = {"kind": "saucer", "node": sn as Node3D, "mod": ox, "name": "Area-52 Prototype Saucer"}

	# E. Street TrafficCars in IronBayTraffic (live GTA carjack!)
	if is_instance_valid(_world):
		var tr: Node = _world.find_child("IronBayTraffic", true, false)
		if tr != null:
			for c in tr.get_children():
				if c is RigidBody3D and (c as Node3D).visible:
					var nd := c as Node3D
					var d: float = ppos.distance_to(nd.global_position)
					if d <= 5.8 and d < best_d:
						best_d = d
						_near_assist = {"kind": "traffic", "node": nd, "name": "Street Car"}

	if not _near_assist.is_empty():
		var verb: String = "Hijack" if str(_near_assist["kind"]) == "traffic" else "Enter"
		_show_assist_prompt("Press F / E to %s %s" % [verb, str(_near_assist["name"])])
	else:
		_clear_assist_prompt()


func _enter_assist_target(tgt: Dictionary) -> bool:
	var kind: String = str(tgt.get("kind", ""))
	var nd: Node3D = tgt.get("node") as Node3D
	if not is_instance_valid(nd):
		return false
	_clear_assist_prompt()
	match kind:
		"core":
			if _player.has_method("_enter_vehicle"):
				_player.call("_enter_vehicle", nd)
				return true
		"exotic":
			var shops: Node = tgt.get("mod") as Node
			if nd.has_method("enter_car"):
				nd.call("enter_car", _player)
				if is_instance_valid(shops):
					shops.set("_active_exotic", nd)
				return true
		"craft":
			var m: Node = tgt.get("mod") as Node
			if nd.has_method("board"):
				nd.call("board", _player)
				if is_instance_valid(m):
					m.set("_active_craft", nd)
				return true
		"saucer":
			var ox: Node = tgt.get("mod") as Node
			if is_instance_valid(ox) and ox.has_method("pilot_area52_saucer"):
				ox.call("pilot_area52_saucer")
				return true
		"traffic":
			return _hijack_traffic_car(nd as RigidBody3D)
	return false


func _hijack_traffic_car(tc: RigidBody3D) -> bool:
	if not is_instance_valid(tc) or not is_instance_valid(_world):
		return false
	var vehicles_root: Node = _world.get_node_or_null("VehiclesRoot")
	if vehicles_root == null:
		vehicles_root = _world

	# Extract body color from the traffic car if available
	var paint_col := Color(0.84, 0.16, 0.18)
	for mi in tc.find_children("*", "MeshInstance3D", true, false):
		var mat: Material = (mi as MeshInstance3D).material_override
		if mat == null and (mi as MeshInstance3D).mesh != null and (mi as MeshInstance3D).mesh.get_surface_count() > 0:
			mat = (mi as MeshInstance3D).mesh.surface_get_material(0)
		if mat is StandardMaterial3D:
			var c: Color = (mat as StandardMaterial3D).albedo_color
			if c.s > 0.15 or c.v > 0.35:
				paint_col = c
				break

	var xf: Transform3D = tc.global_transform
	# Immediately strip physics collision & move AI TrafficCar out of physics space BEFORE spawning hijacked car!
	tc.visible = false
	tc.collision_layer = 0
	tc.collision_mask = 0
	tc.freeze = true
	var stow_xf := Transform3D(Basis.IDENTITY, Vector3(0.0, -45.0, 0.0))
	tc.global_transform = stow_xf
	PhysicsServer3D.body_set_state(tc.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, stow_xf)
	PhysicsServer3D.body_set_state(tc.get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)
	PhysicsServer3D.body_set_state(tc.get_rid(), PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
	tc.linear_velocity = Vector3.ZERO
	tc.angular_velocity = Vector3.ZERO
	if tc.has_signal("wrecked"):
		tc.emit_signal("wrecked", tc)
	# Re-enable TrafficCar physics after 0.5s so TrafficSpawner can cleanly recycle it later
	var restore_tw: Tween = create_tween()
	restore_tw.tween_interval(0.5)
	restore_tw.tween_callback(func():
		if is_instance_valid(tc):
			tc.collision_layer = 1
			tc.collision_mask = 1 | 2 | 16
			tc.freeze = false)

	# Create or reuse a lightweight drivable GameVehicle3D (cap pool at 3 to prevent memory growth)
	var veh: VehicleBody3D = null
	if _hijacked_cars.size() < 3:
		veh = _build_hijack_vehicle(paint_col)
		vehicles_root.add_child(veh)
		_hijacked_cars.append(veh)
	else:
		veh = _hijacked_cars[_hijack_pool_idx % _hijacked_cars.size()]
		_hijack_pool_idx += 1
		if not is_instance_valid(veh):
			veh = _build_hijack_vehicle(paint_col)
			vehicles_root.add_child(veh)
			_hijacked_cars[(_hijack_pool_idx - 1) % _hijacked_cars.size()] = veh

	# Align heading cleanly (TrafficCar faces -Z, GameVehicle3D faces +Z) at clean wheel clearance
	var fwd: Vector3 = -xf.basis.z
	fwd.y = 0.0
	var yaw: float = atan2(fwd.x, fwd.z) if fwd.length_squared() > 0.01 else 0.0
	var spawn_xf := Transform3D(Basis(Vector3.UP, yaw), Vector3(xf.origin.x, maxf(0.52, xf.origin.y + 0.34), xf.origin.z))
	veh.global_transform = spawn_xf
	PhysicsServer3D.body_set_state(veh.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, spawn_xf)
	PhysicsServer3D.body_set_state(veh.get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)
	PhysicsServer3D.body_set_state(veh.get_rid(), PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
	veh.linear_velocity = Vector3.ZERO
	veh.angular_velocity = Vector3.ZERO
	veh.reset_physics_interpolation()

	if _player.has_method("_enter_vehicle"):
		_player.call("_enter_vehicle", veh)
		var eb: Node = get_node_or_null("/root/EventBus")
		if eb != null and eb.has_method("notify"):
			eb.call("notify", "Hijacked Street Car! (F / E to exit)", 2.5)
		return true
	return false


func _build_hijack_vehicle(paint_col: Color) -> VehicleBody3D:
	var veh := GameVehicle3D.new()
	veh.name = "HijackedStreetCar_%02d" % (_hijacked_cars.size() + 1)
	veh.vehicle_id = "street_hijack_%02d" % (_hijacked_cars.size() + 1)
	veh.mass = 1380.0
	veh.collision_layer = 1
	veh.collision_mask = 1
	veh.add_to_group("vehicles")

	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(1.92, 1.05, 4.40)
	cs.shape = bs
	cs.position = Vector3(0.0, 0.72, 0.0)
	veh.add_child(cs)

	var body_m := StandardMaterial3D.new()
	body_m.albedo_color = paint_col
	body_m.roughness = 0.20
	body_m.metallic = 0.58
	body_m.clearcoat_enabled = true
	body_m.clearcoat = 1.0
	body_m.clearcoat_roughness = 0.03

	var trim_m := StandardMaterial3D.new()
	trim_m.albedo_color = Color(0.08, 0.09, 0.11)
	trim_m.roughness = 0.45
	trim_m.metallic = 0.55

	var glass_m := StandardMaterial3D.new()
	glass_m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass_m.albedo_color = Color(0.02, 0.03, 0.05, 0.82)
	glass_m.roughness = 0.05
	glass_m.metallic = 0.25

	var head_m := StandardMaterial3D.new()
	head_m.albedo_color = Color(1.0, 0.96, 0.86)
	head_m.emission_enabled = true
	head_m.emission = Color(1.0, 0.96, 0.86)
	head_m.emission_energy_multiplier = 2.8

	var tail_m := StandardMaterial3D.new()
	tail_m.albedo_color = Color(1.0, 0.08, 0.06)
	tail_m.emission_enabled = true
	tail_m.emission = Color(1.0, 0.08, 0.06)
	tail_m.emission_energy_multiplier = 2.4

	var wheel_m := StandardMaterial3D.new()
	wheel_m.albedo_color = Color(0.055, 0.055, 0.062)
	wheel_m.roughness = 0.92

	var rim_m := StandardMaterial3D.new()
	rim_m.albedo_color = Color(0.68, 0.71, 0.76)
	rim_m.roughness = 0.20
	rim_m.metallic = 0.90

	var mounted_glb: bool = false
	if ResourceLoader.exists("res://assets/models/vehicles/CarConcept.glb"):
		var ps: PackedScene = load("res://assets/models/vehicles/CarConcept.glb") as PackedScene
		if ps != null:
			var model: Node3D = ps.instantiate() as Node3D
			if model != null:
				model.name = "UpgradedHijackBody"
				model.position = Vector3(0.0, -0.02, 0.0)
				veh.add_child(model)
				_style_concept_car_instance(model, body_m, trim_m, glass_m, head_m, tail_m, true)
				mounted_glb = true

	if not mounted_glb:
		var bmesh := MeshInstance3D.new()
		var bbm := BoxMesh.new()
		bbm.size = Vector3(1.95, 0.72, 4.35)
		bmesh.mesh = bbm
		bmesh.material_override = body_m
		bmesh.position = Vector3(0.0, 0.62, 0.0)
		bmesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		veh.add_child(bmesh)

	var wmesh_res := CylinderMesh.new()
	wmesh_res.top_radius = 0.36
	wmesh_res.bottom_radius = 0.36
	wmesh_res.height = 0.24
	wmesh_res.radial_segments = 18
	var rmesh_res := CylinderMesh.new()
	rmesh_res.top_radius = 0.22
	rmesh_res.bottom_radius = 0.22
	rmesh_res.height = 0.256
	rmesh_res.radial_segments = 14
	for w in [["WheelFL", -0.88, 1.40, true], ["WheelFR", 0.88, 1.40, true], ["WheelRL", -0.88, -1.26, false], ["WheelRR", 0.88, -1.26, false]]:
		var vw := VehicleWheel3D.new()
		vw.name = str(w[0])
		vw.position = Vector3(float(w[1]), 0.36, float(w[2]))
		vw.use_as_steering = bool(w[3])
		vw.use_as_traction = not bool(w[3])
		vw.wheel_radius = 0.36
		vw.wheel_rest_length = 0.16
		vw.suspension_stiffness = 48.0
		vw.damping_compression = 0.75
		vw.damping_relaxation = 0.85
		vw.wheel_friction_slip = 3.1
		var wm := MeshInstance3D.new()
		wm.mesh = wmesh_res
		wm.material_override = wheel_m
		wm.rotation.z = PI * 0.5
		wm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		vw.add_child(wm)
		var rm := MeshInstance3D.new()
		rm.mesh = rmesh_res
		rm.material_override = rim_m
		rm.rotation.z = PI * 0.5
		rm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		vw.add_child(rm)
		veh.add_child(vw)
	return veh


func _style_concept_car_instance(model: Node3D, body_m: Material, trim_m: Material, glass_m: Material, head_m: Material, tail_m: Material, hide_wheels: bool) -> void:
	for nd in model.find_children("*", "Node3D", true, false):
		var nd_nm: String = str(nd.name).to_lower()
		if nd_nm.begins_with("wheel") or nd_nm.begins_with("axle"):
			if hide_wheels:
				(nd as Node3D).visible = false
			elif nd_nm.begins_with("wheelfront"):
				# Straighten Khronos 30-deg showroom turn so traffic wheels roll straight forward!
				var p: Vector3 = (nd as Node3D).position
				(nd as Node3D).transform = Transform3D(Basis.IDENTITY, p)
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		var nm: String = m.name.to_lower()
		var in_wheel: bool = false
		var pcur: Node = m.get_parent()
		while pcur != null and pcur != model:
			var pnm: String = str(pcur.name).to_lower()
			if pnm.begins_with("wheel") or pnm.begins_with("axle"):
				in_wheel = true
				break
			pcur = pcur.get_parent()
		if (hide_wheels and in_wheel) or nm.begins_with("interior") or nm.begins_with("engine") or nm.contains("khronos") or nm.contains("logo"):
			m.visible = false
			continue
		if in_wheel:
			m.visibility_range_end = 220.0
			continue
		if nm.contains("glass") or nm.contains("window") or nm.contains("windshield"):
			m.material_override = glass_m
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif nm.contains("headlight"):
			m.material_override = head_m
		elif nm.contains("taillight") or nm.contains("turnsignal"):
			m.material_override = tail_m
		elif nm.contains("body") or nm.contains("hood") or nm.contains("door") or nm.contains("roof") or nm.contains("panel"):
			m.material_override = body_m
		else:
			m.material_override = trim_m
		m.visibility_range_end = 220.0


func _upgrade_traffic_car_visuals() -> void:
	if not is_instance_valid(_world) or not ResourceLoader.exists("res://assets/models/vehicles/CarConcept.glb"):
		return
	var traffic_root: Node = _world.find_child("IronBayTraffic", true, false)
	if traffic_root == null:
		return
	var ps: PackedScene = load("res://assets/models/vehicles/CarConcept.glb") as PackedScene
	if ps == null:
		return
	var palette: Array[Color] = [
		Color(0.11, 0.12, 0.15),  # Graphite Obsidian
		Color(0.88, 0.90, 0.93),  # Glacier Pearl
		Color(0.48, 0.51, 0.56),  # Titanium Silver
		Color(0.08, 0.16, 0.32),  # Deep Midnight Navy
		Color(0.56, 0.07, 0.10),  # Metallic Cabernet
		Color(0.16, 0.24, 0.20),  # British Racing Slate
		Color(0.66, 0.56, 0.38),  # Champagne Bronze
	]
	var glass_m := StandardMaterial3D.new()
	glass_m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass_m.albedo_color = Color(0.02, 0.03, 0.05, 0.82)
	glass_m.roughness = 0.05
	glass_m.metallic = 0.25
	var trim_m := StandardMaterial3D.new()
	trim_m.albedo_color = Color(0.08, 0.09, 0.11)
	trim_m.roughness = 0.45
	trim_m.metallic = 0.55
	var head_m := StandardMaterial3D.new()
	head_m.albedo_color = Color(1.0, 0.96, 0.86)
	head_m.emission_enabled = true
	head_m.emission = Color(1.0, 0.96, 0.86)
	head_m.emission_energy_multiplier = 2.6
	var tail_m := StandardMaterial3D.new()
	tail_m.albedo_color = Color(1.0, 0.08, 0.06)
	tail_m.emission_enabled = true
	tail_m.emission = Color(1.0, 0.08, 0.06)
	tail_m.emission_energy_multiplier = 2.2
	var tire_m := StandardMaterial3D.new()
	tire_m.albedo_color = Color(0.05, 0.05, 0.055)
	tire_m.roughness = 0.92
	var rim_m := StandardMaterial3D.new()
	rim_m.albedo_color = Color(0.68, 0.71, 0.76)
	rim_m.roughness = 0.20
	rim_m.metallic = 0.88
	var tire_cyl := CylinderMesh.new()
	tire_cyl.top_radius = 0.35
	tire_cyl.bottom_radius = 0.35
	tire_cyl.height = 0.23
	tire_cyl.radial_segments = 16
	var rim_cyl := CylinderMesh.new()
	rim_cyl.top_radius = 0.21
	rim_cyl.bottom_radius = 0.21
	rim_cyl.height = 0.245
	rim_cyl.radial_segments = 12

	var idx: int = 0
	for child in traffic_root.get_children():
		if not (child is RigidBody3D):
			continue
		var car := child as RigidBody3D
		var old_body: Node3D = car.get_node_or_null("Body") as Node3D
		# Replace 3 out of every 4 chunky Kenney trucks with realistic clearcoat sedans/coupes,
		# and smooth-filter the remaining 1 in 4 utility pickups!
		if idx % 4 != 3:
			if old_body != null:
				for sub in old_body.get_children():
					sub.queue_free()
			else:
				old_body = Node3D.new()
				old_body.name = "Body"
				car.add_child(old_body)
			var paint_col: Color = palette[idx % palette.size()]
			var body_m := StandardMaterial3D.new()
			body_m.albedo_color = paint_col
			body_m.roughness = 0.20
			body_m.metallic = 0.28 if paint_col.get_luminance() > 0.6 else 0.62
			body_m.clearcoat_enabled = true
			body_m.clearcoat = 1.0
			body_m.clearcoat_roughness = 0.03
			var model: Node3D = ps.instantiate() as Node3D
			if model != null:
				# TrafficCar forward is -Z while CarConcept faces +Z -> rotate 180 deg on Y
				model.rotation_degrees.y = 180.0
				model.scale = Vector3(0.96, 0.96, 0.96)
				model.position = Vector3(0.0, 0.02, 0.0)
				old_body.add_child(model)
				_style_concept_car_instance(model, body_m, trim_m, glass_m, head_m, tail_m, true)
				for wpos in [Vector3(-0.86, 0.35, -1.36), Vector3(0.86, 0.35, -1.36), Vector3(-0.86, 0.35, 1.22), Vector3(0.86, 0.35, 1.22)]:
					var tm := MeshInstance3D.new()
					tm.mesh = tire_cyl
					tm.material_override = tire_m
					tm.position = wpos
					tm.rotation_degrees = Vector3(0.0, 0.0, 90.0)
					tm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					tm.visibility_range_end = 220.0
					old_body.add_child(tm)
					var rm := MeshInstance3D.new()
					rm.mesh = rim_cyl
					rm.material_override = rim_m
					rm.position = wpos
					rm.rotation_degrees = Vector3(0.0, 0.0, 90.0)
					rm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					rm.visibility_range_end = 220.0
					old_body.add_child(rm)
		elif old_body != null:
			for mi in old_body.find_children("*", "MeshInstance3D", true, false):
				var m := mi as MeshInstance3D
				if m.mesh == null:
					continue
				for si in range(m.mesh.get_surface_count()):
					var mat: Material = m.get_active_material(si)
					if mat is BaseMaterial3D:
						var dup := (mat as BaseMaterial3D).duplicate() as BaseMaterial3D
						dup.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
						dup.roughness = 0.28
						dup.metallic = 0.35
						dup.clearcoat_enabled = true
						dup.clearcoat = 0.85
						dup.clearcoat_roughness = 0.05
						m.set_surface_override_material(si, dup)
		idx += 1


func _show_assist_prompt(txt: String) -> void:
	_assist_prompt_shown = true
	var eb: Node = get_node_or_null("/root/EventBus")
	if eb != null and eb.has_signal("vehicle_prompt_changed"):
		eb.emit_signal("vehicle_prompt_changed", true, txt)


func _clear_assist_prompt() -> void:
	if not _assist_prompt_shown:
		return
	_assist_prompt_shown = false
	var eb: Node = get_node_or_null("/root/EventBus")
	if eb != null and eb.has_signal("vehicle_prompt_changed"):
		eb.emit_signal("vehicle_prompt_changed", false, "")


# ======================================================================
# Smooth Exit Settle + Frozen AmbientPools Null-Material Cleanup
# ======================================================================

func _fix_ambient_pool_null_materials() -> void:
	if not is_instance_valid(_world):
		return
	var fallback := StandardMaterial3D.new()
	fallback.albedo_color = Color(0.32, 0.35, 0.40)
	fallback.roughness = 0.72
	var stack: Array[Node] = [_world]
	var fixed: int = 0
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			if mi.mesh != null and mi.material_override == null:
				var needs_mat: bool = false
				for si in range(mi.mesh.get_surface_count()):
					if mi.get_surface_override_material(si) == null and mi.mesh.surface_get_material(si) == null:
						needs_mat = true
						break
				if needs_mat:
					mi.material_override = fallback
					fixed += 1
		for ch in cur.get_children():
			stack.append(ch)
	if fixed > 0:
		print("VehicleEntryAssist v%s: assigned fallback material to %d untextured placeholder meshes" % [VERSION, fixed])


func _cache_player() -> void:
	var root: Node = get_tree().current_scene
	if root == null:
		return
	_player = root.get_node_or_null("Player") as CharacterBody3D
	_was_in_vehicle = false
	_last_vehicle = null


func _settle_exit() -> void:
	if not is_instance_valid(_last_vehicle):
		return
	var veh: VehicleBody3D = _last_vehicle
	var b: Basis = veh.global_transform.basis
	var side: Vector3 = Vector3(b.x.x, 0.0, b.x.z).normalized()
	var fwd: Vector3 = Vector3(b.z.x, 0.0, b.z.z).normalized()
	var base: Vector3 = veh.global_position
	var ground_y: float = maxf(base.y - 0.3, -0.05)
	var candidates: Array[Vector3] = [
		base - side * side_offset_m,
		base + side * side_offset_m,
		base - fwd * end_offset_m,
		base + fwd * end_offset_m,
	]
	var space: PhysicsDirectSpaceState3D = _player.get_world_3d().direct_space_state
	var cap := CapsuleShape3D.new()
	cap.radius = 0.42
	cap.height = 1.78
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = cap
	q.collision_mask = 1
	q.exclude = [_player.get_rid()]
	for c in candidates:
		var spot := Vector3(c.x, ground_y + 0.05, c.z)
		q.transform = Transform3D(Basis.IDENTITY, spot + Vector3(0.0, 0.95, 0.0))
		if space.intersect_shape(q, 1).is_empty():
			_place(spot, (spot - base) * Vector3(1.0, 0.0, 1.0))
			return
	# boxed in on all four sides: stand on the roof
	_place(base + Vector3(0.0, 1.9, 0.0), Vector3.ZERO)


func _place(spot: Vector3, outward: Vector3) -> void:
	_player.global_position = spot
	var step: Vector3 = Vector3.ZERO
	if outward.length_squared() > 0.01:
		step = outward.normalized() * exit_step_speed
	_player.velocity = step
	_player.reset_physics_interpolation()
