#!/bin/bash
# Iron Bay upgrade items 1-2: prove the pre-P0 backup restores, then make a local Git baseline.
# Run once in Terminal:  bash ~/gta-district-sim/tools/git_baseline.sh
# Optional argument: a different archive path. Nothing is uploaded anywhere.
set -u
PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ARCHIVE="${1:-$HOME/gta-district-sim_pre_p0_20261213_0010.tar.gz}"
TAG="baseline-2026-12-13"

if [ -d "$PROJECT_DIR/.git" ]; then
  echo "Already a Git repository. Nothing changed."; exit 0
fi
if ! command -v git >/dev/null 2>&1; then
  echo "git is not installed. Run: xcode-select --install   then run this script again."; exit 1
fi

echo "1/4  Test-restoring $ARCHIVE into a temporary folder..."
if [ ! -f "$ARCHIVE" ]; then echo "     Archive not found. Stopping."; exit 1; fi
TMP="$(mktemp -d /tmp/ironbay_restore.XXXXXX)"
if ! tar -xzf "$ARCHIVE" -C "$TMP" 2>"$TMP.err"; then
  echo "     Extraction FAILED (see $TMP.err). Stopping: fix the backup before anything else."; exit 1
fi
PG="$(find "$TMP" -maxdepth 3 -name project.godot | head -1)"
COUNT="$(find "$TMP" -type f | wc -l | tr -d ' ')"
if [ -z "$PG" ]; then
  echo "     Extracted $COUNT files but found no project.godot. Stopping."; exit 1
fi
echo "     OK: $COUNT files restored, project.godot at ${PG#$TMP/}"
echo "     Optional: open that copy in Godot before this script deletes it. Press Return to continue."
read -r _
rm -rf "$TMP" "$TMP.err"

echo "2/4  Checking .gitignore..."
if [ ! -f "$PROJECT_DIR/.gitignore" ]; then
  printf '.godot/\nlogs/\nbuild/\nbackups/\n.DS_Store\n*.tmp\n' > "$PROJECT_DIR/.gitignore"
  echo "     Created a minimal .gitignore."
else
  echo "     Using the existing .gitignore."
fi

echo "3/4  Creating the local repository and baseline commit (large assets take a minute)..."
cd "$PROJECT_DIR" || exit 1
git init -q
if [ -z "$(git config user.name)" ]; then git config user.name "Richard McLean"; fi
if [ -z "$(git config user.email)" ]; then
  git config user.email "iron-bay@localhost"   # placeholder for this local-only repo
fi
git add -A
git commit -q -m "Baseline before Phase A (Dec 13 2026)"
git tag "$TAG"

echo "4/4  Done: $(git rev-parse --short HEAD) tagged $TAG, $(git ls-files | wc -l | tr -d ' ') files tracked."
echo "     Roll back any later change with:  git checkout $TAG -- <file>"
echo "     Note: some tree .bin files exceed 100 MB. Keep this repo local or use Git LFS before pushing anywhere."
