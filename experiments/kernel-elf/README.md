# Cutting the kernel ELF

## Profile catalog

The profile folders are retained side by side and can be rebuilt independently with the named mode shown below. Bytes count the full `bzImage` once, including its embedded initramfs. Guest RAM is measured separately from file size.

| Profile | Exact bytes | RAM | What it demonstrates | Rebuild |
|---|---:|---:|---|---|
| [Tiny offline](elf-486-tinyuserspace/) | **336,384** (328.5 KiB) | 3 MiB | Real shell redirection, pipe, `cat`, `wc` | `bash scripts/build-stream-cut.sh elf-486-tinyuserspace` |
| [Expanded offline](elf-486-bbdemo/) | **397,824** (388.5 KiB) | 3 MiB | BusyBox hush, file tools, grep, bundled ELF app | `bash scripts/build-stream-cut.sh elf-486-bbdemo` |
| [Connected without Snake](elf-486-netdemo-nosnake/) | **901,632** (880.5 KiB) | 6 MiB | Ash, DHCP, HTTP, XMODEM ELF upload | `bash scripts/build-stream-cut.sh elf-486-netdemo-nosnake` |
| [Connected with Snake](elf-486-netdemo/) | **905,728** (884.5 KiB) | 6 MiB | Same network/upload tools plus Snake | `bash scripts/build-stream-cut.sh elf-486-netdemo` |
| [Full connected workbench](elf-486-full/) | **942,592** (920.5 KiB) | 6 MiB | Adds `vi`, `less`, `ip`, `top`, `tar`, `gzip`, and `gunzip` | `bash scripts/build-stream-cut.sh elf-486-full` |
| [VGA pixel showcase](elf-486-full-vga/) | **950,784** (928.5 KiB) | 6 MiB | Adds direct VGA plasma and pixel Pong | `bash scripts/build-stream-cut.sh elf-486-full-vga` |
| [Tabbed VGA desktop](elf-486-tiny-desktop/) | **1,036,800** (1012.5 KiB) | 6 MiB | Keyboard tabs, RAM app downloads, text and pixel demos in one VGA window | `bash scripts/build-stream-cut.sh elf-486-tiny-desktop` |

The standard profiles remain available side by side, along with separate recording and VGA builds; selecting a mode writes only to its matching output folder. The full image is **105,984 bytes below 1 MiB** and passes its shell, filesystem, tar/gzip, `ip`, DHCP, HTTP fixture, Snake, and XMODEM upload checks. Its recorded RAM sweep fails at 1–5 MiB and passes at 6–8 MiB. See the [full-profile transcript](elf-486-full/full-demo-serial.txt), [RAM sweep](elf-486-full/ram-full-demo.tsv), [XMODEM transcript](elf-486-full/xmodem-serial.txt), and [checksums](elf-486-full/SHA256SUMS).

## Tabbed VGA desktop

This separate profile keeps the BIOS video setup code so Linux can initialize its VGA text console. A small BusyBox Ash menu provides Home, Apps, Files, Network, and Terminal panels on one 80×25 display. QEMU's standard VGA adapter is used for the screen and its PS/2 keyboard for input. This remains a VT-based text interface; there is no X server, Wayland compositor, mouse support, or overlapping window manager.

It measures **1,036,800 bytes** total: 1,001,444 bytes of XZ stream inside the kernel plus the remaining boot wrapper. The initramfs is embedded and counted once. The clean-boot test at 6 MiB RAM gets DHCP, downloads four static i386 demos from a local host HTTP server into RAM, launches downloaded 2048, then runs plasma and Pong through the VGA adapter and verifies each returns to the menu. QEMU uses no disk. Downloaded Snake, Matrix, 2048, and Donut are ordinary executables, not bundled in the boot image.

Measured RAM attempts: 4 and 5 MiB fail before reaching the desktop; 6 MiB passes the complete download, game, and graphics-app check. The [RAM record](elf-486-tiny-desktop/desktop-ram.tsv) preserves the observed results. To rebuild and open the display, run:

~~~
bash scripts/build-stream-cut.sh elf-486-tiny-desktop
python3 scripts/launch-desktop.py
~~~

