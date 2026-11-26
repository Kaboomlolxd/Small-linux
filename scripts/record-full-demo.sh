#!/usr/bin/env bash
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
image=${1:-"$repo/experiments/kernel-elf/elf-486-netdemo"}
ram=${RAM:-6}
[[ -f $image/bzImage ]] || { echo "Boot image not found: $image/bzImage" >&2; exit 2; }
python3 "$repo/scripts/smoke.py" "$image" --ram "$ram" --cpu 486 \
    --full-demo --try-internet --live
