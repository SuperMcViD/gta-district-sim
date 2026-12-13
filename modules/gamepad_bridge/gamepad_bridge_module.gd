extends "res://scripts/core/activity_module.gd"

## Xbox Series X|S controller support for Iron Bay (Dec 11 2026). Works over Bluetooth on macOS
## and Windows 11; any controller Godot maps to the standard (SDL) layout behaves the same.
##  - adds joypad events to the existing InputMap actions at startup (project.godot is untouched)
##  - right stick = camera look, right-stick click = recentre camera behind you
##  - buttons for features the game reads as raw keys (R, L, Tab, F1, F3, F4) inject that key's
##    press / release, so every existing keyboard handler works unchanged
##  - Menu opens the pause menu with Resume focused (D-pad + A to pick Restart Scene)
##  - toast when a controller connects / disconnects, short rumble on MISSION PASSED

const LOOK_DEADZONE := 0.18
const LOOK_YAW_SPEED := 2.8
const LOOK_PITCH_SPEED := 1.9
const PITCH_MIN_DEG := -55.0
const PITCH_MAX_DEG := 20.0

## action -> joypad inputs: ["b", button] or ["a", axis, direction]
const ACTION_PAD := {
	"move_forward": [["a", JOY_AXIS_LEFT_Y, -1.0]],
	"move_back": [["a", JOY_AXIS_LEFT_Y, 1.0]],
	"move_left": [["a", JOY_AXIS_LEFT_X, -1.0]],
	"move_right": [["a", JOY_AXIS_LEFT_X, 1.0]],
	"steer_left": [["a", JOY_AXIS_LEFT_X, -1.0]],
	"steer_right": [["a", JOY_AXIS_LEFT_X, 1.0]],
	"accelerate": [["a", JOY_AXIS_TRIGGER_RIGHT, 1.0]],
	"brake_reverse": [["a", JOY_AXIS_TRIGGER_LEFT, 1.0]],
	"brake": [["a", JOY_AXIS_TRIGGER_LEFT, 1.0]],
	"jump": [["b", JOY_BUTTON_A]],
	"handbrake": [["b", JOY_BUTTON_B], ["b", JOY_BUTTON_RIGHT_SHOULDER]],
	"interact_vehicle": [["b", JOY_BUTTON_Y]],
	"sprint": [["b", JOY_BUTTON_LEFT_SHOULDER], ["b", JOY_BUTTON_LEFT_STICK]],
	"nitro": [["b", JOY_BUTTON_LEFT_SHOULDER]],
	"pause": [["b", JOY_BUTTON_START]],
}
## analog deadzones (keyboard keys are unaffected)
const ACTION_DEADZONE := {
	"move_forward": 0.3, "move_back": 0.3, "move_left": 0.3, "move_right": 0.3,
	"steer_left": 0.25, "steer_right": 0.25,
	"accelerate": 0.15, "brake_reverse": 0.15, "brake": 0.15,
}
## controller button -> keyboard key it stands in for
const BUTTON_KEYS := {
	JOY_BUTTON_X: KEY_R,
	JOY_BUTTON_DPAD_UP: KEY_L,
	JOY_BUTTON_DPAD_DOWN: KEY_F3,
	JOY_BUTTON_DPAD_LEFT: KEY_F4,
	JOY_BUTTON_DPAD_RIGHT: KEY_TAB,
	JOY_BUTTON_BACK: KEY_F1,
}


func _init() -> void:
	module_id = "gamepad_bridge"
	display_name = "Gamepad Bridge"


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_add_pad_bindings()
	Input.joy_connection_changed.connect(_on_joy_connection_changed)
	var eb: Node = get_node_or_null("/root/EventBus")
	if eb:
		eb.connect("pause_toggled", _on_pause_toggled)
		eb.connect("mission_completed", _on_mission_completed)


func register_world_nodes(_root: Node) -> void:
	var pads: Array[int] = Input.get_connected_joypads()
	if not pads.is_empty():
		call_deferred("_toast", "Controller ready: %s" % Input.get_joy_name(pads[0]), 3.0)


func _add_pad_bindings() -> void:
	for action: String in ACTION_PAD.keys():
		if not InputMap.has_action(action):
			continue
		for spec in ACTION_PAD[action]:
			var s: Array = spec as Array
			var ev: InputEvent = null
			if str(s[0]) == "b":
				var jb := InputEventJoypadButton.new()
				jb.button_index = int(s[1]) as JoyButton
				ev = jb
			else:
				var jm := InputEventJoypadMotion.new()
				jm.axis = int(s[1]) as JoyAxis
				jm.axis_value = float(s[2])
				ev = jm
			ev.device = -1
			if not InputMap.action_has_event(action, ev):
				InputMap.action_add_event(action, ev)
		if ACTION_DEADZONE.has(action):
			InputMap.action_set_deadzone(action, float(ACTION_DEADZONE[action]))


