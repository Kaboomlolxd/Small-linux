# Cutting the kernel ELF

This report continues the measured Linux 6.1.192 / BusyBox 1.38.0 serial workbench. The original working build and prior kernel cuts are preserved. Every retained profile is built from pinned inputs. The smallest profile uses an alternate compact userspace; the standard serial profile still boots into BusyBox hush.

## Smallest verified profile

The smallest [verified image](elf-486-tinyuserspace/bzImage) is **336,384 bytes** (328.5 KiB) and passes the demo at 3 MiB. Its kernel uses the same **454,856 bytes of linked `.text`** as the [BusyBox hush image](elf-486-serialsetup/bzImage), which is **373,248 bytes** (364.5 KiB). The userspace change is measured in the [tiny shell report](../minimal-userspace/README.md), and the [kernel cut report](text-cuts/README.md) records both the `.text` findings and the userspace comparison. See the [one-command boot instructions](../../README.md#boot-the-350-kib-profile).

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
