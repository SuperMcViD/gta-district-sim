# res://modules/police_v2/police_v2_module.gd
## Iron Bay Police Cars v2 — Phase Q2 (Real VehicleBody3D cruisers + dismounting active officers
## who take aim, fire bursts, attempt close-range arrests, and run a full BUSTED/WASTED loop).
## Default ON; F7 toggles cleanly back to pursuit_director v1.7.
## --oldcops forces OFF for the current run only (does not modify user://police_v2.cfg).
extends "res://scripts/core/activity_module.gd"

const VERSION: String = "Q2.0"
const CFG_PATH: String = "user://police_v2.cfg"
const POOL_SIZE: int = 2
const OFFICERS_PER_CAR: int = 2
const ESCAPE_COOLDOWN_SEC: float = 15.0
const SIGHTLINE_RADIUS_M: float = 55.0
const LOOKUP_INTERVAL_SEC: float = 0.5
const MIN_REPOS_DIST_M: float = 80.0
const REPOS_COOLDOWN_SEC: float = 6.0

const DISMOUNT_RANGE_M: float = 24.0
const TACTICAL_STOP_RANGE_M: float = 17.5
const PLAYER_MAX_HP: float = 100.0
const PLAYER_REGEN_DELAY_SEC: float = 6.0
const PLAYER_REGEN_PER_SEC: float = 6.0
const ARREST_FILL_SEC: float = 2.2
const ARREST_DRAIN_PER_SEC: float = 0.75
const RECOVERY_HOLD_SEC: float = 2.3
const SAFE_RESPAWN_POS: Vector3 = Vector3(14.0, 0.35, -10.0)
const TRACER_POOL_SIZE: int = 16
const TRACER_LIFE: float = 0.095

const InterceptorScript = preload("res://modules/police_v2/pv2_interceptor.gd")
const DriverScript = preload("res://modules/police_v2/pv2_driver.gd")
const OfficerScript = preload("res://modules/police_v2/pv2_officer.gd")
const CheckScript = preload("res://modules/police_v2/pv2_check.gd")

var _enabled: bool = true
var _bound: bool = false
var _bind_root: Node = null
var _oldcops_flag: bool = false
var _copcheck_flag: bool = false
var _copdrive_only_flag: bool = false
var _paused_for_copdrive: bool = false

var _pursuit_director: Node = null
var _v17_saved_state: Dictionary = {}   # instance_id -> {"node": Node, "process_mode": int, "visible": Variant}
var _v17_disabled_by_us: bool = false

var _pool: Array[VehicleBody3D] = []
var _drivers: Array[RefCounted] = []
var _officers: Array[CharacterBody3D] = []
var _check: Node = null
var _route_pts: Array[Vector3] = []

var _wanted_controller: Node = null
var _player: Node3D = null
var _target_node: Node3D = null
var _target_override: Node3D = null
var _lookup_timer: float = 0.0
var _wanted_level: int = 0
var _pursuit_active: bool = false
var _evade_timer: float = 0.0
var _bounty_awarded_for_heat: bool = false
var _last_target_pos: Vector3 = Vector3.ZERO
var _est_target_vel: Vector3 = Vector3.ZERO
var _have_last_pos: bool = false

# Q2 Combat, Arrest, & Player Health / Armor state
var _lethal_authorized: bool = false
var _player_hp: float = PLAYER_MAX_HP
var _player_armor: float = 0.0
var _time_since_hit: float = 99.0
var _arrest_progress: float = 0.0
var _damage_flash_a: float = 0.0
var _recovering_outcome: String = ""   # "" | "busted" | "wasted"
var _recovery_timer: float = 0.0
var _arsenal_wired: bool = false

# Pooled officer tracers + damage thud audio
var _fx_root: Node3D = null
var _tracers: Array[MeshInstance3D] = []
var _tracer_t: Array[float] = []
var _tracer_i: int = 0
var _hit_sfx: AudioStreamPlayer = null

# HUD elements
var _hud_layer: CanvasLayer = null
var _pursuit_label: Label = null
var _last_hud_text: String = ""
var _damage_vignette: ColorRect = null
var _hp_card: PanelContainer = null
var _hp_bar: ProgressBar = null
var _hp_label: Label = null
var _armor_bar: ProgressBar = null
var _armor_label: Label = null
var _arrest_panel: PanelContainer = null
var _arrest_bar: ProgressBar = null
var _arrest_label: Label = null
var _outcome_panel: PanelContainer = null
var _outcome_title: Label = null
var _outcome_sub: Label = null


func _init() -> void:
	module_id = "police_v2"
	display_name = "Police Cars v2"
	version = VERSION


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var user_args: PackedStringArray = OS.get_cmdline_user_args()
	_copcheck_flag = user_args.has("--copcheck")
	_copdrive_only_flag = user_args.has("--copdrive-only")
	_oldcops_flag = user_args.has("--oldcops")

	_load_cfg()
	if _oldcops_flag:
		_enabled = false  # Current run only; do not overwrite CFG_PATH.

	print("PoliceV2 %s: module loaded (enabled=%s, oldcops=%s, copcheck=%s, user_dir=%s)" % [
		VERSION, str(_enabled), str(_oldcops_flag), str(_copcheck_flag),
		ProjectSettings.globalize_path("user://")])


func _exit_tree() -> void:
	if is_instance_valid(_hit_sfx):
		_hit_sfx.stop()
		_hit_sfx.stream = null


func register_world_nodes(root):
	_bind_root = root
	call_deferred("_bind_world_deferred")


func load_state(_data):
	pass


func save_state() -> Dictionary:
	return {"enabled": _enabled, "phase": "Q2"}


func is_police_v2_active() -> bool:
	return _enabled


func get_pool() -> Array[VehicleBody3D]:
	return _pool


func get_drivers() -> Array[RefCounted]:
	return _drivers


func get_officers() -> Array[CharacterBody3D]:
	return _officers


func get_player_hp() -> float:
	return _player_hp


func get_arrest_progress() -> float:
	return _arrest_progress


func is_busted_or_wasted() -> bool:
	return not _recovering_outcome.is_empty()


func set_paused_for_copdrive(paused: bool) -> void:
	_paused_for_copdrive = paused
	if paused:
		_stow_all_v2()
		_pursuit_active = false
		_hide_label()


func set_target_override(target: Node3D) -> void:
	_target_override = target
	_have_last_pos = false


func set_route_waypoints(pts: Array[Vector3]) -> void:
	_route_pts = pts


func toggle_police_v2() -> bool:
	_set_enabled(not _enabled, true)
	return _enabled


func _unhandled_input(event: InputEvent) -> void:
	if not _bound or not (event is InputEventKey):
		return
	var k: InputEventKey = event as InputEventKey
	if not k.pressed or k.echo or k.keycode != KEY_F7:
		return
	get_viewport().set_input_as_handled()
	_set_enabled(not _enabled, true)


