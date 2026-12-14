## Iron Bay Customs v1.0.0 — Drive-In Paint, Neon Underglow, Performance Tune & Repair Shops.
## Works seamlessly across core VehicleBody3D cars, AeroVolt Sky-Roadster, Exotics, Race Cars, & Motorcycles!
## Plug-in ActivityModule: zero frozen core edits, --disable-module=bay_customs safe.
extends "res://scripts/core/activity_module.gd"

const ConfigScript = preload("res://modules/bay_customs/bay_customs_config.gd")
const VERSION: String = "1.0.0"
const INTERACT_ACTION: String = "world_interact"

const PAINT_PALETTE: Array = [
	{"id": "rosso", "name": "Rosso Crimson Gloss", "color": Color(0.86, 0.08, 0.12), "rough": 0.14, "metal": 0.45},
	{"id": "obsidian", "name": "Midnight Obsidian Matte", "color": Color(0.07, 0.075, 0.09), "rough": 0.62, "metal": 0.25},
	{"id": "pearl", "name": "Pearl Glacier White", "color": Color(0.95, 0.96, 0.98), "rough": 0.12, "metal": 0.35},
	{"id": "miami_cyan", "name": "Miami Electric Cyan", "color": Color(0.08, 0.84, 0.96), "rough": 0.15, "metal": 0.55},
	{"id": "gold", "name": "Championship Gold", "color": Color(0.96, 0.74, 0.12), "rough": 0.16, "metal": 0.82},
	{"id": "emerald", "name": "Titletown Emerald Green", "color": Color(0.06, 0.42, 0.16), "rough": 0.18, "metal": 0.55},
	{"id": "royal", "name": "Crown 23 Royal Purple", "color": Color(0.36, 0.10, 0.62), "rough": 0.16, "metal": 0.60},
	{"id": "magenta", "name": "Vice Neon Magenta", "color": Color(0.92, 0.12, 0.58), "rough": 0.14, "metal": 0.50},
	{"id": "chrome", "name": "Mirror Chrome Silver", "color": Color(0.88, 0.90, 0.94), "rough": 0.06, "metal": 0.96},
	{"id": "stealth", "name": "Tactical Matte Slate", "color": Color(0.22, 0.25, 0.28), "rough": 0.72, "metal": 0.20},
]

const UNDERGLOW_PALETTE: Array = [
	{"id": "none", "name": "Underglow: OFF", "color": Color.BLACK},
	{"id": "cyan", "name": "Neon Cyan Underglow", "color": Color(0.10, 0.94, 1.0)},
	{"id": "magenta", "name": "Neon Magenta Underglow", "color": Color(1.0, 0.18, 0.76)},
	{"id": "gold", "name": "Championship Gold Underglow", "color": Color(1.0, 0.80, 0.14)},
	{"id": "emerald", "name": "Emerald Green Underglow", "color": Color(0.14, 0.98, 0.42)},
	{"id": "crimson", "name": "Crimson Red Underglow", "color": Color(1.0, 0.14, 0.14)},
]

const GARAGE_SPOTS: Array = [
	{"name": "Iron Bay Customs — Downtown", "pos": Vector3(122.0, 0.0, -32.0), "yaw": -PI * 0.5},
	{"name": "Iron Bay Customs — Grand Prix", "pos": Vector3(346.0, 0.0, 40.0), "yaw": -PI * 0.5},
]

var _cfg: Resource = null
var _root: Node = null
var _holder: Node3D = null
var _player: CharacterBody3D = null
var _bound: bool = false
var _paused: bool = false

var _bays: Array[Dictionary] = []
var _near_bay: Dictionary = {}
var _target_veh: Node3D = null
var _saved_customs: Dictionary = {}       # vehicle_key -> {paint, glow, stage}

var _hud: CanvasLayer = null
var _prompt_panel: PanelContainer = null
var _prompt_label: Label = null
var _modal: PanelContainer = null
var _modal_title: Label = null
var _modal_list: VBoxContainer = null
var _modal_open: bool = false


