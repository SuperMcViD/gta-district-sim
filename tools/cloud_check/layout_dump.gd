## Cloud-only layout dump (not part of the game). Waits for the city and modern_city to build, then
## writes every flat box/plane mesh, MultiMesh instance and named prop with world XZ bounds.
extends Node

var _t: float = 0.0
var _done: bool = false

func _process(delta: float) -> void:
	_t += delta
	if _done or _t < 9.0:
		return
	_done = true
	var out: Array = []
	var root: Node = get_tree().root
	for n in root.find_children("*", "GeometryInstance3D", true, false):
		var gi := n as GeometryInstance3D
		if gi == null or not gi.is_visible_in_tree():
			continue
		var rec: Dictionary = {"name": str(gi.name), "path": str(gi.get_path()), "cls": gi.get_class()}
		if gi is MeshInstance3D:
			var mi := gi as MeshInstance3D
			if mi.mesh == null:
				continue
			var ab: AABB = mi.global_transform * mi.get_aabb()
			rec["aabb"] = [ab.position.x, ab.position.y, ab.position.z, ab.size.x, ab.size.y, ab.size.z]
			rec["mesh"] = mi.mesh.get_class()
			var mat: Material = mi.material_override
			if mat == null and mi.mesh.get_surface_count() > 0:
				mat = mi.get_active_material(0)
			if mat is StandardMaterial3D:
				var c: Color = (mat as StandardMaterial3D).albedo_color
				rec["color"] = [c.r, c.g, c.b]
			out.append(rec)
		elif gi is MultiMeshInstance3D:
			var mmi := gi as MultiMeshInstance3D
			if mmi.multimesh == null or mmi.multimesh.mesh == null:
				continue
			var mm: MultiMesh = mmi.multimesh
			var lab: AABB = mm.mesh.get_aabb()
			var pts: Array = []
			var cnt: int = mm.visible_instance_count if mm.visible_instance_count >= 0 else mm.instance_count
			for i in range(cnt):
				var xf: Transform3D = mmi.global_transform * mm.get_instance_transform(i)
				var ab2: AABB = xf * lab
				pts.append([ab2.position.x, ab2.position.z, ab2.size.x, ab2.size.z, ab2.position.y, ab2.size.y])
			rec["instances"] = pts
			rec["mesh"] = mm.mesh.get_class()
			out.append(rec)
	var mc: Node = null
	var reg: Node = get_node_or_null("/root/ModuleRegistry")
	if reg != null:
		mc = reg.call("get_module", "modern_city")
	var roads: Array = []
	if mc != null and "_roads" in mc:
		for r in mc.get("_roads"):
			var rr: Rect2 = r
			roads.append([rr.position.x, rr.position.y, rr.size.x, rr.size.y])
	var f := FileAccess.open("/tmp/layout.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({"objects": out, "mc_roads": roads, "mc_stats": mc.get("_stats") if mc != null and "_stats" in mc else {}}))
	f.close()
	print("LAYOUT DUMP objects=%d mc_roads=%d" % [out.size(), roads.size()])
	get_tree().quit(0)
