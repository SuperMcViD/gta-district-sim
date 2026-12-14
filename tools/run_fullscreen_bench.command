#!/bin/bash
# Double-click in Finder to run the Iron Bay fullscreen bench (about 10 min). Written by Claude, Dec 13 2026.
# Same as typing: bash ~/gta-district-sim/tools/iron_bay_bench_suite.sh fullscreen
cd "$HOME/gta-district-sim" || exit 2
bash "$HOME/gta-district-sim/tools/iron_bay_bench_suite.sh" fullscreen
echo
echo "Bench finished. You can close this window."
