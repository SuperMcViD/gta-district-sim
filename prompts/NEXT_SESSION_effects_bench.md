# Iron Bay: next session (effects-cost bench)
Written: Sun Dec 13 2026, 4:40 PM CST, by Claude. Nothing committed.
STATUS: DONE (5:20 PM). Built, run (suite 20261213_165318) and reported in NEXT_SESSION_fx_results.md; read that file instead.

## IMPLEMENTED this session
- BenchKit 1.1.0 (modules/bench_kit): --bench-uncapped, --bench-occlusion; CSV adds process_ms, gpu_ms, cpu_render_ms, objects, pipe_comp, cam_x, cam_z; summary adds max/p95/slow25/hitch33/gpu/cpu/physics_engine; prints 10 worst frames.
- tools/iron_bay_bench_suite.sh: gate + 9 GPU runs + PASS/FAIL table + STATE.md refresh. Saves to ~/Desktop/Terminal response/ (singular folder exists, so it is used).
- Fix: modules/visual_fidelity/vfx_vehicle_lights.gd checks is_instance_valid before casting v["node"] (3 spots). Fixed 6,260 SCRIPT ERRORs per run at traffic 0 that froze all vehicle lights.
- Backups: backups/claude_bench_20261213/

## VERIFIED (suite 20261213_162216, Mac mini M4, single runs)
- GPU-bound: gpu_ms about 12.4 avg / 15.9 p99 in every run. Uncapped avg 79-83 FPS.
- Geometry does not move GPU time: no-trees -37% prims, occlusion -12% draws, expanded route half the draws: GPU unchanged.
- Traffic 0 -> 24: physics 1.68 -> 2.20 ms, 1% low 60.1 -> 57.0. Within budget.
- Jolt: physics 1.74 -> 2.30 ms. Keep Godot Physics.
- No frame > 33 ms during recording (max 28.5 ms). VisualFidelity's 270-300 ms slow frames are at startup (look apply).
- Capped (max_fps=60) frame times swing 13-15 / 17-19 ms with equal GPU time: pacing jitter from the limiter, the source of the 1% low of 50.
- vsync_mode stayed 1 after --bench-uncapped, yet FPS exceeded 60: display refresh rate unknown.
- Registry reads module.json; physics DEFAULT = Godot Physics (tested in 4.8).

## UNVERIFIED
- vfx_vehicle_lights fix in the full game (rerun traffic 0; expect script_errors=0).
- Coverage of the interior of the new blocks (expanded route is the outer edge only).

## NEXT ACTION (one job)
Build the effects-cost bench in BenchKit + suite:
1. --bench-fx-off=<name> after the look applies: ssr, ssao, ssil, sdfgi, fog (volumetric), glow, taa, shadows (directional/positional), plus --bench-scale=0.75 (scaling_3d_scale). Read the live Environment/Viewport; restore on exit. One run each, expanded route, uncapped, traffic 8.
2. Log DisplayServer.screen_get_refresh_rate() and the actual vsync mode in the env line.
3. Add an "interior" route through the new blocks (NS_ROAD_XS 184/258, EW_ROAD_ZS -164..206).
4. Suite: capped avg threshold >= 59.5; add traffic-0 rerun to confirm the lights fix.
Guardrails unchanged: no commits without Richard's OK; protected files untouched; patch small and backed up.
