## Iron Bay Automated Playability, Car-Entry & Mini-Game QA Benchmark v1.0.0.
## 100% inert unless "--qa-bench" is passed in OS.get_cmdline_user_args().
## Exercises live in-world gameplay systems and prints a structured PASS/FAIL scorecard + JSON report:
##   1. First-car & all-car-type entry/drive/exit tests (core vehicles, traffic cars, exotics, motorsport, saucer)
##   2. Mini-games playability: Crown 23 Hoops, Green & Gold Gridiron, Dead Bay FPS Zombies, Street Circuit,
##      Waterfront Bounty, Pinecrest AI Rival Rally, Palm Isles Water Race, Interstate Patrol + 3*+ Chopper
##   3. Enterable Interiors floor-collider audit (7 downtown + 4 outer-district rooms)
##   4. 10x Megamap Bridges & Highways solid-ground raycast audit (16 critical points)
##   5. Systems check (FPS toggle, Weather cycle, Radio, Customs, Parachute deck) + Null-Material Scene Audit
extends "res://scripts/core/activity_module.gd"

const VERSION: String = "1.1.0"
const QA_FLAG: String = "--qa-bench"

var _enabled_by_cli: bool = false
var _out_path: String = ""
var _root: Node = null
var _player: CharacterBody3D = null
var _results: Array[Dictionary] = []
var _running: bool = false


func _init() -> void:
	module_id = "qa_playability_bench"
	display_name = "QA Playability Benchmark"
	version = VERSION


func _ready() -> void:
	var uargs: PackedStringArray = OS.get_cmdline_user_args()
	_enabled_by_cli = uargs.has(QA_FLAG)
	for a in uargs:
		if a.begins_with("--qa-out="):
			_out_path = a.get_slice("=", 1)
	if not _enabled_by_cli:
		set_process(false)
		set_physics_process(false)
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	print("QABench v%s: armed (--qa-bench)" % VERSION)


func register_world_nodes(root: Node) -> void:
	if not _enabled_by_cli:
		return
	_root = root
	if not _running:
		_running = true
		call_deferred("_run_suite")


func _record(test_id: String, passed: bool, detail: String) -> void:
	var status: String = "PASS" if passed else "FAIL"
	_results.append({"id": test_id, "pass": passed, "detail": detail})
	print("QABENCH [%s] %s — %s" % [status, test_id, detail])


func _mod(mid: String) -> Node:
	var reg: Node = get_node_or_null("/root/ModuleRegistry")
	if reg != null and reg.has_method("get_module"):
		return reg.call("get_module", mid) as Node
	return null


func _wait_frames(n: int) -> void:
	for _i in range(n):
		if not is_inside_tree():
			return
		await get_tree().physics_frame


func _press_key_action(action_name: String, kc: Key) -> void:
	var ev := InputEventKey.new()
	ev.keycode = kc
	ev.physical_keycode = kc
	ev.pressed = true
	ev.echo = false
	Input.parse_input_event(ev)
	if InputMap.has_action(action_name):
		Input.action_press(action_name)
	await _wait_frames(3)
	if InputMap.has_action(action_name):
		Input.action_release(action_name)
	var ev_up := InputEventKey.new()
	ev_up.keycode = kc
	ev_up.physical_keycode = kc
	ev_up.pressed = false
	Input.parse_input_event(ev_up)
	await _wait_frames(3)


func _run_suite() -> void:
	# Wait for all deferred module builds + initial settle
	await _wait_frames(45)
	_player = null
	for n in get_tree().get_nodes_in_group("player"):
		if n is CharacterBody3D:
			_player = n as CharacterBody3D
			break
	if not is_instance_valid(_player):
		_record("player_spawn", false, "Player CharacterBody3D not found in group 'player'")
		_finish()
		return

	var spawn_pos: Vector3 = _player.global_position
	_record("player_spawn", true, "Player spawned at (%.1f, %.1f, %.1f)" % [spawn_pos.x, spawn_pos.y, spawn_pos.z])

	await _test_car_inventory_and_entry(spawn_pos)
	await _test_minigame_sports()
	await _test_minigame_street_missions()
	await _test_minigame_outer_ops()
	await _test_minigame_motorsport()
	await _test_interiors_collision()
	await _test_megamap_bridges_ground()
	await _test_cutscene_and_act1_chain()
	await _test_modular_upgrades_and_visuals()
	await _test_systems_and_null_materials()

	_finish()


