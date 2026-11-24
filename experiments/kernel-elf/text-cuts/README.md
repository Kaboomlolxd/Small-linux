# Where the next 20 KiB came from

The kernel-only cuts in this report produce the [BusyBox serial profile](../elf-486-serialsetup/bzImage) at **373,248 bytes (364.5 KiB)**. It passes the exact serial demo at 3 MiB QEMU RAM; its sweep fails at 1–2 MiB and passes at 3–6 MiB. Replacing the embedded userspace later produced the smaller [336,384-byte image](../elf-486-tinyuserspace/bzImage), which crosses the 350 KiB stretch goal; that tradeoff is measured in the final section below.

| Build / added change | Linked `.text` | Raw ELF | XZ stream | Complete bzImage | Boot-image reduction this step |
|---|---:|---:|---:|---:|---:|
| [Start: no early console](../elf-486-noearlycon/sizes.json) | 470,936 | 815,323 | 357,136 | 393,728 | — |
| [Decoder users removed](decoder/sizes.json) | 466,408 | 806,939 | 353,196 | 389,632 | 4,096 |
| [Known COM1 config](uart/sizes.json) | 463,560 | 806,939 | 352,136 | 385,536 | 4,096 |
| [486 x87 path](../elf-486-x87/sizes.json) | 457,960 | 793,747 | 346,936 | 381,440 | 4,096 |
| [No RAM-only write throttling](../elf-486-ramfs/sizes.json) | 455,192 | 793,747 | 345,556 | 381,440 | 0 |
| [No modern mitigation selection](../elf-486-nomitigate/sizes.json) | **454,856** | **789,756** | **343,680** | **377,344** | **4,096** |
| [Static ELF plus serial-only setup](../elf-486-serialsetup/sizes.json) | **454,856** | **780,316** | **342,376** | **373,248** | **4,096** |

The cpio is 112,640 bytes embedded exactly once in each raw ELF. The latest XZ member, including Kbuild's four-byte size trailer, is 342,380 bytes. The complete payload remains **14,848 bytes above 358,400**. QEMU RAM is a separate measurement from file size.

The last RAM-throttling row is worth distinguishing from a smaller image: it removes the 1,946-byte `balance_dirty_pages_ratelimited_flags` body and related threshold helpers. Linked `.text` falls by **2,768 bytes** and XZ by **1,380 bytes**, but ELF padding absorbs the file reduction; raw ELF and bzImage remain the same size. Dirty-page marking, page writeback state, and VM reclamation are left in place. The ramfs guest has no block-backed filesystem, and the workload has no persistent writes.

The mitigation-selection row removes its call and its 2,573-byte initializer from `.init.text`; the final `.init.text` falls from 51,244 to 47,738 bytes compared with the x87 profile. `.text` falls another 336 bytes, with some other init metadata also removed. This is limited to the software-emulated `-cpu 486`: QEMU reports x87 but not FXSR, SSE, XSAVE, or recent speculative-execution features. The profile skips modern mitigation selection during boot. It retains strict kernel RWX. This is a specialized offline guest image, not a general x86 security recommendation.

The final XZ search also found a lossless recipe 40 bytes smaller than the prior 486 recipe. It is pinned in [xz-486-nomitigate.args](../xz-486-nomitigate.args); the 100 search trials and winning stream are archived at [xz-search-486-nomitigate](../xz-search-486-nomitigate/). That stream-only gain does not change the rounded bzImage length.

## Earlier cuts carried forward

The instruction decoder was reachable from three places: word-at-a-time pathname loads, fatal kernel GP address diagnostics, and NOP optimization following CPU alternatives. The profile uses the existing byte-at-a-time pathname path, omits the diagnostic address hint, and leaves correct single-byte NOPs in place. CPU alternative patching and relocation remain. Link checks verify there are no `EX_TYPE_ZEROPAD` entries and no decoder symbols.

The serial driver configures the sole QEMU PC UART at I/O port `0x3f8`, IRQ 4, as a 16550A and skips variant and IRQ probing. Normal serial console, receive, transmit, TTY and line discipline remain active.

