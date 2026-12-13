## Iron Bay Photoreal P0 - measurements (Claude, 2026-12-13).
## Screen statistics for the look check, and a one-time analysis of each sky image:
## where its sun is, how bright the sky is, and the horizon colour for the fog.
extends RefCounted


## Brightness statistics of a screen grab. Uses the middle of the frame so HUD corners count less.
static func measure(src: Image) -> Dictionary:
	var out: Dictionary = {"ok": false}
	if src == null or src.is_empty():
		return out
	var img: Image = src
	if img.is_compressed():
		img = src.duplicate() as Image
		if img.decompress() != OK:
			return out
	var w: int = img.get_width()
	var h: int = img.get_height()
	var crop: Image = img.get_region(Rect2i(int(w * 0.15), int(h * 0.12), int(w * 0.70), int(h * 0.62)))
	crop.resize(192, 108, Image.INTERPOLATE_BILINEAR)
	var lums: PackedFloat32Array = PackedFloat32Array()
	var sat_sum: float = 0.0
	var cast_sum: float = 0.0
	var cast_n: int = 0
	for y in range(crop.get_height()):
		for x in range(crop.get_width()):
			var c: Color = crop.get_pixel(x, y)
			var l: float = c.get_luminance()
			lums.append(l)
			sat_sum += c.s
			if l >= 0.2 and l <= 0.7:
				cast_sum += (c.r + c.b) * 0.5 - c.g
				cast_n += 1
	if lums.is_empty():
		return out
	lums.sort()
	var n: int = lums.size()
	out["ok"] = true
	out["p5"] = lums[int(n * 0.05)]
	out["p50"] = lums[int(n * 0.50)]
	out["p95"] = lums[mini(n - 1, int(n * 0.95))]
	out["sat"] = sat_sum / float(n)
	out["cast"] = cast_sum / float(cast_n) if cast_n > 0 else 0.0
	return out


## PASS/FAIL against a look's thresholds; returns the list of failed checks (empty = pass).
static func failures(stats: Dictionary, th: Dictionary) -> PackedStringArray:
	var f := PackedStringArray()
	if not bool(stats.get("ok", false)):
		f.append("no_image")
		return f
	if float(stats["p5"]) > float(th.get("p5_max", 1.0)):
		f.append("p5")
	if float(stats["p95"]) < float(th.get("p95_min", 0.0)):
		f.append("p95")
	if float(stats["p50"]) < float(th.get("p50_min", 0.0)) or float(stats["p50"]) > float(th.get("p50_max", 1.0)):
		f.append("p50")
	if float(stats["sat"]) < float(th.get("sat_min", 0.0)) or float(stats["sat"]) > float(th.get("sat_max", 1.0)):
		f.append("sat")
	if absf(float(stats["cast"])) > float(th.get("cast_abs", 1.0)):
		f.append("cast")
	return f


## Direction (unit vector toward the point) for equirectangular coordinates u, v in 0..1,
## matching Godot 4.8's panorama sky lookup: u = atan2(x, -z) / 2pi, v = acos(y) / pi.
static func equirect_dir(u: float, v: float) -> Vector3:
	var phi: float = u * TAU
	var theta: float = v * PI
	var s: float = sin(theta)
	return Vector3(s * sin(phi), cos(theta), -s * cos(phi))


## One pass over a box-averaged copy of the sky image (256 x 128). Returns:
## sun_dir (toward the brightest spot), sun_color, sun_ratio (bright spot / sky mean),
## sky_mean (upper hemisphere, sun clamped out), horizon_color.
static func analyze_sky(full: Image) -> Dictionary:
	var out: Dictionary = {"ok": false}
	if full == null or full.is_empty() or full.is_compressed():
		return out
	var img: Image = full.duplicate() as Image
	while img.get_width() > 256:
		img.shrink_x2()
	var w: int = img.get_width()
	var h: int = img.get_height()
	var best_l: float = -1.0
	var best_xy: Vector2i = Vector2i.ZERO
	var best_c: Color = Color.WHITE
	var sum_l: float = 0.0
	var sum_w: float = 0.0
	var hor: Color = Color(0, 0, 0)
	var hor_n: int = 0
	for y in range(h):
		var v: float = (float(y) + 0.5) / float(h)
		var wgt: float = sin(v * PI)
		for x in range(w):
			var c: Color = img.get_pixel(x, y)
			var l: float = 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
			if v < 0.5:
				if l > best_l:
					best_l = l
					best_xy = Vector2i(x, y)
					best_c = c
				sum_l += minf(l, 20.0) * wgt
				sum_w += wgt
			if v > 0.42 and v < 0.5:
				hor += c
				hor_n += 1
	if sum_w <= 0.0:
		return out
	var mean_l: float = sum_l / sum_w
	out["ok"] = true
	out["sky_mean"] = mean_l
	out["sun_ratio"] = best_l / maxf(mean_l, 0.0001)
	out["sun_dir"] = equirect_dir((float(best_xy.x) + 0.5) / float(w), (float(best_xy.y) + 0.5) / float(h))
	var m: float = maxf(best_c.r, maxf(best_c.g, best_c.b))
	out["sun_color"] = Color(best_c.r / m, best_c.g / m, best_c.b / m) if m > 0.0 else Color.WHITE
	if hor_n > 0:
		hor = hor / float(hor_n)
	var hm: float = maxf(hor.r, maxf(hor.g, hor.b))
	out["horizon_color"] = Color(hor.r / hm, hor.g / hm, hor.b / hm) if hm > 0.0 else Color(0.8, 0.85, 0.9)
	out["horizon_lum"] = (0.2126 * hor.r + 0.7152 * hor.g + 0.0722 * hor.b)
	return out