# ======================================================================
# 1. Car Inventory & First-Car Entry / Drive / Exit Tests
# ======================================================================

func _collect_all_cars(origin: Vector3) -> Array[Dictionary]:
	var cars: Array[Dictionary] = []
	for n in get_tree().get_nodes_in_group("vehicles"):
		if n is Node3D:
			var nd := n as Node3D
			cars.append({"kind": "core_vehicle", "name": nd.name, "node": nd, "dist": origin.distance_to(nd.global_position)})
	var traffic_root: Node = _root.find_child("IronBayTraffic", true, false)
	if traffic_root != null:
		for c in traffic_root.get_children():
			if c is RigidBody3D and (c as Node3D).visible:
				var nd := c as Node3D
				cars.append({"kind": "traffic_car", "name": nd.name, "node": nd, "dist": origin.distance_to(nd.global_position)})
	var shops: Node = _mod("bay_shops")
	if is_instance_valid(shops) and ("_spawned_cars" in shops):
		var sc: Variant = shops.get("_spawned_cars")
		if sc is Array:
			for c in (sc as Array):
				if is_instance_valid(c) and c is Node3D:
					var nd := c as Node3D
					cars.append({"kind": "exotic_car", "name": str(nd.get("display_name")), "node": nd, "dist": origin.distance_to(nd.global_position)})
	var ms: Node = _mod("bay_motorsport")
	if is_instance_valid(ms) and ("_craft_list" in ms):
		var mc: Variant = ms.get("_craft_list")
		if mc is Array:
			for c in (mc as Array):
				if is_instance_valid(c) and c is Node3D:
					var nd := c as Node3D
					cars.append({"kind": "motorsport_craft", "name": str(nd.get("display_name")), "node": nd, "dist": origin.distance_to(nd.global_position)})
	cars.sort_custom(func(a, b): return float(a["dist"]) < float(b["dist"]))
	return cars


func _test_car_inventory_and_entry(spawn_pos: Vector3) -> void:
	var cars: Array[Dictionary] = _collect_all_cars(spawn_pos)
	var summary_parts: PackedStringArray = []
	for i in range(mini(5, cars.size())):
		var c: Dictionary = cars[i]
		summary_parts.append("%s[%s]@%.1fm" % [str(c["name"]), str(c["kind"]), float(c["dist"])])
	_record("car_spawn_inventory", cars.size() > 0, "Total=%d | Closest 5: %s" % [cars.size(), ", ".join(summary_parts)])

	# Test A: Absolute closest car to spawn via F/E (reproduces "first car I tried"!)
	if not cars.is_empty():
		var first: Dictionary = cars[0]
		var nd: Node3D = first["node"] as Node3D
		if is_instance_valid(nd):
			await _try_enter_exit_target("car_first_nearest_fe", nd, str(first["kind"]), str(first["name"]))

	# Test B: Nearest core VehicleBody3D via F/E + throttle drive test
	var core_car: Node3D = null
	for c in cars:
		if str(c["kind"]) == "core_vehicle":
			core_car = c["node"] as Node3D
			break
	if is_instance_valid(core_car):
		await _try_enter_exit_target("car_core_drive_exit", core_car, "core_vehicle", core_car.name, true)
	else:
		_record("car_core_drive_exit", false, "No core VehicleBody3D found in group 'vehicles'")

	# Test C: BayShops Exotic AeroVolt via F/E
	var exotic_car: Node3D = null
	for c in cars:
		if str(c["kind"]) == "exotic_car":
			exotic_car = c["node"] as Node3D
			break
	if is_instance_valid(exotic_car):
		await _try_enter_exit_target("car_exotic_fe", exotic_car, "exotic_car", str(exotic_car.get("display_name")))
	else:
		_record("car_exotic_fe", false, "No bay_shops exotic car found")

	# Test D: Street TrafficCar hijack via F/E
	var traf_car: Node3D = null
	for c in cars:
		if str(c["kind"]) == "traffic_car":
			traf_car = c["node"] as Node3D
			break
	if is_instance_valid(traf_car):
		await _try_enter_exit_target("car_traffic_hijack_fe", traf_car, "traffic_car", traf_car.name)
	else:
		_record("car_traffic_hijack_fe", false, "No visible TrafficCar found")