The x87 cut compiles out branches for FXSR and vector/extended state absent from QEMU's 486 model. Legacy x87 save and restore remain. A separate 8 MiB test injects a temporary test executable and checks that distinct x87 values survive fork and pipe-synchronized task switches; it also exercises a 195-byte filename. The test passed, and its temporary initramfs is not included in any image-size measurement.

## Profile files and verification

The current [profile](../elf-486-serialsetup/) includes the raw kernel ELF, standalone XZ, resolved config, section accounting, function inventory, exact size JSON, RAM sweep, SHA-256 list, and serial transcripts. [Validation notes](../elf-486-serialsetup/validation.txt) record exact hashes and inputs.

Rebuild the current serial-only profile from fresh pinned Linux source and compare the boot file:

~~~sh
bash scripts/build-stream-cut.sh elf-486-serialsetup dist/rebuilt-serialsetup
cmp dist/rebuilt-serialsetup/bzImage experiments/kernel-elf/elf-486-serialsetup/bzImage
python3 scripts/smoke.py dist/rebuilt-serialsetup --ram 3 --cpu 486
python3 scripts/ram-sweep.py dist/rebuilt-serialsetup --max 6 --jobs 2 --timeout 12 --cpu 486
bash scripts/check-486-x87.sh dist/rebuilt-serialsetup  # optional diagnostic
(cd experiments/kernel-elf/elf-486-serialsetup && sha256sum -c SHA256SUMS)
~~~

The mitigation-only predecessor reproduced at bzImage SHA-256 `8e7037872a8f1d8a99a4188f700070b0598a7f86f81e4fc5a7b270d4a0de0f2f`. Two fresh builds of the current serial-only profile also produced the same raw ELF, XZ stream, size report, and bzImage SHA-256 `96d6f5f511dc49892b7b8365532c20aed793f6f3b6ec002e6d1661b418a2932c`. The guest remains a fixed single-vCPU QEMU 486 image with a 19-syscall allowlist.

## Next candidates from the remaining linked code

- `n_tty_receive_buf_standard` is **1,598 bytes** (`0x63e`) and is part of every normal serial input path. Its body handles signal/flagged input, literal-next, input translation, special-character lookup, echo flushing, and driver flushes. A serial-specific minimal line discipline could omit several paths, but merely trimming this function cannot save enough to materially close the 14,848-byte gap. Keep canonical newline handling, visible echo, backspace, and long input working in any trial.
- `copy_process` is **4,478 bytes** (`0x117e`) and is exercised by the real shell pipeline. It copies task state, credentials, namespaces, signal state, memory mappings, and file descriptors. Dropping fork is incompatible with an ordinary shell pipe; a compact purpose-built shell might change the call pattern, but would be a different userspace design and still needs process creation for a real pipe.
- `load_elf_binary` is **2,392 bytes** in the current static `ET_EXEC` profile (`0x958`); it starts the static BusyBox executable and its `cat`/`wc` applets. Removing the remaining ELF loader would mean replacing the shipped userspace format or implementing the shell and commands in the kernel, which changes the project goal.
- The next visible VM functions include `mas_spanning_rebalance` (**1,626 bytes**), `handle_mm_fault` (**1,796 bytes**), and `shrink_node` (**1,893 bytes**). They are reached through executable mappings, fork, allocation, or reclaim. Disabling reclaim may be possible for a tightly bounded RAM-only demo, but it must be tested under the 3 MiB minimum and with shell pipelines; cutting generic mapping machinery risks breaking both ELF loading and `copy_process`.

These are linked function sizes from the final `vmlinux` generated by the pinned build, measured with `nm -S --size-sort`; they are uncompressed function bytes, not projected bzImage savings. Compiler inlining, XZ's repeated-code matches, linker gaps, and the bzImage's 4 KiB size rounding all change the final result. The profile saves the sorted function-size inventory as `function-sizes.tsv` beside the section accounting, so the exact candidate list is retained with the measured image.

### Recommended order for another experiment

