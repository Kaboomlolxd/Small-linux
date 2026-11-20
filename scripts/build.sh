#!/usr/bin/env bash
# Run on x86_64 Linux. Keep compiler paths on a native Linux filesystem.
set -euo pipefail
umask 022
repo=$(cd "$(dirname "$0")/.." && pwd)
profile=${1:-baseline}
[[ $profile == baseline ]] || { echo "Unknown profile: $profile" >&2; exit 2; }
cache=${TINY_CACHE:-"$HOME/.cache/tiny-serial"}
work=${TINY_WORK:-"$cache/work"}
dest=${TINY_OUT:-"$repo/images"}/$profile
jobs=${JOBS:-$(nproc)}
[[ $work != *" "* && $cache != *" "* && $cache == /* && $work == /* ]] || { echo "Use absolute Linux build/cache paths without spaces" >&2; exit 2; }
export PATH=/usr/local/bin:/usr/bin:/bin LC_ALL=C TZ=UTC
export SOURCE_DATE_EPOCH=1704067200 KBUILD_BUILD_USER=tiny KBUILD_BUILD_HOST=serial
export KBUILD_BUILD_VERSION=1 KBUILD_BUILD_TIMESTAMP="Mon Jan  1 00:00:00 UTC 2024"
export ARCH=i386 LOCALVERSION=
mkdir -p "$cache/downloads" "$cache/src" "$work" "$dest"
fetch() {
    local url=$1 sha=$2 name=${1##*/}
    (cd "$cache/downloads"
     if [[ ! -f $name ]]; then
         curl --fail --location --retry 3 "$url" -o "$name.part"
         mv "$name.part" "$name"
     fi
     echo "$sha  $name" | sha256sum -c -)
}
kernel=linux-6.1.192
bb=busybox-1.38.0
sdk=x86-i686--musl--stable-2025.08-1
fetch "https://cdn.kernel.org/pub/linux/kernel/v6.x/$kernel.tar.xz" 1e88e317e20dbc79a2cb9e3d9667e908b262d12e76eb66eed894c5460eb87fca
fetch "https://busybox.net/downloads/$bb.tar.bz2" 34f9ea6ff8636f2c9241153b9114eefa9e65674a45318ae1ef95bb5f31c53bb2
fetch "https://toolchains.bootlin.com/downloads/releases/toolchains/x86-i686/tarballs/$sdk.tar.xz" 3a340ebc386a057f5ddb24d8f4bbde07d2c013c99cebc02ac38565e2849bfda0
ks=$cache/src/$kernel
bs=$cache/src/$bb
[[ -f $ks/Makefile ]] || tar -C "$cache/src" -xf "$cache/downloads/$kernel.tar.xz"
[[ -f $bs/Makefile ]] || tar -C "$cache/src" -xf "$cache/downloads/$bb.tar.bz2"
if [[ ! -f $cache/tool/bin/i686-linux-gcc ]]; then
    mkdir -p "$cache/tool"
    tar -C "$cache/tool" --strip-components=1 -xf "$cache/downloads/$sdk.tar.xz"
fi
export CROSS_COMPILE=$cache/tool/bin/i686-linux-
cd "$work"
mkdir -p bb kernel
cp "$repo/config/busybox.config" bb.fragment
bmake() { make -C "$bs" O="$work/bb" "$@"; }
bmake allnoconfig
"$ks/scripts/kconfig/merge_config.sh" -m -O bb bb/.config bb.fragment
bmake oldconfig < <(yes '')
# Prevent kbuild from discovering a parent repository or baking in paths.
bmake -j"$jobs" EXTRA_CFLAGS="-ffile-prefix-map=$bs=. -ffile-prefix-map=$work=." busybox
"${CROSS_COMPILE}strip" -o busybox.elf bb/busybox
touch -d "@$SOURCE_DATE_EPOCH" busybox.elf
cc -O2 "$ks/usr/gen_init_cpio.c" -o gen_init_cpio
./gen_init_cpio -t "$SOURCE_DATE_EPOCH" "$repo/config/rootfs.list" > rootfs.cpio
gzip -9nc rootfs.cpio > "$dest/rootfs.cpio.gz"

kmake() { make -C "$ks" O="$work/kernel" "$@"; }
kmake tinyconfig
cp "$repo/config/kernel.config" kernel.fragment
cp "$repo/config/$profile.config" profile.fragment
"$ks/scripts/kconfig/merge_config.sh" -m -O kernel kernel/.config kernel.fragment profile.fragment
kmake olddefconfig
kmake -j"$jobs" bzImage
cp kernel/arch/x86/boot/bzImage "$dest/bzImage"
cp bb/.config "$dest/busybox.config"
cp kernel/.config "$dest/kernel.config"
(cd "$dest"; sha256sum bzImage rootfs.cpio.gz > SHA256SUMS; wc -c bzImage rootfs.cpio.gz)
