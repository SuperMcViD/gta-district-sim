# Iron Bay STATE (generated 2026-12-13 21:11 by tools/write_state.py: do not edit by hand)

## Engine and settings

- Godot: 4.8.stable.official.6b1d9928d
- Git: commit e858d5a, 1 changed paths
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

- gate_20261213_211057.log: SCRIPT ERROR 0, Parse Error 0

## Last windowed benchmark

- bench_20261213_132614.csv: IronBayBench SUMMARY: frames=720 avg_fps=60.0 low_1pct_fps=56.4 avg_ms=16.67 p99_ms=17.72 avg_draws=960 avg_prims=1154885 max_prims=1833508 vram_mb=1694.2 avg_phys_ms=2.05 hidden_trees=0

## Last bench suite (tools/iron_bay_bench_suite.sh)

Source: logs/bench_suite_20261213_202233.txt

```
Bench suite 20261213_202233 mode=core (full report and logs: /Users/mainfolder/Desktop/Terminal response/bench_suite_20261213_202233)
=== STEP 3: summary. Targets: avg >= 60 FPS (capped runs >= 59.5), 1% low >= 50 FPS, P99 <= 20 ms, VRAM <= 2048 MB, physics <= 3 ms, 0 script errors
run                         avgFPS  1%low  p99ms   maxms hitch  gpuMs  cpuMs  draws     prims   objs  vramMB physMs cars  occ  err  verdict
base_capped_t8               60.00  52.46  19.06   21.29     0  12.05   0.67   1257   1113645   1629  1682.0  1.484    8    0    0  PASS
base_uncapped_t8             82.30  62.70  15.95   17.12     0  12.01   0.93   1217   1079038   1587  1685.6  1.566    8    0    0  PASS
exp_uncapped_t8              79.79  61.46  16.27   18.03     0  12.39   0.76    643    524926    983  1687.5  1.780    8    0    0  PASS
exp_uncapped_t0              81.26  63.34  15.79   16.83     0  12.16   0.80    598    511633    930  1687.2  1.506    0    0    0  PASS
exp_uncapped_t16             79.32  61.35  16.30   18.56     0  12.47   0.74    684    541528   1031  1686.2  1.968   16    0    0  PASS
exp_uncapped_t24             80.08  60.39  16.56   18.78     0  12.35   0.74    705    551758   1060  1664.9  2.212   24    0    0  PASS
exp_uncapped_t8_notrees      83.09  63.25  15.81   19.05     0  11.90   0.76    588    317737    925  1687.5  1.850    8    0    0  PASS
exp_uncapped_t8_occlusion    80.22  61.63  16.23   43.16     2  12.28   0.93    527    447496    857  1793.3  1.810    8   39    0  PASS
exp_uncapped_t8_jolt         79.48  61.60  16.23   26.26     0  12.44   0.88    643    524283    983  1686.4  1.803    8    0    0  PASS
int_uncapped_t8              79.94  60.99  16.40   17.63     0  12.37   0.81    708    541141   1023  1697.9  1.799    8    0    0  PASS
Passed 10 of 10 runs.
Lights fix (vfx_vehicle_lights, traffic 0): CONFIRMED, 0 script errors (was 6,260 per run).
Display (base_uncapped_t8): refresh_hz=120.00 vsync_project=1 vsync_before=0 vsync_after_set=0 vsync_actual=1 screen=1920x1080 screen_scale=1.00 window=1920x958 render_px=1632x814 scaling_mode=1 scale=0.85 taa=true msaa_3d=0 screen_aa=0 driver=metal method=forward_plus vsync_req=-1 vsync_hold=false vsync_reasserts_before_rec=0 max_fps=0 target_ms=-1.00
```
