// Iron Bay v1.9 - sidewalk pavers (Claude, 2026-12-12). World-space tile grid, no textures.
shader_type spatial;
render_mode cull_back, diffuse_burley;

uniform vec4 base_color : source_color = vec4(0.55, 0.54, 0.52, 1.0);
uniform vec4 joint_color : source_color = vec4(0.30, 0.30, 0.30, 1.0);
uniform float tile_m = 0.6;

varying vec3 v_wpos;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = v_wpos.xz / tile_m;
	vec2 cell = floor(p);
	vec2 f = fract(p);
	float d = min(min(f.x, 1.0 - f.x), min(f.y, 1.0 - f.y));
	float fw = max(fwidth(p.x) + fwidth(p.y), 1e-4);
	float joint = 1.0 - smoothstep(0.035, 0.035 + fw, d);
	float v = hash12(cell);
	vec3 c = base_color.rgb * (0.86 + 0.22 * v);
	ALBEDO = mix(c, joint_color.rgb, joint);
	ROUGHNESS = mix(0.72 + 0.12 * v, 0.95, joint);
}
