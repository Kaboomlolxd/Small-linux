#!/usr/bin/env python3
"""Clean-boot check for the VGA tabbed desktop, app downloads, and app return."""
import argparse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import json
import os
import socket
import subprocess
import tempfile
import threading
import time


def wait_for(path, marker, proc, timeout):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if path.exists() and marker in path.read_text(errors="replace"):
            return
        if proc.poll() is not None:
            raise RuntimeError(f"QEMU exited early with status {proc.returncode}")
        time.sleep(0.1)
    raise TimeoutError(f"timed out waiting for {marker}")


def wait_for_count(path, marker, count, proc, timeout):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if path.exists() and path.read_text(errors="replace").count(marker) >= count:
            return
        if proc.poll() is not None:
            raise RuntimeError(f"QEMU exited early with status {proc.returncode}")
        time.sleep(0.1)
    raise TimeoutError(f"timed out waiting for {count} occurrences of {marker}")


def main():
    p = argparse.ArgumentParser()
    p.add_argument("image", type=Path)
    p.add_argument("--ram", type=int, default=16)
    p.add_argument("--cpu", default="486")
    p.add_argument("--apps", type=Path, required=True)
    p.add_argument("--log", type=Path)
    p.add_argument("--boot-timeout", type=int, default=45)
    args = p.parse_args()
    image = args.image.resolve()
    apps = args.apps.resolve()
    names = ("snake", "matrix", "mini2048", "donut")
    app_bytes = {f"/{name}.elf": (apps / f"{name}.elf").read_bytes() for name in names}
    requests = []
    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            requests.append(self.path)
            body = app_bytes.get(self.path)
            if body is None:
                self.send_error(404)
                return
            self.send_response(200)
            self.send_header("Content-Type", "application/octet-stream")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        def log_message(self, *_args):
            pass
    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    work = tempfile.TemporaryDirectory(prefix="tiny-desktop-")
    workpath = Path(work.name)
    logfile = args.log.resolve() if args.log else workpath / "serial.log"
    logfile.parent.mkdir(parents=True, exist_ok=True)
    qmp_path = str(workpath / "qmp.sock")
    command = ["qemu-system-i386", "-machine", "pc,accel=tcg", "-k", "en-us", "-cpu", args.cpu,
               "-m", f"{args.ram}M",
               "-vga", "std", "-nic", "user,model=ne2k_pci", "-display", "none",
               "-serial", f"file:{logfile}", "-monitor", "none", "-no-reboot",
               "-kernel", str(image / "bzImage"), "-append",
               f"console=tty0 rdinit=/init quiet tinyapps=http://10.0.2.2:{server.server_port}",
               "-qmp", f"unix:{qmp_path},server=on,wait=off"]
    proc = subprocess.Popen(command, stdout=subprocess.DEVNULL, stderr=subprocess.STDOUT)
    try:
        wait_for(logfile, "DESKTOP:READY", proc, args.boot_timeout)
        with socket.socket(socket.AF_UNIX) as qmp_sock:
            deadline = time.monotonic() + 5
            while True:
                try:
                    qmp_sock.connect(qmp_path)
                    break
                except FileNotFoundError:
                    if time.monotonic() > deadline:
                        raise
                    time.sleep(0.05)
            qmp = qmp_sock.makefile("rwb", buffering=0)
            qmp.readline()
            qmp.write(b'{"execute":"qmp_capabilities"}\n')
            while True:
                response = json.loads(qmp.readline())
                if "return" in response:
                    break
            def key(name):
                payload = json.dumps({"execute": "send-key", "arguments": {
                    "keys": [{"type": "qcode", "data": name}]}}).encode() + b"\n"
                qmp.write(payload)
                while True:
                    response = json.loads(qmp.readline())
                    if "return" in response:
                        return
            time.sleep(1)
            key("2")
            time.sleep(0.3)
            key("d")
            try:
                wait_for(logfile, "DESKTOP:DOWNLOAD_COMPLETE", proc, 30)
            except TimeoutError:
                print(f"HTTP requests received: {requests}")
                raise
            key("3")
            wait_for_count(logfile, "DESKTOP:APP_RETURNED", 1, proc, 30)
            key("q")  # Dismiss 2048's return prompt.
            time.sleep(0.25)
            key("5")  # Run the built-in VGA plasma in the same display.
            wait_for_count(logfile, "DESKTOP:APP_RETURNED", 2, proc, 12)
            key("q")
            time.sleep(0.25)
            key("6")  # Start pixel Pong, then quit with its in-game key.
            time.sleep(0.5)
            key("q")
            wait_for_count(logfile, "DESKTOP:APP_RETURNED", 3, proc, 12)
            text = logfile.read_text(errors="replace")
            for name in names:
                if f"/{name}.elf" not in requests:
                    raise RuntimeError(f"host server did not receive {name} download")
            print("PASS: VGA desktop booted; four apps downloaded into RAM; 2048, plasma, and Pong launched and returned")
            print(f"Serial marker log: {logfile}")
    finally:
        if proc.poll() is None:
            proc.terminate()
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait()
        server.shutdown()
        server.server_close()
        work.cleanup()


if __name__ == "__main__":
    main()