The build creates the separate app assets under `dist/desktop-apps`; the [preview](elf-486-tiny-desktop/desktop-preview.png), [size report](elf-486-tiny-desktop/sizes.json), [RAM record](elf-486-tiny-desktop/desktop-ram.tsv), [resolved configs](elf-486-tiny-desktop/kernel.config), and [smoke transcript](elf-486-tiny-desktop/desktop-smoke.log) accompany the image.

This report continues the measured Linux 6.1.192 / BusyBox 1.38.0 serial workbench. The original working build and prior kernel cuts are preserved. Every retained profile is built from pinned inputs. The smallest profile uses an alternate compact userspace; the connected workbench uses BusyBox Ash and its command applets.

## Smallest verified profile

The smallest [verified image](elf-486-tinyuserspace/bzImage) is **336,384 bytes** (328.5 KiB) and passes the demo at 3 MiB. Its kernel uses the same **454,856 bytes of linked `.text`** as the [BusyBox hush image](elf-486-serialsetup/bzImage), which is **373,248 bytes** (364.5 KiB). The userspace change is measured in the [tiny shell report](../minimal-userspace/README.md), and the [kernel cut report](text-cuts/README.md) records both the `.text` findings and the userspace comparison. See the [one-command boot instructions](../../README.md#boot-the-350-kib-profile).

## Command-rich BusyBox demo

The [full demo profile](elf-486-bbdemo/) includes static BusyBox 1.38.0 hush with `ls`, `mkdir`, `rm`, `cp`, `mv`, and `grep`, plus a separately compiled i386 ELF program at `/bin/ramapp`. Linux's normal ELF loader executes this app from the RAM filesystem. The image is **397,824 bytes**. Its raw kernel ELF is **847,900 bytes**, including a **172,032-byte** embedded cpio exactly once. The standalone XZ stream is **367,232 bytes** and Kbuild's member with trailer is **367,236 bytes**. `ramapp.elf` is **13,036 bytes**. The embedded cpio is already in the kernel and must not be added again. This boot image is **39,424 bytes above** the 350 KiB stretch target and remains below the 500,000-byte limit.

The clean-boot demo, including the standalone program, passes at **3 MiB RAM**; 1 and 2 MiB do not reach the prompt. See [ram-full-demo.tsv](elf-486-bbdemo/ram-full-demo.tsv), [the serial transcript](elf-486-bbdemo/full-demo-serial.txt), and [profile checksums](elf-486-bbdemo/SHA256SUMS).

Boot it from the project root with:

~~~sh
qemu-system-i386 -machine pc,accel=tcg -cpu 486 -m 3M -nodefaults -nic none -display none -monitor none -serial stdio -no-reboot -kernel experiments/kernel-elf/elf-486-bbdemo/bzImage -append 'console=ttyS0,115200 rdinit=/bin/sh quiet'
~~~

Run the complete verified workload from a new VM with `python3 scripts/smoke.py experiments/kernel-elf/elf-486-bbdemo --ram 3 --cpu 486 --full-demo`. The Windows recorder targets the connected Ash workbench described below. The separately compiled ELF is shipped in this offline image; this build does not receive new executables over serial.

## Connected BusyBox Ash workbench

The [connected profile](elf-486-netdemo/) keeps a command-rich BusyBox 1.38.0 Ash shell, XMODEM `rx`, a static Snake ELF, DHCP, and plain HTTP. The userspace includes `ls`, `cp`, `mv`, `rm`, `mkdir`, `rmdir`, `touch`, `ln`, `pwd`, `chmod`, `head`, `tail`, `grep`, `sed`, `wc`, `more`, `ps`, `kill`, `free`, `df`, `uname`, `dmesg`, `mount`, `umount`, `reboot`, `poweroff`, `sleep`, `xargs`, `ifconfig`, `route`, `udhcpc`, `wget`, and `rx`. `more` supplies the small pager in place of `less`; the network profile uses `ifconfig` and `route` instead of adding `ip`; `vi` is omitted.

The kernel's ELF loader starts static i386 `ET_EXEC` programs as normal processes. XMODEM `rx` writes a received file to RAM; `chmod +x` and the shell execute it. The smoke test transfers and runs a static test ELF. The `reboot` and `poweroff` applets are present but are not called because they shut down the guest.

## Full connected workbench

The final profile now also includes the BusyBox find applet and tests it in the smoke demo. Compared with the previous full image, adding find increased the raw ELF by 512 bytes and the standalone XZ stream by 604 bytes, but the complete bzImage remained exactly 942,592 bytes because both versions fall in the same image-alignment interval. That leaves the full profile's 57,408-byte margin below 1,000,000 bytes unchanged.

The [full image](elf-486-full/bzImage) retains the connected Ash shell, NE2000 networking, Snake, and XMODEM receiver, and adds BusyBox `vi`, `less`, `ip`, `top`, `tar`, `gzip`, and `gunzip`. Its full clean-boot demo exercises the shell/file workflow, archive create/list/extract, gzip round trip, `ip addr`, DHCP, an HTTP response, and Snake. The serial upload runner separately transfers and runs an ELF program. The smoke suite and upload both pass at 6 MiB; the stored full-demo sweep fails at 1–5 MiB and passes at 6–8 MiB.

| Measurement | Exact bytes |
|---|---:|
| Raw kernel ELF, including cpio | **2,460,443** |
| Embedded cpio | 416,256 |
| Raw ELF less cpio | 2,044,187 |
| Standalone XZ stream | **912,796** |
| Kbuild XZ member | 912,800 |
| Complete `bzImage` | **942,592** |
| Static BusyBox | 369,836 |
| Static Snake ELF | 37,680 |
| Guest RAM floor | **6 MiB** |

The image is 105,984 bytes below the 1 MiB limit. The cpio is embedded in the kernel and is counted once in the complete boot payload. The additional features relative to the Snake-enabled connected profile raise the full image by 36,864 bytes. The exact full-profile test output, config, size manifest, RAM sweep, upload transcript, and payload checksums are saved in [elf-486-full](elf-486-full/).

Build and run the full profile:

~~~sh
bash scripts/build-stream-cut.sh elf-486-full
python3 scripts/smoke.py experiments/kernel-elf/elf-486-full --ram 6 --cpu 486 --full-demo
python3 scripts/xmodem-smoke.py experiments/kernel-elf/elf-486-full experiments/kernel-elf/elf-486-full/upload-probe.elf --ram 6 --cpu 486
~~~

~~~sh
qemu-system-i386 -machine pc,accel=tcg -cpu 486 -m 6M -nodefaults -nic user,model=ne2k_pci -display none -serial mon:stdio -no-reboot -kernel experiments/kernel-elf/elf-486-full/bzImage -append 'console=ttyS0,115200 rdinit=/init quiet'
~~~

## External-games recording profile

The [recording image](elf-486-full-nosnake-showcase/bzImage) is a separate full connected Ash profile with no Snake or game ELF in its initramfs. It measures **938,496 bytes**, boots at **6 MiB**, and contains the same find and terminal tools. It enables multi-packet HTTP downloads by retaining the i386 readv syscall and disabling BusyBox wget's timeout mode in this demo-only configuration. The main full profile retains its original wget timeout support.

The recording script serves host-built Snake, Matrix rain, 2048, and the spinning ASCII donut over HTTP. The donut is a separate 41,920-byte ELF with 144 buffered, multicolored frames; it is not part of the boot image. The guest downloads each file into /tmp/demos, marks them executable, and runs them. It then receives a separate 13,036-byte test ELF over XMODEM and runs it. All demo executables are in host-side [dist/games](../../dist/games/); none are counted in the guest image. The full showcase uses a larger 112x38 host terminal, 52x22 Snake, 72x22 Matrix rain, a wider double-height 2048 board, and an 84x24 donut. Process and tool listings are shortened while smoke checks still verify the installed applets. The complete clean-boot sequence is saved in [showcase-serial.txt](elf-486-full-nosnake-showcase/showcase-serial.txt), and the 1–8 MiB [RAM sweep](elf-486-full-nosnake-showcase/ram-full-demo.tsv) passes from 6 MiB.

Build the standalone programs, then replay the serial showcase:

~~~
bash scripts/build-serial-games.sh
python3 scripts/smoke.py experiments/kernel-elf/elf-486-full-nosnake-showcase --ram 6 --cpu 486 --full-demo --showcase-dir dist/games --live
~~~

The edited [complete showcase](../../dist/demo-video/tiny-linux-showcase.mp4) runs 147.8 seconds at 1280×928. It combines a fresh live terminal capture of the workbench, network, downloaded terminal games, and serial ELF upload with the actual QEMU VGA plasma and Pong footage at the end. The title card and VGA transition identify the sections; the opening pipeline example is trimmed out.

## VGA pixel showcase

The optional [VGA profile](elf-486-full-vga/) measures **950,784 bytes** and boots its connected Ash workbench at **6 MiB RAM**. It adds the 29,792-byte static `/bin/vgaretro` executable inside the initramfs. `vgaretro plasma` programs standard VGA mode 13h for a 320x200, 256-color demoscene-style plasma; `vgaretro pong --demo` draws and animates pixel Pong. The kernel grants the guest `ioperm` plus `/dev/mem` access for the VGA I/O ports and the 0xA0000 framebuffer. The smoke test explicitly adds `-vga std` alongside `-nodefaults` so the VGA device is present.

Its clean-boot demo passed at 6 MiB: it checks the real shell workflow, network downloads, terminal games, serial ELF upload, the fourth-apple Snake turn and wall crash, and both VGA programs' completion markers. The measured memory sweep fails at 1–5 MiB and passes at 6–8 MiB. Run the profile headlessly with:

~~~
python3 scripts/smoke.py experiments/kernel-elf/elf-486-full-vga --ram 6 --cpu 486 --full-demo --showcase-dir dist/games
~~~

Append `--show-vga` to open the QEMU window when using a graphical QEMU build. The WSL QEMU used to build this image has only its `none` display backend, so the graphics ran headlessly during local verification.

## Dynamic programs and serial upload

This image already has Linux's ELF execution path. It runs the bundled static i386 Snake executable; ELF loading itself is not the missing feature. It lacks a dynamic linker and shared libraries. In the pinned Bootlin i686 musl toolchain, the stripped `libc.so`/`ld-musl-i386.so.1` is **726,700 bytes** by itself. That is more than the **142,848-byte** headroom in the Snake-enabled image, or **146,944 bytes** in the no-Snake image, before accounting for any other interpreter, libraries, or executable changes. A conventional dynamically linked userspace therefore does not fit the 1 MiB target with this kernel. A custom reduced runtime or a selected app linked against a tiny private ABI might be explored separately, but is not measured here.

Serial upload is implemented and verified. BusyBox's `rx` applet receives XMODEM blocks with CRC through the serial TTY. The host-side [upload runner](../../scripts/xmodem-smoke.py) starts QEMU, transfers a test ELF into `/tmp`, applies `chmod +x`, then executes it. The guest printed a success marker after receiving the full **13,036-byte** i386 static executable. Both Snake and no-Snake profiles pass this transfer at 6 MiB RAM. The receiver added 4,096 bytes to the BusyBox executable and 724–716 bytes to the compressed XZ stream; both complete `bzImage` files stayed at the same size because the setup image's alignment boundary did not change. The remaining headroom is **142,848 bytes** with Snake and **146,944 bytes** without Snake.

| Measurement | Exact bytes | Notes |
|---|---:|---|
| Raw kernel ELF | **2,381,595** | Includes the initramfs cpio once |
| Embedded cpio | 345,600 | Already included in the raw ELF and compressed kernel stream |
| Raw ELF less cpio | 2,035,995 | Kernel load image alone |
| Standalone XZ stream | **875,752** | Excludes Kbuild's trailer |
| Kbuild XZ member | 875,756 | XZ stream plus its four-byte length trailer |
| Complete `bzImage` | **905,728** | Total guest boot payload; the only file passed to QEMU |
| Static BusyBox ELF | 300,196 | Ash and the selected shell, file, text, process, network, and XMODEM applets |
| Static Snake ELF | 37,680 | Separate 32-bit i386 executable in the initramfs |
| Static XMODEM test ELF | 13,036 | Host-sent during the upload smoke; not stored in the guest rootfs |
| Lowest passing guest RAM | **6 MiB** | 1–5 MiB failed to reach the prompt; 6–8 MiB passed |

For an apples-to-apples count without the optional game, [elf-486-netdemo-nosnake](elf-486-netdemo-nosnake/) uses the same kernel configuration, BusyBox, networking, XMODEM receiver, and smoke workload, but omits `/bin/snake`. Its raw kernel ELF is **2,343,707 bytes**, XZ stream **872,500 bytes**, embedded cpio **307,712 bytes**, and complete boot payload **901,632 bytes**. The Snake-enabled image is **905,728 bytes**. Thus the game occupies 37,680 raw ELF bytes and its entry in the cpio, while its measured contribution to the complete compressed boot image is **4,096 bytes**. Both profiles pass from a clean boot at 6 MiB RAM. Use the no-Snake size for a terminal/network system count and the Snake-enabled size when showing the runnable app.

Rebuild the no-Snake size variant with `bash scripts/build-stream-cut.sh elf-486-netdemo-nosnake`. Its image, full-demo transcript, RAM sweep, configs, and checksums are stored in that profile directory.

This is **547,328 bytes above** the 350 KiB stretch target and **142,848 bytes below** 1 MiB. The image includes printk for `dmesg`, POSIX timers for bounded `wget`, and Intel vendor identification for a clean QEMU boot. `PRINTK` disables the earlier X86 tiny-text/dcache decoder cut. Compared with the preceding 836,096-byte network draft, this adds **69,632 bytes** and includes the advertised `dmesg`, wget timeout, and Intel identification features. The Intel identification change added 4,096 bytes. The builder explicitly does not claim the text-cut assertions for this printk-enabled profile.

The clean-boot [serial transcript](elf-486-netdemo/full-demo-serial.txt) shows the required pipeline printing `6`, a Snake run ending at score 3, the DHCP lease `10.0.2.15`, the local HTTP report, and a public `example.com` HTTP fetch searched with `grep` and counted with `wc`. The [XMODEM transcript](elf-486-netdemo/xmodem-serial.txt) shows a clean guest receiving a 13,036-byte ELF and executing it successfully. The [RAM sweep](elf-486-netdemo/ram-full-demo.tsv) passes from 6 through 8 MiB. The public fetch and serial ELF upload also passed at 6 MiB. The profile uses QEMU user networking and an emulated NE2000 PCI adapter; it requires no virtual disk or downloaded guest image.

Boot from the project root with:

~~~sh
qemu-system-i386 -machine pc,accel=tcg -cpu 486 -m 6M -nodefaults -nic user,model=ne2k_pci -display none -serial mon:stdio -no-reboot -kernel experiments/kernel-elf/elf-486-netdemo/bzImage -append 'console=ttyS0,115200 rdinit=/init quiet'
~~~

Use the [record-showcase.cmd](../../dist/demo-video/record-showcase.cmd) launcher on Windows to capture the no-Snake external-games demo with FFmpeg.

## Previous 486 profile

The starting image for the text cuts was [elf-486-noearlycon/bzImage](elf-486-noearlycon/bzImage), **393,728 bytes (384.5 KiB)**. It contains the kernel and initramfs. A clean QEMU boot passes at **3 MiB RAM**; 1 and 2 MiB fail to reach the prompt. The tested RAM floor and stored sweep are separate from the image size.

| Component | Exact bytes | Meaning |
|---|---:|---|
| Raw kernel ELF | **815,323** | Includes the initramfs cpio exactly once |
| Embedded cpio | 112,640 | Inside the raw kernel ELF; do not add it again |
| Raw kernel ELF less cpio | **702,683** | Kernel load image alone |
| Standalone XZ stream | **357,136** | Compressed inner kernel stream |
| Kbuild XZ member | 357,140 | XZ stream plus its four-byte length trailer |
| Complete bzImage | **393,728** | The only guest boot payload |

The 350 KiB stretch target is 358,400 bytes. The complete image is **35,328 bytes above it**. The compressed stream by itself is 1,264 bytes below 350 KiB, but the setup code, decompressor, and boot-image framing bring the complete payload to 393,728 bytes. The kernel image embeds its root filesystem once.

The checked-in [profile directory](elf-486-noearlycon/) includes the boot image, raw kernel ELF, standalone XZ, resolved config, config fragment, syscall allowlist, section accounting, size JSON, serial transcript, RAM sweep, validation notes, and checksums.

## What changed in the latest cut

The previous 486 profile retained serial early-console support even though this boot command does not request `earlycon=`. The new patch removes the 8250 console's Kconfig dependency on that helper and explicitly disables the hidden option. It keeps `SERIAL_8250_CONSOLE`, the ttyS0 UART, and ordinary interactive serial I/O. The exact demo still passes from a new QEMU process.

| Profile / additional change | Raw kernel ELF | ELF less cpio | XZ stream | bzImage | Result |
|---|---:|---:|---:|---:|---|
| [elf-indexed](elf-indexed/sizes.json): prior general i686 cut | 934,110 | 821,470 | 409,752 | 442,880 | Passed on Pentium III, 4 MiB |
| [elf-486](elf-486/sizes.json): fixed 486, 28 syscall handlers | 825,219 | 712,579 | 358,764 | 393,728 | Passed on 486, 4 MiB |
| [elf-486-norwx](elf-486-norwx/sizes.json): disable strict kernel RWX | 825,115 | 712,475 | 358,616 | 393,728 | −104 raw bytes, −148 XZ bytes |
| [elf-486-min](elf-486-min/sizes.json): retain only the 19 handlers used by the smoke session | 825,115 | 712,475 | 357,776 | 393,728 | Raw ELF unchanged; XZ −840 bytes |
| [elf-486-noearlycon](elf-486-noearlycon/sizes.json): drop unused early-console support | **815,323** | **702,683** | **357,136** | **393,728** | **−9,792 raw bytes and −640 XZ bytes** from the 19-handler `elf-486-min` profile |

The last raw-ELF reduction removes **9,792 bytes**. Against the immediately preceding 19-handler profile the re-searched XZ stream saves 640 bytes. The bzImage stays at the same 393,728-byte layout boundary, so the raw and XZ improvements do not change the file size passed to QEMU yet.

A 100-encoding lossless XZ search was rerun on the new ELF. Its winner is archived under [xz-search-486-noearlycon](xz-search-486-noearlycon/); the exact recipe is [xz-486-noearlycon.args](xz-486-noearlycon.args). The selected stream is byte-for-byte identical to the checked-in `kernel.elf.xz`.

### Raw ELF area accounting

The cpio row is already part of `.init.data` in the loaded image and is shown separately only to make its size visible. It is counted once in the total.

| File-backed area | Bytes |
|---|---:|
| `.text` | 470,936 |
| `.rodata` | 46,296 |
| `__param` | 400 |
| `__ex_table` | 3,048 |
| ELF notes | 124 |
| `.data` | 78,432 |
| `.vvar` | 4,096 |
| `.init.text` | 52,988 |
| `.altinstr_aux` | 1,962 |
| `.init.data` excluding cpio | 26,460 |
| Embedded cpio | 112,640 |
| `.altinstructions` | 5,220 |
| `.altinstr_replacement` | 1,623 |
| ELF headers and file gaps | 11,098 |
| **Raw kernel ELF total** | **815,323** |

Memory-only areas do not add file bytes: `.bss` is 57,344 bytes and the early page-table `.brk` reservation is 1,138,688 bytes. The full breakdown is in [sections.tsv](elf-486-noearlycon/sections.tsv).

Two additional kernel cuts were measured and boot-tested but did not improve the artifact size. Relative to `elf-486-min`, the separate strict-RWX build with ELF core-dump support disabled removed 4,096 bytes from `.data`, while linker gaps grew by 3,988 bytes; the resulting raw ELF was 104 bytes larger and the XZ stream 220 bytes larger. The separate strict-RWX build with 16-byte alignment disabled also passed but made the raw ELF 72 bytes and XZ 40 bytes larger. Their reproducible profiles are [elf-486-nocore](elf-486-nocore/sizes.json) and [elf-486-noalign](elf-486-noalign/sizes.json).

## Demo and one-command boot

From the project root in Linux or WSL, start the checked-in image with:

~~~sh
qemu-system-i386 -machine pc,accel=tcg -cpu 486 -m 3M -nodefaults -nic none -display none -monitor none -serial mon:stdio -no-reboot -kernel experiments/kernel-elf/elf-486-noearlycon/bzImage -append 'console=ttyS0,115200 rdinit=/bin/sh quiet'
~~~

At the shell prompt, enter the two required lines. The second command runs the shipped `cat` and `wc` applets through a real shell pipe, and prints `6`:

~~~console
/ # echo hello > /demo.txt
/ # cat /demo.txt | wc -c
6
~~~

BusyBox `hush` provides the interactive shell and `echo` builtin. `cat` and `wc` are external applets from the same statically linked BusyBox image. Redirection writes into the writable in-memory root. Each boot starts with a fresh file system. The guest needs no disk, network interface, or post-boot download.

## Rebuild and verify

The reproducible build command unpacks pinned Linux sources, applies the checked-in kernel patches and config fragments, rebuilds the embedded initramfs, compiles the image, and runs the serial smoke test:

~~~sh
bash scripts/build-stream-cut.sh elf-486-noearlycon
~~~

The source pins Linux **6.1.192** and BusyBox **1.38.0**. The build verifies the Linux tarball SHA-256 (`1e88e317e20dbc79a2cb9e3d9667e908b262d12e76eb66eed894c5460eb87fca`), BusyBox tarball SHA-256 (`34f9ea6ff8636f2c9241153b9114eefa9e65674a45318ae1ef95bb5f31c53bb2`), and cpio SHA-256 (`f5167af670d3fecb0703524e97aa9b5a283c754b12856f78f012d867c054857e`). Other host inputs and versions are recorded in [validation.txt](elf-486-noearlycon/validation.txt). A cross compiler and the source downloads are host-side build requirements; the guest itself boots offline.

To repeat the clean boot test and RAM sweep:

~~~sh
python3 scripts/smoke.py experiments/kernel-elf/elf-486-noearlycon --ram 3 --cpu 486
python3 scripts/ram-sweep.py experiments/kernel-elf/elf-486-noearlycon --max 6 --jobs 1 --timeout 12 --cpu 486
(cd experiments/kernel-elf/elf-486-noearlycon && sha256sum -c SHA256SUMS)
~~~

The smoke test waits for the serial prompt, sends the literal redirection command and the literal pipeline, checks that the pipe result is exactly `6`, and reads the file back as `hello`. It launches a fresh QEMU guest for each test. The stored [RAM sweep](elf-486-noearlycon/ram.tsv) passes at 3–6 MiB and fails at 1–2 MiB.

## Target-specific tradeoffs

The noearlycon profile also restored strict kernel RWX relative to elf-486-min; the 9,792-byte difference combines both changes.

This is a deliberately specialized single-vCPU QEMU `-cpu 486` workbench. It is not a general-purpose kernel configuration. The profile omits the AP trampoline and early serial diagnostics, has no Intel CPU vendor support, retains strict kernel RWX, and retains only 19 i386 syscall handlers; unlisted syscall numbers return `ENOSYS`. These choices preserve the measured shell demo on the stated QEMU machine. The regular 8250 serial console, initramfs loader, ELF executable loader, memory management, ramfs, process creation, shell, `cat`, `wc`, redirection, and pipes remain enabled. No serial ELF upload or execution loader is included.

The prior build history is preserved in [elf-indexed](elf-indexed/), [elf-gc](elf-gc/), and the earlier [perf and XZ report](../stream-cut/README.md). The initial working baseline remains under `images/baseline/`.
