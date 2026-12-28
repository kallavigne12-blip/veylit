#!/bin/zsh
# Builds our app: copies the repository, puts our name on the copy, and runs Veylit's own build there.
# The finished disk image lands in this repository's out/ folder.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$(pwd)"
source "$ROOT/brand.env"

if [ ! -f third_party/mediaremote-adapter/CMakeLists.txt ]; then
  git submodule update --init --recursive
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/island-build.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
rsync -a --exclude .git --exclude build --exclude dist --exclude out "$ROOT/" "$WORK/"
python3 "$ROOT/scripts/brand.py" "$WORK" "$APP_NAME" "$BUNDLE_ID"
( cd "$WORK" && ./scripts/build.sh )

mkdir -p "$ROOT/out"
cp "$WORK/$APP_NAME.dmg" "$ROOT/out/"
ls -lh "$ROOT/out"
