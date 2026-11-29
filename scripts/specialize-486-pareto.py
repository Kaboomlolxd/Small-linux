#!/usr/bin/env python3
"""Apply the compact boot wrapper and fixed initramfs cuts to a 486 build tree."""

import argparse
from pathlib import Path
import re
import struct


def replace(root, name, old, new):
    path = root / name
    source = path.read_text()
    if source.count(old) != 1:
        raise ValueError(f"{name}: expected one occurrence of {old!r}")
    path.write_text(source.replace(old, new))


def compact_wrapper(root, modern=False):
    if modern:
        replace(root, "arch/x86/boot/compressed/Makefile",
                "$(CONFIG_X86_MINIBASE_SMALL),-Os,-O2", "$(CONFIG_X86_MINIBASE_SMALL),-Oz,-O2")
    else:
        replace(root, "arch/x86/boot/compressed/Makefile", ":= -m$(BITS) -O2", ":= -m$(BITS) -Oz")
    replace(root, "arch/x86/boot/compressed/vmlinux.lds.S", ".data :\tALIGN(0x1000)", ".data :\tALIGN(32)")


def compact_lean_kernel(root, single_init):
    if not single_init:
        for name in ("tty_io.c", "n_tty.c", "serial/serial_core.c"):
            path = root / "drivers/tty" / name
            source = path.read_text()
            # The lean syscall table has no ioctl, poll, or async notification entry.
            callbacks = r"^\s*\.(?:poll|unlocked_ioctl|compat_ioctl|ioctl|fasync)\s*=\s*(?:tty_|hung_up_tty_|n_tty_|uart_)\w+,\n"
            output, count = re.subn(callbacks, "", source, flags=re.MULTILINE)
            if count == 0:
                raise ValueError(f"{name}: expected to find TTY callbacks")
            path.write_text(output)

        replace(root, "init/main.c", 'static char *ramdisk_execute_command = "/init";',
                'static char *ramdisk_execute_command = "/bin/sh";')
    replace(root, "init/main.c",
            "\t\tramdisk_execute_command = NULL;\n\t\tprepare_namespace();",
            '\t\tpanic("Required embedded init is missing: %s", ramdisk_execute_command);')

    # The kernel is fixed at 1 MiB and begins with a small identity map.
    header = "arch/x86/include/asm/pgtable_32.h"
    declaration = "#define LOWMEM_PAGES ((((_ULL(2)<<31) - __PAGE_OFFSET) >> PAGE_SHIFT))"
    replace(root, header, declaration,
            declaration + "\n#define EARLY32_TABLE_PAGES PAGE_TABLE_SIZE((32 * 1024 * 1024) / PAGE_SIZE)")
    replace(root, "arch/x86/kernel/head_32.S",
            "KERNEL_PAGES = LOWMEM_PAGES\n\nINIT_MAP_SIZE = PAGE_TABLE_SIZE(KERNEL_PAGES) * PAGE_SIZE",
            "INIT_MAP_SIZE = EARLY32_TABLE_PAGES * PAGE_SIZE")
    replace(root, "arch/x86/kernel/head32.c", "(PAGE_TABLE_SIZE(LOWMEM_PAGES) << PAGE_SHIFT)",
            "(EARLY32_TABLE_PAGES << PAGE_SHIFT)")
    replace(root, "arch/x86/kernel/vmlinux.lds.S", "\t_end = .;",
            '\t_end = .;\n\tASSERT(_end - LOAD_OFFSET + 32 * 1024 <= 32 * 1024 * 1024,\n'
            '\t       "Kernel exceeds the early page-table reservation")')


def direct_elf_layout(data):
    if len(data) < 52 or data[:7] != b"\x7fELF\x01\x01\x01":
        raise ValueError("direct init requires a little-endian ELF32 executable")
    kind, machine, version, entry, phoff = struct.unpack_from("<HHIII", data, 16)
    phsize, phnum = struct.unpack_from("<HH", data, 42)
    if (kind, machine, version) != (2, 3, 1) or phsize != 32 or phoff < 52:
        raise ValueError("direct init requires a static i386 ET_EXEC")
    if phoff + phsize * phnum > len(data):
        raise ValueError("direct init has a truncated program header table")
    segments = []
    for index in range(phnum):
        row = struct.unpack_from("<8I", data, phoff + index * phsize)
        if row[0] in (2, 3) or (row[0] == 0x6474e551 and row[6] & 1):
            raise ValueError("direct init requires static code and a non-executable stack")
        if row[0] == 1:
            segments.append(row)
    if len(segments) != 1:
        raise ValueError("direct init requires exactly one load segment")
    _, offset, address, _, filesz, memsz, flags, _ = segments[0]
    if (offset or flags != 5 or filesz != memsz or filesz != len(data) or
            filesz > 4096 or not 4096 <= address <= 0x80000000 or address % 4096 or
            not address + phoff + phsize * phnum <= entry < address + filesz):
        raise ValueError("direct init requires a single page-aligned RX image containing its entry")
    return f"#define TINY_INIT_LOAD {address:#x}UL\n#define TINY_INIT_ENTRY {entry:#x}UL\n"


