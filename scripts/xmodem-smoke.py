#!/usr/bin/env python3
"""Upload and execute a static i386 ELF through the guest serial console."""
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
SOH, EOT, ACK = 0x01, 0x04, 0x06


def crc16(data):
    crc = 0
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            crc = ((crc << 1) ^ 0x1021) & 0xffff if crc & 0x8000 else (crc << 1) & 0xffff
    return crc


def run(image: Path, payload: Path, ram: int, cpu: str, guest_path: str,
        expect: bytes | None = None, live=False, program_args=(), program_input=(),
        interactive=False):
    cmd = ["qemu-system-i386", "-machine", "pc,accel=tcg", "-cpu", cpu,
           "-m", f"{ram}M", "-nodefaults", "-nic",
           "user,model=ne2k_pci" if (image / "netdemo.profile").exists() else "none",
           "-display", "none", "-monitor", "none", "-serial", "stdio",
           "-no-reboot", "-kernel", str(image / "bzImage"), "-append",
           "console=ttyS0,115200 rdinit=/init quiet"]
    proc = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, bufsize=0)
    transcript = bytearray()
    forward_stdin = False

    def receive(deadline):
        nonlocal forward_stdin
        remaining = deadline - time.monotonic()
        readers = [proc.stdout]
        if interactive and forward_stdin and sys.stdin.isatty():
            readers.append(sys.stdin)
        if remaining <= 0 or not select.select(readers, [], [], remaining)[0]:
            raise TimeoutError("timed out waiting for guest serial output")
        if sys.stdin in readers and select.select([sys.stdin], [], [], 0)[0]:
            typed = os.read(sys.stdin.fileno(), 4096)
            if typed:
                proc.stdin.write(typed)
                proc.stdin.flush()
            else:
                forward_stdin = False
            return b""
        data = os.read(proc.stdout.fileno(), 4096)
        if not data:
            raise RuntimeError(f"QEMU exited unexpectedly ({proc.poll()})")
        transcript.extend(data)
        if live:
            sys.stdout.buffer.write(data.replace(b"\r\r\n", b"\r\n"))
            sys.stdout.buffer.flush()
        return data

    def wait_prompt(start=0, timeout=12):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            segment = bytes(transcript[start:]).replace(b"\r", b"")
            if PROMPT.search(segment) or segment.endswith(b"# "):
                return
            receive(deadline)
        raise TimeoutError("timed out waiting for shell prompt")

    def wait_byte(wanted, timeout=5):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            chunk = receive(deadline)
            if wanted in chunk:
                return
        raise TimeoutError(f"timed out waiting for XMODEM byte 0x{wanted:02x}")

    def command(line, marker=None):
        start = len(transcript)
        proc.stdin.write(line + b"\n")
        proc.stdin.flush()
        deadline = time.monotonic() + 12
        while time.monotonic() < deadline:
            segment = bytes(transcript[start:]).replace(b"\r", b"")
            if PROMPT.search(segment) or segment.endswith(b"# "):
                if marker is not None and marker not in segment:
                    raise RuntimeError(f"{line!r}: expected {marker!r}; got {segment[-1000:]!r}")
                return segment
            receive(deadline)
        raise TimeoutError(f"timed out after guest command {line!r}")

    def run_payload(command_line, marker=None, input_lines=()):
        nonlocal forward_stdin
        forward_stdin = True
        start = len(transcript)
        proc.stdin.write(command_line + b"\n")
        proc.stdin.flush()
        for text in input_lines:
            time.sleep(0.25)
            proc.stdin.write(text + b"\n")
            proc.stdin.flush()
        deadline = time.monotonic() + 30
        while time.monotonic() < deadline:
            segment = bytes(transcript[start:]).replace(b"\r", b"")
            if PROMPT.search(segment) or segment.endswith(b"# "):
                if marker is not None and marker not in segment:
                    raise RuntimeError(f"{command_line!r}: expected {marker!r}; got {segment[-1000:]!r}")
                return segment
            receive(deadline)
        raise TimeoutError(f"timed out after guest program {command_line!r}")

    try:
        wait_prompt()
        rx_start = len(transcript)
        if live:
            print("\n== XMODEM SERIAL ELF UPLOAD ==", flush=True)
        guest_bytes = guest_path.encode("ascii")
        proc.stdin.write(b"rx " + guest_bytes + b"\n")
        proc.stdin.flush()
        wait_byte(ord("C"), timeout=8)
        data = payload.read_bytes()
        block_number = 1
        if live:
            print(f"\nHost is sending a {len(data):,}-byte static i386 program...", flush=True)
        for offset in range(0, len(data), 128):
            block = data[offset:offset + 128].ljust(128, b"\x1a")
            packet = bytes((SOH, block_number & 255, 255 - (block_number & 255))) + block
            packet += crc16(block).to_bytes(2, "big")
            proc.stdin.write(packet)
            proc.stdin.flush()
            wait_byte(ACK)
            block_number += 1
            if live and (offset == 0 or offset + 128 >= len(data) or block_number % 16 == 0):
                print(f"\rSent {min(offset + 128, len(data)):,}/{len(data):,} bytes", end="", flush=True)
        proc.stdin.write(bytes((EOT,)))
        proc.stdin.flush()
        wait_byte(ACK)
        wait_prompt(rx_start)
        command(b"chmod +x " + guest_bytes)
        output = run_payload(guest_bytes + b" " + b" ".join(program_args), expect, program_input)
        forward_stdin = False
        print(f"\nPASS: XMODEM uploaded {len(data)} bytes from {payload}; guest executed {guest_path}")
        if not live:
            print(output.decode("utf-8", "replace").strip())
    except (OSError, RuntimeError, TimeoutError) as error:
        print(bytes(transcript[-4096:]).decode("utf-8", "replace"), file=sys.stderr)
        print(f"FAIL: {error}", file=sys.stderr)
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
    return 0


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("image", type=Path)
    parser.add_argument("payload", type=Path)
    parser.add_argument("--ram", type=int, default=6)
    parser.add_argument("--cpu", default="486")
    parser.add_argument("--guest-path", default="/tmp/upload-probe",
                        help="RAM filesystem destination and executable path")
    parser.add_argument("--expect", help="optional byte string expected in program output")
    parser.add_argument("--program-arg", action="append", default=[],
                        help="argument passed to the uploaded program; may be repeated")
    parser.add_argument("--program-input", action="append", default=[],
                        help="line sent to the running program; may be repeated")
    parser.add_argument("--live", action="store_true", help="show guest serial output and upload progress")
    parser.add_argument("--interactive", action="store_true",
                        help="forward keyboard input while the uploaded program runs")
    args = parser.parse_args()
    if not re.fullmatch(r"/tmp/[A-Za-z0-9._-]+", args.guest_path):
        parser.error("--guest-path must be a simple filename under /tmp")
    raise SystemExit(run(args.image, args.payload, args.ram, args.cpu,
                         args.guest_path, args.expect.encode() if args.expect else None,
                         args.live,
                         [x.encode() for x in args.program_arg],
                         [x.encode() for x in args.program_input],
                         args.interactive))
