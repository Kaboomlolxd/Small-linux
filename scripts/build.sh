#!/usr/bin/env bash
# Run on x86_64 Linux. Keep compiler paths on a native Linux filesystem.
set -euo pipefail
umask 022
repo=$(cd "$(dirname "$0")/.." && pwd)
profile=${1:-release}
case $profile in
    baseline|xz) layout=external; fragments=("$profile");;
    embedded) layout=embedded; fragments=(embedded);;
    tuned|hush|oz|release) layout=embedded; fragments=(embedded tuned);;
    *) echo "Unknown profile: $profile" >&2; exit 2;;
esac
cache=${TINY_CACHE:-"$HOME/.cache/tiny-serial"}
work=${TINY_WORK:-"$cache/work"}
dest=$(realpath -m "${TINY_OUT:-"$repo/dist/images"}/$profile")
jobs=${JOBS:-$(nproc)}
[[ $work != *" "* && $cache != *" "* && $cache == /* && $work == /* ]] || { echo "Use absolute Linux build/cache paths without spaces" >&2; exit 2; }
export PATH=/usr/local/bin:/usr/bin:/bin LC_ALL=C TZ=UTC
unset XZ_OPT XZ_DEFAULTS GZIP KCONFIG_CONFIG KCONFIG_ALLCONFIG
export SOURCE_DATE_EPOCH=1704067200 KBUILD_BUILD_USER=tiny KBUILD_BUILD_HOST=serial
export KBUILD_BUILD_VERSION=1 KBUILD_BUILD_TIMESTAMP="Mon Jan  1 00:00:00 UTC 2024"
export ARCH=i386 LOCALVERSION=
mkdir -p "$cache/downloads" "$cache/src" "$work" "$dest"
fetch() {
    local url=$1 sha=$2 name=${1##*/}
    (cd "$cache/downloads"
     if [[ ! -f $name ]]; then
         curl --fail --location --retry 3 "$url" -o "$name.part"
         echo "$sha  $name.part" | sha256sum -c -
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
unpack() {
    local target=$1 archive=$2 stage
    if [[ ! -d $target ]]; then
        stage=$(mktemp -d "$cache/unpack.XXXXXXXX")
        tar --strip-components=1 -C "$stage" -xf "$cache/downloads/$archive"
        mv -T "$stage" "$target"
    fi
}
unpack "$ks" "$kernel.tar.xz"
unpack "$bs" "$bb.tar.bz2"
unpack "$cache/tool" "$sdk.tar.xz"
export CROSS_COMPILE=$cache/tool/bin/i686-linux-
cd "$work"
mkdir -p bb kernel
cp "$repo/config/busybox.config" bb.fragment
bmake() { make -C "$bs" O="$work/bb" "$@"; }
bmake allnoconfig
bfrags=(bb.fragment)
if [[ $profile == hush || $profile == oz || $profile == release ]]; then
    cp "$repo/config/hush.config" hush.fragment
    bfrags+=(hush.fragment)
fi
"$ks/scripts/kconfig/merge_config.sh" -m -O bb bb/.config "${bfrags[@]}"
bmake oldconfig < <(yes '')
# Strip the absolute source and build paths from compiled C strings.
bbflags="-ffile-prefix-map=$bs=. -ffile-prefix-map=$work=."
bbargs=()
if [[ $profile == release ]]; then
    bbflags+=" -Oz -flto"
    bbargs+=("AR=${CROSS_COMPILE}gcc-ar" EXTRA_LDFLAGS=-flto)
fi
bmake -j"$jobs" EXTRA_CFLAGS="$bbflags" "${bbargs[@]}" busybox
"${CROSS_COMPILE}strip" -o busybox.elf bb/busybox
touch -d "@$SOURCE_DATE_EPOCH" busybox.elf
cc -O2 "$ks/usr/gen_init_cpio.c" -o gen_init_cpio
./gen_init_cpio -t "$SOURCE_DATE_EPOCH" "$repo/config/rootfs.list" > rootfs.cpio
if [[ $layout == external ]]; then
    gzip -9nc rootfs.cpio > "$dest/rootfs.cpio.gz"
else
    cp rootfs.cpio kernel/rootfs.cpio
fi

kmake() { make -C "$ks" O="$work/kernel" "$@"; }
kmake tinyconfig
cp "$repo/config/kernel.config" kernel.fragment
: > profile.fragment
for frag in "${fragments[@]}"; do cat "$repo/config/$frag.config" >> profile.fragment; done
"$ks/scripts/kconfig/merge_config.sh" -m -O kernel kernel/.config kernel.fragment profile.fragment
kmake olddefconfig
kflags=()
if [[ $profile == oz || $profile == release ]]; then kflags+=(KCFLAGS=-Oz); fi
kmake -j"$jobs" "${kflags[@]}" bzImage
cp kernel/arch/x86/boot/bzImage "$dest/bzImage"
cp bb/.config "$dest/busybox.config"
cp kernel/.config "$dest/kernel.config"
(cd "$dest"; artifacts=(bzImage); if [[ $layout == external ]]; then artifacts+=(rootfs.cpio.gz); fi; sha256sum "${artifacts[@]}" > SHA256SUMS)
python3 "$repo/scripts/measure.py" "$dest" "$work"
