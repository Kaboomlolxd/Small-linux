# Cache lab

These archived profiles run `cachelab` after DRAM initialization to measure dependent loads across working sets. The UEFI edition can compare 4 KiB pages and transparent huge pages. For the compact Linux profiles' pre-DRAM requirements, see the [Cache-as-RAM guide](cache-as-ram.md). [UEFI download](../images/uefi-cache-lab/tiny-linux-uefi.img.gz) · [Checksums](../images/uefi-cache-lab/SHA256SUMS)

## UEFI build and run

Install the [UEFI build and test tools](uefi.md#build-and-boot). Set `OVMF_CODE` and `OVMF_VARS` to a matching pair from your firmware package. Set `HOST_CPU` to a Linux CPU in your allowed affinity mask for a pinned KVM measurement.

```sh
TINY_UEFI_CACHE_LAB=1 bash scripts/build-uefi-desktop.sh
bash scripts/pack-uefi-usb.sh dist/uefi-cache-lab

python3 scripts/uefi-desktop-smoke.py dist/uefi-cache-lab/tiny-linux-uefi.img \
  --ovmf-code "$OVMF_CODE" --ovmf-vars "$OVMF_VARS" \
  --accel kvm --cpu host --host-cpu "$HOST_CPU" --ram 128 --cache-lab \
  --log dist/uefi-cache-lab/smoke.log
```

For a boot and output check under software emulation, use `--accel tcg --cpu Nehalem --cache-lab --cache-quick` and omit `--host-cpu`. For an interactive session, omit the cache-test and host-affinity flags and add `--interactive --display gtk`. Press **T** for the guest shell. Use the uncompressed `.img` with the runner.

| Guest command | Comparison |
|---|---|
| `cachelab` | Random dependent reads, 4 KiB through 32 MiB |
| `cachelab --huge` | Same sweep with a request for transparent huge pages |
| `cachelab --linear` | Sequential traversal |
| `cachelab --quick --lock` | Random sweep through 4 MiB with pages locked |

Use `--cpu NUM` inside the guest to select a logical CPU. The output reports median and best nanoseconds per load from five samples. `anon_huge_kib` reports the UEFI guest's actual huge-page backing when available.

## Compact i386 build

The **401,920-byte** image adds **4,096 bytes** to the offline BusyBox command demo. It uses 4 KiB pages and keeps the memory, affinity, and timing calls the probe needs. The recorded verification covers the build and linked syscalls. Its guest RAM floor is unmeasured. [Boot image](../experiments/kernel-elf/elf-486-cache-lab/bzImage) · [Standalone static i386 probe](../experiments/kernel-elf/elf-486-cache-lab/cachelab.elf)

```sh
bash scripts/build-stream-cut.sh elf-486-cache-lab
qemu-system-i386 -machine pc,accel=tcg -cpu 486 -m 64M \
  -nodefaults -nic none -display none -monitor none -serial stdio -no-reboot \
  -kernel dist/kernel-elf/elf-486-cache-lab/bzImage \
  -append 'console=ttyS0,115200 rdinit=/bin/sh quiet'
```

Run `cachelab --quick` at the prompt or `cachelab` for the full sweep. The command uses 64 MiB as a starting point for that sweep. TCG measures emulated behavior. Use the standalone probe on a compatible x86 Linux host for physical cache timing.

## Recorded UEFI measurements

The compressed USB image is **1,699,987 bytes** and the EFI payload is **1,680,384 bytes**. Full KVM sweeps passed at **72 MiB** and above. The **71 MiB** attempt failed during EFI decompression. A Core Ultra 7 258V run at 128 MiB measured **1.54 ns** per random dependent load at 4 KiB, **12.59 ns** at 4 MiB, and **124.45 ns** at 32 MiB. At 32 MiB, sequential traversal took **3.83 ns** per load. [Full run](../images/uefi-cache-lab/kvm-128m.log) · [72 MiB pass](../images/uefi-cache-lab/kvm-72m.log) · [71 MiB failure](../images/uefi-cache-lab/kvm-71m.log)

![Cache lab timing curves in a KVM guest](../images/uefi-cache-lab/cache-latency.png)

Regenerate the figure with `python3 scripts/plot-cache-lab.py images/uefi-cache-lab/kvm-128m.log cache-latency.png`.