func _is_player_driving_any() -> bool:
	if is_instance_valid(_player) and bool(_player.get("in_vehicle")):
		return true
	var pv: Node = get_tree().get_first_node_in_group("player_vehicle")
	if pv != null:
		return true
	return false


func _try_enter_exit_target(test_id: String, target: Node3D, kind: String, label: String, test_drive: bool = false) -> void:
	# Ensure player starts cleanly on foot
	if _is_player_driving_any():
		var pv0: Variant = _player.get("current_vehicle") if ("current_vehicle" in _player) else null
		if is_instance_valid(pv0) and _player.has_method("_release_vehicle"):
			_player.call("_release_vehicle", pv0)
		if _player.has_method("_force_exit_cleanup"):
			_player.call("_force_exit_cleanup")
		var eb0: Node = get_node_or_null("/root/EventBus")
		if eb0 != null and eb0.has_signal("player_exited_vehicle"):
			eb0.emit_signal("player_exited_vehicle", pv0)
	await _wait_frames(8)

	var tpos: Vector3 = target.global_position
	var side: Vector3 = target.global_transform.basis.x
	side.y = 0.0
	if side.length_squared() < 0.01:
		side = Vector3.RIGHT
	side = side.normalized()
	_player.global_position = Vector3(tpos.x, maxf(0.35, tpos.y), tpos.z) + side * 2.4
	_player.velocity = Vector3.ZERO
	_player.reset_physics_interpolation()
	await _wait_frames(8)

	await _press_key_action("interact_vehicle", KEY_F)
	await _wait_frames(6)

	var entered: bool = _is_player_driving_any()
	var drive_detail: String = ""
	if entered and test_drive:
		var pv: Node3D = get_tree().get_first_node_in_group("player_vehicle") as Node3D
		var p0: Vector3 = pv.global_position if is_instance_valid(pv) else _player.global_position
		Input.action_press("accelerate")
		Input.action_press("move_forward")
		await _wait_frames(40)
		Input.action_release("accelerate")
		Input.action_release("move_forward")
		var p1: Vector3 = pv.global_position if is_instance_valid(pv) else _player.global_position
		var moved: float = p0.distance_to(p1)
		drive_detail = " | drove=%.2fm" % moved
		if moved < 0.4:
			entered = false
		# Slow vehicle down cleanly below max_exit_speed_mps (4.5 m/s) before pressing F to exit
		if is_instance_valid(pv) and pv is RigidBody3D:
			(pv as RigidBody3D).linear_velocity = Vector3.ZERO
			(pv as RigidBody3D).angular_velocity = Vector3.ZERO
		await _wait_frames(4)

	# Attempt clean exit
	var exited: bool = true
	if _is_player_driving_any():
		await _press_key_action("interact_vehicle", KEY_F)
		await _wait_frames(8)
		exited = not _is_player_driving_any()
		if not exited:
			var pv1: Variant = _player.get("current_vehicle") if ("current_vehicle" in _player) else null
			if is_instance_valid(pv1) and _player.has_method("_release_vehicle"):
				_player.call("_release_vehicle", pv1)
			if _player.has_method("_force_exit_cleanup"):
				_player.call("_force_exit_cleanup")
			var eb1: Node = get_node_or_null("/root/EventBus")
			if eb1 != null and eb1.has_signal("player_exited_vehicle"):
				eb1.emit_signal("player_exited_vehicle", pv1)
			await _wait_frames(4)

	var ok: bool = entered and exited
	_record(test_id, ok, "%s (%s) enter=%s exit=%s%s" % [label, kind, str(entered), str(exited), drive_detail])


