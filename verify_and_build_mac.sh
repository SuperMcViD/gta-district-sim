#!/bin/zsh
setopt NO_BANG_HIST NO_MONITOR
set -uo pipefail
PROJECT_DIR="$HOME/gta-district-sim"
cd "$PROJECT_DIR"
source "$PROJECT_DIR/tools/progress_ui.zsh"

run_with_heartbeat 25 "Running prelint_iron_bay.py" 25 python3 "$PROJECT_DIR/tools/prelint_iron_bay.py"
run_with_heartbeat 55 "Running Godot 4.8 headless verification" 45 /Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PROJECT_DIR" --quit-after 30

TMPL_DIR="$HOME/Library/Application Support/Godot/export_templates/4.8.stable"
if [[ -d "$TMPL_DIR" ]]; then
  mkdir -p "$PROJECT_DIR/build/macos"
  run_with_heartbeat 85 "Exporting standalone IronBay.app" 120 /Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PROJECT_DIR" --export-release "macOS" "$PROJECT_DIR/build/macos/IronBay.app"
  echo "Built: $PROJECT_DIR/build/macos/IronBay.app"
else
  draw_bar 85 "Export templates for 4.8.stable not installed yet (skipping .app export)"
  echo "  To enable IronBay.app export: open Godot -> Editor -> Manage Export Templates -> Download and Install, then run ./verify_and_build_mac.sh"
fi

notify_all_done "Iron Bay" "Verification and build check are 100 percent complete."
