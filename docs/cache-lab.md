# Cache lab and the path to a boot without DRAM

The cache lab is a separate x86-64 UEFI build of Tiny Serial Linux. It boots the same RAM desktop and adds a static `cachelab` program. The program can pin its thread and measure dependent memory loads over a range of working set sizes. It compares ordinary pages, transparent huge pages, predictable traversal, and locked RAM. This profile uses RAM throughout boot and at runtime.

[Download the compressed USB image](../images/uefi-cache-lab/tiny-linux-uefi.img.gz) · [Standalone EFI executable](../images/uefi-cache-lab/EFI/BOOT/BOOTX64.EFI) · [Checksums](../images/uefi-cache-lab/SHA256SUMS)

## Build and run

Build on x86-64 Linux or WSL with the [UEFI build dependencies](../README.md#x86-64-uefi-ram-desktop). This mode puts the EFI executable and image in `dist/uefi-cache-lab` and keeps its build directory separate.

```sh
TINY_UEFI_CACHE_LAB=1 bash scripts/build-uefi-desktop.sh
bash scripts/pack-uefi-usb.sh dist/uefi-cache-lab

python3 scripts/uefi-desktop-smoke.py dist/uefi-cache-lab/tiny-linux-uefi.img \
  --ovmf-code /usr/share/edk2/ovmf/OVMF_CODE.fd \
  --ovmf-vars /usr/share/edk2/ovmf/OVMF_VARS.fd \
  --accel kvm --cpu host --host-cpu 0 --ram 128 --cache-lab \
  --log dist/uefi-cache-lab/smoke.log
```

The example uses Fedora OVMF paths and assumes KVM and host logical CPU 0 are available. Pass a CPU in your allowed affinity mask. TCG can check the boot and the program's output with `--accel tcg --cpu Nehalem --cache-quick`. TCG timings are emulator timings. To use the desktop interactively, drop `--cache-lab` and `--host-cpu`, and add `--interactive --display gtk` on a QEMU build with GTK. Press **T** for the shell.

With a prebuilt download, decompress the `.img.gz` before running the command. The cache lab init script selects the `madvise` policy at boot because Linux 6.1 normally disables its default THP policy below 512 MiB. The lab requests huge pages for the experimental mapping only.

| Guest command | What it compares |
|---|---|
| `cachelab` | Randomized dependent reads with 4 KiB base pages. Sweeps 4 KiB through 32 MiB. |
| `cachelab --huge` | Same sweep and access order with a request for transparent huge pages. |
| `cachelab --linear` | Same sweep in sequential address order, where the hardware can more easily predict and prefetch the next line. |
| `cachelab --quick --lock` | The random sweep through 4 MiB with pages locked in RAM after initialization. |

Pass `--cpu NUM` to select a guest logical CPU. The default is the first CPU in the process's affinity mask. The runner optionally pins the corresponding QEMU vCPU thread within the Linux host. With WSL there is still a hypervisor underneath that host, and VM boot success does not verify bare metal or physical cache residency.

## Reading the results

The probe builds a single cycle with one node per 64-byte cache line. Each read gives the address of the next read, limiting the hardware's ability to overlap independent requests. The probe initializes the mapping, warms it with two laps, and reports the median and best elapsed nanoseconds per load across five timed samples. Its `anon_huge_kib` column reads actual backing from `/proc/self/smaps`. A zero means the mapping has no anonymous huge pages at the time of sampling. A negative value means the backing information was unavailable.

Compare the random sweeps first. Larger working sets tend to increase latency as they spill from L1 data cache into L2, then the last level cache, then memory. The CPU decides where individual lines live. Cache capacities reported by the guest are a guide, and measurements near a boundary mix hits and misses. Prefetching, translation misses, other cores, frequency changes, and virtualization can shift the curve. This probe measures data access latency. An instruction cache experiment would vary executable code footprint and use instruction-side counters separately.

## Measured build

| Measurement | Result |
|---|---:|
| EFI boot payload with embedded initramfs | 1,680,384 bytes |
| XZ stream inside the EFI executable | 1,610,516 bytes |
| Static `cachelab` executable inside the initramfs | 71,240 bytes |
| Compressed USB image | 1,699,987 bytes |
| Contiguous kernel initialization window, from `init_size` | 17,260,544 bytes (16.46 MiB) |

A clean boot passed with OVMF and KVM on a Core Ultra 7 258V at 128 MiB of guest RAM. The serial log confirms the shell pipeline printed `6`, the regular and huge page sweeps reached 32 MiB, the 4 MiB and 32 MiB THP samples were fully backed by huge pages, the locked RAM probe completed, and the guest powered off.

Full KVM sweeps also passed at 72 and 80 MiB. The 64 and 71 MiB attempts failed during EFI kernel decompression. The lowest passing setting tested was **72 MiB of guest RAM**. A quick Nehalem TCG run also passed at 128 MiB. [72 MiB KVM log](../images/uefi-cache-lab/kvm-72m.log) · [71 MiB KVM log](../images/uefi-cache-lab/kvm-71m.log) · [TCG log](../images/uefi-cache-lab/tcg-128m.log)

The same VM run measured **1.54 ns** per random dependent load for 4 KiB, **12.59 ns** at 4 MiB, and **124.45 ns** at 32 MiB. Sequential traversal at 32 MiB measured **3.83 ns** per load. Huge pages had mixed results in this run. The timing shows the importance of access order and working set size. Assigning an individual sample to a cache level would require hardware counters or further controlled measurements on the target. [Full KVM serial log](../images/uefi-cache-lab/kvm-128m.log)

![Cache lab timing curves measured in the KVM guest](../images/uefi-cache-lab/cache-latency.png)

To regenerate the figure with Matplotlib, run `python3 scripts/plot-cache-lab.py images/uefi-cache-lab/kvm-128m.log cache-latency.png`.

### Other techniques

- **Split frequently used data from the rest.** Keep the fields used on every iteration compact, move rare fields out of that layout, and process large arrays in tiles that fit the intended cache. Compare throughput and cache events with the same input.
- **Keep frequently executed code compact.** Profile guided optimization or hot and cold code layout can improve instruction locality. Compare a hot loop before and after unrolling since unrolling trades fewer branches for more instructions in the cache. [GCC optimization options](https://gcc.gnu.org/onlinedocs/gcc/Optimize-Options.html)
- **Control competing work.** Keep the benchmark on one core type and move other work and interrupts away for controlled measurements. A single thread's affinity only controls where that thread may run. [Linux CPU affinity](https://man7.org/linux/man-pages/man2/sched_setaffinity.2.html)
- **Compare prefetch and streaming access separately.** Sequential traversal gives the hardware a useful pattern. Software prefetch or non-temporal stores are follow-up experiments for predictable reads or streaming writes. Test those on the actual workload because they can change cache pollution and memory traffic.
- **Consider cache allocation on a supported chip.** Linux `resctrl` can partition applicable L2 or L3 capacity. Some systems can preload data in a reserved region using cache pseudo-locking. That feature is hardware specific and lines can still be evicted. This profile leaves `resctrl` disabled. [Linux resource control](https://docs.kernel.org/filesystems/resctrl.html#cache-pseudo-locking)

## Plan for a boot without DRAM

On this project, **without DRAM** means the firmware reaches a useful task before enabling external DRAM. The task still needs writable state for stacks, counters, and buffers. On supported hardware, firmware can configure a cache region as temporary RAM before DRAM initialization. A platform with on-chip SRAM offers a second path to the same kind of pre-DRAM program. The USB EFI executable starts after the PC's firmware initializes memory, and normal L3 hits still assume backing memory is available for misses and writebacks. [coreboot boot stages and Cache-As-Ram](https://doc.coreboot.org/getting_started/architecture.html)

The lab's 16.46 MiB contiguous startup window already exceeds the 258V's advertised 12 MB last level cache, even before considering whether firmware could expose that capacity as writable memory. The existing 336,384-byte i386 image has a smaller **1,896,448-byte** startup window and is a more useful Linux reference for the later feasibility check. Startup window, whole-system RAM requirement, and compressed image size are separate measurements. [Intel specifications](https://www.intel.com/content/www/us/en/products/sku/240957/intel-core-ultra-7-processor-258v-12m-cache-up-to-4-80-ghz/specifications.html) · [Linux x86 boot header](https://docs.kernel.org/arch/x86/boot.html)

| Step | Work and exit criterion |
|---|---|
| **1. Establish the Linux baseline** | Save the USB image, configuration, timed sweeps, and guest RAM setting. Record the EFI file size and startup memory footprint separately. Leave the original desktop profiles available for comparison. |
| **2. Choose a firmware platform** | Pick a documented board whose firmware source already implements Cache-As-RAM or whose early boot uses on-chip SRAM. Identify the temporary memory region, its usable size and lifetime, a simple early output device, and a reliable recovery path. Confirm where the board normally enables DRAM. |
| **3. Build a freestanding proof** | Link the first-stage code for execution from firmware flash or the platform's designated boot memory. Budget the stack and writable sections from the temporary memory window. Make the first useful task a serial status line and a deterministic read/write/checksum loop over a bounded buffer. Keep the first proof single core and use polled output so it can run before normal device initialization. |
| **4. Verify the boundary on hardware** | Capture cold-boot output from before the DRAM setup routine. Record the memory controller state where documented, the temporary memory map, the link map, and the tested stack and buffer bounds. Repeat the run and check canaries. Emulator output alone cannot establish hardware cache residency or that the memory controller stayed offline. |
| **5. Gate any Linux port on the measured window** | Measure the smallest proposed kernel's executable and writable image, early decompressor workspace, page tables, stack, allocator and minimum userspace. Proceed only if the board can present enough persistent, addressable backing through the entire boot and runtime sequence. Demonstrate boot, allocation, a file and a pipe before claiming Linux without DRAM. If the window is too small or expires at firmware handoff, the freestanding monitor remains the pre-DRAM deliverable. |

There is no portable way to combine the advertised L1, L2, and L3 sizes into a single allocation. A cache miss in normal operation can flow through the hierarchy to memory. Cache-as-RAM depends on the firmware's usable temporary region and the chip's rules for eviction and writeback.
