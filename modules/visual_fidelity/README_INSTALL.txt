IRON BAY  |  visual_fidelity v1.8  |  built 2026-12-12 by Claude

WHAT CHANGED IN v1.8 (less glare, more FPS)
- Less washed out: glow is softer (soft-light blend, higher threshold, no full-screen bloom, no huge
  halo levels), ground haze and sun scatter cut way down, auto exposure can no longer brighten a dark
  street as much, AgX contrast raised, sun a bit higher and dimmer, neon and windows less blinding.
- Faster: High now starts with SDFGI and volumetric fog off (your M4 dropped both after 20 s anyway,
  with a 295 ms hitch at start). Sun shadows reach 140 m on High (110 m otherwise) instead of the
  scene default, and small props (under 3 m) stop drawing past 120 m, mid-size (under 12 m) past 260 m.
- Both can be switched off in module.json: "distance_cull": false, "trim_sun_shadows": false.

WHAT CHANGED IN v1.7
- Car lights: no more "vfx_forward" meta errors at start (Godot 4.8 errors on get_meta with a null default).
- Removed environment_set_ssr_roughness_quality, which Godot 4.8 says is deprecated and does nothing.
- No "!is_inside_tree()" error when you quit: the sun is only restored while it is still in the scene.

WHAT CHANGED IN v1.6
- Line 541: ENV_SDFGI_CONVERGE_IN_15 does not exist in Godot 4.8. The real name is
  ENV_SDFGI_CONVERGE_IN_15_FRAMES (checked against the Godot 4.8 class reference).
  Every other engine constant and method in this module was checked the same way.

