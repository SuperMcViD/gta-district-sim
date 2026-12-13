IRON BAY  |  modern_city v1.9  |  built 2026-12-12 by Claude

WHAT v1.9 DOES (modern city instead of blocks)
- New module, no core files changed. It restyles the city when the map loads.
- Buildings: glass curtain walls with mullions and floor bands, concrete ribbon-window blocks and
  column-grid office fronts, glass shop fronts with lit sign bands on the ground floor. Tall blocks
  get cut corners, extra glass tower floors on top, slim roof caps, roof plant rooms, AC units,
  masts with red beacons and a few helipads. Some glass towers get vertical fins, some concrete
  blocks get balconies. The old Art Deco cornices and spires are hidden.
- Streets: curbs, paved sidewalks, white edge lines, zebra crossings and stop lines at every
  junction, modern street lights with a soft glow on the ground, trees in planters, benches, bins
  and bus shelters. Palm-lined main boulevard and the beach side are left as they were.
- Lights follow the L key (Neon Dusk bright windows, Golden Sunset dim).
- F9 switches between the new look and the old one, so you can compare.

FRAME RATE
- One shared material for every building, small parts merged into one mesh per 100 m block, props
  drawn as instanced batches with a 280 m draw distance and no shadows (trees keep shadows).
  Street-light glow is a painted pool on the ground, not a real light. It should run about the
  same as v1.8. If it is slower, press F9 and note the FPS both ways.

INSTALL
  cd ~/gta-district-sim && unzip -o ~/Downloads/<this zip>
This adds modules/modern_city/. Nothing else is replaced.

RUN (from Terminal, not F5)
  cd ~/gta-district-sim && "$(ls -d /Applications/Godot*.app | head -n 1)/Contents/MacOS/Godot" --path . 2>&1 | tee ~/Desktop/ironbay_run_v1.9.txt | tail -n 100

The log should show "ModernCity v1.9: module loaded" and a line starting
"ModernCity v1.9: NN buildings restyled".

UNDO
  rm -rf ~/gta-district-sim/modules/modern_city

STATUS: written and syntax-checked without opening Godot. Expect a small fix or two on first launch.
