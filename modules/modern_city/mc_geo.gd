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


## Smooth-shaded tapered branch from p0 (radius r0) to p1 (radius r1) with cylindrical UVs.
static func tapered_branch(st: SurfaceTool, p0: Vector3, p1: Vector3, r0: float, r1: float, seg: int = 8) -> void:
	var axis: Vector3 = p1 - p0
	var length: float = axis.length()
	if length < 0.001:
		return
	var up: Vector3 = axis / length
	var ref: Vector3 = Vector3.RIGHT if absf(up.y) > 0.9 else Vector3.UP
	var tangent: Vector3 = up.cross(ref).normalized()
	var bitangent: Vector3 = tangent.cross(up).normalized()
	var v_max: float = maxf(0.5, length * 0.65)
	for i in range(seg):
		var f0: float = float(i) / float(seg)
		var f1: float = float(i + 1) / float(seg)
		var a0: float = TAU * f0
		var a1: float = TAU * f1
		var n0: Vector3 = (tangent * cos(a0) + bitangent * sin(a0)).normalized()
		var n1: Vector3 = (tangent * cos(a1) + bitangent * sin(a1)).normalized()
		var v00: Vector3 = p0 + n0 * r0
		var v01: Vector3 = p1 + n0 * r1
		var v11: Vector3 = p1 + n1 * r1
		var v10: Vector3 = p0 + n1 * r0
		var face_n: Vector3 = (n0 + n1).normalized()
		var uv00 := Vector2(f0, 0.0)
		var uv01 := Vector2(f0, v_max)
		var uv11 := Vector2(f1, v_max)
		var uv10 := Vector2(f1, 0.0)
		if (v01 - v00).cross(v11 - v00).dot(face_n) > 0.0:
			_emit_vert(st, v00, n0, uv00)
			_emit_vert(st, v10, n1, uv10)
			_emit_vert(st, v11, n1, uv11)
			_emit_vert(st, v00, n0, uv00)
			_emit_vert(st, v11, n1, uv11)
			_emit_vert(st, v01, n0, uv01)
		else:
			_emit_vert(st, v00, n0, uv00)
			_emit_vert(st, v01, n0, uv01)
			_emit_vert(st, v11, n1, uv11)
			_emit_vert(st, v00, n0, uv00)
			_emit_vert(st, v11, n1, uv11)
			_emit_vert(st, v10, n1, uv10)


static func _emit_vert(st: SurfaceTool, pos: Vector3, nrm: Vector3, uv: Vector2, uv2: Vector2 = Vector2.ZERO) -> void:
	st.set_normal(nrm)
	st.set_uv(uv)
	st.set_uv2(uv2)
	st.add_vertex(pos)


## Multi-card botanical foliage cluster around center c with outward spherical normals & crown AO.
static func foliage_cluster(st: SurfaceTool, crown_origin: Vector3, c: Vector3, radius: Vector3, card_count: int, card_size: float, seed_base: int) -> void:
	var golden_angle: float = 2.3999632
	for k in range(card_count):
		var t: float = (float(k) + 0.5) / float(card_count)
		var y_unit: float = 1.0 - 2.0 * t
		var r_ring: float = sqrt(maxf(0.0, 1.0 - y_unit * y_unit))
		var theta: float = golden_angle * float(k + seed_base)
		var radial_dir := Vector3(cos(theta) * r_ring, y_unit, sin(theta) * r_ring)
		var shell: float = 0.42 + 0.58 * fmod(float(k * 37 + seed_base * 13) * 0.6180339, 1.0)
		var pos: Vector3 = c + Vector3(radial_dir.x * radius.x, radial_dir.y * radius.y, radial_dir.z * radius.z) * shell
		# Outward spherical normal relative to the full tree crown avoids harsh flat card shading
		var sph_n: Vector3 = (pos - crown_origin)
		sph_n = sph_n.normalized() if sph_n.length_squared() > 0.0001 else Vector3.UP
		var ao: float = clampf(0.45 + 0.55 * clampf((pos.y - (crown_origin.y - 1.6)) / 3.4, 0.0, 1.0) * (0.55 + 0.45 * shell), 0.38, 1.0)
		var card_seed: float = fmod(float(k * 19 + seed_base * 7) * 0.371, 1.0)
		# Build an angled sprig card facing outward + slightly upward
		var up_dir: Vector3 = (sph_n + Vector3(0.0, 0.55, 0.0)).normalized()
		var side_ref: Vector3 = Vector3.RIGHT if absf(up_dir.y) > 0.92 else Vector3.UP
		var right: Vector3 = up_dir.cross(side_ref).normalized()
		var fwd: Vector3 = right.cross(up_dir).normalized()
		var tilt: float = (card_seed - 0.5) * 1.25
		var card_right: Vector3 = (right * cos(tilt) + fwd * sin(tilt)).normalized() * (card_size * (0.82 + 0.36 * card_seed) * 0.5)
		var card_up: Vector3 = (up_dir * 0.8 + fwd * 0.6 * (card_seed - 0.3)).normalized() * (card_size * (0.85 + 0.30 * (1.0 - card_seed)) * 0.5)
		var v0: Vector3 = pos - card_right - card_up
		var v1: Vector3 = pos - card_right + card_up
		var v2: Vector3 = pos + card_right + card_up
		var v3: Vector3 = pos + card_right - card_up
		var uv2 := Vector2(ao, card_seed)
		# Crossed pair on every other card gives dense silhouette from all angles (still only ~2 tris/card)
		_emit_vert(st, v0, sph_n, Vector2(0.0, 0.0), uv2)
		_emit_vert(st, v1, sph_n, Vector2(0.0, 1.0), uv2)
		_emit_vert(st, v2, sph_n, Vector2(1.0, 1.0), uv2)
		_emit_vert(st, v0, sph_n, Vector2(0.0, 0.0), uv2)
		_emit_vert(st, v2, sph_n, Vector2(1.0, 1.0), uv2)
		_emit_vert(st, v3, sph_n, Vector2(1.0, 0.0), uv2)
		if k % 2 == 0:
			var cross_right: Vector3 = fwd * card_right.length()
			var c0: Vector3 = pos - cross_right - card_up
			var c1: Vector3 = pos - cross_right + card_up
			var c2: Vector3 = pos + cross_right + card_up
			var c3: Vector3 = pos + cross_right - card_up
			var uv2b := Vector2(ao, fmod(card_seed + 0.53, 1.0))
			_emit_vert(st, c0, sph_n, Vector2(0.0, 0.0), uv2b)
			_emit_vert(st, c1, sph_n, Vector2(0.0, 1.0), uv2b)
			_emit_vert(st, c2, sph_n, Vector2(1.0, 1.0), uv2b)
			_emit_vert(st, c0, sph_n, Vector2(0.0, 0.0), uv2b)
			_emit_vert(st, c2, sph_n, Vector2(1.0, 1.0), uv2b)
			_emit_vert(st, c3, sph_n, Vector2(1.0, 0.0), uv2b)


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
