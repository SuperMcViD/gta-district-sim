// Iron Bay - Curved pinnate palm frond alpha-scissor shader with coastal breeze sway & backlight.
shader_type spatial;
render_mode cull_disabled;

uniform vec3 frond_base_color : source_color = vec3(0.16, 0.38, 0.14);
uniform vec3 frond_tip_color : source_color = vec3(0.34, 0.56, 0.20);
uniform vec3 rachis_color : source_color = vec3(0.32, 0.44, 0.18);
uniform vec3 backlight_color : source_color = vec3(0.28, 0.42, 0.14);
uniform float wind_strength : hint_range(0.0, 0.4) = 0.14;
uniform float wind_speed : hint_range(0.0, 5.0) = 1.8;

varying float v_seed;

void vertex() {
	v_seed = UV2.x;
	vec3 world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// Bend increases smoothly from frond base (UV.y = 0) to drooping tip (UV.y = 1)
	float flex = UV.y * UV.y;
	float phase = TIME * wind_speed + world_pos.x * 0.35 + world_pos.z * 0.30 + v_seed * 6.2831;
	float sway = sin(phase) + 0.4 * sin(phase * 2.1 + 0.7);
	VERTEX.x += sway * wind_strength * flex;
	VERTEX.y += cos(phase * 1.3) * wind_strength * 0.55 * flex;
	VERTEX.z += cos(phase * 0.9) * wind_strength * 0.7 * flex;
}

void fragment() {
	// UV.x in [0,1] across frond width (0.5 = central stem), UV.y in [0,1] from crown base to tip
	float cx = (UV.x - 0.5) * 2.0;
	float ax = abs(cx);
	float y = UV.y;

	// Tapered oval frond envelope (wider in middle, pointed at tip, narrow at petiole base)
	float env = sin(clamp(y, 0.0, 1.0) * 3.14159) * (1.0 - 0.22 * y);
	env = max(env, 0.04);

	// Central spine (rachis)
	float spine_w = mix(0.075, 0.015, y);
	float spine = smoothstep(spine_w + 0.02, spine_w - 0.01, ax) * step(0.0, y) * step(y, 0.98);

	// Pinnate leaflets angled slightly forward toward the frond tip
	float leaflet_coord = y * 26.0 - ax * 1.9;
	float f_leaf = fract(leaflet_coord);
	float blade = smoothstep(0.08, 0.22, f_leaf) * smoothstep(0.92, 0.72, f_leaf);
	float in_env = smoothstep(env + 0.04, env - 0.06, ax) * step(0.07, y);
	float mask = max(spine, blade * in_env);
	if (mask < 0.45) {
		discard;
	}

	vec3 col = mix(frond_base_color, frond_tip_color, clamp(y * 0.85 + ax * 0.25, 0.0, 1.0));
	col = mix(col, rachis_color, spine * 0.85);
	// Subtle fold shading across leaflet ribs
	float rib = 0.88 + 0.16 * sin(f_leaf * 3.14159);
	ALBEDO = col * rib;
	ROUGHNESS = mix(0.68, 0.50, y);
	METALLIC = 0.0;
	SPECULAR = 0.3;
	BACKLIGHT = backlight_color * (0.65 + 0.35 * y);
}
