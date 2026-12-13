// Iron Bay - Procedural alpha-scissor botanical foliage shader for sidewalk trees.
// Crisp multi-leaf sprig cutout, subtle wind sway, spherical crown shading, and leaf backlight.
shader_type spatial;
render_mode cull_disabled;

uniform vec3 leaf_base_color : source_color = vec3(0.24, 0.44, 0.20);
uniform vec3 leaf_tip_color : source_color = vec3(0.42, 0.62, 0.26);
uniform vec3 backlight_color : source_color = vec3(0.26, 0.38, 0.14);
uniform float wind_strength : hint_range(0.0, 0.35) = 0.09;
uniform float wind_speed : hint_range(0.0, 5.0) = 1.65;
uniform float alpha_scissor : hint_range(0.1, 0.9) = 0.46;

varying vec3 v_tint;
varying float v_ao;
varying float v_card_seed;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

// Signed distance to a single pointed leaf blade in local space.
float leaf_sdf(vec2 p, float len, float wid) {
	vec2 q = vec2(p.x / wid, (p.y - len * 0.5) / (len * 0.5));
	float pinch = 1.0 - 0.38 * q.y * q.y;
	float d = length(vec2(q.x / max(pinch, 0.18), q.y)) - 1.0;
	return d;
}

// Evaluates a 7-leaf botanical sprig inside UV [0,1]^2.
// Returns vec2(alpha_mask, vein_shade).
vec2 eval_sprig(vec2 uv, float seed) {
	vec2 p = uv * 2.0 - 1.0;
	float ang = (seed - 0.5) * 0.35;
	float ca = cos(ang);
	float sa = sin(ang);
	p = mat2(vec2(ca, -sa), vec2(sa, ca)) * p;

	// Central twig stem
	float stem = smoothstep(0.055, 0.02, abs(p.x)) * step(-0.92, p.y) * step(p.y, 0.72);
	float mask = stem;
	float shade = 0.78;

	// 3 opposing pairs of lateral leaves + 1 terminal tip leaf
	for (int i = 0; i < 3; i++) {
		float fi = float(i);
		float y_off = -0.58 + fi * 0.44;
		float scale = 1.0 - fi * 0.12;
		for (int s = -1; s <= 1; s += 2) {
			float fs = float(s);
			vec2 lp = p - vec2(fs * 0.04, y_off);
			float rot = fs * (0.78 - fi * 0.08);
			float cr = cos(rot);
			float sr = sin(rot);
			vec2 rp = mat2(vec2(cr, -sr), vec2(sr, cr)) * lp;
			float d = leaf_sdf(rp, 0.76 * scale, 0.30 * scale);
			float lm = smoothstep(0.08, -0.08, d);
			if (lm > mask) {
				mask = lm;
				float midrib = smoothstep(0.07, 0.0, abs(rp.x));
				float tip_grad = clamp(rp.y / (0.76 * scale), 0.0, 1.0);
				shade = mix(0.84, 1.12, tip_grad) + midrib * 0.08;
			}
		}
	}

	// Terminal leaf at top of sprig
	vec2 tp = p - vec2(0.0, 0.42);
	float td = leaf_sdf(tp, 0.56, 0.25);
	float tm = smoothstep(0.08, -0.08, td);
	if (tm > mask) {
		mask = tm;
		shade = mix(0.92, 1.16, clamp(tp.y / 0.56, 0.0, 1.0));
	}

	return vec2(mask, shade);
}

void vertex() {
	v_tint = COLOR.rgb;
	v_ao = clamp(UV2.x, 0.35, 1.0);
	v_card_seed = UV2.y;

	// Subtle world-space wind sway weighted by canopy height and outer card edge
	vec3 world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float h_weight = clamp((VERTEX.y - 2.4) / 3.2, 0.0, 1.0);
	float edge_weight = length(UV - vec2(0.5)) * 1.4;
	float phase = TIME * wind_speed + world_pos.x * 0.45 + world_pos.z * 0.38 + v_card_seed * 6.2831;
	float gust = sin(phase) + 0.45 * sin(phase * 2.3 + 1.1);
	VERTEX.x += gust * wind_strength * h_weight * (0.4 + 0.6 * edge_weight);
	VERTEX.z += cos(phase * 0.85) * wind_strength * 0.65 * h_weight * (0.4 + 0.6 * edge_weight);
}

void fragment() {
	vec2 sprig = eval_sprig(UV, v_card_seed);
	if (sprig.x < alpha_scissor) {
		discard;
	}
	float micro = hash21(floor(UV * 12.0) + vec2(v_card_seed * 17.0, 3.1));
	vec3 col = mix(leaf_base_color, leaf_tip_color, clamp(v_ao * 0.85 + micro * 0.15, 0.0, 1.0));
	// Blend with MultiMesh per-instance HSV variation (COLOR) while keeping natural green richness
	vec3 tinted = col * mix(vec3(1.0), v_tint * 1.25, 0.55);
	ALBEDO = tinted * sprig.y * mix(0.52, 1.05, v_ao);
	ROUGHNESS = mix(0.76, 0.58, sprig.y - 0.8);
	METALLIC = 0.0;
	SPECULAR = 0.25;
	BACKLIGHT = backlight_color * v_ao;
}
