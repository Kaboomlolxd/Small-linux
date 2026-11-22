# Where the next 16 KiB came from

The current smallest complete image is [elf-486-nomitigate/bzImage](../elf-486-nomitigate/bzImage): **377,344 bytes (368.5 KiB)**. The preceding image was 393,728 bytes. The new image passes the exact serial demo at 3 MiB QEMU RAM; the sweep fails at 1–2 MiB and passes at 3–6 MiB.

| Build / added change | Linked `.text` | Raw ELF | XZ stream | Complete bzImage | Boot-image reduction this step |
|---|---:|---:|---:|---:|---:|
| [Start: no early console](../elf-486-noearlycon/sizes.json) | 470,936 | 815,323 | 357,136 | 393,728 | — |
| [Decoder users removed](decoder/sizes.json) | 466,408 | 806,939 | 353,196 | 389,632 | 4,096 |
| [Known COM1 config](uart/sizes.json) | 463,560 | 806,939 | 352,136 | 385,536 | 4,096 |
| [486 x87 path](../elf-486-x87/sizes.json) | 457,960 | 793,747 | 346,936 | 381,440 | 4,096 |
| [No RAM-only write throttling](../elf-486-ramfs/sizes.json) | 455,192 | 793,747 | 345,556 | 381,440 | 0 |
| [No modern mitigation selection](../elf-486-nomitigate/sizes.json) | **454,856** | **789,756** | **343,680** | **377,344** | **4,096** |

The cpio is 112,640 bytes embedded exactly once in each raw ELF. The final XZ member, including Kbuild's four-byte size trailer, is 343,684 bytes. The complete payload remains **18,944 bytes above 358,400**. QEMU RAM is a separate measurement from file size.

The last RAM-throttling row is worth distinguishing from a smaller image: it removes the 1,946-byte `balance_dirty_pages_ratelimited_flags` body and related threshold helpers. Linked `.text` falls by **2,768 bytes** and XZ by **1,380 bytes**, but ELF padding absorbs the file reduction; raw ELF and bzImage remain the same size. Dirty-page marking, page writeback state, and VM reclamation are left in place. The ramfs guest has no block-backed filesystem, and the workload has no persistent writes.

The mitigation-selection row removes its call and its 2,573-byte initializer from `.init.text`; the final `.init.text` falls from 51,244 to 47,738 bytes compared with the x87 profile. `.text` falls another 336 bytes, with some other init metadata also removed. This is limited to the software-emulated `-cpu 486`: QEMU reports x87 but not FXSR, SSE, XSAVE, or recent speculative-execution features. The profile skips modern mitigation selection during boot. It retains strict kernel RWX. This is a specialized offline guest image, not a general x86 security recommendation.

The final XZ search also found a lossless recipe 40 bytes smaller than the prior 486 recipe. It is pinned in [xz-486-nomitigate.args](../xz-486-nomitigate.args); the 100 search trials and winning stream are archived at [xz-search-486-nomitigate](../xz-search-486-nomitigate/). That stream-only gain does not change the rounded bzImage length.

## Earlier cuts carried forward

The instruction decoder was reachable from three places: word-at-a-time pathname loads, fatal kernel GP address diagnostics, and NOP optimization following CPU alternatives. The profile uses the existing byte-at-a-time pathname path, omits the diagnostic address hint, and leaves correct single-byte NOPs in place. CPU alternative patching and relocation remain. Link checks verify there are no `EX_TYPE_ZEROPAD` entries and no decoder symbols.

The serial driver configures the sole QEMU PC UART at I/O port `0x3f8`, IRQ 4, as a 16550A and skips variant and IRQ probing. Normal serial console, receive, transmit, TTY and line discipline remain active.

The x87 cut compiles out branches for FXSR and vector/extended state absent from QEMU's 486 model. Legacy x87 save and restore remain. A separate 8 MiB test injects a temporary test executable and checks that distinct x87 values survive fork and pipe-synchronized task switches; it also exercises a 195-byte filename. The test passed, and its temporary initramfs is not included in any image-size measurement.

## Profile files and verification

The final [profile](../elf-486-nomitigate/) includes the raw kernel ELF, standalone XZ, resolved config, section accounting, exact size JSON, RAM sweep, SHA-256 list, and 3/4 MiB serial transcripts. [Validation notes](../elf-486-nomitigate/validation.txt) record exact hashes and inputs.

Rebuild from fresh pinned Linux source and compare the boot file:

