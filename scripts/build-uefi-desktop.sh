#!/usr/bin/env bash
# Build a USB-ready EFI executable using pinned Linux, BusyBox and musl GCC.
set -euo pipefail
umask 022
repo=$(cd "$(dirname "$0")/.." && pwd)
cache=${TINY_CACHE:-"$HOME/.cache/tiny-serial"}
usb_apps=${TINY_UEFI_USB_APPS:-0}
cache_lab=${TINY_UEFI_CACHE_LAB:-0}
pareto=${TINY_PARETO:-0}
case $usb_apps in 0|1) ;; *) echo 'TINY_UEFI_USB_APPS must be 0 or 1.' >&2; exit 2 ;; esac
case $cache_lab in 0|1) ;; *) echo 'TINY_UEFI_CACHE_LAB must be 0 or 1.' >&2; exit 2 ;; esac
case $pareto in 0|1) ;; *) echo 'TINY_PARETO must be 0 or 1.' >&2; exit 2 ;; esac
if ((usb_apps && cache_lab)); then
    echo 'Choose either the USB app profile or the cache lab.' >&2
    exit 2
fi
profile=uefi-desktop
if ((usb_apps)); then profile=uefi-desktop-usb-apps; fi
if ((cache_lab)); then profile=uefi-cache-lab; fi
default_work="$cache/$profile"
default_out="$repo/dist/$profile"
if ((pareto)); then
    default_work+=-pareto
    default_out="$repo/dist/pareto/$profile"
fi
work=${TINY_UEFI_WORK:-"$default_work"}
out=$(realpath -m "${1:-"$default_out"}")
jobs=${JOBS:-$(nproc)}
[[ $cache == /* && $work == /* && $cache != *" "* && $work != *" "* ]] || {
    echo 'Use absolute Linux build and cache paths without spaces.' >&2
    exit 2
}
export LC_ALL=C TZ=UTC SOURCE_DATE_EPOCH=1704067200
export KBUILD_BUILD_USER=tiny KBUILD_BUILD_HOST=uefi KBUILD_BUILD_VERSION=1
export KBUILD_BUILD_TIMESTAMP='Mon Jan 1 00:00:00 UTC 2024' LOCALVERSION=
unset XZ_DEFAULTS XZ_OPT KCONFIG_CONFIG KCONFIG_ALLCONFIG
mkdir -p "$cache/downloads" "$cache/src" "$work/bb" "$work/kernel" "$out/EFI/BOOT"

fetch() {
    local url=$1 sha=$2 name=${1##*/} dest
    dest="$cache/downloads/$name"
    if [[ ! -f $dest ]]; then
        curl -fLsS --retry 3 "$url" -o "$dest.part"
        printf '%s  %s\n' "$sha" "$dest.part" | sha256sum -c -
        mv "$dest.part" "$dest"
    fi
    printf '%s  %s\n' "$sha" "$dest" | sha256sum -c -
}
unpack() {
    local target=$1 archive=$2 stage
    if [[ ! -d $target ]]; then
        stage=$(mktemp -d "$cache/unpack.XXXXXXXX")
        tar -xf "$cache/downloads/$archive" --strip-components=1 -C "$stage"
        mv -T "$stage" "$target"
    fi
}
linux=linux-6.1.192
busybox=busybox-1.38.0
sdk=x86-64--musl--stable-2025.08-1
fetch "https://cdn.kernel.org/pub/linux/kernel/v6.x/$linux.tar.xz" 1e88e317e20dbc79a2cb9e3d9667e908b262d12e76eb66eed894c5460eb87fca
fetch "https://busybox.net/downloads/$busybox.tar.bz2" 34f9ea6ff8636f2c9241153b9114eefa9e65674a45318ae1ef95bb5f31c53bb2
fetch "https://toolchains.bootlin.com/downloads/releases/toolchains/x86-64/tarballs/$sdk.tar.xz" 09fca3aa89540f1b01b5f4210d488cbeb00f522044c53e9989b1dd8a38076912
ks="$cache/src/$linux"
bs="$cache/src/$busybox"
if ((pareto)); then
    ks+=-pareto