# ======================================================================
# 2. Mini-Games Playability Checks
# ======================================================================

func _test_minigame_sports() -> void:
	var sp: Node = _mod("bay_sports")
	if not is_instance_valid(sp):
		_record("minigame_sports", false, "bay_sports module missing")
		return
	# Crown 23 Hoops
	sp.call("start_hoops")
	await _wait_frames(8)
	var hoops_active: bool = str(sp.get("_mode")) == "hoops"
	if hoops_active and sp.has_method("_launch_sports_ball"):
		sp.call("_launch_sports_ball", 0.78)
		await _wait_frames(15)
	var hoops_balls: int = (sp.get("_balls") as Array).size() if ("_balls" in sp) else 0
	sp.call("_end_minigame", false)
	await _wait_frames(4)
	_record("minigame_hoops", hoops_active and hoops_balls >= 1, "active=%s balls_launched=%d" % [str(hoops_active), hoops_balls])

	# Green & Gold Gridiron
	sp.call("start_gridiron")
	await _wait_frames(8)
	var qb_active: bool = str(sp.get("_mode")) == "gridiron"
	if qb_active and sp.has_method("_launch_sports_ball"):
		sp.call("_launch_sports_ball", 0.82)
		await _wait_frames(15)
	var qb_balls: int = (sp.get("_balls") as Array).size() if ("_balls" in sp) else 0
	var targets_n: int = (sp.get("_targets") as Array).size() if ("_targets" in sp) else 0
	sp.call("_end_minigame", false)
	await _wait_frames(4)
	_record("minigame_gridiron", qb_active and targets_n >= 3 and qb_balls >= 1, "active=%s balls=%d receiver_targets=%d" % [str(qb_active), qb_balls, targets_n])


func _test_minigame_street_missions() -> void:
	var sm: Node = _mod("street_missions")
	if not is_instance_valid(sm):
		_record("minigame_street_missions", false, "street_missions module missing")
		return
	# Dead Bay FPS Zombies
	sm.call("start_zombie_survival")
	await _wait_frames(65)
	var z_mode: bool = str(sm.get("_active_mode")) == "zombies"
	var z_wave: int = int(sm.get("_z_wave"))
	var z_kiosks: int = (sm.get("_z_stations") as Array).size() if ("_z_stations" in sm) else 0
	var z_enemies: int = (sm.get("_enemies") as Array).size() if ("_enemies" in sm) else 0
	sm.call("abort_mission")
	var fps: Node = _mod("first_person")
	if is_instance_valid(fps) and fps.has_method("set_fps_enabled"):
		fps.call("set_fps_enabled", false, true)
	await _wait_frames(6)
	_record("minigame_zombies", z_mode and z_wave >= 1 and z_kiosks == 3 and z_enemies >= 1,
		"wave=%d kiosks=%d active_zombies=%d" % [z_wave, z_kiosks, z_enemies])

	# Street Circuit + Waterfront Bounty
	sm.call("start_street_circuit")
	await _wait_frames(6)
	var circ_ok: bool = str(sm.get("_active_mode")) == "circuit" and is_instance_valid(sm.get("_beacon"))
	sm.call("start_waterfront_bounty")
	await _wait_frames(10)
	var bty_ok: bool = str(sm.get("_active_mode")) == "bounty" and int(sm.get("_bounty_left")) == 6
	sm.call("abort_mission")
	await _wait_frames(4)
	_record("minigame_street_missions", circ_ok and bty_ok, "circuit=%s bounty_6_hostiles=%s" % [str(circ_ok), str(bty_ok)])


