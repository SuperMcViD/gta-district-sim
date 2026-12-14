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

## NEXT BENCHMARKS TO RUN (hands-off on Mac)
1. **Fullscreen suite (~10 min)** — compares `shader_warmup` + `UltraGfx` polling + `PhysicalSky` against baseline suite `20261213_185001`:
   `bash tools/iron_bay_bench_suite.sh fullscreen`
2. **Core + Jolt physics A/B (~17 min)** — checks expanded route FPS, traffic scaling (`0/8/16/24`), occlusion culling, and Jolt 3D physics (relevant to collision jitter):
   `bash tools/iron_bay_bench_suite.sh core`
3. **Optional FX cost suite (~24 min)** — isolates GPU ms per post-process effect to hunt the fixed 7–8 ms GPU baseline:
   `bash tools/iron_bay_bench_suite.sh fx`

## NEXT ACTIONS (after benchmarks)
1. Compare new `fullscreen` suite vs `20261213_185001` (verify `cap_fs_vsync1` 3.66 s stall and `int_uncapped_t8` 147–340 ms hitches are gone, and check `PhysicalSky` GPU cost).
2. Investigate vehicle collision jitter / Jolt Physics 3D A/B from `core` suite (`exp_uncapped_t8_jolt`).
3. Enterable, purchasable buildings (cribs + nightlife venues first).
