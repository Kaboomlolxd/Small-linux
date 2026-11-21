#!/usr/bin/env python3
"""Explain the v0.1.0 bzImage using its matching Linux build tree (Linux host).

Writes JSON to stdout. Only the temporary linker map and ELF are created on disk.
Zeroing and recompression are attribution probes, not executable build variants.
"""
import argparse
from collections import Counter, defaultdict
from pathlib import Path
import hashlib
import json
import os
import re
import struct
import subprocess
import tempfile


def check(condition, msg):
    if not condition:
        raise ValueError(msg)


def sections(elf):
    """Read section addresses, offsets and sizes from an ELF32 little-endian file."""
    check(elf[:6] == b"\x7fELF\x01\x01", "not little-endian ELF32")
    offset, = struct.unpack_from("<I", elf, 32)
    step, count, names = struct.unpack_from("<HHH", elf, 46)
    rows = [struct.unpack_from("<10I", elf, offset + i * step) for i in range(count)]
    strings = rows[names][4]
    out = {}
    for name, typ, flags, addr, pos, size, *_ in rows[1:]:
        start = strings + name
        label = elf[start:elf.index(0, start)].decode()
        out[label] = (typ, flags, addr, pos, size)
    return out


def xz(data):
    env = {k: v for k, v in os.environ.items() if k not in ("XZ_DEFAULTS", "XZ_OPT")}
    return subprocess.run(["xz", "-c", "--check=crc32", "--x86",
                           "--lzma2=dict=32MiB"], input=data, stdout=subprocess.PIPE,
                          check=True, env=env).stdout


def map_ranges(linkmap, elf):
    """Exclusive file ranges. Leave pooled strings, constants and fill unattributed."""
    load = [(va, va+n, pos) for typ, flags, va, pos, n in sections(elf).values()
            if flags & 2 and typ != 8 and n]
    body = linkmap.split("Linker script and memory map\n", 1)[1]
    rows = re.finditer(r"^ (\S+)[ \t]*(?:\n[ \t]+)?(0x[\da-f]+)[ \t]+"
                       r"(0x[\da-f]+) (\S+(?:\.o|\.a\([^()]+\)))$", body, re.M)
    events = defaultdict(Counter)
    for row in rows:
        sec, address, length, obj = row.groups()
        if re.search(r"\.str\d+\.\d+|\.cst\d+", sec):
            continue
        va, n = int(address, 16), int(length, 16)
        for lo, hi, pos in load:
            if n and lo <= va < va+n <= hi:
                a = pos + va-lo
                events[a][obj] += 1
                events[a+n][obj] -= 1
                break
    result, active, last = [], Counter(), 0
    for pos in sorted({*events, len(elf)}):
        if last < pos:
            obj = next(iter(active)) if len(active) == 1 else "unattributed"
            result.append((last, pos, obj))
        active.update(events[pos])
        active = +active
        last = pos
    return result


def group(obj):
    for prefix, label in [
        ("arch/x86/events/intel/", "Perf: Intel PMU"), ("arch/x86/events/", "Perf: x86 common"),
        ("kernel/events/", "Perf: generic"), ("kernel/sched/", "Scheduler"),
        ("kernel/time/", "Timekeeping"), ("kernel/irq/", "IRQ core"), ("kernel/", "Other kernel core"),
        ("mm/", "Memory management"), ("fs/", "VFS, filesystems and ELF loader"),
        ("arch/x86/", "Other x86"), ("drivers/tty/", "TTY and serial"),
        ("drivers/base/", "Device model"), ("drivers/", "Other drivers"),
        ("lib/crypto/", "Crypto library"), ("lib/", "Other libraries"), ("init/", "Kernel init"),
        ("usr/initramfs_data.o", "Initramfs object"), ("security/", "Security hooks"),
    ]:
        if obj.startswith(prefix):
            return label
    return obj