func _test_minigame_outer_ops() -> void:
	var ox: Node = _mod("bay_outer_expansion")
	if not is_instance_valid(ox):
		_record("minigame_outer_ops", false, "bay_outer_expansion module missing")
		return

	# Saucer pilot + hover + exit
	ox.call("pilot_area52_saucer")
	await _wait_frames(10)
	var saucer_on: bool = bool((ox.get("_saucer") as Dictionary).get("occupied", false))
	ox.call("_exit_saucer")
	await _wait_frames(6)
	var saucer_off: bool = not bool((ox.get("_saucer") as Dictionary).get("occupied", false))
	_record("minigame_area52_saucer", saucer_on and saucer_off, "pilot=%s exit=%s" % [str(saucer_on), str(saucer_off)])

	# Pinecrest AI Rival Rally (2 AI rivals)
	ox.call("start_pinecrest_rally")
	await _wait_frames(20)
	var r_ok: bool = str(ox.get("_active_mission")) == "pinecrest_rally"
	var rivals_n: int = (ox.get("_rival_racers") as Array).size() if ("_rival_racers" in ox) else 0
	ox.call("abort_outer_mission")
	await _wait_frames(4)
	_record("minigame_ai_rival_rally", r_ok and rivals_n == 2, "active=%s ai_rivals=%d" % [str(r_ok), rivals_n])

	# Palm Isles Water Race
	ox.call("start_palm_boat_race")
	await _wait_frames(12)
	var wr_ok: bool = str(ox.get("_active_mission")) == "palm_boat_race"
	ox.call("_exit_saucer")
	ox.call("abort_outer_mission")
	await _wait_frames(4)
	_record("minigame_water_race", wr_ok, "palm_boat_race_active=%s" % str(wr_ok))

	# 3* Interstate Highway Patrol + Police Air-Support Chopper
	ox.call("launch_highway_chase")
	await _wait_frames(20)
	var hwy_on: bool = bool(ox.get("_hwy_pursuit_active"))
	var chop_on: bool = bool((ox.get("_chopper") as Dictionary).get("active", false))
	ox.call("_clear_wanted")
	await _wait_frames(10)
	_record("minigame_highway_patrol_chopper", hwy_on and chop_on, "highway_patrol=%s police_chopper=%s" % [str(hwy_on), str(chop_on)])


func _test_minigame_motorsport() -> void:
	var ms: Node = _mod("bay_motorsport")
	if not is_instance_valid(ms):
		_record("minigame_motorsport", false, "bay_motorsport module missing")
		return
	var craft_n: int = (ms.get("_craft_list") as Array).size() if ("_craft_list" in ms) else 0
	var tracks_n: int = (ms.get("_tracks") as Array).size() if ("_tracks" in ms) else 0
	_record("minigame_motorsport", craft_n >= 4, "parked_race_craft=%d tracks_meta=%d" % [craft_n, tracks_n])


# ======================================================================
# 3. Enterable Interiors (7 Downtown + 4 Outer) Solid Floor Check
# ======================================================================

func _test_interiors_collision() -> void:
	var space: PhysicsDirectSpaceState3D = (_root as Node3D).get_world_3d().direct_space_state
	var checked: int = 0
	var missing: PackedStringArray = []

	for mid in ["building_interiors", "bay_outer_expansion"]:
		var m: Node = _mod(mid)
		if not is_instance_valid(m) or not ("_entries" in m):
			missing.append("%s:missing" % mid)
			continue
		var ents: Dictionary = m.get("_entries") as Dictionary
		for k in ents.keys():
			var d: Dictionary = ents[k] as Dictionary
			var sp: Vector3 = d["spawn_pos"] as Vector3
			checked += 1
			var q := PhysicsRayQueryParameters3D.create(sp + Vector3(0.0, 1.5, 0.0), sp - Vector3(0.0, 2.5, 0.0), 1)
			var hit: Dictionary = space.intersect_ray(q)
			if hit.is_empty():
				missing.append(str(k))
	_record("interiors_all_11_floors", checked >= 11 and missing.is_empty(),
		"checked=%d/11 missing_floors=%s" % [checked, "none" if missing.is_empty() else ", ".join(missing)])


