# Iron Bay STATE (generated 2026-12-13 21:28 by tools/write_state.py: do not edit by hand)

## Engine and settings

- Godot: 4.8.stable.official.6b1d9928d
- Git: commit 80e5c92, 0 changed paths
- application/run/main_scene: "res://scenes/main/vertical_slice_world.tscn"
- application/config/features: PackedStringArray("4.8", "Forward Plus")
- application/run/max_fps: 60
- physics/3d/physics_engine: DEFAULT (unset: Godot Physics for this project)
- physics/common/physics_ticks_per_second: unset
- physics/common/physics_interpolation: true
- display/window/size/viewport_width: 1920
- display/window/size/viewport_height: 1080
- display/window/stretch/mode: "canvas_items"
- rendering/anti_aliasing/quality/use_taa: true
- rendering/scaling_3d/mode: unset
- rendering/lights_and_shadows/directional_shadow/size: 2048
- Autoloads: EventBus, SaveManager, ModuleRegistry

## Modules (ModuleRegistry reads module.json and sorts by dependencies)

| Module | module.json version | code VERSION | entry key | module.json | script |
| --- | --- | --- | --- | --- | --- |
| arsenal | 1.4.0 | 1.4 | entry_script | yes | arsenal_module.gd |
| bay_sports | 1.0.0 | 1.0.0 | entry_script | yes | bay_sports_module.gd |
| bench_kit | 1.3.0 | - | entry_script | yes | bench_kit_module.gd |
| building_interiors | 1.0.0 | 1.0.0 | entry_script | yes | building_interiors_module.gd |
| city_blocks | 1.0.0 | 1.0.0 | entry_script | yes | city_blocks_module.gd |
| coastal_stunts | 1.0.0 | - | entry_script | yes | coastal_stunts_module.gd |
| cribs | 1.0.0 | - | entry_script | yes | cribs_module.gd |
| cutscene_bridge | 1.0.0 | 1.0.0 | entry_script | yes | cutscene_bridge_module.gd |
| driving_juice | 1.0.0 | - | entry_script | yes | driving_juice_module.gd |
| first_person | 1.0.0 | 1.0.0 | entry_script | yes | first_person_module.gd |
| frame_pacing | 1.0.0 | 1.0.0 | entry_script | yes | frame_pacing_module.gd |
| gamepad_bridge | 1.0.0 | - | entry_script | yes | gamepad_bridge_module.gd |
| hero_look | 1.1 | 1.1 | entry_script | yes | hero_look_module.gd |
| intro_video | 1.0.0 | 1.0.0 | entry_script | yes | intro_video_module.gd |
| mission_flow | 1.0.0 | - | entry_script | yes | mission_flow_module.gd |
| modern_city | 1.11.0 | v1.11 | entry_script | yes | modern_city_module.gd |
| nightlife_crew | 1.0.0 | - | entry_script | yes | nightlife_crew_module.gd |
| nightlife_empire | 1.0.0 | - | entry_script | yes | nightlife_empire_module.gd |
| photoreal | 0.1.1 | P0.1 | entry_script | yes | photoreal_module.gd |
| police_v2 | Q2.0 | Q2.0 | entry_script | yes | police_v2_module.gd |
| pursuit_director | 1.0.0 | 1.7 | entry_script | yes | pursuit_director_module.gd |
| sandbox_scalability | 1.0.0 | - | entry_script | yes | sandbox_scalability_module.gd |
| shader_warmup | 1.0.0 | 1.0.0 | entry_script | yes | shader_warmup_module.gd |
| skyline | 1.0.0 | 1.0.0 | entry_script | yes | skyline_module.gd |
| street_missions | 1.0.0 | 1.0.0 | entry_script | yes | street_missions_module.gd |
| street_props | 1.0.0 | - | entry_script | yes | street_props_module.gd |
| test_run_kit | 1.0.0 | - | entry_script | yes | test_run_kit_module.gd |
| ultra_gfx | 1.1 | 1.1 | entry_script | yes | ultra_gfx_module.gd |
| vehicle_entry_assist | 1.0.0 | - | entry_script | yes | vehicle_entry_assist_module.gd |
| visual_fidelity | 1.8.0 | - | entry_script | yes | visual_fidelity_module.gd |