1. Inspect the remaining real-mode x86 setup code for QEMU boot-protocol assumptions. Preserve CPU validation, memory-map setup, A20 handling and protected-mode entry; test each removed setup path from a fresh QEMU boot. The setup code is now 7,954 linked bytes after dropping video initialization.
2. Map BusyBox's actual serial TTY ioctl and input use before attempting a line-discipline specialization. Keep canonical input, echo, erase, signals and pipe execution intact; run the demo plus long-line and backspace checks for each candidate.
3. Keep `copy_process` and the remaining `load_elf_binary` code as audit targets, not direct deletion candidates: both are on the required pipeline path. The static ET_EXEC profile reduced the loader from 3,448 to 2,392 linked bytes, while `copy_process` remains 4,478 bytes. A substantially larger saving may require a smaller userspace ABI or a custom shell design.

The lower-risk cuts already tried also show why symbol size is not image savings: removing 2,768 linked `.text` bytes from RAM-only dirty-page throttling saved no bytes from the complete bzImage because ELF layout gaps absorbed it. Each new cut should therefore be kept only when the rebuilt image measurement improves and the clean-boot test still passes.

The strongest remaining possibility for another broad reduction is to specialize terminal input to this serial shell while retaining usable interactive behavior. The kernel still has no drop-in switch that removes canonical TTY support entirely and meets the interactive-shell requirement.

## Large remaining cut: replace the embedded userspace

The main opportunity after the last kernel cuts was not another safe deletion from `.text`, but the static BusyBox ELF embedded in the image. Replacing it with the compact shell and multicall `cat`/`wc` reduced the cpio from **113,152 to 34,816 bytes**. The kernel ELF is now **702,492 bytes**, containing that smaller cpio once; its linked kernel `.text` and configuration are unchanged from the BusyBox serial profile. The XZ stream fell from 342,376 to 306,416 bytes, and the complete image fell by **36,864 bytes**, to **336,384 bytes (328.5 KiB)**. That crosses the 358,400-byte stretch goal by 22,016 bytes.

The alternate userspace is an actual interactive command interpreter. It implements `echo`, `exit`, simple arguments, `>` redirection, and a one-stage pipe, then runs `/bin/cat` and `/bin/wc` as separate external programs. The exact demo passed from fresh boots at both 3 and 4 MiB. Its whole-MiB sweep failed to reach a prompt at 1 and 2 MiB and passed from 3 through 6 MiB; see [ram.tsv](../elf-486-tinyuserspace/ram.tsv). Its restricted shell grammar and the full BusyBox alternative are described in [the userspace report](../../minimal-userspace/README.md).

This comparison makes the trade clear: the 336,384-byte image meets the headline size only with a much smaller command set and shell language. The original pinned BusyBox hush build remains available at 373,248 bytes for a broader usable shell. The [tiny-userspace profile](../elf-486-tinyuserspace/) includes the raw command ELF, cpio, kernel ELF, XZ stream, measurements, configs, checksums and clean-boot transcripts. Rebuild it with `bash scripts/build-stream-cut.sh elf-486-tinyuserspace`.

One attempted kernel cut was to disable `CONFIG_PRINTK`. The pinned serial profile already had that symbol off, so [the candidate](../elf-486-noprintk/sizes.json) was byte-for-byte identical to the 373,248-byte BusyBox image; it did not provide a saving. The linked random generator's BLAKE2s/ChaCha routines were also left intact because they serve the kernel entropy subsystem, rather than representing unused crypto objects.

## Follow-up cuts measured after this profile

Several kernel candidates were tested against the same pinned BusyBox inputs. The cuts through static `ET_EXEC` loading passed the scripted pipeline at 3 and 4 MiB but did not cross a bzImage boundary. Dropping unused BIOS video setup crossed the next boundary and brought the BusyBox image to **373,248 bytes**, the best kernel-only profile before replacing the userspace.

