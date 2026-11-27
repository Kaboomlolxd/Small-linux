#!/usr/bin/env bash
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
cache=${TINY_CACHE:-"$HOME/.cache/tiny-serial"}
cc="$cache/tool/bin/i686-linux-gcc"
[[ -x $cc ]] || { echo "Missing pinned i686 toolchain at $cc; build a profile first." >&2; exit 1; }
out=${1:-"$repo/dist/desktop-apps"}
mkdir -p "$out"
flags=(-Os -static -s -march=i486 -DVGA_CONSOLE -Wl,--build-id=none "-ffile-prefix-map=$repo=.")
"$cc" "${flags[@]}" -o "$out/snake.elf" "$repo/experiments/minimal-userspace/snake.c"
"$cc" "${flags[@]}" -o "$out/matrix.elf" "$repo/experiments/minimal-userspace/games/matrix.c"
"$cc" "${flags[@]}" -o "$out/mini2048.elf" "$repo/experiments/minimal-userspace/games/mini2048.c"
"$cc" "${flags[@]}" -o "$out/donut.elf" "$repo/experiments/minimal-userspace/games/donut.c" -lm
(cd "$out"; sha256sum snake.elf matrix.elf mini2048.elf donut.elf > SHA256SUMS)
wc -c "$out/snake.elf" "$out/matrix.elf" "$out/mini2048.elf" "$out/donut.elf"
