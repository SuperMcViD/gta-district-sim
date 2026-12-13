# Iron Bay — Visual + Test-Run Pass (Dec 11 2026, Claude)

Backups of every edited file: `backups/pre_visual_pass_20261211/`

## Blockers fixed
- `scripts/missions/mission_runner.gd:4-7` signals were never relayed to EventBus → HUD never showed objectives, no rewards, no m01→m02 chain. Fixed in NEW `modules/mission_flow/` (relay, rewards, `next_mission_id` chaining, retry on fail, beacon, m02 truck staging).
- `scripts/player/player_controller.gd:68` (CORE EDIT) polled `is_action_just_pressed` inside `_unhandled_input` → F/E entered then instantly exited when the mouse moved in the same frame. Now event-based.
- `scripts/ui/minimap_hud.gd:44` hardcoded gold blip at (45,-120), where no mission goes (CORE UI EDIT) → now tracks the live objective marker.
- `modules/vehicle_entry_assist` keyed off `Player.visible` (never changes): exit roll never ran, door magnet pulled the player half into the car on exit. Rewritten: clear-spot exit, no launch.
- `scripts/world/iron_bay_beautifier.gd`: no road mesh under lanes z=-105 / z=145; legacy `RoadEastWest` ran 113 m over the ocean; ocean waves crested through the beach sand; coastal drop had no access road.

## Added
- Beautifier: loop roads z=-105/145, Coastal Drop causeway + plaza (curbs, seawall, arch + "COASTAL DROP" sign, dusk lamps), per-state exposure/glow/ambient/fog/neon balance for the L toggle.
- `systems/graphics/graphics_quality_manager.gd`: LOW/MEDIUM/HIGH/ULTRA. SDFGI + volumetric fog are ULTRA-only. HIGH has GPU-time-driven dynamic resolution (FSR 1).
- NEW `modules/test_run_kit/`: controls card, F3/` stats, F4/G preset cycle, F1/H card, Esc pause "Restart Scene", safety respawn, WASD follows camera.
- `project.godot`: physics 30→60 Hz (VehicleBody3D suspension stability), MSAA 2x→off (TAA already on).
- `data/missions/m01_coastal_drop.json`: `next_mission_id: m02_dockside_pickup` (schema updated).

## Perf pass 2 (same day)
- Beautifier: 80 crosswalk meshes -> 1 MultiMesh; flat ground pieces stop casting shadows; dusk lamps hidden (not just 0 energy) in sunset; both HDRIs preloaded (no hitch on first L press); pedestrian materials shared; traffic/peds culled past 260 m, small street props past 180 m (skyline untouched).
- `run_iron_bay.sh`: headless check -> launch (`--editor` to open the editor instead). Logs go to `logs/`.

## Controller pass (same day)
- NEW `modules/gamepad_bridge/`: Xbox Series X|S (Bluetooth/USB, macOS + Windows). Adds joypad events to InputMap at runtime, right-stick camera, R3 recentre, D-pad/View/X inject L/F3/F4/Tab/F1/R key events, Menu = pause with Resume focused, connect toast, rumble on mission pass.
- `scripts/vehicles/vehicle_controller.gd` (CORE EDIT): R upright is now edge-triggered; holding R re-ran `_upright_vehicle()` every tick (+0.9 m/tick).
- Controls card shows keyboard + controller columns. Printable reference: `docs/Iron_Bay_Controls.pdf`.

## Cars pass (same day, after first F5)
- Root cause of white cars: Kenney truck GLBs reference `Textures/colormap.png`, never fetched by tools/fetch_iron_bay_assets.py. Added `assets/models/vehicles/Textures/colormap.png` (Kenney Starter-Kit-Racing, CC0); `CarMaterials.kenney_colormap()` assigns it at runtime if the import lacks it. (Add the colormap URL to the fetcher's GITHUB list.)
- CarConcept paint: Paint 1 = chosen colour (clear-coat), Paint 2 = gloss black two-tone; glass alpha 0.78.
- Iron Bay Exotics: 5 drivable Concept GTs (`exotic_*` vehicle_ids) parked on the boulevard north of spawn, neon pads + price tags + sign; interiors hidden for draw calls.
- `systems/vehicles/vehicle_feel.gd`: engine audio only plays while driven or rolling.
- `run_iron_bay.sh` now runs `--import` before the check. Story handout: `docs/Iron_Bay_Storyline.pdf`.

## Not verified here
Godot was not run in this pass. Run on the Mac:
`cd ~/gta-district-sim && /Applications/Godot.app/Contents/MacOS/Godot --headless --path . --quit-after 300 2>&1 | grep -iE "SCRIPT ERROR|Parse Error|ERROR"`
