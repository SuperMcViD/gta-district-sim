extends "res://scripts/core/activity_module.gd"

## Iron Bay mission flow (test-run pass, Dec 11 2026).
## MissionRunner (core) only emits its own signals and nothing relayed them, so the HUD never showed
## objectives, rewards were never paid and m01 never chained into m02. This module:
##  - relays MissionRunner -> EventBus (HUD objective text with distance + timer, pass / fail)
##  - pays reward_cash through SaveManager and records completed missions
##  - chains missions through "next_mission_id" in data/missions/*.json and retries failed missions
##  - draws one district-wide beacon (light pillar + ground ring + arrow + light) on the live objective
##  - stages a mission vehicle at its authored enter_vehicle spot (m02 hauler waits at the yard)
## Re-binds on every bind_world(), so Esc > Restart Scene starts the chain cleanly again.

const VERSION: String = "1.1.0"
const CHAIN_DELAY_SEC := 3.5
const CUTSCENE_LEAD_IN_SEC := 1.35
const RETRY_DELAY_SEC := 3.0
const TEXT_REFRESH_SEC := 0.25
const BEAM_HEIGHT := 42.0
const STAGE_VEHICLES_FOR := ["m02_dockside_pickup", "m03_harbor_getaway"]
const TRANSITION_CUTSCENES := {
	"m01_coastal_drop": "m01_coastal_drop_to_m02",
	"m02_dockside_pickup": "m02_to_m03_harbor_getaway",
}
const TRANSITION_ANCHORS := {
	"m01_coastal_drop": Vector3(-85.0, 0.5, 190.0),
	"m02_dockside_pickup": Vector3(95.0, 0.5, -15.0),
}
const PLACE_NAMES := {
	"m01_coastal_drop:s2_drop_off": "the Coastal Drop plaza",
	"m02_dockside_pickup:s1_reach_yard": "the Dockside Yard",
	"m02_dockside_pickup:s3_deliver_truck": "the Delivery Bay",
	"m03_harbor_getaway:s1_reach_yard": "the Dockside Yard",
	"m03_harbor_getaway:s3_deliver_truck": "the Delivery Bay",
}
const VEHICLE_LABELS := {"sedan_sport_01": "Sedan Sport", "pickup_utility_01": "Pickup Hauler"}
const MISSION_COLORS := {
	"m01_coastal_drop": Color(0.15, 1.0, 0.62),
	"m02_dockside_pickup": Color(0.25, 0.72, 1.0),
	"m03_harbor_getaway": Color(1.0, 0.3, 0.7),
}
const DEFAULT_COLOR := Color(0.2, 0.9, 1.0)
const VEHICLE_TARGET_COLOR := Color(1.0, 0.78, 0.18)

const BEAM_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec4 beam_color : source_color = vec4(0.2, 1.0, 0.6, 1.0);
uniform float intensity = 0.85;
uniform float beam_height = 42.0;

varying float vy;

void vertex() {
	vy = clamp(VERTEX.y / beam_height + 0.5, 0.0, 1.0);
}

