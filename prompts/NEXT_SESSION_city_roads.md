# Iron Bay: next session (city layout)
Written: Sun Dec 13 2026, about 6:15 PM CST, by Claude. Nothing committed. Follows NEXT_SESSION_vsync_pacing.md.

## FRAME PACING: PASSED on the Mac (suite 20261213_174247, pacing mode)
- Game default (frame_pacing module active): 75.9% and 74.0% of frames within 1 ms of 16.67 ms (was 11-12%), jitter 1.66-1.73 ms (was 3.7), V-Sync reads 0. FramePacing log lines as designed; 0 script errors.
- Tearing not reported yet; Richard's playtest after the run raised only the road issues below.

## IMPLEMENTED this session (Richard's playtest: hydrants and things in the road, yellow lines through crossings, double roads that end abruptly)
- modules/modern_city 1.10.0 (modern_city_module.gd), road cleanup before streets are dressed:
  - Road ends stop at the outer ring (x -45..339, z -171..213): 14 dead-end stubs trimmed, including the x=0 boulevard.
  - Parallel duplicates merged into staggered junctions at x=110 (3 pairs): loop road z=-105 + grid z=-90, loop z=145 + grid z=132, old cross street z=0 + grid z=-16. West of x=110 the loop roads and z=0 stay (traffic and police routes untouched); east of it the grid roads continue. The dropped strips are paved plazas (9 pieces).
  - All 16 roads share one surface height (top 0.035/0.036) and the beautifier asphalt, so markings now show on the scene roads too.
  - The 30 old full-length yellow stripes are hidden; new double-yellow centre lines stop 5.2 m clear of every crossing (no lines through zebras or stop lines). One-way loop roads get none.
  - Beautifier hydrants in roads moved to the kerb (FireHydrant_00, _04, _06).
  - Ground extended east (x 320..399, mesh and collision) under the x=332 road that sat past the 640 m ground.
  - F9 restores the old layout (checked: roads, heights and hydrants go back and return).
- modules/street_props: one bin/bollard spawn point moved out of the z=145 loop road (64,140 -> 64,136.4).
- modules/nightlife_empire: Neon Dock moved from the middle of the coast road (x=-38) to the sidewalk (x=-29.5); load_state no longer restores saved positions (layout, not progress).
- Backups: backups/claude_roads_20261213/. Temp file logs/claude_layout_src.tgz is safe to delete.

## VERIFIED (cloud: Godot 4.8.stable.official.6b1d9928d, this project's scripts and scenes without assets)
- Headless: 0 script errors; layout dump shows the 16 final roads above, no hydrant/barrier/rock/staff NPC inside a road.
- Top-down renders before/after (GL compatibility under Xvfb, no textures): logs/claude_roads_before_after/. tools/iron_bay_verify.py: VERIFY PASS.

## UNVERIFIED (needs the Mac)
- Look and feel in the real renderer (textures, VisualFidelity materials); traffic and police on the unchanged loop roads; nothing else depended on the trimmed stubs.

## FOUND, NOT CHANGED
- The expansion grid has roads but no buildings: every block east of x=117 and in the north/south rows is empty ground. Only the 30 original buildings exist.
- Cribs (3) and nightlife venues (4) are already purchasable (cribs_module.gd purchase_crib, nightlife_empire purchase_venue) but are markers only: no doors or interiors. The Vault and Iron Room markers sit inside building lots.

## SKYLINE 1.0.0 (built 6:30 PM CST, Richard approved; not committed, not yet seen on the Mac)
- New module modules/skyline (skyline_module.gd, skyline.gdshader, module.json; depends on modern_city). A Great Lakes style downtown across a lake east of the city (land x 700..960, z -420..460): stepped bundled-tube tower with twin masts (410 m), tapered tower with twin masts, slender white tower, glass setback tower with spire, three stone towers with stepped crowns, and fillers that fall off from the core: 51 towers. Original shapes, no names or logos.
- One mesh and one shader for all towers (world-space window grid, lit share follows modern_city's night level squared, so the sunset look shows almost none), one mesh for red mast beacons; no collision, no shadows, meta vfx_kind=skip.
- Adds a 5,200 m lake plane at y=-1 (the void around the island is gone), low seawalls with collision on the east, north and south ground edges (x -45 to the east edge), and raises the current camera's far plane to 1,700 m when lower (camera_rig sets 900 m, so the skyline would not draw).
- module.json settings: enabled, camera_far_min, seawalls. Turn off with --disable-module=skyline.
- VERIFIED (cloud, Godot 4.8 headless and GL compatibility under Xvfb): parses, builds in 2-3 ms, 0 script errors; test renders day/night: logs/claude_skyline/Iron_Bay_skyline_test_render.png. tools/iron_bay_verify.py: VERIFY PASS.
- UNVERIFIED: look in the real Forward+ renderer with Photoreal fog/tonemapping (test renders are flat and pale); bench numbers will shift slightly (skyline draws, camera far 1,700).

## NEXT ACTION (proposed, one job at a time)
1. DONE: skyline (above). Richard: look at it in game, both looks (L key), from the east edge and downtown.
2. DONE Dec 13, 7:05 PM: modules/city_blocks 1.0.0, 48 buildings in the 18 empty blocks; fullscreen bench suite 20261213_185001. See NEXT_SESSION_city_blocks.md.
3. Enterable, purchasable buildings: doors and small interiors for the existing cribs and nightlife venues first, using their purchase code. Large: candidate for a Gemini handoff or its own session.
Guardrails unchanged: no commits without Richard's OK; protected files untouched; patch small and backed up.

Tools to check layout/visuals in the cloud without the Mac: tools/cloud_check/README.md