func _init() -> void:
	module_id = "bay_customs"
	display_name = "Iron Bay Customs"
	version = VERSION


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_cfg = ConfigScript.new()
	_build_hud()
	print("BayCustoms v%s: module loaded (Drive or walk into Customs Garage + press O)" % VERSION)


func register_world_nodes(root: Node) -> void:
	_root = root
	_bound = false
	call_deferred("_bind")


func _bind() -> void:
	if not is_inside_tree() or not is_instance_valid(_root):
		return
	_bound = true
	_player = null
	for n in get_tree().get_nodes_in_group("player"):
		if n is CharacterBody3D:
			_player = n as CharacterBody3D
			break
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null:
		if bus.has_signal("pause_toggled") and not bus.is_connected("pause_toggled", _on_pause):
			bus.connect("pause_toggled", _on_pause)
		if bus.has_signal("player_entered_vehicle") and not bus.is_connected("player_entered_vehicle", _on_entered_vehicle):
			bus.connect("player_entered_vehicle", _on_entered_vehicle)
	_build_garages()
	call_deferred("_reapply_all_saved_customs")


func _on_entered_vehicle(veh: Variant) -> void:
	if veh is Node3D and is_instance_valid(veh):
		_apply_saved_to_vehicle(veh as Node3D)


func _reapply_all_saved_customs() -> void:
	if not is_inside_tree() or _saved_customs.is_empty():
		return
	for grp in ["vehicles", "exotic_vehicles", "race_vehicles"]:
		for n in get_tree().get_nodes_in_group(grp):
			if n is Node3D and is_instance_valid(n):
				_apply_saved_to_vehicle(n as Node3D)


func _veh_key(v: Node3D) -> String:
	if "display_name" in v and not str(v.get("display_name")).is_empty():
		return str(v.get("display_name"))
	return v.name


func _apply_saved_to_vehicle(v: Node3D) -> void:
	var vkey: String = _veh_key(v)
	if not _saved_customs.has(vkey):
		return
	var rec: Dictionary = _saved_customs[vkey] as Dictionary
	if rec.has("paint"):
		var pid: String = str(rec["paint"])
		for p in PAINT_PALETTE:
			if str((p as Dictionary)["id"]) == pid:
				_apply_paint_visual(v, p as Dictionary)
				break
	if rec.has("glow"):
		var gid: String = str(rec["glow"])
		for g in UNDERGLOW_PALETTE:
			if str((g as Dictionary)["id"]) == gid:
				_apply_underglow_visual(v, g as Dictionary)
				break
	if rec.has("stage"):
		var stg: int = clampi(int(rec["stage"]), 0, 3)
		if stg > int(v.get_meta("customs_stage", 0)):
			_apply_tune_stats(v, stg)


func _on_pause(p: bool) -> void:
	_paused = p
	if p and _modal_open:
		_close_modal()


func save_state() -> Dictionary:
	return {"customs": _saved_customs.duplicate(true)}


func load_state(data: Dictionary) -> void:
	if data is Dictionary and data.has("customs") and data["customs"] is Dictionary:
		_saved_customs = (data["customs"] as Dictionary).duplicate(true)


