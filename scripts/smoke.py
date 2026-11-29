#!/usr/bin/env python3
"""Run the demo at a new serial prompt for each invocation. Linux host, stdlib only."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import select
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import socket
import subprocess
import sys
import tempfile
import threading
import time

ROOT = Path(__file__).resolve().parent.parent
PROMPT = re.compile(rb"(?:^|\n)(?:/ )?# $")
HTTP_BODY = (
    b"TINY LINUX HTTP REPORT\n"
    b"status: online\n"
    b"architecture: i386\n"
    b"shell: BusyBox ash\n"
    b"transport: plain HTTP over QEMU DHCP\n"
)
SOH, EOT, ACK = 0x01, 0x04, 0x06

def crc16(data):
    crc = 0
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            crc = ((crc << 1) ^ 0x1021) & 0xffff if crc & 0x8000 else (crc << 1) & 0xffff
    return crc

def run(image, ram, timeout, log, cpu, x87_test_initrd=None, full_demo=False,
        try_internet=False, live=False, showcase_dir=None, show_vga=False, vga_only=False,
        capture_vga_frames=None):
    net_demo = (image / "netdemo.profile").exists()
    ash_demo = net_demo or (image / "ashdemo.profile").exists()
    full_profile = (image / "fulldemo.profile").exists()
    busybox_config = image / "busybox.config"
    checksums = (full_profile and busybox_config.is_file() and
                 "CONFIG_SHA256SUM=y" in busybox_config.read_text().splitlines())
    vga_profile = (image / "vga.profile").exists()
    if show_vga and not vga_profile:
        raise ValueError("--show-vga requires an image built with the elf-486-full-vga profile")
    if vga_only and not vga_profile:
        raise ValueError("--vga-only requires the elf-486-full-vga profile")
    if capture_vga_frames is not None and not show_vga:
        raise ValueError("--capture-vga-frames requires --show-vga")
    if show_vga:
        display_help = subprocess.run(
            ["qemu-system-i386", "-display", "help"],
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, check=False,
        ).stdout
        available = re.findall(r"^\s*([a-z][a-z0-9_-]*)\s*$", display_help, re.MULTILINE)
        if available == ["none"]:
            raise ValueError("this QEMU build has no graphical display backend (it only supports 'none')")
    web_server = None
    web_thread = None
    web_port = None
    if net_demo and not vga_only:
        apps = {}
        if showcase_dir:
            for name in ("snake", "matrix", "mini2048", "donut"):
                path = showcase_dir / f"{name}.elf"
                if not path.is_file():
                    raise FileNotFoundError(f"showcase ELF is missing: {path}")
                apps[f"/apps/{name}.elf"] = path
        class Handler(BaseHTTPRequestHandler):
            def do_GET(self):
                app = apps.get(self.path)
                body = app.read_bytes() if app else HTTP_BODY
                self.send_response(200)
                self.send_header("Content-Type", "application/octet-stream" if app else "text/plain; charset=utf-8")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)
            def log_message(self, *_args):
                pass
        web_server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        web_port = web_server.server_address[1]
        web_thread = threading.Thread(target=web_server.serve_forever, daemon=True)
        web_thread.start()

    cmd = ["qemu-system-i386", "-machine", "pc,accel=tcg", "-cpu", cpu,
           "-m", f"{ram}M", "-nodefaults", "-nic",
           "user,model=ne2k_pci" if net_demo else "none", "-display", "gtk" if show_vga else "none",
           "-monitor", "none", "-serial", "stdio", "-no-reboot",
           "-kernel", str(image / "bzImage")]
    if vga_profile:
        # -nodefaults also suppresses the machine's usual VGA device.
        cmd += ["-vga", "std"]
    initrd = image / "rootfs.cpio.gz"
    if x87_test_initrd is not None:
        cmd += ["-initrd", str(x87_test_initrd)]
    elif initrd.exists():
        cmd += ["-initrd", str(initrd)]
    rdinit = "/init" if ash_demo else "/bin/sh"
    cmd += ["-append", f"console=ttyS0,115200 rdinit={rdinit} quiet"]

    monitor = tempfile.TemporaryDirectory(prefix="tiny-qmp-")
    qmp_path = str(Path(monitor.name) / "qmp")
    cmd += ["-qmp", f"unix:{qmp_path},server=on,wait=off"]
    if live:
        print("\033[1;36mTINY SERIAL LINUX\033[0m  /  LIVE QEMU 486\n"
              f"{(image / 'bzImage').stat().st_size:,} bytes   |   {ram} MiB guest RAM   |   no disk\n",
              flush=True)
        print("Booting a fresh guest and waiting for its serial shell...", flush=True)
    transcript = bytearray()
    proc = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, bufsize=0)
    frame_stop = threading.Event()
    frame_thread = None
    if capture_vga_frames is not None:
        frame_dir = Path(capture_vga_frames)
        frame_dir.mkdir(parents=True, exist_ok=True)
        def capture_frames():
            try:
                with socket.socket(socket.AF_UNIX) as qmp_sock:
                    qmp_sock.settimeout(5)
                    deadline = time.monotonic() + 5
                    while True:
                        try:
                            qmp_sock.connect(qmp_path)
                            break
                        except FileNotFoundError:
                            if time.monotonic() >= deadline:
                                raise
                            time.sleep(0.05)
                    qmp = qmp_sock.makefile("rwb")
                    qmp.readline()
                    def hmp(command_line):
                        qmp.write(json.dumps({"execute": "human-monitor-command",
                                              "arguments": {"command-line": command_line}}).encode() + b"\n")
                        qmp.flush()
                        while True:
                            reply = json.loads(qmp.readline())
                            if "return" in reply:
                                if isinstance(reply["return"], str) and reply["return"].startswith("Error:"):
                                    raise ValueError(reply["return"].strip())
                                return
                            if "error" in reply:
                                raise ValueError(reply["error"])
                    qmp.write(b'{"execute":"qmp_capabilities"}\n'); qmp.flush()
                    while "return" not in json.loads(qmp.readline()):
                        pass
                    frame = 0
                    while not frame_stop.is_set():
                        target = frame_dir / f"{frame:05d}.ppm"
                        hmp('screendump "' + str(target) + '"')
                        frame += 1
                        frame_stop.wait(0.066)
            except (OSError, ValueError, json.JSONDecodeError) as error:
                print(f"VGA frame capture stopped: {error}", file=sys.stderr, flush=True)
        frame_thread = threading.Thread(target=capture_frames, daemon=True)
        frame_thread.start()
    def receive():
        data = os.read(proc.stdout.fileno(), 4096)
        if not data:
            raise ValueError(f"QEMU closed serial output (exit {proc.wait()})")
        transcript.extend(data)
        if live:
            sys.stdout.buffer.write(data.replace(b"\r\r\n", b"\r\n"))
            sys.stdout.buffer.flush()

    def send(data):
        proc.stdin.write(data)
        proc.stdin.flush()

    def title(label):
        if live:
            print(f"\n\033[1;36m== {label} ==\033[0m", flush=True)
            time.sleep(1.0)

    def prompt(timeout_seconds=None):
        start = len(transcript)
        deadline = time.monotonic() + (timeout if timeout_seconds is None else timeout_seconds)
        while True:
            segment = bytes(transcript[start:]).replace(b"\r", b"")
            match = PROMPT.search(segment)
            if match:
                return segment[:match.start()]
            remaining = deadline - time.monotonic()
            if remaining <= 0 or not select.select([proc.stdout], [], [], remaining)[0]:
                raise ValueError("timed out waiting for serial prompt")
            receive()

    def command(line, expected, timeout_seconds=None):
        if live:
            live_command_gap()
        send(line + b"\n")
        # Require the tty echo and exactly the expected response to this command.
        # A '6' in the boot banner or any earlier command cannot satisfy this.
        got = prompt(timeout_seconds).splitlines()
        if got != [line, *expected]:
            raise ValueError(f"{line!r}: unexpected serial lines {got!r}")

    def command_contains(line, token, timeout_seconds=None):
        if live:
            live_command_gap()
        send(line + b"\n")
        got = prompt(timeout_seconds).partition(b"\n")[2]
        if token not in got:
            raise ValueError(f"{line!r}: expected {token!r} in output {got[-1200:]!r}")
        return got

    def bounded_command(line, markers, timeout_seconds=8):
        if live:
            live_command_gap()
        start = len(transcript)
        send(line + b"\n")
        deadline = time.monotonic() + timeout_seconds
        while time.monotonic() < deadline:
            segment = bytes(transcript[start:]).replace(b"\r", b"")
            if PROMPT.search(segment):
                if not any(marker in segment for marker in markers):
                    raise ValueError(f"{line!r}: no result marker in {segment[-1000:]!r}")
                return segment
            if not select.select([proc.stdout], [], [], min(0.2, deadline-time.monotonic()))[0]:
                continue
            receive()
        send(b"\x03")
        deadline = time.monotonic() + 4
        while time.monotonic() < deadline:
            segment = bytes(transcript[start:]).replace(b"\r", b"")
            if PROMPT.search(segment):
                return segment
            if not select.select([proc.stdout], [], [], min(0.2, deadline-time.monotonic()))[0]:
                continue
            receive()
        raise ValueError(f"{line!r}: guest did not return to the shell after Ctrl-C")

    def live_command_gap():
        # A blank shell line leaves visual breathing room between each prompt,
        # command, and result while preserving a real interactive transcript.
        time.sleep(0.25)
        send(b"\n")
        prompt()
        time.sleep(0.25)

    def snake_game(executable="/bin/snake"):
        # Three apples on the opening straight, turn down to the fourth, then
        # continue right into the far wall for a visible game-over.
        moves = b"d" * 18 + b"s" * 4 + b"d" * 47
        start = len(transcript)
        send(executable.encode() + b"\n")
        deadline = time.monotonic() + timeout
        while b"SNAKE_READY" not in bytes(transcript[start:]):
            remaining = deadline - time.monotonic()
            if remaining <= 0 or not select.select([proc.stdout], [], [], remaining)[0]:
                raise ValueError("snake did not enter its interactive raw-key mode")
            receive()
        if live:
            time.sleep(1.5)
            for key in moves:
                send(bytes((key,)))
                # Drain the serial output while the viewer sees each move.
                end = time.monotonic() + 0.38
                while (remaining := end - time.monotonic()) > 0:
                    if not select.select([proc.stdout], [], [], remaining)[0]:
                        break
                    receive()
                if b"press Q to leave the game" in transcript[start:]:
                    break
        else:
            send(moves)
        deadline = time.monotonic() + (20 if live else timeout)
        while b"press Q to leave the game" not in transcript[start:]:
            remaining = deadline - time.monotonic()
            if remaining <= 0 or not select.select([proc.stdout], [], [], remaining)[0]:
                raise ValueError("Snake did not reach the fourth apple and crash at the wall")
            receive()
        if live:
            time.sleep(1.5)
        send(b"q")
        output = prompt()
        if b"SNAKE GAME OVER score=4" not in output:
            raise ValueError(f"Snake did not collect four apples and quit after the wall crash: {output[-1200:]!r}")

    def full_commands():
        command(b"pwd", [b"/"])
        command_contains(b"ps", b"/bin/sh")
        command_contains(b"free", b"Mem")
        command_contains(b"df / && echo DF_OK", b"\nDF_OK")
        command(b"uname -s", [b"Linux"])
        command_contains(b"dmesg | head -n 1 | sed 's/ (.*//'", b"Linux version") if net_demo else None
        command_contains(b"cat /proc/mounts", b"proc /proc proc")
        command_contains(b"/bin/kill -l | head -n 6; echo '... more signals ...'", b"1) HUP")
        command(b"sleep 0", [])
        command(b"mkdir /work", [])
        command(b"touch /work/empty", [])
        command(b"ln /work/empty /work/linked", [])
        command(b"chmod 600 /work/empty", [])
        command(b"mkdir /work/empty-dir", [])
        command(b"rmdir /work/empty-dir", [])
        command(b"echo tiny Linux > /work/note.txt", [])
        if full_profile:
            command_contains(b"find /work -name note.txt", b"/work/note.txt")
            command(b"cd /work && tar -cf /tmp/work.tar note.txt", [])
            command(b"tar -tf /tmp/work.tar", [b"note.txt"])
            command(b"gzip /tmp/work.tar", [])
            command(b"gunzip /tmp/work.tar.gz", [])
            command(b"mkdir /tmp/unpacked", [])
            command(b"tar -xf /tmp/work.tar -C /tmp/unpacked", [])
            command(b"cat /tmp/unpacked/note.txt", [b"tiny Linux"])
        command(b"cp /work/note.txt /work/copied.txt", [])
        command(b"mv /work/copied.txt /work/renamed.txt", [])
        command(b"ls -1 /work", [b"empty", b"linked", b"note.txt", b"renamed.txt"])
        command(b"grep Linux /work/renamed.txt", [b"tiny Linux"])
        command(b"head -n 1 /work/renamed.txt", [b"tiny Linux"])
        command(b"tail -n 1 /work/renamed.txt", [b"tiny Linux"])
        command(b"sed 's/tiny/SMALL/' /work/renamed.txt", [b"SMALL Linux"])
        command(b"cat /work/renamed.txt | wc -c", [b"11"])
        command(b"echo /work/renamed.txt | xargs cat", [b"tiny Linux"])
        if full_profile:
            command_contains(b"ls -1 /bin | head -n 8; echo '... more commands installed ...'",
                             b"busybox")
            command(b"test -x /bin/less && test -x /bin/vi && test -x /bin/ip", [])
            command_contains(b"top -b -n 1 | head -n 6; echo '... more processes ...'", b"PID")
        command(b"rm -f /work/note.txt", [])
        command(b"rm -f /work/empty /work/linked", [])
        command(b"ls -1 /work", [b"renamed.txt"])
        command(b"rm -rf /work", [])

    def xmodem_upload(payload, guest_path):
        send(b"rx " + guest_path.encode() + b"\n")
        marker_start = len(transcript)
        def wait_for(value, seconds):
            nonlocal marker_start
            deadline = time.monotonic() + seconds
            while time.monotonic() < deadline:
                if value in transcript[marker_start:]:
                    marker_start = len(transcript)
                    return
                if not select.select([proc.stdout], [], [], max(0, deadline-time.monotonic()))[0]:
                    break
                receive()
            raise ValueError(f"XMODEM receiver did not send/acknowledge {value!r}")
        wait_for(b"C", 8)
        data = payload.read_bytes()
        if live:
            title(f"UPLOAD {len(data):,} BYTE ELF OVER XMODEM")
        for number, offset in enumerate(range(0, len(data), 128), 1):
            block = data[offset:offset+128].ljust(128, b"\x1a")
            packet = bytes((SOH, number & 255, 255-(number & 255))) + block
            packet += crc16(block).to_bytes(2, "big")
            send(packet)
            wait_for(bytes((ACK,)), 8)
            if live and (number == 1 or offset + 128 >= len(data) or number % 16 == 0):
                print(f"\rXMODEM {min(offset+128, len(data)):,}/{len(data):,} bytes", end="", flush=True)
        final_start = len(transcript)
        send(bytes((EOT,)))
        wait_for(bytes((ACK,)), 8)
        if live:
            print("\rXMODEM transfer complete.       ", flush=True)
        if not PROMPT.search(bytes(transcript[final_start:]).replace(b"\r", b"")):
            prompt()
        command(b"chmod +x " + guest_path.encode(), [])

    try:
        boot = prompt()
        if ash_demo and b"Tiny Linux workbench ready" not in boot:
            raise ValueError("workbench init did not run")
        title("WRITE A FILE IN RAM / PIPE BETWEEN TWO PROGRAMS")
        command(b"echo hello > /demo.txt", [])
        command(b"cat /demo.txt | wc -c", [b"6"])
        command(b"cat /demo.txt", [b"hello"])
        if full_demo:
            if (image / "ramapp.elf").exists():
                command(b"/bin/ramapp", [
                    b"[ramapp] Hello from a separately compiled i386 Linux ELF.",
                    b"[ramapp] The kernel loaded and ran this program from the RAM filesystem.",
                ])
            if (image / "snake.elf").exists():
                title("RUN A STANDALONE i386 ELF / PLAY SNAKE")
                command_contains(b"stty -a", b"icanon")
                snake_game()
            if net_demo:
                title("GET AN IPv4 LEASE / FETCH A LIVE HTTP REPORT")
                command(b"ifconfig eth0 up", [])
                command_contains(
                    b"udhcpc -n -q -T 2 -t 3 -i eth0 -s /etc/udhcpc.script",
                    b"lease of 10.0.2.15",
                )
                command_contains(b"ifconfig eth0", b"10.0.2.15")
                if full_profile:
                    command_contains(b"ip addr show", b"10.0.2.15")
                command(b"mkdir -p /tmp/web", [])
                command(
                    f"wget -q -O /tmp/web/report.txt http://10.0.2.2:{web_port}/".encode(),
                    [],
                )
                command(b"cat /tmp/web/report.txt", HTTP_BODY.rstrip(b"\n").splitlines())
                if checksums:
                    digest = hashlib.sha256(HTTP_BODY).hexdigest().encode("ascii")
                    command(b"echo '" + digest + b"  /tmp/web/report.txt' > /tmp/web/report.sha256", [])
                    command(b"sha256sum -c /tmp/web/report.sha256", [b"/tmp/web/report.txt: OK"])
                command(b"grep '^status:' /tmp/web/report.txt", [b"status: online"])
                command(b"wc -c < /tmp/web/report.txt", [str(len(HTTP_BODY)).encode()])
                command(b"echo POSIX ash, DHCP and HTTP are live", [b"POSIX ash, DHCP and HTTP are live"])
                if try_internet:
                    title("TRY PUBLIC HTTP")
                    result = bounded_command(
                        b"wget -T 6 -qO /tmp/web/public.txt http://example.com/ && "
                        b"grep -i 'Example Domain' /tmp/web/public.txt && "
                        b"wc -c /tmp/web/public.txt",
                        [b"Example Domain", b"/tmp/web/public.txt"],
                    )
                    if (b"Example Domain" in result and
                            re.search(rb"(?m)^[1-9][0-9]*\s+/tmp/web/public.txt$", result)):
                        print("PASS: guest fetched example.com over plain HTTP; grep found Example Domain")
                    else:
                        print("NOTE: the guest could not fetch public HTTP through this host network")
            if ash_demo:
                title("INSPECT PROCESSES AND WORK WITH RAM FILES")
                full_commands()
            elif (image / "ramapp.elf").exists():
                command(b"mkdir /work", [])
                command(b"echo tiny Linux > /work/note.txt", [])
                command(b"cp /work/note.txt /work/copy", [])
                command(b"mv /work/copy /work/renamed.txt", [])
                command(b"ls -1 /work", [b"note.txt", b"renamed.txt"])
                command(b"grep Linux /work/renamed.txt", [b"tiny Linux"])
                command(b"rm -rf /work", [])
        if showcase_dir:
            if not (net_demo and full_demo):
                raise ValueError("the external games showcase needs a connected full-demo profile")
            title("FETCH GAME ELFS OVER HTTP / NONE ARE IN THE BOOT IMAGE")
            command(b"mkdir -p /tmp/demos", [])
            for name in ("snake", "matrix", "mini2048", "donut"):
                command(
                    f"wget -q -O /tmp/demos/{name} http://10.0.2.2:{web_port}/apps/{name}.elf".encode(),
                    [],
                )
            command(b"chmod +x /tmp/demos/snake /tmp/demos/matrix /tmp/demos/mini2048 /tmp/demos/donut", [])
            command_contains(b"ls -l /tmp/demos", b"snake")
            title("DOWNLOAD COMPLETE: RUN SNAKE FROM RAM")
            command_contains(b"stty -a", b"icanon")
            snake_game("/tmp/demos/snake")
            title("RUN THE MATRIX-RAIN TERMINAL ANIMATION")
            command_contains(b"/tmp/demos/matrix", b"MATRIX RAIN COMPLETE", 45)
            title("PLAY A SHORT 2048 SHOWCASE")
            command_contains(b"/tmp/demos/mini2048 --demo", b"TINY2048 DEMO COMPLETE", 45)
            title("SPIN THE ASCII DONUT")
            command_contains(b"/tmp/demos/donut", b"DONUT COMPLETE", 60)
            title("UPLOAD A SECOND ELF THROUGH THE SERIAL PORT")
            xmodem_upload(showcase_dir / "upload-probe.elf", "/tmp/serial-probe")
            command_contains(b"/tmp/serial-probe", b"[serial-upload] received static ELF executed successfully")
        if vga_profile and (full_demo or vga_only):
            title("REAL VGA PLASMA / 320x200 PIXELS")
            command_contains(b"/bin/vgaretro plasma", b"VGA_PLASMA_COMPLETE", 30)
            title("PIXEL PONG / QEMU VGA FRAMEBUFFER")
            pong_output = command_contains(b"/bin/vgaretro pong --demo", b"VGA_PONG_COMPLETE", 90)
            if not re.search(rb"VGA_PONG_SCORE player=[0-9]+ cpu=[0-9]+", pong_output):
                raise ValueError(f"Pong demo did not render its scoreboard: {pong_output[-1000:]!r}")
        if full_demo and ash_demo:
            command(b"umount /dev/pts", [])
            command(b"mount -t devpts devpts /dev/pts", [])
            command(b"rm -f /demo.txt", [])
            command(b"ls -1 /", [b"bin", b"dev", b"etc", b"proc", b"tmp", b"init"])
        if x87_test_initrd is not None:
            command(b"/x87-check", [b"x87 fork and context switch OK"])
            name = b"/" + b"abcd" * 48 + b"xyz"
            command(b"echo pathname > " + name, [])
            command(b"cat " + name + b" | wc -c", [b"9"])
            print("PASS: x87 fork/context switch and 195-byte filename")
        if live:
            title("END OF DEMO / RAM FILES DISAPPEAR WHEN QEMU EXITS")
        with socket.socket(socket.AF_UNIX) as control:
            control.settimeout(3)
            control.connect(qmp_path)
            with control.makefile("rwb") as qmp:
                if "QMP" not in json.loads(qmp.readline()):
                    raise ValueError("QEMU did not send a QMP greeting")
                for action in ("qmp_capabilities", "quit"):
                    qmp.write(json.dumps({"execute": action}).encode() + b"\n")
                    qmp.flush()
                    while line := qmp.readline():
                        reply = json.loads(line)
                        if "return" in reply:
                            break
                        if "error" in reply:
                            raise ValueError(f"QMP {action} failed: {reply['error']}")
        if proc.wait(timeout=3) != 0:
            raise ValueError("QEMU returned a nonzero exit status")
    except (ValueError, OSError, subprocess.TimeoutExpired) as error:
        excerpt = re.sub(rb"\x1b\[[0-?]*[ -/]*[@-~]", b"", transcript[-4096:])
        sys.stderr.buffer.write(excerpt + b"\n")
        print(f"FAIL ({ram} MiB): {error}", file=sys.stderr)
        return 1
    finally:
        frame_stop.set()
        if frame_thread is not None:
            frame_thread.join(timeout=2)
        if proc.poll() is None:
            proc.terminate()
            try:
                proc.wait(timeout=2)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait()
        proc.stdin.close()
        proc.stdout.close()
        monitor.cleanup()
        if web_server is not None:
            web_server.shutdown()
            web_server.server_close()
            web_thread.join(timeout=1)
        if log:
            log.parent.mkdir(parents=True, exist_ok=True)
            log.write_bytes(bytes(transcript).replace(b"\r", b"") + b"\n")
    if full_demo and net_demo and (image / "snake.elf").exists():
        print(f"PASS {image.name}, {ram} MiB: Snake ELF, Ash shell, filesystem/text commands, DHCP and HTTP fixture")
    elif full_demo and net_demo:
        print(f"PASS {image.name}, {ram} MiB: Ash shell, filesystem/text commands, DHCP and HTTP fixture")
    elif full_demo and ash_demo:
        print(f"PASS {image.name}, {ram} MiB: Snake ELF, Ash shell and filesystem/text commands")
    elif full_demo and (image / "ramapp.elf").exists():
        print(f"PASS {image.name}, {ram} MiB: pipeline, standalone ELF, and filesystem commands")
    else:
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
    parser.add_argument("--full-demo", action="store_true", help="also check ls/mkdir/rm/cp/mv/grep")
    parser.add_argument("--showcase-dir", type=Path,
                        help="download and run the external serial game showcase from this host directory")
    parser.add_argument("--show-vga", action="store_true",
                        help="show the QEMU VGA window; requires a graphical QEMU display")
    parser.add_argument("--vga-only", action="store_true",
                        help="run just the shell pipeline and built-in VGA plasma/Pong preview")
    parser.add_argument("--capture-vga-frames", type=Path,
                        help="save actual QEMU VGA frames as PPM images for video editing")
    parser.add_argument("--try-internet", action="store_true",
                        help="best-effort bounded plain-HTTP fetch from example.com after the local HTTP test")
    parser.add_argument("--live", action="store_true", help="show the actual serial stream at a pace suitable for recording")
    args = parser.parse_args()
    sys.exit(run(args.image, args.ram, args.timeout, args.log, args.cpu,
                 args.x87_test_initrd, args.full_demo, args.try_internet, args.live,
                 args.showcase_dir, args.show_vga, args.vga_only, args.capture_vga_frames))
