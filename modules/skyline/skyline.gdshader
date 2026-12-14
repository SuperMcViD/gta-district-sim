// Iron Bay skyline facade (Claude, Dec 13 2026). Distant towers: per-tower tint and seed come in
// the vertex colour (rgb = tint, a = seed); windows are a world-space grid, a random share of them
// lit by `night` (0 day .. 1 night). One material for the whole skyline.
shader_type spatial;
render_mode cull_back;

uniform float night : hint_range(0.0, 1.0) = 0.12;
uniform vec3 window_glow : source_color = vec3(1.0, 0.80, 0.52);
uniform vec3 window_cool : source_color = vec3(0.62, 0.80, 1.0);
uniform float floor_h = 4.2;
uniform float bay_w = 3.4;
uniform float lit_share = 0.42;

varying vec3 wpos;
varying vec3 wnrm;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 tint = COLOR.rgb;
	float seed = COLOR.a;
	float side = 1.0 - step(0.5, abs(wnrm.y));
	float across = abs(wnrm.x) > abs(wnrm.z) ? wpos.z : wpos.x;
	vec2 cell = vec2(across / bay_w, wpos.y / floor_h);
	vec2 f = fract(cell);
	float win = step(0.16, f.x) * step(f.x, 0.84) * step(0.22, f.y) * step(f.y, 0.86) * side;
	win *= step(6.0, wpos.y);
	float h = hash(floor(cell) + vec2(seed * 97.0, seed * 31.0));
	float lit = step(1.0 - lit_share, h);
	vec3 glass = tint * 0.35 + vec3(0.03, 0.045, 0.065);
	ALBEDO = mix(tint, glass, win * 0.9);
	ROUGHNESS = mix(0.85, 0.35, win);
	METALLIC = 0.1 * win;
	vec3 glow = mix(window_glow, window_cool, step(0.82, fract(h * 7.13)));
	// squared so the sunset look (night 0.12) shows almost no lit windows
	EMISSION = glow * win * lit * night * night * 2.4;
}
