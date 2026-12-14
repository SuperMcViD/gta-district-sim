// Iron Bay city_blocks 1.0.0 facade (Claude, 2026-12-13).
// Same procedural facades as modern_city's mc_facade.gdshader (glass curtain wall, concrete ribbon
// windows, frame grid, glass storefronts), but the per-building values come from vertex data
// instead of instance uniforms, so every building in a 100 m chunk is one mesh and one draw call:
//   CUSTOM0 = tier centre xyz (world), seed     CUSTOM1 = tier size xyz, tier base height
//   COLOR   = wall tint rgb, style / 4          CUSTOM2 = accent tint rgb, glow (0 warm, 1 cool)
// Keep the fragment code in step with mc_facade.gdshader.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

varying vec3 v_wall;
varying vec3 v_accent;
varying vec3 v_glow;
varying vec3 v_bsize;
varying float v_tier_base;
varying float v_seed;
varying float v_style;

uniform float night_glow : hint_range(0.0, 1.0) = 1.0;
uniform float window_energy = 0.95;
uniform float shop_energy = 1.10;
uniform float ground_floor_h = 4.6;
uniform float floor_h = 3.4;
uniform float parapet_h = 1.2;

varying vec3 v_lpos;
varying vec3 v_lnorm;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

// 1 on a thin line at both edges of a repeating cell, anti-aliased so distant grids blend instead of shimmering.
float edge_line(float x, float half_w) {
	float f = fract(x);
	float d = min(f, 1.0 - f);
	float fw = max(fwidth(x), 1e-4);
	return 1.0 - smoothstep(half_w - fw, half_w + fw, d);
}

vec3 glass_color(float s) {
	float k = hash13(vec3(s, 3.7, 11.1));
	if (k < 0.30) return vec3(0.24, 0.38, 0.46);   // blue-teal
	if (k < 0.50) return vec3(0.27, 0.42, 0.39);   // green
	if (k < 0.68) return vec3(0.46, 0.49, 0.53);   // silver
	if (k < 0.84) return vec3(0.40, 0.33, 0.26);   // bronze
	return vec3(0.15, 0.17, 0.21);                  // smoke
}

void vertex() {
	v_lpos = VERTEX - CUSTOM0.xyz;
	v_lnorm = NORMAL;
	v_seed = CUSTOM0.w;
	v_bsize = CUSTOM1.xyz;
	v_tier_base = CUSTOM1.w;
	v_wall = COLOR.rgb;
	v_style = COLOR.a * 4.0;
	v_accent = CUSTOM2.rgb;
	v_glow = mix(vec3(1.0, 0.80, 0.55), vec3(0.60, 0.88, 1.0), step(0.5, CUSTOM2.a));
}

