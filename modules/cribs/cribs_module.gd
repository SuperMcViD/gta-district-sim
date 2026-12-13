extends "res://scripts/core/activity_module.gd"

var cribs: Dictionary = {
	"harbor_loft": {
		"name": "Harbor Loft",
		"position": [-24.0, 0.5, -28.0],
		"owned": true,
		"cost": 0,
		"garage_slots": 2,
	},
	"bayside_penthouse": {
		"name": "Bayside Penthouse",
		"position": [-62.0, 0.5, -74.0],
		"owned": false,
		"cost": 6000,
		"garage_slots": 4,
	},
	"crown_heights_townhouse": {
		"name": "Crown Heights Townhouse",
		"position": [88.0, 0.5, 18.0],
		"owned": false,
		"cost": 4200,
		"garage_slots": 3,
	},
}


func _init() -> void:
	module_id = "cribs"
	display_name = "Iron Bay Cribs"
	version = "1.0.0"


func register_world_nodes(root: Node) -> void:
	if root == null or root.get_node_or_null("CribsMarkers") != null:
		return
	var holder := Node3D.new()
	holder.name = "CribsMarkers"
	root.add_child(holder)
	for crib_id in cribs.keys():
		var c: Dictionary = cribs[crib_id]
		var p: Array = c["position"]
		var node := Node3D.new()
		node.name = str(crib_id)
		node.position = Vector3(float(p[0]), float(p[1]), float(p[2]))
		holder.add_child(node)


func purchase_crib(crib_id: String) -> bool:
	if not cribs.has(crib_id):
		return false
	var c: Dictionary = cribs[crib_id]
	if bool(c["owned"]):
		return false
	var sm := get_node_or_null("/root/SaveManager")
	if sm == null or not sm.spend_cash(int(c["cost"])):
		return false
	c["owned"] = true
	cribs[crib_id] = c
	sm.save_game()
	var eb := get_node_or_null("/root/EventBus")
	if eb != null:
		eb.notify("Unlocked crib: %s" % str(c["name"]), 3.5)
	return true


func rest_at_crib(crib_id: String) -> bool:
	if not cribs.has(crib_id) or not bool(cribs[crib_id]["owned"]):
		return false
	var sm := get_node_or_null("/root/SaveManager")
	if sm != null:
		var new_day: int = sm.advance_day()
		var eb := get_node_or_null("/root/EventBus")
		if eb != null:
			eb.notify("Rested at %s — Welcome to Day %d." % [str(cribs[crib_id]["name"]), new_day], 3.5)
	return true


func save_state() -> Dictionary:
	return {"cribs": cribs.duplicate(true)}


func load_state(data: Dictionary) -> void:
	if data.has("cribs") and typeof(data["cribs"]) == TYPE_DICTIONARY:
		for crib_id in (data["cribs"] as Dictionary).keys():
			if cribs.has(crib_id):
				cribs[crib_id].merge(data["cribs"][crib_id], true)
