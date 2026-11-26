# Serial ELF games and animation

These programs are separate static i386 ELF files. Upload them with the already-built XMODEM receiver and run them from /tmp; they are not placed in the initramfs, so they add **zero bytes** to any boot profile. They exercise the kernel's existing ELF loader and use only the serial terminal.

Build with the pinned i686 toolchain:

~~~
bash scripts/build-serial-games.sh
~~~

The output goes to dist/games/. Current stripped static sizes:

| Program | Size | What it does |
|---|---:|---|
| snake.elf | 37,680 bytes | Interactive 72x32 Snake board; use W/A/S/D to move, Q to quit |
| matrix.elf | 33,728 bytes | Green 96x29 Matrix-rain animation with 48 paced frames |
| mini2048.elf | 33,888 bytes | 53x27 tall board with four-frame tile slides in the demo |
| donut.elf | 41,920 bytes | 108x32 canvas, 144 buffered multicolored frames, 1.68 rotations |
| upload-probe.elf | 13,036 bytes | Short success marker used to verify serial ELF upload |

The `elf-486-full-vga` boot profile also includes a 29,792-byte static `vgaretro.elf` with a direct 320x200 VGA plasma and pixel Pong demo. It is measured in the profile's 950,784-byte boot payload; it is not part of the standalone serial-games bundle.

Upload and run the short animation:

~~~
python3 scripts/xmodem-smoke.py experiments/kernel-elf/elf-486-full dist/games/matrix.elf --ram 6 --cpu 486 --guest-path /tmp/matrix --expect "MATRIX RAIN COMPLETE"
~~~

Run the deterministic 2048 showcase:

~~~
python3 scripts/xmodem-smoke.py experiments/kernel-elf/elf-486-full dist/games/mini2048.elf --ram 6 --cpu 486 --guest-path /tmp/mini2048 --program-arg=--demo --expect "TINY2048 DEMO COMPLETE"
~~~

Send several demo moves to the playable version:

~~~
python3 scripts/xmodem-smoke.py experiments/kernel-elf/elf-486-full dist/games/mini2048.elf --ram 6 --cpu 486 --guest-path /tmp/mini2048 --program-input a --program-input s --program-input d --program-input w --program-input q --expect "Final score"
~~~

For a live terminal session, add --live --interactive to the 2048 upload command. Type W/A/S/D followed by Enter to move and Q followed by Enter to quit.

The animation is a serial-terminal take on the Matrix-rain aesthetic popularized by [cmatrix](https://github.com/abishekvashok/cmatrix). The game is an original compact port of the familiar 2048 merge mechanic; no upstream game code is bundled. A larger terminal 2048 example is [2048-cli](https://github.com/tiehuis/2048-cli). The torus uses the ASCII-shaded spinning donut technique. The programs render with ANSI escape sequences, so use a terminal that supports ANSI colors and cursor positioning. Animation frames return the cursor to the top and redraw the same screen without clearing it on every frame; this avoids the flash-to-black effect. The donut uses an 84x24 canvas, grouped ANSI color changes, trimmed rows, one buffered write per frame, and 144 angular steps. In the 2048 demo, tile positions interpolate across four buffered terminal frames before the board settles, so the blank redraw does not flash between positions. The recorder opens a 112x38 terminal, and the showcase pauses between shell commands and Snake moves. This is text-mode animation over the serial link, not QEMU VGA graphics.

The tiny-program idea draws on the sizecoding and demoscene tradition: small self-contained programs use a tight budget to create a distinctive visual effect. The uploaded ELFs are deliberately outside the boot image so their byte counts remain a separate, honest measure.

## VGA pixel showcase

The optional `elf-486-full-vga` profile adds a small static `/bin/vgaretro` program to the initramfs and permits the isolated QEMU guest to program its standard VGA adapter. It switches to 320x200 256-color mode 13h, draws a moving plasma directly into VGA memory, then runs a pixel Pong demo. This is a small original demoscene-inspired plasma effect, not a port of a named Amiga production. QEMU's default VGA adapter is enough; no separate GPU device is used.

Rebuild and check the serial markers headlessly:

~~~
bash scripts/build-stream-cut.sh elf-486-full-vga
python3 scripts/smoke.py experiments/kernel-elf/elf-486-full-vga --cpu 486 --ram 6 --full-demo --showcase-dir dist/games
~~~

To see the pixels in a QEMU VGA window while the script drives the serial shell, add `--show-vga`. That option needs a graphical Linux/WSL display. The graphics demo is an extra profile: the terminal-only build remains available, and the added program is counted in the VGA profile's measured boot image. The recorder uses a 112x38 terminal; Snake is 72x32, Matrix rain 96x29, 2048 53x27, and the donut 108x32. The showcase Snake route collects three apples straight ahead, turns down to a fourth, then reaches the right wall and waits at game over until Q.
