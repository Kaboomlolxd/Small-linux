#!/usr/bin/env python3
"""Boot the actual USB disk in OVMF and drive Linux using a USB keyboard."""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import socket
import subprocess
import tempfile
import time


class Monitor:
    def __init__(self, stream):
        self.stream = stream
        json.loads(stream.readline())
        self.call("qmp_capabilities")

    def call(self, command, **arguments):
        self.stream.write(json.dumps({"execute": command, "arguments": arguments}).encode() + b"\n")
        while True:
            message = json.loads(self.stream.readline())
            if "return" in message:
                return message["return"]
            if "error" in message:
                raise RuntimeError(message["error"])

    def type(self, line):
        symbols = {
            " ": ("spc",), "\n": ("ret",), "/": ("slash",), ".": ("dot",),
            "-": ("minus",), ">": ("shift", "dot"), "|": ("shift", "backslash"),
            ":": ("shift", "semicolon"), "_": ("shift", "minus"),
        }
        for char in line:
            if char in symbols:
                keys = symbols[char]
            elif char.isupper():
                keys = ("shift", char.lower())
            else:
                keys = (char,)
            self.call("send-key", keys=[{"type": "qcode", "data": key} for key in keys],
                      **{"hold-time": 20})
            time.sleep(0.045)


def wait_serial(process, logfile, pattern, seconds, *, since=0):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        data = logfile.read_bytes()[since:] if logfile.exists() else b""
        log = data.decode(errors="replace").replace("\r\n", "\n")
        if re.search(pattern, log, re.MULTILINE):
            return log
        if process.poll() is not None:
            raise RuntimeError(f"QEMU exited with status {process.returncode}")
        time.sleep(0.1)
    raise TimeoutError(f"Serial output did not match {pattern!r}")


