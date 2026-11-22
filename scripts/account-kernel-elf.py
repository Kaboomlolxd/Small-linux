#!/usr/bin/env python3
"""Account for the on-disk ELF using the section map of its unstripped i386 link."""
import argparse
from pathlib import Path
import struct


def account(build):
    link = (build / "vmlinux").read_bytes()
    raw = (build / "arch/x86/boot/compressed/vmlinux.bin").read_bytes()
    cpio = (build / "rootfs.cpio").read_bytes()
    if any(b[:6] != b"\x7fELF\x01\x01" for b in (link, raw)):
        raise ValueError("expected two little-endian ELF32 files")
    off, = struct.unpack_from("<I", link, 32)
    stride, count, names = struct.unpack_from("<HHH", link, 46)
    rows = [struct.unpack_from("<10I", link, off + i*stride) for i in range(count)]
    disk, mem, spans = {}, {}, []
    for name, typ, flags, _, pos, size, *_ in rows:
        if not flags & 2 or not size:  # SHF_ALLOC
            continue
        i = rows[names][4] + name
        label = link[i:link.index(0, i)].decode()
        if typ == 8:  # SHT_NOBITS
            mem[label] = size
            continue
        if raw[pos:pos+size] != link[pos:pos+size]:
            raise ValueError(f"shipped ELF and link differ in {label}")
        spans.append((pos, pos+size))
        disk[label] = size
        if label == ".init.data":
            if not cpio or link[pos:pos+size].count(cpio) != 1:
                raise ValueError("expected one exact cpio in .init.data")
            disk["embedded cpio"] = len(cpio)
            disk[label] -= len(cpio)
    spans.sort()
    if any(b > c for (_, b), (c, _) in zip(spans, spans[1:])):
        raise ValueError("overlapping on-disk sections")
    if "embedded cpio" not in disk:
        raise ValueError("missing cpio")
    disk["ELF headers and file gaps"] = len(raw) - sum(disk.values())
    disk["TOTAL on disk"] = len(raw)
    return disk, mem


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("builds", type=Path, nargs="+",
                   help="one build to list its areas, or baseline and candidate to compare")
    a = p.parse_args()
    if len(a.builds) == 1:
        disk, memory = account(a.builds[0])
        print("category\tarea\tbytes")
        for category, values in (("file", disk), ("memory only", memory)):
            for name, size in values.items():
                print(category, name, size, sep="\t")
    elif len(a.builds) == 2:
        before, after = map(account, a.builds)
        print("category\tarea\tbefore_bytes\tafter_bytes\tsaved_bytes")
        for category, old, new in zip(("file", "memory only"), before, after):
            for name in dict.fromkeys([*old, *new]):
                b, n = old.get(name, 0), new.get(name, 0)
                print(category, name, b, n, b-n, sep="\t")
    else:
        p.error("provide one build for a breakdown, or two builds for a comparison")