func _bind_world_deferred() -> void:
	if _bound:
		return
	var root: Node = _bind_root if is_instance_valid(_bind_root) else get_tree().current_scene
	if root == null:
		return
	_bound = true
	_pursuit_director = _find_pursuit_director()
	_build_overlay_hud()
	_build_combat_fx(root)
	_build_pool(root)
	_wire_event_bus()
	_wire_arsenal()
	_print_compact_audit(root)

	if _enabled:
		_disable_v17_pursuit()
		print("PoliceV2: ON (Q2 active officers & arrest enabled)")
	else:
		_stow_all_v2()
		print("PoliceV2: OFF (old cops v1.7)")

	if _check == null:
		_check = CheckScript.new()
		_check.name = "PV2Check"
		add_child(_check)
	_check.call("setup", root, self, _pursuit_director, _copcheck_flag, _copdrive_only_flag)


func _build_pool(root: Node) -> void:
	if not _pool.is_empty():
		return
	var pool_root := Node3D.new()
	pool_root.name = "PoliceV2Pool"
	root.add_child(pool_root)
	for i in range(POOL_SIZE):
		var cop: VehicleBody3D = InterceptorScript.new() as VehicleBody3D
		cop.name = "PV2Interceptor_%02d" % i
		cop.set("unit_id", i)
		pool_root.add_child(cop)
		if cop.has_signal("cruiser_damaged"):
			cop.connect("cruiser_damaged", _on_cruiser_damaged)
		_pool.append(cop)
		var drv: RefCounted = DriverScript.new()
		_drivers.append(drv)

		for s in range(OFFICERS_PER_CAR):
			var off: CharacterBody3D = OfficerScript.new() as CharacterBody3D
			var oid: int = i * OFFICERS_PER_CAR + s
			off.name = "PV2Officer_%02d" % oid
			off.set("unit_id", oid)
			off.set("cruiser_slot", i)
			off.set("seat_side", -1.0 if s == 0 else 1.0)
			pool_root.add_child(off)
			off.connect("officer_fired", _on_officer_fired)
			off.connect("officer_downed", _on_officer_downed)
			_officers.append(off)


func _build_combat_fx(root: Node) -> void:
	if is_instance_valid(_fx_root):
		return
	_fx_root = Node3D.new()
	_fx_root.name = "PoliceV2CombatFX"
	root.add_child(_fx_root)

	var tmat := StandardMaterial3D.new()
	tmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tmat.albedo_color = Color(1.0, 0.48, 0.22, 0.94)
	tmat.emission_enabled = true
	tmat.emission = Color(1.0, 0.35, 0.14)
	tmat.emission_energy_multiplier = 3.8
	tmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var tmesh := BoxMesh.new()
	tmesh.size = Vector3(0.04, 0.04, 1.0)
	tmesh.material = tmat
	for i in range(TRACER_POOL_SIZE):
		var m := MeshInstance3D.new()
		m.mesh = tmesh
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.visible = false
		_fx_root.add_child(m)
		_tracers.append(m)
		_tracer_t.append(0.0)

	if DisplayServer.get_name() != "headless":
		var n: int = int(22050 * 0.11)
		var data := PackedByteArray()
		data.resize(n * 2)
		for i in range(n):
			var t: float = float(i) / 22050.0
			var s: float = sin(TAU * lerpf(130.0, 52.0, t / 0.11) * t) * exp(-t * 28.0) * 0.72
			data.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 32767.0))
		var wav := AudioStreamWAV.new()
		wav.format = AudioStreamWAV.FORMAT_16_BITS
		wav.mix_rate = 22050
		wav.stereo = false
		wav.data = data
		_hit_sfx = AudioStreamPlayer.new()
		_hit_sfx.name = "PlayerHitSFX"
		_hit_sfx.stream = wav
		_hit_sfx.volume_db = -3.0
		if AudioServer.get_bus_index(&"UI") >= 0:
			_hit_sfx.bus = &"UI"
		add_child(_hit_sfx)


func _set_enabled(on: bool, persist: bool) -> void:
	if on == _enabled and _bound:
		return
	_enabled = on
	if persist:
		_save_cfg()
	if _enabled:
		_disable_v17_pursuit()
		print("PoliceV2: ON")
		_toast("PoliceV2: ON (Active Officers)")
	else:
		_pursuit_active = false
		_stow_all_v2()
		_hide_label()
		_hide_combat_hud()
		_restore_v17_pursuit()
		print("PoliceV2: OFF (old cops v1.7)")
		_toast("PoliceV2: OFF (old cops v1.7)")


