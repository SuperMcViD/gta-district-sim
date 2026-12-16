# Iron Bay Master Handoff & Reference — Antigravity IDE (Dec 15, 2026)

## ROLE
You are a senior Godot 4 engineer and build/QA lead working on Iron Bay (`~/gta-district-sim`, Godot 4.8.stable `6b1d9928d`, Forward+ Metal 4.0, Apple M4 macOS 16 GB & Windows 11 GTX 1660 Ti Max-Q 8 GB RAM target). Verify everything against files and command output; mark anything unconfirmed `VERIFY`.

## CURRENT STATE (confirm with `git status` & `git log --oneline -10`)
- **Branch / HEAD:** `city-blocks` (clean working tree; tag `baseline-2026-12-13` untouched; `project.godot` untouched on `DEFAULT` Godot Physics; `0` frozen core edits; nothing pushed).
- **Read first:** `STATE.md`, `HOW_TO_PLAY.md`, and `prompts/NEXT_SESSION_antigravity_handoff.md`.
- **Verified Status (47 plug-in modules, 0 errors, 0 leaks):**
  - `python3 tools/iron_bay_verify.py`: **47 / 47 PASS** (`0` hotkey collisions, `16` active glTF models <= 100k tris, `8` audio buses).
  - `python3 tools/prelint_iron_bay.py`: **PASS** (`0` issues across `79` JSON, `3` `.tscn`, `117` `.gd`).
  - `bash tools/iron_bay_gate.sh 600`: **PASS** (`0` script errors, `0` parse errors, `0` ObjectDB leaks at exit; `logs/gate_20261215_194816.log`).
  - `bash tools/iron_bay_qa_bench.sh`: **21 / 21 PASS** (`logs/qa_bench_20261215_194726.json` — core/exotic/hijack `F`/`E`, Hoops, Gridiron, Zombies, Street Circuit/Bounty, Area-52 Saucer, Pinecrest AI Rival Rally, Palm Isles Water Race, `3★+` Highway Patrol + Chopper, 11 interior floor colliders, 16 Megamap bridges, Cutscene/Act-1 `m01->m02->m03` chain, 4-module upgrade & cop-wheel audit, FPS/Weather, `0` null-material meshes).
  - **`--disable-module` Isolation Check (`240` frames):** `--disable-module=drift_vectoring --disable-module=pursuit_tactics --disable-module=garage_tuning --disable-module=stunt_loops` — **PASS** (`0` errors).
  - **Live Apple M4 Metal 4.0 GPU Benchmarks (47 modules, 0 hitches):**
    - `expanded`: **83.08 FPS** avg / **64.14 FPS** 1% low / `p99 15.59 ms` / max **16.70 ms** / `0 slow25` / `0 hitch33` / `1870.4 MB` VRAM / `1.829 ms` physics (`logs/bench_run_20261215_195106.log`).
    - `interior`: **79.36 FPS** avg / **63.38 FPS** 1% low / `p99 15.78 ms` / max **16.34 ms** / `0 slow25` / `0 hitch33` / `1870.4 MB` VRAM / `1.867 ms` physics (`logs/bench_run_20261215_195235.log`).

## REFERENCE MANIFEST (SHIPPED MODULES & VISUAL ARCHITECTURE)

