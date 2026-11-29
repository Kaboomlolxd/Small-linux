#!/usr/bin/env python3
"""Exercise the Minibase workbench through the guest's serial terminal."""

import argparse
import os
from pathlib import Path
import re
import select
import subprocess
import time


ROOT = Path(__file__).resolve().parents[2]
PROMPT = re.compile(rb"(?m)^\x1b\[1G\x1b\[K(?:~|/tmp)\x00?> ")
ANSI = re.compile(rb"\x1b\[[0-9;]*[A-Za-z]")


def check(image, ram, transcript, timeout, kernel_version, cmd_only, extra_tools):
    command = [
        "qemu-system-i386", "-machine", "pc,accel=tcg", "-cpu", "486",
        "-m", f"{ram}M", "-nodefaults", "-nic", "none", "-display", "none",
        "-monitor", "none", "-serial", "stdio", "-no-reboot",
        "-kernel", str(image), "-append", "console=ttyS0,115200",
    ]
    with subprocess.Popen(
        command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT
    ) as guest:
        def receive(remaining):
            if remaining <= 0 or not select.select([guest.stdout], [], [], remaining)[0]:
                raise SystemExit(f"Timed out waiting for Minibase at {ram} MiB")
            chunk = os.read(guest.stdout.fileno(), 4096)
            transcript.extend(chunk)
            return chunk

        def read_prompt(start):
            deadline = time.monotonic() + timeout
            while True:
                match = PROMPT.search(transcript, start)
                if match:
                    return ANSI.sub(b"", transcript[start:match.start()]).replace(b"\r", b"")
                if not receive(deadline - time.monotonic()):
                    raise SystemExit("QEMU closed before the next Minibase prompt")

        def send(line, expected=None, keys=None):
            start = len(transcript)
            guest.stdin.write((line if keys is None else keys) + b"\r")
            guest.stdin.flush()
            if expected is not None:
                output = read_prompt(start)
                separator = b"\n" if keys is not None else line + b"\n"
                _, echo, result = output.partition(separator)
                if not echo or not expected.search(result):
                    raise SystemExit(f"{line!r} produced unexpected output: {output!r}")

        try:
            read_prompt(0)
            if not cmd_only:
                version = f"Linux version {kernel_version} ".encode()
                version_pattern = rb"\n[^\n]*".join(
                    re.escape(version[i:i + 16]) for i in range(0, len(version), 16)
                )
                send(b"hexdump /proc/version", re.compile(version_pattern))
            hello = b'echo "hello minibase"'
            hello_output = re.compile(rb"(?:^|\n)hello minibase\n")
            send(hello, hello_output, keys=b'echo "hello minibaseX\x08"')
            send(hello, hello_output, keys=b"\x1b[A")
            target = b"/etc/motd"
            if not cmd_only:
                target = b"/tmp/demo.txt"
                send(b"copy -n " + target + b" /etc/motd", re.compile(rb"^\s*$"))
                send(b"cd /tmp", re.compile(rb"^\s*$"))
                send(b"list", re.compile(rb"demo\.txt"))
            send(b'write "MINIBASE-WORKS" ' + target, re.compile(rb"^\s*$"))
            send(b"hexdump " + target, re.compile(rb"MINIBASE-WORKS"))
            if extra_tools:
                send(b"cat " + target, re.compile(rb"^MINIBASE-WORKS"))
            if not cmd_only:
                send(b"pslist 1", re.compile(rb"(?:^|\n)\s*1\s+[^\n]*init"))
                if extra_tools:
                    send(b"delete -n " + target, re.compile(rb"^\s*$"))
                    send(b"list", re.compile(rb"^\s*$"))
            start = len(transcript)
            send(b"exit")

            deadline = time.monotonic() + timeout
            while receive(deadline - time.monotonic()):
                pass
            if guest.wait(timeout=timeout) != 0 or b"exit\r\n" not in transcript[start:]:
                raise SystemExit("The guest did not reboot cleanly after exit")
        finally:
            if guest.poll() is None:
                guest.kill()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("image", type=Path, nargs="?", default=ROOT / "dist/minibase/bzImage")
    parser.add_argument("--ram", type=int, default=4, help="guest RAM in MiB")
    parser.add_argument("--timeout", type=float, default=12)
    parser.add_argument("--kernel-version", default="6.18.65")
    parser.add_argument("--cmd-only", action="store_true", help="exercise cmd and hexdump without procfs")
    parser.add_argument("--extra-tools", action="store_true", help="also exercise cat and workbench delete")
    parser.add_argument("--log", type=Path)
    args = parser.parse_args()

    transcript = bytearray()
    try:
        check(args.image, args.ram, transcript, args.timeout, args.kernel_version, args.cmd_only, args.extra_tools)
    finally:
        if args.log:
            args.log.write_bytes(transcript)
    print(f"Minibase serial smoke passed at {args.ram} MiB")


if __name__ == "__main__":
    main()