func _disable_v17_pursuit() -> void:
	if _v17_disabled_by_us:
		return
	if not is_instance_valid(_pursuit_director):
		_pursuit_director = _find_pursuit_director()
	if not is_instance_valid(_pursuit_director):
		print("PoliceV2: pursuit_director not found; continuing without fallback disable")
		return

	_v17_saved_state.clear()
	var targets: Array[Node] = [_pursuit_director]

	var arr: Variant = _pursuit_director.get("_interceptors")
	if arr is Array:
		for item in (arr as Array):
			if item is Node and is_instance_valid(item):
				targets.append(item as Node)

	var stack: Array[Node] = [get_tree().root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n.name.begins_with("PursuitInterceptor_") and not targets.has(n):
			targets.append(n)
		for c in n.get_children():
			stack.append(c)

	var lbl: Variant = _pursuit_director.get("_pursuit_label")
	if lbl is CanvasItem and is_instance_valid(lbl):
		targets.append(lbl as Node)

	for node in targets:
		if not is_instance_valid(node):
			continue
		var entry: Dictionary = {
			"node": node,
			"process_mode": node.process_mode,
			"has_visible": ("visible" in node),
			"visible": node.get("visible") if ("visible" in node) else null,
		}
		_v17_saved_state[node.get_instance_id()] = entry
		node.process_mode = Node.PROCESS_MODE_DISABLED
		if "visible" in node:
			node.set("visible", false)

	_v17_disabled_by_us = true


func _restore_v17_pursuit() -> void:
	if not _v17_disabled_by_us:
		return
	for id in _v17_saved_state.keys():
		var entry: Dictionary = _v17_saved_state[id] as Dictionary
		var node: Variant = entry.get("node")
		if is_instance_valid(node) and node is Node:
			var n: Node = node as Node
			n.process_mode = int(entry.get("process_mode", Node.PROCESS_MODE_INHERIT))
			if bool(entry.get("has_visible", false)) and "visible" in n:
				n.set("visible", entry.get("visible"))
	_v17_saved_state.clear()
	_v17_disabled_by_us = false


func _stow_all_v2() -> void:
	for i in range(_pool.size()):
		if is_instance_valid(_pool[i]):
			_pool[i].call("stow")
		if i < _drivers.size():
			_drivers[i].call("reset")
	for off in _officers:
		if is_instance_valid(off):
			off.call("stow")
	_arrest_progress = 0.0
	_lethal_authorized = false


func _officers_allowed() -> bool:
	return not _copcheck_flag and not _copdrive_only_flag and not _paused_for_copdrive and not is_instance_valid(_target_override)


# ======================================================================
# Physics loop (Q2: AWD cruisers + dismounting active officers + arrest)
# ======================================================================

func _process(delta: float) -> void:
	if not _bound:
		return
	_tick_tracers(delta)
	if _damage_flash_a > 0.0:
		_damage_flash_a = maxf(0.0, _damage_flash_a - delta * 2.4)
		if is_instance_valid(_damage_vignette):
			_damage_vignette.color.a = _damage_flash_a


func _physics_process(delta: float) -> void:
	if not _bound or not _enabled or _paused_for_copdrive:
		return

	_lookup_timer -= delta
	if _lookup_timer <= 0.0:
		_lookup_timer = LOOKUP_INTERVAL_SEC
		_refresh_lookups()
		if not _arsenal_wired:
			_wire_arsenal()

	# Handle BUSTED / WASTED recovery banner countdown
	if not _recovering_outcome.is_empty():
		_recovery_timer -= delta
		if _recovery_timer <= 0.0:
			_finish_outcome_recovery()
		return

	# Out-of-combat player health regen
	_time_since_hit += delta
	if _player_hp < PLAYER_MAX_HP and _time_since_hit >= PLAYER_REGEN_DELAY_SEC:
		_player_hp = minf(PLAYER_MAX_HP, _player_hp + PLAYER_REGEN_PER_SEC * delta)
	_refresh_hp_hud()

	_read_wanted_level()
	_resolve_target()
	_update_target_velocity(delta)

	if _wanted_level <= 0 or not is_instance_valid(_target_node):
		if _pursuit_active:
			_end_pursuit(false)
		_arrest_progress = maxf(0.0, _arrest_progress - delta * 2.0)
		_refresh_arrest_hud(false)
		return

	if _wanted_level >= 2:
		_lethal_authorized = true

	if not _pursuit_active:
		_start_pursuit()
	else:
		_top_up_pool()

	var target_pos: Vector3 = _target_node.global_position
	var target_vel: Vector3 = _get_target_velocity()
	var target_spd: float = Vector2(target_vel.x, target_vel.z).length()
	var player_in_vehicle: bool = is_instance_valid(_player) and ("in_vehicle" in _player) and bool(_player.get("in_vehicle"))
	var player_on_foot: bool = (_target_override == null and is_instance_valid(_player) and _target_node == _player)
	var target_rid: RID = (_target_node as CollisionObject3D).get_rid() if _target_node is CollisionObject3D else RID()
	var top_speed: float = 36.0 + float(_wanted_level) * 1.5
	var any_visual: bool = false
	var allow_dismount: bool = _officers_allowed()
	var cruiser_rids: Array[RID] = _get_cruiser_rids()

	for i in range(_pool.size()):
		var cop: VehicleBody3D = _pool[i]
		if not is_instance_valid(cop) or bool(cop.get("is_stowed")):
			continue
		cop.call("tick_cooldowns", delta)
		var gap: float = cop.global_position.distance_to(target_pos)
		if gap <= SIGHTLINE_RADIUS_M:
			any_visual = true

		var active_foot_for_car: int = _count_active_officers_for_slot(i)
		var can_dismount_here: bool = allow_dismount and (player_on_foot or target_spd < 3.0) and gap <= DISMOUNT_RANGE_M

		if active_foot_for_car > 0:
			# Cruiser holds tactical block position with lights flashing while officers operate on foot
			cop.engine_force = 0.0
			cop.brake = 95.0
			cop.steering = move_toward(cop.steering, 0.0, delta * 3.0)
			cop.set_meta("pv2_state", "officers_deployed")
			# Deploy partner if wanted escalated to 2★+
			if _wanted_level >= 2 and gap <= DISMOUNT_RANGE_M + 8.0:
				_deploy_officers_from_slot(i, cop, target_pos)
		elif can_dismount_here and gap <= TACTICAL_STOP_RANGE_M:
			# Pull to a sharp tactical stop, then step out!
			cop.engine_force = 0.0
			cop.brake = 102.0
			cop.steering = move_toward(cop.steering, 0.0, delta * 3.0)
			cop.set_meta("pv2_state", "stopping_to_dismount")
			var car_spd: float = Vector2(cop.linear_velocity.x, cop.linear_velocity.z).length()
			if car_spd < 6.5:
				_deploy_officers_from_slot(i, cop, target_pos)
		else:
			var drv: RefCounted = _drivers[i]
			if bool(cop.call("can_reposition")) and bool(drv.call("needs_reposition", cop, gap, target_pos.y)):
				_try_reposition_out_of_view(cop, i, target_pos, target_vel)
			drv.call("drive_step", cop, target_pos, target_vel, top_speed, player_on_foot, target_rid, _route_pts, delta)

	# Step active on-foot officers
	var any_arresting: bool = false
	var active_officers_total: int = 0
	var player_pos: Vector3 = _player.global_position if is_instance_valid(_player) else target_pos
	for off in _officers:
		if not is_instance_valid(off):
			continue
		var slot: int = int(off.get("cruiser_slot"))
		var cruiser: Node3D = _pool[slot] if slot >= 0 and slot < _pool.size() else null
		off.call("step_ai", player_pos, player_in_vehicle, target_spd, _wanted_level, _lethal_authorized, cruiser, cruiser_rids, delta)
		if not bool(off.get("is_stowed")) and str(off.get("state")) != "downed":
			active_officers_total += 1
			if bool(off.get("has_visual")):
				any_visual = true
			if bool(off.get("is_arresting")):
				any_arresting = true

	# Update Arrest ("BUSTED") meter
	if allow_dismount and any_arresting:
		_arrest_progress = minf(1.0, _arrest_progress + delta / ARREST_FILL_SEC)
		_refresh_arrest_hud(true)
		if _arrest_progress >= 1.0:
			_trigger_outcome("busted")
			return
	else:
		_arrest_progress = maxf(0.0, _arrest_progress - delta * ARREST_DRAIN_PER_SEC)
		_refresh_arrest_hud(_arrest_progress > 0.02)

	# Keep WantedController from silently decaying while officers/cruisers have active visual!
	if any_visual:
		if is_instance_valid(_wanted_controller) and ("_time_since_crime" in _wanted_controller):
			_wanted_controller.set("_time_since_crime", 0.0)
		_evade_timer = ESCAPE_COOLDOWN_SEC
		if active_officers_total > 0:
			var mode_str: String = "OPEN FIRE!" if _lethal_authorized else "HANDS UP!"
			_update_hud("IRON BAY PD ON FOOT (%d★ | %d OFFICERS) — %s" % [_wanted_level, active_officers_total, mode_str], Color(1.0, 0.24, 0.28))
		else:
			_update_hud("PURSUIT ACTIVE (%d★) — BREAK SIGHTLINE!" % _wanted_level, Color(1.0, 0.25, 0.35))
	else:
		_evade_timer -= delta
		_update_hud("EVADING (%d★) — %.1fs" % [_wanted_level, maxf(0.0, _evade_timer)], Color(0.25, 0.9, 1.0))
		if _evade_timer <= 0.0:
			_end_pursuit(true)


func _count_active_officers_for_slot(slot: int) -> int:
	var n: int = 0
	for off in _officers:
		if is_instance_valid(off) and int(off.get("cruiser_slot")) == slot and not bool(off.get("is_stowed")):
			if str(off.get("state")) != "downed":
				n += 1
	return n


func _deploy_officers_from_slot(slot: int, cruiser: Node3D, target_pos: Vector3) -> void:
	var want_count: int = 2 if _wanted_level >= 2 else 1
	var deployed: int = _count_active_officers_for_slot(slot)
	for off in _officers:
		if deployed >= want_count:
			break
		if is_instance_valid(off) and int(off.get("cruiser_slot")) == slot and bool(off.call("is_ready_to_redeploy")):
			off.call("deploy_from_cruiser", cruiser, target_pos, _wanted_level)
			deployed += 1


func _get_cruiser_rids() -> Array[RID]:
	var out: Array[RID] = []
	for cop in _pool:
		if is_instance_valid(cop):
			out.append(cop.get_rid())
	for off in _officers:
		if is_instance_valid(off):
			out.append(off.get_rid())
	return out


# ======================================================================
# Combat Callbacks, Damage, BUSTED & WASTED Recovery
# ======================================================================

func _on_arsenal_weapon_fired(_weapon_id: String) -> void:
	if not _pursuit_active or not _officers_allowed():
		return
	# Firing a weapon while wanted immediately authorizes police return fire
	if _wanted_level >= 1:
		_lethal_authorized = true


func _on_cruiser_damaged(cop: VehicleBody3D, _amount: float) -> void:
	_lethal_authorized = true
	if _officers_allowed() and is_instance_valid(_target_node):
		var gap: float = cop.global_position.distance_to(_target_node.global_position)
		if gap <= 38.0:
			var slot: int = int(cop.get("unit_id"))
			_deploy_officers_from_slot(slot, cop, _target_node.global_position)


func _on_officer_fired(_officer: CharacterBody3D, from_pos: Vector3, to_pos: Vector3, hit_player: bool, damage: float) -> void:
	_spawn_tracer(from_pos, to_pos)
	if hit_player and _recovering_outcome.is_empty():
		_damage_player(damage)


func _on_officer_downed(_officer: CharacterBody3D) -> void:
	_lethal_authorized = true
	_toast("Officer down! +Ammo picked up")
	if is_instance_valid(_wanted_controller) and _wanted_controller.has_method("add_heat"):
		_wanted_controller.call("add_heat", 65.0)
	var reg: Node = get_node_or_null("/root/ModuleRegistry")
	if reg != null and reg.has_method("get_module"):
		var ars: Variant = reg.call("get_module", "arsenal")
		if ars is Node and (ars as Node).has_method("add_ammo_bonus"):
			(ars as Node).call("add_ammo_bonus", 1.0)


func _damage_player(amount: float) -> void:
	if not _recovering_outcome.is_empty() or amount <= 0.0:
		return
	var rem: float = amount
	if _player_armor > 0.0:
		var absorbed: float = minf(_player_armor, rem)
		_player_armor -= absorbed
		rem -= absorbed
	_player_hp = maxf(0.0, _player_hp - rem)
	_time_since_hit = 0.0
	_damage_flash_a = clampf(_damage_flash_a + 0.38, 0.25, 0.58)
	if is_instance_valid(_damage_vignette):
		_damage_vignette.color.a = _damage_flash_a
	if is_instance_valid(_hit_sfx):
		_hit_sfx.pitch_scale = randf_range(0.9, 1.1)
		_hit_sfx.play()
	_refresh_hp_hud()
	if _player_hp <= 0.0:
		_trigger_outcome("wasted")


func _trigger_outcome(kind: String) -> void:
	if not _recovering_outcome.is_empty():
		return
	_recovering_outcome = kind
	_recovery_timer = RECOVERY_HOLD_SEC
	_pursuit_active = false
	_arrest_progress = 0.0
	_stow_all_v2()
	_hide_label()
	_refresh_arrest_hud(false)

	var fine: int = 250
	var sm: Node = get_node_or_null("/root/SaveManager")
	if sm != null and sm.has_method("spend_cash"):
		sm.call("spend_cash", fine)

	if is_instance_valid(_wanted_controller):
		if _wanted_controller.has_method("clear_wanted"):
			_wanted_controller.call("clear_wanted")
		elif _wanted_controller.has_method("set_wanted_level"):
			_wanted_controller.call("set_wanted_level", 0)

	if is_instance_valid(_player):
		_player.set_physics_process(false)
		_player.set_process_unhandled_input(false)
		if _player is CharacterBody3D:
			(_player as CharacterBody3D).velocity = Vector3.ZERO

	if is_instance_valid(_outcome_panel):
		if kind == "busted":
			_outcome_title.text = "B U S T E D"
			_outcome_title.add_theme_color_override("font_color", Color(0.28, 0.62, 1.0))
			_outcome_sub.text = "Arrested by Iron Bay PD  •  Bail -$%d" % fine
		else:
			_outcome_title.text = "W A S T E D"
			_outcome_title.add_theme_color_override("font_color", Color(1.0, 0.24, 0.24))
			_outcome_sub.text = "Dropped in shootout  •  Hospital -$%d" % fine
		_outcome_panel.visible = true
	print("PoliceV2 %s: player %s (fine=$%d)" % [VERSION, kind.to_upper(), fine])


func _finish_outcome_recovery() -> void:
	_recovering_outcome = ""
	_player_hp = PLAYER_MAX_HP
	_time_since_hit = 99.0
	_damage_flash_a = 0.0
	if is_instance_valid(_damage_vignette):
		_damage_vignette.color.a = 0.0
	if is_instance_valid(_outcome_panel):
		_outcome_panel.visible = false

	if is_instance_valid(_player):
		# If player was busted inside a vehicle, release the vehicle cleanly
		if ("in_vehicle" in _player) and bool(_player.get("in_vehicle")):
			var veh: Variant = _player.get("current_vehicle")
			if veh is Node3D and is_instance_valid(veh):
				if _player.has_method("_release_vehicle"):
					_player.call("_release_vehicle", veh)
				elif (veh as Node).has_method("set_player_controlled"):
					(veh as Node).call("set_player_controlled", false)
			if _player.has_method("_force_exit_cleanup"):
				_player.call("_force_exit_cleanup")
		_player.global_position = SAFE_RESPAWN_POS
		if _player is CharacterBody3D:
			(_player as CharacterBody3D).velocity = Vector3.ZERO
		_player.reset_physics_interpolation()
		_player.set_physics_process(true)
		_player.set_process_unhandled_input(true)
	_refresh_hp_hud()


func _spawn_tracer(from: Vector3, to: Vector3) -> void:
	if _tracers.is_empty():
		return
	var length: float = from.distance_to(to)
	if length < 0.25:
		return
	var m: MeshInstance3D = _tracers[_tracer_i]
	_tracer_t[_tracer_i] = TRACER_LIFE
	_tracer_i = (_tracer_i + 1) % _tracers.size()
	var mid: Vector3 = (from + to) * 0.5
	var dir: Vector3 = (to - from).normalized()
	var up: Vector3 = Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.99 else Vector3.FORWARD
	m.global_transform = Transform3D(Basis.looking_at(to - from, up), mid)
	m.scale = Vector3(1.0, 1.0, length)
	m.visible = true


func _tick_tracers(delta: float) -> void:
	for i in range(_tracers.size()):
		if _tracer_t[i] > 0.0:
			_tracer_t[i] -= delta
			if _tracer_t[i] <= 0.0:
				_tracers[i].visible = false


# ======================================================================
# Pursuit Pool Management
# ======================================================================

func _start_pursuit() -> void:
	_pursuit_active = true
	_bounty_awarded_for_heat = false
	_evade_timer = ESCAPE_COOLDOWN_SEC
	_lethal_authorized = (_wanted_level >= 2)
	var target_pos: Vector3 = _target_node.global_position
	var target_vel: Vector3 = _get_target_velocity()
	var active_count: int = clampi(_wanted_level, 1, POOL_SIZE)
	for i in range(POOL_SIZE):
		if i < active_count:
			_deploy_cop_initial(_pool[i], i, target_pos, target_vel)
		else:
			_pool[i].call("stow")
			_drivers[i].call("reset")


func _top_up_pool() -> void:
	var active_count: int = clampi(_wanted_level, 1, POOL_SIZE)
	var target_pos: Vector3 = _target_node.global_position
	var target_vel: Vector3 = _get_target_velocity()
	for i in range(POOL_SIZE):
		if i < active_count:
			if bool(_pool[i].get("is_stowed")):
				_deploy_cop_initial(_pool[i], i, target_pos, target_vel)
		else:
			if not bool(_pool[i].get("is_stowed")):
				_pool[i].call("stow")
				_drivers[i].call("reset")


func _deploy_cop_initial(cop: VehicleBody3D, slot: int, target_pos: Vector3, target_vel: Vector3) -> void:
	var spot: Dictionary = _find_spawn_spot(cop, slot, target_pos, target_vel, true)
	if not bool(spot.get("ok", false)):
		spot = _find_spawn_spot(cop, slot, target_pos, target_vel, false)
	var pos: Vector3 = spot.get("pos", target_pos + Vector3(0.0, 0.1, 85.0)) as Vector3
	var face: Vector3 = spot.get("dir", target_pos - pos) as Vector3
	_drivers[slot].call("reset")
	cop.call("deploy_at", pos, face)
	cop.call("mark_repositioned", REPOS_COOLDOWN_SEC)


func _try_reposition_out_of_view(cop: VehicleBody3D, slot: int, target_pos: Vector3, target_vel: Vector3) -> void:
	var cam: Camera3D = get_viewport().get_camera_3d() if get_viewport() != null else null
	if cam != null:
		if not _is_hidden_and_far(cam, cop.global_position):
			return
	var spot: Dictionary = _find_spawn_spot(cop, slot, target_pos, target_vel, true)
	if not bool(spot.get("ok", false)):
		return
	var new_pos: Vector3 = spot["pos"] as Vector3
	if cam != null and not _is_hidden_and_far(cam, new_pos):
		return
	var face: Vector3 = spot["dir"] as Vector3
	_drivers[slot].call("reset")
	cop.call("deploy_at", new_pos, face)
	cop.call("mark_repositioned", REPOS_COOLDOWN_SEC)


func _is_hidden_and_far(cam: Camera3D, world_pos: Vector3) -> bool:
	var d: float = cam.global_position.distance_to(world_pos)
	if d < MIN_REPOS_DIST_M:
		return false
	if d <= 250.0 and cam.is_position_in_frustum(world_pos):
		return false
	return true


func _find_spawn_spot(cop: VehicleBody3D, slot: int, target_pos: Vector3, target_vel: Vector3, require_hidden: bool) -> Dictionary:
	var cam: Camera3D = get_viewport().get_camera_3d() if get_viewport() != null else null
	var fwd: Vector3 = Vector3(target_vel.x, 0.0, target_vel.z)
	if fwd.length_squared() < 4.0:
		fwd = -_target_node.global_transform.basis.z
		fwd.y = 0.0
	if fwd.length_squared() < 0.01:
		fwd = Vector3(0.0, 0.0, -1.0)
	fwd = fwd.normalized()
	var side: Vector3 = fwd.cross(Vector3.UP).normalized()
	var lat: float = -2.2 if slot == 0 else 2.2

	var candidates: Array[Dictionary] = []
	if _route_pts.size() >= 6:
		var n_pts: int = _route_pts.size()
		var best_behind: Array[Dictionary] = []
		var best_other: Array[Dictionary] = []
		for i in range(n_pts):
			var rp: Vector3 = _route_pts[i]
			var next_rp: Vector3 = _route_pts[(i + 1) % n_pts]
			var tang: Vector3 = Vector3(next_rp.x - rp.x, 0.0, next_rp.z - rp.z)
			if tang.length_squared() < 0.01:
				tang = fwd
			else:
				tang = tang.normalized()
			var rside: Vector3 = tang.cross(Vector3.UP).normalized()
			var cand_pos: Vector3 = rp + rside * lat
			var d: float = cand_pos.distance_to(target_pos)
			if d >= 82.0 and d <= 135.0:
				var rel: Vector3 = (cand_pos - target_pos).normalized()
				var item: Dictionary = {"pos": cand_pos, "dir": tang, "dist": d}
				if rel.dot(fwd) < 0.05:
					best_behind.append(item)
				else:
					best_other.append(item)
		best_behind.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return absf(float(a["dist"]) - 86.0) < absf(float(b["dist"]) - 86.0))
		candidates.append_array(best_behind)
		candidates.append_array(best_other)

	candidates.append({"pos": target_pos - fwd * 86.0 + side * lat, "dir": fwd})
	candidates.append({"pos": target_pos - fwd * 102.0 - side * lat, "dir": fwd})
	candidates.append({"pos": target_pos + side * (86.0 if slot == 0 else -86.0), "dir": -side if slot == 0 else side})
	candidates.append({"pos": target_pos - fwd * 85.0 + side * (lat * 1.5), "dir": fwd})

	for item in candidates:
		var c: Vector3 = item["pos"] as Vector3
		var face: Vector3 = item["dir"] as Vector3
		if _too_close_to_other_cop(cop, c, 9.0):
			continue
		var ground: Variant = _ground_point(cop, c, target_pos.y)
		if not (ground is Vector3):
			continue
		var gp: Vector3 = ground as Vector3
		if require_hidden and cam != null and not _is_hidden_and_far(cam, gp):
			continue
		face.y = 0.0
		if face.length_squared() < 0.01:
			face = fwd
		return {"ok": true, "pos": gp, "dir": face.normalized()}

	return {"ok": false}