fi
unpack "$ks" "$linux.tar.xz"
if ((pareto)); then
    # Preserve PE section alignment and change only the decompressor compiler flags.
    compressed_makefile="$ks/arch/x86/boot/compressed/Makefile"
    if grep -Fq 'KBUILD_CFLAGS := -m$(BITS) -O2 ' "$compressed_makefile"; then
        sed -i '/^KBUILD_CFLAGS := -m/s/ -O2 / -Oz /' "$compressed_makefile"
    fi
    grep -Fq 'KBUILD_CFLAGS := -m$(BITS) -Oz ' "$compressed_makefile"
fi
unpack "$bs" "$busybox.tar.bz2"
unpack "$cache/tool-x86-64" "$sdk.tar.xz"
cross="$cache/tool-x86-64/bin/x86_64-linux-"
merge="$ks/scripts/kconfig/merge_config.sh"
userspace="$repo/experiments/minimal-userspace"

bmake() { make -C "$bs" O="$work/bb" ARCH=x86_64 CROSS_COMPILE="$cross" "$@"; }
kmake() { make -C "$ks" O="$work/kernel" ARCH=x86_64 CROSS_COMPILE="$cross" "$@"; }
bmake allnoconfig
cp "$repo/config/busybox.config" "$work/busybox-base.fragment"
cp "$userspace/busybox-ashdemo.fragment" "$work/busybox-ash.fragment"
cp "$userspace/busybox-desktop.fragment" "$work/busybox-desktop.fragment"
cp "$repo/config/busybox-uefi-desktop.config" "$work/busybox-uefi.fragment"
if ((usb_apps)); then
    printf '%s\n' 'CONFIG_READLINK=y' 'CONFIG_FEATURE_READLINK_FOLLOW=y' \
        'CONFIG_FEATURE_MOUNT_FLAGS=y' >> "$work/busybox-uefi.fragment"
fi
"$merge" -m -O "$work/bb" "$work/bb/.config" "$work/busybox-base.fragment" \
    "$work/busybox-ash.fragment" "$work/busybox-desktop.fragment" "$work/busybox-uefi.fragment"
bmake oldconfig < <(yes '')
bmake -j"$jobs" AR="${cross}gcc-ar" EXTRA_LDFLAGS=-flto \
    EXTRA_CFLAGS="-Oz -flto -march=x86-64 -ffile-prefix-map=$bs=. -ffile-prefix-map=$work=." busybox
"${cross}strip" -o "$work/busybox.elf" "$work/bb/busybox"
cp "$userspace/init-uefi-desktop" "$work/init-netdemo"
cp "$userspace/tiny-uefi-desktop" "$work/tiny-desktop"
if ((cache_lab)); then
    "${cross}gcc" -std=c11 -Wall -Wextra -Werror -Os -static -s -march=x86-64 \
        -Wl,--build-id=none -o "$work/cachelab.elf" "$repo/experiments/cache-lab/cachelab.c"
    touch -d "@$SOURCE_DATE_EPOCH" "$work/cachelab.elf"
    cp "$repo/experiments/cache-lab/init" "$work/init-cache-lab"
fi
{
    if ((cache_lab)); then
        sed -e '/^file \/bin\/snake /d' -e 's|^file /init init-netdemo |file /init-desktop init-netdemo |' \
            "$userspace/rootfs-busybox-ashdemo.list"
    else
        sed '/^file \/bin\/snake /d' "$userspace/rootfs-busybox-ashdemo.list"
    fi
    cat "$userspace/rootfs-busybox-desktop.list" "$userspace/rootfs-busybox-uefi.list"
    if ((usb_apps)); then
        cp "$userspace/import-uefi-apps" "$work/import-uefi-apps"
        printf 'file /bin/import-apps import-uefi-apps 0755 0 0\n'
    fi
    if ((cache_lab)); then
        printf 'file /init init-cache-lab 0755 0 0\n'
        printf 'file /bin/cachelab cachelab.elf 0755 0 0\n'
    fi
} > "$work/rootfs.list"
if ((pareto)); then
    # gen_init_cpio takes file timestamps from the staged inputs.
    while read -r kind destination input attributes; do
        [[ $kind == file ]] || continue
        touch -d "@$SOURCE_DATE_EPOCH" -- "$work/$input"
    done < "$work/rootfs.list"
