# Iron Bay Handoff — Antigravity IDE (Dec 15, 2026 — Visual Realism Pass + 4-Module Gameplay Package + 21-Test QA Bench)

## ROLE
You are a senior Godot 4 engineer and build/QA lead working on Iron Bay (`~/gta-district-sim`, Godot 4.8.stable `6b1d9928d`, Forward+ Metal 4.0, Apple M4 macOS & Windows 11 GTX 1660 Ti Max-Q 8 GB RAM target). Verify everything against files and command output; mark anything unconfirmed `VERIFY`.

## CURRENT STATE (confirm with `git status` & `git log --oneline -10`)
- **Branch / HEAD:** `city-blocks` (clean working tree; tag `baseline-2026-12-13` untouched; `project.godot` untouched on `DEFAULT` Godot Physics; `0` frozen core edits; nothing pushed).
- **Read first:** `STATE.md`, `HOW_TO_PLAY.md`, and `prompts/NEXT_SESSION_antigravity_handoff.md`.
- **Verified Status (47 plug-in modules, 0 errors, 0 leaks):**
  - `python3 tools/iron_bay_verify.py`: **47 / 47 PASS** (0 hotkey collisions, 16 glTF models <= 100k tris, 8 audio buses).
  - `python3 tools/prelint_iron_bay.py`: **PASS** (`0` issues across 79 JSON, 3 `.tscn`, 117 `.gd`).
  - `bash tools/iron_bay_gate.sh 600`: **PASS** (`0` script errors, `0` parse errors, `0` ObjectDB leaks at exit).
  - `bash tools/iron_bay_qa_bench.sh`: **21 / 21 PASS** (core car enter/drive/exit, AeroVolt `F`/`E`, GTA street-car carjack `F`/`E`, Hoops, Gridiron, FPS Zombies, Street Circuit/Bounty, Area-52 Saucer, Pinecrest AI Rival Rally, Palm Isles Water Race, `3★+` Highway Patrol + Police Chopper, 11 interior floor colliders, 16 Megamap bridges, Cutscene/Act-1 `m01->m02->m03` chain, 4-module upgrade & cop-wheel audit, FPS/Weather, `0` null-material meshes).
  - **`--disable-module` Isolation Check (`240` frames):** `--disable-module=drift_vectoring --disable-module=pursuit_tactics --disable-module=garage_tuning --disable-module=stunt_loops` — **PASS** (`0` errors).
  - **Live Apple M4 Metal 4.0 GPU Benchmarks (47 modules, 0 hitches):**
    - `expanded`: **83.08 FPS** avg / **64.14 FPS** 1% low / `p99 15.59 ms` / max **16.70 ms** / `0 slow25` / `0 hitch33` / `1870.4 MB` VRAM / `1.829 ms` physics.
    - `interior`: **79.36 FPS** avg / **63.38 FPS** 1% low / `p99 15.78 ms` / max **16.34 ms** / `0 slow25` / `0 hitch33` / `1870.4 MB` VRAM / `1.867 ms` physics.