func _too_close_to_other_cop(self_cop: VehicleBody3D, pos: Vector3, min_dist: float) -> bool:
	for other in _pool:
		if other == self_cop or not is_instance_valid(other) or bool(other.get("is_stowed")):
			continue
		if other.global_position.distance_to(pos) < min_dist:
			return true
	return false


func _ground_point(cop: VehicleBody3D, at: Vector3, ref_y: float) -> Variant:
	if not cop.is_inside_tree():
		return null
	var w3d: World3D = cop.get_world_3d()
	if w3d == null or w3d.direct_space_state == null:
		return null
	var excl: Array[RID] = _get_cruiser_rids()
	if is_instance_valid(_target_node) and _target_node is CollisionObject3D:
		excl.append((_target_node as CollisionObject3D).get_rid())
	var q := PhysicsRayQueryParameters3D.create(
		Vector3(at.x, ref_y + 40.0, at.z),
		Vector3(at.x, ref_y - 40.0, at.z),
		1,
		excl
	)
	var hit: Dictionary = w3d.direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return null
	var hit_obj: Variant = hit.get("collider")
	if hit_obj is RigidBody3D or hit_obj is CharacterBody3D:
		return null
	var p: Vector3 = hit["position"] as Vector3
	var n: Vector3 = hit["normal"] as Vector3
	if n.y < 0.7 or absf(p.y - ref_y) > 2.5:
		return null
	return p


