#!/usr/bin/env python3
"""Check the early boot memory range of fixed-address x86 bzImages."""

import argparse
from pathlib import Path
import struct


def read_boot_range(image):
    with image.open("rb") as stream:
        header = stream.read(0x264)
    if (len(header) < 0x264 or header[0x1FE:0x200] != b"\x55\xaa"
            or header[0x202:0x206] != b"HdrS" or not header[0x211] & 1):
        raise ValueError(f"{image}: expected an x86 bzImage")
    protocol, = struct.unpack_from("<H", header, 0x206)
    if protocol < 0x020A:
        raise ValueError(f"{image}: boot protocol 2.10 or later is required")
    if header[0x234]:
        raise ValueError(f"{image}: relocatable kernels require a loader-selected address")

    start, size = struct.unpack_from("<QI", header, 0x258)
    if not start or not size:
        raise ValueError(f"{image}: an early boot memory range is missing")
    return start, size


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("image", nargs="+", type=Path, help="path to a bzImage")
    parser.add_argument("--window", nargs=2, metavar=("BASE", "BYTES"),
                        help="contiguous physical cache-as-RAM window, in decimal or hex")
    args = parser.parse_args()

    window = None
    if args.window:
        try:
            base, size = (int(value, 0) for value in args.window)
        except ValueError:
            parser.error("--window needs two integers in decimal or hex")
        if base < 0 or size <= 0:
            parser.error("--window needs a nonnegative base and a positive size")
        window = base, base + size

    print("Early boot range only. Firmware, setup, and memory needed to reach PID 1 must be checked separately.")
    all_fit = True
    for image in args.image:
        try:
            start, size = read_boot_range(image)
        except (OSError, ValueError) as error:
            parser.error(str(error))
        end = start + size
        print(f"{image}: {size:,} bytes ({size / 1024:g} KiB) at [{start:#x}, {end:#x})")
        if window:
            fits = window[0] <= start and end <= window[1]
            print(f"  Early boot range {'fits' if fits else 'does not fit'} in [{window[0]:#x}, {window[1]:#x})")
            all_fit &= fits
    return 0 if all_fit else 1


if __name__ == "__main__":
    raise SystemExit(main())