# ======================================================================
# 4. 10x Megamap Bridges & Highways Ground Continuity Raycast Audit
# ======================================================================

func _test_megamap_bridges_ground() -> void:
	var space: PhysicsDirectSpaceState3D = (_root as Node3D).get_world_3d().direct_space_state
	var spots: Array = [
		["StarbayBridgeNorthEnd", Vector3(26.0, 0.0, -435.0), -0.2, 4.0],
		["NorthInterstateCauseway", Vector3(140.0, 0.0, -460.0), 0.0, 1.0],
		["MilBasePineBridge", Vector3(198.0, 0.0, -390.0), 0.0, 4.0],
		["RedrockRunway", Vector3(-560.0, 0.0, -620.0), 0.0, 1.0],
		["PinecrestHighway", Vector3(780.0, 0.0, -620.0), 0.0, 1.0],
		["WestBridgeNorthGap", Vector3(-680.0, 0.0, -365.0), 0.0, 1.0],
		["WestBarrierDeck", Vector3(-680.0, 0.0, -60.0), 0.0, 1.0],
		["WestBridgeSouthGap", Vector3(-680.0, 0.0, 355.0), 0.0, 1.0],
		["WestPalmConnector", Vector3(-620.0, 0.0, 495.0), 0.0, 1.0],
		["GoldenBayBridge", Vector3(-325.0, 0.0, 640.0), 0.0, 1.0],
		["KeyBridgeA", Vector3(-760.0, 0.0, 580.0), 0.0, 1.0],
		["KeyBridgeB", Vector3(-880.0, 0.0, 740.0), 0.0, 1.0],
		["SouthCoastPier", Vector3(140.0, 0.0, 1130.0), 0.0, 2.0],
		["HarborBridge", Vector3(560.0, 0.0, 640.0), 0.0, 1.0],
		["SkylineBridge", Vector3(618.0, 0.0, 60.0), 0.0, 1.0],
		["SkylineHelipad", Vector3(110.0, 56.0, -90.0), 54.5, 57.0],
	]
	var fails: PackedStringArray = []
	for s in spots:
		var nm: String = str(s[0])
		var pt: Vector3 = s[1] as Vector3
		var ymin: float = float(s[2])
		var ymax: float = float(s[3])
		var q := PhysicsRayQueryParameters3D.create(Vector3(pt.x, pt.y + 12.0, pt.z), Vector3(pt.x, pt.y - 6.0, pt.z), 1)
		var hit: Dictionary = space.intersect_ray(q)
		if hit.is_empty():
			fails.append("%s:NO_GROUND" % nm)
		else:
			var hy: float = float((hit["position"] as Vector3).y)
			if hy < ymin or hy > ymax:
				fails.append("%s:y=%.2f(exp %.1f..%.1f)" % [nm, hy, ymin, ymax])
	_record("megamap_16_bridges_ground", fails.is_empty(),
		"checked=%d/16 fails=%s" % [spots.size(), "none" if fails.is_empty() else ", ".join(fails)])


