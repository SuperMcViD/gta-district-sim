extends CanvasLayer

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
