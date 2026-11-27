#!/usr/bin/env python3
"""Launch the one-window disposable VGA desktop and serve its RAM demo apps."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import argparse
import os
import subprocess
import threading


ROOT = Path(__file__).resolve().parent.parent
APPS = ROOT / "dist" / "desktop-apps"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ram", type=int, default=16)
    parser.add_argument("--cpu", default="486")
    parser.add_argument("--image", type=Path, default=ROOT / "experiments/kernel-elf/elf-486-tiny-desktop")
    args = parser.parse_args()
    image = args.image.resolve()
    if not (image / "bzImage").is_file() or not (image / "desktop.profile").exists():
        raise SystemExit(f"Build the desktop profile first: {image}")
    missing = [name for name in ("snake", "matrix", "mini2048", "donut") if not (APPS / f"{name}.elf").is_file()]
    if missing:
        subprocess.run(["bash", str(ROOT / "scripts/build-desktop-games.sh")], check=True)
    assets = {f"/{path.name}": path.read_bytes() for path in APPS.glob("*.elf")}
    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            body = assets.get(self.path)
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
    command = ["qemu-system-i386", "-machine", "pc,accel=tcg", "-k", "en-us", "-cpu", args.cpu,
               "-m", f"{args.ram}M", "-vga", "std",
               "-nic", "user,model=ne2k_pci", "-display", "gtk", "-serial", "none",
               "-monitor", "none", "-no-reboot", "-kernel", str(image / "bzImage"),
               "-append", f"console=tty0 rdinit=/init quiet tinyapps=http://10.0.2.2:{server.server_port}"]
    print(f"Tiny Linux desktop | {(image / 'bzImage').stat().st_size:,} bytes | {args.ram} MiB guest RAM")
    print("One QEMU VGA window; RAM resets when the window closes.")
    try:
        raise SystemExit(subprocess.call(command))
    finally:
        server.shutdown()
        server.server_close()


if __name__ == "__main__":
    main()