| Candidate | Raw ELF | XZ stream | Complete bzImage | Measured result |
|---|---:|---:|---:|---|
| [Skip boot-time crypto self-tests](../elf-486-nocryptotests/sizes.json) | 788,508 | 343,040 | 377,344 | 1,248 raw bytes and 640 XZ bytes saved; boot file unchanged |
| [Disable dynamic signal frames as well](../elf-486-nosigframe/sizes.json) | 788,428 | 343,076 | 377,344 | No extra saving; the combined stream is 36 bytes larger than the crypto-only trial |
| [Disable DEBUG_KERNEL](../elf-486-nodebugkernel/sizes.json) | 789,756 | 343,680 | 377,344 | Raw ELF unchanged; XZ recipe and bytes match the baseline |
| [Reject dynamic ELF interpreters](../elf-486-staticelf/sizes.json) | 781,564 | 343,008 | 377,344 | Removes 1,056 bytes from `load_elf_binary`; XZ falls 672 bytes |
| [Also reject ET_DYN programs](../elf-486-staticexec/sizes.json) | 781,564 | 342,992 | 377,344 | No additional linked-code reduction; XZ falls 688 bytes from baseline |
| [Also omit ELF core support](../elf-486-static-nocore/sizes.json) | 781,564 | 343,008 | 377,344 | No change; core-dump support was already unreachable with `COREDUMP` off |
| [Remove BIOS video setup](../elf-486-serialsetup/sizes.json) | 780,316 | 342,376 | **373,248** | Removes 4,374 bytes of setup `.text`; complete image falls 4,096 bytes |
| [Also remove EDD setup object](../elf-486-serialsetup-noedd/sizes.json) | 780,316 | 342,376 | 373,248 | No change; EDD code was already unreachable/dead-stripped |

The static-ELF profile is part of the new measured result. The shipped BusyBox is a static `ET_EXEC` image with no `PT_INTERP`, so the fixed 486 build rejects dynamically linked programs and dynamic `ET_DYN` executables. That removes 1,056 linked bytes from `load_elf_binary` (3,448 to 2,392). The ordinary shell, `cat`, `wc`, pipe, redirection, and the separate x87/fork diagnostic all passed. Do not use this specialization for a guest that needs dynamic binaries or static PIE programs.

The larger boot-setup cut removes BIOS video-mode selection and all three video drivers from x86 setup. The guest is launched with QEMU's serial console and no display; the Linux kernel serial driver and TTY are untouched. In the setup ELF, `.text` fell from 12,328 to 7,954 bytes, the flat setup binary fell from 14,940 to 10,060 bytes, and the kernel's XZ member fell by 616 bytes from the static-exec trial. The complete bzImage crossed its next size boundary and fell by 4,096 bytes. QEMU's command-line loader and serial shell both passed, as did the separate fork/x87 diagnostic. This image is specialized for serial-only boot and does not initialize BIOS VGA mode information.

The crypto experiment omits upstream BLAKE2s, ChaCha20-Poly1305, and Curve25519 self-test objects only in the tiny profile and bypasses BLAKE2s' boot-time self-test call. Crypto algorithms remain available; no crypto self-test runs in this profile. It saves 1,248 raw bytes and 640 XZ bytes, but the separate boot image remains at 377,344 bytes. It is a small saving and a reduced boot diagnostic, so it should not be mistaken for a path toward the 350 KiB target by itself.

Disabling `DYNAMIC_SIGFRAME` was attempted after changing the x86 Kconfig select for this profile. The symbol has no direct code references in this Linux release, so the experiment did not remove linked functions. Turning off `DEBUG_KERNEL` likewise changed neither raw ELF nor linked `.text`. These are rejected as size cuts. The [static-exec profile](../elf-486-staticexec/) retains its linked-function inventory and complete validation artifacts for reproducing the strongest new code cut.

These trials reinforce that isolated source savings are compressed heavily and do not reliably change bzImage length. The next promising targets are remaining real-mode setup work such as keyboard/A20 handling where QEMU's boot protocol guarantees can be proven, and serial TTY ioctl paths that BusyBox does not need. Removing the EDD setup object made no change because it was already dead-stripped. The ordinary kernel's fork, executable loading, and VM paths remain central to the required pipeline. Further work must preserve them or replace their userspace design deliberately.
