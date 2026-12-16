extends "res://scripts/core/activity_module.gd"
class_name GarageTuningModule

## Task 3: Data-Driven Garage Tuning & Capability Flags v1.0.0.
## Zero frozen core edits; --disable-module=garage_tuning safe; zero inline signal lambdas.
## - Loads upgrade tiers & vehicle capability flags (can_drift, can_boost, can_dive, can_fly) from garage_upgrades.json.
## - Persists per-vehicle upgrades via SaveManager and broadcasts upgrades via EventBus.
## - Provides drive-in Tuning Pads (x >= -47) and ';' (garage_tuning_menu) quick-tune UI styled in Iron Bay dark-slate/cyan UI.

const VERSION: String = "1.0.0"
const UPGRADES_PATH: String = "res://modules/garage_tuning/garage_upgrades.json"
const MENU_ACTION: String = "garage_tuning_menu"

var _world: Node = null
var _player: CharacterBody3D = null
var _active_vehicle: VehicleBody3D = null

var _data: Dictionary = {}
var _categories: Array = []
var _cap_presets: Dictionary = {}
var _pads: Array = []

var _vehicle_upgrades: Dictionary = {}   # vehicle_key -> {engine_torque: int, drift_grip_balance: int, nitro_boost: int, armor_respray: int}
var _base_specs: Dictionary = {}         # instance_id -> {engine_force_n: float, max_speed_mps: float}
var _nitro_charge: float = 100.0
var _near_pad_name: String = ""

var _pads_holder: Node3D = null
var _hud: CanvasLayer = null
var _modal: PanelContainer = null
var _title_lbl: Label = null
var _caps_lbl: Label = null
var _rows_box: VBoxContainer = null
var _menu_open: bool = false
var _initialized: bool = false


func _init() -> void:
	module_id = "garage_tuning"
	display_name = "Garage Tuning & Capability Flags"
	version = VERSION


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	module_init()


func module_init() -> void:
	if _initialized:
		return
	_initialized = true
	_ensure_input_action()
	_load_json()
	_load_from_save_manager()
	_build_ui()
	var eb: Node = get_node_or_null("/root/EventBus")
	if eb != null:
		if eb.has_signal("player_entered_vehicle") and not eb.is_connected("player_entered_vehicle", _on_player_entered_vehicle):
			eb.connect("player_entered_vehicle", _on_player_entered_vehicle)
		if eb.has_signal("player_exited_vehicle") and not eb.is_connected("player_exited_vehicle", _on_player_exited_vehicle):
			eb.connect("player_exited_vehicle", _on_player_exited_vehicle)
	print("GarageTuning v%s: module loaded (press ';' or drive onto Dyno Pad to tune Engine, Drift/Grip, Nitro & Armor)" % VERSION)


func module_shutdown() -> void:
	if not _initialized:
		return
	_initialized = false
	var eb: Node = get_node_or_null("/root/EventBus")
	if eb != null:
		if eb.has_signal("player_entered_vehicle") and eb.is_connected("player_entered_vehicle", _on_player_entered_vehicle):
			eb.disconnect("player_entered_vehicle", _on_player_entered_vehicle)
		if eb.has_signal("player_exited_vehicle") and eb.is_connected("player_exited_vehicle", _on_player_exited_vehicle):
			eb.disconnect("player_exited_vehicle", _on_player_exited_vehicle)
	if is_instance_valid(_pads_holder):
		_pads_holder.queue_free()
		_pads_holder = null
	if is_instance_valid(_hud):
		_hud.queue_free()
		_hud = null


func _exit_tree() -> void:
	module_shutdown()


func register_world_nodes(root: Node) -> void:
	_world = root
	call_deferred("_bind_world")


func save_state() -> Dictionary:
	return {"vehicles": _vehicle_upgrades.duplicate(true)}


func load_state(data: Dictionary) -> void:
	if data.get("vehicles") is Dictionary:
		_vehicle_upgrades = (data["vehicles"] as Dictionary).duplicate(true)


func _bind_world() -> void:
	if not is_inside_tree() or not is_instance_valid(_world):
		return
	var tree := get_tree()
	if tree == null:
		return
	_player = tree.get_first_node_in_group("player") as CharacterBody3D
	_build_tuning_pads()
	_stamp_all_world_vehicles()
	if is_instance_valid(_player) and bool(_player.get("in_vehicle")):
		var cv: Variant = _player.get("current_vehicle")
		if cv is VehicleBody3D:
			_on_player_entered_vehicle(cv as Node)