func _end_pursuit(escaped: bool) -> void:
	_pursuit_active = false
	_stow_all_v2()
	_refresh_arrest_hud(false)

	if escaped and not _bounty_awarded_for_heat:
		_bounty_awarded_for_heat = true
		var bounty: int = maxi(1, _wanted_level) * 250
		_update_hud("HEAT EVADED! ESCAPE BOUNTY +$%d" % bounty, Color(0.3, 1.0, 0.45))

		var save_mgr: Node = get_node_or_null("/root/SaveManager")
		if save_mgr != null and save_mgr.has_method("add_cash"):
			save_mgr.call("add_cash", bounty)

		if is_instance_valid(_wanted_controller):
			if _wanted_controller.has_method("clear_wanted"):
				_wanted_controller.call("clear_wanted")
			elif _wanted_controller.has_method("set_wanted_level"):
				_wanted_controller.call("set_wanted_level", 0)
			elif "wanted_level" in _wanted_controller:
				_wanted_controller.set("wanted_level", 0)

		var tween := create_tween()
		tween.tween_interval(2.0)
		tween.tween_callback(_hide_label_if_idle)
	else:
		_hide_label()


# ======================================================================
# Lookups, HUD, EventBus, Config, Compact Audit
# ======================================================================

func _refresh_lookups() -> void:
	if not is_inside_tree():
		return
	var tree: SceneTree = get_tree()
	if not is_instance_valid(_wanted_controller):
		_wanted_controller = tree.get_first_node_in_group("wanted_controller")
		if _wanted_controller == null and tree.current_scene != null:
			_wanted_controller = tree.current_scene.find_child("WantedController", true, false)
	if not is_instance_valid(_player):
		var p: Node = tree.get_first_node_in_group("player")
		if p == null and tree.current_scene != null:
			p = tree.current_scene.find_child("Player", true, false)
		_player = p as Node3D