func _build_garages() -> void:
	if is_instance_valid(_holder):
		_holder.queue_free()
	_bays.clear()
	_holder = Node3D.new()
	_holder.name = "IronBayCustomsGarages"
	_root.add_child(_holder)

	var body_m := _mat(Color(0.12, 0.13, 0.16), 0.42, 0.55)
	var floor_m := _mat(Color(0.20, 0.22, 0.26), 0.35, 0.25)
	var neon_m := _mat(Color(1.0, 0.52, 0.10), 0.2, 0.0)
	neon_m.emission_enabled = true
	neon_m.emission = Color(1.0, 0.48, 0.10)
	neon_m.emission_energy_multiplier = 3.4
	var cyan_m := _mat(Color(0.14, 0.94, 1.0), 0.2, 0.0)
	cyan_m.emission_enabled = true
	cyan_m.emission = Color(0.14, 0.94, 1.0)
	cyan_m.emission_energy_multiplier = 3.2

	for g in GARAGE_SPOTS:
		var gd: Dictionary = g as Dictionary
		var node := Node3D.new()
		node.position = gd["pos"] as Vector3
		node.rotation.y = float(gd["yaw"])
		_holder.add_child(node)

		# Open drive-through spray & tune bay (8m wide x 9m deep x 4.4m high)
		_add_box(node, "Floor", Vector3(8.2, 0.14, 9.2), Vector3(0.0, 0.07, 0.0), floor_m)
		_add_box(node, "Roof", Vector3(8.6, 0.35, 9.6), Vector3(0.0, 4.4, 0.0), body_m)
		_add_box(node, "WallL", Vector3(0.35, 4.4, 9.2), Vector3(-4.1, 2.2, 0.0), body_m)
		_add_box(node, "WallR", Vector3(0.35, 4.4, 9.2), Vector3(4.1, 2.2, 0.0), body_m)
		_add_box(node, "NeonArch", Vector3(8.4, 0.16, 0.16), Vector3(0.0, 4.2, 4.75), neon_m)
		_add_box(node, "NeonInside", Vector3(6.8, 0.10, 0.10), Vector3(0.0, 4.15, 0.0), cyan_m)

		var ring := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 2.1
		tm.outer_radius = 2.35
		tm.rings = 28
		tm.ring_segments = 6
		ring.mesh = tm
		ring.material_override = neon_m
		ring.position = Vector3(0.0, 0.16, 0.6)
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(ring)

		var lbl := Label3D.new()
		lbl.text = "%s\nPAINT • UNDERGLOW • TURBO TUNE [O]" % str(gd["name"]).to_upper()
		lbl.font_size = 36
		lbl.outline_size = 10
		lbl.modulate = Color(1.0, 0.68, 0.18)
		lbl.position = Vector3(0.0, 5.25, 4.5)
		lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		node.add_child(lbl)

		_bays.append({"name": str(gd["name"]), "pos": node.global_transform * Vector3(0.0, 0.0, 0.6)})
	print("BayCustoms v%s: built %d drive-in Paint & Car Customization Garages" % [VERSION, _bays.size()])


func _process(_delta: float) -> void:
	if not _bound or _paused or not is_instance_valid(_player):
		return
	if _modal_open:
		_set_prompt("")
		return
	var actor: Node3D = _active_actor()
	if actor == null:
		return
	var apos: Vector3 = actor.global_position
	_near_bay = {}
	for b in _bays:
		var bp: Vector3 = b["pos"] as Vector3
		if Vector2(apos.x - bp.x, apos.z - bp.z).length() < 6.5 and absf(apos.y - bp.y) < 4.5:
			_near_bay = b
			break
	if _near_bay.is_empty():
		if _player.has_meta("world_interact_claimed") and str(_player.get_meta("world_interact_owner", "")) == "customs":
			_player.set_meta("world_interact_claimed", false)
		_set_prompt("")
	else:
		_player.set_meta("world_interact_claimed", true)
		_player.set_meta("world_interact_owner", "customs")
		_set_prompt("[O]  Customize Vehicle at %s" % str(_near_bay["name"]))


func _unhandled_input(event: InputEvent) -> void:
	if not _bound or _paused:
		return
	if InputMap.has_action(INTERACT_ACTION) and event.is_action_pressed(INTERACT_ACTION):
		if _modal_open:
			_close_modal()
			get_viewport().set_input_as_handled()
			return
		if not _near_bay.is_empty():
			_target_veh = _find_customizable_vehicle()
			if _target_veh == null:
				_notify("Drive or park a car/motorcycle inside the bay to customize it!")
			else:
				_open_customs_modal()
			get_viewport().set_input_as_handled()


