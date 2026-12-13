IRON BAY | arsenal v1.2 | built 2026-12-12 by Claude | untested (no Godot run in the cloud)

WHAT IT IS
On-foot weapons as a drop-in module. It extends scripts/core/activity_module.gd, binds in
register_world_nodes(root) (or binds itself 3 s after start if nothing calls it), and saves through
save_state()/load_state(). No frozen node or file is edited.

START KIT: Bay Service Pistol, Harbor SMG, Pump Breacher, Carbine Rifle (module.json starter_loadout).

v1.2: firing worked in v1.1 (ammo went down) but showed nothing from behind the player. Now: a gun in the
right hand, muzzle flash, thicker tracers from the right shoulder, gunshot sounds made in code, red
crosshair on a hit, Xbox controller support, wanted heat through the wanted_controller group, and
one-time log lines (first shot, first hit, fire pressed while holstered).

XBOX CONTROLLER: RT fire, LT aim, RB / LB next / previous weapon, X reload, D-pad down holster.

KEYS (none of the game's taken keys)
  Left mouse   fire (hold for automatic weapons)
  V (hold)     aim (narrows the camera view, halves spread); right mouse stays the game's camera
  Mouse wheel  next / previous weapon      1-9  pick weapon by slot
  T            reload                      X    holster / draw
  Y            TEST: all 16 weapons + full ammo (set allow_test_unlock_key false to remove)
Weapons are off while you are in a car.

HITS
Calls take_damage(amount, source) on the hit node or up to 4 parents (the damage contract).
Fallbacks: apply_damage / damage / hit methods; RigidBody3D gets a push; a pedestrian with no damage
method is hidden and paused after 60 damage (setting hide_pedestrian_when_downed). If the scene has a
WantedController with add_heat / add_wanted_heat / report_crime / raise_wanted, hits raise heat.

PERFORMANCE RULES KEPT
Pooled tracers (32) and impacts (32), unshaded, no shadows, one shadowless flash light, no allocations
while firing, a single ray per pellet.

RUN LOG LINES TO LOOK FOR
  Arsenal v1.2: module loaded
  Arsenal v1.2: bound to <scene> (player found, 4 weapons owned)
If "player NOT found": the player node is not in group "player" and not named "Player".

API: grant_weapon(id), has_weapon(id), refill_ammo(), get_weapon_catalogue(), signals weapon_fired, weapon_changed.
