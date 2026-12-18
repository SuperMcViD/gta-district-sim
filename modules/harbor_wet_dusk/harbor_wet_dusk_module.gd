extends ActivityModule
class_name HarborWetDuskModule

const DISABLE_FLAG := "--disable-module=harbor_wet_dusk"

func _init() -> void:
	module_id = "harbor_wet_dusk"
	display_name = "Harbor Wet Dusk"

func _ready() -> void:
	if OS.get_cmdline_user_args().has(DISABLE_FLAG) or DisplayServer.get_name() == "headless":
		return
	_apply_dusk_budget()

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key_event := event as InputEventKey
	if key_event.pressed and not key_event.echo and key_event.keycode == KEY_F9:
		if has_method("set_module_enabled"):
			call("set_module_enabled", module_id, not is_processing_unhandled_input())

func _apply_dusk_budget() -> void:
	if not is_inside_tree():
		return
	for node in get_tree().get_nodes_in_group("boulevard_deco_surfaces"):
		_safe_set_instance_shader_param(node, "wetness_mix", 0.65)
		_safe_set_instance_shader_param(node, "neon_clamp", 1.35)

func _safe_set_instance_shader_param(node: Node, param: StringName, value: Variant) -> void:
	if node == null or not (node is GeometryInstance3D):
		return
	var geo := node as GeometryInstance3D
	if geo.material_override == null and geo.get_surface_override_material_count() == 0:
		return
	geo.set_instance_shader_parameter(param, value)