func _find_customizable_vehicle() -> Node3D:
	var pv: Node3D = get_tree().get_first_node_in_group("player_vehicle") as Node3D
	if pv != null:
		return pv
	var ref_pos: Vector3 = _player.global_position if is_instance_valid(_player) else Vector3.ZERO
	var best: Node3D = null
	var best_d: float = 16.0
	for grp in ["vehicles", "exotic_vehicles", "race_vehicles"]:
		for n in get_tree().get_nodes_in_group(grp):
			if n is Node3D:
				var d: float = ref_pos.distance_to((n as Node3D).global_position)
				if d < best_d:
					best_d = d
					best = n as Node3D
	return best


func _open_customs_modal() -> void:
	var vname: String = str(_target_veh.get("display_name")) if ("display_name" in _target_veh) else _target_veh.name
	_prepare_modal("IRON BAY CUSTOMS: %s  ($%d)" % [vname, _cash()])

	_add_section_lbl("--- PERFORMANCE & REPAIR ---")
	var stage: int = int(_target_veh.get_meta("customs_stage", 0))
	if stage < 3:
		var prices: Array[int] = [int(_cfg.get("stage1_price")), int(_cfg.get("stage2_price")), int(_cfg.get("stage3_price"))]
		var cost: int = prices[stage]
		_add_modal_btn("Upgrade to Stage %d Turbo & Grip Tune  —  $%d" % [stage + 1, cost], func():
			_buy_tune_stage(stage + 1, cost)
			_open_customs_modal())
	else:
		_add_modal_btn("Performance Tune: MAX STAGE 3 APEX PRO", func(): pass)
	_add_modal_btn("Full Body Repair & Wash  —  $%d" % int(_cfg.get("repair_price")), func():
		_buy_repair()
		_open_customs_modal())

	_add_section_lbl("--- PAINT RESPRY ($%d) ---" % int(_cfg.get("paint_price")))
	for p in PAINT_PALETTE:
		var pd: Dictionary = p as Dictionary
		_add_modal_btn("Paint: %s  —  $%d" % [str(pd["name"]), int(_cfg.get("paint_price"))], func():
			_buy_paint(pd))

	_add_section_lbl("--- NEON UNDERGLOW KIT ($%d) ---" % int(_cfg.get("underglow_price")))
	for g in UNDERGLOW_PALETTE:
		var gd: Dictionary = g as Dictionary
		var price: int = 0 if str(gd["id"]) == "none" else int(_cfg.get("underglow_price"))
		_add_modal_btn("%s  —  %s" % [str(gd["name"]), "FREE" if price == 0 else ("$%d" % price)], func():
			_buy_underglow(gd, price))

	_add_modal_btn("Close Garage [O]", _close_modal)


func _buy_paint(pd: Dictionary) -> void:
	if not is_instance_valid(_target_veh):
		return
	var price: int = int(_cfg.get("paint_price"))
	if not _spend(price):
		_notify("Need $%d for respray." % price)
		return
	_apply_paint_visual(_target_veh, pd)
	_record_custom("paint", str(pd["id"]))
	_notify("Resprayed %s!" % str(pd["name"]))


func _apply_paint_visual(veh: Node3D, pd: Dictionary) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = pd["color"] as Color
	mat.roughness = float(pd["rough"])
	mat.metallic = float(pd["metal"])
	mat.clearcoat_enabled = float(pd["rough"]) < 0.35
	mat.clearcoat = 1.0
	mat.clearcoat_roughness = 0.08
	for n in veh.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi == null:
			continue
		var nm: String = str(mi.name).to_lower()
		if nm.contains("wheel") or nm.contains("glass") or nm.contains("cabin") or nm.contains("light") or nm.contains("underglow") or nm.contains("tire") or nm.contains("splitter"):
			continue
		mi.material_override = mat


