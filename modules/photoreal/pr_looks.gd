## Iron Bay Photoreal P0 - look table (Claude, 2026-12-13).
## Starting values from the photorealism handoff, P1 table. The module measures each sky image at load
## time (sun position, sky brightness, horizon colour) and calibrates exposure on screen, so these are
## starting points, not hand-tuned guesses.
extends RefCounted

const HDRI_DIR: String = "res://assets/hdri/"

## Order = Shift+F10 cycle order.
const ORDER: PackedStringArray = ["day", "sunset", "night"]

const LOOKS: Dictionary = {
	"day": {
		"label": "Day",
		# First file found wins. canary_wharf is the new download; the others are already in assets/hdri.
		"hdri": ["canary_wharf_2k.hdr", "belfast_sunset_puresky_2k.hdr"],
		"sky_mean": 1.0,          # target mean brightness of the upper sky after normalising
		"sun_energy": 3.0,
		"sun_min_elev": 25.0,     # degrees; the sun is placed on the sky image's bright spot, clamped to this band
		"sun_max_elev": 65.0,
		"sun_default_pitch": -42.0,
		"sun_white_mix": 0.45,    # sun colour = bright-spot colour mixed this far toward white
		"sun_visible": true,
		"exposure": 1.0,
		"target_p50": 0.30,       # exposure calibration target (median screen brightness)
		"agx_white": 8.0,
		"agx_contrast": 1.35,
		"fog_density": 0.0004,
		"fog_aerial": 0.35,
		"fog_sky_affect": 0.15,
		"fog_energy": 1.0,
		"glow_intensity": 0.25,
		"glow_threshold": 1.2,
		"street_lamps": false,
		"thresholds": {"p5_max": 0.05, "p95_min": 0.80, "p50_min": 0.18, "p50_max": 0.45, "sat_min": 0.15, "sat_max": 0.45, "cast_abs": 0.04},
	},
	"sunset": {
		"label": "Sunset",
		"hdri": ["belfast_sunset_puresky_2k.hdr", "industrial_sunset_02_puresky_2k.hdr"],
		"sky_mean": 0.8,
		"sun_energy": 2.2,
		"sun_min_elev": 4.0,
		"sun_max_elev": 18.0,
		"sun_default_pitch": -9.0,
		"sun_white_mix": 0.15,
		"sun_visible": true,
		"exposure": 1.1,
		"target_p50": 0.26,
		"agx_white": 7.0,
		"agx_contrast": 1.30,
		"fog_density": 0.0007,
		"fog_aerial": 0.35,
		"fog_sky_affect": 0.15,
		"fog_energy": 1.0,
		"glow_intensity": 0.3,
		"glow_threshold": 1.2,
		"street_lamps": false,
		"thresholds": {"p5_max": 0.06, "p95_min": 0.75, "p50_min": 0.14, "p50_max": 0.45, "sat_min": 0.12, "sat_max": 0.55, "cast_abs": 0.08},
	},
	"night": {
		"label": "Night",
		"hdri": ["blue_lagoon_night_2k.hdr", "industrial_sunset_02_puresky_2k.hdr"],
		"sky_mean": 0.12,
		"sun_energy": 0.0,
		"sun_min_elev": 10.0,
		"sun_max_elev": 60.0,
		"sun_default_pitch": -40.0,
		"sun_white_mix": 0.5,
		"sun_visible": false,     # no moon light; street lamps, windows and car lights do the work
		"exposure": 1.6,
		"target_p50": 0.12,
		"agx_white": 6.0,
		"agx_contrast": 1.40,
		"fog_density": 0.0009,
		"fog_aerial": 0.25,
		"fog_sky_affect": 0.1,
		"fog_energy": 0.6,
		"glow_intensity": 0.35,
		"glow_threshold": 1.1,
		"street_lamps": true,
		"thresholds": {"p5_max": 0.03, "p95_min": 0.70, "p50_min": 0.0, "p50_max": 1.0, "sat_min": 0.0, "sat_max": 1.0, "cast_abs": 1.0},
	},
}
