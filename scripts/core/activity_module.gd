class_name ActivityModule
extends Node

@export var module_id: String = ""
@export var display_name: String = ""
@export var version: String = "1.0.0"

var world_root: Node = null


func initialize(root: Node) -> void:
	world_root = root
	register_world_nodes(root)


func register_world_nodes(_root: Node) -> void:
	pass


func on_day_passed(_day_index: int) -> void:
	pass


func get_hud_summary() -> Dictionary:
	return {
		"module_id": module_id,
		"display_name": display_name,
		"status": "ready",
	}


func save_state() -> Dictionary:
	return {}


func load_state(_data: Dictionary) -> void:
	pass
