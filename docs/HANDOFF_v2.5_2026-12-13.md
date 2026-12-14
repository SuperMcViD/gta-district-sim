# Iron Bay — Session Checkpoint & Resume Handoff (v2.5)

- **Date:** December 13, 2026, 14:04 CST
- **Project:** `/Users/mainfolder/gta-district-sim` (`main`)
- **Engine:** Godot 4.8.stable.official (`6b1d9928d`), Forward+ Metal 4.0 (Apple M4)
- **Active Modules:** 21/21 verified (`python3 tools/iron_bay_verify.py` -> `VERIFY PASS`)
- **Latest Live Run:** `Clean: zero errors.` (auto-logged to `~/Desktop/Terminal responses/`), confirmed `Arsenal v1.3`, `CutsceneBridge v1.0.0`, and `PoliceV2 Q2.0` (`pool=2 officers=4`, live `player BUSTED`).

---

## Completed This Session (All Committed on `main`)
1. **`934ae22` — SurfaceTool & Headless Audio Cleanup**
   - Unified `_add_st_box()` in `scripts/world/iron_bay_beautifier.gd` to emit via `_st_vert()` (eliminated all 648 `SurfaceTool` `ARRAY_FORMAT_*` errors on the 42 m Waterfront Port Gantry).
   - Added `_exit_tree()` audio teardown + headless guard in `systems/traffic/traffic_car.gd` (eliminated `2 resources still in use at exit` / 18 leaked `engine.ogg` ObjectDB instances).
2. **`973e64c` — `cutscene_bridge` v1.0.0 Module**
   - Self-contained module under `modules/cutscene_bridge/` (`module.json`, `data/cutscenes.json`, `cutscene_overlay.gd`, `cutscene_stage.gd`, `cutscene_bridge_module.gd`).
   - Procedural 3D staging (`arsenal` / `crate_drop`, `pink_slip_sprint` / `keys_on_the_hood`), Godot 4.8 `Tween.tween_await()`, `reset_physics_interpolation()`, `0.25s` settle-beat control lock, `-14.0 dB` ambience ducking, guarded `EventBus` & `SaveManager` hooks, non-blocking optional intro video.
3. **`0fbc48b` — Desktop Sequential Terminal Response Logger**
   - Created `tools/next_terminal_log.sh` and wired it into `run_iron_bay.sh` and `tools/iron_bay_bench.sh`.
   - Automatically saves numbered logs (`001_...txt`, `002_...txt`, `003_...txt`...) into `~/Desktop/Terminal responses/` so the highest number is always the newest.
4. **`78522a6` — Arsenal v1.3 + PoliceV2 Q2.0 Active Officers & Arrest Loop**
   - **Arsenal v1.3 (`modules/arsenal/`):** Dynamic 4-bar blooming reticle, smooth ADS FOV zoom (`V`), recoil kick + recovery, 3rd-person hero aim-facing, `2.0x` headshot crits + white/crimson-gold `X` hitmarkers, layered procedural firearm audio on `Weapons` bus, live reload progress bar, `add_ammo_bonus()` pickup hook.
   - **PoliceV2 Q2.0 (`modules/police_v2/`):** `pv2_officer.gd` uniformed Iron Bay PD officers (up to 4 pooled, 1 per cruiser at 1★, 2 at 2★+) that step out of cruisers on tactical stop, shout warnings, advance/strafe/fire tracer bursts, take damage + headshots + collapse, re-board if the player flees, and fill an `ARREST IN PROGRESS` meter up close (`BUSTED` / `WASTED` with `-$250` fine, wanted clear, and clean downtown respawn). `F7` fallback to `pursuit_director v1.7` and `--copcheck`/`--copdrive-only` guards remain intact.

---

## Suggested Next Steps When Resuming
1. **Combat & Police Polish (Optional Tuning):** Gather Richard's live playtest feedback on Arsenal v1.3 recoil/damage feel and PoliceV2 Q2.0 officer accuracy, dismount distance, arrest timer (`2.2s`), or cover-seeking behavior.
2. **Industrial Waterfront Cargo Delivery Loop (#71–#75):** Data-driven mission with route choice (arterial vs container yard shortcut), GPS/beacon guidance, and cash payout.
3. **Rigged 3D Hero Character (#61–#65):** Wire a CC0 rigged humanoid `.glb` into `assets/models/characters/` with `AnimationTree` + `BoneAttachment3D` weapon mount.
4. **Windows 11 Export Test (#98):** Build & verify `LAPTOP` preset 60 FPS on HP Pavilion (8 GB RAM, GTX 1660 Ti Max-Q); include `*.ogv,*.webm` in `export_presets.cfg` if bundling an intro video.

---

## Addendum: Performance Bench (Dec 13, 2026, 17:30 CST, Claude; NOT committed)
- **Uncommitted work:** `modules/bench_kit/` (BenchKit 1.2.0, new), `tools/iron_bay_bench_suite.sh` (new, modes `core|fx|all`), `tools/write_state.py` (adds "Last bench suite" to STATE.md), and the `is_instance_valid` fix in `modules/visual_fidelity/vfx_vehicle_lights.gd`. Pre-edit copies: `backups/claude_bench_20261213/`, `backups/claude_fxbench_20261213/`, `backups/claude_state_20261213/`.
- **Results (suite `20261213_165318`, fx mode, Mac mini M4):** 14/14 PASS. GPU-bound at about 12.5 ms per frame (79 FPS uncapped). Turning post effects off one at a time saves at most 0.32 ms each (SSAO; about 1.06 ms in total); render scale 0.85 to 0.75 saves 1.07 ms; about 7-8 ms of GPU time responds to none of resolution, geometry, shadows or post effects. Lights fix confirmed: 0 script errors at traffic 0.
- **Details and next action:** `prompts/NEXT_SESSION_fx_results.md`. Proposed next: a capped 60 FPS pacing A/B (`--bench-vsync`), because the display runs at 120 Hz and `systems/graphics/graphics_quality_manager.gd:161` turns V-Sync on.
- **Frame pacing (suite `20261213_172654`, 17:45 CST):** the 60 FPS cap stutters because V-Sync is on with a 120 Hz display: frame times alternate 13-15 ms and 17-19 ms (11% of frames on target). V-Sync off with the same cap: 73% on target, jitter 1.7 ms vs 3.7 ms, 1% low 51.8. Proposed fix (needs Richard's OK): a small `modules/frame_pacing` module that turns V-Sync off when capped on macOS. Details: `prompts/NEXT_SESSION_vsync_pacing.md`.
- **Frame pacing fix built (17:45 CST, Richard approved):** new `modules/frame_pacing` (1.0.0) turns V-Sync off while the game is capped on macOS and sets it back after `graphics_quality_manager.gd` turns it on. Not yet checked on the Mac: run `tools/iron_bay_bench_suite.sh pacing`, then playtest for tearing. See `prompts/NEXT_SESSION_vsync_pacing.md`.
- **Frame pacing PASSED on the Mac (18:00 CST):** game default now 74-76% of frames on target (was 11-12%).
- **Road layout fixed (18:15 CST, not committed):** `modules/modern_city` 1.10.0 trims dead-end road stubs, merges the three side-by-side road pairs into staggered junctions at x=110 with paved plazas, replaces yellow lines that ran through crossings, moves hydrants out of roads and extends the ground under the east road; plus small fixes in `street_props` and `nightlife_empire` (Neon Dock was in the coast road). Before/after renders: `logs/claude_roads_before_after/`. Next: skyline, buildings for the empty expansion blocks, enterable/purchasable interiors. See `prompts/NEXT_SESSION_city_roads.md`.
