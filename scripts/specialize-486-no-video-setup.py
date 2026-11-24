#!/usr/bin/env python3
"""Drop BIOS video-mode detection from the fixed serial-only boot profile."""
from pathlib import Path
import sys

root = Path(sys.argv[1])
no_edd = len(sys.argv) > 2 and sys.argv[2] == "--no-edd"
makefile = root / "arch/x86/boot/Makefile"
source = makefile.read_text()
if no_edd:
    edd = "setup-y\t\t+= early_serial_console.o edd.o header.o main.o memory.o"
    if source.count(edd) != 1:
        raise SystemExit("expected x86 setup EDD object line")
    source = source.replace(edd,
                            "setup-y\t\t+= early_serial_console.o header.o main.o memory.o")
old = "setup-y\t\t+= pm.o pmjump.o printf.o regs.o string.o tty.o video.o\nsetup-y\t\t+= video-mode.o version.o"
new = "setup-y\t\t+= pm.o pmjump.o printf.o regs.o string.o tty.o version.o"
if source.count(old) != 1:
    raise SystemExit("expected x86 setup video object list")
source = source.replace(old, new)
for line in ("setup-y\t\t+= video-vga.o\n",
             "setup-y\t\t+= video-vesa.o\n",
             "setup-y\t\t+= video-bios.o\n"):
    if source.count(line) != 1:
        raise SystemExit(f"expected one setup object line: {line.strip()}")
    source = source.replace(line, "")
makefile.write_text(source)

main = root / "arch/x86/boot/main.c"
source = main.read_text()
call = "\t/* Set the video mode */\n\tset_video();\n"
if source.count(call) != 1:
    raise SystemExit("expected one setup video-mode call")
main.write_text(source.replace(call, ""))
