#!/usr/bin/env python3
"""Boot and test the footprint profiles on upstream or compact Linux."""

import argparse
import os
from pathlib import Path
import re
import select
import subprocess
import time


PROMPT_CORE = re.compile(rb"(?m)^\x1b\[1G\x1b\[K~\x00?> ")
PROMPT_TOOLS = re.compile(rb"(?m)^# ")
ANSI = re.compile(rb"\x1b\[[0-9;]*[A-Za-z]")
SSID = b"tiny-footprint-fixture"
PASSPHRASE = b"tiny-footprint-test-only"


def run(args, transcript):
    direct_uart = args.mode == "single-init-486"
    command = [
        "qemu-system-i386", "-machine", "pc,accel=tcg", "-cpu", args.cpu,
        "-m", f"{args.ram}M", "-nodefaults", "-display", "none", "-nic", "none",
        "-serial", "stdio", "-monitor", "none", "-no-reboot", "-kernel", str(args.image),
    ]
    if not direct_uart:
        command.extend(["-append", "console=ttyS0,115200 quiet"])
    if args.ap_overlay:
        command.extend(["-initrd", str(args.ap_overlay)])
    with subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT) as guest:
        def wait_for(pattern, start=0):
            deadline = time.monotonic() + args.timeout
            while not (match := pattern.search(transcript, start)):
                remaining = deadline - time.monotonic()
                if remaining <= 0 or not select.select([guest.stdout], [], [], remaining)[0]:
                    raise RuntimeError(f"Timed out waiting for {pattern.pattern!r}")
                output = os.read(guest.stdout.fileno(), 4096)
                if not output:
                    raise RuntimeError(f"Guest closed serial before {pattern.pattern!r}")
                transcript.extend(output)
            return match

        def send(line):
            guest.stdin.write(line + b"\r")
            guest.stdin.flush()

        prompt = PROMPT_CORE if args.mode == "core" else PROMPT_TOOLS

        def interact(line, expected=None):
            start = len(transcript)
            send(line)
            until = wait_for(prompt, start)
            text = ANSI.sub(b"", transcript[start:until.start()]).replace(b"\r", b"")
            _, separator, output = text.partition(line + b"\n")
            if not separator or (expected is not None and not re.search(expected, output)):
                raise RuntimeError(f"{line!r} produced {text!r}")
            return output

        try:
            if args.mode in ("single-init", "single-init-486"):
                version = rb"6\.1\.192" if direct_uart else rb"6\.18\.65"
                payload = (re.escape(args.payload_output.encode()) if args.payload_output
                           else rb"Linux " + version + rb" [^\r\n]+")
                wait_for(re.compile(rb"(?m)^" + payload + rb"\r?$"))
                wait_for(re.compile(rb"(?m)^single-init: done\r?$"))
                if direct_uart:
                    if guest.wait(timeout=args.timeout) != 0:
                        raise RuntimeError("The one-shot guest did not reboot cleanly")
                    transcript.extend(guest.stdout.read())
                    if transcript.count(b"single-init: done") != 1:
                        raise RuntimeError("The one-shot payload ran more than once")
                if b"# " in transcript or b"Kernel panic" in transcript:
                    raise RuntimeError("Single init unexpectedly started a shell or panicked")
                return
            wait_for(prompt)
            if args.mode == "nolibc-tools":
                interact(b"echo hello > /demo.txt", rb"^\s*$")
                interact(b"cat /demo.txt | wc -c", rb"^6\n$")
                interact(b"cat /demo.txt", rb"^hello\n$")
                return
            interact(b'echo "Minibase core"', rb"^Minibase core\n$")
            service = rb"wifi \(pid (\d+)\)"
            first_pid = re.search(service, interact(b"svcctl", service)).group(1)
            if args.ap_overlay:
                interact(b"/usr/sbin/hostapd -B /test/hostapd.conf", rb"AP-ENABLED")
            interact(b"ifcfg wlan0 up", rb"^\s*$")
            interact(b"wifi device wlan0")
            if args.ap_overlay:
                for _ in range(3):
                    if SSID in interact(b"wifi scan"):
                        break
                else:
                    raise RuntimeError("The simulated access point did not appear in scan results")
                start = len(transcript)
                send(b"wifi connect " + SSID)
                passprompt = wait_for(re.compile(rb"Passphrase: "), start)
                send(PASSPHRASE)
                finished = wait_for(prompt, passprompt.end())
                if b"connected to" not in transcript[passprompt.end():finished.start()]:
                    raise RuntimeError("WPA2 connection never reached the link-ready state")
                interact(b"wifi", rb"Using AP [^\n]*" + SSID)
                if PASSPHRASE in transcript:
                    raise RuntimeError("The Wi-Fi passphrase appeared in serial output")
            else:
                interact(b"wifi", rb"\bwlan0\b")
            interact(b"svcctl stop wifi")
            interact(b"svcctl start wifi")
            last_pid = re.search(service, interact(b"svcctl", service)).group(1)
            if first_pid == last_pid:
                raise RuntimeError("The Wi-Fi service kept its PID after stop and start")
        finally:
            if guest.poll() is None:
                guest.terminate()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("core", "nolibc-tools", "single-init", "single-init-486"))
    parser.add_argument("image", type=Path)
    parser.add_argument("--ram", type=int)
    parser.add_argument("--cpu", help="QEMU CPU model (486 for single-init-486, qemu32 otherwise)")
    parser.add_argument("--timeout", type=float, default=20)
    parser.add_argument("--ap-overlay", type=Path)
    parser.add_argument("--payload-output", help="a line printed by a custom single-init payload")
    parser.add_argument("--log", type=Path)
    args = parser.parse_args()
    if args.ap_overlay and args.mode != "core":
        parser.error("--ap-overlay requires core")
    if args.payload_output and args.mode != "single-init":
        parser.error("--payload-output requires single-init")
    if args.cpu is None:
        args.cpu = "486" if args.mode == "single-init-486" else "qemu32"
    if args.ram is None:
        args.ram = 64 if args.ap_overlay else 16 if args.mode == "core" else 4
    transcript = bytearray()
    try:
        run(args, transcript)
    finally:
        if args.log:
            args.log.write_bytes(transcript)
    print(f"PASS {args.mode} at {args.ram} MiB" + (" with a WPA2 AP" if args.ap_overlay else ""))


if __name__ == "__main__":
    main()
