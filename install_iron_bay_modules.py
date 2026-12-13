#!/usr/bin/env python3
from __future__ import annotations

import json
from pathlib import Path

ROOT = Path.home() / "gta-district-sim"


def write_file(rel_path: str, content: str) -> None:
    target = ROOT / rel_path
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(content.lstrip("\n"), encoding="utf-8")
    print(f"[WRITE] {rel_path}")


def install_modules() -> None:
    write_file(
        "modules/nightlife_empire/nightlife_empire_module.gd",
        '''
extends ActivityModule

const MAX_UNCOLLECTED_DAYS := 3

var venues: Dictionary = {
	"neon_dock": {
		"name": "Neon Dock",
		"district": "Waterfront",
		"position": [-38.0, 0.5, 92.0],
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
		var crew_mod := reg.get_module("nightlife_crew")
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
				venues[venue_id].merge(saved[venue_id], true)
''',
    )

    write_file(
        "modules/cribs/cribs_module.gd",
        '''
extends ActivityModule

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
''',
    )

    write_file(
        "modules/nightlife_crew/nightlife_crew_module.gd",
        '''
extends ActivityModule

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
''',
    )

    write_file(
        "modules/sandbox_scalability/sandbox_scalability_module.gd",
        '''
extends ActivityModule

const MAX_POOLED_PEDS := 10
const MAX_POOLED_TRAFFIC := 8
const TARGET_PHYSICS_HZ := 30
const TARGET_MAX_FPS := 60
const RECYCLE_RADIUS := 115.0

var _ped_pool: Array[Node3D] = []
var _traffic_pool: Array[Node3D] = []
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	module_id = "sandbox_scalability"
	display_name = "Sandbox Scalability & Pools"
	version = "1.0.0"


func _ready() -> void:
	_rng.seed = 4082026
	Engine.physics_ticks_per_second = TARGET_PHYSICS_HZ
	Engine.max_fps = TARGET_MAX_FPS
	if get_tree() != null and "physics_interpolation" in get_tree():
		get_tree().set("physics_interpolation", true)


func register_world_nodes(root: Node) -> void:
	if root == null or root.get_node_or_null("AmbientPools") != null:
		return
	var holder := Node3D.new()
	holder.name = "AmbientPools"
	root.add_child(holder)

	var ped_mesh := CapsuleMesh.new()
	ped_mesh.radius = 0.34
	ped_mesh.height = 1.68

	var car_mesh := BoxMesh.new()
	car_mesh.size = Vector3(1.9, 1.2, 4.1)

	for i in range(MAX_POOLED_PEDS):
		var ped := MeshInstance3D.new()
		ped.name = "PedPool_%02d" % i
		ped.mesh = ped_mesh
		var angle := (TAU / float(MAX_POOLED_PEDS)) * float(i)
		ped.position = Vector3(cos(angle) * 24.0, 0.9, sin(angle) * 24.0)
		holder.add_child(ped)
		_ped_pool.append(ped)

	for j in range(MAX_POOLED_TRAFFIC):
		var car := MeshInstance3D.new()
		car.name = "TrafficPool_%02d" % j
		car.mesh = car_mesh
		var lane_x := -4.0 if (j % 2 == 0) else 4.0
		car.position = Vector3(lane_x, 0.7, -90.0 + float(j) * 28.0)
		holder.add_child(car)
		_traffic_pool.append(car)


func _physics_process(delta: float) -> void:
	if world_root == null:
		return
	var player := get_tree().get_first_node_in_group("player") as Node3D
	var center := player.global_position if player != null else Vector3.ZERO

	for i in range(_ped_pool.size()):
		var ped := _ped_pool[i]
		if not is_instance_valid(ped):
			continue
		var dir := 1.0 if (i % 2 == 0) else -1.0
		ped.position.z += dir * 1.4 * delta
		if ped.position.distance_to(center) > RECYCLE_RADIUS:
			var a := _rng.randf_range(0.0, TAU)
			ped.position = Vector3(center.x + cos(a) * 42.0, 0.9, center.z + sin(a) * 42.0)

	for j in range(_traffic_pool.size()):
		var car := _traffic_pool[j]
		if not is_instance_valid(car):
			continue
		var speed := 9.5 if (j % 2 == 0) else -9.5
		car.position.z += speed * delta
		if absf(car.position.z - center.z) > RECYCLE_RADIUS:
			car.position.z = center.z - signf(speed) * (RECYCLE_RADIUS - 10.0)
''',
    )


def install_m03_harbor_getaway() -> None:
    m02_path = ROOT / "data/missions/m02_dockside_pickup.json"
    schema_path = ROOT / "data/schemas/mission.v0.1.schema.json"
    m03_path = ROOT / "data/missions/m03_harbor_getaway.json"

    schema: dict = {}
    if schema_path.exists():
        try:
            schema = json.loads(schema_path.read_text(encoding="utf-8"))
        except Exception:
            schema = {}

    if m02_path.exists():
        m02 = json.loads(m02_path.read_text(encoding="utf-8"))
        m03 = json.loads(json.dumps(m02))
        if "id" in m03:
            m03["id"] = "m03_harbor_getaway"
        if "mission_id" in m03:
            m03["mission_id"] = "m03_harbor_getaway"
        if "title" in m03:
            m03["title"] = "Harbor Getaway"
        if "name" in m03:
            m03["name"] = "Harbor Getaway"
        if "description" in m03:
            m03["description"] = "Clear the dockside checkpoint and deliver the harbor manifest back to the waterfront drop."
        if "reward" in m03 and isinstance(m03["reward"], (int, float)):
            m03["reward"] = 1500
        elif "reward_cash" in m03 and isinstance(m03["reward_cash"], (int, float)):
            m03["reward_cash"] = 1500
        if "next_mission_id" in m03:
            m03["next_mission_id"] = ""

        m03_path.write_text(json.dumps(m03, indent=2) + "\n", encoding="utf-8")
        print("[WRITE] data/missions/m03_harbor_getaway.json (matched m02 schema)")

        props = schema.get("properties", {}) if isinstance(schema, dict) else {}
        addl = schema.get("additionalProperties", True) if isinstance(schema, dict) else True
        if "next_mission_id" in props or addl is not False:
            if m02.get("next_mission_id") != "m03_harbor_getaway":
                m02["next_mission_id"] = "m03_harbor_getaway"
                m02_path.write_text(json.dumps(m02, indent=2) + "\n", encoding="utf-8")
                print("[PATCH] Chained m02_dockside_pickup.json -> m03_harbor_getaway")
        else:
            print("[INFO] Mission schema disallows next_mission_id; left m02 untouched to keep schema PASS.")
    else:
        fallback = {
            "id": "m03_harbor_getaway",
            "title": "Harbor Getaway",
            "description": "Clear the dockside checkpoint and reach the Iron Bay coastal drop.",
            "reward": 1500,
        }
        m03_path.write_text(json.dumps(fallback, indent=2) + "\n", encoding="utf-8")
        print("[WRITE] data/missions/m03_harbor_getaway.json")


def main() -> int:
    install_modules()
    install_m03_harbor_getaway()
    print("[OK] Batch 2 complete.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