WHAT CHANGED IN v1.4 / v1.5
- v1.4: main script renamed visual_fidelity_module.gd, because ModuleRegistry loads files ending _module.gd.
- v1.5: removed class_name (Godot's class cache still pointed at the old file name, which blocked loading)
  and fixed ENV_SDFGI_CONVERGE_IN_16 (does not exist) to ENV_SDFGI_CONVERGE_IN_15.

WHAT CHANGED IN v1.3 (stutter while standing still)
- The 0.5 s scene check searched the whole city tree for GraphicsQualityManager twice a second; it now
  looks once per bind. Likely cause of a regular hitch.
- Viewport and RenderingServer settings are only sent when a value changes (each send can rebuild buffers).
- If another script keeps changing the WorldEnvironment, the module stops re-applying its look after 4
  tries in 10 s instead of fighting it, and prints a warning.
- Prints "VisualFidelity v1.3: module loaded" and "bound to ..." at start, and every 10 s a line with
  slow frames (>50 ms), so the run log shows whether and how often the game hitches.
- register_world_nodes(root) is untyped to match activity_module.gd.

=====================================================================
STATUS: UNTESTED. Written overnight without opening Godot (Richard said
"skip testing"). Expect a few parse or runtime fixes on first launch.
Run the F5 checklist below before committing.

WHAT CHANGED IN v1.2 (from Richard's second terminal paste)
- module.json now matches the registry format mission_flow uses:
  full res:// entry_script, enabled_by_default true, dependencies [].
  (v1.0 and v1.1 had a relative entry_script and would not have loaded.)
- Beautifier L key: dusk = this module's neo-noir look on top of the
  beautifier's dusk lamps and neon; Golden Sunset = the beautifier's own
  lighting, untouched. The module starts the beautifier in dusk.
- Preset also read from the GraphicsQualityManager node if it exposes
  a preset/quality property (else gs_preset, else GPU detection).
- Renamed local variables that shadowed engine names (tr, scale).

WHAT CHANGED IN v1.1 (fitted to the code Richard pasted on Dec 11)
- Extends res://scripts/core/activity_module.gd by path, sets module_id
  and display_name in _init, and binds in register_world_nodes(root) on
  every bind_world(), the same way mission_flow does. If nothing calls
  it within 3 s it binds to the current scene by itself.
- No setup()/module_init()/module_shutdown() overrides, so it cannot
  clash with the base class. Settings and keys load from module.json.
- Uses your real EventBus: notify() for messages,
  player_entered_vehicle / player_exited_vehicle (player car lit first,
  shadowed on High), pause_toggled (performance guard waits). Signals
  that don't exist yet (graphics_preset_changed, weather_changed,
  time_of_day_changed, cutscene_*) are connected only if they appear.
- SaveManager: works with get_value/set_value or the state dictionary
  that mission_flow uses. Polls "gs_preset" every 0.5 s.
- Coexists with scripts/world/iron_bay_beautifier.gd: takes over the
  WorldEnvironment and sun it creates, takes them back if the beautifier
  re-applies its own lighting, and restores the beautifier's originals
  on F11 or when the module is removed.
- Lights every VehicleBody3D and every TrafficCar, not only grouped cars.
- Skips mission beacons, markers, zones and HUD meshes.

WHAT IT DOES
- Neo-noir coastal dusk: low amber sun over the bay, teal-violet sky,
  purple harbour haze, AgX tonemap (ACES fallback), clamped auto exposure,
  colour grade, HDR bloom tuned so only neon/lights glow.
- Wet asphalt: roads and sidewalks get a world-space wet shader with
  mirror-flat puddles, macro breakup noise and rain ripples. Keeps your
  road textures (works with iron_bay_road.gdshader roads too).
- Neon: emissive and "neon/sign" materials pushed into HDR; nearest signs
  get a pooled, shadowless OmniLight so the colour spills on wet ground.
  Marker3D nodes named vfx_neon* (or in group vfx_neon_anchor) get an
  original neon sign (Label3D + tube frame). Set meta vfx_text / vfx_color.
- Vehicles: head, tail and brake lamps on every car in the vehicle groups,
  pooled SpotLights + haze beams for the nearest cars (player car first),
  brake lights from deceleration. H toggles headlights.
- Low/Med/High follow game_settings (gs_preset + graphics_preset_changed)
  and add: SSAO/SSIL/SSR/volumetric fog/SDFGI, FSR scaling, TAA/FXAA,
  reflection probes, rain particle budget.
- Adaptive guard: if FPS averages under 55 for 5 s, it switches off the
  next costly feature (order in vfx_presets.gd STEP_DOWN) and says so.
- Cinematic profile between cutscene_started/cutscene_finished, with
  shot moods from cutscene_shot_changed lighting text.

INSTALL (2 minutes)
1. Close Godot. Copy the folder  modules/visual_fidelity  from the ZIP
   into  ~/gta-district-sim/modules/  (so you get
   res://modules/visual_fidelity/module.json).
2. Open the project. If your loader finds modules by folder (like
   mission_flow), it is picked up. If it uses a list, add
   visual_fidelity the same way mission_flow is listed. No autoloads
   and no core edits.
3. Optional look check first: open modules/visual_fidelity/demo/
   vfx_showcase.tscn and press F6.
4. To remove: delete the folder or set "enabled": false in module.json.
   Everything it changed (environment, sun, viewport, materials) is
   restored on module_shutdown.

KEYS (registered only if free)
L (beautifier's key) neo-noir dusk / golden sunset
F11 before/after compare   H headlights   [ / ] render scale -/+ 5%
Demo only: 1/2/3 presets, R weather, drag to orbit, wheel to zoom.

TAGGING (only when auto-detection guesses wrong)
- meta "vfx_kind" on a MeshInstance3D: road, sidewalk, neon, glass,
  paint, metal, water, or skip.
- or groups: vfx_road, vfx_sidewalk, vfx_neon, vfx_glass, vfx_paint,
  vfx_metal, vfx_water, vfx_skip (skip anything).
- meta "vfx_wet_mult" (0..1) per mesh to dry out covered areas.
- vehicles: add to group vfx_vehicle, or call register_vehicle(node).
  If a model faces +Z, set meta "vfx_forward" = Vector3(0, 0, 1) on the car root.
- Reflection probes: Marker3D in group vfx_probe_anchor (meta vfx_size
  Vector3). Without anchors one wide probe is placed at the start camera.

PUBLIC API (the visual_fidelity node)
apply_preset(id), get_preset(), set_weather(rain, wetness),
set_weather_id("after_rain"|"drizzle"|"rain"|"storm"|"dry"|"clear"),
set_enhancements_enabled(bool), toggle_compare(), set_render_scale(f),
reset_render_scale(), set_cinematic(bool), register_vehicle(node),
register_neon(node, color), rescan_scene(), get_status() -> Dictionary.
Listens to EventBus: player_entered_vehicle, player_exited_vehicle,
pause_toggled; and, if added later, graphics_preset_changed,
weather_changed, time_of_day_changed (sun follows only if
settings.follow_time_of_day), cutscene_started/finished/shot_changed.
SaveManager keys: vfx_enabled, vfx_render_scale, vfx_headlights.

PRESETS (estimates, not measured)
Feature          LOW            MEDIUM (1660 Ti)    HIGH (M4)
Scaling          FSR1 0.77      FSR2 0.80           native + TAA
AA               FXAA           FSR2 (MSAA off)     TAA (MSAA off)
SSAO / SSIL      off / off      half / off          full / on
SSR              off            24 steps            48 steps
Volumetric fog   off            off                 64x64x96
SDFGI            off            off                 on
Neon lights      4              8                   12
Lit vehicles     1              4                   8 (2 shadowed)
Light beams      off            on                  on
Puddle ripples   off            on                  on
Reflection probe off            on                  on
Rain particles   600            1200                2000
Target cost on Medium: about 2.5-3.5 ms GPU on a 1660 Ti Max-Q at
1080p, inside the 60 FPS budget if the base game is under ~12 ms.
NOTE: visual_fidelity forces MSAA off on Medium and High because FSR2 and
TAA replace it. game_settings still owns shadows, far plane, particles.

F5 CHECKLIST
[ ] Project opens with no parse errors in the Output panel.
[ ] Medium: streets look wet, puddles mirror sky and neon, 60 FPS on the
    1660 Ti (Debug > Monitors).
[ ] F11 flips between the original look and the new look cleanly.
[ ] Switch Low/Med/High in game_settings: look changes, no stutter.
[ ] Drive at night: headlights, tail lights, brake lights when braking;
    beams only on the nearest cars.
[ ] Enter/exit a car: player car keeps its lights, no on-foot lights.
[ ] Play a cutscene: cinematic profile on, back to normal after.
[ ] Change weather (if your weather module emits weather_changed).
[ ] Quit to menu and back: no duplicate environments, lights or errors.
[ ] Wrong surfaces wet or glowing? Tag them (see TAGGING) and tell Claude.

KNOWN RISKS AND CRITIQUE
- Not yet seen: the ModuleRegistry autoload's loader, the
  GraphicsQualityManager script (it may re-apply viewport or
  environment settings on its own and fight this module), and
  traffic_car.gd. If H or F11 is already taken, change it in
  module.json.
- Never run. Most likely trouble spots: Godot 4.8 renames (FSR2 and AgX
  are looked up by name with fallbacks), RenderingServer quality calls,
  typed-array assignments.
- Material detection is name based. Odd mesh names can be missed or
  misread; tagging fixes it per mesh.
- Vehicle lamp placement comes from each car's bounding box, so lamps on
  unusual shapes (vans, trucks) may sit slightly off.
- Brake lights read movement, not input, so they show on hard
  deceleration rather than the brake key.
- The look is fixed dusk by default (override_sun true). Set
  follow_time_of_day true to let the sun follow time_of_day_changed.
- SDFGI on High is the biggest cost on the M4; turn high_sdfgi off in
  module.json settings if High dips.

HANDOFF -> CLAUDE (paste this into the next session)
Module: res://modules/visual_fidelity v1.2, untested. Files:
module.json, visual_fidelity_module.gd (main, ActivityModule),
vfx_presets.gd (all numbers and the look), vfx_material_upgrader.gd,
vfx_vehicle_lights.gd, shaders/vfx_wet_asphalt.gdshader,
shaders/vfx_light_beam.gdshader, demo/vfx_showcase.(gd|tscn).
Next: fix whatever the first F5 run reports (paste the Output panel),
then tune neon_energy, glow_threshold, fog_density in vfx_presets.gd.
Rules kept: no core edits, guarded EventBus/SaveManager, one shadowed
DirectionalLight, max 2 shadowed spots, pooled lights, 10 Hz ticks,
one rain emitter <=2000 particles at 30 fps, original names only.
