# Iron Bay: next session (gameplay expansion — streets, HUD, FPS, interiors, zombies, sports)
Written: Sun Dec 13 2026, ~9:12 PM CST, by Antigravity on branch `city-blocks`.

## IMPLEMENTED & COMMITTED (`city-blocks`)
- `c5ba88a` `modules/police_v2/police_v2_module.gd`: docked `PlayerHealthCard` cleanly above the bottom-left radar + legend (`x=20..200, y=-276..-230`) so it no longer covers the HUD, and exposed `heal_player()`.
- `572252f` `modules/modern_city` v1.11 (`modern_city_module.gd`, `module.json`) + `modules/street_props`: aligned the full **7×6 continuous city street grid** (13 roads, 42 clean 4-way intersections, zero streets leading into sidewalks at `x=110`), re-aligned `LaneNetwork` AI traffic paths onto `z=-86.5` / `z=128.5` (`F9` reversible), cut the `CausewayRoad` curb entrance at `x=-45`, and aligned the south sidewalk prop at `z=140.2`.
- `0744717` + `e858d5a` `modules/arsenal` v1.4 (`arsenal_module.gd`, `module.json`):
  - **Cursor/Target-Aware Reticle:** tracks cursor when mouse is unlocked (firing along the exact cursor 3D ray), highlights crimson on enemies/zombies and amber on vehicles with live range readout, shows 3rd-person muzzle-obstruction diamond when close cover blocks the barrel, and lifts `WeaponCard` clear of `SpeedLabel`.
  - **Bullet Holes & Damage:** 96 pooled persistent concrete/metal bullet holes (moving with vehicles/RigidBodies), explosion scorch marks, material-aware sparks/dust/blood bursts, and progressive vehicle damage (hood smoke <65% HP, engine fire <30% HP, fiery explosion at 0 HP).
- `34bf5ac` `modules/first_person` v1.0.0 (`Q` toggle) + 2-line `HeroLook` hide guard: eye-height First-Person View synced with `IronBayCameraRig` (`set_external_camera_override`), procedural FPS weapon viewmodel (bob, sway, ADS centering, recoil), auto-restores on vehicle enter/exit.
- `b8d3587` `modules/building_interiors` v1.0.0 (`B` interact): illuminated street doorways, awnings, neon signs, and walkable furnished 3D interiors for all **3 Cribs** (`Harbor Loft` owned at start, `Bayside Penthouse`, `Crown Heights Townhouse`) and **4 Nightlife Venues** (`Neon Dock`, `The Vault`, `Bayside Tiki`, `Iron Room`), reusing `cribs` + `nightlife_empire` purchase state (Rest & Heal, Weapon Stash ammo refill, Safe cash collection, Venue upgrades).
- `8d21096` `modules/street_missions` v1.0.0 (`M` Mission Board, `Z` quick-start FPS Zombies): **Dead Bay FPS Zombie Outbreak** (escalating waves of Shamblers/Sprinters/Brutes with 2x headshots, medkit/ammo drops, auto-FPS, `+$400/wave`), **Iron Bay Street Circuit** (8-gate aligned grid time trial), **Waterfront Bounty**, and **Midtown Heist Drop**.
- `1010db6` + `0063692` `modules/bay_sports` v1.0.0 (`J` Sports Menu, `N` at courts): 100% original IP-safe coastal waterfront complex with **Crown 23 Hoops** (purple & gold 60s First-Person shootout, shot meter, backboard/rim swish physics, Hot Streak x2) and **Green & Gold Gridiron** (60s First-Person QB moving receiver rings + yellow field goal uprights, spiral physics), with overlapping beach palms & trunk colliders cleared off both courts.
- `c1d4ab4` `modules/photoreal/photoreal_module.gd`: Photoreal P6 gently clamped auto-exposure (`520..1080` day/sunset, `600..1150` night) for smooth indoor/alley transitions.
- `80e5c92` `modules/test_run_kit/test_run_kit_module.gd`: aligned road respawn grid to the 7×6 street grid and listed all new hotkeys (`Q`, `B`, `M`, `Z`, `J / N`) on the `H`/`F1` Controls Card.

## VERIFIED
- 300-frame headless gate (`tools/iron_bay_gate.sh`): PASS (`SCRIPT ERROR: 0 | Parse Error: 0`).
- `tools/iron_bay_verify.py`: PASS (30 modules, 0 hotkey collisions, 16 active glTF models <= 100k tris, display + 8 audio buses).
- `--disable-module` isolation verified with 0 errors for `first_person`, `building_interiors`, `street_missions`, and `bay_sports`.
- **Full Core + Jolt Benchmark Suite `20261213_211457` (Apple M4 Metal, 10 / 10 PASS, 0 script errors, 0 hitches across all 10 runs):**
  - `base_capped_t8`: 60.00 FPS (1% low 51.50, P99 19.42 ms, 0 hitches)
  - `base_uncapped_t8`: **81.65 FPS** (1% low 62.50, max 17.55 ms)
  - `exp_uncapped_t8`: **81.34 FPS** (1% low 63.00, max 17.85 ms, physics 1.602 ms)
  - Traffic scaling (`0 / 8 / 16 / 24`): **80.01 / 81.34 / 79.76 / 81.03 FPS** (physics 1.36–1.93 ms <= 3.0 ms)
  - `exp_uncapped_t8_occlusion`: **80.25 FPS** (max 17.71 ms, 0 hitches — down from 43.16 ms / 2 hitches)
  - `exp_uncapped_t8_jolt`: **81.13 FPS** (1% low 62.60, max 17.68 ms, physics 1.708 ms, 0 hitches, 0 errors)
  - `int_uncapped_t8`: **79.88 FPS** (1% low 61.11, max 18.83 ms, 0 hitches)
- Live Metal screenshots visually verified in `logs/look_post_polish/` (`aerial_sw_day.png`, `street_x258_day.png`): continuous 7×6 street grid, palm-free sports courts, health bar docked above radar, and bottom-right WeaponCard clear of SpeedLabel.

## HOTKEYS ADDED (zero collisions)
- `Q` — Toggle First-Person / Third-Person View
- `B` — Buy / Enter / Exit buildings & use interior stations (Bed, Ammo Stash, Safe, Upgrade)
- `M` — Iron Bay Mission Board (4 playable missions)
- `Z` — Quick-Launch COD-style FPS Zombie Survival
- `J` — Iron Bay Waterfront Sports Menu (`N` at court kiosks, Hold/Release `LMB` to shoot/throw)

## NEXT ACTIONS
1. Live playtest by Richard & his son: test aligned streets, HUD clearance, bullet holes/vehicle damage, `Q` FPS view, `B` enterable Harbor Loft + venues, `Z`/`M` FPS Zombies + missions, and `J` Crown 23 Hoops & Green & Gold Gridiron.
2. Reversible Jolt Physics 3D drive-test (via temporary `override.cfg`) if collision jitter still needs testing before committing to `project.godot`.
3. Tune gameplay feel from playtest feedback (zombie wave balance, basketball arc feel, football throw speed, interior furnishings, or additional missions).
