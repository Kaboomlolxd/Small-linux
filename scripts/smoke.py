#!/usr/bin/env python3
"""Run the demo at a new serial prompt for each invocation. Linux host, stdlib only."""
import argparse
import os
from pathlib import Path
import re
import select
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parent.parent
PROMPT = re.compile(rb"(?:^|\n)(?:/ )?# $")

def run(image, ram, timeout, log, cpu, x87_test_initrd=None):
    cmd = ["qemu-system-i386", "-machine", "pc,accel=tcg", "-cpu", cpu,
           "-m", f"{ram}M", "-nodefaults", "-nic", "none", "-display", "none",
           "-monitor", "none", "-serial", "stdio", "-no-reboot",
           "-kernel", str(image / "bzImage")]
    initrd = image / "rootfs.cpio.gz"
    if x87_test_initrd is not None:
        cmd += ["-initrd", str(x87_test_initrd)]
    elif initrd.exists():
        cmd += ["-initrd", str(initrd)]
    cmd += ["-append", "console=ttyS0,115200 rdinit=/bin/sh quiet"]

    transcript = bytearray()
    proc = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, bufsize=0)
    def prompt():
        start = len(transcript)
        deadline = time.monotonic() + timeout
        while True:
            segment = bytes(transcript[start:]).replace(b"\r", b"")
            match = PROMPT.search(segment)
            if match:
                return segment[:match.start()]
            remaining = deadline - time.monotonic()
            if remaining <= 0 or not select.select([proc.stdout], [], [], remaining)[0]:
                raise ValueError("timed out waiting for serial prompt")
            data = os.read(proc.stdout.fileno(), 4096)
            if not data:
                raise ValueError(f"QEMU closed serial output (exit {proc.wait()})")
            transcript.extend(data)

    def command(line, expected):
        proc.stdin.write(line + b"\n")
        proc.stdin.flush()
        # Require the tty echo and exactly the expected response to this command.
        # A '6' in the boot banner or any earlier command cannot satisfy this.
        got = prompt().splitlines()
        if got != [line, *expected]:
            raise ValueError(f"{line!r}: unexpected serial lines {got!r}")

    try:
        prompt()
        command(b"echo hello > /demo.txt", [])
        command(b"cat /demo.txt | wc -c", [b"6"])
        command(b"cat /demo.txt", [b"hello"])
        if x87_test_initrd is not None:
            command(b"/x87-check", [b"x87 fork and context switch OK"])
            name = b"/" + b"abcd" * 48 + b"xyz"
            command(b"echo pathname > " + name, [])
            command(b"cat " + name + b" | wc -c", [b"9"])
            print("PASS: x87 fork/context switch and 195-byte filename")
    except (ValueError, OSError) as error:
        sys.stderr.buffer.write(bytes(transcript[-4096:]) + b"\n")
        print(f"FAIL ({ram} MiB): {error}", file=sys.stderr)
        return 1
    finally:
        if proc.poll() is None:
            proc.terminate()
            try:
                proc.wait(timeout=2)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait()
        proc.stdin.close()
        proc.stdout.close()
        if log:
            log.parent.mkdir(parents=True, exist_ok=True)
            log.write_bytes(bytes(transcript).replace(b"\r", b"") + b"\n")
    print(f"PASS {image.name}, {ram} MiB: pipeline printed 6; file read back as hello")
    return 0

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("image", nargs="?", type=Path, default=ROOT / "images/release")
    parser.add_argument("--ram", type=int, default=32, help="guest RAM, whole MiB")
    parser.add_argument("--cpu", default="pentium3", help="QEMU CPU model (default: pentium3)")
    parser.add_argument("--timeout", type=float, default=15, help="seconds per prompt")
    parser.add_argument("--log", type=Path, help="write serial transcript")
    parser.add_argument("--x87-test-initrd", type=Path, help="supplemental test-only archive")
    args = parser.parse_args()
    sys.exit(run(args.image, args.ram, args.timeout, args.log, args.cpu, args.x87_test_initrd))
