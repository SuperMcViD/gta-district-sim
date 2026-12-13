// Iron Bay - Neo-noir wet asphalt with multi-octave puddles, wind ripples & PBR clearcoat.
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D arm_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D puddle_noise : hint_default_black, filter_linear_mipmap, repeat_enable;
uniform float uv_scale = 0.25;
uniform float wetness : hint_range(0.0, 1.0) = 0.35;
uniform float puddle_coverage : hint_range(0.0, 1.0) = 0.4;
uniform float normal_strength = 1.0;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = wpos.xz * uv_scale;
	vec3 arm = texture(arm_tex, uv).rgb;

	// Multi-scale puddles + macro wear to kill tiling
	float p1 = texture(puddle_noise, wpos.xz * 0.032).r;
	float p2 = texture(puddle_noise, wpos.xz * 0.115 + vec2(3.7, -2.1)).r;
	float macro = texture(puddle_noise, wpos.xz * 0.011 + vec2(11.3, 5.9)).r;
	float grit = texture(puddle_noise, wpos.xz * 1.45).r;
	float p = p1 * 0.72 + p2 * 0.28;

	float thresh = 1.0 - puddle_coverage;
	float puddle = smoothstep(thresh, thresh + 0.065, p) * wetness;
	float damp_rim = smoothstep(thresh - 0.14, thresh + 0.02, p) * wetness;
	float wet = clamp(wetness * 0.5 + damp_rim * 0.35 + puddle * 0.65, 0.0, 1.0);

	// Subtle living wind shimmer inside rainwater puddles
	vec2 rip = vec2(
		sin(wpos.x * 3.1 + TIME * 1.6 + p2 * 6.28),
		cos(wpos.z * 3.4 - TIME * 1.3 + p1 * 6.28)
	) * 0.016 * puddle;
	vec3 puddle_n = normalize(vec3(rip.x, rip.y, 1.0)) * 0.5 + 0.5;

	vec3 base_col = texture(albedo_tex, uv).rgb * mix(0.86, 1.08, macro);
	float dry_rough = clamp(arm.g + (grit - 0.5) * 0.14, 0.42, 0.96);

	ALBEDO = base_col * mix(1.0, 0.42, wet);
	ROUGHNESS = mix(dry_rough, 0.025, clamp(wet * 0.82 + puddle * 0.45, 0.0, 1.0));
	METALLIC = 0.0;
	SPECULAR = mix(0.45, 0.92, wet);
	CLEARCOAT = clamp(puddle * 0.95 + damp_rim * 0.32, 0.0, 1.0);
	CLEARCOAT_ROUGHNESS = mix(0.18, 0.03, puddle);
	AO = arm.r * mix(1.0, 0.86, damp_rim * (1.0 - puddle));
	NORMAL_MAP = mix(texture(normal_tex, uv).rgb, puddle_n, puddle);
	NORMAL_MAP_DEPTH = normal_strength;
}