def exercise_cache_lab(monitor, proc, logfile, quick):
    sweep = "--quick" if quick else ""
    variants = [
        (sweep, "order=random pages=base lock=off"),
        (f"{sweep} --huge".strip(), "order=random pages=thp-requested lock=off"),
        (f"{sweep} --linear".strip(), "order=linear pages=base lock=off"),
        ("--quick --lock", "order=random pages=base lock=on"),
    ]
    for flags, marker in variants:
        offset = logfile.stat().st_size
        monitor.type(f"cachelab {flags} > /dev/ttyS0\n")
        log = wait_serial(proc, logfile, r"^CACHELAB DONE$", 60, since=offset)
        if marker not in log:
            raise RuntimeError(f"Cache lab options did not match {marker!r}")
        rows = {int(row[0]): row for row in (line.split("\t") for line in log.splitlines())
                if len(row) == 6 and row[0].isdigit()}
        largest = 4096 if "--quick" in flags else 32768
        if not {4, 64, 1024, 4096, largest}.issubset(rows):
            raise RuntimeError(f"Incomplete cache sweep: {sorted(rows)}")
        huge_kib = int(rows[4096][3])
        if "--huge" in flags and huge_kib <= 0:
            raise RuntimeError("THP requested but the 4 MiB mapping had no huge page backing")
        if "--huge" not in flags and huge_kib != 0:
            raise RuntimeError("Expected only base pages in the 4 MiB mapping")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("usb_image", type=Path)
    parser.add_argument("--ovmf-code", type=Path, required=True)
    parser.add_argument("--ovmf-vars", type=Path, required=True)
    parser.add_argument("--cpu", default="Nehalem")
    parser.add_argument("--accel", choices=("tcg", "kvm"), default="tcg")
    parser.add_argument("--ram", type=int, default=128)
    parser.add_argument("--boot-timeout", type=int, default=45)
    parser.add_argument("--log", type=Path, required=True)
    parser.add_argument("--screenshot", type=Path)
    extras = parser.add_mutually_exclusive_group()
    extras.add_argument("--apps", action="store_true", help="check the six-app USB kit")
    extras.add_argument("--cache-lab", action="store_true", help="check the cache probe and huge pages")
    parser.add_argument("--cache-quick", action="store_true", help="limit the random sweep to 4 MiB")
    parser.add_argument("--host-cpu", type=int, help="pin QEMU vCPU 0 to this Linux host CPU")
    parser.add_argument("--plasma-screenshot", type=Path)
    parser.add_argument("--display", choices=("none", "gtk", "sdl"), default="none")
    parser.add_argument("--gpu", choices=("VGA", "bochs-display", "ramfb"), default="VGA")
    parser.add_argument("--interactive", action="store_true")
    args = parser.parse_args()
    if args.cache_quick and not args.cache_lab:
        parser.error("--cache-quick requires --cache-lab")
    if args.host_cpu is not None and args.interactive:
        parser.error("--host-cpu is available in the smoke test")
    if args.host_cpu is not None and args.host_cpu not in os.sched_getaffinity(0):
        parser.error("--host-cpu is outside the allowed host affinity mask")
    logfile = args.log.resolve()
    logfile.write_text("")
    with tempfile.TemporaryDirectory(prefix="tiny-uefi-") as d:
        work = Path(d)
        vars_file = work / "vars.fd"
        qmp_path = work / "qmp.sock"
        disk_file = work / "usb.img"
        shutil.copyfile(args.ovmf_vars, vars_file)
        # Keep project paths out of QEMU's comma separated drive arguments.
        disk_file.symlink_to(args.usb_image.resolve(strict=True))
        command = [
            "qemu-system-x86_64", "-machine", f"q35,accel={args.accel},i8042=off",
            "-cpu", args.cpu, "-smp", "2", "-m", f"{args.ram}M",
            "-nodefaults", "-device", args.gpu, "-display", args.display,
            "-drive", f"if=pflash,format=raw,unit=0,readonly=on,file={args.ovmf_code.resolve()}",
            "-drive", f"if=pflash,format=raw,unit=1,file={vars_file}",
            "-device", "qemu-xhci,id=xhci", "-device", "usb-kbd,bus=xhci.0",
            "-drive", f"if=none,format=raw,id=stick,file={disk_file},snapshot=on",
            "-device", "usb-storage,bus=xhci.0,drive=stick,bootindex=1",
            "-serial", f"file:{logfile}", "-no-reboot",
        ]
        if args.interactive:
            subprocess.run(command, check=True)
            return
        command += ["-qmp", f"unix:{qmp_path},server=on,wait=off"]
        proc = subprocess.Popen(command)
        try:
            wait_serial(proc, logfile, r"^UEFI:FRAMEBUFFER=EFI VGA$", args.boot_timeout)
            wait_serial(proc, logfile, r"^UEFI:READY$", 15)
            with socket.socket(socket.AF_UNIX) as qmp_sock:
                qmp_sock.settimeout(5)
                qmp_sock.connect(str(qmp_path))
                with qmp_sock.makefile("rwb", buffering=0) as stream:
                    monitor = Monitor(stream)
                    if args.host_cpu is not None:
                        cpus = monitor.call("query-cpus-fast")
                        vcpu = next(cpu for cpu in cpus if cpu["cpu-index"] == 0)
                        os.sched_setaffinity(vcpu["thread-id"], {args.host_cpu})
                        print(f"QEMU vCPU 0 pinned to host logical CPU {args.host_cpu}", flush=True)
                    time.sleep(0.5)
                    if args.screenshot:
                        monitor.call("screendump", filename=str(args.screenshot.resolve()))
                    monitor.type("t")
                    time.sleep(0.3)
                    monitor.type("uname -m > /dev/ttyS0\n")
                    wait_serial(proc, logfile, r"^x86_64$", 5)
                    monitor.type("head -n 5 /proc/cpuinfo > /dev/ttyS0\n")
                    wait_serial(proc, logfile, r"^vendor_id\s*:\s*(GenuineIntel|AuthenticAMD)$", 5)
                    monitor.type("echo hello > /demo.txt\n")
                    monitor.type("cat /demo.txt | wc -c\n")
                    monitor.type("cat /demo.txt | wc -c > /dev/ttyS0\n")
                    wait_serial(proc, logfile, r"^ *6$", 5)
                    if args.cache_lab:
                        exercise_cache_lab(monitor, proc, logfile, args.cache_quick)
                    monitor.type("exit\n")
                    time.sleep(0.3)
                    if args.apps:
                        monitor.type("ai")
                        wait_serial(proc, logfile, r"^UEFI:IMPORT_OK$", 10)
                        time.sleep(0.3)
                        monitor.type("q")
                        time.sleep(0.3)
                        monitor.type("t")
                        time.sleep(0.3)
                        monitor.type("ls -1 /apps > /dev/ttyS0\n")
                        for name in ("donut", "matrix", "mini2048", "plasma", "pong", "snake"):
                            wait_serial(proc, logfile, rf"^{name}\.elf$", 5)
                        monitor.type("exit\n")
                        time.sleep(0.3)
                        monitor.type("a")
                        time.sleep(0.3)
                        monitor.type("4")
                        wait_serial(proc, logfile, r"^UEFI:APP_START plasma\.elf$", 5)
                        if args.plasma_screenshot:
                            time.sleep(0.7)
                            monitor.call("screendump", filename=str(args.plasma_screenshot.resolve()))
                        wait_serial(proc, logfile, r"^UEFI:APP_EXIT plasma\.elf 0$", 15)
                        time.sleep(0.3)
                        monitor.type("q")
                        time.sleep(0.3)
                        monitor.type("5")
                        wait_serial(proc, logfile, r"^UEFI:APP_START pong\.elf$", 5)
                        time.sleep(0.5)
                        monitor.type("q")
                        wait_serial(proc, logfile, r"^UEFI:APP_EXIT pong\.elf 0$", 10)
                        time.sleep(0.3)
                        monitor.type("q")
                        time.sleep(0.3)
                    monitor.type("x")
                    if proc.wait(timeout=10) != 0:
                        raise RuntimeError("QEMU exited with an error during guest power off")
            print(f"PASS: {args.accel}/{args.cpu}, {args.ram} MiB, UEFI USB boot, {args.gpu} GOP display, "
                  "USB keyboard, x86-64 shell, pipeline printed 6, power off")
            if args.apps:
                print("PASS: USB app import, Plasma and Pong ran through the framebuffer and returned")
            if args.cache_lab:
                print("PASS: cache sweeps completed with CPU affinity, measured THP, and locked pages")
        finally:
            if proc.poll() is None:
                proc.terminate()
                try:
                    proc.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait()


if __name__ == "__main__":
    main()
