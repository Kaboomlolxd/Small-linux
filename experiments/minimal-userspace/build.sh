#!/usr/bin/env bash
set -euo pipefail
repo=$(cd "$(dirname "$0")/../.." && pwd)
cache=${TINY_CACHE:-"$HOME/.cache/tiny-serial"}
out=${1:-"$cache/minimal-userspace"}
mkdir -p "$out/bin"
cc="$cache/tool/bin/i686-linux-gcc"
"$cc" -Oz -flto -ffunction-sections -fdata-sections -fno-ident \
    -Wl,--gc-sections -static -s \
    "$repo/experiments/minimal-userspace/tinybox.c" -o "$out/bin/tinybox"
ln -sf tinybox "$out/bin/sh"
ln -sf tinybox "$out/bin/cat"
ln -sf tinybox "$out/bin/wc"
file "$out/bin/tinybox"
stat -c '%s bytes %n' "$out/bin/tinybox"
