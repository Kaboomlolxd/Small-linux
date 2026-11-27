# Tiny Serial Linux

Tiny Serial Linux is a disposable Linux workbench with reproducible boot images. The smallest profile boots to a serial shell in **328.5 KiB** and demonstrates real files, redirection, and pipes. The x86-64 UEFI edition adds a tabbed desktop, and its **1.84 MiB** compressed USB download includes six demo apps stored alongside the boot file.

## What you can use it for

- **Teach Linux internals.** Boot the smallest profile in QEMU and follow the path from the kernel and initramfs to an interactive shell. Run the file and pipeline demo, then rebuild with a config change and compare the exact sizes. [Boot the smallest profile](#boot-the-350-kib-profile) · [Build from source](#build-from-source)
- **Test small static Linux programs.** Start a fresh guest, transfer a trusted executable, and run it from RAM. The connected serial profiles support XMODEM upload, and the x86-64 USB app profile can import executables from a FAT USB stick. [Connected workbench](#boot-the-connected-workbench) · [USB app import](#load-separate-apps-from-usb)
- **Build a single-purpose VM.** Use a profile as a starting point for a guest that boots into one program, such as a serial diagnostic or a test fixture. The RAM filesystem gives each boot a clean starting state.

The release profiles are tested on specific virtual hardware. The UEFI edition has passed VM testing with Intel and AMD CPU models and with a Core Ultra 7 through KVM. A general USB rescue system would need physical boot testing and broader storage and filesystem support. [UEFI test details](#x86-64-uefi-ram-desktop)

The separate **x86-64 cache lab** exercises working sets that span L1, L2, L3, and main memory. The **1.62 MiB** compressed USB image boots Linux and measures randomized and sequential reads, huge pages, and locked memory. The lab uses RAM. Its documentation includes a plan for a separate firmware experiment before DRAM initialization. [Download the cache lab](images/uefi-cache-lab/tiny-linux-uefi.img.gz) · [Measurements and plan](docs/cache-lab.md)

The **401,920-byte i386 cache lab** adds the same working set sweeps, affinity, and memory locking to the offline BusyBox serial profile. It uses 4 KiB pages and keeps the usual shell and file commands. [Download the compact image](experiments/kernel-elf/elf-486-cache-lab/bzImage) · [Run the compact lab](docs/cache-lab.md#compact-i386-build)

## Choose a profile

Each 32-bit QEMU profile is a separate, pinned build output under `experiments/kernel-elf/`. Size is the exact complete `bzImage` passed to QEMU, including its embedded initramfs. “Connected” means QEMU user networking with an emulated NE2000 PCI card.

| Profile | Boot payload | Network / Snake | RAM floor | Build |
|---|---:|---|---:|---|
| [Tiny offline shell](experiments/kernel-elf/elf-486-tinyuserspace/) | **336,384 B** (328.5 KiB) | No / No | 3 MiB | `bash scripts/build-stream-cut.sh elf-486-tinyuserspace` |
| [Offline command demo](experiments/kernel-elf/elf-486-bbdemo/) | **397,824 B** (388.5 KiB) | No / ELF app | 3 MiB | `bash scripts/build-stream-cut.sh elf-486-bbdemo` |
| [Connected, no Snake](experiments/kernel-elf/elf-486-netdemo-nosnake/) | **901,632 B** (880.5 KiB) | Yes / No | 6 MiB | `bash scripts/build-stream-cut.sh elf-486-netdemo-nosnake` |
| [Connected with Snake](experiments/kernel-elf/elf-486-netdemo/) | **905,728 B** (884.5 KiB) | Yes / Yes | 6 MiB | `bash scripts/build-stream-cut.sh elf-486-netdemo` |
| [Full connected workbench](experiments/kernel-elf/elf-486-full/) | **942,592 B** (920.5 KiB) | Yes / Yes | 6 MiB | `bash scripts/build-stream-cut.sh elf-486-full` |
| [VGA pixel showcase](experiments/kernel-elf/elf-486-full-vga/) | **950,784 B** (928.5 KiB) | Yes / No | 6 MiB | `bash scripts/build-stream-cut.sh elf-486-full-vga` |
| [Tabbed VGA desktop](experiments/kernel-elf/elf-486-tiny-desktop/) | **1,036,800 B** (1012.5 KiB) | Yes / Apps on demand | 6 MiB | `bash scripts/build-stream-cut.sh elf-486-tiny-desktop` |

These releases form four steps: the **336,384-byte** tiny shell, the **397,824-byte** offline BusyBox command set, the **900–951 KiB** terminal workbenches, and a **1,036,800-byte** tabbed VGA desktop. Each image is self-contained and RAM-only; the desktop's four terminal games are downloaded on demand and aren't counted in its boot payload. The full profile passes its clean-boot demo and serial upload at 6 MiB RAM. See the [profile measurements and notes](experiments/kernel-elf/README.md#profile-catalog).

The 900–951 KiB tier is still a terminal system: the default options are the 901,632-byte no-Snake network profile, the 905,728-byte Snake profile, or the 942,592-byte fuller command set. The 950,784-byte VGA showcase is an optional QEMU graphics experiment. The desktop is a separate text-mode tab interface using Linux's VGA console; it is not X11 or Wayland and has no mouse-driven window manager.

The 486 profiles target QEMU's legacy PC devices. The [x86-64 UEFI desktop](#x86-64-uefi-ram-desktop) is a separate build for USB boot on a modern PC.

The smallest offline image is [336,384 bytes](experiments/kernel-elf/elf-486-tinyuserspace/bzImage) (328.5 KiB). It reaches a serial shell at 3 MiB RAM and passes the required real redirection and pipe demo. This remains the 350 KiB stretch-goal build.

For an everyday terminal demo, the [connected BusyBox Ash workbench](experiments/kernel-elf/elf-486-netdemo/) is **905,728 bytes** (884.5 KiB), passes the full demo at **6 MiB RAM**, and stays below 1 MiB. It includes filesystem and text commands, process and memory inspection, `dmesg`, DHCP, HTTP download, XMODEM serial upload, and a separately compiled static i386 Snake program. It obtains a public web page over HTTP and searches the downloaded file with `grep`.

For a kernel-plus-terminal count that excludes Snake, use the matching [no-Snake image](experiments/kernel-elf/elf-486-netdemo-nosnake/): **901,632 bytes**. The Snake ELF is 37,680 bytes as a standalone file, but because it is inside the compressed initramfs, removing it reduces the full `bzImage` by **4,096 bytes**. Both variants include XMODEM upload and pass the same shell, filesystem, DHCP, HTTP, and uploaded-program demos at 6 MiB RAM.

The [offline command-rich BusyBox profile](experiments/kernel-elf/elf-486-bbdemo/bzImage) is 397,824 bytes and runs a shipped ELF program at 3 MiB RAM. The offline Ash profile is 504,320 bytes (492.5 KiB). The connected profile adds the network stack, NE2000 driver, DHCP and HTTP commands, kernel logging, and POSIX timers. See the [kernel profile report](experiments/kernel-elf/README.md) and [userspace comparison](experiments/minimal-userspace/README.md) for measured tradeoffs, including why this build uses Ash rather than a separate Dash executable.

The [kernel cut report](experiments/kernel-elf/text-cuts/README.md) records reductions to kernel `.text` and x86 setup code. In the BusyBox profile the raw kernel ELF is 780,316 bytes, including one 113,152-byte initramfs, and compresses to a 342,376-byte XZ stream inside its 373,248-byte image. The tiny userspace profile's raw ELF is 702,492 bytes with a 34,816-byte cpio and a 306,416-byte XZ stream. Each [measured profile](experiments/kernel-elf/) includes its image, configuration, checksums and clean-boot transcripts.

Further cuts reduced the ELF loader, dropped unused BIOS video setup, and saved another **4,096 bytes** from the complete image. The report lists all trial measurements, including cuts that did not reduce the boot payload.

The [boot image size audit](docs/size-audit.md) breaks down the tagged release and ranks the next experiments. It also includes a verified **586,240-byte** comparison image using the same kernel and userspace with different XZ framing.

The [subsequent perf and XZ experiment](experiments/stream-cut/README.md) reached **520,704 bytes (508.5 KiB)** and passed the serial demo at **4 MiB RAM**. Its report links the boot image and standalone XZ stream and measures compression changes separately from omitted kernel features.

The [earlier kernel ELF cuts](experiments/kernel-elf/README.md) reached 393,728 bytes before the latest changes to the decoder, serial driver, floating-point paths, RAM-only write throttling and CPU mitigation initialization.

## Optional serial games

The full profile also has a measured find applet. It adds no bytes to the 942,592-byte image at the current compression/layout boundary and is covered by the clean-boot test. The [record-ready external-games profile](experiments/kernel-elf/elf-486-full-nosnake-showcase/) is 938,496 bytes and has no Snake or game ELFs bundled. Its showcase downloads Snake, Matrix rain, 2048, and an ASCII donut over HTTP, runs them from RAM, then uploads and executes a test ELF over XMODEM. Build the separate host-side programs with bash scripts/build-serial-games.sh. See the [serial games guide](experiments/minimal-userspace/games/README.md).

The [full edited showcase](dist/demo-video/tiny-linux-showcase.mp4) is a 147.8-second, 1280×928 video: BusyBox shell and file utilities, DHCP and HTTP, Snake, Matrix rain, 2048, the ASCII donut, and serial ELF upload, followed by the actual QEMU VGA plasma and pixel Pong from the screen recording. It has a short title card and a transition label before VGA. The opening shell pipeline example is trimmed out. The source VGA recording is `C:\Users\Kaboom\Videos\Screen Recordings\Screen Recording 2026-11-26 163938.mp4`.

## VGA pixel showcase

The [VGA profile](experiments/kernel-elf/elf-486-full-vga/) measures **950,784 bytes** (928.5 KiB) and passes its clean-boot test at **6 MiB RAM**. It adds a 29,792-byte static i386 executable to the full workbench initramfs. `/bin/vgaretro plasma` draws a 320x200, 256-color plasma directly through standard VGA mode 13h; `/bin/vgaretro pong --demo` draws pixel Pong. The smoke test explicitly enables `-vga std` because `-nodefaults` suppresses the default VGA device.

The test confirmed the four-apple Snake route and wall crash, both pixel programs, the shell workflow, downloaded terminal games, and serial ELF upload. The guest has no virtual disk. The profile's RAM sweep fails at 1–5 MiB and passes at 6–8 MiB. Its smoke test checks the VGA programs through completion markers; the tabbed desktop profile below provides a GTK-visible VGA window for interactive use.

## Tabbed VGA desktop

The [desktop profile](experiments/kernel-elf/elf-486-tiny-desktop/) boots into a keyboard-operated VGA text screen with Home, Apps, Files, Network, and Terminal tabs. The tabs are full-screen panels on Linux's virtual console, not overlapping graphical windows. Plasma and Pong draw pixels on the same VGA adapter; Snake, Matrix rain, 2048, and the ASCII donut are separate static i386 programs fetched from a host-side HTTP helper into `/apps` in RAM. Nothing is saved to a virtual disk, and downloads disappear at shutdown.

Build and launch it from Fedora WSL with QEMU's GTK display backend:

```sh
bash scripts/build-stream-cut.sh elf-486-tiny-desktop
python3 scripts/launch-desktop.py
```

The launcher serves the separate files in `dist/desktop-apps`, then opens one QEMU VGA window with the emulated NE2000 network adapter. From Home, press **2** for Apps and **D** to download the four games; press **1–6** to run an app and any key to return. **1–5** switch tabs from Home, and **X** powers off. The host-built demo programs are outside the image; their combined size is 147,216 bytes.

The desktop image is **1,036,800 bytes**, with a **1,001,444-byte XZ stream** inside the kernel. Its embedded initramfs is counted once. It passed the complete clean-boot check at **6 MiB RAM**; 4 and 5 MiB did not reach the desktop. The build smoke test uses a headless VGA device and QMP key input, so it can run without opening a window. The [captured Apps screen](experiments/kernel-elf/elf-486-tiny-desktop/desktop-preview.png) shows the downloaded apps in the live guest.

## x86-64 UEFI RAM desktop

[Download the base USB image](images/uefi-desktop/tiny-linux-uefi.img.gz) or [download the USB image with all six demo apps](images/uefi-desktop-usb-apps/tiny-linux-uefi.img.gz). Each profile directory also includes its standalone EFI boot file and checksums.

This desktop targets 64-bit UEFI PCs with a firmware display and a wired USB keyboard. Linux uses the generic x86-64 instruction set and includes Intel and AMD CPU support. The screen uses the framebuffer exposed by UEFI Graphics Output Protocol (GOP). It uses the resolution and output selected by firmware. The Home, Apps, Files, and Terminal tabs share that screen. **T** opens BusyBox Ash, `exit` returns to Home, and **X** powers off. The root filesystem lives in RAM.

On x86-64 Linux or WSL, install the usual kernel build tools (GCC, make, flex, bison, bc, OpenSSL and ELF development headers, curl, xz, Git, and Python 3), plus util-linux, dosfstools, and mtools for USB packaging:

```sh
bash scripts/build-uefi-desktop.sh
bash scripts/pack-uefi-usb.sh
```

The build verifies pinned Linux, BusyBox, and Bootlin musl toolchain archives. It produces `dist/uefi-desktop/EFI/BOOT/BOOTX64.EFI`, which contains the kernel and root filesystem. Put that file at `EFI/BOOT/BOOTX64.EFI` on an existing FAT32 EFI System Partition on a USB stick. Alternatively, extract `dist/uefi-desktop/tiny-linux-uefi.img.gz` and write the resulting image to a spare USB stick using a raw image writer. Raw imaging replaces the selected stick's partitions. Select the stick in the PC's UEFI boot menu. The executable is unsigned and needs a firmware configuration that permits unsigned boot.

For a QEMU check, install QEMU and OVMF. This command boots the USB image through firmware and drives the desktop with an xHCI USB keyboard. The OVMF paths shown are for Fedora.

```sh
python3 scripts/uefi-desktop-smoke.py dist/uefi-desktop/tiny-linux-uefi.img \
  --ovmf-code /usr/share/edk2/ovmf/OVMF_CODE.fd \
  --ovmf-vars /usr/share/edk2/ovmf/OVMF_VARS.fd \
  --log dist/uefi-desktop/serial.log
```

For a visible run, add `--interactive --display gtk` with a QEMU build that includes GTK. The default build uses the USB stick during firmware boot and runs offline afterward.

The base EFI executable is **1,643,520 bytes** (1.57 MiB), including its **1,573,556-byte** XZ stream. The compressed USB download is **1,663,133 bytes** and expands to a 36 MiB disk image. The padding and FAT partition are packaging. The kernel and embedded root filesystem are counted once.

Clean OVMF boots passed with a Nehalem CPU and Bochs display, an EPYC CPU and standard display, and a [Core Ultra 7 258V exposed through KVM](images/uefi-desktop/kvm-core-ultra-smoke.log). The smoke test confirms the firmware framebuffer, USB keyboard, an interactive x86-64 shell, the RAM file and pipeline producing `6`, and power off. The lowest passing memory setting tested for the base image was **72 MiB** in the KVM setup. The launcher defaults to 128 MiB. Physical PC boot is unverified.

### Load separate apps from USB

The USB app profile adds read-only access to FAT USB storage. Build it in a separate work directory, then build the optional x86-64 demo programs and put them in the USB image:

```sh
TINY_UEFI_USB_APPS=1 TINY_UEFI_WORK="$HOME/.cache/tiny-serial/uefi-usb-apps" \
  bash scripts/build-uefi-desktop.sh dist/uefi-desktop-usb-apps
bash scripts/build-uefi-apps.sh
bash scripts/pack-uefi-usb.sh dist/uefi-desktop-usb-apps dist/uefi-apps
```

The resulting USB image holds the EFI executable and a separate `TINYAPPS` directory. In the desktop, press **A**, then **I** to copy the apps into RAM. Select an app by its number. Pong uses **W** and **S** to move and **Q** to quit. Pong and Plasma draw on the UEFI framebuffer and return to the same desktop. The text apps use the Linux console. Import and run only apps you trust since this disposable system runs as root.

The USB app profile's EFI executable is **1,803,264 bytes** (1.72 MiB) and contains a **1,734,604-byte** XZ stream. The six apps total **225,680 bytes** as separate static x86-64 executables. The complete compressed USB download with apps is **1,927,793 bytes** (1.84 MiB). The pixel apps use a 32-bit true-color framebuffer. The [smoke test](images/uefi-desktop-usb-apps/kvm-apps-smoke.log) passed at 128 MiB under KVM, confirmed that all six apps were copied into RAM, and ran [Plasma](images/uefi-desktop-usb-apps/plasma.png) and Pong on the same display. To repeat that check, use the command above with the USB app image path and add `--apps`.

## Run the full terminal demo

The connected image is 905,728 bytes, boots with 6 MiB guest RAM, and includes a real Ash terminal, selected filesystem and text utilities, DHCP and plain HTTP, BusyBox `rx` for XMODEM transfers, and `/bin/snake`. Linux executes static i386 ELF programs, including Snake and a program uploaded over serial. The [XMODEM runner](scripts/xmodem-smoke.py) starts QEMU, transfers a host ELF into guest RAM, marks it executable, and runs it. QEMU exits through its control monitor after the demo. No virtual disk is used; the guest downloads the public HTML page during the network demo.

The previous live QEMU recording has been replaced by the external-games showcase linked above.

## Boot the connected workbench

From the repository root in Linux or WSL with QEMU installed, run:

```sh
qemu-system-i386 -machine pc,accel=tcg -cpu 486 -m 6M -nodefaults -nic user,model=ne2k_pci -display none -serial mon:stdio -no-reboot -kernel experiments/kernel-elf/elf-486-netdemo/bzImage -append 'console=ttyS0,115200 rdinit=/init quiet'
```

The initramfs is embedded in `bzImage`; there is no disk or external initrd. The initial shell is interactive on the serial terminal. Try the required pipeline, then Snake and a public HTTP fetch:

```console
# echo hello > /demo.txt
# cat /demo.txt | wc -c
6
# /bin/snake
# udhcpc -n -q -T 2 -t 3 -i eth0 -s /etc/udhcpc.script
# wget -T 6 -qO /tmp/example.html http://example.com/
# grep -i 'Example Domain' /tmp/example.html
```

In this manually launched QEMU session, press **Ctrl+A**, then **X** to quit. The Windows recorder exits through QMP after the scripted demo.

The QEMU user network gives the guest a DHCP lease through its emulated NE2000 card. For the full clean-boot check, including file operations, `dmesg`, DHCP, the deterministic HTTP fixture, Snake, and a bounded public fetch, run:

```sh
python3 scripts/smoke.py experiments/kernel-elf/elf-486-netdemo --ram 6 --cpu 486 --full-demo --try-internet
```

To transfer and execute any compatible static i386 `ET_EXEC` ELF, run:

```sh
python3 scripts/xmodem-smoke.py experiments/kernel-elf/elf-486-netdemo /path/to/program.elf --ram 6 --cpu 486 --guest-path /tmp/program --live
```

The XMODEM runner starts a clean guest, transfers the file with CRC checks, runs `chmod +x`, then executes the guest path. `--expect 'text'` can require a marker in the program output. `/tmp` lives in RAM and is cleared on reboot.

The **6 MiB** RAM floor is separate from the **905,728-byte** boot payload: 1–5 MiB failed to reach the serial prompt and 6–8 MiB passed the full local network demo. The additional public fetch and XMODEM upload also passed at 6 MiB. The XZ stream is 875,752 bytes, and the embedded cpio is counted once as part of the kernel image.

## Boot the 350 KiB profile

From the project root in a Linux or WSL terminal with `qemu-system-i386` installed, run:

```sh
qemu-system-i386 -machine pc,accel=tcg -cpu 486 -m 3M -nodefaults -nic none -display none -monitor none -serial stdio -no-reboot -kernel experiments/kernel-elf/elf-486-tinyuserspace/bzImage -append 'console=ttyS0,115200 rdinit=/bin/sh quiet'
```

The compact shell prompt appears on the terminal. Type the two commands after the prompt:

```console
# echo hello > /demo.txt
# cat /demo.txt | wc -c
6
```

Press **Ctrl+C** to quit QEMU. The next boot starts with a fresh root filesystem. The command uses TCG software emulation, one guest serial port, no virtual disks and no Ethernet.

Linux starts `/bin/sh` as PID 1. The compact shell implements the interactive command loop, `echo`, output redirection, and one real pipe. It launches the shipped `/bin/cat` and `/bin/wc` as separate processes; both names link to one static multicall ELF. This is a deliberately limited shell: it supports simple whitespace-separated commands, one pipe, and `>` redirection, without quoting, expansion, scripting, or a general utility set. There is no preset demo file or startup script that prints the answer. The normal BusyBox profile remains available in the [serial-only kernel build](experiments/kernel-elf/elf-486-serialsetup/); type the same demo there for a broader hush shell. See the [small rootfs manifest](experiments/minimal-userspace/rootfs.list) and [recorded serial session](experiments/kernel-elf/elf-486-tinyuserspace/serial-3MiB.txt).

## Original releases: size results

The command-rich BusyBox build is a separate measured profile: its [size report](experiments/kernel-elf/elf-486-bbdemo/sizes.json) records an 847,900-byte raw ELF, 367,232-byte XZ stream, and **397,824-byte complete bzImage**, with a separately compiled 13,036-byte ELF app included in the initramfs. Its full serial transcript and 1–3 MiB RAM results are stored with the profile. See the [full demo notes](experiments/kernel-elf/README.md#command-rich-busybox-demo).

Every row passed [the same clean-boot smoke test](scripts/smoke.py). All sizes are bytes. **Total** is the sum of the files actually passed to QEMU. The inner compressed member is already inside the bzImage; it is shown for comparison only. QEMU and its firmware are host prerequisites.

| Build / one change from previous row | Inner compressed member | Bootable bzImage | External initramfs (gzip) | Total | Saved |
|---|---:|---:|---:|---:|---:|
| `baseline`: gzip kernel, static ash, separate initramfs | 664,247 | 700,928 | 79,206 | 780,134 | — |
| `xz`: XZ kernel, same external initramfs | 555,764 | 590,336 | 79,206 | 669,542 | 110,592 |
| `embedded`: put raw cpio inside kernel; drop gzip initrd decoder | 618,700 | 651,776 | embedded | 651,776 | 17,766 |
| `tuned`: Intel CPU only, omit kernel log messages, lower kernel load address | 572,216 | 606,720 | embedded | 606,720 | 45,056 |
| `hush`: replace ash with interactive BusyBox hush | 555,732 | 590,336 | embedded | 590,336 | 16,384 |
| `oz`: compile kernel C with GCC `-Oz` | 554,144 | 590,336 | embedded | 590,336 | 0 |
| **`release`**: also compile BusyBox with `-Oz` and link-time optimization | **553,584** | **590,336** | **embedded** | **590,336** | **0** |

Net saving from baseline: **189,798 bytes**. The last three rows tie for the smallest boot file. The release has the smallest inner member and BusyBox ELF. The two final reductions did not cross a bzImage layout alignment boundary. The release's **111,764-byte** stripped BusyBox and **113,152-byte** raw cpio are intermediate sizes; neither is added to the image total. The final cpio shares the kernel's XZ stream, so it has no separate compressed size. Each [image directory](images) contains its resolved configs, measurements and payload SHA-256. The inner-member measurement is the size of Kbuild's `vmlinux.bin.gz` or `vmlinux.bin.xz`, including Kbuild's size trailer where present.

## Original releases: RAM and verification

RAM was swept independently of payload size, using QEMU 10.1.5, machine `pc`, emulated Pentium III, one vCPU and TCG. Each attempted setting started a new VM. In **whole-MiB increments from 1 through 32**, the first pass was **20 MiB for the baseline** and **4 MiB for the release**. The release passed three additional boots at 4 MiB. See the [baseline sweep](evidence/baseline-ram.tsv) and [release sweep](evidence/release-ram.tsv) for all attempts. These are measurements for this machine and workload; they do not establish a sub-MiB threshold.

```sh
(cd images/release && sha256sum -c SHA256SUMS)
python3 scripts/smoke.py --ram 4
python3 scripts/ram-sweep.py images/release --max 32 --jobs 2 --timeout 10
```

The smoke test waits for the prompt, sends each literal command, and requires a line containing exactly `6` between the pipeline's echo and the returning prompt. It then reads back `hello` with `cat`. A timeout, unexpected output, or lost prompt fails the run. The harness terminates QEMU after each run.

## Build from source

The tested host is **x86_64 Fedora 43 on WSL2**. The prebuilt cross compiler requires an x86_64 Linux host with glibc. For the tested Fedora WSL installation, the host tools can be installed with:

```sh
sudo dnf install gcc make flex bison bc binutils perl gawk diffutils findutils coreutils tar gzip xz bzip2 curl-minimal openssl-devel elfutils-libelf-devel git python3 qemu-system-x86-core seabios-bin
```

To rebuild the [350 KiB offline profile](experiments/kernel-elf/elf-486-tinyuserspace/), run `bash scripts/build-stream-cut.sh elf-486-tinyuserspace`. To rebuild the connected Ash, Snake, DHCP, and HTTP workbench, run `bash scripts/build-stream-cut.sh elf-486-netdemo`. For an independent byte comparison of the earlier kernel cuts, follow the [reproduction steps](experiments/kernel-elf/text-cuts/README.md#rebuild-and-check). The commands below rebuild the earlier tagged release.

A first build downloads about 210 MiB. Run these commands from the project root; the build itself needs no root privileges:

```sh
bash scripts/build.sh release
python3 scripts/smoke.py images/release
```

- **Linux [6.1.192](https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-6.1.192.tar.xz):** start from `ARCH=i386 make tinyconfig`, then merge the [common serial/ELF fragment](config/kernel.config) and profile fragments. The release uses one 8250 UART, the in-memory root and the ELF loader. It omits kernel log messages; use the saved baseline for boot diagnostics.
- **BusyBox [1.38.0](https://busybox.net/downloads/busybox-1.38.0.tar.bz2):** start from `allnoconfig`, merge [the baseline fragment](config/busybox.config) and, for hush builds, [the hush fragment](config/hush.config). The shell is intentionally minimal; there is no package manager, persistent storage or network stack.
- **[Bootlin i686 musl stable 2025.08-1](https://toolchains.bootlin.com/downloads/releases/toolchains/x86-i686/tarballs/):** GCC 14.3.0, binutils 2.43.1 and musl 1.2.5. The [build script](scripts/build.sh) pins SHA-256 for both upstream source tarballs and the SDK. It fixes the build timestamp, user, host, version, cpio order, ownership and file times. Linux's own `gen_init_cpio` creates the device nodes without host privileges.

By default the downloads, sources, SDK and object files go under `~/.cache/tiny-serial`; only completed build outputs belong in `images/<profile>/`. For WSL, keep `TINY_CACHE` and `TINY_WORK` on the Linux filesystem using absolute paths without spaces. The project directory itself may contain spaces. Use `TINY_OUT` for an alternative output parent and `JOBS` to limit parallelism. Run one build at a time per work directory.

To check reproducibility against the shipped image, run the following **before** overwriting it, or from a fresh checkout of the release tag:

```sh
bash scripts/reproduce.sh release
```

This reuses only checksum-verified download archives, unpacks fresh source and SDK trees, compiles into a different empty object directory, compares the payload hash, full configs and sizes, and boots the rebuilt artifact. It retains the scratch directory and prints its path. See [build evidence](evidence/reproduction.txt) for the reference run and host tool versions.

## Local releases

The local Git tag **`baseline`** preserves the first working build. **`v0.1.0`** contains the final image, all measured variants, the scripts, and recorded serial evidence. To rebuild any row, pass its profile name to `scripts/build.sh`. For example, boot-test the original diagnostic build with `python3 scripts/smoke.py images/baseline`; its separate initramfs is detected automatically.

Run `bash scripts/package.sh` in the Git checkout to create `dist/tiny-serial-0.1.0.tar.gz` and its checksum from the tagged snapshot. The archive includes the project and its comparison images; its download size is separate from guest payload size. Upstream license notices are under [notices](notices/README.md).
