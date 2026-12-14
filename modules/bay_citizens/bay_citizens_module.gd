## Iron Bay Stylized Citizens v1.0.0.
## Replaces generic pedestrian mannequins inside IronBayPedestrians with sculpted, articulated,
## multi-archetype human rigs (diverse skin tones, hairstyles, sunglasses, hats, backpacks, sneakers)
## and adds 22 extra animated sidewalk, boardwalk, and plaza citizens across Iron Bay!
## Zero frozen core edits; --disable-module=bay_citizens safe.
extends "res://scripts/core/activity_module.gd"

const RigBuilder = preload("res://modules/bay_citizens/citizen_rig_builder.gd")
const VERSION: String = "1.0.0"

# Extra scenic pedestrian patrol routes (downtown sidewalks, beach boardwalk, sports park, dealership)
const EXTRA_ROUTES: Array = [
	[Vector3(-48.0, 0.05, -60.0), Vector3(-48.0, 0.05, 68.0)],      # Beach Boardwalk
	[Vector3(-58.0, 0.05, -30.0), Vector3(-58.0, 0.05, 35.0)],      # Waterfront Sports / Gym
	[Vector3(-12.0, 0.05, 8.0), Vector3(56.0, 0.05, 8.0)],          # Armory -> Exotics Plaza
	[Vector3(102.0, 0.05, -70.0), Vector3(102.0, 0.05, 70.0)],      # Central Avenue
	[Vector3(176.0, 0.05, -70.0), Vector3(176.0, 0.05, 70.0)],      # East Downtown Strip
	[Vector3(250.0, 0.05, -50.0), Vector3(250.0, 0.05, 95.0)],      # Skyline Boulevard
	[Vector3(44.0, 0.20, 224.0), Vector3(132.0, 0.20, 224.0)],      # Airport Terminal Curb
]

var _root: Node = null
var _holder: Node3D = null
var _bound: bool = false
var _paused: bool = false
var _upgraded_core: Array[Dictionary] = []     # {ped, rig, last_pos, phase}
var _extra_walkers: Array[Dictionary] = []     # {node, rig, a, b, t, dir, spd, phase}


func _init() -> void:
	module_id = "bay_citizens"
	display_name = "Iron Bay Stylized Citizens"
	version = VERSION


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	print("BayCitizens v%s: module loaded (upgrading street pedestrians + extra boardwalk/plaza citizens)" % VERSION)


func register_world_nodes(root: Node) -> void:
	_root = root
	_bound = false
	_upgraded_core.clear()
	_extra_walkers.clear()
	call_deferred("_wait_and_bind", 0)


func _wait_and_bind(attempt: int) -> void:
	if not is_inside_tree() or not is_instance_valid(_root):
		return
	var peds_root: Node = _root.find_child("IronBayPedestrians", true, false)
	if peds_root == null and attempt < 16:
		get_tree().create_timer(0.35, true).timeout.connect(_wait_and_bind.bind(attempt + 1))
		return
	_bound = true
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null and bus.has_signal("pause_toggled") and not bus.is_connected("pause_toggled", _on_pause):
		bus.connect("pause_toggled", _on_pause)
	if peds_root != null:
		_upgrade_core_pedestrians(peds_root)
	_spawn_extra_citizens()


func _on_pause(p: bool) -> void:
	_paused = p


func _upgrade_core_pedestrians(peds_root: Node) -> void:
	var idx: int = 0
	for child in peds_root.get_children():
		if not (child is Node3D) or not str(child.name).begins_with("Pedestrian_"):
			continue
		var ped: Node3D = child as Node3D
		var orig_vis: Node3D = ped.get_node_or_null("Visual") as Node3D
		if orig_vis != null:
			orig_vis.visible = false
		var existing_up: Node = ped.get_node_or_null("ArticulatedHumanRig")
		if existing_up != null:
			existing_up.queue_free()
		var rig: Node3D = RigBuilder.build_citizen(idx, "civilian")
		ped.add_child(rig)
		_upgraded_core.append({
			"ped": ped,
			"rig": rig,
			"last_pos": ped.global_position,
			"phase": float(idx) * 1.1,
		})
		idx += 1
	print("BayCitizens v%s: upgraded %d core IronBayPedestrians with articulated rigs" % [VERSION, idx])


