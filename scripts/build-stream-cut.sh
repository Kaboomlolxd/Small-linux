#!/usr/bin/env bash
# Rebuild an isolated experiment from the pinned tarball and the release's exact cpio.
set -euo pipefail
umask 022
repo=$(cd "$(dirname "$0")/.." && pwd)
mode=${1:-both-cut}
pareto=${TINY_PARETO:-0}
[[ $pareto == 0 || $pareto == 1 ]] || { echo 'TINY_PARETO must be 0 or 1' >&2; exit 2; }
elf_stage=0
tiny486=0
no_strict_rwx=0
text_stage=0
noearlycon=0
no_dynamic_sigframe=0
no_debug_kernel=0
static_elf_only=0
static_exec_only=0
no_elfcore=0
no_setup_video=0
no_setup_edd=0
tiny_userspace=0
minibase=
minibase_lean=0
single_init=0
single_file_rootfs=0
direct_init=0
bb_demo=0
ash_demo=0
net_demo=0
no_snake=0
full_demo=0
showcase_demo=0
vga_demo=0
desktop_demo=0
cache_lab=0
case "$mode" in
    release-tuned|perf-t1|perf-tuned|perf-cut|both-cut) ;;
    elf-gc) elf_stage=1 ;;
    elf-rounds) elf_stage=2 ;;
    elf-small) elf_stage=3 ;;
    elf-indexed) elf_stage=4 ;;
    elf-486|elf-486-norwx|elf-486-min|elf-486-nocore|elf-486-noalign|elf-486-noearlycon) elf_stage=4; tiny486=1 ;;
    elf-486-decoder) elf_stage=4; tiny486=1; text_stage=1 ;;
    elf-486-com1) elf_stage=4; tiny486=1; text_stage=2 ;;
    elf-486-x87) elf_stage=4; tiny486=1; text_stage=3 ;;
    elf-486-ramfs) elf_stage=4; tiny486=1; text_stage=4 ;;
    elf-486-nomitigate) elf_stage=4; tiny486=1; text_stage=5 ;;
    elf-486-nocryptotests) elf_stage=4; tiny486=1; text_stage=6 ;;
    elf-486-nosigframe) elf_stage=4; tiny486=1; text_stage=6; no_dynamic_sigframe=1 ;;
    elf-486-nodebugkernel) elf_stage=4; tiny486=1; text_stage=5; no_debug_kernel=1 ;;
    elf-486-staticelf) elf_stage=4; tiny486=1; text_stage=5; static_elf_only=1 ;;
    elf-486-staticexec) elf_stage=4; tiny486=1; text_stage=5; static_elf_only=1; static_exec_only=1 ;;
    elf-486-static-nocore) elf_stage=4; tiny486=1; text_stage=5; static_elf_only=1; no_elfcore=1 ;;
    elf-486-serialsetup) elf_stage=4; tiny486=1; text_stage=6; static_elf_only=1; static_exec_only=1; no_setup_video=1 ;;
    elf-486-serialsetup-noedd) elf_stage=4; tiny486=1; text_stage=6; static_elf_only=1; static_exec_only=1; no_setup_video=1; no_setup_edd=1 ;;
    elf-486-tinyuserspace) elf_stage=4; tiny486=1; text_stage=6; static_elf_only=1; static_exec_only=1; no_setup_video=1; tiny_userspace=1 ;;
    elf-486-minibase-pipeline|elf-486-minibase-workbench) elf_stage=4; tiny486=1; text_stage=6; static_elf_only=1; static_exec_only=1; no_setup_video=1; tiny_userspace=1
        minibase=${mode#elf-486-minibase-} ;;
    elf-486-minibase-cmd) elf_stage=4; tiny486=1; text_stage=6; static_elf_only=1; static_exec_only=1; no_setup_video=1; no_setup_edd=1; tiny_userspace=1; minibase=cmd ;;
    elf-486-minibase-lean) elf_stage=4; tiny486=1; text_stage=6; static_elf_only=1; static_exec_only=1; no_setup_video=1; no_setup_edd=1; tiny_userspace=1
        minibase=pipeline; minibase_lean=1 ;;
    elf-486-single-init|elf-486-single-init-small-kernel|elf-486-single-init-direct) elf_stage=4; tiny486=1; text_stage=6; static_elf_only=1; static_exec_only=1; no_setup_video=1; no_setup_edd=1; tiny_userspace=1
        single_init=1; pareto=1
        [[ $mode == elf-486-single-init ]] || single_file_rootfs=1
        if [[ $mode == elf-486-single-init-direct ]]; then
            direct_init=1; static_elf_only=0
        fi ;;
    elf-486-bbdemo|elf-486-cache-lab) elf_stage=4; tiny486=1; text_stage=6; static_elf_only=1; static_exec_only=1; no_setup_video=1; bb_demo=1
        [[ $mode != elf-486-cache-lab ]] || cache_lab=1 ;;
    elf-486-ashdemo|elf-486-netdemo|elf-486-netdemo-nosnake|elf-486-full|elf-486-full-nosnake|elf-486-full-nosnake-showcase|elf-486-full-vga|elf-486-tiny-desktop) elf_stage=4; tiny486=1; text_stage=6; static_elf_only=1; static_exec_only=1; no_setup_video=1; bb_demo=1; ash_demo=1
        if [[ $mode != elf-486-ashdemo ]]; then net_demo=1; fi
        [[ $mode != elf-486-netdemo-nosnake && $mode != elf-486-full-nosnake && $mode != elf-486-full-nosnake-showcase && $mode != elf-486-full-vga && $mode != elf-486-tiny-desktop ]] || no_snake=1
        [[ $mode != elf-486-full && $mode != elf-486-full-nosnake && $mode != elf-486-full-nosnake-showcase && $mode != elf-486-full-vga && $mode != elf-486-tiny-desktop ]] || full_demo=1
        [[ $mode != elf-486-full-nosnake-showcase ]] || showcase_demo=1 ;;
    *) echo "Unknown experiment: $mode" >&2; exit 2 ;;
