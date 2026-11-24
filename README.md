# Tiny Serial Linux

**A 328.5 KiB Linux system with an interactive shell, files, and pipes.** The smallest verified image is [336,384 bytes](experiments/kernel-elf/elf-486-tinyuserspace/bzImage), runs the exact demo at **3 MiB** of QEMU guest RAM, and is **22,016 bytes below** the 350 KiB (358,400-byte) stretch target. It uses a compact, limited shell and multicall `cat`/`wc` built from [small C sources](experiments/minimal-userspace/README.md).

The full static BusyBox profile remains available at [373,248 bytes](experiments/kernel-elf/elf-486-serialsetup/bzImage), also passing at 3 MiB. The smaller userspace saves **36,864 bytes** from the complete image while leaving kernel `.text` and its configuration unchanged. Compare both profiles and their feature tradeoffs in the [userspace cut report](experiments/minimal-userspace/README.md).

The [kernel cut report](experiments/kernel-elf/text-cuts/README.md) records reductions to kernel `.text` and x86 setup code. In the BusyBox profile the raw kernel ELF is 780,316 bytes, including one 113,152-byte initramfs, and compresses to a 342,376-byte XZ stream inside its 373,248-byte image. The tiny userspace profile's raw ELF is 702,492 bytes with a 34,816-byte cpio and a 306,416-byte XZ stream. Each [measured profile](experiments/kernel-elf/) includes its image, configuration, checksums and clean-boot transcripts.

Further cuts reduced the ELF loader, dropped unused BIOS video setup, and saved another **4,096 bytes** from the complete image. The report lists all trial measurements, including cuts that did not reduce the boot payload.

The [boot image size audit](docs/size-audit.md) breaks down the tagged release and ranks the next experiments. It also includes a verified **586,240-byte** comparison image using the same kernel and userspace with different XZ framing.

The [subsequent perf and XZ experiment](experiments/stream-cut/README.md) reached **520,704 bytes (508.5 KiB)** and passed the serial demo at **4 MiB RAM**. Its report links the boot image and standalone XZ stream and measures compression changes separately from omitted kernel features.

The [earlier kernel ELF cuts](experiments/kernel-elf/README.md) reached 393,728 bytes before the latest changes to the decoder, serial driver, floating-point paths, RAM-only write throttling and CPU mitigation initialization.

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

To rebuild the **current 486 image**, run `bash scripts/build-stream-cut.sh elf-486-x87`; for an independent byte comparison follow the [reproduction steps](experiments/kernel-elf/text-cuts/README.md#rebuild-and-check). The commands below rebuild the earlier tagged release.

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
