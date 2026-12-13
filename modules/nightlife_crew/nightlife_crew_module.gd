extends "res://scripts/core/activity_module.gd"

var roster: Dictionary = {
	"sound_engineer": {
		"name": "Marcus Vance",
		"role": "Sound Engineer",
		"hired": false,
		"hire_cost": 1400,
		"income_bonus": 0.12,
	},
	"head_security": {
		"name": "Elena Soto",
		"role": "Head of Security",
		"hired": false,
		"hire_cost": 1800,
		"income_bonus": 0.10,
	},
	"logistics_lead": {
		"name": "Devon Brooks",
		"role": "Logistics Coordinator",
		"hired": false,
		"hire_cost": 1600,
		"income_bonus": 0.15,
	},
	"valet_captain": {
		"name": "Nadia Patel",
		"role": "Valet Operations Lead",
		"hired": false,
		"hire_cost": 1200,
		"income_bonus": 0.08,
	},
}


func _init() -> void:
	module_id = "nightlife_crew"
	display_name = "Nightlife Crew"
	version = "1.0.0"


func hire_member(member_id: String) -> bool:
	if not roster.has(member_id):
		return false
	var m: Dictionary = roster[member_id]
	if bool(m["hired"]):
		return false
	var sm := get_node_or_null("/root/SaveManager")
	if sm == null or not sm.spend_cash(int(m["hire_cost"])):
		return false
	m["hired"] = true
	roster[member_id] = m
	sm.save_game()
	var eb := get_node_or_null("/root/EventBus")
	if eb != null:
		eb.notify("Hired %s (%s)." % [str(m["name"]), str(m["role"])], 3.5)
	return true


func get_income_multiplier() -> float:
	var mult := 1.0
	for m in roster.values():
		if bool(m["hired"]):
			mult += float(m["income_bonus"])
	return mult


func save_state() -> Dictionary:
	return {"roster": roster.duplicate(true)}


func load_state(data: Dictionary) -> void:
	if data.has("roster") and typeof(data["roster"]) == TYPE_DICTIONARY:
		for member_id in (data["roster"] as Dictionary).keys():
			if roster.has(member_id):
				roster[member_id].merge(data["roster"][member_id], true)
