extends "res://scripts/core/activity_module.gd"

const MAX_UNCOLLECTED_DAYS := 3

var venues: Dictionary = {
	"neon_dock": {
		"name": "Neon Dock",
		"district": "Waterfront",
		"position": [-29.5, 0.5, 92.0],  # Dec 13 (Claude): was x=-38, the middle of the coast road
		"owned": false,
		"cost": 4500,
		"tier": 1,
		"max_tier": 3,
		"base_daily_income": 650,
		"safe_cash": 0,
		"uncollected_days": 0,
		"dj_booked": false,
		"security_level": 1,
	},
	"the_vault": {
		"name": "The Vault",
		"district": "Financial Pier",
		"position": [54.0, 0.5, -48.0],
		"owned": false,
		"cost": 7500,
		"tier": 1,
		"max_tier": 3,
		"base_daily_income": 1050,
		"safe_cash": 0,
		"uncollected_days": 0,
		"dj_booked": false,
		"security_level": 1,
	},
	"bayside_tiki": {
		"name": "Bayside Tiki",
		"district": "Boardwalk",
		"position": [-96.0, 0.5, 42.0],
		"owned": false,
		"cost": 3200,
		"tier": 1,
		"max_tier": 3,
		"base_daily_income": 480,
		"safe_cash": 0,
		"uncollected_days": 0,
		"dj_booked": false,
		"security_level": 1,
	},
	"iron_room": {
		"name": "Iron Room",
		"district": "Foundry Row",
		"position": [68.0, 0.5, 76.0],
		"owned": false,
		"cost": 9800,
		"tier": 1,
		"max_tier": 3,
		"base_daily_income": 1400,
		"safe_cash": 0,
		"uncollected_days": 0,
		"dj_booked": false,
		"security_level": 1,
	},
}

var active_venue_mission: String = ""


func _init() -> void:
	module_id = "nightlife_empire"
	display_name = "Nightlife Empire"
	version = "1.0.0"


func register_world_nodes(root: Node) -> void:
	if root == null or root.get_node_or_null("NightlifeVenues") != null:
		return
	var holder := Node3D.new()
	holder.name = "NightlifeVenues"
	root.add_child(holder)

	for venue_id in venues.keys():
		var v: Dictionary = venues[venue_id]
		var pos_arr: Array = v["position"]
		var marker := Node3D.new()
		marker.name = str(venue_id)
		marker.position = Vector3(float(pos_arr[0]), float(pos_arr[1]), float(pos_arr[2]))
		holder.add_child(marker)

		var staff := MeshInstance3D.new()
		staff.name = "StaffNPC"
		var cap := CapsuleMesh.new()
		cap.radius = 0.35
		cap.height = 1.7
		staff.mesh = cap
		staff.position = Vector3(2.0, 0.85, 0.0)
		marker.add_child(staff)


func purchase_venue(venue_id: String) -> bool:
	if not venues.has(venue_id):
		return false
	var v: Dictionary = venues[venue_id]
	if bool(v["owned"]):
		return false
	var sm := get_node_or_null("/root/SaveManager")
	if sm == null or not sm.spend_cash(int(v["cost"])):
		return false
	v["owned"] = true
	venues[venue_id] = v
	var eb := get_node_or_null("/root/EventBus")
	if eb != null:
		eb.venue_purchased.emit(venue_id, int(v["cost"]))
		eb.notify("Purchased %s!" % str(v["name"]), 3.5)
	sm.save_game()
	return true