func _spawn_extra_citizens() -> void:
	if is_instance_valid(_holder):
		_holder.queue_free()
	_holder = Node3D.new()
	_holder.name = "IronBayExtraCitizens"
	_root.add_child(_holder)

	var total: int = 22
	for i in range(total):
		var route: Array = EXTRA_ROUTES[i % EXTRA_ROUTES.size()] as Array
		var a: Vector3 = route[0] as Vector3
		var b: Vector3 = route[1] as Vector3
		var side_off := Vector3(float((i % 3) - 1) * 1.35, 0.0, 0.0) if absf(b.z - a.z) > absf(b.x - a.x) else Vector3(0.0, 0.0, float((i % 3) - 1) * 1.35)
		var pa: Vector3 = a + side_off
		var pb: Vector3 = b + side_off
		var t0: float = fmod(float(i) * 0.27 + 0.11, 0.92)
		var walker := Node3D.new()
		walker.name = "CitizenWalker_%02d" % i
		walker.add_to_group("pedestrians")
		walker.position = pa.lerp(pb, t0)
		var rig: Node3D = RigBuilder.build_citizen(i + 10, "civilian")
		walker.add_child(rig)
		_holder.add_child(walker)
		_extra_walkers.append({
			"node": walker,
			"rig": rig,
			"a": pa,
			"b": pb,
			"t": t0,
			"dir": 1.0 if (i % 2 == 0) else -1.0,
			"spd": 1.35 + float(i % 4) * 0.22,
			"phase": float(i) * 0.85,
		})


func _process(delta: float) -> void:
	if not _bound or _paused:
		return
	# Animate upgraded core pedestrians based on actual travel distance
	for rec in _upgraded_core:
		var ped: Node3D = rec["ped"] as Node3D
		var rig: Node3D = rec["rig"] as Node3D
		if not is_instance_valid(ped) or not is_instance_valid(rig) or not ped.visible:
			continue
		var cur: Vector3 = ped.global_position
		var prev: Vector3 = rec["last_pos"] as Vector3
		var dist: float = Vector2(cur.x - prev.x, cur.z - prev.z).length()
		rec["last_pos"] = cur
		var spd: float = dist / maxf(delta, 0.001)
		var phase: float = float(rec["phase"]) + delta * clampf(spd * 4.2, 0.8, 12.0)
		rec["phase"] = phase
		RigBuilder.animate_stride(rig, phase, clampf(spd / 1.8, 0.0, 1.2))

	# Move & animate extra boulevard/beach citizens
	for w in _extra_walkers:
		var nd: Node3D = w["node"] as Node3D
		var rig: Node3D = w["rig"] as Node3D
		if not is_instance_valid(nd) or not is_instance_valid(rig):
			continue
		var a: Vector3 = w["a"] as Vector3
		var b: Vector3 = w["b"] as Vector3
		var seg_len: float = maxf(1.0, a.distance_to(b))
		var dir: float = float(w["dir"])
		var spd: float = float(w["spd"])
		var t: float = float(w["t"]) + dir * (spd / seg_len) * delta
		if t >= 1.0:
			t = 1.0
			dir = -1.0
		elif t <= 0.0:
			t = 0.0
			dir = 1.0
		w["t"] = t
		w["dir"] = dir
		var next_p: Vector3 = a.lerp(b, t)
		var move_v: Vector3 = (b - a) * dir
		nd.position = next_p
		if move_v.length_squared() > 0.001:
			nd.rotation.y = atan2(move_v.x, move_v.z)
		var phase: float = float(w["phase"]) + delta * spd * 4.4
		w["phase"] = phase
		RigBuilder.animate_stride(rig, phase, 0.95)
