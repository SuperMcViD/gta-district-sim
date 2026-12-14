// Visual Fidelity v1.2 (Claude, 2026-12-11) — wet asphalt / wet pavement.
// Replaces road and sidewalk materials at runtime. Keeps the original albedo, normal and
// roughness textures when they exist; otherwise generates asphalt grain procedurally.
// - World-space macro noise hides texture tiling.
// - Puddles: near-mirror roughness and FLAT normals so SSR and reflection probes mirror neon.
// - Rain ripples inside puddles (puddle_quality >= 1 and rain > 0).
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec4 albedo_color : source_color = vec4(0.16, 0.16, 0.17, 1.0);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_albedo_tex = false;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_normal_tex = false;
uniform sampler2D roughness_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform bool use_roughness_tex = false;
uniform vec3 uv1_scale = vec3(1.0, 1.0, 1.0);
uniform vec3 uv1_offset = vec3(0.0, 0.0, 0.0);

uniform float base_roughness : hint_range(0.0, 1.0) = 0.86;
uniform float wetness : hint_range(0.0, 1.0) = 0.7;
uniform float rain : hint_range(0.0, 1.0) = 0.0;
uniform float puddle_coverage : hint_range(0.0, 1.0) = 0.42;
uniform float puddle_scale = 0.07;          // macro noise frequency per metre
uniform float puddle_edge : hint_range(0.01, 0.5) = 0.07;
uniform vec3 puddle_tint : source_color = vec3(0.036, 0.042, 0.052);
uniform float grain_scale = 5.5;            // procedural asphalt grain per metre
uniform float tiling_breakup : hint_range(0.0, 0.5) = 0.18;
uniform int puddle_quality = 1;             // 0 = no ripples (Low), 1 = ripples
uniform float ripple_density = 1.6;         // ripple cells per metre
uniform float ripple_strength = 0.35;

varying vec3 v_world_pos;
varying float v_up;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash12(i);
	float b = hash12(i + vec2(1.0, 0.0));
	float c = hash12(i + vec2(0.0, 1.0));
	float d = hash12(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(p);
		p = p * 2.03 + vec2(17.1, 9.2);
		a *= 0.5;
	}
	return v;
}

vec2 ripples(vec2 p, float t) {
	vec2 acc = vec2(0.0);
	vec2 base = floor(p);
	for (int i = -1; i <= 1; i++) {
		for (int j = -1; j <= 1; j++) {
			vec2 c = base + vec2(float(i), float(j));
			vec2 rnd = hash22(c);
			vec2 d = p - (c + rnd);
			float dist = length(d);
			float phase = fract(t * 0.85 + rnd.x * 7.0);
			float radius = phase * 1.1;
			float band = smoothstep(radius - 0.22, radius, dist) * (1.0 - smoothstep(radius, radius + 0.04, dist));
			float ring = sin((dist - radius) * 38.0) * band * (1.0 - phase);
			acc += ring * (d / max(dist, 0.0001));
		}
	}
	return acc;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_up = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz).y;
}

void fragment() {
	vec2 uv = UV * uv1_scale.xy + uv1_offset.xy;
	vec2 wp = v_world_pos.xz;

	// Base colour: texture or procedural grain, broken up by world-space macro noise.
	float macro = fbm(wp * 0.035);
	float grain = vnoise(wp * grain_scale) * 0.6 + vnoise(wp * grain_scale * 3.7) * 0.4;
	vec3 base = albedo_color.rgb;
	if (use_albedo_tex) {
		base *= texture(albedo_tex, uv).rgb;
	} else {
		base *= 0.78 + grain * 0.44;
		float speck = step(0.93, hash12(floor(wp * grain_scale * 6.0)));
		base += speck * 0.05;
	}
	base *= 1.0 - tiling_breakup + macro * tiling_breakup * 2.0;

	float rough = base_roughness;
	if (use_roughness_tex) {
		rough *= texture(roughness_tex, uv).r;
	}

	// Puddles only on upward-facing surfaces.
	float up = smoothstep(0.75, 0.95, v_up);
	float pn = fbm(wp * puddle_scale + vec2(3.7, 1.3));
	float cover = puddle_coverage * wetness;
	float puddle = smoothstep(1.0 - cover, 1.0 - cover + puddle_edge, pn) * up;
	puddle *= step(0.001, cover);

	// Damp surface everywhere, standing water in puddles.
	float damp = wetness * up;
	vec3 col = base * mix(1.0, 0.68, damp);
	col = mix(col, puddle_tint + col * 0.35, puddle * 0.80);

	float r = mix(rough, 0.22, damp * 0.85);
	r = mix(r, 0.02, puddle);

	// Normals: texture or procedural grain normal, flattened inside puddles.
	vec3 nmap = vec3(0.5, 0.5, 1.0);
	if (use_normal_tex) {
		nmap = texture(normal_tex, uv).rgb;
	} else {
		float e = 0.02;
		float h0 = vnoise(wp * grain_scale * 2.0);
		float hx = vnoise((wp + vec2(e, 0.0)) * grain_scale * 2.0);
		float hz = vnoise((wp + vec2(0.0, e)) * grain_scale * 2.0);
		vec2 g = vec2(h0 - hx, h0 - hz) * 2.2;
		nmap = vec3(g * 0.5 + 0.5, 1.0);
	}
	nmap = mix(nmap, vec3(0.5, 0.5, 1.0), puddle);

	if (puddle_quality >= 1 && rain > 0.01) {
		vec2 rp = ripples(wp * ripple_density, TIME) * ripple_strength * rain;
		nmap.xy += rp * 0.5 * puddle;
		// Drizzle on damp asphalt outside puddles roughens the sheen a little.
		r = mix(r, r + 0.06, rain * (1.0 - puddle));
	}

	ALBEDO = col;
	ROUGHNESS = clamp(r, 0.01, 1.0);
	METALLIC = 0.0;
	SPECULAR = mix(0.35, 0.65, max(damp, puddle));
	NORMAL_MAP = nmap;
	NORMAL_MAP_DEPTH = mix(1.0, 0.0, puddle);
}
