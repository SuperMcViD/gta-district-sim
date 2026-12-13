## Iron Bay v1.9 - Modern City geometry helpers (Claude, 2026-12-12).
## Writes boxes, chamfered prisms and cylinders straight into a SurfaceTool (flat normals, Godot's
## clockwise front faces), so many small parts become one mesh and one draw call.
extends RefCounted


## Quad a-b-c-d (in order around the edge); the winding is fixed so its front faces along n.
static func quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3) -> void:
	var nn: Vector3 = n.normalized()
	if (b - a).cross(c - a).dot(nn) > 0.0:
		var t: Vector3 = b
		b = d
		d = t
	for v in [a, b, c, a, c, d]:
		st.set_normal(nn)
		st.add_vertex(v)


static func tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, n: Vector3) -> void:
	var nn: Vector3 = n.normalized()
	if (b - a).cross(c - a).dot(nn) > 0.0:
		var t: Vector3 = b
		b = c
		c = t
	for v in [a, b, c]:
		st.set_normal(nn)
		st.add_vertex(v)


## Axis box (optionally turned by yaw radians around its centre).
static func box(st: SurfaceTool, center: Vector3, size: Vector3, yaw: float = 0.0, bottom: bool = false) -> void:
	var b := Basis(Vector3.UP, yaw)
	var hx: Vector3 = b * Vector3(size.x * 0.5, 0.0, 0.0)
	var hy := Vector3(0.0, size.y * 0.5, 0.0)
	var hz: Vector3 = b * Vector3(0.0, 0.0, size.z * 0.5)
	var c: Vector3 = center
	# +X / -X
	quad(st, c + hx - hy - hz, c + hx + hy - hz, c + hx + hy + hz, c + hx - hy + hz, hx)
	quad(st, c - hx - hy - hz, c - hx + hy - hz, c - hx + hy + hz, c - hx - hy + hz, -hx)
	# +Z / -Z
	quad(st, c + hz - hy - hx, c + hz + hy - hx, c + hz + hy + hx, c + hz - hy + hx, hz)
	quad(st, c - hz - hy - hx, c - hz + hy - hx, c - hz + hy + hx, c - hz - hy + hx, -hz)
	# top
	quad(st, c + hy - hx - hz, c + hy + hx - hz, c + hy + hx + hz, c + hy - hx + hz, Vector3.UP)
	if bottom:
		quad(st, c - hy - hx - hz, c - hy + hx - hz, c - hy + hx + hz, c - hy - hx + hz, Vector3.DOWN)


## Footprint outline (counter order around the centre) of a w x d rectangle with corners cut by c.
static func outline(w: float, d: float, c: float) -> PackedVector2Array:
	var hw: float = w * 0.5
	var hd: float = d * 0.5
	var pts := PackedVector2Array()
	if c <= 0.01:
		pts.append_array([Vector2(hw, hd), Vector2(-hw, hd), Vector2(-hw, -hd), Vector2(hw, -hd)])
		return pts
	c = minf(c, minf(hw, hd) * 0.9)
	pts.append_array([
		Vector2(hw, hd - c), Vector2(hw - c, hd), Vector2(-hw + c, hd), Vector2(-hw, hd - c),
		Vector2(-hw, -hd + c), Vector2(-hw + c, -hd), Vector2(hw - c, -hd), Vector2(hw, -hd + c),
	])
	return pts


## Prism: footprint outline extruded from base.y to base.y + h, centred on base.xz. Top cap included.
static func prism(st: SurfaceTool, base: Vector3, w: float, d: float, h: float, c: float, top: bool = true) -> void:
	var pts: PackedVector2Array = outline(w, d, c)
	var n: int = pts.size()
	var y0: float = base.y
	var y1: float = base.y + h
	for i in range(n):
		var p0: Vector2 = pts[i]
		var p1: Vector2 = pts[(i + 1) % n]
		var mid: Vector2 = (p0 + p1) * 0.5
		var edge: Vector2 = p1 - p0
		var nrm := Vector3(edge.y, 0.0, -edge.x)
		if nrm.dot(Vector3(mid.x, 0.0, mid.y)) < 0.0:
			nrm = -nrm
		quad(st,
			Vector3(base.x + p0.x, y0, base.z + p0.y), Vector3(base.x + p0.x, y1, base.z + p0.y),
			Vector3(base.x + p1.x, y1, base.z + p1.y), Vector3(base.x + p1.x, y0, base.z + p1.y), nrm)
	if top:
		var ctr := Vector3(base.x, y1, base.z)
		for i in range(n):
			var p0: Vector2 = pts[i]
			var p1: Vector2 = pts[(i + 1) % n]
			tri(st, ctr, Vector3(base.x + p0.x, y1, base.z + p0.y), Vector3(base.x + p1.x, y1, base.z + p1.y), Vector3.UP)


## Upright cylinder from base.y to base.y + h.
static func cylinder(st: SurfaceTool, base: Vector3, r: float, h: float, seg: int = 8, top: bool = true) -> void:
	for i in range(seg):
		var a0: float = TAU * float(i) / float(seg)
		var a1: float = TAU * float(i + 1) / float(seg)
		var p0 := Vector3(cos(a0) * r, 0.0, sin(a0) * r)
		var p1 := Vector3(cos(a1) * r, 0.0, sin(a1) * r)
		var nm: Vector3 = ((p0 + p1) * 0.5).normalized()
		quad(st, base + p0, base + p0 + Vector3(0.0, h, 0.0), base + p1 + Vector3(0.0, h, 0.0), base + p1, nm)
		if top:
			tri(st, base + Vector3(0.0, h, 0.0), base + p0 + Vector3(0.0, h, 0.0), base + p1 + Vector3(0.0, h, 0.0), Vector3.UP)


## Low-poly ellipsoid (tree canopy) centred on c, radii r (flat-shaded facets read well at distance).
static func blob(st: SurfaceTool, c: Vector3, r: Vector3, rings: int = 5, seg: int = 8) -> void:
	for j in range(rings):
		var t0: float = PI * float(j) / float(rings)
		var t1: float = PI * float(j + 1) / float(rings)
		for i in range(seg):
			var a0: float = TAU * float(i) / float(seg)
			var a1: float = TAU * float(i + 1) / float(seg)
			var v00 := _sph(c, r, t0, a0)
			var v01 := _sph(c, r, t0, a1)
			var v10 := _sph(c, r, t1, a0)
			var v11 := _sph(c, r, t1, a1)
			var mid: Vector3 = ((v00 + v01 + v10 + v11) * 0.25 - c).normalized()
			if j == 0:
				tri(st, v00, v10, v11, mid)
			elif j == rings - 1:
				tri(st, v00, v01, v10, mid)
			else:
				quad(st, v00, v01, v11, v10, mid)


static func _sph(c: Vector3, r: Vector3, theta: float, phi: float) -> Vector3:
	return c + Vector3(sin(theta) * cos(phi) * r.x, cos(theta) * r.y, sin(theta) * sin(phi) * r.z)


## New SurfaceTool ready for triangles.
static func begin() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


## Commits st as a new surface of mesh (skipped when empty).
static func commit_to(st: SurfaceTool, mesh: ArrayMesh, mat: Material) -> void:
	if st == null:
		return
	var arrays: Array = st.commit_to_arrays()
	if arrays.is_empty() or arrays[Mesh.ARRAY_VERTEX] == null or (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty():
		return
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(mesh.get_surface_count() - 1, mat)
