# Serial games and VGA showcase

Run `bash scripts/build-serial-games.sh` to build the static i386 apps in `dist/games/`. The app bundles are separate inputs for the serial upload and desktop demos.

| App | Controls or behavior |
|---|---|
| Snake | **W/A/S/D** to move, **Q** to quit |
| Matrix | ANSI terminal animation |
| 2048 | **W/A/S/D**, then **Enter** to move. **Q** quits. |
| Donut | ANSI spinning torus |

Upload and run Matrix or the deterministic 2048 demo:

```sh
python3 scripts/xmodem-smoke.py experiments/kernel-elf/elf-486-full dist/games/matrix.elf \
  --ram 6 --cpu 486 --guest-path /tmp/matrix --expect 'MATRIX RAIN COMPLETE'

python3 scripts/xmodem-smoke.py experiments/kernel-elf/elf-486-full dist/games/mini2048.elf \
  --ram 6 --cpu 486 --guest-path /tmp/mini2048 --program-arg=--demo \
  --expect 'TINY2048 DEMO COMPLETE'
```

For live 2048 play, replace the demo arguments with `--live --interactive`. Use a terminal with ANSI color and cursor support.

## VGA pixel showcase

The VGA showcase image bundles plasma and Pong for an emulated 320×200 VGA display. The serial test starts both demos and checks that they return to the shell.

```sh
bash scripts/build-stream-cut.sh elf-486-full-vga
python3 scripts/smoke.py dist/kernel-elf/elf-486-full-vga \
  --cpu 486 --ram 6 --full-demo --showcase-dir dist/games
```

Add `--show-vga` to open a visible QEMU window. [Desktop launcher and Windows recording instructions](../../kernel-elf/README.md)