func _input(event: InputEvent) -> void:
	if not (event is InputEventJoypadButton):
		return
	var jb := event as InputEventJoypadButton
	if jb.button_index == JOY_BUTTON_RIGHT_STICK:
		if jb.pressed and not get_tree().paused:
			_recenter_camera()
		return
	if not BUTTON_KEYS.has(jb.button_index):
		return
	# while paused the D-pad navigates the pause menu instead
	if get_tree().paused and jb.button_index != JOY_BUTTON_BACK and jb.pressed:
		return
	var key := InputEventKey.new()
	var kc: int = int(BUTTON_KEYS[jb.button_index])
	key.keycode = kc as Key
	key.physical_keycode = kc as Key
	key.pressed = jb.pressed
	Input.parse_input_event(key)


func _process(delta: float) -> void:
	if get_tree().paused:
		return
	var pads: Array[int] = Input.get_connected_joypads()
	if pads.is_empty():
		return
	var look := Vector2.ZERO
	for pad in pads:
		var v := Vector2(Input.get_joy_axis(pad, JOY_AXIS_RIGHT_X), Input.get_joy_axis(pad, JOY_AXIS_RIGHT_Y))
		if v.length() > look.length():
			look = v
	var mag: float = minf(look.length(), 1.0)
	if mag < LOOK_DEADZONE:
		return
	# rescale past the deadzone, then square for fine aim near centre
	var strength: float = inverse_lerp(LOOK_DEADZONE, 1.0, mag)
	look = look.normalized() * strength * strength
	var rig: Node = get_tree().get_first_node_in_group(&"camera_rig")
	if rig == null:
		return
	var yaw_v: Variant = rig.get("yaw")
	var pitch_v: Variant = rig.get("pitch")
	if not (is_instance_valid(yaw_v) and yaw_v is Node3D and is_instance_valid(pitch_v) and pitch_v is Node3D):
		return
	(yaw_v as Node3D).rotate_y(-look.x * LOOK_YAW_SPEED * delta)
	var pitch_n := pitch_v as Node3D
	pitch_n.rotation.x = clampf(pitch_n.rotation.x - look.y * LOOK_PITCH_SPEED * delta, deg_to_rad(PITCH_MIN_DEG), deg_to_rad(PITCH_MAX_DEG))
	rig.set("_idle", 0.0)


func _recenter_camera() -> void:
	var rig: Node = get_tree().get_first_node_in_group(&"camera_rig")
	if rig == null:
		return
	var yaw_v: Variant = rig.get("yaw")
	var pitch_v: Variant = rig.get("pitch")
	var target_v: Variant = rig.get("target")
	if not (is_instance_valid(yaw_v) and yaw_v is Node3D and is_instance_valid(target_v) and target_v is Node3D):
		return
	var target := target_v as Node3D
	var facing: Node3D = target
	if not (target is VehicleBody3D):
		var hero: Node3D = target.get_node_or_null("IronBayHeroVisual") as Node3D
		if hero:
			facing = hero
	var f: Vector3 = facing.global_transform.basis.z
	f.y = 0.0
	if f.length_squared() < 0.01:
		return
	(yaw_v as Node3D).rotation.y = atan2(-f.x, -f.z)
	if is_instance_valid(pitch_v) and pitch_v is Node3D:
		(pitch_v as Node3D).rotation.x = deg_to_rad(-12.0)


func _on_pause_toggled(paused: bool) -> void:
	if not paused or Input.get_connected_joypads().is_empty():
		return
	var scene: Node = get_tree().current_scene
	if scene == null:
		return
	var resume: Control = scene.get_node_or_null("UI/HUDMinimal/Root/PauseOverlay/Center/Panel/VBox/ResumeButton") as Control
	if resume:
		resume.call_deferred("grab_focus")


func _on_mission_completed(_mission_id: String, _reward: int) -> void:
	for pad in Input.get_connected_joypads():
		Input.start_joy_vibration(pad, 0.35, 0.6, 0.4)


func _on_joy_connection_changed(device: int, connected: bool) -> void:
	if connected:
		_toast("Controller connected: %s" % Input.get_joy_name(device), 3.0)
	else:
		_toast("Controller disconnected", 3.0)


func _toast(msg: String, secs: float) -> void:
	var eb: Node = get_node_or_null("/root/EventBus")
	if eb and eb.has_method("notify"):
		eb.call("notify", msg, secs)
