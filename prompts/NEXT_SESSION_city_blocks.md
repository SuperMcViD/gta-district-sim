# Iron Bay: next session (city blocks + fullscreen bench)
Written: Sun Dec 13 2026, about 7:05 PM CST, by Claude. Nothing committed. Follows NEXT_SESSION_city_roads.md (NEXT ACTION 2 there is done).

## IMPLEMENTED this session
- New module modules/city_blocks 1.0.0 (city_blocks_module.gd, cb_facade.gdshader, module.json; depends on modern_city). No core file or modern_city edits.
  - Finds blocks from modern_city's final 16 roads (space between two neighbouring N-S roads and two E-W roads that cross the whole gap): 30 blocks, 12 already hold the original buildings and are skipped, 18 empty blocks filled.
  - 4.2 m building line from every road edge (curb, paving, trees, lamps, benches untouched); plazas kept clear.
  - Lots are cut around anything standing there (static colliders +1 m, fixed trigger areas such as mission zones +6 m; moving things ignored). Result: 1 lot cut, at DocksidePickupZone (x 38..52, z -127..-114).
  - Heights rise toward the lake: low-rise 3-8 floors west of x 110 (north and south rows), mid-rise 5-16 in the outer east rows, 9-32 in the east core, Chicago-style podium + setbacks on towers, one hero tower in block x 265..325, z -9..51 (139 m, tallest in the city; previous tallest 94 m).
  - 48 buildings, 91 tiers: 17 glass, 13 concrete ribbon, 18 frame grid. Built in 15-23 ms.
  - Same facade look as modern_city (shader copied with per-building values in vertex data), so each 100 m chunk is one facade mesh and one draw call. Caps, fins, balconies, canopies, LED lines and roof kits come from modern_city's own helpers (_add_cap, _add_fins, _add_balconies, _add_roof_kit, _st, _commit_chunks) and share its materials and night glow.
  - Everything sits under modern_city's root and collider body: F9 (old look) hides the new buildings and their collision too. Rebuilds if modern_city rebuilds for a new world.
  - Settings: enabled, height_scale (0.5..1.5), seed. Off: --disable-module=city_blocks.
- tools/iron_bay_bench_suite.sh: new mode fullscreen (gate + 6 runs, about 10 min) and a window column in the pacing table. Engine flags per run (ENGINE_ARGS, --fullscreen). Backup: backups/claude_cityblocks_20261213/.
- tools/run_fullscreen_bench.command: double-click in Finder to run the fullscreen suite (opens Terminal).
- tools/cloud_check: occupancy_dump.gd (what stands in each block), city_blocks_shot.gd (perspective renders). README updated.

## VERIFIED
- Cloud (Godot 4.8.stable 6b1d9928d, headless + GL compatibility under Xvfb): 0 script errors; occupancy dump: no building inside a road + 3.7 m sidewalk, a plaza, a static collider or another lot; ground top y=0 under all blocks. --disable-module=city_blocks and =modern_city both run clean. tools/iron_bay_verify.py: VERIFY PASS (25 modules, cloud and Mac copies).
- Test renders (flat, no textures): logs/claude_city_blocks/cb_*.png (aerial day/dusk, street views on x=184, x=258, z=58, west rows).
- Mac, suite 20261213_185001 (mode fullscreen): 5 of 6 PASS, 0 script errors in all runs.

## RESULTS (suite 20261213_185001, Mac mini M4, 1920x1080 120 Hz display, single runs)
| run | avg | 1% low | P99 ms | onTgt% | jitter ms | GPU ms | draws |
|---|---|---|---|---|---|---|---|
| cap_win_default (windowed, V-Sync off via FramePacing) | 60.00 | 55.0 | 18.2 | 78.1 | 1.57 | 12.30 | 1,354 |
| cap_fs_default (fullscreen) * | 60.00 | 51.0 | 19.6 | 59.7 | 2.14 | 12.23 | 1,280 |
| cap_fs_default_end (fullscreen, clean repeat) | 60.00 | 50.4 | 19.8 | 53.9 | 2.44 | 12.16 | 1,279 |
| cap_fs_vsync1 (fullscreen, V-Sync on) | 56.06 FAIL | 49.6 | 20.2 | 57.0 | 4.61 | 12.34 | 1,271 |
| int_uncapped_t8 (windowed, through new blocks) | 78.41 | 57.5 | 17.4 | - | - | 12.34 | 694 |
| int_fs_uncapped_t8 (fullscreen) | 81.34 | 58.5 | 17.1 | - | - | 12.12 | 693 |
\* Claude took a screenshot during this run and macOS briefly showed the desktop Space; the clean repeat agrees with it.

What this answers:
1. Frame pacing fix in fullscreen: holds 60 FPS but paces worse than windowed: 54-60% of frames on target (windowed 78%), jitter 2.1-2.4 ms (windowed 1.6), 1% low right at the 50 FPS line. GPU time and pixel count are the same (VisualFidelity renders 1536x864 fullscreen vs 1632x814 windowed), so the difference is presentation: fullscreen on macOS likely goes straight to the display, skipping the compositor.
2. V-Sync on in fullscreen paces far better than V-Sync on windowed (57% vs 10% on target in the earlier pacing suite), about the same as V-Sync off in fullscreen. The run failed only because of a 3.66 s stall at 4.9 s: the pipeline count jumped 642 -> 1,055 (shader compile), not V-Sync itself. Single run: inconclusive.
3. Tearing: not measured (the bench cannot see it). Fullscreen V-Sync off is where it would show.
4. Cost of skyline + city_blocks: windowed capped baseline still passes and paces as well as before (78.1% vs 75.9/74.0%; 1% low 55.0); draws 1,354 vs 1,275 (+79). Interior route through the new blocks: 78.4 FPS windowed (78.75 before; render scale differed), 81.3 fullscreen, GPU about 12.1-12.3 ms.
5. First sight of new content compiles shaders: windowed interior run had hitches up to 340 ms at z 190..132 on x=184 (pipelines 546 -> 1,007); the later fullscreen interior run had none (Godot's shader cache). Expect one hitchy first drive after each update.

## UNVERIFIED (needs the Mac / Richard)
- Look of the new blocks in the real Forward+ renderer with textures, Photoreal fog and both looks (L key); playtest that cars, police and peds behave around them.
- Tearing in fullscreen with V-Sync off.

## NEXT ACTION (proposed, one job at a time)
1. Richard: play in fullscreen for a few minutes, drive the east blocks (x 184..332) and look for tearing; tell Claude yes/no.
2. If tearing shows (or to settle point 2 above): small frame_pacing change so V-Sync stays ON in fullscreen and OFF only when windowed (module.json option, no core edits), then rerun bash ~/gta-district-sim/tools/iron_bay_bench_suite.sh fullscreen. Needs Richard's OK.
3. Enterable, purchasable buildings (was NEXT ACTION 3 in NEXT_SESSION_city_roads.md): doors and small interiors for the cribs and nightlife venues first, using their purchase code. Large: Gemini handoff or its own session.
Later: shader pre-warm for the first-drive hitches; find the fixed 7-8 ms of GPU time (NEXT_SESSION_fx_results.md).
Guardrails unchanged: no commits without Richard's OK; protected files untouched; patch small and backed up.