### 1. Protagonist, Pedestrian & Vehicle Realism Architecture (`52209fe`)
- **Protagonist (`res://modules/hero_look/hero_look_module.gd` v1.2, toggle `F6`, `user://hero_look.cfg`):**
  - **Joint & Node Hierarchy (+Z forward, -X right, +X left):** `IronBayHeroVisual` -> `Pelvis`, `Belt`, `BeltBuckle`, `UpperBody` (`JacketTorso`, `ChestContour`, `JacketHem`, `TeeFront`, `ZipperTrack`, `Shoulders`, `Traps`, `Collar`, `LapelL/R`, `Neck`, `HeadPivot` with `Cranium`, `Jaw`, `StubbleShadow`, `BrowRidge`, `NoseBridge`, `MouthLine`, `EarL/R`, `ScleraL/R`, `IrisL/R`, curved `LensL/R`, `HairCrown`, `HairTopWave`, `HairBackTaper`), `LegR`/`LegL` -> `KneePivot` (`CalfUpper`, `Shin`, `DenimCuff`, `BootSole`, `BootUpper`, `BootCollar`), and `ArmR`/`ArmL` -> `ForearmPivot` (`Forearm`, `Watch`, `Hand`, plus `ArmR/ForearmPivot/WeaponMount/HeroWeaponMesh` rotated `+84°` X to align Arsenal barrels along `+Z`).
  - **Locomotion & Shading:** `_sync_hero_pose_and_weapon(delta)` reads `LegL`/`LegR.rotation.x` from frozen `player_controller.gd` to drive backward knee flexion (`KneePivot.rotation.x > 0`), forward elbow bend (`ForearmPivot.rotation.x < 0`), and `UpperBody` counter-yaw twist. Skin uses PBR rim/scatter warmth (`rim = 0.26, rim_tint = 0.65`); jacket and denim reuse `res://assets/textures/concrete_pavement_02/concrete_pavement_02_nor_gl_2k.jpg` at fine triplanar scale (`16x`/`22x`) for zero-extra-VRAM micro-grain.
  - **Rigged GLB Auto-Yield:** `_has_rigged_skeleton()` automatically yields if a rigged `Skeleton3D` `.glb` character is dropped into `res://assets/models/characters/`.
- **Pedestrians (`res://modules/bay_citizens/citizen_rig_builder.gd` & `bay_citizens_module.gd` v1.1.0):**
  - Eliminated all blocky `BoxMesh` body/head/shoe parts across 10 core `IronBayPedestrians` + 22 plaza/boardwalk walkers (`astronaut`, `space_engineer`, `mil_soldier`, `mil_officer`, `civilian`), replacing them with organic `CapsuleMesh`/`SphereMesh`/tapered `CylinderMesh` silhouettes, grounded urban coats/denim/linen palettes, and `KneePivot` + `ForearmPivot` stride articulation.
- **Police Cruisers (`res://modules/police_v2/pv2_interceptor.gd` & `res://modules/bay_outer_expansion/bay_outer_expansion_module.gd`):**
  - Fixed sideways 30° ghost tires sticking out of police wheel wells by hiding `CarConcept.glb`'s `WheelFrontL/R`, `WheelRearL/R` subtrees (which contained unnamed child tire meshes posed at a 30° Khronos showroom angle) and `Axles`, aligning wheelbases (`X=±0.88, Z=+1.40/-1.26`), applying B&W clearcoat police livery, and building multi-part tire/sidewall/steel-rim/brake-rotor/center-cap pursuit wheels.
- **Street Traffic & Hijacked Cars (`res://modules/vehicle_entry_assist/vehicle_entry_assist_module.gd` v1.1.0):**
  - `_upgrade_traffic_car_visuals()` upgrades 3 of every 4 `IronBayTraffic` vehicles to metallic clearcoat `CarConcept.glb` coupes/sedans with straightened wheels (and upgrades remaining pickups to anisotropic linear filtering + clearcoat); `_build_hijack_vehicle()` mounts `CarConcept.glb` on hijacked drivable street cars.
- **Shader Warmup (`res://modules/shader_warmup/shader_warmup_module.gd`):**
  - Skips any `MeshInstance3D` surface or `MultiMeshInstance3D` with a `null` effective material before creating `ShaderWarmupCluster`.

### 2. Four-Module Gameplay Upgrade Package (`39925de`, `0` Frozen Core Edits, `0` Signal Lambdas)
1. **`res://modules/drift_vectoring/` (`module.json`, `drift_vectoring.gd`, `drift_profiles.json`):**
   - Velocity-vector lateral slip powerslides during `handbrake` / `ui_select` (`Space`) above `5.5 m/s` without killing forward momentum; coordinates `RL`/`RR` `GPUParticles3D` smoke above `8.0 m/s`; interpolates speed/drift chase-camera lag & FOV on `IronBayCameraRig` (yielding to `Q` cockpit & `F10`/`F11` photo/compare); clean `EventBus.player_entered_vehicle` / `player_exited_vehicle` state handoff.