void fragment() {
	float edge = pow(clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 2.0);
	float fade = pow(1.0 - vy, 2.4);
	float bands = 0.85 + 0.15 * sin(vy * 48.0 - TIME * 4.0);
	ALBEDO = beam_color.rgb * intensity * edge * fade * bands;
}
"""

var _runner: Node = null
var _state_machine: Node = null
var _wanted_controller: Node = null
var _world: Node3D = null

var _mission: Dictionary = {}
var _mission_id: String = ""
var _mission_title: String = ""
var _obj: Dictionary = {}
var _step: int = 0
var _total: int = 0
var _remaining: float = -1.0
var _step_key: String = ""
var _text_timer: float = 0.0
var _pending_id: String = ""
var _pending_t: float = -1.0
var _pending_cutscene_id: String = ""
var _pending_cutscene_anchor: Vector3 = Vector3.ZERO
var _waiting_for_cutscene: bool = false

var _beacon: Node3D = null
var _beam_mat: ShaderMaterial = null
var _ring: MeshInstance3D = null
var _ring_mat: StandardMaterial3D = null
var _disc_mat: StandardMaterial3D = null
var _arrow: MeshInstance3D = null
var _arrow_mat: StandardMaterial3D = null
var _beacon_light: OmniLight3D = null
var _beacon_follow: Node3D = null
var _beacon_t: float = 0.0

var _banner_layer: CanvasLayer = null
var _banner_title: Label = null
var _banner_sub: Label = null
var _banner_time: float = 0.0
var _banner_queue: Array = []


func _init() -> void:
	module_id = "mission_flow"
	display_name = "Mission Flow"
	version = VERSION


func _ready() -> void:
	_build_banner()


func register_world_nodes(root: Node) -> void:
	_world = root as Node3D
	_runner = root.get_node_or_null("Systems/MissionRunner")
	_state_machine = root.get_node_or_null("Systems/StateMachine")
	_wanted_controller = root.get_node_or_null("Systems/WantedController")
	if _wanted_controller == null and get_tree() != null:
		_wanted_controller = get_tree().get_first_node_in_group("wanted_controller")
	_mission = {}
	_mission_id = ""
	_obj = {}
	_step_key = ""
	_pending_id = ""
	_pending_t = -1.0
	_pending_cutscene_id = ""
	_waiting_for_cutscene = false
	_beacon_follow = null
	_hide_static_zone_meshes(root)
	_build_beacon(root)
	if _runner == null:
		push_warning("MissionFlow: Systems/MissionRunner not found; mission HUD relay disabled.")
		return
	if not _runner.is_connected("mission_started", _on_mission_started):
		_runner.connect("mission_started", _on_mission_started)
		_runner.connect("objective_updated", _on_objective_updated)
		_runner.connect("mission_completed", _on_mission_completed)
		_runner.connect("mission_failed", _on_mission_failed)
	# MissionRunner auto-starts m01 in its own _ready(), before bind_world() reaches us
	if bool(_runner.get("_is_running")):
		var active: Variant = _runner.get("_active_mission")
		if typeof(active) == TYPE_DICTIONARY:
			_on_mission_started(active as Dictionary)


# ---------------------------------------------------------------- runner signals

func _on_mission_started(data: Dictionary) -> void:
	_mission = data
	_mission_id = str(data.get("mission_id", ""))
	_mission_title = str(data.get("title", _mission_id))
	_step_key = ""
	_pending_t = -1.0
	var eb: Node = _bus()
	if eb:
		eb.emit_signal("mission_started", _mission_id, _mission_title)
	var sm: Node = get_node_or_null("/root/SaveManager")
	if sm:
		var st: Variant = sm.get("state")
		if typeof(st) == TYPE_DICTIONARY:
			(st as Dictionary)["active_mission_id"] = _mission_id
	if STAGE_VEHICLES_FOR.has(_mission_id):
		_stage_mission_vehicles(data)
	_show_banner(_mission_title.to_upper(), "NEW MISSION", Color(1.0, 0.36, 0.72), 3.0)


func _on_objective_updated(objective: Dictionary, step_index: int, total_steps: int, remaining_sec: float) -> void:
	_obj = objective
	_step = step_index
	_total = total_steps
	_remaining = remaining_sec
	var key: String = "%s:%s" % [_mission_id, str(objective.get("step_id", ""))]
	if key != _step_key:
		_step_key = key
		_text_timer = 0.0
		_retarget_beacon()
		if key == "m03_harbor_getaway:s3_deliver_truck":
			_raise_wanted_to_at_least(2)
			var eb_alert: Node = _bus()
			if eb_alert:
				eb_alert.call("notify", "HARBOR PATROL ALERT: 2-Star Pursuit — get the hauler to Delivery Bay!", 4.0)
		var eb: Node = _bus()
		if eb and step_index > 1:
			eb.call("notify", "Objective %d/%d: %s" % [step_index, total_steps, _objective_core_text()], 3.0)


func _on_mission_completed(data: Dictionary) -> void:
	var mid: String = str(data.get("mission_id", _mission_id))
	var title: String = str(data.get("title", mid))
	var reward: int = int(data.get("reward_cash", 0))
	var sm: Node = get_node_or_null("/root/SaveManager")
	if sm:
		if reward != 0 and sm.has_method("add_cash"):
			sm.call("add_cash", reward)
		if sm.has_method("mark_mission_completed"):
			sm.call("mark_mission_completed", mid)
	var eb: Node = _bus()
	if eb:
		eb.emit_signal("mission_completed", mid, reward)
	_obj = {}
	_set_beacon_visible(false)
	if mid == "m03_harbor_getaway":
		_clear_mission_wanted()
	_show_banner("MISSION PASSED", "+$%d   %s" % [reward, title], Color(1.0, 0.82, 0.24), 3.4)
	var next_v: Variant = data.get("next_mission_id", null)
	var next_id: String = "" if next_v == null else str(next_v)
	if not next_id.is_empty():
		_pending_id = next_id
		_waiting_for_cutscene = false
		if _can_play_transition_cutscene(mid):
			_pending_cutscene_id = str(TRANSITION_CUTSCENES[mid])
			_pending_cutscene_anchor = TRANSITION_ANCHORS.get(mid, Vector3(-24.0, 0.0, 18.0)) as Vector3
			_pending_t = CUTSCENE_LEAD_IN_SEC
		else:
			_pending_cutscene_id = ""
			_pending_t = CHAIN_DELAY_SEC
	else:
		_show_banner("IRON BAY SLICE COMPLETE", "Free roam   |   Esc > Restart Scene to replay", Color(0.3, 0.95, 1.0), 6.0)


func _on_mission_failed(data: Dictionary, reason: String) -> void:
	var mid: String = str(data.get("mission_id", _mission_id))
	var eb: Node = _bus()
	if eb:
		eb.emit_signal("mission_failed", mid, reason)
	_obj = {}
	_set_beacon_visible(false)
	_show_banner("MISSION FAILED", "%s   -   retrying..." % reason, Color(1.0, 0.3, 0.3), 2.8)
	_pending_id = mid
	_pending_t = RETRY_DELAY_SEC


# ---------------------------------------------------------------- per-frame

func _physics_process(delta: float) -> void:
	if _waiting_for_cutscene:
		var cb: Node = _cutscene_bridge()
		if cb != null and cb.has_method("is_playing") and bool(cb.call("is_playing")):
			return
		_waiting_for_cutscene = false
		_launch_pending_mission()
		return
	if _pending_t < 0.0:
		return
	_pending_t -= delta
	if _pending_t > 0.0:
		return
	_pending_t = -1.0
	if not _pending_cutscene_id.is_empty():
		var cid: String = _pending_cutscene_id
		_pending_cutscene_id = ""
		var cb2: Node = _cutscene_bridge()
		if cb2 != null and cb2.has_method("play_cutscene"):
			if bool(cb2.call("play_cutscene", cid, {"anchor_position": _pending_cutscene_anchor})):
				_waiting_for_cutscene = true
				return
	_launch_pending_mission()


func _launch_pending_mission() -> void:
	if is_instance_valid(_runner) and not _pending_id.is_empty():
		var next_id: String = _pending_id
		_pending_id = ""
		_runner.call("start_mission", next_id)


func _cutscene_bridge() -> Node:
	var reg: Node = get_node_or_null("/root/ModuleRegistry")
	if reg != null and reg.has_method("get_module"):
		return reg.call("get_module", "cutscene_bridge") as Node
	return null


func _can_play_transition_cutscene(completed_mission_id: String) -> bool:
	if not TRANSITION_CUTSCENES.has(completed_mission_id):
		return false
	if DisplayServer.get_name() == "headless":
		return false
	var args: PackedStringArray = OS.get_cmdline_user_args()
	for flag in ["--skip-intro", "--bench", "--qa-bench", "--lookcheck", "--gfxshot", "--copcheck", "--copdrive"]:
		if args.has(flag):
			return false
	var cb: Node = _cutscene_bridge()
	if cb == null or not cb.has_method("has_cutscene"):
		return false
	return bool(cb.call("has_cutscene", str(TRANSITION_CUTSCENES[completed_mission_id])))


func _raise_wanted_to_at_least(min_level: int) -> void:
	if not is_instance_valid(_wanted_controller):
		return
	var cur: int = int(_wanted_controller.get("wanted_level")) if ("wanted_level" in _wanted_controller) else 0
	if cur >= min_level:
		return
	if _wanted_controller.has_method("set_wanted_level"):
		_wanted_controller.call("set_wanted_level", min_level)
	elif "wanted_level" in _wanted_controller:
		_wanted_controller.set("wanted_level", min_level)


func _clear_mission_wanted() -> void:
	if not is_instance_valid(_wanted_controller):
		return
	if _wanted_controller.has_method("clear_wanted"):
		_wanted_controller.call("clear_wanted")
	elif _wanted_controller.has_method("set_wanted_level"):
		_wanted_controller.call("set_wanted_level", 0)


func _process(delta: float) -> void:
	_update_banner(delta)
	if not is_instance_valid(_beacon):
		return
	if _obj.is_empty():
		return
	_update_beacon(delta)
	_text_timer -= delta
	if _text_timer <= 0.0:
		_text_timer = TEXT_REFRESH_SEC
		var eb: Node = _bus()
		if eb:
			eb.emit_signal("mission_objective_updated", _mission_id, _objective_hud_text())


# ---------------------------------------------------------------- objective text

func _objective_core_text() -> String:
	var typ: String = str(_obj.get("type", ""))
	var req: String = str(_obj.get("required_vehicle_id", ""))
	var veh_label: String = str(VEHICLE_LABELS.get(req, "car"))
	var place: String = str(PLACE_NAMES.get("%s:%s" % [_mission_id, str(_obj.get("step_id", ""))], "the marker"))
	match typ:
		"enter_vehicle":
			return "Get in the %s  [F / E]" % veh_label
		"deliver_vehicle":
			if _player_in_vehicle_id(req):
				return "Drive the %s to %s" % [veh_label, place]
			return "Get back in the %s  [F / E]" % veh_label
		"reach_point":
			return "Go to %s" % place
		"evade_heat":
			return "Lose the heat"
	return typ.capitalize()


func _objective_hud_text() -> String:
	var s: String = "[%d/%d] %s" % [_step, _total, _objective_core_text()]
	var actor: Node3D = _active_actor()
	if actor != null and is_instance_valid(_beacon) and _beacon.visible:
		var a: Vector3 = actor.global_position
		var b: Vector3 = _beacon.global_position
		s += "   %d m" % int(round(Vector2(a.x - b.x, a.z - b.z).length()))
	if _remaining > 0.0:
		var secs: int = int(ceil(_remaining))
		s += "   |   TIME %d:%02d" % [floori(secs / 60.0), secs % 60]
	return s


# ---------------------------------------------------------------- beacon

func _build_beacon(root: Node) -> void:
	_beacon = Node3D.new()
	_beacon.name = "MissionBeacon"
	_beacon.add_to_group(&"mission_objective_marker")
	_beacon.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_beacon.visible = false
	root.add_child(_beacon)

	var sh := Shader.new()
	sh.code = BEAM_SHADER
	_beam_mat = ShaderMaterial.new()
	_beam_mat.shader = sh
	_beam_mat.set_shader_parameter("beam_height", BEAM_HEIGHT)
	var beam := MeshInstance3D.new()
	beam.name = "LightPillar"
	var cm := CylinderMesh.new()
	cm.top_radius = 0.45
	cm.bottom_radius = 1.10
	cm.height = BEAM_HEIGHT
	cm.radial_segments = 20
	cm.rings = 1
	cm.cap_top = false
	cm.cap_bottom = false
	beam.mesh = cm
	beam.material_override = _beam_mat
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.position = Vector3(0.0, BEAM_HEIGHT * 0.5, 0.0)
	_beacon.add_child(beam)

	_ring_mat = StandardMaterial3D.new()
	_ring_mat.albedo_color = Color(0.0, 0.0, 0.0)
	_ring_mat.emission_enabled = true
	_ring_mat.emission_energy_multiplier = 3.5
	_ring = MeshInstance3D.new()
	_ring.name = "GroundRing"
	var tm := TorusMesh.new()
	tm.inner_radius = 0.86
	tm.outer_radius = 1.0
	tm.rings = 48
	tm.ring_segments = 6
	_ring.mesh = tm
	_ring.material_override = _ring_mat
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.position = Vector3(0.0, 0.14, 0.0)
	_beacon.add_child(_ring)

	_disc_mat = StandardMaterial3D.new()
	_disc_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_disc_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_disc_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var disc := MeshInstance3D.new()
	disc.name = "ZoneDisc"
	var dm := CylinderMesh.new()
	dm.top_radius = 1.0
	dm.bottom_radius = 1.0
	dm.height = 0.02
	dm.radial_segments = 40
	dm.rings = 1
	disc.mesh = dm
	disc.material_override = _disc_mat
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	disc.position = Vector3(0.0, 0.08, 0.0)
	_ring.add_child(disc)

	_arrow_mat = StandardMaterial3D.new()
	_arrow_mat.albedo_color = Color(0.0, 0.0, 0.0)
	_arrow_mat.emission_enabled = true
	_arrow_mat.emission_energy_multiplier = 4.0
	_arrow = MeshInstance3D.new()
	_arrow.name = "Arrow"
	var am := CylinderMesh.new()
	am.top_radius = 0.75
	am.bottom_radius = 0.0
	am.height = 1.5
	am.radial_segments = 4
	am.rings = 1
	_arrow.mesh = am
	_arrow.material_override = _arrow_mat
	_arrow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_arrow.position = Vector3(0.0, 5.0, 0.0)
	_beacon.add_child(_arrow)

	_beacon_light = OmniLight3D.new()
	_beacon_light.name = "BeaconLight"
	_beacon_light.omni_range = 16.0
	_beacon_light.light_energy = 2.0
	_beacon_light.shadow_enabled = false
	_beacon_light.position = Vector3(0.0, 2.5, 0.0)
	_beacon.add_child(_beacon_light)


func _retarget_beacon() -> void:
	if not is_instance_valid(_beacon) or _obj.is_empty():
		return
	var typ: String = str(_obj.get("type", ""))
	var req: String = str(_obj.get("required_vehicle_id", ""))
	var col: Color = MISSION_COLORS.get(_mission_id, DEFAULT_COLOR) as Color
	var radius: float = float(_obj.get("radius_m", 6.0))
	_beacon_follow = null
	if typ == "enter_vehicle" or (typ == "deliver_vehicle" and not _player_in_vehicle_id(req)):
		_beacon_follow = _find_vehicle(req)
		col = VEHICLE_TARGET_COLOR
		radius = 3.4
	if _beacon_follow == null:
		_beacon.global_position = _vec3(_obj.get("target_pos", [0.0, 0.0, 0.0]), Vector3.ZERO) * Vector3(1.0, 0.0, 1.0)
	_ring.scale = Vector3(radius, 1.0, radius)
	_beam_mat.set_shader_parameter("beam_color", col)
	_ring_mat.emission = col
	_disc_mat.albedo_color = Color(col.r, col.g, col.b, 0.16)
	_arrow_mat.emission = col
	_beacon_light.light_color = col
	_arrow.visible = _beacon_follow != null or typ == "reach_point"
	_set_beacon_visible(true)


func _update_beacon(delta: float) -> void:
	_beacon_t += delta
	# deliver steps flip between "follow the car" and "go to the drop" as the player gets in / out
	var typ: String = str(_obj.get("type", ""))
	if typ == "deliver_vehicle":
		var want_follow: bool = not _player_in_vehicle_id(str(_obj.get("required_vehicle_id", "")))
		if want_follow != (_beacon_follow != null):
			_retarget_beacon()
	if _beacon_follow != null and is_instance_valid(_beacon_follow):
		var fp: Vector3 = _beacon_follow.get_global_transform_interpolated().origin
		_beacon.global_position = Vector3(fp.x, 0.0, fp.z)
	var pulse: float = 0.5 + 0.5 * sin(_beacon_t * 3.2)
	_ring_mat.emission_energy_multiplier = 2.6 + 2.0 * pulse
	_arrow.position.y = 4.6 + 0.35 * sin(_beacon_t * 2.4)
	_arrow.rotation.y = _beacon_t * 1.6
	# soften the pillar up close so it never blinds the driver
	var cam: Camera3D = _beacon.get_viewport().get_camera_3d() if _beacon.get_viewport() else null
	var near_fade: float = 1.0
	if cam:
		var d: float = cam.global_position.distance_to(_beacon.global_position)
		near_fade = clampf((d - 6.0) / 30.0, 0.25, 1.0)
	_beam_mat.set_shader_parameter("intensity", 0.85 * near_fade)


func _set_beacon_visible(v: bool) -> void:
	if is_instance_valid(_beacon):
		_beacon.visible = v


func _hide_static_zone_meshes(root: Node) -> void:
	# the old static cylinders don't follow the objective (Dockside sat where no mission goes)
	for path in ["MissionZones/CoastalDropZone/BeaconMesh", "MissionZones/DocksidePickupZone/BeaconMesh"]:
		var n: Node3D = root.get_node_or_null(path) as Node3D
		if n:
			n.visible = false


# ---------------------------------------------------------------- vehicles / actors

func _stage_mission_vehicles(data: Dictionary) -> void:
	var objs: Variant = data.get("objectives", [])
	if typeof(objs) != TYPE_ARRAY:
		return
	var deliver_to := Vector3.INF
	for o in objs:
		if typeof(o) == TYPE_DICTIONARY and str((o as Dictionary).get("type", "")) == "deliver_vehicle":
			deliver_to = _vec3((o as Dictionary).get("target_pos", null), Vector3.INF)
	for o in objs:
		if typeof(o) != TYPE_DICTIONARY:
			continue
		var od: Dictionary = o as Dictionary
		if str(od.get("type", "")) != "enter_vehicle":
			continue
		var veh: VehicleBody3D = _find_vehicle(str(od.get("required_vehicle_id", ""))) as VehicleBody3D
		if veh == null or veh == _active_vehicle():
			continue
		var spot: Vector3 = _vec3(od.get("target_pos", null), Vector3.INF)
		if spot == Vector3.INF or Vector2(veh.global_position.x - spot.x, veh.global_position.z - spot.z).length() < 6.0:
			continue
		var clear: Vector3 = _find_clear_spot(veh, Vector3(spot.x, 0.0, spot.z))
		var yaw: float = veh.global_rotation.y
		if deliver_to != Vector3.INF:
			var to: Vector3 = deliver_to - clear
			yaw = atan2(to.x, to.z)
		veh.global_transform = Transform3D(Basis(Vector3.UP, yaw), Vector3(clear.x, 0.32, clear.z))
		veh.linear_velocity = Vector3.ZERO
		veh.angular_velocity = Vector3.ZERO
		if veh.has_method("apply_parked_state"):
			veh.call("apply_parked_state")
		veh.reset_physics_interpolation()


func _find_clear_spot(veh: VehicleBody3D, spot: Vector3) -> Vector3:
	var space: PhysicsDirectSpaceState3D = veh.get_world_3d().direct_space_state
	var box := BoxShape3D.new()
	box.size = Vector3(2.6, 1.4, 5.4)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = box
	q.collision_mask = 1
	q.exclude = [veh.get_rid()]
	var offsets: Array[Vector3] = [Vector3.ZERO, Vector3(3.0, 0, 0), Vector3(6.0, 0, 0), Vector3(0, 0, 4.0),
		Vector3(0, 0, -4.0), Vector3(-3.0, 0, 0), Vector3(9.0, 0, 0), Vector3(12.0, 0, 0)]
	for off in offsets:
		var p: Vector3 = spot + off
		q.transform = Transform3D(Basis.IDENTITY, Vector3(p.x, 1.1, p.z))
		if space.intersect_shape(q, 1).is_empty():
			return p
	return spot


func _find_vehicle(vehicle_id: String) -> Node3D:
	if vehicle_id.is_empty():
		return null
	for v in get_tree().get_nodes_in_group("vehicles"):
		if v is Node3D and str(v.get("vehicle_id")) == vehicle_id:
			return v as Node3D
	return null


func _active_vehicle() -> Node3D:
	if not is_instance_valid(_state_machine):
		return null
	if int(_state_machine.get("current_state")) != 1:
		return null
	var v: Variant = _state_machine.get("active_vehicle")
	if is_instance_valid(v) and v is Node3D:
		return v as Node3D
	return null


func _player_in_vehicle_id(vehicle_id: String) -> bool:
	var v: Node3D = _active_vehicle()
	if v == null:
		return false
	if vehicle_id.is_empty():
		return true
	return str(v.get("vehicle_id")) == vehicle_id


func _active_actor() -> Node3D:
	var v: Node3D = _active_vehicle()
	if v != null:
		return v
	if is_instance_valid(_world):
		return _world.get_node_or_null("Player") as Node3D
	return null


func _vec3(arr: Variant, fallback: Vector3) -> Vector3:
	if typeof(arr) != TYPE_ARRAY or (arr as Array).size() != 3:
		return fallback
	var a: Array = arr as Array
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


func _bus() -> Node:
	return get_node_or_null("/root/EventBus")


# ---------------------------------------------------------------- banner

func _build_banner() -> void:
	if is_instance_valid(_banner_layer):
		return
	_banner_layer = CanvasLayer.new()
	_banner_layer.name = "MissionBannerLayer"
	_banner_layer.layer = 22
	add_child(_banner_layer)
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	box.offset_top = 150.0
	box.offset_bottom = 290.0
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	_banner_layer.add_child(box)
	_banner_title = Label.new()
	_banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_title.add_theme_font_size_override("font_size", 58)
	_banner_title.add_theme_constant_override("outline_size", 14)
	_banner_title.add_theme_color_override("font_outline_color", Color(0.05, 0.02, 0.08, 0.95))
	box.add_child(_banner_title)
	_banner_sub = Label.new()
	_banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_sub.add_theme_font_size_override("font_size", 24)
	_banner_sub.add_theme_constant_override("outline_size", 8)
	_banner_sub.add_theme_color_override("font_outline_color", Color(0.05, 0.02, 0.08, 0.95))
	_banner_sub.add_theme_color_override("font_color", Color(0.97, 0.95, 0.9))
	box.add_child(_banner_sub)
	_banner_layer.visible = false


func _show_banner(title: String, sub: String, col: Color, secs: float) -> void:
	_banner_queue.append([title, sub, col, secs])
	if _banner_time <= 0.0:
		_next_banner()


func _next_banner() -> void:
	if _banner_queue.is_empty() or not is_instance_valid(_banner_layer):
		return
	var b: Array = _banner_queue.pop_front()
	_banner_title.text = str(b[0])
	_banner_sub.text = str(b[1])
	_banner_title.add_theme_color_override("font_color", b[2] as Color)
	_banner_time = float(b[3])
	_banner_layer.visible = true


func _update_banner(delta: float) -> void:
	if _banner_time <= 0.0 or not is_instance_valid(_banner_layer):
		return
	_banner_time -= delta
	var a: float = clampf(_banner_time / 0.5, 0.0, 1.0)
	_banner_title.modulate.a = a
	_banner_sub.modulate.a = a
	if _banner_time <= 0.0:
		_banner_layer.visible = false
		_next_banner()
