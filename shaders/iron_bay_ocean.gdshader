// Iron Bay - Coastal Gerstner ocean with analytical normals, SSS crest glow & frothy surf.
shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back, specular_schlick_ggx;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D normal_a : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_b : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec3 shallow_color : source_color = vec3(0.10, 0.62, 0.60);
uniform vec3 deep_color : source_color = vec3(0.01, 0.09, 0.17);
uniform vec3 foam_color : source_color = vec3(0.93, 0.95, 0.95);
uniform float absorption = 0.35;
uniform float refraction = 0.035;
uniform float uv_scale = 0.06;
uniform float normal_strength = 0.55;
uniform vec2 scroll_a = vec2(0.020, 0.010);
uniform vec2 scroll_b = vec2(-0.012, 0.022);
uniform float foam_distance = 0.9;
uniform float wave_height = 1.0;
uniform float wave_length = 22.0;
uniform float wave_speed = 1.0;

varying vec3 world_pos;
varying float wave_y;

vec3 gerstner_wave(vec2 p, vec2 dir, float steep, float wl, float t, inout vec3 dx, inout vec3 dz) {
	float k = 6.2831853 / max(wl, 0.5);
	float c = sqrt(9.8 / k);
	vec2 d = normalize(dir);
	float f = k * (dot(d, p) - c * t);
	float s = min(steep * wave_height, 0.35);
	float a = s / k;
	float cf = cos(f);
	float sf = sin(f);
	dx += vec3(-d.x * d.x * s * sf, d.x * s * cf, -d.x * d.y * s * sf);
	dz += vec3(-d.x * d.y * s * sf, d.y * s * cf, -d.y * d.y * s * sf);
	return vec3(d.x * a * cf, a * sf, d.y * a * cf);
}

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float t = TIME * wave_speed;
	vec3 dx = vec3(1.0, 0.0, 0.0);
	vec3 dz = vec3(0.0, 0.0, 1.0);
	vec3 o = gerstner_wave(wp.xz, vec2(1.0, 0.3), 0.16, wave_length, t, dx, dz)
		+ gerstner_wave(wp.xz, vec2(-0.4, 1.0), 0.10, wave_length * 0.57, t, dx, dz)
		+ gerstner_wave(wp.xz, vec2(0.7, -0.8), 0.06, wave_length * 0.31, t, dx, dz);
	VERTEX += o;
	NORMAL = normalize(cross(dz, dx));
	world_pos = wp + o;
	wave_y = o.y;
}

float view_depth(vec2 uv, mat4 inv_proj) {
	float d = texture(depth_tex, uv).r;
	vec4 v = inv_proj * vec4(uv * 2.0 - 1.0, d, 1.0);
	return v.z / v.w;
}

void fragment() {
	vec2 uv = world_pos.xz * uv_scale;
	vec3 na = texture(normal_a, uv + TIME * scroll_a).rgb * 2.0 - 1.0;
	vec3 nb = texture(normal_b, uv * 1.7 + TIME * scroll_b).rgb * 2.0 - 1.0;
	vec3 nc = texture(normal_a, uv * 3.1 - TIME * scroll_a * 1.35).rgb * 2.0 - 1.0;
	vec3 n_blend = normalize(vec3(na.xy + nb.xy + nc.xy * 0.45, max(na.z * nb.z, 0.12)));

	NORMAL_MAP = n_blend * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = normal_strength;

	vec2 ruv = clamp(SCREEN_UV + n_blend.xy * refraction, vec2(0.001), vec2(0.999));
	float depth_r = max(VERTEX.z - view_depth(ruv, INV_PROJECTION_MATRIX), 0.0);
	if (depth_r <= 0.0) {
		ruv = SCREEN_UV;
		depth_r = max(VERTEX.z - view_depth(ruv, INV_PROJECTION_MATRIX), 0.0);
	}
	float depth_s = max(VERTEX.z - view_depth(SCREEN_UV, INV_PROJECTION_MATRIX), 0.0);

	float absorb = 1.0 - exp(-depth_r * absorption);
	vec3 below = textureLod(screen_tex, ruv, 0.0).rgb * mix(vec3(1.0), shallow_color, 0.55);
	vec3 body = mix(shallow_color, deep_color, absorb);

	float ndotv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fresnel = 0.02 + 0.98 * pow(1.0 - ndotv, 5.0);

	// Subsurface backlit turquoise glow on wave crests
	float crest = clamp(wave_y / max(wave_height * 0.65, 0.15), 0.0, 1.0);
	vec3 sss = shallow_color * vec3(0.85, 1.25, 1.15) * crest * (0.28 + 0.45 * fresnel);

	// Frothy animated shoreline surf + gentle swell whitecaps
	float shore_mask = 1.0 - smoothstep(0.0, foam_distance, depth_s);
	float surf_wave = 0.5 + 0.5 * sin(depth_s * 12.0 - TIME * 2.6 + n_blend.x * 3.0);
	float foam_tex = clamp(n_blend.x * 0.65 + n_blend.y * 0.65 + 0.55, 0.0, 1.0);
	float shore_foam = smoothstep(0.32, 0.72, shore_mask * (0.65 + 0.55 * surf_wave) * foam_tex);
	float crest_foam = smoothstep(0.78, 0.98, crest * foam_tex) * 0.42;
	float foam = clamp(shore_foam + crest_foam, 0.0, 1.0);

	ALBEDO = mix(body * absorb + sss * 0.32, foam_color, foam);
	EMISSION = below * (1.0 - absorb) * (1.0 - fresnel) * (1.0 - foam) + sss * 0.18 * (1.0 - foam);
	ROUGHNESS = mix(0.025, 0.55, foam);
	METALLIC = 0.0;
	SPECULAR = mix(0.85, 0.30, foam);
}
