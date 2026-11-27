#!/usr/bin/env bash
set -euo pipefail
umask 022
repo=$(cd "$(dirname "$0")/.." && pwd)
cache=${TINY_CACHE:-"$HOME/.cache/tiny-serial"}
cc="$cache/tool-x86-64/bin/x86_64-linux-gcc"
[[ -x $cc ]] || { echo 'Run scripts/build-uefi-desktop.sh to fetch the pinned toolchain.' >&2; exit 1; }
out=${1:-"$repo/dist/uefi-apps"}
src="$repo/experiments/minimal-userspace"
mkdir -p "$out"
flags=(-Os -static -s -march=x86-64 -DVGA_CONSOLE -Wl,--build-id=none "-ffile-prefix-map=$repo=.")
"$cc" "${flags[@]}" -o "$out/snake.elf" "$src/snake.c"
"$cc" "${flags[@]}" -o "$out/matrix.elf" "$src/games/matrix.c"
"$cc" "${flags[@]}" -o "$out/mini2048.elf" "$src/games/mini2048.c"
"$cc" "${flags[@]}" -o "$out/donut.elf" "$src/games/donut.c" -lm
for game in plasma pong; do
    "$cc" "${flags[@]}" -DTINY_EFI_FB "-DFB_DEFAULT_GAME=\"$game\"" \
        -o "$out/$game.elf" "$src/games/vga-retro.c" -lm
done
(cd "$out" && sha256sum donut.elf matrix.elf mini2048.elf plasma.elf pong.elf snake.elf > SHA256SUMS)
wc -c "$out/"*.elf
