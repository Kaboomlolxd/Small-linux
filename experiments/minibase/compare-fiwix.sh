#!/usr/bin/env bash
# Build and boot the same serial diagnostic on a minimal Fiwix kernel.
set -euo pipefail
umask 022
repo=$(cd "$(dirname "$0")/../.." && pwd)
cache=${TINY_CACHE:-"$HOME/.cache/tiny-serial"}
toolchain=${CROSS_COMPILE:-"$cache/tool/bin/i686-linux-"}
out=$(realpath -m "${1:-"$repo/dist/footprint/fiwix"}")
revision=134618aa06038c1c23cc7335d59a2ebdbed8dc8c
ram=${FIWIX_RAM:-3M}
mkfs=${FIWIX_MKE2FS:-mke2fs}
debugfs=${FIWIX_DEBUGFS:-debugfs}
root_blocks=60
mkdir -p "$cache" "$out"
trial=$(mktemp -d "$cache/fiwix-build.XXXXXXXX")
src="$trial/src"
echo "Fiwix build tree: $trial"
git init -q "$src"
git -C "$src" fetch -q --depth 1 https://github.com/mikaku/Fiwix.git "$revision"
git -C "$src" checkout -q --detach FETCH_HEAD
[[ $(git -C "$src" rev-parse HEAD) == "$revision" ]]
cat > "$src/include/fiwix/custom_config.h" <<'EOF'
#undef CONFIG_NET
#undef CONFIG_SYSVIPC
#undef CONFIG_PCI_NAMES
#undef CONFIG_BGA
#undef CONFIG_PSAUX
#undef CONFIG_UNIX98_PTYS
#undef CONFIG_VERBOSE_SEGFAULTS
EOF
sed -i 's/-O2 -fno-pie/-Os -fno-pie/' "$src/Makefile"
# The root is a RAM disk. Omit the floppy and ATA drivers and their probes.
sed -i '/^[[:space:]]*\(floppy_init\|ata_init\)();$/d' "$src/mm/swapper.c"
sed -i '/^OBJS = /{N;s/OBJS = .*\n.*ramdisk.o blk_queue.o/OBJS = part.o ramdisk.o blk_queue.o/;}' \
    "$src/drivers/block/Makefile"
# These procfs reports refer to tables owned by the omitted disk drivers.
sed -i '/^int data_proc_dma(/,/^}/c\int data_proc_dma(char *buffer, __pid_t pid) { return 0; }' \
    "$src/fs/procfs/data.c"
sed -i '/^int data_proc_partitions(/,/^}/c\int data_proc_partitions(char *buffer, __pid_t pid) { return 0; }' \
    "$src/fs/procfs/data.c"
make -C "$src" -j"${JOBS:-$(nproc)}" CONFFLAGS=-DCUSTOM_CONFIG_H CROSS_COMPILE="$toolchain" > "$trial/build.log" 2>&1 || {
    tail -40 "$trial/build.log" >&2
    exit 1
}
"${toolchain}objcopy" --strip-all "$src/fiwix" "$trial/fiwix"

# Fiwix's ELF loader expects a writable last load segment for its zero-fill.
cat > "$trial/init.lds" <<'EOF'
ENTRY(_start)
PHDRS {
    text PT_LOAD FLAGS(5);
    data PT_LOAD FLAGS(6);
    stack PT_GNU_STACK FLAGS(6);
}
SECTIONS {
    . = 0x08048000 + SIZEOF_HEADERS;
    .text : { *(.text) *(.rodata) } :text
    . = ALIGN(4096);
    .data : { BYTE(0); } :data
    /DISCARD/ : { *(.note*) *(.comment*) }
}
EOF
mkdir -p "$trial/root/sbin" "$trial/root/dev"
"${toolchain}gcc" -m32 -c "$repo/experiments/minibase/single-init-486.S" -o "$trial/init.o"
"${toolchain}ld" -m elf_i386 --build-id=none -s -T "$trial/init.lds" \
    "$trial/init.o" -o "$trial/root/sbin/init"
"${toolchain}objcopy" --strip-section-headers "$trial/root/sbin/init"

(
    cd "$trial"
    export LD_LIBRARY_PATH=${FIWIX_E2FS_LIBRARY_PATH:-${LD_LIBRARY_PATH:-}}
    truncate -s "$((root_blocks * 1024))" root.ext2
    "$mkfs" -F -q -t ext2 -b 1024 -I 128 -m 0 -N 16 -O none -d root root.ext2 "$root_blocks"
    printf 'cd /dev\nmknod console c 5 1\nset_super_value rev_level 0\n' | \
        "$debugfs" -w -f - root.ext2
    truncate -s "$((root_blocks * 1024))" root.ext2
)
(
    cd "$trial"
    timeout 30 qemu-system-i386 -machine pc,accel=tcg -cpu 486 -m "$ram" \
        -nodefaults -display none -monitor none -nic none -serial stdio -no-reboot \
        -kernel fiwix -initrd root.ext2 \
        -append 'initrd=root.ext2 console=/dev/ttyS0 root=/dev/ram0 rootfstype=ext2 ps2_noreset' \
        </dev/null > serial.txt 2>&1
    grep -q '^Fiwix 1\.8\.0 i386' serial.txt
    [[ $(grep -c '^single-init: done' serial.txt) == 1 ]]
)
cp "$trial/fiwix" "$trial/root.ext2" "$trial/serial.txt" "$out/"
cp "$trial/root/sbin/init" "$out/init.elf"
printf '%s\n' "$revision" > "$out/revision.txt"
(cd "$out"; sha256sum fiwix root.ext2 init.elf serial.txt revision.txt > SHA256SUMS)
stat -c '%s %n' "$out/fiwix" "$out/root.ext2"
