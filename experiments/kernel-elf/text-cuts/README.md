# Where the next 12 KiB came from

The [complete boot image](../elf-486-x87/bzImage) went from **393,728 to 381,440 bytes**. Linux's main executable section, `.text`, shrank by **12,976 bytes**. All four images below contain exactly the same BusyBox 1.38.0 filesystem and use the same XZ recipe, GCC, Linux 6.1.192 release, and 19-syscall ABI. Each new row adds one patch to the preceding row. No compressor tuning is included in the savings.

| Build | Linked `.text` | Raw ELF | XZ stream | Complete bzImage | Bytes saved in bzImage this step |
|---|---:|---:|---:|---:|---:|
| [Starting image](../elf-486-noearlycon/sizes.json) | 470,936 | 815,323 | 357,136 | 393,728 | — |
| [Remove the decoder callers](decoder/sizes.json) | 466,408 | 806,939 | 353,196 | 389,632 | 4,096 |
| [Configure the known COM1 UART directly](uart/sizes.json) | 463,560 | 806,939 | 352,136 | 385,536 | 4,096 |
| [Keep the 486 floating-point paths](../elf-486-x87/sizes.json) | **457,960** | **793,747** | **346,936** | **381,440** | **4,096** |

The final ELF contains one 112,640-byte cpio. It has no separate compressed size. Kbuild adds a four-byte length trailer to the XZ stream, giving a 346,940-byte member inside the bzImage. The final payload is **372.5 KiB**, still **23,040 bytes above 350 KiB**. Alignment matters: in the COM1 build the ELF stayed exactly the same length even though `.text` shrank by 2,848 bytes. The [section breakdown](../elf-486-x87/sections.tsv) and [selected symbol sizes](symbols.tsv) separate linked code, boot-only code, data and gaps. Symbol sizes aren't additive estimates of compressed bytes.

## What changed in the kernel

1. **Instruction decoding: 4,528 bytes of `.text` saved.** The linked starting image called `insn_decode` from three places. For pathname reads we selected Linux's existing byte-at-a-time path and removed the now-unused word-load fault handler. For a fatal kernel general-protection fault we skipped the address hint used for diagnostics. For CPU alternatives we retained instruction replacement and branch relocation, leaving single-byte NOP padding in place. The kernel still applies CPU alternatives and handles exceptions. The linker's garbage collection then dropped the decoder and its opcode tables. The starting exception table had 254 entries, three of type `EX_TYPE_ZEROPAD`; the decoder build has 251, none of that type. The [link check](../../../scripts/check-text-link.py) rejects any residual entry needing the removed handler. The tradeoff is potentially slower pathname scanning and NOP execution, and less information about a fatal kernel fault. No performance benchmark was run.
2. **Serial probing: another 2,848 bytes of `.text` saved.** QEMU's PC model supplies an ISA 16550A at I/O port `0x3f8`, IRQ 4. The driver checks that location, reserves the port, and uses the upstream 16550A FIFO parameters instead of probing for variants and discovering the IRQ. `serial8250_config_port` went from 2,190 to 135 bytes. The ordinary 8250 interrupt, transmit, receive and TTY paths remain in use. This profile is only for that COM1 configuration.
3. **Floating point: another 5,600 bytes of `.text` saved.** QEMU's 486 CPU model reports an x87 FPU and no FXSR, SSE, SSE2 or XSAVE. For this profile, eight constant feature checks for later floating-point hardware resolve to false at compile time. This lets the compiler drop branches for extended register state while keeping legacy x87 save and restore. For example, `copy_fpstate_to_sigframe` went from 490 to 244 bytes; the boot-only `fpu__init_system_xstate` went from 1,455 bytes to one. Use the documented CPU model without added features. The kernel is not a general x86 hardware target.

The [source patches](../patches/) are 16–18. The [resolved configuration](../elf-486-x87/kernel.config) confirms that strict kernel RWX remains enabled in the starting image and all three new profiles. The hardware and ABI restrictions from the earlier 486 work still apply.

## Verification

Each candidate booted a new QEMU guest at both 3 and 4 MiB with only its bzImage. The shell created `/demo.txt`, the shipped `cat` and `wc` ran in a pipe and printed exactly `6`, and `cat` read back `hello`. See the [final 3 MiB transcript](../elf-486-x87/serial-3MiB.txt) and [RAM sweep](../elf-486-x87/ram.tsv): 1 and 2 MiB timed out before the prompt; 3 through 6 MiB passed. This establishes a whole-MiB minimum for this workload.

A separate 8 MiB diagnostic boot supplied a temporary test executable via an extra host-built initramfs. It checked x87 state inheritance across fork and independent parent/child register values across pipe-synchronized context switches. The shell also wrote and read a 195-byte filename. Both checks passed on the shipped kernel. The diagnostic archive is used only by this test; it is absent from the release and RAM measurements. The test does not establish full signal or hardware compatibility.

## Rebuild and check

Run from the repository root in Linux or WSL with the [documented build dependencies](../../../README.md#build-from-source). Rebuild into a separate directory to preserve the reference image:

```sh
bash scripts/build-stream-cut.sh elf-486-x87 dist/rebuilt-x87
cmp dist/rebuilt-x87/bzImage experiments/kernel-elf/elf-486-x87/bzImage
python3 scripts/smoke.py dist/rebuilt-x87 --ram 3 --cpu 486
python3 scripts/ram-sweep.py dist/rebuilt-x87 --max 6 --jobs 2 --timeout 12 --cpu 486
(cd experiments/kernel-elf/elf-486-x87 && sha256sum -c SHA256SUMS)
bash scripts/check-486-x87.sh dist/rebuilt-x87  # optional; also needs GNU cpio
```

Two builds from fresh kernel source extractions produced identical bzImages, raw ELFs, XZ streams, resolved configs and size reports. The bzImage SHA-256 is `f96e738eb10e825c52866e5407403c8404857ae5d443e5f73d26d1b6933db67d`. To reproduce the intermediate rows, use `elf-486-decoder` or `elf-486-com1` in the same build command. The [main README](../../../README.md#boot-it) has the one-command interactive boot.

## Next places to measure

The general decoder is already gone. For another code cut, inspect the 1,946-byte `balance_dirty_pages_ratelimited_flags` and its callers: a ramfs-only guest has no backing device to flush. First establish which writeback and memory-pressure paths are still needed. The 1,598-byte `n_tty_receive_buf_standard` is another candidate, but it processes real interactive input; any simplification should be checked with erase, newline, and sustained serial input. The 4,478-byte `copy_process` and 3,448-byte `load_elf_binary` are larger individual functions, but both are exercised by the pipeline. These are investigation targets, not projected savings.
