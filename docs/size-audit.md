# Where the 590,336 bytes go

**First saving, verified:** selecting single-threaded XZ made the complete image **586,240 bytes (572.5 KiB)**. The kernel ELF, embedded filesystem and BusyBox are byte-identical before compression. The [experimental image](../experiments/xz-t1/bzImage) passed the [serial demo at 4 MiB](../evidence/size-audit-xz-t1.serial.txt). The tagged v0.1.0 image is the reference for every breakdown below.

**First substantial kernel experiment:** make performance monitoring optional on this x86 target. Perf is the largest identifiable feature the shell does not need. **First userspace experiment:** retain BusyBox hush, cat and wc, and compare a small static libc build with integer-only formatted output. There is more space in libc than in the BusyBox code itself.

## 1. The boot file: exact, additive bytes

| Region in v0.1.0 bzImage | Bytes | Role |
|---|---:|---|
| Real-mode x86 setup and boot header | 14,972 | Firmware/setup code, including the boot protocol header |
| Setup padding | 1,412 | Takes setup to 16,384 bytes |
| Protected-mode entry stub | 121 | Enters the decompression stage |
| XZ stream | 553,580 | Compressed Linux ELF **including** the root filesystem |
| Uncompressed-length trailer | 4 | Kbuild appends this to the stream; the compressed member is 553,584 bytes |
| Decompressor and other early boot code | 14,937 | Wrapper's executable text |
| Wrapper read-only data | 685 | Constants and early boot information |
| Alignment gaps between wrapper sections | 4,113 | Mostly page alignment before writable data |
| Wrapper writable data and internal padding | 508 | Excludes the final checksum |
| Image CRC32 | 4 | Last four bytes of the file |
| **Total** | **590,336** | **The XZ stream is 93.77% of the file.** |

**Why eight bytes saved 4,096.** With Fedora's XZ 5.8.1, `xz -T1` produced a 553,572-byte stream instead of 553,580. The wrapper's read-only data ended just 13 bytes past a page boundary in the reference build. The small stream change moved the start of that read-only section back 32 bytes; the following writable section could then start at offset `0x8b000` instead of `0x8c000` within the protected-mode image. This is specific to this layout; another eight bytes will not automatically save a page.

## 2. The Linux ELF: bytes before XZ

The stream expands to a **1,297,484-byte stripped ELF**, not a 1.3 MB boot download. These rows are a second view of the stream; do not add them to the outer table.

| ELF area | File bytes | Contents |
|---|---:|---|
| Normal executable text | 797,312 | Kernel and built-in driver code |
| Init text | 67,432 | Executable code used during boot |
| Read-only data | 87,392 | Tables, strings, constants |
| Writable data | 132,512 | Initialized data and some zero-filled ranges |
| Init data | 178,668 | Includes the **113,152-byte raw cpio** |
| vvar | 4,096 | Page of data for userspace timekeeping |
| Kernel parameters and exception table | 4,156 | `__param` and `__ex_table` |
| x86 alternative instructions, CPU init descriptor and exit text | 10,382 | Instruction patching metadata/code and small linker sections |
| ELF headers, notes, section names and gaps | 15,534 | Includes 15,220 bytes of headers and gaps |
| **Total** | **1,297,484** | |

The kernel's 61,440-byte `.bss` and 1,138,688-byte `.brk` are **zero bytes in the file**: the loader or kernel reserves memory for them. Large symbols here are RAM leads, not image-size leads. Debug information and the kernel symbol table are also absent from the shipped ELF. Init code, on the other hand, **does** cost image bytes even if Linux frees its memory after boot.

## 3. Which kernel subsystems cost space?

The **attributed raw** column partitions the entire ELF using the final linker map. The **XZ delta** answers a different question: how much smaller was the same XZ stream when just this group's bytes were replaced by zeros, at their original offsets? These deltas are measured, but **are neither additive nor guaranteed savings from removing a feature**. Real removal can also change references, instruction offsets, linker alignment and dependencies. The probes themselves are not boot images.