func _ensure_input_action() -> void:
	if not InputMap.has_action(MENU_ACTION):
		InputMap.add_action(MENU_ACTION)
		var ev := InputEventKey.new()
		ev.keycode = KEY_SEMICOLON
		InputMap.action_add_event(MENU_ACTION, ev)


func _load_json() -> void:
	if not FileAccess.file_exists(UPGRADES_PATH):
		return
	var f: FileAccess = FileAccess.open(UPGRADES_PATH, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if parsed is Dictionary:
		_data = parsed as Dictionary
		_categories = _data.get("categories", []) as Array
		_cap_presets = _data.get("capability_presets", {}) as Dictionary
		_pads = _data.get("tuning_pads", []) as Array


func _load_from_save_manager() -> void:
	var sm: Node = get_node_or_null("/root/SaveManager")
	if sm != null and sm.has_method("get_module_state"):
		var st: Dictionary = sm.call("get_module_state", module_id, {}) as Dictionary
		load_state(st)


func _persist_to_save_manager() -> void:
	var sm: Node = get_node_or_null("/root/SaveManager")
	if sm != null:
		if sm.has_method("set_module_state"):
			sm.call("set_module_state", module_id, save_state())
		if sm.has_method("save_game"):
			sm.call("save_game")


# ======================================================================
# Vehicle Capability Flags Pipeline (can_drift, can_boost, can_dive, can_fly)
# ======================================================================

func get_vehicle_capabilities(veh: Node) -> Dictionary:
	if is_instance_valid(veh) and veh.has_meta("capability_flags"):
		var existing: Variant = veh.get_meta("capability_flags")
		if existing is Dictionary:
			return (existing as Dictionary).duplicate()
	var flags: Dictionary = {
		"can_drift": true,
		"can_boost": true,
		"can_dive": false,
		"can_fly": false,
	}
	if _cap_presets.get("default_car") is Dictionary:
		flags = (_cap_presets["default_car"] as Dictionary).duplicate()
	if not is_instance_valid(veh):
		return flags

	var vid: String = _resolve_vehicle_key(veh)
	var low_nm: String = (vid + "_" + str(veh.name)).to_lower()
	if _cap_presets.has(vid) and _cap_presets[vid] is Dictionary:
		flags = (_cap_presets[vid] as Dictionary).duplicate()
	elif low_nm.contains("aero") or low_nm.contains("saucer"):
		if _cap_presets.get("aerovolt") is Dictionary:
			flags = (_cap_presets["aerovolt"] as Dictionary).duplicate()
	elif low_nm.contains("sub"):
		if _cap_presets.get("submersible_proto") is Dictionary:
			flags = (_cap_presets["submersible_proto"] as Dictionary).duplicate()
	elif low_nm.contains("yacht") or low_nm.contains("jetski") or low_nm.contains("boat"):
		if _cap_presets.get("watercraft_boat") is Dictionary:
			flags = (_cap_presets["watercraft_boat"] as Dictionary).duplicate()
	elif low_nm.contains("jet") or low_nm.contains("chopper") or low_nm.contains("gunship"):
		if _cap_presets.get("aircraft_jet") is Dictionary:
			flags = (_cap_presets["aircraft_jet"] as Dictionary).duplicate()

	veh.set_meta("capability_flags", flags.duplicate())
	return flags


func _stamp_all_world_vehicles() -> void:
	var tree := get_tree()
	if tree == null:
		return
	for n in tree.get_nodes_in_group("vehicles"):
		if n is Node3D:
			get_vehicle_capabilities(n)
			if n is VehicleBody3D:
				_apply_upgrades_to_vehicle(n as VehicleBody3D)


func _on_player_entered_vehicle(vehicle: Node) -> void:
	if vehicle is VehicleBody3D:
		_active_vehicle = vehicle as VehicleBody3D
		get_vehicle_capabilities(_active_vehicle)
		_apply_upgrades_to_vehicle(_active_vehicle)


func _on_player_exited_vehicle(_vehicle: Node) -> void:
	_active_vehicle = null
	if _menu_open:
		_set_menu_open(false)


func _unhandled_input(event: InputEvent) -> void:
	if not is_inside_tree():
		return
	var toggle_hit: bool = false
	if InputMap.has_action(MENU_ACTION) and event.is_action_pressed(MENU_ACTION, false):
		toggle_hit = true
	elif event is InputEventKey:
		var ek := event as InputEventKey
		if ek.pressed and not ek.echo and ek.keycode == KEY_SEMICOLON:
			toggle_hit = true
		elif _menu_open and ek.pressed and not ek.echo and ek.keycode == KEY_ESCAPE:
			_set_menu_open(false)
			get_viewport().set_input_as_handled()
			return
	if toggle_hit:
		_set_menu_open(not _menu_open)
		get_viewport().set_input_as_handled()


func _physics_process(delta: float) -> void:
	if get_tree().paused:
		return
	var target_v: VehicleBody3D = _resolve_target_vehicle()
	_check_pad_proximity(target_v)
	if not is_instance_valid(_active_vehicle) or not bool(_active_vehicle.get("driver_occupied")):
		_nitro_charge = minf(100.0, _nitro_charge + 18.0 * delta)
		return

	# Live capability-gated Nitro Boost on Shift / 'nitro' action
	var caps: Dictionary = get_vehicle_capabilities(_active_vehicle)
	if not bool(caps.get("can_boost", false)):
		return

	var vkey: String = _resolve_vehicle_key(_active_vehicle)
	var upg: Dictionary = _get_upgrade_record(vkey)
	var nitro_tier: int = int(upg.get("nitro_boost", 0))
	var nitro_spec: Dictionary = _get_tier_spec("nitro_boost", nitro_tier)
	var force_n: float = float(nitro_spec.get("nitro_force_n", 6500.0))
	var recharge: float = float(nitro_spec.get("recharge_rate", 14.0))

	var boost_held: bool = (InputMap.has_action("nitro") and Input.is_action_pressed("nitro")) or Input.is_key_pressed(KEY_SHIFT)
	var fwd_held: bool = (InputMap.has_action("accelerate") and Input.is_action_pressed("accelerate")) or (InputMap.has_action("move_forward") and Input.is_action_pressed("move_forward"))

	if nitro_tier > 0 and boost_held and fwd_held and _nitro_charge > 4.0:
		_nitro_charge = maxf(0.0, _nitro_charge - 28.0 * delta)
		var nose := Vector3(_active_vehicle.global_transform.basis.z.x, 0.0, _active_vehicle.global_transform.basis.z.z).normalized()
		var max_spd: float = float(_active_vehicle.get("max_speed_mps")) if ("max_speed_mps" in _active_vehicle) else 65.0
		if _active_vehicle.linear_velocity.length() < max_spd * 1.18:
			_active_vehicle.apply_central_force(nose * force_n)
	else:
		_nitro_charge = minf(100.0, _nitro_charge + recharge * delta)


# ======================================================================
# Upgrade Application & Dyno Pad World Markers (x >= -47)
# ======================================================================

func _apply_upgrades_to_vehicle(veh: VehicleBody3D) -> void:
	if not is_instance_valid(veh):
		return
	var iid: int = veh.get_instance_id()
	if not _base_specs.has(iid):
		_base_specs[iid] = {
			"engine_force_n": float(veh.get("engine_force_n")) if ("engine_force_n" in veh) else 7200.0,
			"max_speed_mps": float(veh.get("max_speed_mps")) if ("max_speed_mps" in veh) else 62.0,
		}
	var base: Dictionary = _base_specs[iid] as Dictionary
	var vkey: String = _resolve_vehicle_key(veh)
	var upg: Dictionary = _get_upgrade_record(vkey)

	var eng_spec: Dictionary = _get_tier_spec("engine_torque", int(upg.get("engine_torque", 0)))
	if "engine_force_n" in veh:
		veh.set("engine_force_n", float(base["engine_force_n"]) * float(eng_spec.get("torque_mult", 1.0)))
	if "max_speed_mps" in veh:
		veh.set("max_speed_mps", float(base["max_speed_mps"]) + float(eng_spec.get("top_speed_bonus_mps", 0.0)))

	var dg_spec: Dictionary = _get_tier_spec("drift_grip_balance", int(upg.get("drift_grip_balance", 0)))
	var drift_bal: float = float(dg_spec.get("drift_balance", 1.0))
	var grip_mult: float = float(dg_spec.get("grip_mult", 1.0))
	veh.set_meta("garage_drift_balance", drift_bal)
	veh.set_meta("garage_grip_mult", grip_mult)
	for c in veh.get_children():
		if c is VehicleWheel3D and (c as VehicleWheel3D).use_as_steering:
			(c as VehicleWheel3D).wheel_friction_slip = 3.0 * grip_mult

	var arm_spec: Dictionary = _get_tier_spec("armor_respray", int(upg.get("armor_respray", 0)))
	veh.set_meta("garage_armor_mult", float(arm_spec.get("armor_mult", 1.0)))
	var phex: String = str(arm_spec.get("paint_hex", ""))
	if not phex.is_empty():
		_apply_clearcoat_respray(veh, Color.from_string(phex, Color(0.75, 0.12, 0.16)))


func _apply_clearcoat_respray(veh: Node3D, col: Color) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = 0.18
	mat.metallic = 0.28 if col.get_luminance() > 0.6 else 0.65
	mat.clearcoat_enabled = true
	mat.clearcoat = 1.0
	mat.clearcoat_roughness = 0.03
	for mi in veh.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		var nm: String = m.name.to_lower()
		if nm.contains("wheel") or nm.contains("tire") or nm.contains("rim") or nm.contains("glass") or nm.contains("window") or nm.contains("windshield") or nm.contains("light"):
			continue
		if nm.contains("body") or nm.contains("hood") or nm.contains("door") or nm.contains("roof") or nm.contains("chassis"):
			m.material_override = mat


func _repair_panels_if_available(veh: Node) -> void:
	var reg: Node = get_node_or_null("/root/ModuleRegistry")
	if reg != null and reg.has_method("get_module"):
		var pt: Variant = reg.call("get_module", "pursuit_tactics")
		if pt is Node and is_instance_valid(pt) and pt.has_method("repair_vehicle_panels"):
			pt.call("repair_vehicle_panels", veh)


func _build_tuning_pads() -> void:
	if is_instance_valid(_pads_holder):
		_pads_holder.queue_free()
	_pads_holder = Node3D.new()
	_pads_holder.name = "GarageTuningPads"
	_world.add_child(_pads_holder)

	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_color = Color(0.12, 0.88, 0.98)
	ring_mat.emission_enabled = true
	ring_mat.emission = Color(0.12, 0.88, 0.98)
	ring_mat.emission_energy_multiplier = 2.6

	var ring_mesh := CylinderMesh.new()
	ring_mesh.top_radius = 3.4
	ring_mesh.bottom_radius = 3.4
	ring_mesh.height = 0.04
	ring_mesh.radial_segments = 28

	for pad in _pads:
		if not (pad is Dictionary):
			continue
		var pos_arr: Array = (pad as Dictionary).get("pos", [114.0, 0.05, -24.0]) as Array
		var pos := Vector3(maxf(float(pos_arr[0]), -47.0), float(pos_arr[1]), float(pos_arr[2]))
		var pnode := Node3D.new()
		pnode.name = "TuningPad_%s" % str((pad as Dictionary).get("id", "pad"))
		pnode.position = pos
		_pads_holder.add_child(pnode)

		var disc := MeshInstance3D.new()
		disc.mesh = ring_mesh
		disc.material_override = ring_mat
		disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		disc.visibility_range_end = 180.0
		pnode.add_child(disc)

		var lbl := Label3D.new()
		lbl.text = "%s\nPress [ ; ] to Tune" % str((pad as Dictionary).get("name", "Garage Tuning"))
		lbl.font_size = 34
		lbl.pixel_size = 0.01
		lbl.modulate = Color(0.75, 0.96, 1.0)
		lbl.outline_size = 10
		lbl.position = Vector3(0.0, 2.3, 0.0)
		lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		lbl.visibility_range_end = 140.0
		pnode.add_child(lbl)


func _check_pad_proximity(veh: VehicleBody3D) -> void:
	var actor: Node3D = veh if is_instance_valid(veh) else (_player as Node3D)
	if not is_instance_valid(actor):
		return
	var found: String = ""
	for pad in _pads:
		if not (pad is Dictionary):
			continue
		var pa: Array = (pad as Dictionary).get("pos", [114.0, 0.05, -24.0]) as Array
		var p := Vector3(float(pa[0]), float(pa[1]), float(pa[2]))
		var rad: float = float((pad as Dictionary).get("radius_m", 6.5))
		if actor.global_position.distance_to(p) <= rad:
			found = str((pad as Dictionary).get("name", "Garage Tuning"))
			break
	if found != _near_pad_name:
		_near_pad_name = found
		if not found.is_empty():
			var eb: Node = get_node_or_null("/root/EventBus")
			if eb != null and eb.has_method("notify"):
				eb.call("notify", "%s — Press [ ; ] to open Dyno & Upgrade Menu" % found, 2.8)


# ======================================================================
# Iron Bay Styled UI (Named signal handlers with .bind() — zero lambdas!)
# ======================================================================

func _build_ui() -> void:
	_hud = CanvasLayer.new()
	_hud.name = "GarageTuningHUD"
	_hud.layer = 32
	add_child(_hud)

	_modal = PanelContainer.new()
	_modal.name = "GarageTuningModal"
	_modal.visible = false
	_modal.anchors_preset = Control.PRESET_CENTER
	_modal.anchor_left = 0.5
	_modal.anchor_top = 0.5
	_modal.anchor_right = 0.5
	_modal.anchor_bottom = 0.5
	_modal.offset_left = -360.0
	_modal.offset_top = -250.0
	_modal.offset_right = 360.0
	_modal.offset_bottom = 250.0

	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.05, 0.07, 0.11, 0.94)
	panel_style.border_color = Color(0.14, 0.84, 0.96, 0.9)
	panel_style.set_border_width_all(2)
	panel_style.set_corner_radius_all(10)
	panel_style.set_content_margin_all(18)
	_modal.add_theme_stylebox_override("panel", panel_style)
	_hud.add_child(_modal)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 10)
	_modal.add_child(outer)

	var header := HBoxContainer.new()
	outer.add_child(header)

	_title_lbl = Label.new()
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_lbl.text = "IRON BAY GARAGE TUNING"
	_title_lbl.add_theme_font_size_override("font_size", 20)
	_title_lbl.add_theme_color_override("font_color", Color(0.16, 0.90, 1.0))
	header.add_child(_title_lbl)

	var close_btn := Button.new()
	close_btn.text = "Close [ ; ]"
	close_btn.pressed.connect(_on_close_pressed)
	header.add_child(close_btn)

	_caps_lbl = Label.new()
	_caps_lbl.add_theme_font_size_override("font_size", 13)
	_caps_lbl.add_theme_color_override("font_color", Color(0.78, 0.84, 0.92))
	outer.add_child(_caps_lbl)

	_rows_box = VBoxContainer.new()
	_rows_box.add_theme_constant_override("separation", 8)
	outer.add_child(_rows_box)


