## Cloud-only occupancy dump (not part of the game). After the city builds, writes /tmp/occupancy.json:
## modern_city roads and plazas, every collision shape (world AABB, owner path), every Area3D and
## every visible GeometryInstance3D taller than 0.3 m (MultiMeshes per instance), so new building lots
## can be checked against everything already standing on the ground.
extends Node

var _t: float = 0.0
var _done: bool = false

func _rect_of(ab: AABB) -> Array:
	return [ab.position.x, ab.position.z, ab.size.x, ab.size.z, ab.position.y, ab.size.y]

func _process(delta: float) -> void:
	_t += delta
	var wait: float = float(OS.get_environment("OCC_WAIT")) if OS.get_environment("OCC_WAIT") != "" else 12.0
	if _done or _t < wait:
		return
	_done = true
	var root: Node = get_tree().root
	var shapes: Array = []
	for n in root.find_children("*", "CollisionShape3D", true, false):
		var cs := n as CollisionShape3D
		if cs.shape == null or cs.disabled:
			continue
		var co := cs.get_parent() as CollisionObject3D
		var layer: int = co.collision_layer if co != null else -1
		var ab: AABB = cs.global_transform * cs.shape.get_debug_mesh().get_aabb()
		shapes.append({"path": str(cs.get_path()), "layer": layer, "area": co is Area3D, "r": _rect_of(ab)})
	var geo: Array = []
	for n in root.find_children("*", "GeometryInstance3D", true, false):
		var gi := n as GeometryInstance3D
		if not gi.is_visible_in_tree():
			continue
		if gi is MeshInstance3D and (gi as MeshInstance3D).mesh != null:
			var ab: AABB = gi.global_transform * (gi as MeshInstance3D).get_aabb()
			geo.append({"path": str(gi.get_path()), "r": _rect_of(ab)})
		elif gi is MultiMeshInstance3D and (gi as MultiMeshInstance3D).multimesh != null and (gi as MultiMeshInstance3D).multimesh.mesh != null:
			var mm: MultiMesh = (gi as MultiMeshInstance3D).multimesh
			var lab: AABB = mm.mesh.get_aabb()
			var cnt: int = mm.visible_instance_count if mm.visible_instance_count >= 0 else mm.instance_count
			for i in range(cnt):
				var ab2: AABB = gi.global_transform * mm.get_instance_transform(i) * lab
				geo.append({"path": str(gi.get_path()) + "#%d" % i, "r": _rect_of(ab2)})
	var paths: Array = []
	for n in root.find_children("*", "Path3D", true, false):
		var p := n as Path3D
		if p.curve == null:
			continue
		var pts: Array = []
		for pt in p.curve.get_baked_points():
			var w: Vector3 = p.global_transform * pt
			pts.append([w.x, w.z])
		paths.append({"path": str(p.get_path()), "pts": pts})
	var marks: Array = []
	for n in root.find_children("*", "Node3D", true, false):
		if n is GeometryInstance3D or n is CollisionShape3D or n is CollisionObject3D:
			continue
		var p3 := (n as Node3D).global_position
		marks.append({"path": str(n.get_path()), "p": [p3.x, p3.y, p3.z]})
	var mc: Node = null
	var reg: Node = get_node_or_null("/root/ModuleRegistry")
	if reg != null:
		mc = reg.call("get_module", "modern_city")
	var roads: Array = []
	var plazas: Array = []
	if mc != null:
		for r in mc.get("_roads"):
			roads.append([r.position.x, r.position.y, r.size.x, r.size.y])
		for r in mc.get("_plazas"):
			plazas.append([r.position.x, r.position.y, r.size.x, r.size.y])
	var f := FileAccess.open("/tmp/occupancy.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({"roads": roads, "plazas": plazas, "shapes": shapes, "geo": geo, "paths": paths, "marks": marks}))
	f.close()
	print("OCCUPANCY DUMP roads=%d plazas=%d shapes=%d geo=%d paths=%d marks=%d" % [roads.size(), plazas.size(), shapes.size(), geo.size(), paths.size(), marks.size()])
	get_tree().quit(0)