| Subsystem | Attributed raw bytes | XZ delta, bytes | Interpretation for this guest |
|---|---:|---:|---|
| VFS, filesystems and ELF loader | 148,853 | 76,128 | Needed for path lookup, ramfs, redirection, pipes and exec |
| Memory management | 148,830 | 73,976 | Required for process address spaces, allocation and file pages |
| x86 outside perf | 226,262 | 63,112 | CPU setup, entry, faults, paging, real-mode code, instruction tables |
| Libraries outside crypto | 110,419 | 54,000 | Shared machinery, including maple trees, I/O iterators and formatting |
| Initramfs object | 113,156 | 50,940 | The cpio plus its four-byte size field |
| Other kernel core | 97,769 | 46,608 | Includes processes, signals and workqueues |
| TTY and serial | 63,538 | 30,704 | The 8250, serial core and terminal line discipline deliver the prompt |
| Perf: Intel hardware counters | 97,255 | 26,012 | CPU monitoring backends, including models other than Pentium III |
| Perf: generic core | 53,237 | 25,832 | Kernel event management and sampling |
| Device model | 37,920 | 18,116 | Shared registration and driver infrastructure |
| Timekeeping | 35,579 | 16,376 | Clocks, ticks and timers |
| Scheduler | 27,461 | 12,556 | Runs the shell and both sides of the pipe |
| Linker fill, pooled data, ELF metadata and unattributed bytes | 55,721 | 7,752 | Kept separate rather than charged to an arbitrary object |
| Crypto library | 15,489 | 7,404 | Includes the random driver's BLAKE2s implementation and test vectors |
| Perf: common x86 code | 18,350 | 6,468 | x86 performance counter infrastructure |
| IRQ core | 11,661 | 5,424 | Interrupt delivery |
| Kernel init | 22,729 | 5,412 | Startup and initramfs unpacking |
| Other drivers | 10,559 | 4,576 | Remaining built-in drivers outside TTY and device core |
| Security hooks | 2,696 | 1,512 | Small residual core |
| **Total raw** | **1,297,484** | **Do not sum** | |

The [machine-readable audit](../evidence/size-audit.json) includes the file-backed breakdown by individual kernel object. For scale, generic `kernel/events/core.o` accounts for **45,471 raw bytes**, Intel's perf `core.o` for **40,564**, `mm/page_alloc.o` for **17,671**, and `fs/namei.o` for **17,527**. Those are linked contributions; the sizes of the intermediate `.o` files would include data that never ships.

## 4. What is inside userspace?

The 113,152-byte cpio contains one **111,764-byte static ELF**, the applet links and device nodes. The archive bookkeeping, names, links, nodes and padding together account for 1,388 raw bytes; zeroing just those bytes changed the XZ stream by **144 bytes**. Rewriting the archive format is a poor use of time.

| Part of the BusyBox ELF | Raw bytes | XZ delta inside the whole kernel, bytes |
|---|---:|---:|
| musl libc | 75,362 | 34,680 |
| BusyBox code/data after link-time optimization | 24,588 | 13,360 |
| ELF metadata, padding, pooled or unattributed data | 10,780 | 1,004 |
| Startup objects and compiler support | 1,034 | 540 |
| **Total raw** | **111,764** | **Do not sum** |

The `cat_main` and `wc_main` function bodies are just **208 and 711 raw bytes** respectively, excluding shared helpers. The link map shows hush pulling in `printf` and `glob`, and printf pulling in musl's `vfprintf`. Even the integer count in this workload ships beside a general floating-point formatter.

## 5. Where to spend the next build

