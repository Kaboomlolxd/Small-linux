#!/usr/bin/env bash
# Supplemental test only: deliver a temporary test program at boot.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
img=$(realpath "${1:?pass a 486 image directory}")
t=$(mktemp -d)
trap 'rm -rf -- "$t"' EXIT
as --32 "$repo/experiments/kernel-elf/text-cuts/x87-check.S" -o "$t/check.o"
ld -m elf_i386 -s -o "$t/x87-check" "$t/check.o"
(cd "$t"; printf '%s\n' x87-check | cpio -o --quiet -H newc > tests.cpio)
python3 "$repo/scripts/smoke.py" "$img" --ram 8 --cpu 486 --x87-test-initrd "$t/tests.cpio"