void fragment() {
	vec3 n = normalize(v_lnorm);
	float h = v_lpos.y + v_bsize.y * 0.5 + v_tier_base;
	float tier_top = v_tier_base + v_bsize.y;
	float night = clamp(night_glow, 0.0, 1.0);
	vec3 alb;
	float met = 0.0;
	float rough = 0.85;
	vec3 emit = vec3(0.0);

	if (n.y > 0.5) {
		// Flat roof membrane.
		float g = hash13(floor(v_lpos * 1.5) + v_seed);
		alb = vec3(0.21, 0.215, 0.22) * (0.85 + 0.25 * g);
		rough = 0.92;
	} else if (n.y < -0.5) {
		alb = vec3(0.12);
	} else {
		vec2 t2 = normalize(vec2(-n.z, n.x));
		float u = dot(v_lpos.xz, t2);
		float face = floor(atan(n.z, n.x) * 1.2732 + 0.5);
		float style = floor(v_style + 0.5);
		vec3 gcol = glass_color(v_seed);
		vec3 concrete = mix(vec3(0.80, 0.79, 0.76), v_wall, 0.22);
		float frame_pick = hash13(vec3(v_seed, 9.1, 2.3));
		vec3 frame_col = frame_pick < 0.55 ? vec3(0.07, 0.075, 0.085) : vec3(0.62, 0.64, 0.66);
		vec3 lit_col = mix(v_glow, vec3(1.0, 0.97, 0.9), 0.35);

		bool ground = v_tier_base < 0.1 && h < ground_floor_h;
		bool parapet = h > tier_top - parapet_h;

		if (ground) {
			// Glass storefront: stone plinth, 3 m bays, dark sign band with an accent light line.
			float bay = u / 3.0;
			if (h < 0.45) {
				alb = vec3(0.13, 0.13, 0.14);
				rough = 0.55;
			} else if (h > ground_floor_h - 0.9) {
				alb = vec3(0.05, 0.055, 0.06);
				met = 0.5;
				rough = 0.3;
				float line = 1.0 - smoothstep(0.03, 0.06, abs(h - (ground_floor_h - 0.88)));
				emit = v_accent * line * (0.4 + 2.2 * night);
			} else {
				float mull = edge_line(bay, 0.025);
				float transom = 1.0 - smoothstep(0.03, 0.07, abs(h - 3.1));
				float bay_frame = max(mull, transom);
				float shop = hash13(vec3(floor(bay), face, v_seed + 5.0));
				float on = step(0.28, shop);
				float interior_h = smoothstep(0.55, 1.3, h) * (1.0 - 0.35 * smoothstep(3.15, ground_floor_h - 0.95, h));
				float depth_band = 0.72 + 0.28 * sin(u * 2.1 + v_seed);
				vec3 shop_col = mix(lit_col, vec3(0.82, 0.92, 1.0), step(0.65, shop));
				alb = mix(vec3(0.05, 0.065, 0.08), frame_col * 0.45, bay_frame);
				met = mix(0.22, 0.45, bay_frame);
				rough = mix(0.11, 0.38, bay_frame);
				emit = shop_col * on * interior_h * depth_band * shop_energy * (0.03 + 0.82 * night) * (1.0 - bay_frame);
			}
		} else {
			float fh = (h - ground_floor_h) / floor_h;
			float fl = floor(fh);
			float fy = fract(fh);
			if (parapet) {
				// Solid band at the top of each tier.
				if (style < 0.5) {
					alb = frame_col * 0.9 + gcol * 0.1;
					met = 0.6;
					rough = 0.35;
				} else {
					alb = concrete;
					rough = 0.8;
				}
			} else if (style < 0.5) {
				// Curtain wall: 1.5 m modules, spandrel band at each floor line.
				float mu = u / 1.5;
				float col = floor(mu);
				float mull = max(edge_line(mu, 0.035), edge_line(fh, 0.012));
				float spandrel = step(fy, 0.2);
				float pane = hash13(vec3(col, fl, face + v_seed));
				float room = hash13(vec3(floor(col / 2.0), fl, face * 3.0 + v_seed));
				float floor_on = step(0.3, hash13(vec3(fl, v_seed, 7.0)));
				float lit = step(room, 0.55) * floor_on * (1.0 - spandrel);
				vec3 glass = gcol * (0.72 + 0.24 * pane);
				vec3 span = gcol * 0.45 + vec3(0.03);
				alb = mix(mix(glass, span, spandrel), frame_col, mull);
				met = mix(mix(0.28, 0.20, spandrel), 0.50, mull);
				rough = mix(mix(0.12 + 0.07 * pane, 0.26, spandrel), 0.34, mull);
				// Interior: brighter near the ceiling, subtle blind bands between rooms.
				float blind = 0.80 + 0.20 * sin(fy * 26.0 + pane * 6.28);
				float grad = mix(0.42, 1.0, smoothstep(0.25, 0.95, fy)) * blind;
				vec3 room_col = mix(lit_col, vec3(0.8, 0.9, 1.0), step(0.7, pane));
				float e = lit * night * window_energy * (0.55 + 0.55 * pane) * grad * (1.0 - mull);
				emit = room_col * e;
				alb *= 1.0 - 0.5 * lit * night;
				met *= 1.0 - 0.5 * lit * night;
			} else if (style < 1.5) {
				// Concrete ribbon windows: solid spandrel, continuous glass band.
				float mu = u / 1.25;
				float col = floor(mu);
				float spandrel = step(fy, 0.36);
				float mull = edge_line(mu, 0.03) * (1.0 - spandrel);
				float pane = hash13(vec3(col, fl, face + v_seed));
				float room = hash13(vec3(floor(col / 3.0), fl, face * 5.0 + v_seed));
				float lit = step(room, 0.5) * (1.0 - spandrel);
				float grain = hash13(floor(v_lpos * 6.0) + v_seed);
				vec3 glass = vec3(0.08, 0.10, 0.12) + gcol * 0.22;
				alb = mix(mix(glass, frame_col * 0.6, mull), concrete * (0.93 + 0.08 * grain), spandrel);
				met = mix(mix(0.22, 0.45, mull), 0.0, spandrel);
				rough = mix(mix(0.13 + 0.06 * pane, 0.36, mull), 0.82, spandrel);
				float blind = 0.82 + 0.18 * sin(fy * 24.0 + pane * 6.28);
				float grad = mix(0.45, 1.0, smoothstep(0.4, 0.95, fy)) * blind;
				emit = lit_col * lit * night * window_energy * (0.5 + 0.55 * pane) * grad * (1.0 - mull);
				alb *= 1.0 - 0.5 * lit * night;
			} else {
				// Frame grid: 3 m column bays and slab edges, recessed glass.
				float bu = u / 3.0;
				float col = floor(bu);
				float column = edge_line(bu, 0.075);
				float slab = step(fy, 0.14);
				float frame = max(column, slab);
				float pane = hash13(vec3(col, fl, face + v_seed));
				float lit = step(pane, 0.48) * (1.0 - frame);
				vec3 fcol = frame_pick < 0.55 ? concrete : vec3(0.14, 0.15, 0.16);
				vec3 glass = vec3(0.07, 0.09, 0.11) + gcol * 0.24;
				alb = mix(glass, fcol, frame);
				met = mix(0.24, 0.05, frame);
				rough = mix(0.13 + 0.06 * pane, 0.72, frame);
				float blind = 0.82 + 0.18 * sin(fy * 24.0 + pane * 6.28);
				float grad = mix(0.45, 1.0, smoothstep(0.3, 0.95, fy)) * blind;
				emit = lit_col * lit * night * window_energy * (0.5 + 0.55 * pane) * grad;
				alb *= 1.0 - 0.5 * lit * night;
			}
		}
	}
	ALBEDO = alb;
	METALLIC = met;
	ROUGHNESS = rough;
	EMISSION = emit;
}
