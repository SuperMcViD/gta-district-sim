extends CanvasLayer

@onready var cash_label: Label = get_node_or_null("Root/TopBar/CashLabel") as Label
@onready var day_label: Label = get_node_or_null("Root/TopBar/DayLabel") as Label
@onready var wanted_label: Label = get_node_or_null("Root/TopBar/WantedLabel") as Label
@onready var mission_label: Label = get_node_or_null("Root/MissionPanel/MissionLabel") as Label
@onready var speed_label: Label = get_node_or_null("Root/BottomRight/SpeedLabel") as Label
@onready var prompt_label: Label = get_node_or_null("Root/BottomCenter/PromptLabel") as Label
@onready var toast_label: Label = get_node_or_null("Root/ToastLabel") as Label
@onready var pause_panel: Control = get_node_or_null("Root/PauseOverlay") as Control
@onready var resume_btn: Button = get_node_or_null("Root/PauseOverlay/Center/Panel/VBox/ResumeButton") as Button
@onready var save_btn: Button = get_node_or_null("Root/PauseOverlay/Center/Panel/VBox/SaveButton") as Button
@onready var load_btn: Button = get_node_or_null("Root/PauseOverlay/Center/Panel/VBox/LoadButton") as Button
@onready var next_day_btn: Button = get_node_or_null("Root/PauseOverlay/Center/Panel/VBox/NextDayButton") as Button
@onready var quit_btn: Button = get_node_or_null("Root/PauseOverlay/Center/Panel/VBox/QuitButton") as Button

var _active_vehicle: Node3D = null
var _toast_timer: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("hud")
	if pause_panel != null:
		pause_panel.visible = false
	if toast_label != null:
		toast_label.visible = false
	if prompt_label != null:
		prompt_label.visible = false

	_wire_buttons()
	_wire_event_bus()
	_refresh_initial_state()


func _wire_buttons() -> void:
	if resume_btn != null:
		resume_btn.pressed.connect(func(): set_paused(false))
	if save_btn != null:
		save_btn.pressed.connect(_on_save_pressed)
	if load_btn != null:
		load_btn.pressed.connect(_on_load_pressed)
	if next_day_btn != null:
		next_day_btn.pressed.connect(_on_next_day_pressed)
	if quit_btn != null:
		quit_btn.pressed.connect(func(): get_tree().quit())


func _wire_event_bus() -> void:
	var eb := get_node_or_null("/root/EventBus")
	if eb == null:
		return
	eb.cash_changed.connect(_on_cash_changed)
	eb.wanted_level_changed.connect(_on_wanted_changed)
	eb.mission_started.connect(_on_mission_started)
	eb.mission_objective_updated.connect(_on_mission_objective_updated)
	eb.mission_completed.connect(_on_mission_completed)
	eb.mission_failed.connect(_on_mission_failed)
	eb.day_passed.connect(_on_day_passed)
	eb.player_entered_vehicle.connect(_on_player_entered_vehicle)
	eb.player_exited_vehicle.connect(_on_player_exited_vehicle)
	eb.vehicle_prompt_changed.connect(_on_vehicle_prompt_changed)
	eb.notification_posted.connect(_on_notification_posted)


func _refresh_initial_state() -> void:
	var sm := get_node_or_null("/root/SaveManager")
	if sm != null:
		_on_cash_changed(sm.get_cash(), 0)
		_on_day_passed(sm.get_day())
		_on_wanted_changed(int(sm.state.get("wanted_level", 0)), 0.0)
	if mission_label != null:
		mission_label.text = "Iron Bay — Free Roam (Drive to Coastal Drop or Dockside Pickup)"


func _unhandled_input(event: InputEvent) -> void:
	if InputMap.has_action("pause") and event.is_action_pressed("pause"):
		set_paused(not get_tree().paused)
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0 and toast_label != null:
			toast_label.visible = false

	if speed_label != null:
		if is_instance_valid(_active_vehicle) and _active_vehicle is RigidBody3D:
			var kmh := (_active_vehicle as RigidBody3D).linear_velocity.length() * 3.6
			speed_label.text = "%d km/h  |  %s" % [int(round(kmh)), _active_vehicle.name]
		else:
			speed_label.text = "ON FOOT  |  RMB: Camera"


func set_paused(paused: bool) -> void:
	get_tree().paused = paused
	if pause_panel != null:
		pause_panel.visible = paused
	if paused:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	var eb := get_node_or_null("/root/EventBus")
	if eb != null:
		eb.pause_toggled.emit(paused)


func _on_save_pressed() -> void:
	var sm := get_node_or_null("/root/SaveManager")
	if sm != null and sm.save_game():
		_on_notification_posted("Game saved to iron_bay_save.json", 3.0)


func _on_load_pressed() -> void:
	var sm := get_node_or_null("/root/SaveManager")
	if sm != null and sm.load_game():
		_refresh_initial_state()
		_on_notification_posted("Save file loaded.", 3.0)


func _on_next_day_pressed() -> void:
	var sm := get_node_or_null("/root/SaveManager")
	if sm != null:
		var d: int = sm.advance_day()
		_on_notification_posted("Advanced to Day %d." % d, 3.0)


func _on_cash_changed(new_total: int, _delta: int) -> void:
	if cash_label != null:
		cash_label.text = "$%d" % new_total


func _on_day_passed(day_index: int) -> void:
	if day_label != null:
		day_label.text = "DAY %d" % day_index


func _on_wanted_changed(level: int, _heat: float) -> void:
	if wanted_label == null:
		return
	if level <= 0:
		wanted_label.text = "WANTED: CLEAR"
	else:
		wanted_label.text = "WANTED: %s" % "*".repeat(clampi(level, 1, 5))


func _on_mission_started(_mission_id: String, title: String) -> void:
	if mission_label != null:
		mission_label.text = "MISSION: %s" % title


func _on_mission_objective_updated(_mission_id: String, objective_text: String) -> void:
	if mission_label != null:
		mission_label.text = "OBJECTIVE: %s" % objective_text


func _on_mission_completed(mission_id: String, reward: int) -> void:
	if mission_label != null:
		mission_label.text = "COMPLETED: %s (+$%d)" % [mission_id, reward]
	_on_notification_posted("Mission Complete: %s (+$%d)" % [mission_id, reward], 4.0)


func _on_mission_failed(mission_id: String, reason: String) -> void:
	if mission_label != null:
		mission_label.text = "FAILED: %s — %s" % [mission_id, reason]


func _on_player_entered_vehicle(vehicle: Node) -> void:
	_active_vehicle = vehicle as Node3D


func _on_player_exited_vehicle(_vehicle: Node) -> void:
	_active_vehicle = null


func _on_vehicle_prompt_changed(is_visible: bool, prompt_text: String) -> void:
	if prompt_label != null:
		prompt_label.visible = is_visible
		prompt_label.text = prompt_text


func _on_notification_posted(message: String, duration: float) -> void:
	if toast_label != null:
		toast_label.text = message
		toast_label.visible = true
		_toast_timer = maxf(duration, 1.5)
