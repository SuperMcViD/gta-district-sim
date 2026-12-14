# Iron Bay Handoff (Dec 13, 2026 — post Open-Source GTA Ports & Motorsport)

## ROLE
You are a senior Godot 4 engineer and build/QA lead working on Iron Bay (`~/gta-district-sim`, Godot 4.8.stable `6b1d9928d`, Apple M4 macOS). Verify everything against files and command output; mark anything unconfirmed `VERIFY`.

## CURRENT STATE (confirm with `git status` & `git log --oneline -12`)
- **Branch / HEAD:** `city-blocks` (clean working tree; tag `baseline-2026-12-13` untouched; nothing pushed).
- **Modules:** **39 / 39 PASS** (`python3 tools/iron_bay_verify.py`, 0 hotkey collisions, 16 glTF models <= 100k tris, 8 audio buses), **0 script/parse errors** (`bash tools/iron_bay_gate.sh`).
- **Newly Completed & Verified Systems (ported cleanly from `gta7`, `OpenCity`, and `sunset-city` into native Godot 4 GDScript + `Resource` configs; zero frozen core edits):**
  - **GTA7 Vehicle Physics Upgrade (`modules/bay_motorsport`):** Exponential lateral grip decay (`v_lat *= exp(-grip * dt)`), rolling resistance + quadratic air drag + handbrake drag, non-inverting drift reverse guard (`v_fwd < -0.5 && !handbrake`), saturated `crashDamage` (> 12 m/s free threshold, 30% max single-hit cap), and live wet-road grip hook.
  - **Car Radio (`modules/bay_radio` v1.0.0 — GTA7 `RadioModel.ts` port):** Fisher-Yates no-repeat shuffled 4-station procedural FM synth tuner (`88.5 Neon Synthwave`, `94.1 Coastline Lo-Fi`, `101.9 Iron Bay Bass`, `106.7 Sunset Rock`), auto-tunes in vehicles, cycles with `.` / `,`.
  - **Coastal Weather (`modules/bay_weather` v1.0.0 — OpenCity `weather_hazards.js` port):** Press `-` (`Minus`) to cycle `CLEAR` -> `COASTAL RAIN` -> `TROPICAL STORM` (starts Clear by default for deterministic benchmarks). 1-draw-call MultiMesh rain, storm fog, lightning strikes + thunder SFX, and live `get_road_grip_multiplier()` (`1.0` dry -> `0.60` storm).
  - **Parachute & Skyline BASE-Jump (`modules/bay_parachute` v1.0.0 — OpenCity `basejump.js` port):** Press `Space` mid-air while falling > 6.5 m off any rooftop, jet, or the new 72 m Launch Deck (`O` Directory) to glide with a 3D Ram-Air Canopy through 5 descending sky rings (`+$200` each, `+$2,000` perfect line bonus).
  - **Personal Valet Delivery (`modules/bay_shops`):** Open `O` Directory anywhere on foot to summon the AeroVolt Sky-Roadster or any owned Luxury Car right onto the curb beside you.
- **Verified Apple M4 Metal GPU Benchmarks (39 active modules, 0 errors, 0 hitches):**
  - `expanded` (`bench_run_20261213_222034.log`): **80.25 FPS** avg / **63.33 FPS** 1% low / max **20.94 ms** / `0 slow25` / `0 hitch33` / `1870 MB` VRAM.
  - `interior` (`bench_run_20261213_222106.log`): **78.02 FPS** avg / **62.21 FPS** 1% low / max **17.25 ms** / `0 slow25` / `0 hitch33` / `1870 MB` VRAM.

## NEXT TASKS (ask Richard for live playtest feedback first)
1. **Live Playtest Check-In:** Ask Richard how the new Shops (`O`), Flying AeroVolt (`P`/`I`), Valet Delivery (`O`), Racetracks, Paint Shops, Car Radio (`.` / `,`), Coastal Storms (`-`), 24h Day/Night (`F12`), Parachute BASE-Jump (`Space` mid-air), FPS Zombies (`Z`), and Waterfront Sports (`J`/`N`) feel.
2. **Jolt Physics 3D Test (pending Richard's OK):** Switch `physics/3d/physics_engine` to `"Jolt Physics"` in `project.godot` only after Richard approves a drive-test for vehicle collision jitter.
3. **Polish & Expansion:** Add visual paint/tuning persistence for `bay_customs` vehicles across saves, or expand `bay_sports` with co-op/bot opponents and extra mini-games based on Richard's feedback.
4. **Optional GPU Baseline Investigation:** Run `bash tools/iron_bay_bench_suite.sh fx` (~24 min unattended) if Richard wants to isolate the ~12 ms GPU frame budget.

## RULES
- Verify before claiming: `bash tools/iron_bay_gate.sh` + `python3 tools/iron_bay_verify.py` after every change.
- Small atomic commits on `city-blocks`; never push, force, rewrite history, or alter tag `baseline-2026-12-13`.
- Keep `F9` and `--disable-module=<name>` working; do not edit frozen core scripts.
- Ask Richard before: V-Sync changes, deleting files, editing `project.godot` physics engine, installing anything, or touching anything outside `~/gta-district-sim`.
- Keep reports under 200 words, ending with a "Next 3 actions" checklist.
