# Cutscene Brief: M01 -> M02 Bridge ("Coastal Drop Handover")

- **Transition ID (Proposed):** `m01_coastal_drop_to_m02`
- **Connects:** `m01_coastal_drop` (*Coastal Strip Run*, reward `$1,500`) -> `m02_dockside_pickup` (*Dockside Hauler Pickup*, reward `$2,200`)
- **Status:** Wired & active in `cutscene_bridge` v1.1.0 (`modules/cutscene_bridge/data/cutscenes.json`, `cutscene_stage.gd`) and `mission_flow` v1.1.0 (`modules/mission_flow/mission_flow_module.gd`).

## Narrative Context (Verified Lore)
- **Characters:**
  - **Vince** (player): Veteran wheelman who just delivered the red `sedan_sport_01` through the `COASTAL DROP` arch onto the neon-trimmed beach plaza (`[-85.0, 0.5, 190.0]`).
  - **Marcus Vance** (`marcus_v`): Waterfront sound engineer & fixer calling before the sedan's engine cools, dispatching Vince north to the **Dockside Yard** (`[-52.0, 0.5, 128.0]`) for a tarp-covered `pickup_utility_01` run to the **Delivery Bay** (`[95.0, 0.5, -15.0]`).
- **Aesthetic Tone:** Coastal Dusk Neon / Art Deco — pastel cream stucco, weathered teal steel, brushed chrome trim, magenta/cyan/amber neon glow reflecting off damp coastal asphalt and sand edge.

## Map Anchors & Staging Notes
- **Outgoing Anchor (M01 `s2_drop_off`):** `[-85.0, 0.5, 190.0]`, radius `8.0 m` (`data/missions/m01_coastal_drop.json`).
- **Incoming Anchor (M02 `start_pos` / `s1_reach_yard`):** `[-40.0, 0.5, 110.0]` -> `[-52.0, 0.5, 128.0]`; `pickup_utility_01` staged at `[-56.0, 0.5, 134.0]` (`data/missions/m02_dockside_pickup.json`, `modules/mission_flow/mission_flow_module.gd`).
- **Engine Budget Rule:** Use procedural staging in `CutsceneStage` (zero heavy `.glb`/`.gltf` runtime loads, zero runtime texture bloat from `art_refs/`, `art_refs/.gdignore` active).

## Reference Folder Mapping
- `../../IronBay_50_Images/batch1_facades/` (`iron_bay_01.png`–`10.png`) — Art Deco waterfront facades & coastal neon signage
- `../../IronBay_50_Images/batch2_streets_props/` (`iron_bay_11.png`–`20.png`) — Coast road curbs, seawall, lamps, dockside props
- `../../IronBay_50_Images/batch3_vehicles/` (`iron_bay_21.png`–`30.png`) — `sedan_sport_01` & `pickup_utility_01` styling/reflections
- `../../IronBay_50_Images/batch5_lighting_weather_ui/` (`iron_bay_41.png`–`50.png`) — Dusk palette, wet asphalt reflection & HUD framing
- `../../extra_refs/remaining_uploads/` (`1.webp`–`3.webp`, `4.png`–`23.png`, `25.png`–`27.png`) — Supplementary look-dev frames
- *Note:* In-engine dusk street & aerial captures exist in `logs/claude_city_blocks/cb_street_x258_dusk.png` and `logs/claude_city_blocks/cb_aerial_sw_day.png`.

## CutsceneBridgeModule Integration Plan (Future Wiring)
- **Module:** `CutsceneBridgeModule` v1.0.0 (`modules/cutscene_bridge/cutscene_bridge_module.gd`).
- **Hook Point:** Trigger between `mission_completed` (`m01_coastal_drop`) and `mission_started` (`m02_dockside_pickup`) within `MissionFlow` (`CHAIN_DELAY_SEC = 3.5` in `modules/mission_flow/mission_flow_module.gd`), or via `EventBus` `cutscene_requested` with `seen_m01_coastal_drop_to_m02` persistence.
- **Defaults:** `settle_beat_sec: 0.25`, `audio_duck_db: -14.0`, `fade_sec: 0.28`, `letterbox_ratio: 0.11`, skippable via `Space` / `Esc`.