func _set_menu_open(open: bool) -> void:
	if open and _resolve_target_vehicle() == null:
		var eb: Node = get_node_or_null("/root/EventBus")
		if eb != null and eb.has_method("notify"):
			eb.call("notify", "Enter or stand near a vehicle to tune it!", 2.4)
		return
	_menu_open = open
	if is_instance_valid(_modal):
		_modal.visible = open
	if open:
		_refresh_menu()
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	else:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func _on_close_pressed() -> void:
	_set_menu_open(false)


func _refresh_menu() -> void:
	if not is_instance_valid(_rows_box):
		return
	for ch in _rows_box.get_children():
		ch.queue_free()

	var veh: VehicleBody3D = _resolve_target_vehicle()
	if veh == null:
		return
	var vkey: String = _resolve_vehicle_key(veh)
	var upg: Dictionary = _get_upgrade_record(vkey)
	var caps: Dictionary = get_vehicle_capabilities(veh)
	var sm: Node = get_node_or_null("/root/SaveManager")
	var cash: int = int(sm.call("get_cash")) if (sm != null and sm.has_method("get_cash")) else 0

	_title_lbl.text = "IRON BAY DYNO & TUNING — %s ($%d)" % [veh.name, cash]
	_caps_lbl.text = "Capabilities: drift=%s | boost=%s | dive=%s | fly=%s" % [
		str(bool(caps.get("can_drift", false))),
		str(bool(caps.get("can_boost", false))),
		str(bool(caps.get("can_dive", false))),
		str(bool(caps.get("can_fly", false))),
	]

	for cat in _categories:
		if not (cat is Dictionary):
			continue
		var cid: String = str((cat as Dictionary).get("id", ""))
		var ctitle: String = str((cat as Dictionary).get("title", cid))
		var cur_tier: int = int(upg.get(cid, 0))
		var tiers: Array = (cat as Dictionary).get("tiers", []) as Array

		var cat_lbl := Label.new()
		cat_lbl.text = "%s (Current: Stage %d)" % [ctitle, cur_tier]
		cat_lbl.add_theme_font_size_override("font_size", 15)
		cat_lbl.add_theme_color_override("font_color", Color(0.96, 0.80, 0.24))
		_rows_box.add_child(cat_lbl)

		var btn_row := HBoxContainer.new()
		btn_row.add_theme_constant_override("separation", 6)
		_rows_box.add_child(btn_row)

		for t_item in tiers:
			if not (t_item is Dictionary):
				continue
			var td := t_item as Dictionary
			var tidx: int = int(td.get("tier", 0))
			var tname: String = str(td.get("name", "Stage %d" % tidx))
			var cost: int = int(td.get("cost", 0))
			var btn := Button.new()
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			if tidx == cur_tier and cid != "armor_respray":
				btn.text = "[Equipped] %s" % tname
				btn.disabled = true
			else:
				btn.text = "%s ($%d)" % [tname, cost]
			btn.pressed.connect(_on_tier_selected.bind(cid, tidx, cost, tname))
			btn_row.add_child(btn)