def main():
    p = argparse.ArgumentParser(description=__doc__)
    cache = Path.home() / ".cache/tiny-serial"
    p.add_argument("--work", type=Path, default=cache/"work")
    p.add_argument("--sdk", type=Path, default=cache/"tool")
    p.add_argument("--image", type=Path, default=Path(__file__).resolve().parents[1]/"images/release/bzImage")
    args = p.parse_args()
    work = args.work.resolve()
    k = work/"kernel"
    boot = k/"arch/x86/boot"
    comp = boot/"compressed"
    bz = args.image.read_bytes()
    check(bz == (boot/"bzImage").read_bytes(), "build tree and supplied image differ")
    raw = (comp/"vmlinux.bin").read_bytes()
    member = (comp/"vmlinux.bin.xz").read_bytes()
    check(xz(raw) + struct.pack("<I", len(raw)) == member, "XZ settings do not reproduce release")
    setup = (boot/"setup.bin").read_bytes()
    outer = (boot/"vmlinux.bin").read_bytes()
    base = (bz[0x1f1]+1)*512
    check(bz[:len(setup)] == setup and bz[base:-4] == outer[:-4], "x86 wrapper mismatch")
    zsecs = sections((comp/"vmlinux").read_bytes())
    def zsize(s):
        return zsecs[s][4]
    check(bz[base+zsecs[".rodata..compressed"][2]:][:len(member)] == member, "member mismatch")
    wrapper = {"real-mode setup and header": len(setup), "setup padding": base-len(setup),
               "protected-mode entry stub": zsize(".head.text"), "XZ stream": len(member)-4,
               "uncompressed-length trailer": 4, "decompressor and boot .text": zsize(".text"),
               "wrapper .rodata": zsize(".rodata"), "wrapper .data incl. internal padding": zsize(".data")-4,
               "image CRC32": 4}
    wrapper["alignment between wrapper sections"] = len(bz)-sum(wrapper.values())
    rawsecs = {s:n for s,(typ,fl,va,pos,n) in sections(raw).items() if typ != 8}
    rawsecs["ELF headers and inter-section gaps"] = len(raw)-sum(rawsecs.values())
    with tempfile.TemporaryDirectory() as tmp:
        out = Path(tmp)/"vmlinux"
        linkmap = out.with_suffix(".map")
        subprocess.run([args.sdk.resolve()/"bin/i686-linux-ld", "-m", "elf_i386", "-z", "noexecstack",
                        "--no-warn-rwx-segments", "--build-id=sha1", "--orphan-handling=warn",
                        "-T", "arch/x86/kernel/vmlinux.lds", f"-Map={linkmap}", "-o", out,
                        "--whole-archive", "vmlinux.a", "init/version-timestamp.o", "--no-whole-archive",
                        "--start-group", "lib/lib.a", "arch/x86/lib/lib.a", "--end-group"], cwd=k, check=True)
        subprocess.run([k/"scripts/sorttable", out], check=True)
        check(out.read_bytes() == (k/"vmlinux").read_bytes(), "map relink did not match release")
        ranges = map_ranges(linkmap.read_text(), raw)
    def delta(spans):
        b = bytearray(raw)
        for lo, hi in spans:
            b[lo:hi] = bytes(hi-lo)
        return len(member)-4-len(xz(b))
    def breakdown(items):
        return {name: {"raw_bytes": sum(b-a for a,b in spans), "xz_delta_bytes": delta(spans)}
                for name,spans in sorted(items.items(), key=lambda v: -sum(b-a for a,b in v[1]))}
    groups, probes, objects = defaultdict(list), defaultdict(list), Counter()
    for a,b,obj in ranges:
        name = group(obj)
        groups[name].append((a,b))
        objects[obj] += b-a
        if name.startswith("Perf:"):
            probes["All perf objects together"].append((a,b))
        decoder = obj in ("arch/x86/lib/inat.o", "arch/x86/lib/insn.o", "arch/x86/lib/insn-eval.o")
        if decoder:
            probes["x86 instruction decoder objects"].append((a,b))
        if name.startswith("Perf:") or decoder:
            probes["Perf plus decoder objects"].append((a,b))
            probes["Perf, decoder and whole cpio"].append((a,b))
    cpio = (work/"rootfs.cpio").read_bytes()
    bb = (work/"busybox.elf").read_bytes()
    cp = raw.index(cpio)
    bb_at = cp + cpio.index(bb)
    probes["Whole embedded cpio"].append((cp, cp+len(cpio)))
    probes["Perf, decoder and whole cpio"].append((cp, cp+len(cpio)))
    probes["All cpio except BusyBox ELF"] += [(cp, bb_at), (bb_at+len(bb), cp+len(cpio))]
    bbg = defaultdict(list)
    bbmap = (work/"bb/busybox_unstripped.map").read_text()
    for a,b,obj in map_ranges(bbmap, bb):
        lib = re.search(r"libc\.a\(([^)]+)\)", obj)
        n = "musl" if lib else "BusyBox (LTO)" if ".ltrans" in obj else (
            obj if obj == "unattributed" else "Startup and compiler support")
        span = (bb_at+a,bb_at+b)
        bbg[n].append(span)
        if lib and lib[1] == "vfprintf.lo":
            probes["musl vfprintf object"].append(span)
        if lib and lib[1] in ("glob.lo","fnmatch.lo"):
            probes["musl glob and fnmatch objects"].append(span)
    # This vector table and fmt_fp are symbols, not estimates from object file sizes.
    for sym, path, data, off in [
        ("blake2s_testvecs", k/"vmlinux", raw, 0),
        ("fmt_fp", work/"bb/busybox_unstripped", bb, bb_at)]:
        nm = subprocess.check_output(["nm", "-S", path], text=True)
        m = re.search(r"^(\w+) (\w+) \w "+sym+r"$", nm, re.M)
        addr, size = [int(x, 16) for x in m.groups()]
        start, = [off+pos+addr-va for typ,fl,va,pos,n in sections(data).values()
                  if fl & 2 and typ != 8 and va <= addr < addr+size <= va+n]
        probes[sym].append((start,start+size))
    return dict(sha256=hashlib.sha256(bz).hexdigest(), image_bytes=len(bz), outer=wrapper,
                kernel_elf_bytes=len(raw), kernel_elf_sections=rawsecs,
                kernel_subsystems=breakdown(groups), userspace_inside_cpio=breakdown(bbg),
                selected_overlapping_probes=breakdown(probes), kernel_object_raw_bytes=dict(objects.most_common()))


if __name__ == "__main__":
    print(json.dumps(main(), indent=2))
