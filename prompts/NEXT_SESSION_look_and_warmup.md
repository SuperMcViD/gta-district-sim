# Iron Bay: next session (shader warmup + look polish)
Written: Sun Dec 13 2026, ~8:15 PM CST, by Antigravity on branch `city-blocks`.

## IMPLEMENTED & COMMITTED (`city-blocks`)
- `dfd010f` `modules/ultra_gfx/ultra_gfx_module.gd`: replaced fixed 2.8 s startup timer with prerequisite polling (`visual_fidelity`, `photoreal`, `modern_city`, `city_blocks`, `skyline`), preventing mid-run pipeline stalls.
- `ac66b2c` `modules/shader_warmup/` (`shader_warmup 1.0.0`): startup Metal PSO warm-up over 4 frames (inert headless; supports `--disable-module=shader_warmup`). Smoke-tested: warmed 96 mesh/mat combos (10 custom shaders) in 67–108 ms once cached.
- `b24c6fb` + final polish `modules/photoreal/pr_looks.gd` & `photoreal_module.gd`:
  - Switched `day` from `canary_wharf_2k.hdr` (which put a bright London skyscraper + crane into the sky and washed out daylight) to coastal `PhysicalSkyMaterial`.
  - Lifted `sunset` minimum sun elevation (`4° -> 12°`), enabled dusk street lamps, tightened exposure calibration bounds (`0.78..1.35` day/sunset, `0.50..1.45` night).
  - Added non-invasive `-- --lookspots=<dir>` deterministic Metal screenshot capture mode.
- `69745b9` `modules/modern_city/modern_city_module.gd`, `mc_facade.gdshader`, `cb_facade.gdshader`, `vfx_wet_asphalt.gdshader`:
  - Synced `modern_city` (and downstream `city_blocks` + `skyline`) `night_glow` to Photoreal's active look (`day=0.0`, `sunset=0.38`, `night=1.0`), with F10 / `--disable-module=photoreal` fallback to `L`.
  - Reduced curtain-wall glass metallic (`0.82 -> 0.28`) and roughness floor (`0.05 -> 0.12`), added storefront transoms & interior blind modulation, eliminated daytime white-box storefronts and sunset grazing glare streaks.
  - Lifted dusk wet-asphalt damp multiplier (`0.52 -> 0.68`) and `puddle_tint`.
- `44cbf02` `modules/mission_flow/mission_flow_module.gd`: tamed the east-side `160 m` additive `MissionBeacon/LightPillar` (`intensity 2.4`) down to a `42 m` tinted marker (`intensity 0.85`).

## VERIFIED
- 300-frame headless gate (`tools/iron_bay_gate.sh`): PASS (`SCRIPT ERROR: 0 | Parse Error: 0`) after every change.
- `tools/iron_bay_verify.py`: PASS (26 modules, 16 active glTF models <= 100k tris, display + 8 audio buses).
- `--disable-module` verified for `shader_warmup`, `photoreal`, `city_blocks`, and `mission_flow`.
- Real Metal GPU before/after renders verified in `logs/look_before/` vs `logs/look_after/`.

## VERIFIED BENCHMARK RESULTS (Dec 13, 2026 on `fd854c2`)
- **Fullscreen suite `20261213_201523`**: **6 / 6 PASS** (`0` script errors, **`0` hitches** across all 6 runs; baseline `20261213_185001` was 5 / 6 with 16 hitches).
  - `int_uncapped_t8`: `79.70 FPS`, 1% low `59.95`, `max_ms 17.62 ms` (down from `339.64 ms`, `11` hitches; mid-run `pipe_comp_delta = 5`).
  - `cap_fs_vsync1`: PASS `60.00 FPS`, `max_ms 20.07 ms` (down from `3,659.19 ms` stall).
  - Frame pacing: `cap_fs_default` `74.3%` / `cap_fs_default_end` `74.1%` on-target (`1.68–1.71 ms` jitter, 1% low `53.87 / 52.71`) vs `cap_fs_vsync1` `6.1%` on-target (`3.62 ms` jitter) — confirms keeping V-Sync OFF.
- **Core + Jolt suite `20261213_202233`**: **10 / 10 PASS** (`0` script errors, `0` hitches on all default/traffic/Jolt/interior runs).
  - `base_uncapped_t8`: `82.30 FPS` (1% low `62.70`, `max_ms 17.12 ms`).
  - Traffic scaling (`0 / 8 / 16 / 24`): `81.26 / 79.79 / 79.32 / 80.08 FPS` (`physics 1.51–2.21 ms <= 3.0 ms`).
  - `exp_uncapped_t8_jolt` (Jolt Physics 3D): PASS, `79.48 FPS`, 1% low `61.60`, `p99 16.23 ms`, `physics 1.803 ms`, `0` hitches, `0` script errors — viable drop-in candidate for vehicle collision jitter.
  - `int_uncapped_t8`: `79.94 FPS`, 1% low `60.99`, `max_ms 17.63 ms`, `0` hitches.

## NEXT ACTIONS
1. Optional playtest of **Jolt Physics 3D** (`physics/3d/physics_engine="Jolt Physics"`) to confirm whether it eliminates vehicle collision jitter, before committing it to `project.godot`.
2. Optional `fx` benchmark suite (`bash tools/iron_bay_bench_suite.sh fx`, ~24 min) if you want to hunt the ~`12 ms` GPU baseline.
3. **Enterable, purchasable buildings** (doors and small interiors for existing cribs and nightlife venues first, using their purchase code).