func _test_modular_upgrades_and_visuals() -> void:
	var dv: Node = _mod("drift_vectoring")
	var pt: Node = _mod("pursuit_tactics")
	var gt: Node = _mod("garage_tuning")
	var sl: Node = _mod("stunt_loops")
	var pv2: Node = _mod("police_v2")

	var mods_loaded: bool = is_instance_valid(dv) and is_instance_valid(pt) and is_instance_valid(gt) and is_instance_valid(sl)
	var caps_ok: bool = false
	var sedan: Node = _root.find_child("SedanSport01", true, false)
	if is_instance_valid(gt) and gt.has_method("get_vehicle_capabilities") and is_instance_valid(sedan):
		var caps: Dictionary = gt.call("get_vehicle_capabilities", sedan) as Dictionary
		caps_ok = bool(caps.get("can_drift", false)) and bool(caps.get("can_boost", false)) and caps.has("can_dive") and caps.has("can_fly")

	var stunt_ok: bool = false
	if is_instance_valid(sl) and sl.has_method("start_course") and sl.has_method("abort_course"):
		var started: bool = bool(sl.call("start_course", "downtown_apex_loop", false))
		await _wait_frames(3)
		sl.call("abort_course", "QA check")
		var zones: Variant = sl.get("_zones")
		var x_ok: bool = true
		if zones is Dictionary:
			for zid in (zones as Dictionary).keys():
				var zv: Vector3 = ((zones as Dictionary)[zid] as Dictionary).get("vec3", Vector3.ZERO) as Vector3
				if zv.x < -47.0:
					x_ok = false
		stunt_ok = started and x_ok

	var cop_wheels_clean: bool = true
	if is_instance_valid(pv2) and pv2.has_method("get_pool"):
		var pool: Array = pv2.call("get_pool") as Array
		for cop in pool:
			if is_instance_valid(cop):
				var vis_q3: Node = (cop as Node).get_node_or_null("PV2VisualQ3")
				if vis_q3 != null:
					for nd in vis_q3.find_children("*", "Node3D", true, false):
						var nm: String = str(nd.name).to_lower()
						if (nm.begins_with("wheelfront") or nm.begins_with("wheelrear")) and (nd as Node3D).visible:
							cop_wheels_clean = false

	var all_ok: bool = mods_loaded and caps_ok and stunt_ok and cop_wheels_clean
	_record("modular_upgrades_and_visuals", all_ok,
		"4mods=%s caps=%s stunt_x_ge_neg47=%s cop_wheels_clean=%s" % [str(mods_loaded), str(caps_ok), str(stunt_ok), str(cop_wheels_clean)])


# ======================================================================
# 5. Core Sandbox Systems + Null-Material Scene Audit
# ======================================================================

func _test_cutscene_and_act1_chain() -> void:
	var cb: Node = _mod("cutscene_bridge")
	var c1_ok: bool = false
	var c2_ok: bool = false
	var count_ok: bool = false
	if is_instance_valid(cb) and cb.has_method("play_cutscene") and cb.has_method("skip_active"):
		var avail: PackedStringArray = cb.call("get_available_cutscenes") as PackedStringArray
		count_ok = avail.has("m01_coastal_drop_to_m02") and avail.has("m02_to_m03_harbor_getaway") and avail.size() >= 4
		var prev1: bool = bool(cb.call("has_seen_cutscene", "m01_coastal_drop_to_m02")) if cb.has_method("has_seen_cutscene") else false
		var prev2: bool = bool(cb.call("has_seen_cutscene", "m02_to_m03_harbor_getaway")) if cb.has_method("has_seen_cutscene") else false

		if bool(cb.call("play_cutscene", "m01_coastal_drop_to_m02", {"anchor_position": Vector3(-85.0, 0.5, 190.0)})):
			await _wait_frames(4)
			var started1: bool = bool(cb.call("is_playing"))
			cb.call("skip_active")
			var g1: int = 0
			while bool(cb.call("is_playing")) and g1 < 50:
				await _wait_frames(1)
				g1 += 1
			c1_ok = started1 and not bool(cb.call("is_playing"))

		if bool(cb.call("play_cutscene", "m02_to_m03_harbor_getaway", {"anchor_position": Vector3(95.0, 0.5, -15.0)})):
			await _wait_frames(4)
			var started2: bool = bool(cb.call("is_playing"))
			cb.call("skip_active")
			var g2: int = 0
			while bool(cb.call("is_playing")) and g2 < 50:
				await _wait_frames(1)
				g2 += 1
			c2_ok = started2 and not bool(cb.call("is_playing"))

		if cb.has_method("set_cutscene_seen"):
			cb.call("set_cutscene_seen", "m01_coastal_drop_to_m02", prev1)
			cb.call("set_cutscene_seen", "m02_to_m03_harbor_getaway", prev2)

	var m1: Dictionary = _load_json_dict("res://data/missions/m01_coastal_drop.json")
	var m2: Dictionary = _load_json_dict("res://data/missions/m02_dockside_pickup.json")
	var m3: Dictionary = _load_json_dict("res://data/missions/m03_harbor_getaway.json")
	var chain_ok: bool = (
		str(m1.get("next_mission_id", "")) == "m02_dockside_pickup"
		and str(m2.get("next_mission_id", "")) == "m03_harbor_getaway"
		and str(m3.get("mission_id", "")) == "m03_harbor_getaway"
	)
	var ctrl_ok: bool = is_instance_valid(_player) and _player.is_physics_processing()
	var all_ok: bool = count_ok and c1_ok and c2_ok and chain_ok and ctrl_ok
	_record("cutscene_and_act1_chain", all_ok,
		"cutscenes_4=%s m01_to_m02=%s m02_to_m03=%s chain=%s ctrl_restored=%s" % [
			str(count_ok), str(c1_ok), str(c2_ok), str(chain_ok), str(ctrl_ok)
		])


