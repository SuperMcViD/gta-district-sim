# Iron Bay patches, Dec 13 2026 (Claude), NOT applied

These four patches were made against the files on disk at about 11:30 CST on Dec 13 2026. Each one passed `patch -p1 --dry-run` and a parse check on Godot 4.8.stable.official.6b1d9928d (Linux build of the same commit). Behaviour on the Mac is UNVERIFIED until you run the gate.

| Patch | Upgrade item | Fixes | Evidence |
| --- | --- | --- | --- |
| 11_modern_city_base_size.patch | 11 | SCRIPT ERROR at `modern_city_module.gd:489` | Reproduced on 4.8: `mesh as BoxMesh` returns null after the swap to a chamfered ArrayMesh. The patch reads the size before the swap. |
| 12_traffic_car_signal_guard.patch | 12 | "Invalid call. Nonexistent 'bool' constructor" at `traffic_car.gd:90` | Reproduced on 4.8: `bool(null)` raises that exact error. The new guard returns false for a plain Area3D and true for a red stop zone. |
| 13_photoreal_wait_for_overlay.patch | 13 | Daytime exposure set to 4.0 at boot | Code path checked: calibration now waits while TestRunKit's `ControlsCard` layer is visible. Needs a windowed test. |
| 16_project_window_stretch.patch | 16 | No base window size or stretch mode | Needs a look at the HUD after applying. |

## Apply one at a time

```
cd ~/gta-district-sim
bash tools/git_baseline.sh                       # once, before any patch
patch -p1 --dry-run < patches/2026-12-13_claude/11_modern_city_base_size.patch
patch -p1 < patches/2026-12-13_claude/11_modern_city_base_size.patch
bash tools/iron_bay_gate.sh                      # expect the 8 line-489 errors to be gone
git commit -am "Item 11: read ModernCity base size before the mesh swap"
```

- **12:** run `bash tools/iron_bay_gate.sh 1800` before and after. The traffic errors did not appear in the 300-frame audit run, so give traffic time to reach the signals.
- **13:** do a windowed run. Leave the controls card up for about 5 s, then close it. The log line `Photoreal P0.1: exposure for <look> calibrated to X` should stay below 1.85, so the ultra_gfx safety clamp (`ultra_gfx_module.gd:284`) never fires. Keep that clamp anyway.
- **16:** do a windowed run and check the HUD, minimap and controls card at 1920x1080 and in a smaller window. If the window is too big for the screen, add `window/size/window_width_override=1600` and `window/size/window_height_override=900` under `[display]`.

## Roll back

```
patch -p1 -R < patches/2026-12-13_claude/<name>.patch
# or, after the baseline commit:
git checkout baseline-2026-12-13 -- <file>
```

## Ownership

Each patch touches one owner's files: 11 is ModernCity, 12 is City/Traffic, 13 is Photoreal, and 16 is project settings. They are kept separate, as the handoff rules require.

## Found but not patched (your call)

- **H is bound twice.** `test_run_kit` uses H for the controls card and marks the key handled, so `visual_fidelity`'s headlight toggle (H, from its module.json) never fires. Choose a new headlight key and check it against `STATE.md`.
- **Sidewalk trees.** The four Poly Haven trees have 1.07M to 3.86M triangles each. `iron_bay_beautifier.gd` already places 10 of them, about 20M triangles at full detail before Godot's import LODs. Measure them before adding more (see the handoff, item 14).
