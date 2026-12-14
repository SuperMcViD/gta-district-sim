# Cloud check tools (Claude, Dec 13 2026)
Not part of the game: nothing loads these unless a copy of the project lists one as an autoload.
Used to check the city layout and new visuals without the Mac:
1. In the Mac project folder: tar czf logs/claude_layout_src.tgz project.godot default_bus_layout.tres scripts scenes modules systems shaders data tools/cloud_check (no assets, about 300 KB).
2. In a Linux workspace: download Godot_v4.8-stable_linux.x86_64.zip from github.com/godotengine/godot/releases (same build as the Mac, 6b1d9928d), unpack the tar, run `godot --headless --path . --import` once.
3. Add ONE autoload to that copy's project.godot under [autoload], e.g. LayoutDump="*res://tools/cloud_check/layout_dump.gd".
4. layout_dump.gd: headless run writes /tmp/layout.json (road rects from modern_city, every flat mesh and named prop). MultiMesh positions are not available headless.
   map_shot.gd: top-down orthographic PNGs; skyline_shot.gd: perspective skyline PNGs (day/night). Both need a renderer:
   xvfb-run -a -s "-screen 0 1920x1080x24" godot --rendering-driver opengl3 --rendering-method gl_compatibility --path . -- --map-out=/tmp/maps/after
   (no textures without assets, flat lighting; fine for layout, not for final look).
5. occupancy_dump.gd (headless): writes /tmp/occupancy.json with modern_city roads and plazas, every collision shape,
   Area3D, visible mesh (MultiMeshes per instance), Path3D and Node3D marker, to check what stands in a block.
   city_blocks_shot.gd (needs the renderer, like map_shot.gd): perspective PNGs of the city_blocks buildings,
   day and dusk, to /tmp/maps/cb_*.png. Software GL runs at about 3 FPS, so give it a few minutes.
