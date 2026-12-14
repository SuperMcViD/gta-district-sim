You are working in a Godot 4.8 GDScript project (Iron Bay). Task: build a benchmark harness as a NEW module only. Do not edit any existing file.

Context you must inspect first:
- scripts/core/module_registry.gd loads every modules/*/*_module.gd alphabetically; each must extend scripts/core/activity_module.gd. Copy the pattern from an existing small module.
- Find how Photoreal sets the "day" look (Shift+F10 cycle) and how traffic is spawned, and reuse their public functions. If none exist, report that instead of editing them.

Build modules/bench_kit/bench_kit_module.gd (+ module.json using "entry_script"):
1. Do nothing unless "--bench" is in OS.get_cmdline_user_args().
2. When active: set day look, fixed RNG seed 1337, fixed traffic count if exposed, add its own Camera3D and make it current.
3. Fly the camera along a fixed loop over the city roads at 15 m height, 20 m/s, for 5 s warm-up then 60 s recording.
4. Each frame record: frame_ms, fps, Performance.TIME_PHYSICS_PROCESS ms, RENDER_TOTAL_DRAW_CALLS_IN_FRAME, RENDER_TOTAL_PRIMITIVES_IN_FRAME, RENDER_VIDEO_MEM_USED (MB).
5. Write per-frame CSV to user://bench/bench_<timestamp>.csv.
6. Print one line: "BENCH SUMMARY avg_fps=.. low1_fps=.. avg_ms=.. p99_ms=.. draw_calls=.. prims=.. vram_mb=.. physics_ms=.." (1% low = 1000 / 99th-percentile frame_ms). Then quit.

Rules: typed GDScript, null-check every lookup, no new hotkeys, no per-frame tree searches, no edits outside modules/bench_kit/. Do not commit. Finish by listing every file you created.