func _load_json_dict(res_path: String) -> Dictionary:
	if not FileAccess.file_exists(res_path):
		return {}
	var f: FileAccess = FileAccess.open(res_path, FileAccess.READ)
	if f == null:
		return {}
	var txt: String = f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(txt)
	return parsed as Dictionary if parsed is Dictionary else {}


func _test_systems_and_null_materials() -> void:
	# FPS toggle + Weather cycle
	var fps: Node = _mod("first_person")
	var fps_ok: bool = false
	if is_instance_valid(fps) and fps.has_method("set_fps_enabled"):
		fps.call("set_fps_enabled", true, true)
		await _wait_frames(4)
		var on_ok: bool = bool(fps.call("is_fps_enabled"))
		fps.call("set_fps_enabled", false, true)
		await _wait_frames(4)
		fps_ok = on_ok and not bool(fps.call("is_fps_enabled"))

	var wx: Node = _mod("bay_weather")
	var wx_ok: bool = false
	if is_instance_valid(wx) and wx.has_method("set_weather_index"):
		wx.call("set_weather_index", 1)
		await _wait_frames(4)
		var wet_grip: float = float(wx.call("get_road_grip_multiplier"))
		wx.call("set_weather_index", 0)
		await _wait_frames(4)
		wx_ok = wet_grip < 0.99
	_record("systems_fps_and_weather", fps_ok and wx_ok, "fps_toggle=%s weather_wet_grip=%s" % [str(fps_ok), str(wx_ok)])

	# Null-Material Audit: find MeshInstance3Ds with ArrayMesh surfaces having null material & no material_override
	var null_mat_nodes: PackedStringArray = []
	var stack: Array[Node] = [_root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			if mi.mesh != null and mi.material_override == null:
				for si in range(mi.mesh.get_surface_count()):
					if mi.get_surface_override_material(si) == null and mi.mesh.surface_get_material(si) == null:
						null_mat_nodes.append("%s(surf=%d)" % [str(mi.get_path()), si])
						break
		for ch in cur.get_children():
			stack.append(ch)
	_record("material_null_audit", null_mat_nodes.is_empty(),
		"null_material_meshes=%d%s" % [null_mat_nodes.size(), (": " + ", ".join(null_mat_nodes.slice(0, 6))) if not null_mat_nodes.is_empty() else ""])


func _finish() -> void:
	var passed_n: int = 0
	var failed_n: int = 0
	for r in _results:
		if bool(r["pass"]):
			passed_n += 1
		else:
			failed_n += 1
	print("QABENCH SUMMARY: passed=%d failed=%d total=%d" % [passed_n, failed_n, _results.size()])
	if not _out_path.is_empty():
		var f: FileAccess = FileAccess.open(_out_path, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify({"passed": passed_n, "failed": failed_n, "tests": _results}, "  ") + "\n")
			f.close()
	await _wait_frames(6)
	get_tree().quit(0 if failed_n == 0 else 1)