## Keys used in more than one place (check for collisions)

- 1: modules/arsenal/arsenal_module.gd, modules/visual_fidelity/demo/vfx_showcase.gd
- B: building_interiors/module.json:building_interact, modules/building_interiors/building_interiors_module.gd
- F1: modules/gamepad_bridge/gamepad_bridge_module.gd, modules/test_run_kit/test_run_kit_module.gd
- F10: modules/photoreal/photoreal_module.gd, photoreal/module.json:photoreal_cycle_look, photoreal/module.json:photoreal_toggle
- F3: modules/gamepad_bridge/gamepad_bridge_module.gd, modules/test_run_kit/test_run_kit_module.gd
- F4: modules/gamepad_bridge/gamepad_bridge_module.gd, modules/test_run_kit/test_run_kit_module.gd
- F9: modern_city/module.json:modern_city_toggle, modules/modern_city/modern_city_module.gd
- J: bay_sports/module.json:sports_menu, modules/bay_sports/bay_sports_module.gd
- L: modules/gamepad_bridge/gamepad_bridge_module.gd, scripts/world/iron_bay_beautifier.gd
- M: modules/street_missions/street_missions_module.gd, street_missions/module.json:missions_menu
- N: bay_sports/module.json:sports_interact, modules/bay_sports/bay_sports_module.gd
- Q: first_person/module.json:fps_toggle, modules/first_person/first_person_module.gd
- R: modules/gamepad_bridge/gamepad_bridge_module.gd, modules/visual_fidelity/demo/vfx_showcase.gd, scripts/vehicles/vehicle_controller.gd
- SPACE: modules/cutscene_bridge/cutscene_overlay.gd, scripts/vehicles/vehicle_controller.gd
- TAB: modules/gamepad_bridge/gamepad_bridge_module.gd, scripts/ui/empire_menu.gd
- Z: modules/street_missions/street_missions_module.gd, street_missions/module.json:zombie_quick_start

## Assets

- Files (excluding .import): 194, 774 MB
- HDRI belfast_sunset_puresky_2k.hdr: imported
- HDRI blue_lagoon_night_2k.hdr: imported
- HDRI canary_wharf_2k.hdr: imported
- HDRI industrial_sunset_02_puresky_2k.hdr: imported
- Heavy model [UNUSED_ON_DISK] assets/models/city/facades/modular_factory_facade/modular_factory_facade_2k.gltf: 175,014 triangles
- Heavy model [UNUSED_ON_DISK] assets/models/city/facades/modular_urban_apartments_facade/modular_urban_apartments_facade_2k.gltf: 270,045 triangles
- Heavy model [UNUSED_ON_DISK] assets/models/city/nature/coast_rocks_01/coast_rocks_01_2k.gltf: 679,936 triangles
- Heavy model [UNUSED_ON_DISK] assets/models/city/nature/island_tree_01/island_tree_01_2k.gltf: 1,599,403 triangles
- Heavy model [UNUSED_ON_DISK] assets/models/city/nature/island_tree_02/island_tree_02_2k.gltf: 1,072,213 triangles
- Heavy model [UNUSED_ON_DISK] assets/models/city/nature/island_tree_03/island_tree_03_2k.gltf: 2,085,320 triangles
- Heavy model [UNUSED_ON_DISK] assets/models/city/nature/jacaranda_tree/jacaranda_tree_2k.gltf: 3,863,832 triangles
- Heavy model [UNUSED_ON_DISK] assets/models/city/props/concrete_road_barrier/concrete_road_barrier_2k.gltf: 60,928 triangles
- Heavy model [UNUSED_ON_DISK] assets/models/city/props/fire_hydrant/fire_hydrant_2k.gltf: 86,316 triangles
- Heavy model [ACTIVE] assets/models/city/props/modular_wooden_pier/modular_wooden_pier_2k.gltf: 84,780 triangles
- Over 25 MB: assets/models/city/nature/jacaranda_tree/jacaranda_tree.bin (208 MB; GitHub rejects files over 100 MB)
- Over 25 MB: assets/models/city/nature/island_tree_03/island_tree_03.bin (80 MB)
- Over 25 MB: assets/models/city/nature/island_tree_01/island_tree_01.bin (61 MB)
- Over 25 MB: assets/models/city/nature/island_tree_02/island_tree_02.bin (41 MB)
- asset_manifest.json: 173 entries, fields: file, license, sha256, url
- Export presets: macOS, Windows Desktop

