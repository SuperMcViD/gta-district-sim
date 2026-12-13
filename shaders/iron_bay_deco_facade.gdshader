// Iron Bay - Art Deco facade (AAA interior parallax + Dusk neon cornice pass).
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D plaster_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D plaster_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D plaster_arm : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float tex_scale = 0.25;
uniform float floor_height = 3.4;
uniform float ground_floor_height = 4.6;
uniform float parapet_height = 1.2;
uniform float bay_width = 3.2;
uniform float corner_width = 1.4;
uniform float night_glow : hint_range(0.0, 2.0) = 0.18;
uniform vec3 trim_color : source_color = vec3(0.96, 0.94, 0.89);
uniform vec3 glass_color : source_color = vec3(0.05, 0.09, 0.12);
uniform vec3 roof_color : source_color = vec3(0.62, 0.6, 0.58);

instance uniform vec4 wall_tint : source_color = vec4(0.98, 0.76, 0.8, 1.0);
instance uniform vec4 accent_tint : source_color = vec4(0.0, 0.62, 0.66, 1.0);
instance uniform vec4 glow_tint : source_color = vec4(1.0, 0.82, 0.58, 1.0);
instance uniform vec3 bsize = vec3(20.0, 30.0, 20.0);
instance uniform float tier_base = 0.0;
instance uniform float seed = 0.0;

varying vec3 lpos;
varying vec3 lnrm;
varying vec3 lview;

void vertex() {
	lpos = VERTEX;
	lnrm = NORMAL;
	vec3 cam_world = INV_VIEW_MATRIX[3].xyz;
	vec3 cam_local = (inverse(MODEL_MATRIX) * vec4(cam_world, 1.0)).xyz;
	lview = cam_local - VERTEX;
}

float hash13(vec3 p3) {
	p3 = fract(p3 * 0.1031);
	p3 += dot(p3, p3.zyx + 31.32);
	return fract((p3.x + p3.y) * p3.z);
}

float band(float x, float lo, float hi) {
	return step(lo, x) * step(x, hi);
}