def install_builtin_init(root, executable, direct=False):
    repo = Path(__file__).resolve().parents[1]
    name = "single-486-direct.c" if direct else "single-486-rootfs.c"
    source = repo / "experiments/minibase" / name
    (root / "init/noinitramfs.c").write_bytes(source.read_bytes())
    data = executable.read_bytes()
    rows = [", ".join(f"0x{byte:02x}" for byte in data[start:start + 12])
            for start in range(0, len(data), 12)]
    layout = direct_elf_layout(data) if direct else ""
    (root / "init/tiny-single-init-elf.h").write_text(layout + ",\n".join(rows) + ",\n")
    replace(root, "init/main.c", "\tconsole_on_rootfs();\n", "")


def load_init_directly(root):
    (root / "include/linux/tiny-single-init.h").write_text(
        "#include <linux/init.h>\n"
        "struct mm_struct;\n"
        "int __init tiny_init_install_mm(struct mm_struct *mm);\n"
        "void __init tiny_load_init(void);\n")
    with (root / "fs/exec.c").open("a") as source:
        source.write(
            "\n#include <linux/tiny-single-init.h>\n"
            "int __init tiny_init_install_mm(struct mm_struct *mm)\n"
            "{\n"
            "\tint ret = exec_mmap(mm);\n\n"
            "\tif (!ret)\n"
            "\t\tup_write(&current->signal->exec_update_lock);\n"
            "\treturn ret;\n"
            "}\n")

    name = "init/main.c"
    path = root / name
    source = path.read_text()
    start = source.index("static int run_init_process(")
    end = source.index("static noinline void __init kernel_init_freeable(void);", start)
    path.write_text(source[:start] + source[end:])
    replace(root, name, "#include <linux/init.h>\n",
            "#include <linux/init.h>\n#include <linux/tiny-single-init.h>\n")
    replace(root, name, "static int __ref kernel_init(void *unused)\n{\n\tint ret;\n",
            "static int __ref kernel_init(void *unused)\n{\n")
    replace(root, name, "\tfree_initmem();\n", "\ttiny_load_init();\n\tfree_initmem();\n")
    source = path.read_text()
    start = source.index("\tif (ramdisk_execute_command) {", source.index("static int __ref kernel_init("))
    end = source.index("\n}", start)
    path.write_text(source[:start] + "\treturn 0;" + source[end:])
    replace(root, name,
            "\tif (init_eaccess(ramdisk_execute_command) != 0) {\n"
            '\t\tpanic("Required embedded init is missing: %s", ramdisk_execute_command);\n\t}\n',
            "")


def keep_only_ram_root(root):
    # setup_arch() still references root_mountflags and ROOT_DEV. Keep those
    # boot variables and the ramfs type used by the normal VFS startup.
    (root / "init/do_mounts.c").write_text(
        "// SPDX-License-Identifier: GPL-2.0-only\n"
        "#include <linux/fs.h>\n"
        "#include <linux/init.h>\n"
        "#include <linux/ramfs.h>\n"
        "#include <linux/root_dev.h>\n\n"
        "#include <uapi/linux/mount.h>\n\n"
        "int root_mountflags = MS_RDONLY | MS_SILENT;\n"
        "dev_t ROOT_DEV;\n\n"
        "struct file_system_type rootfs_fs_type = {\n"
        '\t.name = "rootfs",\n'
        "\t.init_fs_context = ramfs_init_fs_context,\n"
        "\t.kill_sb = kill_litter_super,\n"
        "};\n\n"
        "void __init init_rootfs(void)\n{\n}\n")


def omit_unused_character_devices(root):
    # The only file is /init, whose UART access goes through ioperm.
    makefile = "drivers/char/Makefile"
    replace(root, makefile, "obj-y\t\t\t\t+= mem.o random.o\n", "obj-y\t\t\t\t+= random.o\n")
    replace(root, makefile, "obj-y\t\t\t\t+= misc.o\n", "")


def drop_unreachable_syscall_bodies(root):
    # The exception or alternatives tables keep these bodies live even though
    # the one-shot syscall table already routes their numbers to ENOSYS.
    for name, syscall in (("fs/namespace.c", "mount_setattr"),
                          ("fs/select.c", "pselect6"), ("kernel/exit.c", "waitid")):
        path = root / name
        pattern = rf"^SYSCALL_DEFINE\d\({syscall},.*?^}}\n"
        source, count = re.subn(pattern, "", path.read_text(), flags=re.MULTILINE | re.DOTALL)
        if count != 1:
            raise ValueError(f"{name}: expected the {syscall} syscall body")
        path.write_text(source)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source_tree", type=Path)
    variant = parser.add_mutually_exclusive_group()
    variant.add_argument("--lean", action="store_true")
    variant.add_argument("--single-init", action="store_true")
    variant.add_argument("--modern", action="store_true")
    parser.add_argument("--builtin-init", type=Path, help="install one ELF directly into rootfs")
    parser.add_argument("--direct-init", action="store_true", help="map the built-in ELF without a file")
    args = parser.parse_args()
    if args.builtin_init and not args.single_init:
        parser.error("--builtin-init requires --single-init")
    if args.direct_init and not args.builtin_init:
        parser.error("--direct-init requires --builtin-init")
    compact_wrapper(args.source_tree, modern=args.modern)
    if args.lean or args.single_init:
        compact_lean_kernel(args.source_tree, args.single_init)
    if args.builtin_init:
        install_builtin_init(args.source_tree, args.builtin_init, args.direct_init)
        omit_unused_character_devices(args.source_tree)
        drop_unreachable_syscall_bodies(args.source_tree)
        if args.direct_init:
            load_init_directly(args.source_tree)
            keep_only_ram_root(args.source_tree)


if __name__ == "__main__":
    main()