func _read_wanted_level() -> void:
	if not is_instance_valid(_wanted_controller):
		return
	if _wanted_controller.has_method("get_wanted_level"):
		_wanted_level = int(_wanted_controller.call("get_wanted_level"))
	elif "wanted_level" in _wanted_controller:
		_wanted_level = int(_wanted_controller.get("wanted_level"))
	elif "heat_level" in _wanted_controller:
		_wanted_level = int(_wanted_controller.get("heat_level"))


func _resolve_target() -> void:
	var new_target: Node3D = null
	if is_instance_valid(_target_override):
		new_target = _target_override
	elif is_instance_valid(_player):
		new_target = _player
		if "in_vehicle" in _player and bool(_player.get("in_vehicle")) and "current_vehicle" in _player:
			var v: Variant = _player.get("current_vehicle")
			if is_instance_valid(v) and v is Node3D:
				new_target = v as Node3D
	if new_target != _target_node:
		_target_node = new_target
		_have_last_pos = false


func _update_target_velocity(delta: float) -> void:
	if not is_instance_valid(_target_node) or delta <= 0.0:
		_have_last_pos = false
		return
	var p: Vector3 = _target_node.global_position
	if _have_last_pos:
		var v: Vector3 = (p - _last_target_pos) / delta
		if v.length() > 80.0:
			v = Vector3.ZERO
		_est_target_vel = _est_target_vel.lerp(v, clampf(delta * 6.0, 0.0, 1.0))
	else:
		_est_target_vel = Vector3.ZERO
	_last_target_pos = p
	_have_last_pos = true


func _get_target_velocity() -> Vector3:
	if _target_node is RigidBody3D:
		return (_target_node as RigidBody3D).linear_velocity
	if _target_node is CharacterBody3D:
		var cv: Vector3 = (_target_node as CharacterBody3D).velocity
		if cv.length_squared() > 0.01:
			return cv
	return _est_target_vel


func _wire_event_bus() -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null and bus.has_signal("wanted_level_changed"):
		if not bus.is_connected("wanted_level_changed", _on_wanted_level_changed):
			bus.connect("wanted_level_changed", _on_wanted_level_changed)