| Priority | Experiment | Evidence and practical limit |
|---|---|---|
| **1 — take the verified saving** | Select `XZ="xz -T1"` at build time. | **4,096 fewer boot bytes** with identical decompressed contents and a passing 4 MiB demo. |
| **2 — largest optional kernel feature** | On an experimental branch, make x86's selection of `PERF_EVENTS` conditional. Keep Intel CPU support; audit x86 perf call sites and build dependencies. | All perf objects together: **168,842 raw / 58,504 XZ delta**. Linux 6.1.192's `arch/x86/Kconfig` unconditionally selects perf; writing `CONFIG_PERF_EVENTS=n` in a fragment will not do it. With kprobes and uprobes also absent, check whether the x86 instruction decoder falls away: **62,492 bytes** in a joint perf+decoder probe. The experiment costs perf functionality and a maintained kernel patch. |
| **3 — first userspace comparison** | Keep the same BusyBox config and manifest; compare an i686 static libc configured for size and integer-only printf. | musl's `vfprintf` object: **5,968-byte XZ delta**, including **3,216** from its floating-point formatter alone. This narrow change cannot reclaim the entire 34,680-byte libc signal. Check counts, shell diagnostics and supported format strings. |
| **4 — narrow kernel-data target** | Separate BLAKE2s self-tests from the always-built random driver. Preserve the hash and random implementation. | The 8,192-byte vector table alone has a **4,832-byte XZ delta**. `CRYPTO_MANAGER_DISABLE_TESTS` sits under `if CRYPTO`; `CONFIG_CRYPTO=n` in the release, while `lib/crypto/Makefile` still includes the self-test object. A bare fragment setting is insufficient. A targeted change gives up the boot-time algorithm self-check; enabling the whole crypto API just to expose the switch may cost more. |
| **5 — only if shell semantics can change** | Inspect hush pathname expansion before considering a different shell. | musl's direct `glob` and `fnmatch` objects together have a **3,568-byte XZ delta**. Removing expansion would change commands such as `cat *.txt`. Retain the interactive shell, redirection, and two external pipe commands in every comparison. |

**Lower returns.** VFS and MM are the largest compressed groups, but they implement the workload; a big row is not necessarily a removable feature. The release already excludes networking, PCI, block I/O, SMP, ACPI, printk, ftrace, debug info and kallsyms. Shrinking reserved RAM, deleting applet links, or stripping the kernel ELF a second time does little for the boot file. An offline check of ordinary LZMA-9 on the same ELF produced a **578,022-byte** stream, already 24,442 bytes larger than XZ before comparing wrappers.

**Distance to 350 KiB.** Even zeroing **all perf, its decoder objects, and the entire cpio together** changed the reference stream by 113,468 bytes. The resulting stream alone was **440,112 bytes**, above the 358,400-byte target *before* the boot wrapper, and of course it contained no usable shell. This is a scale check, not a mathematical lower bound: reaching 350 KiB on this kernel would require changes beyond these targets. For real savings, compare full bootable files, then run both the clean pipeline and the RAM boundary check.

## Reproduce the measurements

With a matching release object tree, run `python3 scripts/size-audit.py`. The script checks the bzImage, re-creates the kernel's compressed stream byte for byte, and relinks a temporary map with the pinned linker. It verifies that the sorted, relinked ELF matches the original before assigning file ranges to objects. Merged string/constant pools are left unattributed; BSS and discarded input sections are excluded. For BusyBox it uses the saved LTO linker map. See [the audit script](../scripts/size-audit.py) for path overrides.

To build the single-threaded comparison from the same pinned sources, use an empty work directory. Starting fresh matters: the saved Kbuild command records its XZ wrapper script, so just changing the exported compressor variable may reuse the old compressed member.

```sh
trial=$(mktemp -d "$HOME/.cache/tiny-serial/xz-t1.XXXXXXXX")
MAKEFLAGS='XZ=xz\ -T1' TINY_WORK="$trial/work" TINY_OUT="$trial/out" bash scripts/build.sh release
(cd "$trial/out/release" && sha256sum -c "$OLDPWD/experiments/xz-t1/SHA256SUMS")
python3 scripts/smoke.py "$trial/out/release" --ram 4
```

The clean build reproduced the experimental bzImage SHA-256: `a3b2bc778cacdfba534347d80456a1c3b1ca073dcd8d502a88c2e3bf594e3777`. Its 4 MiB result is an observed pass; the full 1–32 MiB sweep in the release README belongs to v0.1.0.