## COMPLETED SINCE LAST HANDOFF
- **Vehicle, Cop Cruiser, Pedestrian & Protagonist Realism Overhaul (`0` frozen core edits):**
  - **`police_v2` (`pv2_interceptor.gd`) & `bay_outer_expansion`:** Fixed the sideways 30° ghost tires sticking out of police wheel arches (hid `CarConcept.glb`'s unhidden `WheelFrontL/R`, `WheelRearL/R` unnamed child tire meshes + `Axles`), upgraded cruisers to clearcoat black-and-white metropolitan/highway pursuit livery, and added multi-piece rubber/steel/rotor/center-cap pursuit wheels.
  - **`vehicle_entry_assist` (`v1.1.0`):** Upgraded street traffic (`IronBayTraffic`, 3 of 4 cars) and hijacked street cars (`F`/`E`) from boxy/pixelated meshes to metallic clearcoat `CarConcept.glb` 3D sedans/coupes with straightened wheels, and added anisotropic linear filtering + clearcoat to utility pickups.
  - **`hero_look` (`v1.2`, toggle `F6`) & `bay_citizens` (`v1.1.0`):** Replaced blocky primitive pedestrian parts and stiff pendulum legs with organic 7.5-head human proportions, PBR skin rim/scatter warmth, jaw stubble/facial structure, triplanar leather/denim fabric micro-grain (zero extra VRAM), grounded urban clothing palettes, and articulated `KneePivot` + `ForearmPivot` walking/sprinting gait.
  - **`shader_warmup`:** Skipped surfaces/multimeshes with `null` effective materials before `ShaderWarmupCluster` creation.
- **4-Module Gameplay Upgrade Package (`0` frozen core edits, `--disable-module` safe, `0` signal lambdas):**
  1. **`drift_vectoring` (`v1.0.0`):** JSON-backed velocity-vector lateral slip powerslides on `Space` (`handbrake` / `ui_select`) preserving forward momentum, `RL`/`RR` wheel-spin smoke above `8.0 m/s`, speed/drift chase-camera lag & FOV interpolation (yielding to `Q` cockpit & `F10`/`F11` photo/compare modes), and clean `EventBus` enter/exit state handoff.
  2. **`pursuit_tactics` (`v1.0.0`):** Deterministic 3-role police pursuit AI by slot (`0`: Interceptor road-intersection projection, `1`: Flanker turn cut-off, `2`: Rammer / Brake-Checker with pooled `3★+` 3rd tactical unit) + 12-slot `8.0s` auto-despawning impulse-threshold breakable exterior panels (hood, doors, front/rear bumpers).
  3. **`garage_tuning` (`v1.0.0`, hotkey `;` + 2 Dyno Pads at `x >= -47`):** JSON-backed Stage 0–3 Engine Torque, Drift/Grip Balance, live `Shift` Nitro Boost, and Armor/Clearcoat Respray (repairs detached panels) persisted via `SaveManager`, broadcast via `EventBus`, plus unified vehicle capability flags (`can_drift`, `can_boost`, `can_dive`, `can_fly`).
  4. **`stunt_loops` (`v1.0.0`, hotkey `'`):** 3 PolyTrack-inspired district stunt & time-trial checkpoint courses (`downtown_apex_loop`, `harbor_ramp_stunt_run`, `skyline_sprint_trial`) reusing `zone_id` / `step_id -> next_step_id` progression (`all zones x >= -47.0`), airtime split-time bonuses, and `SaveManager` personal bests.

## TASKS (in order)
1. **Recon (read-only):** Run `git status`, `git log --oneline -8`, check `python3 ~/llm-tracker/speedometer.py status`, and ask Richard for live playtest feedback on the visual realism pass (`F6` HeroLook, street coupes, B&W cop cruisers) and the 4 new gameplay modules (`Space` drift, `;` Garage Dyno, `'` Stunt Loops, `K` 3-role pursuit & breakable panels).
2. **Triage & Build:** Tune any visual/character details (e.g., rigged `.glb` character/pedestrian integration or custom protagonist look if Richard specifies a reference) and build Richard's next chosen feature/expansion (e.g., waterfront boats/submersibles leveraging `can_dive`/`can_boost` capability flags).
3. **Close-out:** Run `python3 tools/prelint_iron_bay.py`, `python3 tools/iron_bay_verify.py`, `bash tools/iron_bay_qa_bench.sh`, `bash tools/iron_bay_gate.sh 600`, M4 GPU benches (`expanded` + `interior`), refresh `STATE.md`, make small atomic commits on `city-blocks`, and notify Richard cleanly when finished.

## RULES
- Verify before claiming. Run `prelint_iron_bay.py` + `iron_bay_verify.py` + `iron_bay_qa_bench.sh` + `iron_bay_gate.sh` after every change; small atomic commits on `city-blocks`; never push, force, rewrite history, or alter tag `baseline-2026-12-13`.
- Keep `F9` and `--disable-module=<name>` working; NEVER edit frozen core scripts (`EventBus`, `SaveManager`, `ActivityModule`, `ModuleRegistry`, `scripts/`); no inline signal lambdas; respect `x >= -47` district geometry and `m01`–`m03` missions; stay IP-safe.
- Ask Richard before: V-Sync changes, deleting files, editing `project.godot` physics engine, installing anything, or touching anything outside `~/gta-district-sim`.
- Every Terminal block for Richard starts with `cd ~/gta-district-sim` and ends with:
  osascript -e 'display notification "Iron Bay step finished" with title "Terminal" sound name "Glass"'
  say "Terminal complete"
- Keep reports under 200 words, ending with a "Next 3 actions" checklist (and clearly state when all tasks are complete so Richard knows you are ready).
