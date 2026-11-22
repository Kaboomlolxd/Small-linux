#!/usr/bin/env python3
"""Compare lossless XZ encodings of the exact stripped kernel ELF; retain the winner."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import csv
import hashlib
import lzma
import os
from pathlib import Path
import shlex
import struct
import subprocess


def text_end(data, section_source=None):
    """Offset of .text end; section_source may supply metadata for a stripped ELF."""
    if data[:6] != b"\x7fELF\x01\x01":
        raise ValueError("expected little-endian ELF32")
    meta = data if section_source is None else section_source.read_bytes()
    table, = struct.unpack_from("<I", meta, 32)
    stride, count, names = struct.unpack_from("<HHH", meta, 46)
    sections = [struct.unpack_from("<10I", meta, table+i*stride) for i in range(count)]
    text_addr = text_size = None
    for name, _, _, addr, _, size, *_ in sections:
        if meta.startswith(b".text\0", sections[names][4]+name):
            text_addr, text_size = addr, size
            break
    if text_addr is None:
        raise ValueError("no .text section")
    if section_source is None:
        return next(pos+size for name, _, _, _, pos, size, *_ in sections
                    if data.startswith(b".text\0", sections[names][4]+name))
    phoff, = struct.unpack_from("<I", data, 28)
    phsize, phnum = struct.unpack_from("<HH", data, 42)
    for index in range(phnum):
        kind, off, vaddr, _, filesz, _, _, _ = struct.unpack_from(
            "<8I", data, phoff+index*phsize)
        if kind == 1 and vaddr <= text_addr < text_addr+text_size <= vaddr+filesz:
            return off + text_addr + text_size - vaddr
    raise ValueError(".text does not map to a file-backed PT_LOAD segment")


def search(raw, out, jobs, section_source=None):
    out.mkdir(exist_ok=True, parents=True)
    env = {k:v for k,v in os.environ.items() if k not in ("XZ_OPT", "XZ_DEFAULTS")}
    fixed = ["-c", "-T1", "--check=crc32"]
    def encode(trial):
        label, flags = trial
        buf = subprocess.run(["xz", *fixed, *flags], input=raw, stdout=subprocess.PIPE,
                             env=env, check=True).stdout
        if lzma.decompress(buf) != raw:
            raise ValueError("round trip failed: " + label)
        return (label, flags, buf)

    ref = ["--x86", "--lzma2=dict=32MiB"]
    trials = [("upstream-T1", ref), ("no-x86", ref[1:])]
    # The input fits in 2 MiB. Keep CRC32 and the upstream-compatible x86/LZMA2 decoder.
    for extreme in ("6", "9e"):
        for dictionary in ("1MiB", "2MiB", "4MiB"):
            for lc in range(5):
                for pb in range(3):
                    lz = f"--lzma2=preset={extreme},dict={dictionary},lc={lc},pb={pb}"
                    trials.append((f"p{extreme}-d{dictionary}-lc{lc}-pb{pb}", ["--x86", lz]))
    where = text_end(raw, section_source)
    trials.append(("split-after-text", [*ref, f"--block-list={where},0"]))
    trials.append(("no-x86-after-text", [*ref, "--filters1=lzma2:dict=2MiB",
                                         f"--block-list=0:{where},1:0"]))
    best = None
    rows = []
    with ThreadPoolExecutor(max_workers=jobs) as pool:
        def compare(variants):
            nonlocal best
            for name, flags, buf in pool.map(encode, variants):
                rows.append([name, len(buf), shlex.join(fixed + flags)])
                if best is None or len(buf) < len(best[2]):
                    best = name, flags, buf
        compare(trials)
        # Tune the best single-block lc/pb model. Keep selection deterministic.
        strongest = min((r for r in rows if r[0].startswith("p")), key=lambda r:r[1])
        model = shlex.split(strongest[2])[-1]
        compare([(f"refine-lp{lp}-nice{nice}-d{depth}", ["--x86",
                  f"{model},lp={lp},nice={nice},depth={depth}"])
                 for lp in (0, 1) if int(model.split("lc=")[1].split(",")[0])+lp <= 4
                 for nice in (32, 128, 273) for depth in (32, 256)])
    name, flags, data = best
    with (out/"trials.tsv").open("w", newline="") as f:
        wr = csv.writer(f, delimiter="\t", lineterminator="\n")
        wr.writerow(["trial", "xz_bytes", "xz_arguments"])
        wr.writerows(rows)
    (out/"winner.xz").write_bytes(data)
    (out/"winner.args").write_text(shlex.join(fixed+flags)+"\n")
    print(f"{len(rows)} lossless encodings; {name}: {len(data)} bytes; "
          f"ELF sha256={hashlib.sha256(raw).hexdigest()}", flush=True)


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("elf", type=Path)
    p.add_argument("out", type=Path)
    p.add_argument("--jobs", type=int, default=3)
    p.add_argument("--sections-from", type=Path,
                   help="full vmlinux with section headers when input is stripped")
    a = p.parse_args()
    search(a.elf.read_bytes(), a.out, a.jobs, a.sections_from)
