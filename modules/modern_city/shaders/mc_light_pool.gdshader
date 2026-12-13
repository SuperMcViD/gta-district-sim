// Iron Bay v1.9 - soft pool of street-light glow on the ground (Claude, 2026-12-12).
// Additive quad instead of a real light: no extra lighting cost.
shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never;

uniform vec4 pool_color : source_color = vec4(1.0, 0.86, 0.66, 1.0);
uniform float intensity = 0.0;

void fragment() {
	vec2 d = UV * 2.0 - 1.0;
	float r = length(d);
	float a = clamp(1.0 - r, 0.0, 1.0);
	ALBEDO = pool_color.rgb * a * a * intensity;
}
