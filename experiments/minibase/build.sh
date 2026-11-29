#!/usr/bin/env bash
set -euo pipefail

profile=$(cd -- "$(dirname -- "$0")" && pwd)
repo=$(cd -- "$profile/../.." && pwd)
cache=${MINIBASE_CACHE:-"$HOME/.cache/small-linux-minibase"}
out=${1:-"$repo/dist/minibase"}
jobs=${JOBS:-$(nproc)}
variant=${MINIBASE_PROFILE:-compact}
pareto=${TINY_PARETO:-0}
[[ $pareto == 0 || $pareto == 1 ]] || { echo 'TINY_PARETO must be 0 or 1' >&2; exit 2; }
case "$variant" in
    compact) ;;
    baseline) out=${1:-"$repo/dist/minibase-baseline"} ;;
    *) echo "MINIBASE_PROFILE must be compact or baseline." >&2; exit 1 ;;
esac
if ((pareto)); then
    [[ $variant == compact ]] || { echo 'TINY_PARETO requires the compact profile' >&2; exit 2; }
    out=${1:-"$repo/dist/pareto/minibase-6.18"}
fi
control=${2:-}
if [[ -n $control ]]; then
    control=$(realpath -e -- "$control")
fi
linux_version=6.18.65
linux_sha=c92606f956f09dc50b5a0e2af9e86763fce27ada1647de97f8d1ac8cfc95801d

mkdir -p -- "$cache" "$out"
out=$(cd -- "$out" && pwd)
cd -- "$cache"
cache=$PWD
if [[ $cache =~ [[:space:]] ]]; then
    echo "MINIBASE_CACHE must be a Linux path without spaces for Kbuild." >&2
    exit 1
fi
exec 9>"$cache/build.lock"
flock 9

archive=linux-$linux_version.tar.xz
if [[ ! -f $archive ]]; then
    curl --fail --location --retry 2 -o "$archive.part" \
        "https://cdn.kernel.org/pub/linux/kernel/v6.x/$archive"
    printf '%s  %s\n' "$linux_sha" "$archive.part" | sha256sum --check
    mv -- "$archive.part" "$archive"
fi
printf '%s  %s\n' "$linux_sha" "$archive" | sha256sum --check
if [[ ! -f linux-$linux_version/Makefile ]]; then
    tar -xf "$archive"
fi

root=$cache/root
if [[ $variant == compact ]]; then
    root+=-compact
fi
if ((pareto)); then
    root+=-pareto
fi
MINIBASE_EXTRAS="$pareto" bash "$profile/build-userspace.sh" "$root" workbench "$variant"

build=$cache/serial
kernel_source=$cache/linux-$linux_version
cp -- "$profile/kernel.fragment" "$cache/kernel.fragment"
if [[ $variant == compact ]]; then
    build+=-patched
    cat "$profile/size.fragment" >> "$cache/kernel.fragment"
    printf 'CONFIG_X86_MINIBASE_SMALL=y\n' >> "$cache/kernel.fragment"

    # Key the source cache by the patch so it always starts from pinned Linux.
    patch_id=$(sha256sum < "$profile/x86-compact.patch")
    if ((pareto)); then
        build+=-pareto
        patch_id=$(cat "$profile/x86-compact.patch" "$repo/scripts/specialize-486-pareto.py" | sha256sum)
    fi
    kernel_source+=-${patch_id%% *}
    if [[ ! -d $kernel_source ]]; then
        stage=$(mktemp -d "$cache/linux-stage.XXXXXXXX")
        trap 'rm -rf -- "$stage"' EXIT
        tar -xf "$archive" -C "$stage" --strip-components=1
        (cd -- "$stage" && git apply "$profile/x86-compact.patch")
        if ((pareto)); then
            python3 "$repo/scripts/specialize-486-pareto.py" "$stage" --modern
        fi
        mv -- "$stage" "$kernel_source"
        trap - EXIT
    fi
else
    printf 'CONFIG_PRINTK=y\nCONFIG_LOG_BUF_SHIFT=14\n' >> "$cache/kernel.fragment"
fi
initramfs=$root/rootfs.list
if [[ -n $control ]]; then
    initramfs=$root/control.cpio
    cp -- "$control" "$initramfs"
fi
printf 'CONFIG_INITRAMFS_SOURCE="%s"\n' "$initramfs" >> "$cache/kernel.fragment"
export SOURCE_DATE_EPOCH=1795737600
export KBUILD_BUILD_TIMESTAMP="$(date -u -d "@$SOURCE_DATE_EPOCH")"
export KBUILD_BUILD_USER=builder KBUILD_BUILD_HOST=small-linux KBUILD_BUILD_VERSION=1
make -C "$kernel_source" ARCH=i386 O="$build" \
    KCONFIG_ALLCONFIG="$cache/kernel.fragment" allnoconfig
if [[ $variant == compact ]]; then
    grep -qx 'CONFIG_X86_MINIBASE_SMALL=y' "$build/.config"
fi
make -C "$kernel_source" ARCH=i386 O="$build" -j"$jobs" bzImage

cp -- "$build/arch/x86/boot/bzImage" "$out/"
cp -- "$build/.config" "$out/kernel.config"
if [[ -z $control ]]; then
    cp -- "$build/usr/initramfs_data.cpio" "$out/rootfs.cpio"
    cp -- "$root/Minibase-COPYING" "$out/Minibase-COPYING"
else
    cp -- "$control" "$out/rootfs.cpio"
fi
(
    cd -- "$out"
    sha256sum bzImage rootfs.cpio > SHA256SUMS
    stat -c '%s %n' bzImage rootfs.cpio "$build/arch/x86/boot/compressed/vmlinux.bin.xz"
    if [[ -z $control ]]; then
        stat -c '%s %n' "$root/init" "$root/bin/"*
    fi
)
