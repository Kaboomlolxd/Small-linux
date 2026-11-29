# Booting before DRAM with Cache-as-RAM

Both compact Linux profiles boot from RAM in QEMU. A true Cache-as-RAM (CAR) boot starts in platform firmware before DRAM initialization. Firmware must expose a usable physical address range backed by cache in non-eviction mode. The advertised L2 or L3 capacity alone cannot tell you how much memory the firmware can expose, at which addresses, or for how long. Linux command-line options such as `mem=` limit visible RAM later in boot. QEMU's `-m` sets the amount of emulated RAM. [coreboot Cache-As-RAM](https://doc.coreboot.org/getting_started/architecture.html#cache-as-ram) · [Linux kernel parameters](https://docs.kernel.org/admin-guide/kernel-parameters.html)

## Early memory required by the compact profiles

These are the values in the two built images. Both are fixed-address kernels with a runtime start of `0x100000`. The x86 boot protocol's `init_size` covers the contiguous range needed before Linux can inspect its memory map. Low-memory setup, any firmware or loader allocations, and later kernel memory needs must be checked separately. [Linux x86 boot protocol](https://docs.kernel.org/arch/x86/boot.html)

| Profile | Complete `bzImage` | Contiguous early memory | Physical range, end excluded | Lowest QEMU RAM pass tested |
|---|---:|---:|---|---:|
| One-shot diagnostic | 263,584 B | 764 KiB | `0x100000–0x1bf000` | 2,240 KiB |
| Interactive serial pipeline | 312,128 B | 872 KiB | `0x100000–0x1da000` | 3 MiB |

Run the checker on the built images. This example tests a **hypothetical** 768 KiB CAR region at 1 MiB. The one-shot's early range fits, and the interactive profile's range exceeds it. Omit `--window` to print the requirements alone. When a window is supplied, exit status 1 means at least one image's early range falls outside it.

```sh
python3 scripts/check-car-window.py --window 0x100000 0xc0000 \
  dist/pareto/elf-486-single-init-direct/bzImage \
  dist/pareto/elf-486-minibase-lean/bzImage
```

## What a hardware port needs

1. Identify the exact mainboard, CPU, and firmware. Confirm that its pre-DRAM firmware can execute a payload and determine the base, size, and lifetime of its usable CAR region.
2. Provide the Linux boot protocol's setup data and a memory map for the cache-backed memory. Check that the loader and kernel's CPU initialization preserve the cache configuration and keep those physical ranges available through PID 1.
3. Verify the one-shot first with its serial completion marker while DRAM is still uninitialized. Verify the interactive image next with file creation and a two-process pipeline. Hardware cache-only boot is unverified for both profiles. [QEMU build and boot commands](../experiments/kernel-elf/README.md#recommended-compact-profiles)

The archived cache lab measures access latency after DRAM initialization. [Cache lab](cache-lab.md)