func upgrade_venue(venue_id: String) -> bool:
	if not venues.has(venue_id):
		return false
	var v: Dictionary = venues[venue_id]
	if not bool(v["owned"]) or int(v["tier"]) >= int(v["max_tier"]):
		return false
	var upgrade_cost := int(v["cost"]) * int(v["tier"]) / 2
	var sm := get_node_or_null("/root/SaveManager")
	if sm == null or not sm.spend_cash(upgrade_cost):
		return false
	v["tier"] = int(v["tier"]) + 1
	venues[venue_id] = v
	var eb := get_node_or_null("/root/EventBus")
	if eb != null:
		eb.venue_upgraded.emit(venue_id, int(v["tier"]))
		eb.notify("%s upgraded to Tier %d!" % [str(v["name"]), int(v["tier"])], 3.5)
	sm.save_game()
	return true


func on_day_passed(_day_index: int) -> void:
	var crew_bonus := 1.0
	var reg := get_node_or_null("/root/ModuleRegistry")
	if reg != null:
		var crew_mod: Node = reg.get_module("nightlife_crew")
		if crew_mod != null and crew_mod.has_method("get_income_multiplier"):
			crew_bonus = float(crew_mod.call("get_income_multiplier"))

	for venue_id in venues.keys():
		var v: Dictionary = venues[venue_id]
		if not bool(v["owned"]):
			continue
		var days_queued := int(v["uncollected_days"])
		if days_queued >= MAX_UNCOLLECTED_DAYS:
			continue
		var dj_mult := 1.25 if bool(v["dj_booked"]) else 1.0
		var daily := int(round(float(v["base_daily_income"]) * float(v["tier"]) * dj_mult * crew_bonus))
		v["safe_cash"] = int(v["safe_cash"]) + daily
		v["uncollected_days"] = days_queued + 1
		v["dj_booked"] = false
		venues[venue_id] = v


func collect_safe(venue_id: String) -> int:
	if not venues.has(venue_id):
		return 0
	var v: Dictionary = venues[venue_id]
	var amount := int(v["safe_cash"])
	if amount <= 0:
		return 0
	v["safe_cash"] = 0
	v["uncollected_days"] = 0
	venues[venue_id] = v
	var sm := get_node_or_null("/root/SaveManager")
	if sm != null:
		sm.add_cash(amount)
		sm.save_game()
	var eb := get_node_or_null("/root/EventBus")
	if eb != null:
		eb.safe_collected.emit(venue_id, amount)
		eb.notify("Collected $%d from %s safe." % [amount, str(v["name"])], 3.5)
	return amount


func run_venue_job(venue_id: String, job_type: String) -> bool:
	if not venues.has(venue_id):
		return false
	var v: Dictionary = venues[venue_id]
	if not bool(v["owned"]):
		return false
	if job_type not in ["book_dj", "bouncer", "raid_defense"]:
		return false
	active_venue_mission = "%s:%s" % [venue_id, job_type]
	var reward := 0
	if job_type == "book_dj":
		v["dj_booked"] = true
		reward = 300
	elif job_type == "bouncer":
		v["security_level"] = mini(5, int(v["security_level"]) + 1)
		reward = 450
	elif job_type == "raid_defense":
		reward = 850
	venues[venue_id] = v
	var sm := get_node_or_null("/root/SaveManager")
	if sm != null:
		sm.add_cash(reward)
		sm.save_game()
	var eb := get_node_or_null("/root/EventBus")
	if eb != null:
		eb.activity_completed.emit(module_id, active_venue_mission, reward)
		eb.notify("%s job '%s' complete (+$%d)." % [str(v["name"]), job_type, reward], 3.5)
	return true


func save_state() -> Dictionary:
	return {"venues": venues.duplicate(true)}


func load_state(data: Dictionary) -> void:
	if data.has("venues") and typeof(data["venues"]) == TYPE_DICTIONARY:
		var saved: Dictionary = data["venues"]
		for venue_id in saved.keys():
			if venues.has(venue_id) and typeof(saved[venue_id]) == TYPE_DICTIONARY:
				# Positions are layout, not progress: keep the current ones over old saves.
				var sv: Dictionary = (saved[venue_id] as Dictionary).duplicate()
				sv.erase("position")
				venues[venue_id].merge(sv, true)
