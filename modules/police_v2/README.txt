Iron Bay — Police Cars v2 (Phase Q1: Real Car Physics & Driver)
===============================================================

Mode: ON by default (pursuit_director v1.7 is disabled and hidden while ON).
Press F7 at any time to toggle back to old cops v1.7 (persisted in user://police_v2.cfg).
Pass "-- --oldcops" to start OFF for a single run without changing the saved file.

Files:
- modules/police_v2/police_v2_module.gd  (ActivityModule entry, 2-car pool, F7 fallback toggle, wanted HUD)
- modules/police_v2/pv2_interceptor.gd   (VehicleBody3D mass 1650 kg, 4 VehicleWheel3D, +Z forward)
- modules/police_v2/pv2_driver.gd        (Pure engine_force/brake/steering PD controller, 3 avoidance rays, reverse unstuck)
- modules/police_v2/pv2_check.gd         (v1.1 COPDRIVE + Level 0/1/3/5 COPCHECK + T4 toggle + 10 Hz telemetry CSV)
- modules/police_v2/module.json
- modules/police_v2/README.txt
- modules/police_v2/CREDITS.md

CLI flags (pass after "--"):
- --copcheck       Run COPDRIVE + Level 0 (30 s) + Levels 1, 3, 5 (80 s each) + T4 toggle check, then quit.
- --copdrive-only  Run COPDRIVE (0->27 m/s accel + 27->0 m/s brake) only, then quit.
- --oldcops        Disable police_v2 for this run only (old cops v1.7 drive).
