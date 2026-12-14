# Iron Bay: next session (racetracks, paint shops, & open-source GTA ports)
Written: Sun Dec 13 2026, ~10:12 PM CST, by Antigravity on branch `city-blocks`.

## 1. REPO & CODEBASE AUDIT (Open-Source Porting Deliverable 1)
- **Decoupled Event Bus (already native):** `scripts/core/event_bus.gd` (`EventBus` autoload) handles `cash_changed`, `wanted_level_changed`, `mission_*`, `player_entered/exited_vehicle`, `notify`, `pause_toggled`. No duplicate bus created.
- **5-Star Wanted Escalation (already native):** `scripts/core/wanted_controller.gd` (1–5★ heat thresholds, 12s decay delay, 14/s decay) + `modules/police_v2/` (`PoliceV2 Q2.0`: pooled cruisers, dismounted officers, arrest progress, lethal escalation). No duplicate wanted manager created.
- **Core Vehicles & Stunts (preserved):** `scripts/vehicles/vehicle_controller.gd` (`GameVehicle3D`) + `modules/driving_juice/driving_juice_module.gd` (near-miss, airtime, drift combos).
- **Lighting & City Glow (preserved):** `modules/photoreal/` (`Shift+F10` day/sunset/night) + `modules/modern_city/` (`night_glow` streetlamps & windows).

## 2. PORTED & NEW MODULES COMMITTED (`city-blocks`)
- `be1f1f4` `modules/bay_customs` v1.0.0 (`bay_customs_config.gd` Resource + `bay_customs_module.gd`):
  - **2 Drive-In Iron Bay Customs Paint & Tune Shops** (Downtown `x=122, z=-32` & Grand Prix `x=346, z=40`, press **`O`**).
  - Works across core `VehicleBody3D` cars, Exotics/Flying EV, Race Cars, & Motorcycles: **10 Paint Finishes**, **6 Neon Underglow Kits** (emissive bars + shadowless `OmniLight3D`), **Stage 1–3 Turbo & Grip Upgrades**, and **Full Repair** (saved to `SaveManager`).
- `6b306f1` `modules/bay_motorsport` v1.0.0 (`race_vehicle_tuning.gd` Resource + `race_craft.gd` + `bay_motorsport_module.gd`) + `bay_shops` Directory links:
  - **Ported Sunset-City Drift & GTA7 Pure-Simulation Separation:** `RaceVehicleTuning` `@export` Resource (lateral grip curve, handbrake slip multiplier, counter-steer damping, 36° motorcycle banking lean, suspension squat/dive) driving a pure `_sim_step()` decoupled from `_sync_visuals()`.
  - **Car Grand Prix Racetrack** (East Peninsula `x=365..525, z=-140..120`): paved circuit, FIA red/white apex curbs, overhead gantry, 2 parked **Apex GT-R Track Cars** (`Space` handbrake drift + sparks), 2-lap timed race (`+$2,500`).
  - **Motorcycle Superbike Track** (East-South Peninsula `x=365..515, z=155..285`): flowing moto circuit, 2 launch jump ramps, 3 parked **Viper RS-1000 Superbikes** (36° corner lean + turbo wheelie), 2-lap race (`+$2,200`).
  - **Sky-Ring Air Race Course** (Airport Start `x=64, z=272`): 8 glowing 18 m aerial rings (`y=42..105 m`) over the city & Starbay Rocket, flyable in Executive Jet or AeroVolt Flying EV (`+$3,000`).
- `964cdc1` `modules/day_night_cycle` v1.0.0 (`day_night_config.gd` Resource + `day_night_cycle_module.gd`):
  - **Ported OpenCity 24-Hour Time-of-Day Cycle (`F12` toggle):** Configurable `@export` solar curve & color Resource synced cleanly into `Photoreal` & `ModernCity` streetlamps/windows; starts OFF by default so manual `Shift+F10` looks & benchmarks stay deterministic.

## 3. VERIFIED
- 300-frame headless gate (`tools/iron_bay_gate.sh`): PASS (`SCRIPT ERROR: 0 | Parse Error: 0`).
- `tools/iron_bay_verify.py`: PASS (**36 modules**, 0 hotkey collisions, 16 active glTF models <= 100k tris, display + 8 audio buses).
- `--disable-module` isolation verified with 0 errors for `bay_customs`, `bay_motorsport`, and `day_night_cycle`.
- Real Apple M4 Metal GPU benchmarks (`tools/iron_bay_bench.sh`, uncapped, traffic=8, 25s each, 0 script errors, 0 hitches):
  - `expanded`: **82.88 FPS**, 1% low **64.59**, P99 **15.48 ms**, max **16.68 ms**, physics **1.650 ms**, VRAM **1870.4 MB**.
  - `interior`: **80.02 FPS**, 1% low **62.64**, P99 **15.96 ms**, max **17.70 ms**, physics **1.702 ms**, VRAM **1870.2 MB**.
- Live Metal screenshot visually verified in `logs/look_post_motorsport/aerial_sw_day.png`: east Car & Motorcycle racetracks, glowing Sky-Ring Air Race hoops, Airport, Starbay Rocket, Muscle Beach Gym, and clean HUD.

## NEXT ACTIONS
1. Live playtest across all 36 modules: press **`O`** anywhere on foot for the **City Directory** to jump directly to **Iron Bay Customs**, **Car Grand Prix**, **Motorcycle Track**, **Sky-Ring Air Race**, **Armory**, **Flying EV Dealership**, **Airport**, **Military Base**, **Starbay Launch Pad**, or **Yacht Shipyard**; press **`F12`** to try the live 24h Day/Night Cycle!
2. Share playtest tuning notes (drift slip feel, superbike lean, air-ring spacing, paint finishes, or custom tracks).
3. Decide whether to drive-test & commit `"Jolt Physics"` to `project.godot`.
