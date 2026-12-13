extends CanvasLayer

class RadarView extends Control:
	var scale_px: float = 0.55

	func _process(_delta: float) -> void:
		queue_redraw()

	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		var center := size * 0.5
		draw_rect(rect, Color(0.06, 0.09, 0.14, 0.86), true)
		draw_rect(rect, Color(0.95, 0.68, 0.28, 0.9), false, 2.5)

		var p: Node3D = get_tree().get_first_node_in_group("player_vehicle") as Node3D
		if p == null:
			p = get_tree().get_first_node_in_group("player") as Node3D
		var ppos: Vector3 = p.global_position if p != null else Vector3.ZERO

		# Ocean water tint on west side
		var coast_x: float = center.x + (-105.0 - ppos.x) * scale_px
		if coast_x > 2.0:
			draw_rect(Rect2(2.0, 2.0, minf(coast_x - 2.0, size.x - 4.0), size.y - 4.0), Color(0.07, 0.24, 0.38, 0.85), true)

		# City avenues & cross streets
		for ax in [-42.0, 0.0, 48.0, 96.0]:
			var sx: float = center.x + (ax - ppos.x) * scale_px
			if sx > 4.0 and sx < size.x - 4.0:
				draw_line(Vector2(sx, 4.0), Vector2(sx, size.y - 4.0), Color(0.32, 0.36, 0.42, 0.8), 4.0)
		for az in [-140.0, -70.0, 0.0, 70.0, 140.0]:
			var sy: float = center.y + (az - ppos.z) * scale_px
			if sy > 4.0 and sy < size.y - 4.0:
				draw_line(Vector2(4.0, sy), Vector2(size.x - 4.0, sy), Color(0.32, 0.36, 0.42, 0.8), 4.0)

		# Nightlife clubs (magenta blips)
		for cp in [Vector3(-24, 0, 92), Vector3(72, 0, -48), Vector3(-64, 0, 42), Vector3(72, 0, 76)]:
			var bp := Vector2(center.x + (cp.x - ppos.x) * scale_px, center.y + (cp.z - ppos.z) * scale_px)
			bp = bp.clamp(Vector2(8, 8), size - Vector2(8, 8))
			draw_circle(bp, 4.5, Color(1.0, 0.28, 0.78))

		# Live mission objective (beacon from modules/mission_flow). The old hardcoded (45, -120)
		# blip pointed at a spot no mission uses; the legacy blips remain only as a fallback.
		var marker: Node3D = get_tree().get_first_node_in_group("mission_objective_marker") as Node3D
		if marker != null:
			if marker.is_visible_in_tree():
				var mp: Vector3 = marker.global_position
				var mz := Vector2(center.x + (mp.x - ppos.x) * scale_px, center.y + (mp.z - ppos.z) * scale_px).clamp(Vector2(9, 9), size - Vector2(9, 9))
				var pulse: float = 5.5 + 1.5 * sin(float(Time.get_ticks_msec()) * 0.008)
				draw_circle(mz, pulse + 2.0, Color(0.0, 0.0, 0.0, 0.65))
				draw_circle(mz, pulse, Color(1.0, 0.86, 0.2))
		else:
			var cz := Vector2(center.x + (-85.0 - ppos.x) * scale_px, center.y + (190.0 - ppos.z) * scale_px).clamp(Vector2(8, 8), size - Vector2(8, 8))
			draw_circle(cz, 5.5, Color(0.18, 0.95, 0.48))
			var dz := Vector2(center.x + (45.0 - ppos.x) * scale_px, center.y + (-120.0 - ppos.z) * scale_px).clamp(Vector2(8, 8), size - Vector2(8, 8))
			draw_circle(dz, 5.5, Color(1.0, 0.78, 0.16))

		# Vehicles (cyan blips)
		for v in get_tree().get_nodes_in_group("vehicles"):
			if v is Node3D:
				var vp: Vector3 = (v as Node3D).global_position
				var v2 := Vector2(center.x + (vp.x - ppos.x) * scale_px, center.y + (vp.z - ppos.z) * scale_px)
				if rect.grow(-6.0).has_point(v2):
					draw_rect(Rect2(v2 - Vector2(3, 3), Vector2(6, 6)), Color(0.22, 0.88, 1.0), true)

		# Player arrow in center, turned to the way the player or car is heading (map is north-up:
		# screen x = world x, screen y = world z). Fix 2026-12-12 (v1.5): the arrow used to always point up.
		var ang: float = _heading_angle(p)
		draw_colored_polygon(PackedVector2Array([
			center + Vector2(0, -7).rotated(ang),
			center + Vector2(5.5, 6).rotated(ang),
			center + Vector2(0, 3).rotated(ang),
			center + Vector2(-5.5, 6).rotated(ang),
		]), Color(1.0, 0.95, 0.42))

	var _last_heading: Vector2 = Vector2(0, -1)

	## Uses the direction of travel when moving, the hero model's facing when standing on foot,
	## and the last heading when a car is stopped.
	func _heading_angle(p: Node3D) -> float:
		if p == null:
			return 0.0
		var v: Vector3 = Vector3.ZERO
		if p is RigidBody3D:
			v = (p as RigidBody3D).linear_velocity
		elif p is CharacterBody3D:
			v = (p as CharacterBody3D).velocity
		var flat := Vector2(v.x, v.z)
		if flat.length() > 1.5:
			_last_heading = flat.normalized()
		elif p.has_method("_get_active_visual"):
			# On foot the body never turns; the hero model does, and it faces its local +Z.
			var hv: Node3D = p.call("_get_active_visual") as Node3D
			if hv != null:
				var f: Vector3 = hv.global_transform.basis.z
				var ff := Vector2(f.x, f.z)
				if ff.length() > 0.1:
					_last_heading = ff.normalized()
		return atan2(_last_heading.x, -_last_heading.y)


func _ready() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	var radar := RadarView.new()
	radar.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	radar.offset_left = 20.0
	radar.offset_top = -200.0
	radar.offset_right = 200.0
	radar.offset_bottom = -20.0
	radar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(radar)

	var lbl := Label.new()
	lbl.text = "IRON BAY RADAR  |  Pink: Clubs  Gold: Objective  Cyan: Cars"
	lbl.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	lbl.offset_left = 20.0
	lbl.offset_top = -224.0
	lbl.offset_right = 380.0
	lbl.offset_bottom = -202.0
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.modulate = Color(0.92, 0.94, 0.98, 0.92)
	root.add_child(lbl)
