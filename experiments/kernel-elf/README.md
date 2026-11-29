# 32-bit QEMU profiles

Run commands from the repository root with the [project tools](../../README.md#build-from-source). The recommended builds go to `dist/pareto/<profile>/`.

## Recommended compact profiles

| Profile | Complete image | Lowest QEMU RAM pass tested |
|---|---:|---:|
| [One-shot diagnostic](#one-shot-diagnostic) | 263,584 B | 2,240 KiB |
| [Interactive pipeline](#interactive-pipeline) | 312,128 B | 3 MiB |

### One-shot diagnostic

The guest prints its kernel identity and `single-init: done` over COM1, then reboots. QEMU exits on that reboot.

```sh
bash scripts/build-stream-cut.sh elf-486-single-init-direct
qemu-system-i386 -machine pc,accel=tcg -cpu 486 -m 2240K \
  -nodefaults -display none -nic none -serial stdio -monitor none -no-reboot \
  -kernel dist/pareto/elf-486-single-init-direct/bzImage
```

### Interactive pipeline

Follow the [offline shell quick start](../../README.md#boot-the-offline-shell) to launch the recommended image at 3 MiB. The shell starts automatically. Test that it writes and reads a file and runs `cat` and `wc -c` as separate processes:

```sh
python3 scripts/smoke.py dist/pareto/elf-486-minibase-lean --ram 3 --cpu 486
```

Both QEMU settings allocate guest RAM. For booting on a board before DRAM initialization, check the firmware's usable cache-backed region against each image's startup requirement. [Cache-as-RAM requirements](../../docs/cache-as-ram.md)

For a richer offline shell, the [Minibase size and feature comparison](../minibase/README.md#smaller-boot-images-with-the-same-workloads) lists the 486 editing and workbench builds and the recommended Linux 6.18 workbench.

## Connected workbench

The serial workbench boots into BusyBox Ash. QEMU's user network supplies DHCP through an emulated NE2000 PCI adapter. The image executes static i386 `ET_EXEC` files from RAM.

```sh
TINY_PARETO=1 bash scripts/build-stream-cut.sh elf-486-netdemo-nosnake
qemu-system-i386 -machine pc,accel=tcg -cpu 486 -m 6M -nodefaults \
  -nic user,model=ne2k_pci -display none -serial mon:stdio -no-reboot \
  -kernel dist/pareto/elf-486-netdemo-nosnake/bzImage \
  -append 'console=ttyS0,115200 rdinit=/init quiet'
```

Run `udhcpc -n -q -T 2 -t 3 -i eth0 -s /etc/udhcpc.script` in the guest to obtain a lease. Press **Ctrl+A**, then **X** to quit QEMU. To run the deterministic demo and transfer a static executable:

```sh
python3 scripts/smoke.py dist/pareto/elf-486-netdemo-nosnake --ram 6 --cpu 486 --full-demo
python3 scripts/xmodem-smoke.py dist/pareto/elf-486-netdemo-nosnake /path/to/program.elf \
  --ram 6 --cpu 486 --guest-path /tmp/program --live
```

The upload runner verifies the XMODEM transfer, marks the guest file executable, and runs it. Append `--expect 'text'` to check for a specific output marker.

## VGA desktop

The launcher serves the demo apps over QEMU's private network. Inside the guest, use the keyboard to switch between Home, Apps, Files, Network, and Terminal. The RAM-loaded apps disappear when QEMU exits. [Desktop preview](elf-486-tiny-desktop/desktop-preview.png) · [Serial games and VGA demo](../minimal-userspace/games/README.md)

```sh
TINY_PARETO=1 bash scripts/build-stream-cut.sh elf-486-tiny-desktop
python3 scripts/launch-desktop.py --image dist/pareto/elf-486-tiny-desktop --ram 6
```

The graphical launcher requires QEMU's GTK display backend.

## Archived 32-bit snapshots

These published non-Pareto builds are frozen. Their directories preserve the boot images, resolved configs, checksums, and recorded tests. A historical rebuild without `TINY_PARETO=1` writes to `dist/kernel-elf/<profile>/`.

| Profile | Complete image | Lowest passing RAM tested | What it provides |
|---|---:|---:|---|
| [TinyBox offline](elf-486-tinyuserspace/) | 336,384 B | 3 MiB | Serial shell with redirection and a real pipe |
| [BusyBox offline](elf-486-bbdemo/) | 397,824 B | 3 MiB | File commands, grep, and a bundled static ELF |
| [i386 cache lab](../../docs/cache-lab.md#compact-i386-build) | 401,920 B | Unmeasured | Working-set sweeps, affinity, and memory locking |
| [Connected without Snake](elf-486-netdemo-nosnake/) | 901,632 B | 6 MiB | Ash, DHCP, HTTP, and XMODEM ELF upload |
| [Connected with Snake](elf-486-netdemo/) | 905,728 B | 6 MiB | Connected tools and a bundled Snake ELF |
| [Full workbench](elf-486-full/) | 942,592 B | 6 MiB | Adds `vi`, `less`, `ip`, `top`, and archive tools |
| [VGA showcase](elf-486-full-vga/) | 950,784 B | 6 MiB | Adds pixel plasma and Pong |
| [Tabbed VGA desktop](elf-486-tiny-desktop/) | 1,036,800 B | 6 MiB | Keyboard-driven desktop and RAM-loaded demo apps |

To boot the prebuilt TinyBox snapshot, use the [offline shell QEMU command](../../README.md#boot-the-offline-shell) with `-kernel experiments/kernel-elf/elf-486-tinyuserspace/bzImage` and `-append 'console=ttyS0,115200 rdinit=/bin/sh quiet'`. The VGA launcher uses the archived desktop when called without `--image`.

### Record the archived demos

On Windows, use `record-workbench.cmd` for Ash, networking, and ELF upload, or `scripts\record-showcase.cmd` for the terminal games showcase. The recorders use FFmpeg on Windows and QEMU with Python 3 in the default WSL distribution. Pass `-Distro <name>` to select a specific distribution. For the terminal games showcase, build the app bundle in that distribution with `bash scripts/build-serial-games.sh` after building a 486 profile. New capture files go to `dist/demo-video/`. [Workbench recording](../../evidence/recordings/tiny-linux-workbench.mp4) · [Edited showcase](../../evidence/recordings/tiny-linux-showcase.mp4)
