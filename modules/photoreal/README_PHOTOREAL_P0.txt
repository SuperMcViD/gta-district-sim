IRON BAY PHOTOREAL P0 (light, sky and fog fix)
Built 2026-12-13 from the photorealism handoff (phases P0 + P1).
P0.1: look check waits on the real clock and never stalls on a hidden window; prints each step.

WHAT IT DOES
- Replaces the teal/purple painted sky with real sky photos (HDRIs) that also light the
  city and show in reflections.
- Puts the sun where the sky photo's sun is, so shadows match the sky.
- AgX tone mapping with proper white and contrast, no colour grade on top.
- Removes the purple haze: light, neutral distance fog coloured from the sky's horizon.
- Glow only on things brighter than white (lamps, windows, neon).
- Fixed exposure, calibrated once per look from the screen.
- Leaves visual_fidelity's wet roads, car lights, neon and quality auto-tune running.

KEYS (on a Mac keyboard hold fn for F keys)
- F10        photoreal on/off (off = exactly the look you had before)
- Shift+F10  Day / Sunset / Night
Your choice is saved between runs.

FILES
- modules/photoreal/photoreal_module.gd   the module
- modules/photoreal/pr_looks.gd           look table (edit numbers here)
- modules/photoreal/pr_look_check.gd      screen brightness check + sky analysis
- modules/photoreal/module.json
- modules/photoreal/CREDITS_photoreal.md
No other files are changed. The v2.0 files (modern_city, traffic_car) are not touched.

SKY PHOTOS (assets/hdri/)
- Day:    canary_wharf_2k.hdr        (download, see command 1)
- Sunset: belfast_sunset_puresky_2k.hdr   (already in the project)
- Night:  blue_lagoon_night_2k.hdr   (download, see command 1)
If a file is missing, the look uses the next sky on its list and says so in the log.

LOOK CHECK
Run with "-- --lookcheck". Hold still about 30 seconds while it measures the
original look, Day, Sunset and Night, then drive normally for 60 seconds for the FPS test.
Lines starting with LOOKCHECK and "Photoreal P0 SOAK" go to the log. PNGs go to
~/Library/Application Support/Godot/app_userdata/<project name>/lookcheck/

NOTE: syntax-checked only; not yet run in the engine. The first run's log is the real test.
