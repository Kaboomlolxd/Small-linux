# Cutting the kernel ELF

This follow-up holds Linux 6.1.192, BusyBox 1.38.0, the cpio, compiler flags, and XZ recipe fixed while reducing the i386 kernel image. The release and the earlier perf/XZ experiments remain available. Each experiment starts with the same working, serial-bootable profile.

## Smallest verified build

The smallest image in this series is [elf-indexed/bzImage](elf-indexed/bzImage), **442,880 bytes (432.5 KiB)**. Its raw decompressed kernel ELF is [934,110 bytes](elf-indexed/kernel.elf), of which exactly **112,640 bytes** are the embedded cpio. Subtracting that unchanged filesystem, the kernel ELF itself is **821,470 bytes**. Relative to the previous 1,114,421-byte ELF, the ELF shrank **180,311 bytes** overall and the kernel exclusive of the cpio shrank the same amount. The XZ stream is **409,752 bytes** (Kbuild's embedded member has a four-byte length trailer); the complete bzImage is the guest payload and contains that stream once.

The image misses the 350 KiB / 358,400-byte stretch target by **84,480 bytes (82.5 KiB)**. A fresh QEMU boot passed at **4 MiB RAM**. A sweep from 1 through 6 MiB shows 4 MiB as the lowest tested whole-MiB setting that passes; RAM and file size are separate measurements.

Every row passed the serial smoke test at 4 MiB with a newly started QEMU guest. The test sends 'echo hello > /demo.txt' and then 'cat /demo.txt | wc -c', requires the pipe output to be exactly '6', and reads 'hello' back from the file. These are raw on-disk sizes, not sums of intermediate ELF, cpio, and XZ representations.

| Build | Change added | Raw kernel ELF | Raw ELF less cpio | XZ stream | bzImage | Change to bzImage |
|---|---|---:|---:|---:|---:|---:|
| [previous working image](../stream-cut/both-cut/sizes.json) | perf disabled; ELF metadata omitted | 1,114,421 | 1,001,781 | 487,944 | 520,704 | — |
| [elf-gc](elf-gc/sizes.json) | Retain linker tables explicitly, then garbage-collect unused input sections | 966,846 | 854,206 | 415,588 | 451,072 | −69,632 |
| [elf-rounds](elf-rounds/sizes.json) | Share SipHash/HalfSipHash permutations and loop BLAKE2s rounds | 958,654 | 846,014 | 414,536 | 451,072 | 0 |
| [elf-small](elf-small/sizes.json) | Fold BLAKE2s test vectors into one checked digest | 950,494 | 837,854 | 409,736 | 442,880 | −8,192 |
| [elf-indexed](elf-indexed/sizes.json) | Intern repeated x86 instruction-decoder attributes | **934,110** | **821,470** | **409,752** | **442,880** | 0 |

The cumulative raw ELF savings by step are **147,575**, **8,192**, **8,160**, and **16,384 bytes**. Compression and bzImage layout have their own thresholds: the round-sharing cut produced a 1,052-byte smaller XZ stream but no smaller boot image. The final dictionary cut removed 16,384 more raw bytes but made the XZ stream 16 bytes larger, with no further bzImage saving. The first and third changes crossed boot-image layout boundaries.

## What the ELF reduction contains

The [section accounting](sections.tsv) compares loadable file sections before and after linker garbage collection. It confirms that the initramfs bytes are identical and counted once, inside '.init.data'.

| Loadable ELF area | Before | After GC and later cuts | Change |
|---|---:|---:|---:|
| '.text' | 697,136 | 544,784 | −152,352 |
| '.rodata' | 79,072 | 58,584 | −20,488 |
| '.data' | 81,056 | 79,200 | −1,856 |
| '.init.data' excluding cpio | 57,012 | 48,820 | −8,192 |
| '.exit.text' | 85 | 0 | −85 |
| ELF headers and alignment gaps | 14,523 | 17,216 | +2,693 |
| all other file-backed loadable sections | 72,897 | 72,866 | −31 |
| embedded cpio | 112,640 | 112,640 | 0 |
| **Raw kernel ELF** | **1,114,421** | **934,110** | **−180,311** |

The non-file-backed '.bss' shrinks from 61,440 to 57,344 bytes. The '.brk' runtime reservation remains 1,138,688 bytes; neither contributes file contents to the raw ELF size.

The build enables GCC function/data sections and GNU ld section garbage collection only for this measured single-CPU i686 profile. The linker script explicitly retains registration tables that are traversed by address range rather than ordinary relocations: scheduler classes, CPU and APIC driver tables, alternatives, exception metadata, parameters, vvars and the brk reservations. This keeps the kernel's control tables and 1,138,688-byte runtime brk reservation intact while unused code and constants are dropped. 'X86_TINY_GC' is an experimental, opt-in kernel patch; validate it again for any different CPU, config, linker or kernel release.

The BLAKE2s change checks every result against the incremental-update result, compares each split-call result with its one-shot result, then checks a digest over all 256 known answers. The 256 individual answers and the aggregate were cross-checked with Python's independent BLAKE2s implementation. The former 8,192-byte expected-output table becomes 32 bytes. This compresses worse by 32 bytes than simply dropping that table, but retains a boot-time aggregate answer check. A separate diagnostic build marked successful BLAKE2s and SipHash self-tests with 'B' and 'S' on QEMU's debug port; that instrumentation is not in the shipped image.

The instruction decoder remains present and working. The indexed version stores each of 5,624 opcode-table entries as a byte selecting one of 90 attribute values. The checker compares every expanded table entry, all three selector arrays, and their 63 pointers against the original compiled decoder tables. This trades an extra lookup for 16,384 fewer raw bytes; it is appropriate for the tiny boot-workbench target, not a decoder-performance build.

## Where to look next

These are investigation targets, not already-measured savings. Rebuild and boot after changing one at a time.

| Rank | Candidate | Why look there | Cost or constraint |
|---|---|---|---|
| 1 | Dead x86 firmware and kernel-loading paths | The final image still contains the 2.6 KiB 'e820_table_kexec_init' object even though 'CONFIG_KEXEC' is off, plus a 3.5 KiB 'load_elf_binary' implementation. Audit reachability, relocation references and linker-retained tables around E820/kexec first. | 'load_elf_binary' is needed to launch the static BusyBox ELF from initramfs. Removing it breaks boot. E820 state can also support firmware-memory setup independently of the user-facing kexec option. |
| 2 | Remaining x86 decoder tables and consumers | The indexed decoder still includes its shared dictionary, selectors and lookup code after the repeated attribute values were packed. Check whether any in-tree boot path actually calls remaining decode interfaces in this config. | Decoder users include instruction fixups and exception paths. Drop an interface only after proving there are no call sites and the kernel still boots and runs the shell. |
| 3 | Generic syscalls, process management and VFS | The final symbols still include 'copy_process' (4,495 bytes), 'path_openat' (1,695), and '__ia32_sys_ioctl' (1,547). Revisit configuration and syscall reachability around process creation, files and terminal setup. | The pipeline creates a child process, opens '/demo.txt', reads it, and connects pipes. These core paths are exercised by the required demo; broad VFS or process cuts are risky. |
| 4 | Serial TTY and line discipline | 'serial8250_config_port' is 2,226 bytes and 'n_tty_receive_buf_standard' is 1,657 bytes in the final linked symbols. The shell uses both the UART and canonical TTY line discipline. | Retain one working UART, an interactive shell, line editing/input behavior required by the session, and the prompt. |
| 5 | Mitigation and architecture setup | Inspect the remaining Pentium III-compatible setup and mitigation branches using the resolved config and linker map. | Disabling security workarounds requires a precise CPU threat-model choice. Compare boot size and behavior before trading protections. |

For scale, GC removed **152,352 bytes from '.text'** and **20,488 from '.rodata'**, including substantial unreferenced library and kernel feature code. It did not remove all global startup, MM, VFS, scheduler, syscall or interrupt code, because live Linux paths still reach those areas. The existing [boot size audit](../../docs/size-audit.md) describes the larger pre-GC feature groups and remaining constraints.

## Build, boot, and verify

From the project root in Fedora WSL or Linux, run this to freshly unpack pinned Linux and rebuild the final profile:

~~~sh
bash scripts/build-stream-cut.sh elf-indexed
~~~

It verifies the pinned Linux archive and unchanged cpio, applies the four patches cumulatively, checks the GC config, builds with the fixed size compiler and XZ recipe, verifies the decompressed ELF layout and XZ member, and runs the serial smoke test at 4 MiB. The fresh build directory and output sizes are printed. The [resolved config](kernel.config), [four source patches](patches), [build script](../../scripts/build-stream-cut.sh), [smoke test](../../scripts/smoke.py), [section-accounting script](../../scripts/account-kernel-elf.py), and [decoder equivalence check](../../scripts/check-decoder-tables.py) are included.

To boot the checked-in image:

~~~sh
qemu-system-i386 -machine pc,accel=tcg -cpu pentium3 -m 4M -nodefaults -nic none -display none -monitor none -serial mon:stdio -no-reboot -kernel experiments/kernel-elf/elf-indexed/bzImage -append 'console=ttyS0,115200 rdinit=/bin/sh quiet'
~~~

At the prompt, enter the two commands exactly as written above. Press **Ctrl+A, then X** to quit. The image contains its own in-memory filesystem; QEMU needs no disk, network interface or guest downloads.

The clean rebuild's artifact hashes are in [SHA256SUMS](elf-indexed/SHA256SUMS), the serial session is [serial.txt](elf-indexed/serial.txt), and the RAM sweep is [ram.tsv](elf-indexed/ram.tsv). [Validation notes](validation.txt) record the clean rebuild match, tool versions, decoder check, and separate self-test run. The standalone decompressed ELF and XZ stream are provided for analysis; QEMU boots the bzImage. The stream check verifies that the shipped ELF is exactly the XZ stream's decompressed data.
