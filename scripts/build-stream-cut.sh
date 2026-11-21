#!/usr/bin/env bash
# Rebuild an isolated experiment from the pinned tarball and the release's exact cpio.
set -euo pipefail
umask 022
repo=$(cd "$(dirname "$0")/.." && pwd)
mode=${1:-both-cut}
elf_stage=0
case "$mode" in
    release-tuned|perf-t1|perf-tuned|perf-cut|both-cut) ;;
    elf-gc) elf_stage=1 ;;
    elf-rounds) elf_stage=2 ;;
    elf-small) elf_stage=3 ;;
    elf-indexed) elf_stage=4 ;;
    *) echo "Unknown experiment: $mode" >&2; exit 2 ;;
esac
export PATH=/usr/local/bin:/usr/bin:/bin LC_ALL=C TZ=UTC
unset XZ_DEFAULTS XZ_OPT KCONFIG_CONFIG KCONFIG_ALLCONFIG MAKEFLAGS
cache=${TINY_CACHE:-"$HOME/.cache/tiny-serial"}
[[ $cache == /* && $cache != *" "* ]] || { echo 'Use an absolute native Linux cache path without spaces' >&2; exit 2; }
release_work=${TINY_WORK:-"$cache/work"}
out=$(realpath -m "${2:-"$repo/dist/stream-cut/$mode"}")
mkdir -p "$cache"
t=$(mktemp -d "$cache/stream-build.XXXXXXXX")
echo "Build tree: $t"
if [[ ! -f $release_work/rootfs.cpio || ! -x $cache/tool/bin/i686-linux-gcc ]]; then
    TINY_OUT="$t/bootstrap" bash "$repo/scripts/build.sh" release
fi
check() { printf '%s  %s\n' "$1" "$2" | sha256sum -c -; }
archive="$cache/downloads/linux-6.1.192.tar.xz"
check 1e88e317e20dbc79a2cb9e3d9667e908b262d12e76eb66eed894c5460eb87fca "$archive"
check b58c49ad4e7ea83e6f008567916c8f8062e00dd2db72b248f1a81aae099c6e1f "$release_work/rootfs.cpio"
mkdir -p "$t/src" "$t/kernel"
tar -xf "$archive" --strip-components=1 -C "$t/src"
cp "$repo/images/release/kernel.config" "$t/kernel/.config"
cp "$release_work/rootfs.cpio" "$t/kernel/rootfs.cpio"
if [[ $mode != release-tuned ]]; then
    (cd "$t/src"; git apply --no-index "$repo/experiments/stream-cut/x86-optional-perf.patch")
    "$t/src/scripts/config" --file "$t/kernel/.config" -e X86_TINY_NO_PERF -d PERF_EVENTS
fi
if [[ $mode == *-cut ]] || ((elf_stage)); then
    (cd "$t/src"; git apply --no-index "$repo/experiments/stream-cut/omit-section-headers.patch")
fi
export ARCH=i386 CROSS_COMPILE="$cache/tool/bin/i686-linux-" LOCALVERSION=
export SOURCE_DATE_EPOCH=1704067200 KBUILD_BUILD_USER=tiny KBUILD_BUILD_HOST=serial
export KBUILD_BUILD_VERSION=1 KBUILD_BUILD_TIMESTAMP="Mon Jan  1 00:00:00 UTC 2024"
if [[ $mode == both-cut ]] || ((elf_stage)); then
    check 945376c3f1bc3c754bb7081310a06d68528abe87d03bb258b00dabbfdf4c67bd "$release_work/busybox.elf"
    "${CROSS_COMPILE}objcopy" --strip-section-headers "$release_work/busybox.elf" "$t/busybox.elf"
    python3 "$repo/scripts/measure-stream.py" --compare-userspace "$release_work/busybox.elf" "$t/busybox.elf"
    touch -d "@$SOURCE_DATE_EPOCH" "$t/busybox.elf"
    cc -O2 "$t/src/usr/gen_init_cpio.c" -o "$t/gen_init_cpio"
    (cd "$t"; ./gen_init_cpio -t "$SOURCE_DATE_EPOCH" "$repo/config/rootfs.list" > kernel/rootfs.cpio)
fi
if ((elf_stage)); then
    check f5167af670d3fecb0703524e97aa9b5a283c754b12856f78f012d867c054857e "$t/kernel/rootfs.cpio"
    patches=(01-link-gc 02-share-hash-rounds 03-fold-known-answers 04-index-decoder-tables)
    for name in "${patches[@]:0:elf_stage}"; do
        (cd "$t/src"; git apply --no-index "$repo/experiments/kernel-elf/patches/$name.patch")
    done
    "$t/src/scripts/config" --file "$t/kernel/.config" -e X86_TINY_GC -e LD_DEAD_CODE_DATA_ELIMINATION
fi
if [[ $mode == perf-t1 ]]; then
    encoder="xz -T1"
else
    # Kbuild appends its own --lzma2 argument, so replace that invocation
    # with the measured recipe. Kbuild itself still writes the size trailer.
    cat > "$t/encoder" <<'EOF'
#!/bin/sh
set -eu
[ "$*" = "--check=crc32 --x86 --lzma2=,dict=32MiB" ]
exec xz -c -T1 --check=crc32 --x86 --lzma2=preset=9e,dict=2MiB,lc=4,pb=0
EOF
    chmod +x "$t/encoder"
    encoder="$t/encoder"
fi
kmake() { make -C "$t/src" O="$t/kernel" KCFLAGS=-Oz XZ="$encoder" "$@"; }
kmake olddefconfig
if ((elf_stage)); then
    grep -Fxq 'CONFIG_X86_TINY_GC=y' "$t/kernel/.config"
    grep -Fxq 'CONFIG_LD_DEAD_CODE_DATA_ELIMINATION=y' "$t/kernel/.config"
fi
if [[ $mode != release-tuned ]]; then
    grep -Fxq '# CONFIG_PERF_EVENTS is not set' "$t/kernel/.config"
    grep -Fxq 'CONFIG_INSTRUCTION_DECODER=y' "$t/kernel/.config"
fi
kmake -j"${JOBS:-$(nproc)}" bzImage
"${CROSS_COMPILE}objcopy" -R .comment -S "$t/kernel/vmlinux" "$t/ordinary.elf"
mkdir -p "$out"
python3 "$repo/scripts/measure-stream.py" "$t/kernel" "$t/ordinary.elf" > "$out/sizes.json"
cp "$t/kernel/arch/x86/boot/bzImage" "$out/bzImage"
if [[ $mode == both-cut ]] || ((elf_stage)); then
    # Strip Kbuild's four-byte length trailer to export an ordinary standalone XZ file.
    head -c -4 "$t/kernel/arch/x86/boot/compressed/vmlinux.bin.xz" > "$out/kernel.elf.xz"
    if [[ $mode == elf-indexed ]]; then
        cp "$t/kernel/arch/x86/boot/compressed/vmlinux.bin" "$out/kernel.elf"
        (cd "$out"; sha256sum bzImage kernel.elf.xz kernel.elf > SHA256SUMS)
    else
        (cd "$out"; sha256sum bzImage kernel.elf.xz > SHA256SUMS)
    fi
else
    (cd "$out"; sha256sum bzImage > SHA256SUMS)
fi
python3 "$repo/scripts/smoke.py" "$out" --ram 4 --log "$out/serial.txt"
cat "$out/sizes.json"
