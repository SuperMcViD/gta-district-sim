## Visual Fidelity v1.8 (Claude, 2026-12-12) — preset and look data. Pure data, no logic.
## v1.8: less glare and haze (softer glow, thinner fog, gentler auto exposure, higher sun),
## High starts with SDFGI and volumetric fog off (the M4 auto-tune turned both off anyway after 20 s of low FPS).
## Low / Medium / High line up with game_settings' SaveManager key "gs_preset".
## Target: Medium holds 60 FPS at 1080p on the GTX 1660 Ti Max-Q; High is for the M4 Mac mini.
extends RefCounted

const PRESET_ORDER: PackedStringArray = ["low", "medium", "high"]

## Per-preset feature switches. "scaling" is one of "native", "fsr1", "fsr2".
const PRESETS: Dictionary = {
	"low": {
		"label": "LOW",
		"ssao": false, "ssao_half": true,
		"ssil": false,
		"ssr": false, "ssr_steps": 0,
		"volumetric_fog": false, "volfog_size": 64, "volfog_depth": 64,
		"sdfgi": false,
		"glow": true, "glow_levels": [0.0, 0.8, 1.0, 0.6, 0.0, 0.0, 0.0],
		"scaling": "fsr1", "render_scale": 0.77,
		"taa": false, "fxaa": true, "force_msaa_off": false,
		"neon_lights": 4,
		"lit_vehicles": 1,
		"beams": false,
		"shadowed_spots": 0,
		"puddle_quality": 0,
		"reflection_probes": false,
		"rain_particles": 600,
		"auto_exposure": true
	},
	"medium": {
		"label": "MED",
		"ssao": true, "ssao_half": true,
		"ssil": false,
		"ssr": true, "ssr_steps": 24,
		"volumetric_fog": false, "volfog_size": 64, "volfog_depth": 64,
		"sdfgi": false,
		"glow": true, "glow_levels": [0.0, 0.7, 1.0, 0.6, 0.2, 0.0, 0.0],
		"scaling": "fsr2", "render_scale": 0.80,
		"taa": false, "fxaa": false, "force_msaa_off": true,
		"neon_lights": 8,
		"lit_vehicles": 4,
		"beams": true,
		"shadowed_spots": 0,
		"puddle_quality": 1,
		"reflection_probes": true,
		"rain_particles": 1200,
		"auto_exposure": true
	},
	"high": {
		"label": "HIGH",
		"ssao": true, "ssao_half": false,
		"ssil": true,
		"ssr": true, "ssr_steps": 48,
		"volumetric_fog": false, "volfog_size": 96, "volfog_depth": 96,
		"sdfgi": false,
		"glow": true, "glow_levels": [0.0, 0.7, 1.0, 0.6, 0.25, 0.0, 0.0],
		"scaling": "native", "render_scale": 1.0,
		"taa": true, "fxaa": false, "force_msaa_off": true,
		"neon_lights": 12,
		"lit_vehicles": 8,
		"beams": true,
		"shadowed_spots": 2,
		"puddle_quality": 1,
		"reflection_probes": true,
		"rain_particles": 2000,
		"auto_exposure": true
	}
}

## Neo-noir coastal dusk: teal sky overhead, burnt-orange and magenta horizon,
## low warm sun off the bay, purple harbour haze, wet streets.
const LOOK_NEO_NOIR_DUSK: Dictionary = {
	"sky_top": Color(0.045, 0.075, 0.17),
	"sky_horizon": Color(0.86, 0.40, 0.33),
	"sky_curve": 0.12,
	"sky_energy": 1.0,
	"ground_horizon": Color(0.24, 0.12, 0.15),
	"ground_bottom": Color(0.02, 0.02, 0.035),
	"sun_color": Color(1.0, 0.56, 0.33),
	"sun_energy": 1.1,
	"sun_pitch_deg": -14.0,
	"sun_yaw_deg": -62.0,
	"sun_angular_size": 1.2,
	"ambient_energy": 0.45,
	"exposure": 1.0,
	"white": 6.0,
	"agx_white": 10.0,
	"agx_contrast": 1.45,
	"fog_color": Color(0.33, 0.29, 0.43),
	"fog_energy": 0.6,
	"fog_sun_scatter": 0.12,
	"fog_density": 0.0018,
	"fog_aerial": 0.3,
	"fog_sky_affect": 0.35,
	"fog_height": 1.5,
	"fog_height_density": 0.02,
	"volfog_density": 0.008,
	"volfog_albedo": Color(0.74, 0.78, 0.95),
	"volfog_emission": Color(0.018, 0.004, 0.028),
	"volfog_anisotropy": 0.6,
	"volfog_length": 120.0,
	"glow_intensity": 0.55,
	"glow_strength": 0.9,
	"glow_bloom": 0.0,
	"glow_threshold": 1.25,
	"glow_hdr_scale": 1.5,
	"contrast": 1.12,
	"saturation": 1.12,
	"brightness": 1.0,
	"grade_shadows": Color(0.0, 0.025, 0.06),
	"grade_mids": Color(0.47, 0.50, 0.54),
	"grade_highs": Color(1.0, 0.95, 0.86),
	"neon_palette": [Color(1.0, 0.12, 0.62), Color(0.1, 0.92, 1.0), Color(1.0, 0.62, 0.12), Color(0.55, 0.25, 1.0), Color(1.0, 0.18, 0.18)],
	"neon_energy": 2.6,
	"window_color": Color(1.0, 0.76, 0.48),
	"window_energy": 0.25,
	"headlight_color": Color(1.0, 0.93, 0.8),
	"taillight_color": Color(1.0, 0.05, 0.03)
}

## Weather presets: rain (falling drops and ripples, 0..1) and wetness (road darkening and puddles, 0..1).
const WEATHER: Dictionary = {
	"dry": {"rain": 0.0, "wetness": 0.05},
	"clear": {"rain": 0.0, "wetness": 0.15},
	"after_rain": {"rain": 0.0, "wetness": 0.7},
	"drizzle": {"rain": 0.35, "wetness": 0.85},
	"rain": {"rain": 0.8, "wetness": 1.0},
	"storm": {"rain": 1.0, "wetness": 1.0}
}

## Cutscene "lighting" keywords -> small mood shifts on top of the look.
const MOODS: Dictionary = {
	"neon": {"glow_mult": 1.45, "exposure_mult": 0.95},
	"night": {"exposure_mult": 0.82, "fog_mult": 1.2},
	"dusk": {"fog_mult": 1.1},
	"sunset": {"fog_mult": 1.1, "exposure_mult": 1.05},
	"golden": {"exposure_mult": 1.08},
	"fog": {"fog_mult": 2.2},
	"mist": {"fog_mult": 1.8},
	"harsh": {"contrast_add": 0.08, "fog_mult": 0.6},
	"dark": {"exposure_mult": 0.75},
	"moody": {"exposure_mult": 0.88, "contrast_add": 0.05},
	"warm": {"exposure_mult": 1.04},
	"rain": {"rain": 0.8}
}

## Adaptive guard: features dropped in this order when the average FPS stays under the floor.
const STEP_DOWN: Dictionary = {
	"high": ["ssil", "ssr_half", "render_scale"],
	"medium": ["ssr_half", "beams", "ssao", "render_scale"],
	"low": ["render_scale"]
}

static func preset(id: String) -> Dictionary:
	return PRESETS.get(id, PRESETS["medium"])
