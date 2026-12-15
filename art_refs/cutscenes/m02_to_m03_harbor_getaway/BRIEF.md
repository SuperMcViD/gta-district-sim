# Cutscene Brief: M02 -> M03 Bridge ("Harbor Heat Escalation")

- **Transition ID (Proposed):** `m02_to_m03_harbor_getaway`
- **Connects:** `m02_dockside_pickup` (*Dockside Hauler Pickup*, reward `$2,200`) -> `m03_harbor_getaway` (*Harbor Getaway*, reward `$1,500`, `max_wanted_tier: 2`)
- **Status:** Wired & active in `cutscene_bridge` v1.1.0 (`modules/cutscene_bridge/data/cutscenes.json`, `cutscene_stage.gd`), `mission_flow` v1.1.0 (`2★` Harbor Patrol alert on hauler pickup), and `data/missions/m02_dockside_pickup.json` (`"next_mission_id": "m03_harbor_getaway"`).

## Narrative Context (Verified Lore)
- **Characters:**
  - **Vince** (player): Just cleared the tarp-covered `pickup_utility_01` drop at the **Delivery Bay** (`[95.0, 0.5, -15.0]`), completing two clean deliveries in one night.
  - **Marcus Vance** (`marcus_v`): Calls with urgent warning—harbor patrol logged both clean runs and is watching the dock gates.
  - **Devon Brooks** (Logistics, optional radio cameo): Knows the yard bays and crate corridors; flags the hotter patrol sweep around **Dockside Yard** (`[-52.0, 0.5, 128.0]`).
- **Aesthetic Tone:** Rain-slicked industrial Art Deco waterfront at night/dusk — wet concrete apron, sodium-amber crane floodlights, cyan warehouse strips, and red-blue police lightbar sweeps reflecting across puddles.

## Map Anchors & Staging Notes
- **Outgoing Anchor (M02 `s3_deliver_truck`):** `[95.0, 0.5, -15.0]`, radius `8.0 m` (`data/missions/m02_dockside_pickup.json`).
- **Incoming Anchor (M03 `start_pos` / `s1_reach_yard` / `s2_enter_truck`):** `[-40.0, 0.5, 110.0]` -> `[-52.0, 0.5, 128.0]`; `pickup_utility_01` staged at `[-56.0, 0.5, 134.0]` (`data/missions/m03_harbor_getaway.json`).
- **Note on Mission Chain:** `data/missions/m02_dockside_pickup.json` does not yet specify `"next_mission_id": "m03_harbor_getaway"`. Keep untouched until Chapter 3 activation is explicitly requested.
- **Engine Budget Rule:** Procedural staging only inside `CutsceneStage` (zero heavy `.glb` loads, `art_refs/.gdignore` protects 8 GB RAM / 60 FPS target).

## Reference Folder Mapping
- `../../IronBay_50_Images/batch1_facades/` (`iron_bay_01.png`–`10.png`) — Harbor warehouses & Art Deco industrial trim
- `../../IronBay_50_Images/batch2_streets_props/` (`iron_bay_11.png`–`20.png`) — Loading bays, concrete barriers, dock lamps, containers
- `../../IronBay_50_Images/batch3_vehicles/` (`iron_bay_21.png`–`30.png`) — `pickup_utility_01` hauler & patrol interceptor lighting
- `../../IronBay_50_Images/batch4_nightlife_venues/` (`iron_bay_31.png`–`40.png`) — Waterfront neon spill & warehouse laser/bay ambiance
- `../../IronBay_50_Images/batch5_lighting_weather_ui/` (`iron_bay_41.png`–`50.png`) — Rain-slicked asphalt, siren bounce & night contrast
- `../../extra_refs/remaining_uploads/` (`1.webp`–`3.webp`, `4.png`–`23.png`, `25.png`–`27.png`) — Additional mood & lighting refs

## CutsceneBridgeModule Integration Plan (Future Wiring)
- **Module:** `CutsceneBridgeModule` v1.0.0 (`modules/cutscene_bridge/cutscene_bridge_module.gd`).
- **Hook Point:** Trigger on `m02_dockside_pickup` completion before `m03_harbor_getaway` activates (once `next_mission_id` is enabled in `data/missions/m02_dockside_pickup.json`).
- **Audio Bus Plan:** Duck `Ambience` (`-14.0 dB`), swell distant `Sirens` low-pass pulse at Shot 3, hold crisp `Dialogue` clarity, restore cleanly on skip (`Space` / `Esc`) and `_exit_tree()`.
