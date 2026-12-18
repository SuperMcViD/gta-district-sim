extends Node3D

@export var player_vehicle: Node3D
@export var start_on_ready: bool = true

@onready var checkpoints_root: Node3D = $Checkpoints
@onready var beacon: MeshInstance3D = $Beacon
@onready var timer_label: Label = $MissionHUD/MarginContainer/VBoxContainer/TimerLabel
@onready var progress_label: Label = $MissionHUD/MarginContainer/VBoxContainer/ProgressLabel
@onready var distance_label: Label = $MissionHUD/MarginContainer/VBoxContainer/DistanceLabel

var _checkpoints: Array[Area3D] = []
var _current_index: int = 0
var _elapsed_time: float = 0.0
var _running: bool = false
var _finished: bool = false

func _ready() -> void:
	for child in checkpoints_root.get_children():
		if child is Area3D:
			_checkpoints.append(child)
			child.body_entered.connect(_on_checkpoint_entered.bind(_checkpoints.size() - 1))
			child.monitoring = false

	if _checkpoints.is_empty():
		push_warning("MissionLoop: No Area3D checkpoints found under Checkpoints.")
		beacon.visible = false
		return

	if start_on_ready:
		start_mission()

func _process(delta: float) -> void:
	if _running:
		_elapsed_time += delta
		_update_hud()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R:
		start_mission()

func start_mission() -> void:
	_current_index = 0
	_elapsed_time = 0.0
	_finished = false
	_running = true
	_activate_checkpoint(_current_index)
	_update_hud()

func _activate_checkpoint(index: int) -> void:
	for i in _checkpoints.size():
		_checkpoints[i].monitoring = (i == index)

	var target: Area3D = _checkpoints[index]
	beacon.visible = true
	beacon.global_position = target.global_position + Vector3(0.0, 14.0, 0.0)

func _on_checkpoint_entered(body: Node3D, index: int) -> void:
	if not _running or index != _current_index:
		return

	if player_vehicle != null and body != player_vehicle and not player_vehicle.is_ancestor_of(body):
		return

	_current_index += 1
	if _current_index >= _checkpoints.size():
		_finish_mission()
	else:
		_activate_checkpoint(_current_index)

func _finish_mission() -> void:
	_running = false
	_finished = true
	beacon.visible = false
	for cp in _checkpoints:
		cp.monitoring = false
	progress_label.text = "FINISH  %d / %d" % [_checkpoints.size(), _checkpoints.size()]
	distance_label.text = "Press R to Restart"

func _update_hud() -> void:
	var mins: int = int(_elapsed_time) / 60
	var secs: float = fmod(_elapsed_time, 60.0)
	timer_label.text = "TIME  %02d:%05.2f" % [mins, secs]

	if _finished:
		return

	progress_label.text = "CP  %d / %d" % [_current_index + 1, _checkpoints.size()]

	if player_vehicle != null and _current_index < _checkpoints.size():
		var dist: float = player_vehicle.global_position.distance_to(_checkpoints[_current_index].global_position)
		distance_label.text = "DIST  %d m" % int(dist)
