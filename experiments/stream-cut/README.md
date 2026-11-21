# Cutting the XZ stream

**Smallest verified image: [520,704 bytes (508.5 KiB)](both-cut/bzImage).** It boots at 4 MiB and runs the same BusyBox hush pipeline. The [XZ stream inside it](both-cut/kernel.elf.xz) is 487,944 bytes. Compared with the previous [single-threaded XZ build](../xz-t1/bzImage), the boot image is 65,536 bytes smaller. It is 162,304 bytes above the 350 KiB target.

## Changes measured separately

| Build | ELF going into XZ | XZ stream | Complete bzImage |
|---|---:|---:|---:|
| Tagged v0.1.0 | 1,297,484 | 553,580 | 590,336 |
| Previous XZ single-thread build | 1,297,484 | 553,572 | 586,240 |
| [Same release ELF, tuned XZ](release-tuned/sizes.json) | 1,297,484 | 552,004 | 586,240 |
| [Perf off, previous single-thread XZ](perf-t1/sizes.json) | 1,115,924 | 489,864 | 524,800 |
| [Perf off, tuned XZ](perf-tuned/sizes.json) | 1,115,924 | 488,436 | 524,800 |
| [Also omit the kernel ELF section table](perf-cut/sizes.json) | 1,114,933 | 488,172 | 524,800 |
| [Also omit the BusyBox ELF section table](both-cut/sizes.json) | **1,114,421** | **487,944** | **520,704** |

Every size is in bytes. Each XZ stream already contains its initramfs. Kbuild adds a four-byte uncompressed-length trailer when embedding the stream; this and all boot-wrapper bytes are included in the bzImage column. Each candidate was booted at 4 MiB and printed `6` on an output line of its own.

**Compression alone:** on the unchanged release ELF, tuning saved 1,568 stream bytes over single-threaded XZ. It saved zero bytes in that bzImage because the wrapper's next section still started on the same page. We compared 40 lossless encodings on that ELF and 40 on the perf-disabled ELF; every trial was decompressed and compared byte for byte. The smallest in both searches used XZ 5.8.1, one thread, CRC32, the x86 branch filter and `--lzma2=preset=9e,dict=2MiB,lc=4,pb=0`. The 2 MiB dictionary can already cover the entire input. Removing the x86 filter cost 24,576 bytes on the release input. Splitting the stream after the kernel's executable text cost 3,868 bytes; neither beat one continuous block. [Release trials](release-xz-trials.tsv) · [Perf-disabled trials](perf-xz-trials.tsv).

**Removing perf:** with identical compressor settings, omitting performance events and their hardware breakpoint support saved **63,708 stream bytes and 61,440 boot bytes**. This is a source patch to Linux 6.1.192 for this particular uniprocessor, 32-bit target. Intel CPU support remains enabled. General `perf_event_open` monitoring and perf-backed ptrace hardware watchpoints are unavailable. We kept the x86 instruction decoder because the kernel's trap, alternative-instruction and exception-handling paths still reference it. See the [patch](x86-optional-perf.patch) and [resolved config](perf.config).

**Omitting unused ELF metadata:** the boot decompressor reads the kernel's program headers; it does not need the section table used by analysis tools. We used the pinned GNU objcopy to omit that table from the kernel ELF fed to XZ and from the BusyBox ELF placed in the cpio. For the kernel, the entry point, complete program-header table and all loadable bytes matched the ordinary stripped version of the same link. For BusyBox the program headers and mapped code/data also matched, apart from the section-table fields in its mapped ELF header. Keep the ordinary ELF files for inspection. BusyBox went from 111,764 to 111,085 bytes, and the cpio from 113,152 to 112,640 bytes. Together the two changes saved 492 stream bytes. The last 228 bytes crossed the wrapper alignment boundary and saved 4,096 boot bytes.

## Can the XZ file itself be cut?

The final stream has **one block, 487,892 bytes of compressed block data, 52 bytes of XZ framing/check/index overhead, and zero stream padding** ([XZ listing](both-cut/xz-layout.tsv)). There is no unused tail to truncate. Cutting off the footer would invalidate the stream. The large gain came from changing what goes into the compressor; tuning and removing non-loadable metadata provided the final increment. The exported `kernel.elf.xz` is a copy of the stream inside the boot image, for inspection; QEMU only needs `bzImage`.

## Try it and reproduce it

From the repository root in WSL or Linux:

```sh
qemu-system-i386 -machine pc,accel=tcg -cpu pentium3 -m 4M -nodefaults -nic none -display none -monitor none -serial mon:stdio -no-reboot -kernel experiments/stream-cut/both-cut/bzImage -append 'console=ttyS0,115200 rdinit=/bin/sh quiet'
```

```console
/ # echo hello > /demo.txt
/ # cat /demo.txt | wc -c
6
```

Use Ctrl+A, then X to quit. The [RAM sweep](both-cut/ram.tsv) started a fresh guest at each whole-MiB setting from 1 through 6. The first pass was 4 MiB; 1–3 MiB timed out. The [recorded serial session](both-cut/serial.txt) also reads the file back.

```sh
xz --list -vv experiments/stream-cut/both-cut/kernel.elf.xz
bash scripts/build-stream-cut.sh both-cut
(cd dist/stream-cut/both-cut && sha256sum -c ../../../experiments/stream-cut/both-cut/SHA256SUMS)
```

The build script uses the pinned release toolchain and builds the reference userspace if needed. It verifies the source archive and userspace hashes, applies the patches in a freshly unpacked tree, builds a fresh kernel, checks the ELF layout and XZ round trip, then runs the QEMU demo. It prints the retained build directory. Modes `release-tuned`, `perf-t1`, `perf-tuned` and `perf-cut` reproduce the intermediate rows. The [clean rebuild](both-cut/rebuild.txt) matched the final image SHA-256:

```text
2bf3a57baa3f15aee535ecca98e8a8dcb80149b0e940bd1146122b9cd05137b8
```

To repeat an encoder comparison, pass an ordinary section-bearing kernel ELF produced by the build to `python3 scripts/xz-search.py /path/to/ordinary.elf /path/to/results`. The script writes the size and arguments of each trial and the smallest stream it found.
