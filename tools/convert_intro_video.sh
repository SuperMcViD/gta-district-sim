#!/bin/bash
# Convert any .mp4 / .mov / .webm video into Godot 4.8-native Ogg Theora (.ogv) for Iron Bay's intro.
# Usage: bash ~/gta-district-sim/tools/convert_intro_video.sh /path/to/your_video.mp4
set -euo pipefail
if [ $# -lt 1 ]; then
  echo "Usage: bash tools/convert_intro_video.sh <input_video.mp4>"
  exit 2
fi
INPUT="$1"
if [ ! -f "$INPUT" ]; then
  echo "Input file not found: $INPUT"
  exit 2
fi
if ! command -v ffmpeg >/dev/null 2>&1; then
  echo "ffmpeg not found. Install it with: brew install ffmpeg"
  exit 2
fi
PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$PROJECT_DIR/assets/video/intro.ogv"
mkdir -p "$PROJECT_DIR/assets/video"
ffmpeg -y -i "$INPUT" \
  -vf "scale=1920:1080:force_original_aspect_ratio=decrease,pad=1920:1080:(ow-iw)/2:(oh-ih)/2" \
  -c:v libtheora -q:v 8 \
  -c:a libvorbis -q:a 5 \
  "$OUT"
echo "Ready! Saved Iron Bay intro video to: $OUT"