esac
[[ $mode != elf-486-full-vga ]] || { vga_demo=1; showcase_demo=1; }
[[ $mode != elf-486-tiny-desktop ]] || { vga_demo=1; showcase_demo=1; desktop_demo=1; }
# Linux's VGA text console needs the BIOS video mode record; keep the setup
# code in this profile even though the serial and text-only profiles omit it.
[[ $mode != elf-486-tiny-desktop ]] || no_setup_video=0
checksums=0
if ((pareto && full_demo && !desktop_demo)); then
    checksums=1
fi
[[ $mode == elf-486-norwx || $mode == elf-486-min ]] && no_strict_rwx=1
[[ $mode != elf-486-noearlycon && $text_stage == 0 ]] || noearlycon=1
if ((pareto && !tiny486)); then
    echo 'TINY_PARETO is available for the 32-bit QEMU 486 profiles' >&2
    exit 2
fi
if ((tiny486)); then
    xz_recipe="$repo/experiments/kernel-elf/xz-486.args"
    ((!noearlycon)) || xz_recipe="$repo/experiments/kernel-elf/xz-486-noearlycon.args"
    if ((text_stage >= 5)); then
        xz_recipe="$repo/experiments/kernel-elf/xz-486-nomitigate.args"
    fi
    export TINY_XZ_ARGS="$(cat "$xz_recipe")"
else
    export TINY_XZ_ARGS='--check=crc32 --x86 --lzma2=preset=9e,dict=2MiB,lc=4,pb=0'