func _buy_underglow(gd: Dictionary, price: int) -> void:
	if not is_instance_valid(_target_veh):
		return
	if price > 0 and not _spend(price):
		_notify("Need $%d for Neon Underglow." % price)
		return
	_apply_underglow_visual(_target_veh, gd)
	_record_custom("glow", str(gd["id"]))
	_notify("Installed %s!" % str(gd["name"]))


func _apply_underglow_visual(veh: Node3D, gd: Dictionary) -> void:
	var existing: Node = veh.get_node_or_null("CustomsUnderglow")
	if existing != null:
		existing.queue_free()
	if str(gd["id"]) != "none":
		var col: Color = gd["color"] as Color
		var holder := Node3D.new()
		holder.name = "CustomsUnderglow"
		veh.add_child(holder)
		var bar_m := _mat(col, 0.2, 0.0)
		bar_m.emission_enabled = true
		bar_m.emission = col
		bar_m.emission_energy_multiplier = 4.5
		_add_box(holder, "UnderglowBarL", Vector3(0.08, 0.06, 3.0), Vector3(-0.92, 0.18, 0.0), bar_m)
		_add_box(holder, "UnderglowBarR", Vector3(0.08, 0.06, 3.0), Vector3(0.92, 0.18, 0.0), bar_m)
		var lt := OmniLight3D.new()
		lt.light_color = col
		lt.omni_range = 6.5
		lt.light_energy = 2.4
		lt.shadow_enabled = false
		lt.position = Vector3(0.0, 0.12, 0.0)
		holder.add_child(lt)


func _buy_tune_stage(new_stage: int, price: int) -> void:
	if not is_instance_valid(_target_veh):
		return
	if not _spend(price):
		_notify("Need $%d for Stage %d Tune." % [price, new_stage])
		return
	var sm: float = _apply_tune_stats(_target_veh, new_stage)
	_record_custom("stage", new_stage)
	_notify("Installed Stage %d Turbo & Grip Tune (+%d%% speed)!" % [new_stage, int(round((sm - 1.0) * 100.0))])


func _apply_tune_stats(veh: Node3D, new_stage: int) -> float:
	veh.set_meta("customs_stage", new_stage)
	var smults: Array = _cfg.get("stage_speed_mult") as Array
	var gmults: Array = _cfg.get("stage_grip_mult") as Array
	var sm: float = float(smults[clampi(new_stage, 0, smults.size() - 1)])
	var gm: float = float(gmults[clampi(new_stage, 0, gmults.size() - 1)])
	if "max_speed_mps" in veh:
		var base_s: float = float(veh.get_meta("base_max_speed", float(veh.get("max_speed_mps"))))
		veh.set_meta("base_max_speed", base_s)
		veh.set("max_speed_mps", base_s * sm)
	if "engine_force_n" in veh:
		var base_e: float = float(veh.get_meta("base_engine_force", float(veh.get("engine_force_n"))))
		veh.set_meta("base_engine_force", base_e)
		veh.set("engine_force_n", base_e * sm)
	if "max_road_speed" in veh:
		var base_r: float = float(veh.get_meta("base_road_speed", float(veh.get("max_road_speed"))))
		veh.set_meta("base_road_speed", base_r)
		veh.set("max_road_speed", base_r * sm)
	if veh is VehicleBody3D:
		for c in veh.get_children():
			if c is VehicleWheel3D:
				(c as VehicleWheel3D).wheel_friction_slip = 1.85 * gm
	veh.set_meta("arsenal_veh_hp", 160.0)
	return sm


func _buy_repair() -> void:
	if not is_instance_valid(_target_veh):
		return
	var price: int = int(_cfg.get("repair_price"))
	if not _spend(price):
		_notify("Need $%d for Repair." % price)
		return
	_target_veh.set_meta("arsenal_veh_hp", 160.0)
	if _target_veh.has_method("repair_chassis"):
		_target_veh.call("repair_chassis")
	_notify("Vehicle fully repaired & detailed!")