func _wire_arsenal() -> void:
	var reg: Node = get_node_or_null("/root/ModuleRegistry")
	if reg == null or not reg.has_method("get_module"):
		return
	var ars: Variant = reg.call("get_module", "arsenal")
	if ars is Node and is_instance_valid(ars) and (ars as Node).has_signal("weapon_fired"):
		var an: Node = ars as Node
		if not an.is_connected("weapon_fired", _on_arsenal_weapon_fired):
			an.connect("weapon_fired", _on_arsenal_weapon_fired)
		_arsenal_wired = true


func _on_wanted_level_changed(new_level: int, _extra: Variant = null) -> void:
	_wanted_level = new_level


func _build_overlay_hud() -> void:
	if _hud_layer != null:
		return
	_hud_layer = CanvasLayer.new()
	_hud_layer.layer = 17
	add_child(_hud_layer)

	# Full-screen red damage flash overlay
	_damage_vignette = ColorRect.new()
	_damage_vignette.name = "DamageFlash"
	_damage_vignette.color = Color(0.85, 0.08, 0.08, 0.0)
	_damage_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_damage_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(_damage_vignette)

	_pursuit_label = Label.new()
	_pursuit_label.visible = false
	_pursuit_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pursuit_label.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_pursuit_label.offset_top = 88.0
	_pursuit_label.add_theme_font_size_override("font_size", 20)
	_pursuit_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_pursuit_label.add_theme_constant_override("outline_size", 4)
	_pursuit_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(_pursuit_label)

	# Bottom-left compact Player Health bar (docked cleanly above the 180x180 radar + label)
	_hp_card = PanelContainer.new()
	_hp_card.name = "PlayerHealthCard"
	_hp_card.anchor_left = 0.0
	_hp_card.anchor_right = 0.0
	_hp_card.anchor_top = 1.0
	_hp_card.anchor_bottom = 1.0
	_hp_card.offset_left = 20.0
	_hp_card.offset_right = 200.0
	_hp_card.offset_top = -302.0
	_hp_card.offset_bottom = -230.0
	_hp_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hp_style := StyleBoxFlat.new()
	hp_style.bg_color = Color(0.04, 0.05, 0.08, 0.72)
	hp_style.border_color = Color(0.32, 0.85, 0.50, 0.55)
	hp_style.set_border_width_all(1)
	hp_style.set_corner_radius_all(5)
	hp_style.content_margin_left = 10.0
	hp_style.content_margin_right = 10.0
	hp_style.content_margin_top = 6.0
	hp_style.content_margin_bottom = 6.0
	_hp_card.add_theme_stylebox_override("panel", hp_style)
	_hud_layer.add_child(_hp_card)

	var hp_vb := VBoxContainer.new()
	hp_vb.add_theme_constant_override("separation", 3)
	hp_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hp_card.add_child(hp_vb)

	_hp_label = Label.new()
	_hp_label.text = "HEALTH  100%"
	_hp_label.add_theme_font_size_override("font_size", 12)
	_hp_label.add_theme_color_override("font_color", Color(0.86, 0.96, 0.90))
	_hp_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hp_vb.add_child(_hp_label)

	_hp_bar = ProgressBar.new()
	_hp_bar.custom_minimum_size = Vector2(0.0, 10.0)
	_hp_bar.show_percentage = false
	_hp_bar.min_value = 0.0
	_hp_bar.max_value = PLAYER_MAX_HP
	_hp_bar.value = PLAYER_MAX_HP
	_hp_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hbg := StyleBoxFlat.new()
	hbg.bg_color = Color(0.14, 0.16, 0.20, 0.88)
	hbg.set_corner_radius_all(3)
	var hfill := StyleBoxFlat.new()
	hfill.bg_color = Color(0.24, 0.86, 0.46, 0.95)
	hfill.set_corner_radius_all(3)
	_hp_bar.add_theme_stylebox_override("background", hbg)
	_hp_bar.add_theme_stylebox_override("fill", hfill)
	hp_vb.add_child(_hp_bar)

	_armor_label = Label.new()
	_armor_label.text = "ARMOR   0%"
	_armor_label.add_theme_font_size_override("font_size", 11)
	_armor_label.add_theme_color_override("font_color", Color(0.72, 0.88, 1.0))
	_armor_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hp_vb.add_child(_armor_label)

	_armor_bar = ProgressBar.new()
	_armor_bar.custom_minimum_size = Vector2(0.0, 8.0)
	_armor_bar.show_percentage = false
	_armor_bar.min_value = 0.0
	_armor_bar.max_value = 100.0
	_armor_bar.value = 0.0
	_armor_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var afill_arm := StyleBoxFlat.new()
	afill_arm.bg_color = Color(0.22, 0.68, 1.0, 0.95)
	afill_arm.set_corner_radius_all(3)
	_armor_bar.add_theme_stylebox_override("background", hbg)
	_armor_bar.add_theme_stylebox_override("fill", afill_arm)
	hp_vb.add_child(_armor_bar)

	# Top-center Arrest Progress panel
	_arrest_panel = PanelContainer.new()
	_arrest_panel.name = "ArrestPanel"
	_arrest_panel.anchor_left = 0.34
	_arrest_panel.anchor_right = 0.66
	_arrest_panel.anchor_top = 0.0
	_arrest_panel.anchor_bottom = 0.0
	_arrest_panel.offset_top = 124.0
	_arrest_panel.offset_bottom = 186.0
	_arrest_panel.visible = false
	_arrest_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ar_style := StyleBoxFlat.new()
	ar_style.bg_color = Color(0.06, 0.04, 0.10, 0.84)
	ar_style.border_color = Color(1.0, 0.24, 0.28, 0.90)
	ar_style.set_border_width_all(2)
	ar_style.set_corner_radius_all(6)
	ar_style.content_margin_left = 14.0
	ar_style.content_margin_right = 14.0
	ar_style.content_margin_top = 8.0
	ar_style.content_margin_bottom = 8.0
	_arrest_panel.add_theme_stylebox_override("panel", ar_style)
	_hud_layer.add_child(_arrest_panel)

	var ar_vb := VBoxContainer.new()
	ar_vb.add_theme_constant_override("separation", 5)
	ar_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_arrest_panel.add_child(ar_vb)

	_arrest_label = Label.new()
	_arrest_label.text = "ARREST IN PROGRESS — SPRINT OR FIGHT BACK!"
	_arrest_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_arrest_label.add_theme_font_size_override("font_size", 15)
	_arrest_label.add_theme_color_override("font_color", Color(1.0, 0.36, 0.38))
	_arrest_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ar_vb.add_child(_arrest_label)

	_arrest_bar = ProgressBar.new()
	_arrest_bar.custom_minimum_size = Vector2(0.0, 12.0)
	_arrest_bar.show_percentage = false
	_arrest_bar.min_value = 0.0
	_arrest_bar.max_value = 1.0
	_arrest_bar.value = 0.0
	_arrest_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var abg := StyleBoxFlat.new()
	abg.bg_color = Color(0.16, 0.14, 0.20, 0.9)
	abg.set_corner_radius_all(3)
	var afill := StyleBoxFlat.new()
	afill.bg_color = Color(0.24, 0.56, 1.0, 0.95)
	afill.set_corner_radius_all(3)
	_arrest_bar.add_theme_stylebox_override("background", abg)
	_arrest_bar.add_theme_stylebox_override("fill", afill)
	ar_vb.add_child(_arrest_bar)

	# Centered BUSTED / WASTED outcome banner
	_outcome_panel = PanelContainer.new()
	_outcome_panel.name = "OutcomeBanner"
	_outcome_panel.anchor_left = 0.0
	_outcome_panel.anchor_right = 1.0
	_outcome_panel.anchor_top = 0.38
	_outcome_panel.anchor_bottom = 0.58
	_outcome_panel.visible = false
	_outcome_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var op_style := StyleBoxFlat.new()
	op_style.bg_color = Color(0.02, 0.02, 0.04, 0.86)
	op_style.content_margin_top = 18.0
	op_style.content_margin_bottom = 18.0
	_outcome_panel.add_theme_stylebox_override("panel", op_style)
	_hud_layer.add_child(_outcome_panel)

	var op_vb := VBoxContainer.new()
	op_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	op_vb.add_theme_constant_override("separation", 8)
	op_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_outcome_panel.add_child(op_vb)

	_outcome_title = Label.new()
	_outcome_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_outcome_title.add_theme_font_size_override("font_size", 64)
	_outcome_title.add_theme_color_override("font_outline_color", Color.BLACK)
	_outcome_title.add_theme_constant_override("outline_size", 10)
	_outcome_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	op_vb.add_child(_outcome_title)

	_outcome_sub = Label.new()
	_outcome_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_outcome_sub.add_theme_font_size_override("font_size", 22)
	_outcome_sub.add_theme_color_override("font_color", Color(0.92, 0.94, 0.98))
	_outcome_sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	op_vb.add_child(_outcome_sub)