fi
cc -O2 "$ks/usr/gen_init_cpio.c" -o "$work/gen_init_cpio"
(cd "$work" && ./gen_init_cpio -t "$SOURCE_DATE_EPOCH" rootfs.list > kernel/rootfs.cpio)

kmake tinyconfig
cp "$repo/config/kernel-uefi-desktop.config" "$work/kernel-uefi.fragment"
if ((usb_apps)); then
    sed -i '/^# CONFIG_BLOCK is not set$/d' "$work/kernel-uefi.fragment"
    cat "$repo/config/kernel-uefi-usb-apps.config" >> "$work/kernel-uefi.fragment"
fi
if ((cache_lab)); then
    cat "$repo/config/kernel-uefi-cache-lab.config" >> "$work/kernel-uefi.fragment"
fi
"$merge" -m -O "$work/kernel" "$work/kernel/.config" "$work/kernel-uefi.fragment"
kmake olddefconfig
for feature in X86_64 GENERIC_CPU SMP CPU_SUP_INTEL CPU_SUP_AMD ACPI EFI_STUB BINFMT_SCRIPT FB_EFI \
    FRAMEBUFFER_CONSOLE USB_XHCI_PCI USB_HID KERNEL_XZ; do
    grep -Fxq "CONFIG_$feature=y" "$work/kernel/.config" || {
        echo "Required kernel feature $feature did not resolve." >&2
        exit 1
    }
done
if ((usb_apps)); then
    for feature in DEVTMPFS USB_STORAGE BLK_DEV_SD EFI_PARTITION VFAT_FS NLS_CODEPAGE_437 NLS_ISO8859_1; do
        grep -Fxq "CONFIG_$feature=y" "$work/kernel/.config" || {
            echo "Required USB import feature $feature did not resolve." >&2
            exit 1
        }
    done
fi
if ((cache_lab)); then
    for feature in ADVISE_SYSCALLS PROC_PAGE_MONITOR TRANSPARENT_HUGEPAGE TRANSPARENT_HUGEPAGE_MADVISE; do
        grep -Fxq "CONFIG_$feature=y" "$work/kernel/.config" || {
            echo "Required cache lab feature $feature did not resolve." >&2
            exit 1
        }
    done
fi
kmake -j"$jobs" KCFLAGS=-Oz bzImage
cp "$work/kernel/arch/x86/boot/bzImage" "$out/EFI/BOOT/BOOTX64.EFI"
cp "$work/kernel/.config" "$out/kernel.config"
cp "$work/bb/.config" "$out/busybox.config"
python3 - "$work" "$out" "$cache_lab" <<'PY'
import json
import struct
import sys
from pathlib import Path

work, out = map(Path, sys.argv[1:3])
boot = out / "EFI/BOOT/BOOTX64.EFI"
sizes = {
    "boot_payload_bytes": boot.stat().st_size,
    "embedded_xz_stream_bytes": (
        work / "kernel/arch/x86/boot/compressed/vmlinux.bin.xz"
    ).stat().st_size - 4,  # Kbuild appends the uncompressed length.
    "uncompressed_initramfs_bytes": (work / "kernel/rootfs.cpio").stat().st_size,
    "static_busybox_bytes": (work / "busybox.elf").stat().st_size,
}
if sys.argv[3] == "1":
    sizes["static_cachelab_bytes"] = (work / "cachelab.elf").stat().st_size
    with boot.open("rb") as image:
        header = image.read(0x264)
    if header[0x202:0x206] != b"HdrS":
        raise SystemExit("Missing x86 Linux boot protocol header")
    sizes["kernel_init_size_bytes"] = struct.unpack_from("<I", header, 0x260)[0]
(out / "sizes.json").write_text(json.dumps(sizes, indent=2) + "\n")
print(json.dumps(sizes, indent=2))
PY
(cd "$out" && sha256sum EFI/BOOT/BOOTX64.EFI > SHA256SUMS)
printf 'UEFI desktop: %s\n' "$out/EFI/BOOT/BOOTX64.EFI"
