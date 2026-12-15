# Storyboard: M01 -> M02 ("Coastal Drop Handover")

- **Cutscene ID:** `m01_coastal_drop_to_m02`
- **Target Duration:** `~10.2 s` across 4 shots (`settle_beat_sec: 0.25` after skip/finish)
- **Stage Anchor:** Coastal Drop Plaza (`[-85.0, 0.5, 190.0]`, local rig origin `(0, 0, 0)`)
- **Stage Preset (Proposed):** `coastal_drop_handover` (procedural `sedan_sport_01` coupe, neon arch glow, driver & buyer silhouettes, pulsing phone indicator)

## Shot Sheet

| # | Shot ID | Dur (s) | FOV | Camera Motion | Subject / Visual Beat | Subtitle (`MARCUS` / `BUYER`) | Stage & Audio Cue |
|---|---|---|---|---|---|---|---|
| 1 | `plaza_arrival_slide` | 2.6 | 52 -> 50.5 | Low front-3/4 glide past neon arch (`[-5.8, 1.35, 6.8]` -> `[-3.2, 1.45, 4.9]`) | Red `sedan_sport_01` rests under magenta/cyan Coastal Drop arch; brake rotors & wet sand reflections glow | **BUYER:** "Clean paint, right on the minute. Marcus said you don't waste gears." | `arch_neon_pulse`; `Vehicles` idle decel, `Ambience` surf duck `-14 dB` |
| 2 | `hood_keys_payout` | 2.4 | 40 -> 38.5 | Tight push toward hood & payment envelope (`[2.4, 1.45, 2.2]` -> `[1.55, 1.32, 1.45]`) | Buyer steps up, drops crisp envelope beside headlights; Vince silhouette checks mirror | **BUYER:** "Fifteen hundred, counted twice. Keep the line open—your fixer isn't done." | `envelope_drop`; `UI` cash chime subtle layer, `Dialogue` priority |
| 3 | `marcus_call_cutin` | 2.8 | 44 -> 42.5 | Slow arc around driver-side silhouette (`[-2.5, 1.65, 1.2]` -> `[-1.8, 1.72, -1.6]`) | Amber phone light catches Vince's jacket; crane beacons blink across harbor horizon | **MARCUS:** "Engine still warm? Good. Hauler's staged at Dockside Yard—tarp stays shut till Delivery Bay." | `harbor_beacon_lit`; radio static pop -> `Dialogue` clean |
| 4 | `harbor_lookahead_pull` | 2.4 | 56 -> 54.5 | Rising pullback framing sedan + distant dock cranes (`[0.6, 1.9, 5.2]` -> `[2.8, 3.6, 9.2]`) | Camera lifts over Coastal Drop plaza pointing NE toward `[-52.0, 0.5, 128.0]` Dockside Yard | **MARCUS:** "Shift changes in three and a half. Move." | `hold_harbor_pan`; `Music` low coastal synth swell out to gameplay |

## Draft `cutscenes.json` Shot Spec (Reference Only — Not Active)

```json
{
  "id": "m01_coastal_drop_to_m02",
  "title": "Coastal Drop Handover",
  "aliases": ["coastal_drop_handover"],
  "stage_preset": "coastal_drop_handover",
  "settle_beat_sec": 0.25,
  "audio_duck_db": -14.0,
  "shots": [
    {
      "id": "plaza_arrival_slide",
      "duration": 2.6,
      "speaker": "BUYER",
      "subtitle": "Clean paint, right on the minute. Marcus said you don't waste gears.",
      "fov": 52.0,
      "cam_start": [-5.8, 1.35, 6.8],
      "cam_end": [-3.2, 1.45, 4.9],
      "look_start": [0.0, 0.85, 0.0],
      "look_end": [0.2, 0.95, -0.2],
      "stage_cue": "arch_neon_pulse"
    },
    {
      "id": "hood_keys_payout",
      "duration": 2.4,
      "speaker": "BUYER",
      "subtitle": "Fifteen hundred, counted twice. Keep the line open—your fixer isn't done.",
      "fov": 40.0,
      "cam_start": [2.4, 1.45, 2.2],
      "cam_end": [1.55, 1.32, 1.45],
      "look_start": [0.6, 0.98, 0.8],
      "look_end": [0.6, 0.98, 0.8],
      "stage_cue": "envelope_drop"
    },
    {
      "id": "marcus_call_cutin",
      "duration": 2.8,
      "speaker": "MARCUS",
      "subtitle": "Engine still warm? Good. Hauler's staged at Dockside Yard—tarp stays shut till Delivery Bay.",
      "fov": 44.0,
      "cam_start": [-2.5, 1.65, 1.2],
      "cam_end": [-1.8, 1.72, -1.6],
      "look_start": [-1.2, 1.35, 0.2],
      "look_end": [0.0, 1.4, -2.5],
      "stage_cue": "harbor_beacon_lit"
    },
    {
      "id": "harbor_lookahead_pull",
      "duration": 2.4,
      "speaker": "MARCUS",
      "subtitle": "Shift changes in three and a half. Move.",
      "fov": 56.0,
      "cam_start": [0.6, 1.9, 5.2],
      "cam_end": [2.8, 3.6, 9.2],
      "look_start": [0.0, 1.1, 0.0],
      "look_end": [1.2, 1.6, -6.0],
      "stage_cue": "hold_harbor_pan"
    }
  ]
}
```

## Placeholder Asset Checklist
- [ ] Confirm procedural `sedan_sport_01` two-tone red paint & coastal arch prop alignment in `CutsceneStage`
- [ ] Optional hero still frame / animatic slate exported under `art_refs/cutscenes/m01_coastal_drop_to_m02/` (keep excluded from Godot runtime via `art_refs/.gdignore`)
- [ ] Dialogue VO / phone filter test on `Dialogue` bus (`Ambience` ducked `-14.0 dB`)
- [ ] Wire `next_mission_id` transition cue only when requested (verify `Space` / `Esc` skip + `0` ObjectDB leaks)
