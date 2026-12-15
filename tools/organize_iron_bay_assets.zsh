#!/usr/bin/env zsh
set -euo pipefail

SRC_DIR="$HOME/Desktop/Iron Bay"
DEST_ROOT="$HOME/gta-district-sim/art_refs"
BATCH_ROOT="$DEST_ROOT/IronBay_50_Images"
EXTRA_ROOT="$DEST_ROOT/extra_refs"

if [[ ! -d "$SRC_DIR" ]]; then
  echo "ERROR: Missing source directory: $SRC_DIR"
  exit 1
fi

mkdir -p \
  "$BATCH_ROOT/batch1_facades" \
  "$BATCH_ROOT/batch2_streets_props" \
  "$BATCH_ROOT/batch3_vehicles" \
  "$BATCH_ROOT/batch4_nightlife_venues" \
  "$BATCH_ROOT/batch5_lighting_weather_ui" \
  "$EXTRA_ROOT/remaining_uploads" \
  "$DEST_ROOT/cutscenes/m01_coastal_drop_to_m02" \
  "$DEST_ROOT/cutscenes/m02_to_m03_harbor_getaway"

echo "=== Auditing ~/Desktop/Iron Bay ==="
find "$SRC_DIR" -maxdepth 3 -type f | sort | head -n 100
echo "Total files found: $(find "$SRC_DIR" -type f | wc -l | tr -d ' ')"

move_numbered_batch() {
  local start_num=$1
  local end_num=$2
  local target_dir=$3
  local idx=$start_num
  while (( idx <= end_num )); do
    local padded=$(printf "%02d" "$idx")
    local match=$(find "$SRC_DIR" -type f -name "iron_bay_${padded}.png" | head -n 1)
    if [[ -n "$match" ]]; then
      mv -n "$match" "$target_dir/"
    else
      echo "MISSING: iron_bay_${padded}.png"
    fi
    (( idx++ ))
  done
}

move_numbered_batch  1 10 "$BATCH_ROOT/batch1_facades"
move_numbered_batch 11 20 "$BATCH_ROOT/batch2_streets_props"
move_numbered_batch 21 30 "$BATCH_ROOT/batch3_vehicles"
move_numbered_batch 31 40 "$BATCH_ROOT/batch4_nightlife_venues"
move_numbered_batch 41 50 "$BATCH_ROOT/batch5_lighting_weather_ui"

for key_shot in "cb_street_x258_dusk.png" "cb_aerial_sw_day.png"; do
  found=$(find "$SRC_DIR" -type f -name "$key_shot" | head -n 1)
  if [[ -n "$found" ]]; then
    mv -n "$found" "$EXTRA_ROOT/"
    echo "Staged $key_shot -> $EXTRA_ROOT/"
  else
    echo "NOT FOUND IN DESKTOP FOLDER YET: $key_shot"
  fi
done

find "$SRC_DIR" -type f \( -iname "*.png" -o -iname "*.jpg" -o -iname "*.jpeg" -o -iname "*.webp" \) \
  -exec mv -n {} "$EXTRA_ROOT/remaining_uploads/" \;

echo "=== Summary Counts ==="
for d in \
  "$BATCH_ROOT/batch1_facades" \
  "$BATCH_ROOT/batch2_streets_props" \
  "$BATCH_ROOT/batch3_vehicles" \
  "$BATCH_ROOT/batch4_nightlife_venues" \
  "$BATCH_ROOT/batch5_lighting_weather_ui" \
  "$EXTRA_ROOT" \
  "$EXTRA_ROOT/remaining_uploads"
do
  count=$(find "$d" -maxdepth 1 -type f | wc -l | tr -d ' ')
  echo "$d : $count files"
done
