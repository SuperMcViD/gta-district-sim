# Iron Bay: next session (world expansion — Armory, Exotics + Flying EV, Clothing, Gym, Ladders, Airport, Military Base, Starport, Shipyard)
Written: Sun Dec 13 2026, ~9:58 PM CST, by Antigravity on branch `city-blocks`.

## IMPLEMENTED & COMMITTED (`city-blocks`)
- `d518366` `modules/arsenal` v1.5.0 + `modules/police_v2`: players now start **unarmed** (`starter_loadout: []`) so you buy the exact weapons you want at **Iron Bay Armory**; added **Kevlar Armor (0–100%)** bar docked inside `PlayerHealthCard` above the radar (absorbs police/zombie/hostile damage before HP).
- `f647186` `modules/bay_shops` v1.0.0 (`O` World Interact / Directory, `P` Hover-Flight, `I` Descend):
  - **2 Iron Bay Armories** (Downtown + Waterfront): buy Pistol, Hand Cannon, Shotgun, SMG, Rifle, Auto-Shotgun, Battle Rifle, LMG, Sniper, Wonder Blaster, Light/Heavy Kevlar Armor, and Medkits.
  - **Iron Bay Exotics Dealership** (Main Ave): buy & drive **Aurelia V12 Spyder**, **Valkyrie Apex GT**, **Sovereign Diamond Coupe**, and the **AeroVolt Sky-Roadster** (IP-safe flying electric hypercar — press **`P`** to engage glowing hover-thrusters & fly over Iron Bay, plus a Free Test Flight option!).
  - **2 Bay Threads Clothing Boutiques** (Waterfront + Midtown): 6 purchasable/equippable character outfits (`Miami Noir`, `Crown 23 Purple & Gold`, `Green & Gold Varsity`, `Tactical Spec-Ops`, `White Vice Blazer`, `Neon Cyber Street`) live-applied to `IronBayHeroVisual` and saved.
  - **Muscle Beach Outdoor Gym** (West Beachfront): wooden deck, bench press racks, pull-up bar, punching bag — press **`O`** to work out (+sprint speed/jump progression Lv 1–5 + full heal).
  - **Iron Bay City Directory (`O` anywhere on foot):** 1-click GPS Fast-Travel to every shop, gym, sports park, and major landmark.
- `8d5d625` `modules/rooftop_access` v1.0.0: 14 climbable yellow industrial exterior ladders across downtown/waterfront towers with solid walkable rooftop collision decks + safety rails (`O` to climb up / descend).
- `f47f23e` `modules/bay_world_expansions` v1.0.0 (`O` to pilot/launch/claim) + updated `test_run_kit` `H` card:
  - **Iron Bay International Airport** (South): 310 m lighted runway, glass terminal, 32 m ATC tower with spinning radar, parked airliner, and a **flyable Iron Bay Executive Jet** (`W` thrust, `Space` takeoff/climb, `I` descend).
  - **Fort Iron Military Base** (North-East): security walls, 4 watchtowers, hangar, radar dome, tank & stealth jet displays, and Spec-Ops Armor/Health Supply Crate.
  - **Starbay Orbital Starport** (North-West): 65 m stainless **Star-Lifter** orbital rocket + 75 m catch-arm tower, cryo spheres, Mission Control, and **Interactive Launch Console (`O`)** with countdown, roaring ignition SFX, flame plume, and live liftoff into orbit!
  - **Iron Bay Shipyard & Marina** (West Ocean): dry-dock crane gantry, 3 floating piers, **2 piloteable Luxury Super-Yachts**, and **4 piloteable Neon Jet Skis** (`O` to ride across the bay with wake foam & wave bob!).

## VERIFIED
- 300-frame headless gate (`tools/iron_bay_gate.sh`): PASS (`SCRIPT ERROR: 0 | Parse Error: 0`).
- `tools/iron_bay_verify.py`: PASS (**33 modules**, 0 hotkey collisions, 16 active glTF models <= 100k tris, display + 8 audio buses).
- `--disable-module` isolation verified with 0 errors for `bay_shops`, `rooftop_access`, and `bay_world_expansions`.
- Real Apple M4 Metal GPU benchmarks (`tools/iron_bay_bench.sh`, uncapped, traffic=8, 25s each, 0 script errors, 0 hitches):
  - `expanded`: **83.72 FPS**, 1% low **66.05**, P99 **15.14 ms**, max **15.64 ms**, `pipe_comp_delta = 0`, physics **1.518 ms**, VRAM **1870.4 MB**.
  - `interior`: **80.54 FPS**, 1% low **62.16**, P99 **16.09 ms**, max **17.79 ms**, physics **1.543 ms**, VRAM **1870.2 MB**.
- Live Metal screenshot visually verified in `logs/look_post_mega/aerial_sw_day.png`: Starbay Rocket & Catch Tower, Airport Terminal/ATC/Runway, Muscle Beach Gym beside Hoops & Gridiron, clean `HEALTH + ARMOR` HUD, and `UNARMED — Bay Armory [O]`.

## COMPLETE NEW HOTKEY MAP (zero collisions)
- `O` — Interact at Shops / Armory / Dealership / Clothing / Gym / Ladders / Yachts / Jet Skis / Private Jet / Rocket Launch Console — OR press anywhere on foot to open the **City Directory & Fast-Travel GPS**!
- `P` / `I` — Toggle **Hover-Flight** (`P`) / **Descend** (`I`) in Flying EV & Private Jet (`Space` climbs)
- `Q` — Toggle First-Person View
- `B` — Buy / Enter / Exit Cribs & Nightlife Venues + interior stations
- `M` / `Z` / `U` — Mission Board (`M`), COD-style FPS Zombies (`Z`), Mystery Box / Pack-a-Punch (`U`)
- `J` / `N` — Waterfront Sports Menu (`J`), Crown 23 Hoops & Green & Gold Gridiron (`N`)

## NEXT ACTIONS
1. Live playtest by Richard & his son across all 33 modules (press `O` anywhere on foot to jump straight to any store, dealership, gym, airport, military base, starport, or yacht marina!).
2. Tune flight/watercraft handling, shop prices, or add custom interiors/missions based on playtest feedback.
3. Optional reversible Jolt Physics 3D drive-test before committing to `project.godot`.
