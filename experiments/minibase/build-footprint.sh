#!/usr/bin/env bash
set -euo pipefail
umask 022

profile=$(cd -- "$(dirname -- "$0")" && pwd)
repo=$(cd -- "$profile/../.." && pwd)
mode=${1:-}
case "$mode" in
    core|nolibc-tools|single-init) ;;
    *) echo "Usage: $0 {core|nolibc-tools|single-init} [OUTPUT]" >&2; exit 2 ;;
esac
out=$(realpath -m -- "${2:-"$repo/dist/footprint/$mode"}")
cache=$(realpath -m -- "${MINIBASE_CACHE:-"$HOME/.cache/small-linux-minibase"}")
[[ $cache != *[[:space:]]* ]] || { echo 'Use a Linux cache path without spaces.' >&2; exit 2; }
jobs=${JOBS:-$(nproc)}
version=6.18.65
archive="$cache/linux-$version.tar.xz"
hash=c92606f956f09dc50b5a0e2af9e86763fce27ada1647de97f8d1ac8cfc95801d
source="$cache/linux-$version"
root="$cache/footprint-$mode-userspace"
build="$cache/footprint-small"
[[ $mode != core ]] || build="$cache/footprint-core"

mkdir -p -- "$cache" "$build" "$root/bin" "$out"
exec 9>"$cache/footprint-$mode.lock"
flock 9
(
    exec 8>"$cache/build.lock"
    flock 8
    if [[ ! -f $archive ]]; then
        curl -fL --retry 2 -o "$archive.part" "https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-$version.tar.xz"
        printf '%s  %s\n' "$hash" "$archive.part" | sha256sum --check
        mv -- "$archive.part" "$archive"
    fi
    printf '%s  %s\n' "$hash" "$archive" | sha256sum --check
    if [[ ! -f $source/Makefile ]]; then
        tar -xf "$archive" -C "$cache"
    fi
)

export SOURCE_DATE_EPOCH=1795737600
export KBUILD_BUILD_TIMESTAMP="$(date -u -d "@$SOURCE_DATE_EPOCH")"
export KBUILD_BUILD_USER=builder KBUILD_BUILD_HOST=small-linux KBUILD_BUILD_VERSION=1

if [[ $mode == core ]]; then
    bash "$profile/build-userspace.sh" "$root" core
else
    cc=${NOLIBC_CC:-gcc}
    flags=(-m32 -march=i486 -Oz -static -nostdlib -ffreestanding -fno-pie -no-pie -fno-stack-protector
           -fno-asynchronous-unwind-tables -ffunction-sections -fdata-sections
           -Wl,--gc-sections,--build-id=none,-z,noseparate-code -s -I"$source/tools/include/nolibc")
    if [[ $mode == nolibc-tools ]]; then
        "$cc" "${flags[@]}" -DTINYBOX_NOLIBC "$repo/experiments/minimal-userspace/tinybox.c" -o "$root/init"
    else
        payload=()
        if [[ -n ${SINGLE_PAYLOAD:-} ]]; then
            payload=(-DSINGLE_EXTERNAL_PAYLOAD "$(realpath -e -- "$SINGLE_PAYLOAD")")
        fi
        "$cc" "${flags[@]}" "$profile/single-init.c" "${payload[@]}" -o "$root/init"
    fi
    cat > "$root/rootfs.list" <<EOF
dir /dev 755 0 0
nod /dev/console 600 0 0 c 5 1
file /init $root/init 755 0 0
EOF
    if [[ $mode == nolibc-tools ]]; then
        cat >> "$root/rootfs.list" <<EOF
dir /bin 755 0 0
slink /bin/cat /init 777 0 0
slink /bin/wc /init 777 0 0
EOF
    fi
fi

while read -r kind destination input attributes; do
    [[ $kind != file ]] || touch -d "@$SOURCE_DATE_EPOCH" -- "$input"
done < "$root/rootfs.list"
cc -O2 "$source/usr/gen_init_cpio.c" -o "$root/gen_init_cpio"
"$root/gen_init_cpio" -t "$SOURCE_DATE_EPOCH" "$root/rootfs.list" > "$root/rootfs.cpio"

# The two nolibc builds share a kernel configuration and differ only in initramfs.
exec 7>"$build/kernel.lock"
flock 7
cp -- "$root/rootfs.cpio" "$build/rootfs.cpio"
if [[ $mode == core ]]; then
    cat "$profile/kernel.fragment" "$profile/footprint-core.fragment" > "$build/fragment"
    printf 'CONFIG_PRINTK=y\nCONFIG_LOG_BUF_SHIFT=14\n' >> "$build/fragment"
else
    sed '/^CONFIG_\(PROC_FS\|SIGNALFD\|COMPAT_32BIT_TIME\)=/d' "$profile/kernel.fragment" > "$build/fragment"
    printf 'CONFIG_BASE_SMALL=y\nCONFIG_SLUB_TINY=y\n' >> "$build/fragment"
fi
printf 'CONFIG_INITRAMFS_SOURCE="%s"\n' "$build/rootfs.cpio" >> "$build/fragment"
make -C "$source" ARCH=i386 O="$build" KCONFIG_ALLCONFIG="$build/fragment" allnoconfig
if [[ $mode == core ]]; then
    for option in ATH9K_PCI MAC80211_HWSIM SYSFS EPOLL SIGNALFD; do
        grep -qx "CONFIG_$option=y" "$build/.config"
    done
fi
make -C "$source" ARCH=i386 O="$build" -j"$jobs" bzImage
cp -- "$build/arch/x86/boot/bzImage" "$out/"
cp -- "$build/.config" "$out/kernel.config"
cp -- "$root/rootfs.cpio" "$out/rootfs.cpio"
if [[ $mode == core ]]; then
    cp -- "$root/Minibase-COPYING" "$out/"
fi
xz -T1 --check=crc32 -6 -c -- "$out/rootfs.cpio" > "$out/rootfs.cpio.xz"
(
    cd -- "$out"
    sha256sum bzImage rootfs.cpio rootfs.cpio.xz > SHA256SUMS
    stat -c '%s %n' rootfs.cpio rootfs.cpio.xz bzImage
)
