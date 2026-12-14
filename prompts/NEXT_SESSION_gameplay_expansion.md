# Iron Bay: next session (gameplay expansion — streets, HUD, FPS, interiors, zombies, sports)
Written: Sun Dec 13 2026, ~9:12 PM CST, by Antigravity on branch `city-blocks`.

## IMPLEMENTED & COMMITTED (`city-blocks`)
- `c5ba88a` `modules/police_v2/police_v2_module.gd`: docked `PlayerHealthCard` cleanly above the bottom-left radar + legend (`x=20..200, y=-276..-230`) so it no longer covers the HUD, and exposed `heal_player()`.
- `572252f` `modules/modern_city` v1.11 (`modern_city_module.gd`, `module.json`) + `modules/street_props`: aligned the full **7×6 continuous city street grid** (13 roads, 42 clean 4-way intersections, zero streets leading into sidewalks at `x=110`), re-aligned `LaneNetwork` AI traffic paths onto `z=-86.5` / `z=128.5` (`F9` reversible), cut the `CausewayRoad` curb entrance at `x=-45`, and aligned the south sidewalk prop at `z=140.2`.
- `0744717` + `e858d5a` `modules/arsenal` v1.4 (`arsenal_module.gd`, `module.json`):
  - **Cursor/Target-Aware Reticle:** tracks cursor when mouse is unlocked (firing along the exact cursor 3D ray), highlights crimson on enemies/zombies and amber on vehicles with live range readout, shows 3rd-person muzzle-obstruction diamond when close cover blocks the barrel, and lifts `WeaponCard` clear of `SpeedLabel`.
  - **Bullet Holes & Damage:** 96 pooled persistent concrete/metal bullet holes (moving with vehicles/RigidBodies), explosion scorch marks, material-aware sparks/dust/blood bursts, and progressive vehicle damage (hood smoke <65% HP, engine fire <30% HP, fiery explosion at 0 HP).
- `34bf5ac` `modules/first_person` v1.0.0 (`Q` toggle) + 2-line `HeroLook` hide guard: eye-height First-Person View synced with `IronBayCameraRig` (`set_external_camera_override`), procedural FPS weapon viewmodel (bob, sway, ADS centering, recoil), auto-restores on vehicle enter/exit.
- `b8d3587` + `44f7fc7` `modules/building_interiors` v1.1.0 (`B` interact): illuminated street doorways, awnings, neon signs, walkable furnished 3D interiors for all **3 Cribs** + **4 Nightlife Venues** (animated club light rigs, DJ & barstools, room banner, crib fast-travel to Waterfront Sports Park, Rest & Heal, Ammo Stash, Safe cash, Upgrades).
- `8d21096` + `3936ca3` `modules/street_missions` v1.1.0 (`M` Mission Board, `Z` FPS Zombies, `U` Zombie Stations): **Dead Bay FPS Zombie Outbreak** (tactical cover arena, Shamblers/Sprinters/Brutes with overhead HP bars & 2x headshots, **Mystery Box** rolling `auto_shotgun`/`lmg`/`minigun`/`railgun`/`ray_gun` Wonder Blaster, **Pack-a-Punch** up to Tier 3 / 2.5x dmg, **Jugger-Med**, procedural audio), plus Street Circuit, Waterfront Bounty, and Midtown Heist Drop.
- `1010db6` + `0063692` + `3186564` `modules/bay_sports` v1.1.0 (`J` Sports Menu, `N` at courts): 100% original IP-safe coastal waterfront complex with live 3D stadium jumbotrons, floodlights, palm-free courts, **Crown 23 Hoops** (bold `23` court, glowing 3-pt bonus spot ring, visual green sweet-spot meter, Hot Streak x2) and **Green & Gold Gridiron** (midfield gold `G`, `BAY GOLD` endzone, moving receiver rings, yellow uprights with TD gold flash).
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
- **Full Fullscreen Suite `20261213_213530` (on `44f7fc7`, Apple M4 Metal, 6 / 6 PASS, 0 script errors, 0 hitches across all 6 runs):**
  - `int_uncapped_t8`: **79.63 FPS** (1% low 60.91, max 18.56 ms) | `int_fs_uncapped_t8`: **76.82 FPS** (1% low 54.72, max 19.49 ms)
  - `cap_fs_default` / `cap_fs_default_end`: **60.00 FPS**, **74.0% / 80.5% on-target**, jitter **1.62–1.69 ms** (vs `cap_fs_vsync1` 12.7% on-target)
- Live Metal screenshots visually verified in `logs/look_post_v11/` (`aerial_sw_day.png`): stadium floodlights, jumbotrons, midfield `G`, `23` court bonus ring, palm-free courts, continuous 7×6 street grid, health bar docked above radar, and bottom-right WeaponCard clear of SpeedLabel.

## HOTKEYS ADDED (zero collisions)
- `Q` — Toggle First-Person / Third-Person View
- `B` — Buy / Enter / Exit buildings & use interior stations (Bed, Ammo Stash, Safe, Upgrade, Sports Park Warp)
- `M` — Iron Bay Mission Board (4 playable missions)
- `Z` — Quick-Launch COD-style FPS Zombie Survival (`U` at Mystery Box / Pack-a-Punch / Jugger-Med kiosks)
- `J` — Iron Bay Waterfront Sports Menu (`N` at court kiosks, Hold/Release `LMB` to shoot/throw)

## NEXT ACTIONS
1. Live playtest by Richard & his son: test aligned streets, HUD clearance, bullet holes/vehicle damage, `Q` FPS view, `B` enterable Harbor Loft + venues, `Z`/`M` FPS Zombies + missions, and `J` Crown 23 Hoops & Green & Gold Gridiron.
2. Reversible Jolt Physics 3D drive-test (via temporary `override.cfg`) if collision jitter still needs testing before committing to `project.godot`.
3. Tune gameplay feel from playtest feedback (zombie wave balance, basketball arc feel, football throw speed, interior furnishings, or additional missions).
