#!/usr/bin/env python3
"""Compare compiled i686 inat.o files from the elf-small and elf-indexed builds."""
import re
import struct
import subprocess
import sys
from pathlib import Path


def sections(path):
    data = path.read_bytes()
    if data[:6] != b"\x7fELF\x01\x01":
        raise ValueError("expected little-endian ELF32")
    offset, = struct.unpack_from("<I", data, 32)
    stride, count, names = struct.unpack_from("<HHH", data, 46)
    rows = [struct.unpack_from("<10I", data, offset+i*stride) for i in range(count)]
    out = {}
    for name, _, _, _, pos, size, *_ in rows:
        start = rows[names][4] + name
        out[data[start:data.index(0, start)].decode()] = data[pos:pos+size]
    return out


def selectors(path):
    out = {}
    current = None
    for line in subprocess.check_output(["readelf", "-rW", path], text=True).splitlines():
        if line.startswith("Relocation section "):
            m = re.search(r"\.rel\.rodata\.(inat_(?:avx|escape|group)_tables)'", line)
            current = out.setdefault(m[1], []) if m else None
        elif current is not None and re.match(r"^[0-9a-fA-F]+\s", line):
            offset, _, typ, value, target = line.split()
            current.append((offset, typ, value, target))
    return out


def verify(before, after):
    ref, packed = sections(before), sections(after)
    words = [v[0] for v in struct.iter_unpack("<I", packed[".rodata.inat_words"])]
    keys = lambda s: {k for k in s if re.fullmatch(r"\.rodata\.inat_(?:primary_table|(?:avx|group|escape)_table_[\d_]+)", k)}
    if keys(ref) != keys(packed) or not keys(ref):
        raise ValueError("opcode tables missing or added")
    count = 0
    for name in sorted(keys(ref)):
        decoded = b"".join(struct.pack("<I", words[i]) for i in packed[name])
        if decoded != ref[name]:
            raise ValueError("opcode attributes differ: " + name)
        count += len(packed[name])
    links = selectors(before)
    if len(links) != 3 or links != selectors(after):
        raise ValueError("selector pointer relocations differ")
    for name in links:
        if ref[".rodata."+name] != packed[".rodata."+name]:
            raise ValueError("selector array bytes differ: " + name)
    print(f"PASS: {len(keys(ref))} opcode tables, all {count} entries including zero slots, "
          f"{len(words)} dictionary slots including zero, all {sum(map(len, links.values()))} "
          f"pointers in the three selector arrays match")


if __name__ == "__main__":
    verify(*map(Path, sys.argv[1:]))
