# Iron Bay: next session (effects-cost results)
Written: Sun Dec 13 2026, about 5:00 PM CST, by Claude. Nothing committed. Follows NEXT_SESSION_effects_bench.md.

## IMPLEMENTED this session
- BenchKit 1.2.0 (modules/bench_kit): --bench-fx-off=<list> (ssr, ssao, ssil, sdfgi, fog = volumetric, glow, taa, shadows_dir, shadows_pos; also shadows, all, none) and --bench-scale=<0.25..2.0>.
  - Applied once the 5 s warm-up ends (after the look applies) to the live Environment (camera, else World3D), the root Viewport (use_taa, positional_shadow_atlas_size = 0, scaling_3d_scale) and every DirectionalLight3D (shadow_enabled; later lights caught via node_added).
  - Held off every frame from cached objects (no tree search); each switch-back is counted as fx_reasserts. 2 s settle with the camera parked, so fx runs record the same path as the control. Restored before quit.
  - "none" runs the same path with nothing off (control). Runs without these flags behave exactly as 1.1.0.
- Env display line: refresh_hz, vsync project/before/after_set/actual, screen, screen_scale, window, render_px, scaling mode/scale, taa, msaa_3d, screen AA, driver, method. Env fx line: fx_was_on, live env, pos_shadow_lights, dir_lights, atlas.
- Summary adds fx_off, fx_was_on, fx_reasserts, scale, render_px, refresh_hz, vsync. CSV columns unchanged.
- --bench-route=interior: NS roads x=184 and x=258 between z=-164 and 206, 888 m (44.4 s lap; suite records 45 s).
- tools/iron_bay_bench_suite.sh modes core | fx | all. Capped runs pass at avg >= 59.5. Any SCRIPT ERROR fails a run (new err column). Lights-fix line from exp_uncapped_t0. Display line. Effects-cost table: GPU ms saved vs the mean of fx_control and fx_control_end; their difference is the noise floor; effects that were already off are marked "nothing measured".
- Backups (1.1.0 versions): backups/claude_fxbench_20261213/

## VERIFIED (cloud, Godot 4.8.stable.official.6b1d9928d Linux headless: same build as the Mac)
- bench_kit_module.gd parses clean (--check-only).
- Test scene (WorldEnvironment, shadowed sun, shadowed omni): fx-off=all + scale 0.75 switched everything off; fx_was_on reported ssil:0 correctly; a re-enabled SSR and a sun added mid-recording were caught (fx_reasserts=2); all values restored at exit. none, no-flag and unknown-name paths behave.
- Loop lengths: baseline 740 m, expanded 1,480 m, interior 888 m.
- Suite: bash -n and ShellCheck clean. Dry run with a stand-in Godot (fake numbers, logic only): core 10 runs, fx 14, all 22, no duplicates; capped 59.8 FPS passes; both tables render.

## UNVERIFIED (needs the Mac)
- Every GPU number. Whether the day look has ssil, sdfgi and volumetric fog on at all (fx_was_on will say).
- Whether the bench scene has any shadowed positional lights (pos_shadow_lights on the env fx line).
- Lights fix in the full game (fx mode reruns traffic 0; expect 0 script errors).
- Real refresh rate and V-Sync state of the Mac's display.

## NEXT ACTION (one job)
On the Mac, close the Godot editor and run: bash ~/gta-district-sim/tools/iron_bay_bench_suite.sh fx  (about 24 min; ends with a notification and the Glass sound).
Send Claude the numbered report from Desktop/Terminal response. Claude then ranks effects by GPU ms saved and proposes which to trim for a steady 60 FPS cap.
Guardrails unchanged: no commits without Richard's OK; protected files untouched; patch small and backed up.

## RESULTS (suite 20261213_165318, fx mode, Mac mini M4, single runs; added 5:20 PM CST)
- 14 of 14 PASS. Lights fix CONFIRMED: traffic 0 run has 0 script errors.
- Interior route: 78.75 avg FPS, 1% low 61.4, max 17.4 ms.
- Control GPU 12.49 ms (79.1 FPS). Noise floor 0.04 ms GPU; 1% low varies about 3 FPS between the two controls.
- GPU saved, one effect at a time: SSAO 0.32, TAA 0.22, SSIL 0.22, glow 0.21, SSR 0.09 ms (sum about 1.06, not tested together). Directional shadows 0.02 (noise) although draws fell 47% and prims 60%. Volumetric fog, SDFGI and positional shadows were already off in the day look: not measured.
- Scale 0.85 to 0.75 (22% fewer pixels): 1.07 ms saved (8.6%); VisualFidelity pushed the scale back 10 times during recording. Roughly 40% of GPU time scales with pixels; about 7-8 ms responds to none of resolution, geometry, shadows or post effects.
- Live viewport: FSR 1 (mode 1) at 0.85, 3D render 1632x814 in a 1920x958 window. Display 120 Hz.
- V-Sync: BenchKit set 0, read back 1 by recording start; the only other setter is systems/graphics/graphics_quality_manager.gd:161. Uncapped frame times are continuous (no 8.3/16.7 ms clustering), so it did not limit these runs.

## NEXT ACTION (built Dec 13, 5:35 PM: see NEXT_SESSION_vsync_pacing.md)
Capped pacing A/B: add --bench-vsync=<0|1> to BenchKit; run the baseline route capped at 60 with V-Sync off vs on (120 Hz display). Later: find the fixed 7-8 ms (sky radiance updates, reflection probes, UI canvas, ocean shader).

## ALSO DONE (5:30 PM)
- tools/write_state.py adds a "Last bench suite" section from the newest logs/bench_suite_*.txt; the suite now writes that file before STEP 4. Backfilled logs/bench_suite_20261213_165318.txt. STATE.md shows it after the next write_state.py run on the Mac.
- Addendum added to docs/HANDOFF_v2.5_2026-12-13.md; Drive "CLAUDE CONTEXT MASTER" doc updated with a Dec 13 entry.
- Stray tools/__pycache__ from a syntax check moved to backups/claude_state_20261213/_to_delete/ (safe to delete).
