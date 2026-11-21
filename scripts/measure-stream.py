#!/usr/bin/env python3
"""Check the Kbuild member against the kernel ELF and report exact on-disk sizes."""
import hashlib
import json
import lzma
from pathlib import Path
import struct
import sys


def load_info(elf, mask_section_fields=False):
    if elf[:6] != b"\x7fELF\x01\x01":
        raise ValueError("expected little-endian ELF32")
    entry, phoff = struct.unpack_from("<II", elf, 24)
    stride, count = struct.unpack_from("<HH", elf, 42)
    table = elf[phoff:phoff+stride*count]
    if mask_section_fields:
        # BusyBox maps the ELF header in its first read-only segment. Removing
        # its section table changes exactly these metadata fields in that page.
        elf = bytearray(elf)
        elf[32:36] = bytes(4)  # e_shoff
        elf[46:52] = bytes(6)  # e_shentsize, e_shnum, e_shstrndx
    segments = []
    for i in range(count):
        typ, off, _, _, size, *_ = struct.unpack_from("<8I", table, i*stride)
        if typ == 1:
            segments.append(elf[off:off+size])
    if not segments:
        raise ValueError("no loadable segments")
    return entry, table, segments


def measure(kernel, ordinary):
    boot = kernel/"arch/x86/boot"
    raw = (boot/"compressed/vmlinux.bin").read_bytes()
    member = (boot/"compressed/vmlinux.bin.xz").read_bytes()
    dec = lzma.LZMADecompressor()
    if dec.decompress(member) != raw or not dec.eof or dec.unused_data != struct.pack("<I", len(raw)):
        raise ValueError("XZ round-trip or Kbuild length trailer mismatch")
    if load_info(ordinary.read_bytes()) != load_info(raw):
        raise ValueError("entry, program headers or PT_LOAD bytes differ from ordinary stripped ELF")
    image = (boot/"bzImage").read_bytes()
    if image.count(member) != 1:
        raise ValueError("expected exactly one complete member in the actual boot image")
    return dict(kernel_elf_bytes=len(raw), kernel_elf_sha256=hashlib.sha256(raw).hexdigest(),
                xz_stream_bytes=len(member)-4, kbuild_member_bytes=len(member),
                total_guest_boot_bytes=len(image), bzImage_sha256=hashlib.sha256(image).hexdigest(),
                program_headers_and_load_bytes_match=True)


if __name__ == "__main__":
    if sys.argv[1] == "--compare-userspace":
        a, b = [Path(p).read_bytes() for p in sys.argv[2:]]
        if load_info(a, True) != load_info(b, True) or b[32:36] != bytes(4) or b[46:52] != bytes(6):
            raise ValueError("unexpected change to the loadable BusyBox ELF")
        print("BusyBox entry, program headers and mapped bytes match except section-table header fields")
    else:
        print(json.dumps(measure(*map(Path, sys.argv[1:])), indent=2))
