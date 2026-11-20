#!/usr/bin/env bash
# Build in freshly unpacked source/SDK/object directories; compare and then boot.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
profile=${1:-release}
original=$repo/images/$profile
[[ -f $original/SHA256SUMS ]] || { echo "No reference for $profile" >&2; exit 2; }
cache=${TINY_CACHE:-"$HOME/.cache/tiny-serial"}
mkdir -p "$cache"
scratch=$(mktemp -d "$cache/rebuild.XXXXXXXX")
# Keep the scratch build so a mismatch can be inspected.
echo "Independent build: $scratch"
mkdir -p "$scratch/cache/downloads"
for f in "$cache"/downloads/*.tar.*; do
    if [[ -f $f ]]; then cp -l "$f" "$scratch/cache/downloads/" || cp "$f" "$scratch/cache/downloads/"; fi
done
TINY_CACHE="$scratch/cache" TINY_WORK="$scratch/objects" TINY_OUT="$scratch/out" \
    bash "$repo/scripts/build.sh" "$profile"
rebuilt=$scratch/out/$profile
(cd "$rebuilt"; sha256sum -c "$original/SHA256SUMS")
for f in kernel.config busybox.config sizes.json; do cmp "$original/$f" "$rebuilt/$f"; done
python3 "$repo/scripts/smoke.py" "$rebuilt"
echo "PASS: independent build matches reference payload, configs and measurements"
