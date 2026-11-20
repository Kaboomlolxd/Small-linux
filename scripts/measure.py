#!/usr/bin/env python3
"""Count exactly what QEMU is given, and report the inner Kbuild member separately."""
import json
from pathlib import Path
import sys

out, work = map(Path, sys.argv[1:])
cfg = (out / "kernel.config").read_text().splitlines()
external = 'CONFIG_INITRAMFS_SOURCE=""' in cfg
suffix = "gz" if "CONFIG_KERNEL_GZIP=y" in cfg else "xz"
size = lambda path: path.stat().st_size
bz = size(out / "bzImage")
init = size(out / "rootfs.cpio.gz") if external else None
data = {
    "bootable_bzImage_bytes": bz,
    "kbuild_compressed_member_bytes": size(work / "kernel/arch/x86/boot/compressed" / ("vmlinux.bin." + suffix)),
    "external_initramfs_gzip_bytes": init,
    "embedded_initramfs": not external,
    "raw_cpio_bytes": size(work / "rootfs.cpio"),
    "static_busybox_elf_bytes": size(work / "busybox.elf"),
    "total_guest_boot_bytes": bz + (init or 0),
}
(out / "sizes.json").write_text(json.dumps(data, indent=2) + "\n")
print(json.dumps(data))