fi
export PATH=/usr/local/bin:/usr/bin:/bin LC_ALL=C TZ=UTC
unset XZ_DEFAULTS XZ_OPT KCONFIG_CONFIG KCONFIG_ALLCONFIG MAKEFLAGS
cache=${TINY_CACHE:-"$HOME/.cache/tiny-serial"}
[[ $cache == /* && $cache != *" "* ]] || { echo 'Use an absolute native Linux cache path without spaces' >&2; exit 2; }
release_work=${TINY_WORK:-"$cache/work"}
if [[ -n ${2:-} ]]; then
    out=$(realpath -m "$2")
elif ((tiny486)); then
    if ((pareto)); then
        out=$(realpath -m "$repo/dist/pareto/$mode")
    else
        out=$(realpath -m "$repo/dist/kernel-elf/$mode")
    fi
else
    out=$(realpath -m "$repo/dist/stream-cut/$mode")
fi
mkdir -p "$cache"
t=$(mktemp -d "$cache/stream-build.XXXXXXXX")
echo "Build tree: $t"
if [[ ! -f $release_work/rootfs.cpio || ! -x $cache/tool/bin/i686-linux-gcc ]]; then
    TINY_OUT="$t/bootstrap" bash "$repo/scripts/build.sh" release
fi
check() { printf '%s  %s\n' "$1" "$2" | sha256sum -c -; }
archive="$cache/downloads/linux-6.1.192.tar.xz"
check 1e88e317e20dbc79a2cb9e3d9667e908b262d12e76eb66eed894c5460eb87fca "$archive"
bb_archive="$cache/downloads/busybox-1.38.0.tar.bz2"
check 34f9ea6ff8636f2c9241153b9114eefa9e65674a45318ae1ef95bb5f31c53bb2 "$bb_archive"
check b58c49ad4e7ea83e6f008567916c8f8062e00dd2db72b248f1a81aae099c6e1f "$release_work/rootfs.cpio"
mkdir -p "$t/src" "$t/kernel"
tar -xf "$archive" --strip-components=1 -C "$t/src"
cp "$repo/images/release/kernel.config" "$t/kernel/.config"
if ((!single_file_rootfs)); then
    cp "$release_work/rootfs.cpio" "$t/kernel/rootfs.cpio"
fi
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
if [[ $mode == both-cut ]] || { ((elf_stage)) && ((!tiny_userspace)) && ((!bb_demo)); }; then
    check 945376c3f1bc3c754bb7081310a06d68528abe87d03bb258b00dabbfdf4c67bd "$release_work/busybox.elf"
    "${CROSS_COMPILE}objcopy" --strip-section-headers "$release_work/busybox.elf" "$t/busybox.elf"
    python3 "$repo/scripts/measure-stream.py" --compare-userspace "$release_work/busybox.elf" "$t/busybox.elf"
    touch -d "@$SOURCE_DATE_EPOCH" "$t/busybox.elf"
    cc -O2 "$t/src/usr/gen_init_cpio.c" -o "$t/gen_init_cpio"
    (cd "$t"; ./gen_init_cpio -t "$SOURCE_DATE_EPOCH" "$repo/config/rootfs.list" > kernel/rootfs.cpio)
fi
if ((bb_demo)); then
    bb_src="$t/busybox-source"
    mkdir -p "$bb_src"
    tar -xf "$bb_archive" --strip-components=1 -C "$bb_src"
    mkdir -p "$t/bb"
    cp "$repo/config/busybox.config" "$t/bb/base.fragment"
    if ((ash_demo)); then
        cp "$repo/experiments/minimal-userspace/busybox-ashdemo.fragment" "$t/bb/demo.fragment"
        if ((net_demo)); then
            cat "$repo/experiments/minimal-userspace/busybox-netdemo.fragment" >> "$t/bb/demo.fragment"
        fi
        if ((full_demo)); then
            cat "$repo/experiments/minimal-userspace/busybox-full.fragment" >> "$t/bb/demo.fragment"
        fi
        if ((checksums)); then
            printf 'CONFIG_SHA256SUM=y\nCONFIG_FEATURE_MD5_SHA1_SUM_CHECK=y\n' >> "$t/bb/demo.fragment"
        fi
        if ((showcase_demo)); then
            sed -i '/^CONFIG_FEATURE_WGET_TIMEOUT=y$/d' "$t/bb/demo.fragment"
            cat "$repo/experiments/minimal-userspace/busybox-showcase.fragment" >> "$t/bb/demo.fragment"
        fi
        if ((desktop_demo)); then
            cat "$repo/experiments/minimal-userspace/busybox-desktop.fragment" >> "$t/bb/demo.fragment"
        fi
    else
        cp "$repo/config/hush.config" "$t/bb/hush.fragment"
        cp "$repo/experiments/minimal-userspace/busybox-demo.fragment" "$t/bb/demo.fragment"
    fi
    bbmake() { make -C "$bb_src" O="$t/bb" ARCH=i386 CROSS_COMPILE="$cache/tool/bin/i686-linux-" "$@"; }
    bbmake allnoconfig
    if ((ash_demo)); then
        "$t/src/scripts/kconfig/merge_config.sh" -m -O "$t/bb" \
            "$t/bb/.config" "$t/bb/base.fragment" "$t/bb/demo.fragment"
    else
        "$t/src/scripts/kconfig/merge_config.sh" -m -O "$t/bb" \
            "$t/bb/.config" "$t/bb/base.fragment" "$t/bb/hush.fragment" "$t/bb/demo.fragment"
    fi
    bbmake oldconfig < <(yes '')
    if ((net_demo)); then
        grep -Fxq 'CONFIG_RX=y' "$t/bb/.config"
    fi
        if ((full_demo)); then
            for symbol in VI LESS IP TOP TAR GZIP GUNZIP FIND; do
                grep -Fxq "CONFIG_${symbol}=y" "$t/bb/.config"
            done
        fi
    bbmake -j"${JOBS:-$(nproc)}" \
        EXTRA_CFLAGS="-Oz -flto -ffile-prefix-map=$bb_src=. -ffile-prefix-map=$t=." \
        AR="$cache/tool/bin/i686-linux-gcc-ar" EXTRA_LDFLAGS=-flto busybox
    "$cache/tool/bin/i686-linux-strip" -o "$t/busybox.elf" "$t/bb/busybox"
    touch -d "@$SOURCE_DATE_EPOCH" "$t/busybox.elf"
    cc -O2 "$t/src/usr/gen_init_cpio.c" -o "$t/gen_init_cpio"
    if ((ash_demo)); then
        if ((desktop_demo)); then
            cp "$repo/experiments/minimal-userspace/init-desktop" "$t/init-netdemo"
            cp "$repo/experiments/minimal-userspace/rootfs-busybox-ashdemo.list" "$t/demo.list"
        else
            cp "$repo/experiments/minimal-userspace/init-netdemo" "$t/init-netdemo"
            cp "$repo/experiments/minimal-userspace/rootfs-busybox-ashdemo.list" "$t/demo.list"
        fi
        if ((net_demo)); then
            cp "$repo/experiments/minimal-userspace/udhcpc.script" "$t/udhcpc.script"
            touch -d "@$SOURCE_DATE_EPOCH" "$t/udhcpc.script"
            cat "$repo/experiments/minimal-userspace/rootfs-busybox-netdemo.list" >> "$t/demo.list"
        fi
        if ((vga_demo)); then
            "$cache/tool/bin/i686-linux-gcc" -Os -static -s -march=i486 -Wl,--build-id=none \
                -ffile-prefix-map="$repo"=. -o "$t/vgaretro.elf" \
                "$repo/experiments/minimal-userspace/games/vga-retro.c" -lm
            touch -d "@$SOURCE_DATE_EPOCH" "$t/vgaretro.elf"
            cat "$repo/experiments/minimal-userspace/rootfs-busybox-vga.list" >> "$t/demo.list"
        fi
        if ((desktop_demo)); then
            cp "$repo/experiments/minimal-userspace/tiny-desktop" "$t/tiny-desktop"
            touch -d "@$SOURCE_DATE_EPOCH" "$t/tiny-desktop"
            cat "$repo/experiments/minimal-userspace/rootfs-busybox-desktop.list" >> "$t/demo.list"
        fi
        if ((full_demo)); then
            cat "$repo/experiments/minimal-userspace/rootfs-busybox-full.list" >> "$t/demo.list"
        fi
        if ((checksums)); then
            printf 'slink /bin/sha256sum busybox 0777 0 0\n' >> "$t/demo.list"
        fi
        if ((!no_snake)); then
            "$cache/tool/bin/i686-linux-gcc" -Os -static -s -march=i486 -Wl,--build-id=none \
                -ffile-prefix-map="$repo"=. -o "$t/snake.elf" \
                "$repo/experiments/minimal-userspace/snake.c"
            touch -d "@$SOURCE_DATE_EPOCH" "$t/snake.elf"
        fi
        if ((net_demo)); then
            "$cache/tool/bin/i686-linux-gcc" -Os -static -s -march=i486 -Wl,--build-id=none \
                -ffile-prefix-map="$repo"=. -o "$t/upload-probe.elf" \
                "$repo/experiments/minimal-userspace/upload-probe.c"
            touch -d "@$SOURCE_DATE_EPOCH" "$t/upload-probe.elf"
        fi
        touch -d "@$SOURCE_DATE_EPOCH" "$t/init-netdemo"
        if ((no_snake)); then
            sed '/^file \/bin\/snake snake\.elf /d' "$t/demo.list" > "$t/demo.list.tmp"
            mv "$t/demo.list.tmp" "$t/demo.list"
        fi
        (cd "$t"; ./gen_init_cpio -t "$SOURCE_DATE_EPOCH" demo.list > kernel/rootfs.cpio)
    else
        cp "$t/busybox.elf" "$t/busybox-demo.elf"
        cp "$t/busybox-demo.elf" "$t/busybox.elf"
        "$cache/tool/bin/i686-linux-gcc" -Os -static -s -Wl,--build-id=none \
            -ffile-prefix-map="$repo"=. -o "$t/ramapp.elf" \
            "$repo/experiments/minimal-userspace/ramapp.c"
        touch -d "@$SOURCE_DATE_EPOCH" "$t/ramapp.elf"
        rootfs_list="$repo/experiments/minimal-userspace/rootfs-busybox-demo.list"
        if ((cache_lab)); then
            "${CROSS_COMPILE}gcc" -std=c11 -Os -static -s -march=i486 -fno-pie -no-pie \
                -Wall -Wextra -Werror -DCACHELAB_SMALL -Wl,--build-id=none \
                -o "$t/cachelab.elf" "$repo/experiments/cache-lab/cachelab.c"
            touch -d "@$SOURCE_DATE_EPOCH" "$t/cachelab.elf"
            cp "$rootfs_list" "$t/cache-rootfs.list"
            printf 'file /bin/cachelab cachelab.elf 0755 0 0\n' >> "$t/cache-rootfs.list"
            rootfs_list="$t/cache-rootfs.list"
        fi
        (cd "$t"; ./gen_init_cpio -t "$SOURCE_DATE_EPOCH" "$rootfs_list" > kernel/rootfs.cpio)
    fi
fi
if ((tiny_userspace)); then
    if ((single_init)); then
        "${CROSS_COMPILE}gcc" -m32 -c "$repo/experiments/minibase/single-init-486.S" -o "$t/init.o"
        "${CROSS_COMPILE}ld" -m elf_i386 -z noseparate-code --build-id=none -s "$t/init.o" -o "$t/init-linked.elf"
        "${CROSS_COMPILE}objcopy" --strip-section-headers "$t/init-linked.elf" "$t/init.elf"
        if ((!single_file_rootfs)); then
            touch -d "@$SOURCE_DATE_EPOCH" "$t/init.elf"
            printf 'file /init init.elf 0755 0 0\n' > "$t/init.list"
            rootfs_list="$t/init.list"
        fi
    elif [[ -n $minibase ]]; then
        MINIBASE_EXTRAS="$pareto" bash "$repo/experiments/minibase/build-userspace.sh" "$t/root" "$minibase"
        find "$t/root" -type f -exec touch -d "@$SOURCE_DATE_EPOCH" {} +
        rootfs_list="$t/root/rootfs.list"
    else
        TINY_CACHE="$cache" bash "$repo/experiments/minimal-userspace/build.sh" "$t/root"
        touch -d "@$SOURCE_DATE_EPOCH" "$t/root/bin/tinybox"
        rootfs_list="$repo/experiments/minimal-userspace/rootfs.list"
    fi
    if ((!single_file_rootfs)); then
        cc -O2 "$t/src/usr/gen_init_cpio.c" -o "$t/gen_init_cpio"
        (cd "$t"; ./gen_init_cpio -t "$SOURCE_DATE_EPOCH" "$rootfs_list" > kernel/rootfs.cpio)
    fi
fi
if ((elf_stage)); then
    if ((!tiny_userspace)) && ((!bb_demo)); then
        check f5167af670d3fecb0703524e97aa9b5a283c754b12856f78f012d867c054857e "$t/kernel/rootfs.cpio"
    fi
    patches=(01-link-gc 02-share-hash-rounds 03-fold-known-answers 04-index-decoder-tables)
    for name in "${patches[@]:0:elf_stage}"; do
        (cd "$t/src"; git apply --no-index "$repo/experiments/kernel-elf/patches/$name.patch")
    done
    "$t/src/scripts/config" --file "$t/kernel/.config" -e X86_TINY_GC -e LD_DEAD_CODE_DATA_ELIMINATION
fi
if ((tiny486)); then
    if ((vga_demo)); then
        syscall_allow="$repo/experiments/kernel-elf/syscall-keep-486-full-vga.txt"
    elif ((full_demo)); then
        syscall_allow="$repo/experiments/kernel-elf/syscall-keep-486-full.txt"
    elif ((ash_demo)); then
        syscall_allow="$repo/experiments/kernel-elf/syscall-keep-486-netdemo.txt"
    elif [[ $mode == elf-486 || $mode == elf-486-norwx ]]; then
        syscall_allow="$repo/experiments/kernel-elf/syscall-keep-486-base.txt"
    elif [[ $mode == elf-486-bbdemo ]] || ((cache_lab)); then
        syscall_allow="$repo/experiments/kernel-elf/syscall-keep-486-bbdemo.txt"
    else
        syscall_allow="$repo/experiments/kernel-elf/syscall-keep-486.txt"
    fi
    if ((cache_lab)); then
        cat "$syscall_allow" "$repo/experiments/kernel-elf/syscall-keep-486-cache-lab.extra" > "$t/cache-syscalls.txt"
        syscall_allow="$t/cache-syscalls.txt"
    fi
    if ((single_init)); then
        syscall_allow="$repo/experiments/minibase/syscalls-single-486.txt"
    elif ((minibase_lean)); then
        syscall_allow="$repo/experiments/minibase/syscalls-pipeline.txt"
    elif [[ $minibase == cmd ]]; then
        syscall_allow="$repo/experiments/minibase/syscalls-cmd.txt"
    elif [[ -n $minibase ]]; then
        {
            cat "$syscall_allow"
            if [[ $minibase == pipeline ]]; then
                printf '1\n' # Minibase startup uses the i386 exit syscall.
            else
                cat "$repo/experiments/minibase/syscalls-workbench.extra"
            fi
        } > "$t/minibase-syscalls.txt"
        syscall_allow="$t/minibase-syscalls.txt"
    fi
    for name in 05-kexec-e820 06-drop-unused-firmware-map 07-disable-f00f-on-486 \
                08-omit-intel-tlb-probe-for-486 10-omit-intel-init-for-486 \
                11-disable-amd-invd-erratum-on-qemu 13-no-ap-trampoline; do
        (cd "$t/src"; git apply --no-index "$repo/experiments/kernel-elf/patches/$name.patch")
    done
    if [[ $mode == elf-486-nocore ]] || ((no_elfcore)); then
        (cd "$t/src"; git apply --no-index "$repo/experiments/kernel-elf/patches/09-omit-elf-core-dump-support.patch")
    fi
    if [[ $mode == elf-486-noalign ]]; then
        (cd "$t/src"; git apply --no-index "$repo/experiments/kernel-elf/patches/12-disable-16-byte-alignment-for-size.patch")
    fi
    if ((noearlycon)); then
        (cd "$t/src"; git apply --no-index "$repo/experiments/kernel-elf/patches/15-no-earlycon-for-serial-shell.patch")
    fi
    if ((net_demo)); then
        (cd "$t/src"; git apply --no-index "$repo/experiments/kernel-elf/patches/24-minimal-ipv4-defaults.patch")
    fi
    if ((no_strict_rwx)); then
        (cd "$t/src"; git apply --no-index "$repo/experiments/kernel-elf/patches/14-optional-rwx-for-tiny-profile.patch")
    fi
    text_patches=(16-reduce-decoder-callers 17-qemu-com1 18-qemu-x87 19-no-ramfs-dirty-throttle 21-omit-modern-mitigation-init-486 22-skip-crypto-selftests-486)
    for name in "${text_patches[@]:0:text_stage}"; do
        (cd "$t/src"; git apply --no-index "$repo/experiments/kernel-elf/patches/$name.patch")
    done
    if ((no_dynamic_sigframe)); then
        python3 "$repo/scripts/specialize-486-sigframe.py" "$t/src/arch/x86/Kconfig"
    fi
    if ((static_elf_only)); then
        if ((static_exec_only)); then
            python3 "$repo/scripts/specialize-486-static-elf.py" "$t/src/fs/binfmt_elf.c" --et-exec-only
        else
            python3 "$repo/scripts/specialize-486-static-elf.py" "$t/src/fs/binfmt_elf.c"
        fi
        if "${CROSS_COMPILE}readelf" -l "$release_work/busybox.elf" | grep -q INTERP; then
            echo 'tiny static-ELF profile requires a static userspace executable' >&2
            exit 1
        fi
    fi
    if ((no_setup_video)); then
        if ((no_setup_edd)); then
            python3 "$repo/scripts/specialize-486-no-video-setup.py" "$t/src" --no-edd
        else
            python3 "$repo/scripts/specialize-486-no-video-setup.py" "$t/src"
        fi
    fi
    if ((pareto)); then
        boot_flags=()
        if ((minibase_lean || single_init)); then
            (cd "$t/src"; git apply --no-index "$repo/experiments/kernel-elf/patches/12-disable-16-byte-alignment-for-size.patch")
        fi
        if ((single_init)); then
            boot_flags+=(--single-init)
            if ((single_file_rootfs)); then
                boot_flags+=(--builtin-init "$t/init.elf")
            fi
            if ((direct_init)); then
                boot_flags+=(--direct-init)
            fi
        elif ((minibase_lean)); then
            boot_flags+=(--lean)
        fi
        python3 "$repo/scripts/specialize-486-pareto.py" "$t/src" "${boot_flags[@]}"
    fi
    cp "$repo/config/kernel-486.fragment" "$t/kernel/kernel-486.fragment"
    if ((text_stage)); then
        cat "$repo/config/kernel-486-text.fragment" >> "$t/kernel/kernel-486.fragment"
    fi
    if ((ash_demo)); then
        cat "$repo/experiments/kernel-elf/kernel-486-ashdemo.fragment" >> "$t/kernel/kernel-486.fragment"
    fi
    if ((net_demo)); then
        cat "$repo/experiments/kernel-elf/kernel-486-netdemo.fragment" >> "$t/kernel/kernel-486.fragment"
    fi
    if ((vga_demo)); then
        cat "$repo/experiments/kernel-elf/kernel-486-vga.fragment" >> "$t/kernel/kernel-486.fragment"
    fi
    if ((desktop_demo)); then
        cat "$repo/experiments/kernel-elf/kernel-486-desktop.fragment" >> "$t/kernel/kernel-486.fragment"
    fi
    if ((cache_lab)); then
        printf 'CONFIG_COMPAT_32BIT_TIME=y\n' >> "$t/kernel/kernel-486.fragment"
    fi
    if ((single_init)); then
        printf 'CONFIG_X86_IOPL_IOPERM=y\n# CONFIG_TTY is not set\n' >> "$t/kernel/kernel-486.fragment"
        if ((single_file_rootfs)); then
            printf '# CONFIG_BLK_DEV_INITRD is not set\n' >> "$t/kernel/kernel-486.fragment"
        fi
        if ((direct_init)); then
            printf '# CONFIG_BINFMT_ELF is not set\n' >> "$t/kernel/kernel-486.fragment"
        fi
    elif [[ $minibase == workbench ]]; then
        printf 'CONFIG_PROC_FS=y\nCONFIG_SIGNALFD=y\nCONFIG_COMPAT_32BIT_TIME=y\n' >> "$t/kernel/kernel-486.fragment"
    elif [[ $minibase == cmd ]]; then
        printf 'CONFIG_SIGNALFD=y\nCONFIG_COMPAT_32BIT_TIME=y\n' >> "$t/kernel/kernel-486.fragment"
    fi
    "$t/src/scripts/kconfig/merge_config.sh" -m -O "$t/kernel" \
        "$t/kernel/.config" "$t/kernel/kernel-486.fragment"
    if ((net_demo)); then
        # QEMU uses one NE2000 PCI card, so keep its 8390 driver family only.
        while read -r symbol; do
            [[ $symbol == NET_VENDOR_8390 || $symbol == NET_VENDOR_NATSEMI ]] || \
                "$t/src/scripts/config" --file "$t/kernel/.config" -d "$symbol"
        done < <(grep -RhoE '^config NET_VENDOR_[A-Z0-9_]+' \
            "$t/src/drivers/net/ethernet" | awk '{print $2}' | sort -u)
        "$t/src/scripts/config" --file "$t/kernel/.config" \
            -e NET_VENDOR_NATSEMI -e NET_VENDOR_8390 -e NE2K_PCI -d SERIAL_8250_PCI
    fi
    python3 "$repo/scripts/filter-i386-syscalls.py" \
        "$t/src/arch/x86/entry/syscalls/syscall_32.tbl" \
        "$syscall_allow" "$t/syscall_32.tbl"
    mv "$t/syscall_32.tbl" "$t/src/arch/x86/entry/syscalls/syscall_32.tbl"
    "$t/src/scripts/config" --file "$t/kernel/.config" \
        -d M686 -d M486SX -e M486 -e INIT_STACK_NONE \
        -d INIT_STACK_ALL_PATTERN -d INIT_STACK_ALL_ZERO
    if ((!net_demo)); then
        "$t/src/scripts/config" --file "$t/kernel/.config" -d CPU_SUP_INTEL
    fi
    if ((no_strict_rwx)); then
        "$t/src/scripts/config" --file "$t/kernel/.config" -d STRICT_KERNEL_RWX
    fi
    if ((noearlycon)); then
        "$t/src/scripts/config" --file "$t/kernel/.config" -d SERIAL_EARLYCON
    fi
    if ((no_dynamic_sigframe)); then
        "$t/src/scripts/config" --file "$t/kernel/.config" -d DYNAMIC_SIGFRAME
    fi
    if ((no_debug_kernel)); then
        "$t/src/scripts/config" --file "$t/kernel/.config" -d DEBUG_KERNEL
    fi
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
exec xz -c -T1 $TINY_XZ_ARGS
EOF
    chmod +x "$t/encoder"
    encoder="$t/encoder"
fi
kmake() { make -C "$t/src" O="$t/kernel" KCFLAGS=-Oz XZ="$encoder" "$@"; }
kmake olddefconfig
if ((single_init)); then
    grep -Fxq 'CONFIG_X86_IOPL_IOPERM=y' "$t/kernel/.config"
    grep -Fxq '# CONFIG_TTY is not set' "$t/kernel/.config"
fi
if ((single_file_rootfs)); then
    grep -Fxq '# CONFIG_BLK_DEV_INITRD is not set' "$t/kernel/.config"
fi
if ((direct_init)); then
    grep -Fxq '# CONFIG_BINFMT_ELF is not set' "$t/kernel/.config"
fi
if ((net_demo)); then
    grep -Fxq 'CONFIG_NE2K_PCI=y' "$t/kernel/.config"
    grep -Fxq 'CONFIG_PACKET=y' "$t/kernel/.config"
    grep -Fxq 'CONFIG_POSIX_TIMERS=y' "$t/kernel/.config"
fi
if ((ash_demo)); then
    grep -Fxq 'CONFIG_BINFMT_SCRIPT=y' "$t/kernel/.config"
    grep -Fxq 'CONFIG_COMPAT_32BIT_TIME=y' "$t/kernel/.config"
fi
if ((vga_demo)); then
    grep -Fxq 'CONFIG_X86_IOPL_IOPERM=y' "$t/kernel/.config"
    grep -Fxq 'CONFIG_DEVMEM=y' "$t/kernel/.config"
fi
    if ((desktop_demo)); then
        for symbol in INPUT INPUT_KEYBOARD KEYBOARD_ATKBD SERIO SERIO_I8042 VT VT_CONSOLE VGA_CONSOLE; do
            grep -Fxq "CONFIG_${symbol}=y" "$t/kernel/.config"
        done
    fi
if ((elf_stage)); then
    grep -Fxq 'CONFIG_X86_TINY_GC=y' "$t/kernel/.config"
    grep -Fxq 'CONFIG_LD_DEAD_CODE_DATA_ELIMINATION=y' "$t/kernel/.config"
fi
if ((tiny486)); then
    grep -Fxq 'CONFIG_M486=y' "$t/kernel/.config"
    if ((net_demo)); then
        grep -Fxq 'CONFIG_CPU_SUP_INTEL=y' "$t/kernel/.config"
    else
        grep -Fxq '# CONFIG_CPU_SUP_INTEL is not set' "$t/kernel/.config"
    fi
    grep -Fxq 'CONFIG_INIT_STACK_NONE=y' "$t/kernel/.config"
    ((no_strict_rwx)) && grep -Fxq '# CONFIG_STRICT_KERNEL_RWX is not set' "$t/kernel/.config"
    ((!noearlycon)) || ! grep -Fxq 'CONFIG_SERIAL_EARLYCON=y' "$t/kernel/.config"
    if ((no_dynamic_sigframe)); then
        ! grep -Fxq 'CONFIG_DYNAMIC_SIGFRAME=y' "$t/kernel/.config"
    fi
    if ((no_debug_kernel)); then
        ! grep -Fxq 'CONFIG_DEBUG_KERNEL=y' "$t/kernel/.config"
    fi
    grep -Fxq 'CONFIG_X86_TINY_GC=y' "$t/kernel/.config"
    grep -Fxq 'CONFIG_LD_DEAD_CODE_DATA_ELIMINATION=y' "$t/kernel/.config"
fi
if [[ $mode != release-tuned ]]; then
    grep -Fxq '# CONFIG_PERF_EVENTS is not set' "$t/kernel/.config"
    grep -Fxq 'CONFIG_INSTRUCTION_DECODER=y' "$t/kernel/.config"
fi
kmake -j"${JOBS:-$(nproc)}" bzImage
if ((direct_init)); then
    grep -Eq ' tiny_load_init$' "$t/kernel/System.map"
    if grep -Eq ' (load_elf_binary|populate_single_init|prepare_namespace)$' "$t/kernel/System.map"; then
        echo 'The direct init kernel retained a file-based init or disk-root path' >&2
        exit 1
    fi
fi
if ((single_file_rootfs)); then
    if grep -Eq ' (unpack_to_rootfs|memory_open|misc_init|__ia32_sys_(mount_setattr|pselect6|waitid))$' \
            "$t/kernel/System.map"; then
        echo 'The one-shot kernel retained an omitted initramfs, character-device, or syscall path' >&2
        exit 1
    fi
fi
if ((cache_lab)); then
    for handler in munmap mlock sched_setaffinity sched_getaffinity clock_gettime32 clock_gettime; do
        grep -Eq " __ia32_sys_${handler}$" "$t/kernel/System.map" || {
            echo "Missing linked i386 cache lab syscall: $handler" >&2
            exit 1
        }
    done
    size=$(stat -c '%s' "$t/kernel/arch/x86/boot/bzImage")
    ((size < 500000)) || { echo "Cache lab exceeds the 500,000-byte budget: $size" >&2; exit 1; }
fi
"${CROSS_COMPILE}objcopy" -R .comment -S "$t/kernel/vmlinux" "$t/ordinary.elf"
mkdir -p "$out"
python3 "$repo/scripts/measure-stream.py" "$t/kernel" "$t/ordinary.elf" > "$out/sizes.json"
if ((tiny486)); then
    if ((text_stage)); then
        if ((net_demo)); then
            # dmesg needs printk; printk disables the fixed-486 text profile's
            # Kconfig gate and brings back code checked by its size assertions.
            # This capability-focused build keeps printk and validates by boot.
            text_check=()
        else
            text_check=(--require-cut)
            if ((single_init)); then
                text_check+=(--without-uart)
            fi
            ((text_stage < 4)) || text_check+=(--require-no-ramfs-throttle)
            if ((text_stage >= 5)); then
                text_check+=(--require-no-mitigations)
            fi
            if ((text_stage >= 6)); then
                text_check+=(--require-no-crypto-selftests)
            fi
        fi
        if ((vga_demo)); then
            cp "$t/vgaretro.elf" "$out/vgaretro.elf"
            touch "$out/vga.profile"
        fi
        python3 "$repo/scripts/check-text-link.py" "$t/kernel" "${text_check[@]}"
    fi
    account_flags=()
    if ((single_file_rootfs)); then
        account_flags+=(--init-elf "$t/init.elf")
    fi
    python3 "$repo/scripts/account-kernel-elf.py" "${account_flags[@]}" "$t/kernel" > "$out/sections.tsv"
    "${CROSS_COMPILE}nm" -S "$t/kernel/vmlinux" | \
        python3 "$repo/scripts/list-text-symbols.py" > "$out/function-sizes.tsv"
fi
cp "$t/kernel/arch/x86/boot/bzImage" "$out/bzImage"
if ((tiny486)); then
    cp "$t/kernel/arch/x86/boot/compressed/vmlinux.bin" "$out/kernel.elf"
    cp "$t/kernel/.config" "$out/kernel.config"
    cp "$t/kernel/kernel-486.fragment" "$out/kernel-486.fragment"
    cp "$xz_recipe" "$out/xz-486.args"
    cp "$syscall_allow" "$out/syscall-keep.txt"
    if ((cache_lab)); then
        cp "$t/cachelab.elf" "$out/cachelab.elf"
        cp "$t/bb/.config" "$out/busybox.config"
    fi
    if ((tiny_userspace)); then
        if ((single_init)); then
            cp "$t/init.elf" "$out/init.elf"
        elif [[ -z $minibase || $minibase == pipeline ]]; then
            cp "$t/root/bin/tinybox" "$out/tinybox.elf"
        fi
        if [[ -n $minibase ]]; then
            cp "$t/root/Minibase-COPYING" "$out/Minibase-COPYING"
        fi
        if ((!single_file_rootfs)); then
            cp "$t/kernel/rootfs.cpio" "$out/rootfs.cpio"
        fi
    fi
    if ((bb_demo)); then
        cp "$t/busybox.elf" "$out/busybox.elf"
        cp "$t/kernel/rootfs.cpio" "$out/rootfs.cpio"
        if ((ash_demo)); then
            if ((!no_snake)); then cp "$t/snake.elf" "$out/snake.elf"; fi
            cp "$t/bb/demo.fragment" "$out/busybox-ashdemo.fragment"
            cp "$t/bb/.config" "$out/busybox.config"
            touch "$out/ashdemo.profile"
            if ((net_demo)); then
                touch "$out/netdemo.profile"
                cp "$t/upload-probe.elf" "$out/upload-probe.elf"
            fi
            if ((full_demo)); then
                touch "$out/fulldemo.profile"
                cp "$repo/experiments/minimal-userspace/busybox-full.fragment" "$out/busybox-full.fragment"
            fi
            if ((showcase_demo)); then
                touch "$out/showcase.profile"
                cp "$repo/experiments/minimal-userspace/busybox-showcase.fragment" "$out/busybox-showcase.fragment"
            fi
            if ((desktop_demo)); then
                touch "$out/desktop.profile"
                cp "$repo/experiments/minimal-userspace/tiny-desktop" "$out/tiny-desktop"
            fi
        else
            cp "$t/ramapp.elf" "$out/ramapp.elf"
            cp "$repo/experiments/minimal-userspace/busybox-demo.fragment" "$out/busybox-demo.fragment"
        fi
    fi
fi
if [[ $mode == both-cut ]] || ((elf_stage)); then
    # Strip Kbuild's four-byte length trailer to export an ordinary standalone XZ file.
    head -c -4 "$t/kernel/arch/x86/boot/compressed/vmlinux.bin.xz" > "$out/kernel.elf.xz"
    if ((tiny486)) || [[ $mode == elf-indexed ]]; then
        cp "$t/kernel/arch/x86/boot/compressed/vmlinux.bin" "$out/kernel.elf"
        (cd "$out"; sha256sum bzImage kernel.elf.xz kernel.elf > SHA256SUMS)
    else
        (cd "$out"; sha256sum bzImage kernel.elf.xz > SHA256SUMS)
    fi
else
    (cd "$out"; sha256sum bzImage > SHA256SUMS)
fi
if ((tiny486)); then
    if ((cache_lab)); then
        : # This profile is built and inspected without starting QEMU.
    elif ((single_init)); then
        for ram in 4 3; do
            log="$out/serial.txt"
            [[ $ram == 4 ]] || log="$out/serial-${ram}MiB.txt"
            python3 "$repo/experiments/minibase/footprint-smoke.py" single-init-486 "$out/bzImage" \
                --ram "$ram" --log "$log"
        done
    elif [[ $minibase == workbench || $minibase == cmd ]]; then
        smoke_flags=(--kernel-version 6.1.192)
        if [[ $minibase == cmd ]]; then
            smoke_flags+=(--cmd-only)
        fi
        if ((pareto)); then
            smoke_flags+=(--extra-tools)
        fi
        smoke="$repo/experiments/minibase/smoke.py"
        python3 "$smoke" "$out/bzImage" "${smoke_flags[@]}" --ram 4 --log "$out/serial.txt"
        python3 "$smoke" "$out/bzImage" "${smoke_flags[@]}" --ram 3 --log "$out/serial-3MiB.txt"
    elif ((desktop_demo)); then
        bash "$repo/scripts/build-desktop-games.sh" "$repo/dist/desktop-apps" > "$out/desktop-app-sizes.txt"
        python3 "$repo/scripts/desktop-smoke.py" "$out" --ram 6 --cpu 486 --apps "$repo/dist/desktop-apps" --log "$out/desktop-smoke.log" || exit $?
    elif ((ash_demo)); then
        python3 "$repo/scripts/smoke.py" "$out" --ram 16 --cpu 486 --full-demo --log "$out/full-demo-serial.txt" || exit $?
    elif ((pareto && bb_demo && !cache_lab)); then
        python3 "$repo/scripts/smoke.py" "$out" --ram 4 --cpu 486 --full-demo --log "$out/serial.txt"
    else
        python3 "$repo/scripts/smoke.py" "$out" --ram 4 --cpu 486 --log "$out/serial.txt" || exit $?
    fi
    if ((noearlycon && !ash_demo && !cache_lab && !single_init)) && [[ $minibase != workbench && $minibase != cmd ]]; then
        smoke_flags=()
        if ((pareto && bb_demo)); then
            smoke_flags+=(--full-demo)
        fi
        python3 "$repo/scripts/smoke.py" "$out" --ram 3 --cpu 486 "${smoke_flags[@]}" --log "$out/serial-3MiB.txt" || exit $?
    fi
    if ((net_demo)) && ((!desktop_demo)); then
        python3 "$repo/scripts/ram-sweep.py" "$out" --max 8 --jobs 1 --timeout 5 \
            --cpu 486 --full-demo > "$out/ram-full-demo.tsv" || exit $?
        python3 "$repo/scripts/xmodem-smoke.py" "$out" "$out/upload-probe.elf" --ram 6 --cpu 486 \
            > "$out/xmodem-serial.txt" 2>&1 || exit $?
    fi
    (cd "$out"; files=(bzImage kernel.elf kernel.elf.xz kernel.config \
        kernel-486.fragment sections.tsv function-sizes.tsv sizes.json \
        xz-486.args); \
        files+=(syscall-keep.txt); \
        if [[ -f cachelab.elf ]]; then files+=(cachelab.elf busybox.config); fi; \
        [[ ! -f serial.txt ]] || files+=(serial.txt); \
        [[ ! -f full-demo-serial.txt ]] || files+=(full-demo-serial.txt); \
        [[ ! -f showcase-serial.txt ]] || files+=(showcase-serial.txt); \
        [[ ! -f serial-3MiB.txt ]] || files+=(serial-3MiB.txt); \
        if ((single_init)); then files+=(init.elf); fi; \
        if [[ -f tinybox.elf ]]; then files+=(tinybox.elf); fi; \
        if [[ -n $minibase ]]; then files+=(Minibase-COPYING); fi; \
        if ((tiny_userspace && !single_file_rootfs)); then files+=(rootfs.cpio); fi; \
        if [[ -f ashdemo.profile ]]; then files+=(busybox.elf rootfs.cpio busybox-ashdemo.fragment busybox.config); \
        [[ ! -f snake.elf ]] || files+=(snake.elf); \
        elif [[ -f busybox.elf ]]; then files+=(busybox.elf ramapp.elf rootfs.cpio busybox-demo.fragment); fi; \
        [[ ! -f fulldemo.profile ]] || files+=(fulldemo.profile busybox-full.fragment); \
        [[ ! -f showcase.profile ]] || files+=(showcase.profile busybox-showcase.fragment); \
        [[ ! -f netdemo.profile ]] || files+=(netdemo.profile); \
        [[ ! -f ram.tsv ]] || files+=(ram.tsv); \
        [[ ! -f ram-full-demo.tsv ]] || files+=(ram-full-demo.tsv); \
        [[ ! -f fulldemo.profile ]] || files+=(busybox-full.fragment fulldemo.profile); \
        [[ ! -f upload-probe.elf ]] || files+=(upload-probe.elf); \
        [[ ! -f vgaretro.elf ]] || files+=(vgaretro.elf); \
        [[ ! -f vga.profile ]] || files+=(vga.profile); \
        [[ ! -f desktop.profile ]] || files+=(desktop.profile); \
        [[ ! -f desktop-smoke.log ]] || files+=(desktop-smoke.log); \
        [[ ! -f desktop-app-sizes.txt ]] || files+=(desktop-app-sizes.txt); \
        [[ ! -f desktop-ram.tsv ]] || files+=(desktop-ram.tsv); \
        [[ ! -f tiny-desktop ]] || files+=(tiny-desktop); \
        [[ ! -f desktop-preview.png ]] || files+=(desktop-preview.png); \
        [[ ! -f xmodem-serial.txt ]] || files+=(xmodem-serial.txt); \
        [[ ! -f validation.txt ]] || files+=(validation.txt); \
        sha256sum "${files[@]}" > SHA256SUMS)
else
    python3 "$repo/scripts/smoke.py" "$out" --ram 4 --log "$out/serial.txt" || exit $?
fi
cat "$out/sizes.json"