func _on_tier_selected(category_id: String, tier_idx: int, cost: int, tier_name: String) -> void:
	var veh: VehicleBody3D = _resolve_target_vehicle()
	if veh == null:
		return
	var sm: Node = get_node_or_null("/root/SaveManager")
	if cost > 0 and sm != null and sm.has_method("spend_cash"):
		if not bool(sm.call("spend_cash", cost)):
			var eb_fail: Node = get_node_or_null("/root/EventBus")
			if eb_fail != null and eb_fail.has_method("notify"):
				eb_fail.call("notify", "Insufficient cash for %s ($%d needed)" % [tier_name, cost], 2.5)
			return

	var vkey: String = _resolve_vehicle_key(veh)
	var upg: Dictionary = _get_upgrade_record(vkey)
	upg[category_id] = tier_idx
	_vehicle_upgrades[vkey] = upg

	_apply_upgrades_to_vehicle(veh)
	if category_id == "armor_respray":
		_repair_panels_if_available(veh)
	_persist_to_save_manager()

	var eb: Node = get_node_or_null("/root/EventBus")
	if eb != null:
		if eb.has_signal("activity_completed"):
			eb.emit_signal("activity_completed", module_id, "%s:%s" % [category_id, tier_name], 0)
		if eb.has_method("notify"):
			eb.call("notify", "Installed %s on %s!" % [tier_name, veh.name], 2.8)

	_refresh_menu()


