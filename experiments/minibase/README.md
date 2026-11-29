# Minibase on the compact Linux profiles

## Load the one-shot ELF without a file

The **263,584-byte (257.4 KiB)** image boots Linux 6.1.192 and maps a **442-byte assembly ELF** into PID 1. The payload prints the kernel identity over COM1 and reboots. It uses `ioperm`, `uname`, and `reboot`. Direct UART writes let the kernel omit its TTY and serial drivers. The direct loader maps a single executable page and a writable stack, so this profile can omit file-based ELF loading and disk-root boot. The VFS still starts with ramfs and retains pathname lookup, page-cache faults, and the virtual-memory allocator. [Direct loader](single-486-direct.c) · [Assembly init](single-init-486.S) · [Syscall list](syscalls-single-486.txt)

```sh
bash scripts/build-stream-cut.sh elf-486-single-init-direct
python3 experiments/minibase/footprint-smoke.py single-init-486 \
  dist/pareto/elf-486-single-init-direct/bzImage --cpu 486 --ram 3
```

The profile guide has the [2,240 KiB QEMU boot command](../kernel-elf/README.md#one-shot-diagnostic). For the one-shot and interactive images' startup ranges and pre-DRAM requirements, see the [Cache-as-RAM guide](../../docs/cache-as-ram.md).

### Allocator and loader comparisons

| Variant | Complete input to QEMU | Lowest passing RAM tested |
|---|---:|---:|
| Linux with cpio initramfs | 283,552 B | 2,304 KiB |
| Linux with the embedded ELF installed as a RAM file and SLOB | 273,632 B | 2,240 KiB |
| Same RAM-file build using SLUB with debug and stats disabled | 276,480 B | 2,368 KiB |
| Linux with direct ELF loading and SLOB | 265,216 B | 2,240 KiB |
| Linux with direct ELF loading and RAM-only root setup | **263,584 B** | **2,240 KiB** |
| Fiwix with the same assembly relinked for its ELF loader | **251,484 B** | 2,496 KiB |

Direct loading saved **8,416 bytes**, and the RAM-root cleanup saved another **1,632 bytes**. SLUB with debug, stats, and per-CPU partial slabs disabled added **2,848 bytes** on Linux 6.1.192. The stock Linux 6.18 profiles use that series' `SLUB_TINY` configuration. Build the RAM-file variant with `bash scripts/build-stream-cut.sh elf-486-single-init-small-kernel`. [Single-file RAM root](single-486-rootfs.c)

Fiwix provides an independent i386 implementation of paging, file lookup, ELF loading, and scheduling. Removing its floppy and ATA paths brought the stripped Multiboot kernel from **214,908 to 190,044 bytes**. With its required **61,440-byte ext2 ramdisk**, the total is **251,484 bytes (245.6 KiB)**. The same assembly payload prints Fiwix's kernel identity over COM1 and reboots. Fiwix needs a writable final ELF segment, so the benchmark relinks the payload with a one-byte data segment and places it at `/sbin/init`. The comparison needs Git, the existing i686 toolchain, QEMU, `mke2fs`, and `debugfs`. [Fiwix source revision](https://github.com/mikaku/Fiwix/tree/134618aa06038c1c23cc7335d59a2ebdbed8dc8c)

```sh
bash experiments/minibase/compare-fiwix.sh
```

## What determines complete boot size

The XZ stream contains the kernel and its embedded userspace, whether it is a cpio archive or a direct ELF. The remaining bytes contain the x86 setup, decompressor, alignment padding, and size trailer. Count the embedded userspace once as part of the boot image.

| Measured build | Raw embedded userspace | Kernel and userspace XZ | Bytes outside XZ | Complete `bzImage` |
|---|---:|---:|---:|---:|
| Linux 6.1 486 one-shot, direct ELF and RAM-only root | 442 B (ELF) | 237,536 B | 26,048 B | **263,584 B** |
| Linux 6.1 lean pipeline, Pareto | 5,120 B | 286,072 B | 26,056 B | **312,128 B** |
| Linux 6.18 Minibase offline workbench, Pareto | 47,616 B | 526,148 B | 25,340 B | **551,488 B** |
| Upstream 6.18, single init | 3,072 B | 586,024 B | 32,984 B | **619,008 B** |
| Upstream 6.18, nolibc tools | 5,120 B | 587,212 B | 35,892 B | **623,104 B** |
| Upstream 6.18, Minibase core with Wi-Fi | 97,280 B | 1,530,624 B | 34,560 B | **1,565,184 B** |

Changing the checked-in TinyBox pipeline from musl to Minibase's direct-syscall runtime cut the complete image from **328.5 KiB** to **316.5 KiB**. Kernel and boot changes brought the same workload down to **304.8 KiB**. On stock Linux 6.18, removing the interactive shell and tools saves **4,096 bytes**. The Wi-Fi profile adds IPv4, cfg80211/mac80211, physical and simulated radio drivers, procfs, and sysfs.

## Smaller boot images with the same workloads

The opt-in Pareto pass builds separate images under `dist/pareto`. It compiles the x86 decompressor with `-Oz`. The 32-bit QEMU profiles also use 32-byte alignment for the decompressor's writable section. The x86-64 UEFI build keeps its PE section alignment.

| Profile | Previous boot bytes | Pareto boot bytes | Saved | Memory and workload verified |
|---|---:|---:|---:|---|
| Lean pipeline, Linux 6.1 | 320,000 | **312,128** | 7,872 | 3 MiB, same redirection and separate `cat` and `wc` processes |
| Minibase `cmd`, Linux 6.1 | 336,384 | **330,944** | 5,440 | 3 MiB, editing and history, adds plain-text `cat` |
| Minibase workbench, Linux 6.1 | 385,536 | **383,904** | 1,632 | 3 MiB, file and process tools, adds `cat` and `delete` |
| Expanded offline BusyBox | 397,824 | **393,280** | 4,544 | 3 MiB, pipeline, grep, file operations and bundled ELF |
| Minibase workbench, Linux 6.18 | 553,472 | **551,488** | 1,984 | 4 MiB, newer kernel with file and process tools, adds `cat` and `delete` |
| Connected BusyBox, no Snake | 901,632 | **898,560** | 3,072 | 6 MiB, DHCP, HTTP and XMODEM ELF execution |
| Full connected BusyBox, no Snake | 938,496 | **937,248** | 1,248 | 6 MiB, adds `sha256sum -c` verified against a downloaded fixture |
| Tabbed VGA desktop | 1,036,800 | **1,031,584** | 5,216 | 6 MiB, downloads four apps and runs 2048, plasma, and Pong |
| x86-64 UEFI desktop | 1,643,520 | **1,635,328** | 8,192 | 72 and 128 MiB OVMF/TCG checks, USB keyboard, firmware framebuffer, shell and poweroff |

The lean pipeline keeps ten i386 syscalls, a fixed serial console, and static ELF support. The kernel drops unused TTY callbacks and the disk-root fallback. Its embedded `/bin/sh` starts automatically with `console=ttyS0,115200`.

Rebuild the Linux 6.1 QEMU 486 profiles with `TINY_PARETO=1 bash scripts/build-stream-cut.sh PROFILE`. The profile names in table order are `elf-486-minibase-lean`, `elf-486-minibase-cmd`, `elf-486-minibase-workbench`, `elf-486-bbdemo`, `elf-486-netdemo-nosnake`, `elf-486-full-nosnake`, and `elf-486-tiny-desktop`, skipping the Linux 6.18 workbench row. For UEFI, run `TINY_PARETO=1 bash scripts/build-uefi-desktop.sh` and `bash scripts/pack-uefi-usb.sh dist/pareto/uefi-desktop`.

## Linux 6.18 offline workbench

The Pareto build has a Minibase shell with line editing and history, file commands, and process inspection. It booted at 4 MiB on QEMU's 486. Build on Linux with the project tools and GCC with 32-bit code generation.

~~~sh
TINY_PARETO=1 bash experiments/minibase/build.sh
python3 experiments/minibase/smoke.py dist/pareto/minibase-6.18/bzImage \
  --extra-tools --ram 4
~~~

Use the upstream footprint profiles when you need an unpatched kernel, Wi-Fi, or the replaceable nolibc one-shot payload.

## Three upstream Linux footprint profiles

These non-Pareto profiles are archived as reproducible references. All three boot directly into their embedded initramfs on unpatched 32-bit Linux 6.18.65. The XZ column encodes the initramfs by itself for comparison. The boot file already carries that filesystem inside the kernel's compressed payload.

| Profile | Raw initramfs | Standalone XZ | Complete boot image | QEMU checks |
|---|---:|---:|---:|---|
| Minibase core | 97,280 B (95.0 KiB) | 40,920 B (40.0 KiB) | 1,565,184 B (1,528.5 KiB) | Shell, service restart, and simulated interface at 8 MiB. WPA2 at 32 MiB with a test access point. |
| nolibc `/init` + two tools | 5,120 B (5.0 KiB) | 2,836 B (2.8 KiB) | 623,104 B (608.5 KiB) | Interactive file, redirection, and pipeline demo at 4 MiB |
| Single nolibc `/init` | 3,072 B (3.0 KiB) | 1,568 B (1.5 KiB) | 619,008 B (604.5 KiB) | Default one-shot task and a separately linked replacement at 4 MiB |

**Minibase core** boots `svchub` as PID 1. It starts `wsupp` as the `wifi` service and runs the interactive `cmd` shell on the serial console. It ships `svcctl`, `wifi`, `dhconf`, `ifcfg`, and `ip4info`. The kernel includes the ath9k PCI driver and two simulated radios. The WPA2 test starts hostapd on the second simulated radio, scans on the first, completes authentication, and checks that the passphrase stays out of the serial transcript. It then stops and starts the service and checks that the PID changed. Physical radio operation and DHCP lease acquisition were outside this test.

**nolibc tools** uses one static C executable for `/init`, `cat`, and `wc -c`. Init offers the existing TinyBox command loop and starts the two commands as separate processes. It supports output redirection and one pipe. Type `exit` to halt the guest.

**Single init** ships one executable and a console device. The default task prints the running kernel identity, reports completion, and halts. To link a different task, create a C file defining `int single_payload(void)` and set `SINGLE_PAYLOAD` to that file when building. Return zero on success. The task runs once directly inside PID 1.

```sh
for profile in core nolibc-tools single-init; do
  bash experiments/minibase/build-footprint.sh "$profile"
  python3 experiments/minibase/footprint-smoke.py "$profile" "dist/footprint/$profile/bzImage"
done

python3 experiments/minibase/make-ap-fixture.py dist/footprint/test-ap.cpio
python3 experiments/minibase/footprint-smoke.py core dist/footprint/core/bzImage \
  --ap-overlay dist/footprint/test-ap.cpio --ram 32
```

The access-point fixture uses hash-checked Alpine x86 packages and is supplied only to QEMU's test boot. It contributes no bytes to the measured core image. To boot a profile manually, use `qemu-system-i386 -cpu qemu32 -m 16M -nographic -kernel dist/footprint/core/bzImage -append 'console=ttyS0,115200 quiet'` and substitute the desired image. For a compatible physical ath9k adapter, pass `mac80211_hwsim.radios=0` to disable the simulated devices, then run `ifcfg INTERFACE up`, `wifi device INTERFACE`, `wifi scan`, and `wifi connect "SSID"`. The DHCP client starts when the link becomes ready.
