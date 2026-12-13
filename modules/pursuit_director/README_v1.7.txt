IRON BAY | pursuit_director v1.7 | built 2026-12-12 by Claude | UNTESTED in Godot

Why the police car was glitchy (from your v1.6 code):
- Every physics tick the code overwrote the car's speed and snapped its rotation with look_at().
  The physics engine was moving it at the same time, so the two fought (shaking, sliding, popping).
- It was a sharp-edged box dragged along the road, so it caught on curbs and bumps.
- It only chased SedanSport01 / PickupUtility01; in any other car it chased the hidden on-foot
  player, whose speed reads as 0, so it aimed at the wrong spot.
- It searched the whole city three times per physics tick (find_child), which costs frames.

What v1.7 does:
- Drives each police car with a push force and a smooth turn rate, nose first, like a car.
- Rounded low-friction runners under the body; slows down near you instead of shoving.
- Chases whatever car you are driving (player.current_vehicle), else you on foot.
- Lookups are cached and refreshed twice a second.
- Moves a car that is too far (160 m), stuck for 3 s, or fallen under the map, at most every 4 s,
  onto real ground found with a downward ray (no rooftops, not on top of other cars).
- Prints "PursuitDirector v1.7: module loaded" and "tracking ..." so the run log shows it.
Your old file is backed up to the Desktop by the install command.