func heal_player(amount: float) -> void:
	_player_hp = clampf(_player_hp + maxf(0.0, amount), 0.0, PLAYER_MAX_HP)
	_refresh_hp_hud()


func add_armor(amount: float) -> void:
	_player_armor = clampf(_player_armor + maxf(0.0, amount), 0.0, 100.0)
	_refresh_hp_hud()


func get_player_armor() -> float:
	return _player_armor


func _refresh_hp_hud() -> void:
	if not is_instance_valid(_hp_bar):
		return
	_hp_bar.value = _player_hp
	if is_instance_valid(_hp_label):
		_hp_label.text = "HEALTH  %d%%" % int(round(_player_hp))
	if is_instance_valid(_armor_bar):
		_armor_bar.value = _player_armor
	if is_instance_valid(_armor_label):
		_armor_label.text = "ARMOR   %d%%" % int(round(_player_armor))
	var fill_sb: StyleBoxFlat = _hp_bar.get_theme_stylebox("fill") as StyleBoxFlat
	if fill_sb != null:
		if _player_hp <= 30.0:
			fill_sb.bg_color = Color(0.96, 0.22, 0.22, 0.95)
		elif _player_hp <= 60.0:
			fill_sb.bg_color = Color(0.96, 0.72, 0.20, 0.95)
		else:
			fill_sb.bg_color = Color(0.24, 0.86, 0.46, 0.95)


func _refresh_arrest_hud(show_panel: bool) -> void:
	if not is_instance_valid(_arrest_panel):
		return
	_arrest_panel.visible = show_panel
	if show_panel and is_instance_valid(_arrest_bar):
		_arrest_bar.value = _arrest_progress


func _hide_combat_hud() -> void:
	if is_instance_valid(_arrest_panel):
		_arrest_panel.visible = false
	if is_instance_valid(_outcome_panel):
		_outcome_panel.visible = false
	if is_instance_valid(_damage_vignette):
		_damage_vignette.color.a = 0.0


func _update_hud(text: String, color: Color) -> void:
	if not is_instance_valid(_pursuit_label):
		return
	if text == _last_hud_text and _pursuit_label.visible:
		return
	_last_hud_text = text
	_pursuit_label.text = text
	_pursuit_label.add_theme_color_override("font_color", color)
	_pursuit_label.visible = true


func _hide_label_if_idle() -> void:
	if not _pursuit_active:
		_hide_label()


func _hide_label() -> void:
	_last_hud_text = ""
	if is_instance_valid(_pursuit_label):
		_pursuit_label.visible = false


func _find_pursuit_director() -> Node:
	var reg: Node = get_node_or_null("/root/ModuleRegistry")
	if reg != null and reg.has_method("get_module"):
		var m: Variant = reg.call("get_module", "pursuit_director")
		if m is Node and is_instance_valid(m):
			return m as Node
	var stack: Array[Node] = [get_tree().root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		var sc: Script = n.get_script() as Script
		if sc != null and (sc.get_global_name() == &"PursuitDirectorModule" or sc.resource_path.ends_with("pursuit_director_module.gd")):
			return n
		for c in n.get_children():
			stack.append(c)
	return null


func _print_compact_audit(root: Node) -> void:
	var phys_eng: String = str(ProjectSettings.get_setting("physics/3d/physics_engine", "DEFAULT"))
	var phys_hz: int = int(ProjectSettings.get_setting("physics/common/physics_ticks_per_second", 60))
	var layer6: String = str(ProjectSettings.get_setting("layer_names/3d_physics/layer_6", ""))
	print("=== POLICE_V2 AUDIT BEGIN ===")
	print("Q2 runtime: physics_engine=%s ticks=%d layer_6='%s' pool=%d officers=%d" % [
		phys_eng, phys_hz, layer6, _pool.size(), _officers.size()])
	print("pursuit_director=%s bound_root=%s" % [
		str(_pursuit_director.get_path()) if is_instance_valid(_pursuit_director) else "MISSING",
		root.name])
	print("=== POLICE_V2 AUDIT END ===")


func _toast(text: String) -> void:
	var eb: Node = get_node_or_null("/root/EventBus")
	if eb != null and eb.has_method("notify"):
		eb.call("notify", text, 2.5)


func _load_cfg() -> void:
	var cf := ConfigFile.new()
	if cf.load(CFG_PATH) != OK:
		_enabled = true
		return
	_enabled = bool(cf.get_value("police_v2", "enabled", true))


func _save_cfg() -> void:
	var cf := ConfigFile.new()
	cf.set_value("police_v2", "enabled", _enabled)
	cf.save(CFG_PATH)
