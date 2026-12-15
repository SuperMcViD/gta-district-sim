# Storyboard: M02 -> M03 ("Harbor Heat Escalation")

- **Cutscene ID:** `m02_to_m03_harbor_getaway`
- **Target Duration:** `~10.4 s` across 4 shots (`settle_beat_sec: 0.25` after skip/finish)
- **Stage Anchor:** Delivery Bay apron (`[95.0, 0.5, -15.0]`, local rig origin `(0, 0, 0)`)
- **Stage Preset (Proposed):** `harbor_heat_escalation` (procedural `pickup_utility_01` with cargo tarp, shuttered loading bay, distant crane beacons, sweeping red/blue patrol wash)

## Shot Sheet

| # | Shot ID | Dur (s) | FOV | Camera Motion | Subject / Visual Beat | Subtitle (`DEVON` / `MARCUS`) | Stage & Audio Cue |
|---|---|---|---|---|---|---|---|
| 1 | `delivery_bay_tarp` | 2.5 | 48 -> 46.5 | Low dolly along hauler rear bed (`[-3.8, 1.25, 5.2]` -> `[-2.2, 1.4, 3.6]`) | `pickup_utility_01` backs under amber Delivery Bay sodium lamp; heavy tarp straps sit locked | **DEVON:** "Bay door's clear and the manifest's scrubbed. Twenty-two hundred hits your account." | `bay_amber_wash`; `Vehicles` diesel tick + cooling ping |
| 2 | `crane_gate_glimpse` | 2.6 | 36 -> 34.5 | Telephoto push past shipping containers (`[3.4, 2.2, 4.4]` -> `[2.1, 2.35, 2.8]`) | Across the harbor fence, distant red/blue patrol reflections sweep wet asphalt toward Dockside Yard | **MARCUS:** "Don't celebrate yet. Somebody at the pier clocked two clean drops in one night." | `patrol_sweep_distant`; `Sirens` muted far-field pulse |
| 3 | `cab_warning_push` | 2.7 | 42 -> 40.5 | Tight push onto hauler cab & side mirror (`[-2.4, 1.55, 0.9]` -> `[-1.55, 1.52, 0.1]`) | Red-blue strobe tints cab glass; Vince grips wheel/key fob as dashboard amber wakes up | **MARCUS:** "Harbor Patrol is bracketing the yard. Same truck, hotter run—stay ahead of two stars." | `dash_amber_wake`; `Dialogue` tight radio EQ, `Ambience` `-14 dB` |
| 4 | `getaway_lane_rise` | 2.6 | 58 -> 56.5 | High crane-style pullback (`[0.5, 2.1, 6.0]` -> `[3.6, 4.2, 10.5]`) | Wide frame opens onto the causeway exit route back toward `[-52.0, 0.5, 128.0]` | **MARCUS:** "Last pickup before dawn. Burn out of the gate and don't look back." | `hold_getaway_wide`; `Music` tense bass pulse into gameplay |

## Draft `cutscenes.json` Shot Spec (Reference Only — Not Active)

```json
{
  "id": "m02_to_m03_harbor_getaway",
  "title": "Harbor Heat Escalation",
  "aliases": ["harbor_heat_escalation"],
  "stage_preset": "harbor_heat_escalation",
  "settle_beat_sec": 0.25,
  "audio_duck_db": -14.0,
  "shots": [
    {
      "id": "delivery_bay_tarp",
      "duration": 2.5,
      "speaker": "DEVON",
      "subtitle": "Bay door's clear and the manifest's scrubbed. Twenty-two hundred hits your account.",
      "fov": 48.0,
      "cam_start": [-3.8, 1.25, 5.2],
      "cam_end": [-2.2, 1.4, 3.6],
      "look_start": [0.0, 1.05, -0.4],
      "look_end": [0.0, 1.15, -0.2],
      "stage_cue": "bay_amber_wash"
    },
    {
      "id": "crane_gate_glimpse",
      "duration": 2.6,
      "speaker": "MARCUS",
      "subtitle": "Don't celebrate yet. Somebody at the pier clocked two clean drops in one night.",
      "fov": 36.0,
      "cam_start": [3.4, 2.2, 4.4],
      "cam_end": [2.1, 2.35, 2.8],
      "look_start": [-0.8, 1.2, -5.5],
      "look_end": [-1.2, 1.15, -6.5],
      "stage_cue": "patrol_sweep_distant"
    },
    {
      "id": "cab_warning_push",
      "duration": 2.7,
      "speaker": "MARCUS",
      "subtitle": "Harbor Patrol is bracketing the yard. Same truck, hotter run—stay ahead of two stars.",
      "fov": 42.0,
      "cam_start": [-2.4, 1.55, 0.9],
      "cam_end": [-1.55, 1.52, 0.1],
      "look_start": [-0.7, 1.38, 0.4],
      "look_end": [-0.5, 1.4, 0.3],
      "stage_cue": "dash_amber_wake"
    },
    {
      "id": "getaway_lane_rise",
      "duration": 2.6,
      "speaker": "MARCUS",
      "subtitle": "Last pickup before dawn. Burn out of the gate and don't look back.",
      "fov": 58.0,
      "cam_start": [0.5, 2.1, 6.0],
      "cam_end": [3.6, 4.2, 10.5],
      "look_start": [0.0, 1.1, 0.0],
      "look_end": [-1.4, 1.3, -5.0],
      "stage_cue": "hold_getaway_wide"
    }
  ]
}
```

## Placeholder Asset Checklist
- [ ] Add `harbor_heat_escalation` procedural props (`pickup_utility_01` + tarp + dual-color patrol strobe light) in `CutsceneStage` when activated
- [ ] Optional animatic frames / lighting keys saved locally in `art_refs/cutscenes/m02_to_m03_harbor_getaway/` (excluded from Godot runtime via `art_refs/.gdignore`)
- [ ] Verify `Sirens` + `Ambience` bus levels (`-14.0 dB` ducking) and clean skip/exit teardown
- [ ] Enable `"next_mission_id": "m03_harbor_getaway"` in `data/missions/m02_dockside_pickup.json` only when Chapter 3 is ready to ship
