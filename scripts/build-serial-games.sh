#!/usr/bin/env bash
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
cache=$(printenv TINY_CACHE || printf '%s/.cache/tiny-serial' "$HOME")
cc="$cache/tool/bin/i686-linux-gcc"
[[ -x "$cc" ]] || { echo "Missing pinned i686 toolchain at $cc; run a profile build first." >&2; exit 1; }
out="$repo/dist/games"
if [[ $# -gt 0 ]]; then out="$1"; fi
mkdir -p "$out"
for game in mini2048 matrix; do
    "$cc" -Os -static -s -march=i486 -Wl,--build-id=none \
        -ffile-prefix-map="$repo"=. \
        -o "$out/$game.elf" "$repo/experiments/minimal-userspace/games/$game.c"
done
"$cc" -Os -static -s -march=i486 -Wl,--build-id=none \
    -ffile-prefix-map="$repo"=. \
    -o "$out/snake.elf" "$repo/experiments/minimal-userspace/snake.c"
"$cc" -Os -static -s -march=i486 -Wl,--build-id=none \
    -ffile-prefix-map="$repo"=. \
    -o "$out/donut.elf" "$repo/experiments/minimal-userspace/games/donut.c" -lm
"$cc" -Os -static -s -march=i486 -Wl,--build-id=none \
    -ffile-prefix-map="$repo"=. \
    -o "$out/upload-probe.elf" "$repo/experiments/minimal-userspace/upload-probe.c"
(cd "$out"; sha256sum mini2048.elf matrix.elf snake.elf donut.elf upload-probe.elf > SHA256SUMS)
wc -c "$out/mini2048.elf" "$out/matrix.elf" "$out/snake.elf" "$out/donut.elf" "$out/upload-probe.elf"
