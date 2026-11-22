# Tiny Serial Linux

**A 384.5 KiB Linux system with a shell, files, and pipes.** The smallest verified complete guest boot payload is **393,728 bytes**: one [32-bit x86 bzImage](experiments/kernel-elf/elf-486-noearlycon/bzImage) with BusyBox and its root filesystem inside. A clean QEMU boot ran the demo at **3 MiB of guest RAM**. The 350 KiB / 358,400-byte stretch goal is missed by **35,328 bytes**.

The current [fixed-QEMU 486 profile](experiments/kernel-elf/README.md#smallest-verified-profile) uses a 357,136-byte standalone XZ stream. The stream itself is 1,264 bytes below 350 KiB; the setup code, decompressor, and boot-image framing add 36,592 bytes. The image includes the initramfs once. The [profile directory](experiments/kernel-elf/elf-486-noearlycon/) contains the boot image, raw ELF, standalone XZ, resolved and fragment configs, size breakdown, RAM sweep, checksums and serial transcript.

The [boot image size audit](docs/size-audit.md) breaks down the tagged release and ranks the next experiments. It also includes a verified **586,240-byte** comparison image using the same kernel and userspace with different XZ framing.

The [subsequent perf and XZ experiment](experiments/stream-cut/README.md) reached **520,704 bytes (508.5 KiB)** and passed the serial demo at **4 MiB RAM**. Its report links the boot image and standalone XZ stream and measures compression changes separately from omitted kernel features.

The follow-up [kernel ELF cuts](experiments/kernel-elf/README.md) first reduced the raw kernel ELF by **180,311 bytes** while retaining the demo. The current CPU-specific cuts bring the raw ELF to **815,323 bytes** and the bzImage to **393,728 bytes**. The report includes the size accounting, tested cuts, reproducible build instructions and remaining tradeoffs.

## Boot it

From the project root in a Linux or WSL terminal with `qemu-system-i386` installed, run:

```sh
qemu-system-i386 -machine pc,accel=tcg -cpu 486 -m 3M -nodefaults -nic none -display none -monitor none -serial mon:stdio -no-reboot -kernel experiments/kernel-elf/elf-486-noearlycon/bzImage -append 'console=ttyS0,115200 rdinit=/bin/sh quiet'
```

The BusyBox prompt appears on the terminal. Type the two commands after the prompt:

```console
/ # echo hello > /demo.txt
/ # cat /demo.txt | wc -c
6
```

Press **Ctrl+A, then X** to quit QEMU. The next boot starts with a fresh root filesystem. The command uses TCG software emulation, one guest serial port, no virtual disks and no Ethernet. QEMU's terminal escape works through a host monitor multiplexed onto stdio.

Linux starts `/bin/sh` as PID 1. In the release this is BusyBox **hush**. Its `echo` builtin writes five letters and a newline through shell redirection into the writable ramfs. For the next command the shell creates a pipe and runs the shipped `/bin/cat` and `/bin/wc` as external commands. Both names link to the same static multicall ELF. BusyBox's standalone-shell, nofork and prefer-applets options are off. There is no preset demo file or startup script that prints the answer. See the [rootfs manifest](config/rootfs.list) and [recorded serial session](evidence/release-4MiB.serial.txt).

## Size results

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

## RAM and verification

RAM was swept independently of payload size, using QEMU 10.1.5, machine `pc`, emulated Pentium III, one vCPU and TCG. Each attempted setting started a new VM. In **whole-MiB increments from 1 through 32**, the first pass was **20 MiB for the baseline** and **4 MiB for the release**. The release passed three additional boots at 4 MiB. The 16 MiB in the example gives the interactive session headroom. See the [baseline sweep](evidence/baseline-ram.tsv) and [release sweep](evidence/release-ram.tsv) for all attempts. These are measurements for this machine and workload; they do not establish a sub-MiB threshold.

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