void fragment() {
	vec3 n = normalize(lnrm);
	vec3 an = abs(n);
	vec3 lv = normalize(lview);
	bool is_roof = an.y > 0.5;
	float u = 0.0;
	float face_w = bsize.x;
	float face_id = 0.0;
	float view_u = 0.0;
	float view_v = lv.y;
	float view_d = 1.0;

	if (an.x > an.z) {
		float sx = sign(n.x);
		u = -lpos.z * sx;
		face_w = bsize.z;
		face_id = n.x > 0.0 ? 1.0 : 2.0;
		view_u = -lv.z * sx;
		view_d = lv.x * sx;
	} else {
		float sz = sign(n.z);
		u = lpos.x * sz;
		face_id = n.z > 0.0 ? 3.0 : 4.0;
		view_u = lv.x * sz;
		view_d = lv.z * sz;
	}

	float h = lpos.y + bsize.y * 0.5 + tier_base;
	float top = tier_base + bsize.y;
	vec2 tuv = is_roof ? lpos.xz * tex_scale : vec2(u, h) * tex_scale;
	vec3 plaster = texture(plaster_albedo, tuv).rgb;
	vec3 arm = texture(plaster_arm, tuv).rgb;
	vec3 wall = mix(plaster, vec3(1.0), 0.42) * wall_tint.rgb;

	vec3 albedo = wall;
	float rough = clamp(arm.g, 0.52, 0.94);
	float metal = 0.0;
	float spec = 0.45;
	float ao = arm.r;
	vec3 emit = vec3(0.0);
	float flat_normal = 0.0;

	if (is_roof) {
		float roof_patch = hash13(vec3(floor(lpos.x * 0.25), floor(lpos.z * 0.25), seed));
		albedo = mix(plaster, vec3(1.0), 0.18) * roof_color * mix(0.86, 1.06, roof_patch);
		rough = 0.92;
	} else {
		// Ground-level urban grime & cornice shadow
		float ground_ao = mix(0.72, 1.0, smoothstep(0.0, 2.6, h));
		float cornice_ao = mix(0.82, 1.0, smoothstep(0.0, 0.8, top - h));
		ao *= ground_ao * cornice_ao;
		albedo *= mix(0.86, 1.0, smoothstep(0.0, 2.2, h));

		float inner = max(face_w - 2.0 * corner_width, bay_width);
		float nb = max(1.0, floor(inner / bay_width));
		float bay = inner / nb;
		float bx = (u + face_w * 0.5 - (face_w - inner) * 0.5) / bay;
		float bay_idx = floor(bx);
		float bu = fract(bx);
		bool in_field = bx >= 0.0 && bx < nb;
		bool is_base = tier_base < 0.1;
		float start = is_base ? ground_floor_height : tier_base;
		bool in_parapet = h > top - parapet_height;

		// Art Deco vertical pilasters
		float fin = in_field ? 1.0 - band(bu, 0.07, 0.93) : 1.0;
		albedo = mix(albedo, wall * 1.1 + vec3(0.03), fin * 0.62);

		if (in_parapet) {
			float p = top - h;
			float stripe1 = band(p, 0.46, 0.55);
			float stripe2 = band(p, 0.63, 0.71);
			float stripe3 = band(p, 0.78, 0.83);
			float stripes = clamp(stripe1 + stripe2 + stripe3, 0.0, 1.0);
			albedo = mix(albedo, accent_tint.rgb, stripes);

			// Dusk Art Deco neon crown tube on ~68% of towers
			float has_neon = step(0.32, hash13(vec3(seed, tier_base, 11.0)));
			if (stripe2 > 0.5 && has_neon > 0.5 && night_glow > 0.04) {
				vec3 neon_col = mix(accent_tint.rgb, vec3(0.18, 0.95, 0.98), 0.25);
				emit += neon_col * night_glow * 2.6;
				rough = 0.2;
			}
		} else if (is_base && h < ground_floor_height) {
			float sign_band = band(h, ground_floor_height - 0.95, ground_floor_height - 0.15);
			albedo = mix(albedo, trim_color * 0.92, sign_band);
			float shop = in_field ? band(bu, 0.1, 0.9) * band(h, 0.35, ground_floor_height - 1.15) : 0.0;
			if (shop > 0.5) {
				float sr = hash13(vec3(bay_idx, face_id, seed));
				float shop_lit = step(0.22, sr);
				vec2 suv = vec2((bu - 0.1) / 0.8, (h - 0.35) / max(ground_floor_height - 1.5, 0.5));
				float warm_depth = mix(0.55, 1.25, smoothstep(0.1, 0.9, suv.y));
				vec3 shop_col = mix(glow_tint.rgb, vec3(1.0, 0.78, 0.52), 0.35);
				if (sr > 0.82) {
					shop_col = mix(accent_tint.rgb, vec3(0.25, 0.92, 0.96), 0.5);
				}
				albedo = glass_color * 0.75;
				rough = 0.04;
				metal = 0.18;
				spec = 0.9;
				ao = 1.0;
				flat_normal = 1.0;
				emit = shop_col * shop_lit * warm_depth * (0.42 + night_glow * 2.1);
			}
		} else if (in_field && h >= start) {
			float fy = (h - start) / floor_height;
			float fv = fract(fy);
			float fl = floor(fy);
			float frame = band(bu, 0.15, 0.85) * band(fv, 0.16, 0.86);
			float win = band(bu, 0.2, 0.8) * band(fv, 0.22, 0.82);
			float sill = band(bu, 0.13, 0.87) * band(fv, 0.12, 0.16);
			albedo = mix(albedo, trim_color, max(frame - win, sill));
			if (win > 0.5) {
				float ex = min(bu - 0.2, 0.8 - bu) * bay;
				float ey = min(fv - 0.22, 0.82 - fv) * floor_height;
				float edge = smoothstep(0.0, 0.12, min(ex, ey));

				float r = hash13(vec3(bay_idx + face_id * 37.0, fl, seed));
				float r2 = hash13(vec3(bay_idx * 13.0 + face_id, fl * 7.0, seed + 19.0));
				float win_lit = step(0.42, r);

				// 3D parallax interior room depth
				vec2 wuv = vec2((bu - 0.2) / 0.6, (fv - 0.22) / 0.6);
				float inv_d = 1.0 / max(abs(view_d), 0.3);
				vec2 puv = clamp(wuv - vec2(view_u, view_v) * (0.24 * inv_d), vec2(0.0), vec2(1.0));

				float wall_fade = smoothstep(0.0, 0.18, puv.x) * smoothstep(0.0, 0.18, 1.0 - puv.x);
				float ceil_pool = smoothstep(0.25, 0.98, puv.y);
				float floor_bounce = smoothstep(0.42, 0.0, puv.y) * 0.45;
				float room_grad = (0.35 + 0.85 * ceil_pool + floor_bounce) * mix(0.45, 1.0, wall_fade);

				// Venetian blinds on ~38% of apartments
				float has_blinds = step(0.62, r2);
				float blind_cut = mix(0.38, 0.78, fract(r * 7.13));
				float slats = 0.35 + 0.65 * smoothstep(-0.2, 0.35, sin(wuv.y * 54.0));
				float blind_mask = mix(1.0, slats, has_blinds * step(blind_cut, wuv.y));

				// Optional center window mullion on half of buildings
				float has_mullion = step(0.5, hash13(vec3(seed, 3.0, 1.0)));
				float mullion = 1.0 - has_mullion * step(abs(wuv.x - 0.5), 0.025);

				// Apartment color temperature variety (tungsten, warm peach, cool TV cyan)
				vec3 room_tint = mix(glow_tint.rgb, vec3(1.0, 0.76, 0.48), r2 * 0.55);
				if (r2 > 0.86) {
					room_tint = mix(glow_tint.rgb, vec3(0.55, 0.86, 1.0), 0.72);
				}

				albedo = glass_color * (0.55 + 0.45 * r) * mix(0.65, 1.0, mullion);
				rough = mix(0.10, 0.035, edge * mullion);
				metal = 0.16;
				spec = 0.88;
				ao = mix(0.25, 1.0, edge);
				flat_normal = 1.0;
				emit = room_tint * win_lit * (0.06 + night_glow * (0.85 + 0.85 * r)) * room_grad * blind_mask * mullion * edge;
			}
		}
	}

	ALBEDO = albedo;
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = spec;
	AO = ao;
	AO_LIGHT_AFFECT = 0.4;
	NORMAL_MAP = mix(texture(plaster_normal, tuv).rgb, vec3(0.5, 0.5, 1.0), flat_normal);
	NORMAL_MAP_DEPTH = 0.75;
	EMISSION = emit;
}
