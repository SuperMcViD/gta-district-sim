// Visual Fidelity v1.2 (Claude, 2026-12-11) — cheap additive headlight beam for the dusk haze.
// Drawn on a CylinderMesh whose narrow top sits on the headlight. Unshaded, no shadows, no depth write.
shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec4 beam_color : source_color = vec4(1.0, 0.93, 0.8, 1.0);
uniform float intensity : hint_range(0.0, 2.0) = 0.22;
uniform float beam_length = 14.0;
uniform float edge_softness : hint_range(0.5, 6.0) = 2.2;

varying float v_t;

void vertex() {
	// 0 at the lamp (cylinder top), 1 at the far end.
	v_t = clamp((beam_length * 0.5 - VERTEX.y) / beam_length, 0.0, 1.0);
}

void fragment() {
	float facing = pow(abs(dot(normalize(NORMAL), normalize(VIEW))), edge_softness);
	float fade = (1.0 - v_t) * (1.0 - v_t);
	float near_cut = smoothstep(0.0, 0.04, v_t);
	float a = intensity * facing * fade * near_cut;
	ALBEDO = beam_color.rgb * a;
	ALPHA = a;
}
