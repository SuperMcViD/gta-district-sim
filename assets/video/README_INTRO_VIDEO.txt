Iron Bay Intro Video Folder (v2.0)
==================================

How it works:
1. By default (when this folder has no intro.ogv), Iron Bay plays its built-in
   7.5-second widescreen in-engine aerial flyover intro with the IRON BAY title card.
2. To play your own custom intro video (e.g., an AI-generated trailer or NotebookLM
   intro clip), place an Ogg Theora (.ogv) video right here named:

       assets/video/intro.ogv

3. Have an .mp4 or .mov file instead? Convert it in one Terminal command:

       cd ~/gta-district-sim
       bash tools/convert_intro_video.sh ~/Desktop/my_intro.mp4

Controls:
- Press any key, click, or press any gamepad button to skip at any time.
- Pass `-- --skip-intro` to Godot to skip automatically.
- Automated tools (`iron_bay_gate.sh`, `iron_bay_bench.sh`) skip the intro automatically.
