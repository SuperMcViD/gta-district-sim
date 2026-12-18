# Iron Bay Handover (Fresh Session — Post-Dec 20 Reset)
- Repo: ~/gta-district-sim (M4 Mac mini, 16 GB unified memory, target 60 FPS)
- Latest benchmark: /Users/mainfolder/gta-district-sim/benchmarks/20261217_174729
- Cua Driver: 0.73.7 (Accessibility & Screen Recording granted); local Ollama qwen3.5:9b tool loop verified
- Pending quota item: Antigravity RESOURCE_EXHAUSTED resets Dec 20; free-tier API keys blocked on gemini-4-argon
- Next test: Run one timed playtest/scene pass in Godot 4, log fps_avg/fps_p1/physics_usec/draw_calls to user://bench_latest.json, then paste only the tail of godot_headless.log + JSON summary.
- Note: 2 headless material_get_instance_shader_parameters null-material lines are non-blocking dummy-renderer noise until a windowed Metal pass is verified.
- Baseline CSV (bench_20261215_195256.csv): avg=80.58 fps, p1=63.36 fps, max_draw_calls=1668, n=1191
