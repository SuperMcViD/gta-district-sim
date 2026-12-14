# Iron Bay: next session (60 FPS frame pacing)
Written: Sun Dec 13 2026, about 5:35 PM CST, by Claude. Nothing committed. Follows NEXT_SESSION_fx_results.md.

## IMPLEMENTED this session
- BenchKit 1.3.0 (modules/bench_kit):
  - --bench-vsync=<0..3> (0 off, 1 on, 2 adaptive, 3 mailbox). Set at bench start and held every frame (one read per frame, a set only when it differs), because systems/graphics/graphics_quality_manager.gd:161 turns V-Sync on after the bench starts. Re-sets during recording are counted (vsync_reasserts). If a set never takes, or it is changed back 20 times, BenchKit stops holding and reports vsync_stuck=true.
  - Pacing numbers in BENCH SUMMARY: target_ms (1000/max_fps), sd_ms (frame-time std dev), jitter_ms (mean change between consecutive frames), on_target_pct (frames within 1 ms of target), vsync_req, vsync_reasserts, vsync_stuck. Env display line adds vsync_req, vsync_hold, re-sets before recording, max_fps, target_ms.
  - Runs without --bench-vsync behave as 1.2.0.
- tools/iron_bay_bench_suite.sh mode pacing (about 10 min): base_capped_t8 settings (baseline route, traffic 8, project cap 60) with game-default V-Sync, then --bench-vsync=0, 1, 2, 3, then game default again (noise). STEP 3c pacing table and "Most frames on target" line; copied to logs/bench_suite_<STAMP>.txt for STATE.md. Mode all now includes it (28 runs, about 46 min).
- Backups (1.2.0 versions): backups/claude_pacing_20261213/

## VERIFIED (cloud, Godot 4.8.stable.official.6b1d9928d Linux headless)
- bench_kit_module.gd parses clean. Test scene: --bench-vsync=0 on the headless display (which cannot change V-Sync) stops holding with vsync_stuck=true; --bench-vsync=1 holds; capped 60 gives target_ms=16.67 and on_target_pct about 99-100; uncapped reports target -1 and on_target -1.
- Suite: bash -n and ShellCheck clean; dry run with a stand-in Godot (fake numbers): pacing 6 runs, all 28, no duplicates, STEP 3c table renders.

## UNVERIFIED (needs the Mac)
- Whether V-Sync off, adaptive or mailbox improve pacing at 60 FPS on the 120 Hz display. Whether Metal accepts modes 2 and 3 (vsAct column shows what the driver reports).
- How often graphics_quality_manager.gd changes V-Sync back (vsync_reasserts; expected once, before recording).

## NEXT ACTION (one job)
On the Mac, close the Godot editor and run: bash ~/gta-district-sim/tools/iron_bay_bench_suite.sh pacing  (about 10 min; ends with a notification and the Glass sound). Send Claude the numbered report. If one V-Sync mode clearly paces better than the default (beyond the gap between the two default runs), the fix is a small change to graphics_quality_manager.gd:161, which needs Richard's OK first.
Guardrails unchanged: no commits without Richard's OK; protected files untouched; patch small and backed up.

## RESULTS (suite 20261213_172654, pacing mode, Mac mini M4, 120 Hz display, single runs; added 5:45 PM CST)
- V-Sync is the cause. Game default (V-Sync on) frame times split into two groups, 13-15 ms and 17-19 ms; 34.5% of frames take over 18 ms while their GPU time (12.7 ms) is no higher than the rest. Only 11-12% of frames land within 1 ms of 16.67 ms (two default runs: 11.2% and 12.3%).
- V-Sync off (--bench-vsync=0) with the same 60 FPS cap: 73.1% of frames on target, jitter 1.71 ms vs 3.7, std dev 0.98 ms vs 2.0, 3.9% of frames over 18 ms, 1% low 51.8 vs 49.8-50.0, P99 19.3 ms vs 20.0. It is the only run that passed without the default runs' borderline 1% low.
- Adaptive (2) and mailbox (3) are reported as set by Metal but pace like V-Sync on (13.2% and 13.8% on target).
- graphics_quality_manager.gd turned V-Sync back on once before recording (vsync_reasserts_before_rec=1); no changes during recording.
- Not checked: screen tearing with V-Sync off. Watch for it in play, mainly in fullscreen and on the Windows laptop.

## PROPOSED FIX (Richard approved 5:39 PM; built, see FRAME_PACING below)
Add a small module, modules/frame_pacing (no core file edits): when the game runs with a frame cap (Engine.max_fps > 0) on macOS, set V-Sync off after startup and again whenever EventBus emits graphics_quality_changed (graphics_quality_manager.gd:161 turns it on in apply()). module.json options: enabled, platforms (default macOS only, since Windows is untested), vsync_mode when capped (default 0).
Acceptance test: bash ~/gta-district-sim/tools/iron_bay_bench_suite.sh pacing; cap_vsync_default should then match cap_vsync0 (about 70% on target, jitter under 2 ms). Then playtest for tearing.
After that: find the fixed 7-8 ms of GPU time from NEXT_SESSION_fx_results.md.

## FRAME_PACING 1.0.0 (built 5:45 PM CST, not committed)
- New module modules/frame_pacing (module.json + frame_pacing_module.gd). No core file edits, no input actions. While Engine.max_fps > 0 on a platform in settings.platforms (default macOS only), it sets V-Sync to settings.vsync_mode_when_capped (default 0) at startup and checks every settings.check_interval_sec (0.5 s); when graphics_quality_manager.gd apply() turns V-Sync on (startup, F4), it sets it back and logs "FramePacing ...: another script set V-Sync to 1; set back to 0". Stops itself after 8 changes in 10 s. Leaves uncapped play (max_fps 0) alone. Inert in headless runs and when BenchKit gets --bench-vsync. Off switches: "enabled": false in its module.json settings, or --disable-module=frame_pacing.
- tools/iron_bay_bench_suite.sh now copies FramePacing log lines into the report. Backup: backups/claude_framepacing_20261213/.
- VERIFIED: parses clean on Godot 4.8.stable (6b1d9928d); ModuleRegistry loads it (headless: "inactive (headless run)"); the stop path works when V-Sync cannot change; tools/iron_bay_verify.py: VERIFY PASS, 23 modules.
- UNVERIFIED: the active path on the Mac (the cloud test display could not change V-Sync), tearing.

## NEXT ACTION (DONE 6:00 PM: pacing PASSED, see NEXT_SESSION_city_roads.md)
On the Mac, close the Godot editor and run: bash ~/gta-district-sim/tools/iron_bay_bench_suite.sh pacing  (about 10 min).
Pass: cap_vsync_default and cap_vsync_default_end show vsAct 0 and about 70% on target with jitter under 2 ms (like cap_vsync0 before), and the report shows a "FramePacing ... V-Sync 1 -> 0" line. cap_vsync1 stays the V-Sync-on reference.
Then play for a few minutes, windowed and fullscreen, and look for tearing. If tearing shows, set "vsync_mode_when_capped" back to 1 in modules/frame_pacing/module.json (or disable the module) and tell Claude.
After that: find the fixed 7-8 ms of GPU time (NEXT_SESSION_fx_results.md).