~~~sh
bash scripts/build-stream-cut.sh elf-486-nomitigate dist/rebuilt-nomitigate
cmp dist/rebuilt-nomitigate/bzImage experiments/kernel-elf/elf-486-nomitigate/bzImage
python3 scripts/smoke.py dist/rebuilt-nomitigate --ram 3 --cpu 486
python3 scripts/ram-sweep.py dist/rebuilt-nomitigate --max 6 --jobs 2 --timeout 12 --cpu 486
bash scripts/check-486-x87.sh dist/rebuilt-nomitigate  # optional diagnostic
(cd experiments/kernel-elf/elf-486-nomitigate && sha256sum -c SHA256SUMS)
~~~

Two fresh source builds produced the same raw ELF, XZ stream, sizes, resolved config, and bzImage SHA-256: `8e7037872a8f1d8a99a4188f700070b0598a7f86f81e4fc5a7b270d4a0de0f2f`. The guest remains a fixed single-vCPU QEMU 486 image with a 19-syscall allowlist.

## Next candidates from the remaining linked code

- `n_tty_receive_buf_standard` is **1,598 bytes** (`0x63e`) and is part of every normal serial input path. Its body handles signal/flagged input, literal-next, input translation, special-character lookup, echo flushing, and driver flushes. A serial-specific minimal line discipline could omit several paths, but merely trimming this function cannot save enough to materially close the 18,944-byte gap. Keep canonical newline handling, visible echo, backspace, and long input working in any trial.
- `copy_process` is **4,478 bytes** (`0x117e`) and is exercised by the real shell pipeline. It copies task state, credentials, namespaces, signal state, memory mappings, and file descriptors. Dropping fork is incompatible with an ordinary shell pipe; a compact purpose-built shell might change the call pattern, but would be a different userspace design and still needs process creation for a real pipe.
- `load_elf_binary` is **3,448 bytes** (`0xd78`) and starts the static BusyBox executable and its `cat`/`wc` applets. Removing ELF loading would mean replacing the shipped userspace format or implementing the shell and commands in the kernel, which changes the project goal.
- The next visible VM functions include `mas_spanning_rebalance` (**1,626 bytes**), `handle_mm_fault` (**1,796 bytes**), and `shrink_node` (**1,893 bytes**). They are reached through executable mappings, fork, allocation, or reclaim. Disabling reclaim may be possible for a tightly bounded RAM-only demo, but it must be tested under the 3 MiB minimum and with shell pipelines; cutting generic mapping machinery risks breaking both ELF loading and `copy_process`.

These are linked function sizes from the final `vmlinux` generated by the pinned build, measured with `nm -S --size-sort`; they are uncompressed function bytes, not projected bzImage savings. Compiler inlining, XZ's repeated-code matches, linker gaps, and the bzImage's 4 KiB size rounding all change the final result. The build now saves the sorted function-size inventory as `function-sizes.tsv` beside the section accounting, so the exact candidate list is retained with the measured image.

### Recommended order for another experiment

1. Prototype a narrowly scoped serial TTY input specialization behind an explicit tiny-profile option. Preserve the existing receive room, canonical line buffering, echo, erase, signal, and flush behavior first; then remove only demonstrably unused input transformations and exceptional flags. Compare the linked `.text`, XZ stream, and complete bzImage, and run the scripted demo plus long-line and backspace checks. This is the most plausible next kernel-only cut, but the current function-size ceiling is small.
2. If the target is still the 350 KiB stretch goal, inspect the kernel's mandatory fork/exec and VM paths together rather than deleting one function at a time. The current estimates show those individual functions are only a few KiB before compression; a larger saving likely requires a deliberately smaller userspace ABI or a custom serial-shell design.
3. Keep `copy_process` and `load_elf_binary` as audit targets, not direct deletion candidates: both are on the required cat-to-wc pipeline path. Map call sites and quantify dependent code before changing them.

The lower-risk cuts already tried also show why symbol size is not image savings: removing 2,768 linked `.text` bytes from RAM-only dirty-page throttling saved no bytes from the complete bzImage because ELF layout gaps absorbed it. Each new cut should therefore be kept only when the rebuilt image measurement improves and the clean-boot test still passes.

The strongest remaining possibility for another broad reduction is to specialize terminal input to this serial shell while retaining usable interactive behavior. The kernel still has no drop-in switch that removes canonical TTY support entirely and meets the interactive-shell requirement.