## Last startup gate

- gate_20261213_211457.log: SCRIPT ERROR 0, Parse Error 0

## Last windowed benchmark

- bench_20261213_132614.csv: IronBayBench SUMMARY: frames=720 avg_fps=60.0 low_1pct_fps=56.4 avg_ms=16.67 p99_ms=17.72 avg_draws=960 avg_prims=1154885 max_prims=1833508 vram_mb=1694.2 avg_phys_ms=2.05 hidden_trees=0

## Last bench suite (tools/iron_bay_bench_suite.sh)

Source: logs/bench_suite_20261213_211457.txt

```
Bench suite 20261213_211457 mode=core (full report and logs: /Users/mainfolder/Desktop/Terminal response/bench_suite_20261213_211457)
=== STEP 3: summary. Targets: avg >= 60 FPS (capped runs >= 59.5), 1% low >= 50 FPS, P99 <= 20 ms, VRAM <= 2048 MB, physics <= 3 ms, 0 script errors
run                         avgFPS  1%low  p99ms   maxms hitch  gpuMs  cpuMs  draws     prims   objs  vramMB physMs cars  occ  err  verdict
base_capped_t8               60.00  51.50  19.42   21.84     0  12.00   0.63   1286   1124931   1657  1742.2  1.272    8    0    0  PASS
base_uncapped_t8             81.65  62.50  16.00   17.55     0  12.04   0.91   1252   1096622   1620  1742.4  1.359    8    0    0  PASS
exp_uncapped_t8              81.34  63.00  15.87   17.85     0  12.10   0.75    658    523934    997  1742.4  1.602    8    0    0  PASS
exp_uncapped_t0              80.01  63.12  15.84   17.59     0  12.30   0.79    619    516851    951  1744.8  1.361    0    0    0  PASS
exp_uncapped_t16             79.76  61.29  16.32   17.72     0  12.34   0.73    701    542601   1047  1742.4  1.772   16    0    0  PASS
exp_uncapped_t24             81.03  62.49  16.00   17.51     0  12.14   0.71    712    543008   1065  1742.4  1.927   24    0    0  PASS
exp_uncapped_t8_notrees      80.51  62.15  16.09   17.95     0  12.22   0.73    612    318872    950  1764.9  1.675    8    0    0  PASS
exp_uncapped_t8_occlusion    80.25  62.50  16.00   17.71     0  12.26   0.91    586    475400    917  1742.4  1.552    8   39    0  PASS
exp_uncapped_t8_jolt         81.13  62.60  15.97   17.68     0  12.13   0.85    657    522773    996  1742.4  1.708    8    0    0  PASS
int_uncapped_t8              79.88  61.11  16.36   18.83     0  12.32   0.76    707    542395   1022  1746.7  1.612    8    0    0  PASS
Passed 10 of 10 runs.
Lights fix (vfx_vehicle_lights, traffic 0): CONFIRMED, 0 script errors (was 6,260 per run).
Display (base_uncapped_t8): refresh_hz=120.00 vsync_project=1 vsync_before=0 vsync_after_set=0 vsync_actual=1 screen=1920x1080 screen_scale=1.00 window=1920x958 render_px=1536x766 scaling_mode=1 scale=0.80 taa=true msaa_3d=0 screen_aa=0 driver=metal method=forward_plus vsync_req=-1 vsync_hold=false vsync_reasserts_before_rec=0 max_fps=0 target_ms=-1.00
```
