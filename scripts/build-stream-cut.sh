#!/usr/bin/env bash
# Rebuild an isolated experiment from the pinned tarball and the release's exact cpio.
set -euo pipefail
umask 022
repo=$(cd "$(dirname "$0")/.." && pwd)
mode=${1:-both-cut}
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
    *) echo "Unknown experiment: $mode" >&2; exit 2 ;;
esac
[[ $mode == elf-486-norwx || $mode == elf-486-min ]] && no_strict_rwx=1
[[ $mode != elf-486-noearlycon && $text_stage == 0 ]] || noearlycon=1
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
    out=$(realpath -m "$repo/experiments/kernel-elf/$mode")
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
if [[ $mode == both-cut ]] || { ((elf_stage)) && ((!tiny_userspace)); }; then
    check 945376c3f1bc3c754bb7081310a06d68528abe87d03bb258b00dabbfdf4c67bd "$release_work/busybox.elf"
    "${CROSS_COMPILE}objcopy" --strip-section-headers "$release_work/busybox.elf" "$t/busybox.elf"
    python3 "$repo/scripts/measure-stream.py" --compare-userspace "$release_work/busybox.elf" "$t/busybox.elf"
    touch -d "@$SOURCE_DATE_EPOCH" "$t/busybox.elf"
    cc -O2 "$t/src/usr/gen_init_cpio.c" -o "$t/gen_init_cpio"
    (cd "$t"; ./gen_init_cpio -t "$SOURCE_DATE_EPOCH" "$repo/config/rootfs.list" > kernel/rootfs.cpio)
fi
if ((tiny_userspace)); then
    mkdir -p "$t/root/bin"
    TINY_CACHE="$cache" bash "$repo/experiments/minimal-userspace/build.sh" "$t/root"
    touch -d "@$SOURCE_DATE_EPOCH" "$t/root/bin/tinybox"
    cc -O2 "$t/src/usr/gen_init_cpio.c" -o "$t/gen_init_cpio"
    (cd "$t"; ./gen_init_cpio -t "$SOURCE_DATE_EPOCH" \
        "$repo/experiments/minimal-userspace/rootfs.list" > kernel/rootfs.cpio)
fi
if ((elf_stage)); then
    if ((!tiny_userspace)); then
        check f5167af670d3fecb0703524e97aa9b5a283c754b12856f78f012d867c054857e "$t/kernel/rootfs.cpio"
    fi
    patches=(01-link-gc 02-share-hash-rounds 03-fold-known-answers 04-index-decoder-tables)
    for name in "${patches[@]:0:elf_stage}"; do
        (cd "$t/src"; git apply --no-index "$repo/experiments/kernel-elf/patches/$name.patch")
    done
    "$t/src/scripts/config" --file "$t/kernel/.config" -e X86_TINY_GC -e LD_DEAD_CODE_DATA_ELIMINATION
fi
if ((tiny486)); then
    if [[ $mode == elf-486 || $mode == elf-486-norwx ]]; then
        syscall_allow="$repo/experiments/kernel-elf/syscall-keep-486-base.txt"
    else
        syscall_allow="$repo/experiments/kernel-elf/syscall-keep-486.txt"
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
    cp "$repo/config/kernel-486.fragment" "$t/kernel/kernel-486.fragment"
    if ((text_stage)); then
        cat "$repo/config/kernel-486-text.fragment" >> "$t/kernel/kernel-486.fragment"
    fi
    "$t/src/scripts/kconfig/merge_config.sh" -m -O "$t/kernel" \
        "$t/kernel/.config" "$t/kernel/kernel-486.fragment"
    python3 "$repo/scripts/filter-i386-syscalls.py" \
        "$t/src/arch/x86/entry/syscalls/syscall_32.tbl" \
        "$syscall_allow" "$t/syscall_32.tbl"
    mv "$t/syscall_32.tbl" "$t/src/arch/x86/entry/syscalls/syscall_32.tbl"
    "$t/src/scripts/config" --file "$t/kernel/.config" \
        -d M686 -d M486SX -e M486 -d CPU_SUP_INTEL -e INIT_STACK_NONE \
        -d INIT_STACK_ALL_PATTERN -d INIT_STACK_ALL_ZERO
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
if ((elf_stage)); then
    grep -Fxq 'CONFIG_X86_TINY_GC=y' "$t/kernel/.config"
    grep -Fxq 'CONFIG_LD_DEAD_CODE_DATA_ELIMINATION=y' "$t/kernel/.config"
fi
if ((tiny486)); then
    grep -Fxq 'CONFIG_M486=y' "$t/kernel/.config"
    grep -Fxq '# CONFIG_CPU_SUP_INTEL is not set' "$t/kernel/.config"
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
"${CROSS_COMPILE}objcopy" -R .comment -S "$t/kernel/vmlinux" "$t/ordinary.elf"
mkdir -p "$out"
python3 "$repo/scripts/measure-stream.py" "$t/kernel" "$t/ordinary.elf" > "$out/sizes.json"
if ((tiny486)); then
    if ((text_stage)); then
        text_check=(--require-cut)
        ((text_stage < 4)) || text_check+=(--require-no-ramfs-throttle)
        if ((text_stage >= 5)); then
            text_check+=(--require-no-mitigations)
        fi
        if ((text_stage >= 6)); then
            text_check+=(--require-no-crypto-selftests)
        fi
        python3 "$repo/scripts/check-text-link.py" "$t/kernel" "${text_check[@]}"
    fi
    python3 "$repo/scripts/account-kernel-elf.py" "$t/kernel" > "$out/sections.tsv"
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
    if ((tiny_userspace)); then
        cp "$t/root/bin/tinybox" "$out/tinybox.elf"
        cp "$t/kernel/rootfs.cpio" "$out/rootfs.cpio"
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
    python3 "$repo/scripts/smoke.py" "$out" --ram 4 --cpu 486 --log "$out/serial.txt"
    if ((noearlycon)); then
        python3 "$repo/scripts/smoke.py" "$out" --ram 3 --cpu 486 --log "$out/serial-3MiB.txt"
    fi
    (cd "$out"; files=(bzImage kernel.elf kernel.elf.xz kernel.config \
        kernel-486.fragment sections.tsv function-sizes.tsv sizes.json syscall-keep.txt \
        xz-486.args serial.txt); [[ ! -f serial-3MiB.txt ]] || files+=(serial-3MiB.txt); \
        if [[ -f tinybox.elf ]]; then files+=(tinybox.elf rootfs.cpio); fi; \
        [[ ! -f ram.tsv ]] || files+=(ram.tsv); \
        [[ ! -f validation.txt ]] || files+=(validation.txt); \
        sha256sum "${files[@]}" > SHA256SUMS)
else
    python3 "$repo/scripts/smoke.py" "$out" --ram 4 --log "$out/serial.txt"
fi
cat "$out/sizes.json"