func _record_custom(k: String, val: Variant) -> void:
	var vkey: String = _veh_key(_target_veh)
	if not _saved_customs.has(vkey):
		_saved_customs[vkey] = {}
	(_saved_customs[vkey] as Dictionary)[k] = val
	var sm: Node = get_node_or_null("/root/SaveManager")
	if sm != null and sm.has_method("save_game"):
		sm.call("save_game")


func _spend(amount: int) -> bool:
	var sm: Node = get_node_or_null("/root/SaveManager")
	return sm != null and sm.has_method("spend_cash") and bool(sm.call("spend_cash", amount))


func _cash() -> int:
	var sm: Node = get_node_or_null("/root/SaveManager")
	return int(sm.call("get_cash")) if sm != null and sm.has_method("get_cash") else 0


func _active_actor() -> Node3D:
	var v: Node3D = get_tree().get_first_node_in_group("player_vehicle") as Node3D
	return v if v != null else _player


func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.name = "BayCustomsHUD"
	_hud.layer = 19
	add_child(_hud)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.06, 0.10, 0.93)
	sb.border_color = Color(1.0, 0.56, 0.14, 0.92)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 16.0
	sb.content_margin_right = 16.0
	sb.content_margin_top = 10.0
	sb.content_margin_bottom = 10.0

	_prompt_panel = PanelContainer.new()
	_prompt_panel.anchor_left = 0.5
	_prompt_panel.anchor_right = 0.5
	_prompt_panel.anchor_top = 1.0
	_prompt_panel.anchor_bottom = 1.0
	_prompt_panel.offset_left = -245.0
	_prompt_panel.offset_right = 245.0
	_prompt_panel.offset_top = -172.0
	_prompt_panel.offset_bottom = -132.0
	_prompt_panel.visible = false
	_prompt_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt_panel.add_theme_stylebox_override("panel", sb)
	_hud.add_child(_prompt_panel)
	_prompt_label = Label.new()
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_label.add_theme_font_size_override("font_size", 15)
	_prompt_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt_panel.add_child(_prompt_label)

	_modal = PanelContainer.new()
	_modal.set_anchors_preset(Control.PRESET_CENTER)
	_modal.offset_left = -280.0
	_modal.offset_right = 280.0
	_modal.offset_top = -265.0
	_modal.offset_bottom = 265.0
	_modal.visible = false
	_modal.add_theme_stylebox_override("panel", sb)
	_hud.add_child(_modal)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 8)
	_modal.add_child(outer)
	_modal_title = Label.new()
	_modal_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_modal_title.add_theme_font_size_override("font_size", 18)
	_modal_title.add_theme_color_override("font_color", Color(1.0, 0.72, 0.22))
	outer.add_child(_modal_title)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(scroll)
	_modal_list = VBoxContainer.new()
	_modal_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_modal_list.add_theme_constant_override("separation", 5)
	scroll.add_child(_modal_list)


func _prepare_modal(title: String) -> void:
	_modal_title.text = title
	for c in _modal_list.get_children():
		c.queue_free()
	_modal.visible = true
	_modal_open = true
	if DisplayServer.get_name() != "headless":
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func _add_section_lbl(txt: String) -> void:
	var l := Label.new()
	l.text = txt
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", Color(0.60, 0.85, 1.0))
	_modal_list.add_child(l)


func _add_modal_btn(txt: String, cb: Callable) -> void:
	var btn := Button.new()
	btn.text = txt
	btn.custom_minimum_size = Vector2(0.0, 32.0)
	btn.pressed.connect(cb)
	_modal_list.add_child(btn)


func _close_modal() -> void:
	_modal_open = false
	if is_instance_valid(_modal):
		_modal.visible = false


func _set_prompt(txt: String) -> void:
	if not is_instance_valid(_prompt_panel):
		return
	_prompt_panel.visible = not txt.is_empty()
	if not txt.is_empty():
		_prompt_label.text = txt


func _mat(col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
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


func _notify(msg: String) -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null and bus.has_method("notify"):
		bus.call("notify", msg, 3.0)