func _resolve_target_vehicle() -> VehicleBody3D:
	if is_instance_valid(_active_vehicle):
		return _active_vehicle
	if not is_instance_valid(_player):
		return null
	var best: VehicleBody3D = null
	var best_d: float = 8.0
	for n in get_tree().get_nodes_in_group("vehicles"):
		if n is VehicleBody3D:
			var d: float = _player.global_position.distance_to((n as Node3D).global_position)
			if d < best_d:
				best_d = d
				best = n as VehicleBody3D
	return best


func _resolve_vehicle_key(veh: Node) -> String:
	if "vehicle_id" in veh:
		var vid: String = str(veh.get("vehicle_id"))
		if not vid.is_empty():
			return vid
	return str(veh.name).to_lower()


func _get_upgrade_record(vkey: String) -> Dictionary:
	if _vehicle_upgrades.has(vkey) and _vehicle_upgrades[vkey] is Dictionary:
		return (_vehicle_upgrades[vkey] as Dictionary).duplicate()
	return {
		"engine_torque": 0,
		"drift_grip_balance": 0,
		"nitro_boost": 0,
		"armor_respray": 0,
	}


func _get_tier_spec(category_id: String, tier_idx: int) -> Dictionary:
	for cat in _categories:
		if cat is Dictionary and str((cat as Dictionary).get("id", "")) == category_id:
			var tiers: Array = (cat as Dictionary).get("tiers", []) as Array
			for t in tiers:
				if t is Dictionary and int((t as Dictionary).get("tier", -1)) == tier_idx:
					return t as Dictionary
			if not tiers.is_empty() and tiers[0] is Dictionary:
				return tiers[0] as Dictionary
	return {}