2. **`res://modules/pursuit_tactics/` (`module.json`, `pursuit_tactics.gd`, `pursuit_roles.json`):**
   - Assigns active police units deterministic steering roles by slot (`0`: `interceptor` projecting ahead to district road intersections; `1`: `flanker` angling inward on turns; `2`: `rammer` / brake-checker with 1 pooled `3★+` tactical cruiser, capped at 3 total units). Includes a 12-slot `8.0s` auto-despawning `RigidBody3D` breakable exterior panel pool (`bumper_front`, `hood`, `door_l`, `door_r`, `bumper_rear` at `>= 8200 N·s` impulse) + `repair_vehicle_panels(veh)`.
3. **`res://modules/garage_tuning/` (`module.json`, `garage_tuning.gd`, `garage_upgrades.json`, hotkey `;`):**
   - JSON-backed Stage 0–3 `engine_torque`, `drift_grip_balance`, live `Shift` `nitro_boost`, and `armor_respray` (repairs detached panels + clearcoat respray) persisted via `SaveManager` (`modules.garage_tuning`) and broadcast via `EventBus`, with 2 drive-in Dyno Pads (`[114, 0.05, -24]`, `[24, 0.05, 44]`) and unified vehicle capability flags (`can_drift`, `can_boost`, `can_dive`, `can_fly` via `get_vehicle_capabilities(veh)`).
4. **`res://modules/stunt_loops/` (`module.json`, `stunt_loops.gd`, `stunt_courses.json`, hotkey `'`):**
   - Reuses `MissionRunner`'s `step_id -> next_step_id` + `DataLoader.arr_to_vec3` `zone_id` lookup pattern across 3 PolyTrack-style courses (`downtown_apex_loop`, `harbor_ramp_stunt_run`, `skyline_sprint_trial`), enforcing `x >= -47.0` on every zone, pooled 3D checkpoint gates, airtime split-time bonuses, and `SaveManager` personal bests.

## TASKS (in order)
1. **Recon (read-only):** Run `git status`, `git log --oneline -8`, check `python3 ~/llm-tracker/speedometer.py status`, and ask Richard for playtest feedback on `hero_look_module.gd` (`F6`), B&W cop cruisers, street coupes, and the 4 new gameplay modules (`Space`, `;`, `'`, `K`).
2. **Triage & Build:** Tailor `hero_look_module.gd` (or integrate a rigged `.glb` in `res://assets/models/characters/` if Richard provides/chooses a character target) and build his next chosen expansion (e.g., waterfront boats/submersibles using `can_dive`/`can_boost`).
3. **Close-out:** Run `python3 tools/prelint_iron_bay.py`, `python3 tools/iron_bay_verify.py`, `bash tools/iron_bay_qa_bench.sh`, `bash tools/iron_bay_gate.sh 600`, M4 GPU benches (`expanded` + `interior`), refresh `STATE.md`, commit atomically on `city-blocks`, and notify Richard.

## RULES
- Verify before claiming. Run `prelint_iron_bay.py` + `iron_bay_verify.py` + `iron_bay_qa_bench.sh` + `iron_bay_gate.sh` after changes; atomic commits on `city-blocks`; never push, force, rewrite history, or alter tag `baseline-2026-12-13`.
- Keep `F9` and `--disable-module=<name>` working; NEVER edit frozen core scripts (`EventBus`, `SaveManager`, `ActivityModule`, `ModuleRegistry`, `scripts/`); no inline signal lambdas; respect `x >= -47` and `m01`–`m03`; stay IP-safe.
- Ask Richard before: V-Sync changes, deleting files, editing `project.godot` physics engine, installing anything, or touching anything outside `~/gta-district-sim`.
- Every Terminal block for Richard starts with `cd ~/gta-district-sim` and ends with:
  osascript -e 'display notification "Iron Bay step finished" with title "Terminal" sound name "Glass"'
  say "Terminal complete"
- Keep reports under 200 words, ending with a "Next 3 actions" checklist (and clearly state when all tasks are complete so Richard knows you are ready).
