# Tiny Serial Linux

Tiny Serial Linux builds diskless Linux images for QEMU and x86-64 UEFI. Start with the **257.4 KiB** one-shot diagnostic or the **304.8 KiB** interactive shell with files, redirection, and pipes.

## Recommended profiles

| Profile | Boot image | Lowest passing RAM tested | Where to start |
|---|---:|---:|---|
| 486 one-shot diagnostic | **257.4 KiB** | 2,240 KiB | [Build and boot](experiments/kernel-elf/README.md#one-shot-diagnostic) |
| 486 interactive pipeline | **304.8 KiB** | 3 MiB | [Quick start](#boot-the-offline-shell) |
| Linux 6.18 offline Minibase workbench | **538.6 KiB** | 4 MiB | [Shell editing, file and process tools](experiments/minibase/README.md#linux-618-offline-workbench) |
| Connected BusyBox workbench | **877.5 KiB** | 6 MiB | [DHCP, HTTP, and ELF upload](experiments/kernel-elf/README.md#connected-workbench) |
| VGA desktop | **1,007.4 KiB** | 6 MiB | [Launch the desktop](experiments/kernel-elf/README.md#vga-desktop) |
| x86-64 UEFI desktop | **1.58 MiB** compressed USB image | 72 MiB in QEMU/OVMF | [UEFI guide](docs/uefi.md#build-and-boot) |

These builds use the Pareto settings. The one-shot builder enables them automatically. Sizes count the complete `bzImage` or compressed USB image. [All 32-bit profiles](experiments/kernel-elf/README.md) · [Boot size measurements](experiments/minibase/README.md#what-determines-complete-boot-size)

**Cache-as-RAM** requires platform firmware that can keep a usable cache-backed memory range available before DRAM initialization. Use the CAR window checker to compare the two smallest images against a target board's range. The RAM settings in the table are QEMU tests. [Cache-as-RAM requirements and checker](docs/cache-as-ram.md)

## Boot the offline shell

Build on a [Linux host](#build-from-source), then boot from the repository root:

```sh
TINY_PARETO=1 bash scripts/build-stream-cut.sh elf-486-minibase-lean
qemu-system-i386 -machine pc,accel=tcg -cpu 486 -m 3M -nodefaults \
  -nic none -display none -monitor none -serial stdio -no-reboot \
  -kernel dist/pareto/elf-486-minibase-lean/bzImage \
  -append 'console=ttyS0,115200'
```

At the guest prompt, run `echo hello > /demo.txt` and `cat /demo.txt | wc -c` to print `6`. Each boot starts with a fresh filesystem. [Automated pipeline test](experiments/kernel-elf/README.md#interactive-pipeline)

## Build from source

Use an x86-64 Linux host, VM, or WSL distribution with glibc for the pinned cross-compiler. Install Bash, Git, Python 3, GCC, Make, binutils, flex, bison, bc, Perl, awk, curl, tar, gzip, xz, bzip2, OpenSSL and ELF development headers, QEMU x86, and SeaBIOS. The [UEFI guide](docs/uefi.md) lists the extra USB and firmware tools.

```sh
# Smallest Linux image
bash scripts/build-stream-cut.sh elf-486-single-init-direct

# Connected serial workbench
TINY_PARETO=1 bash scripts/build-stream-cut.sh elf-486-netdemo-nosnake
```

Fresh results go to `dist/kernel-elf/`, `dist/pareto/`, or `dist/images/`. The experiment builder also accepts an output directory as its second argument. The release builder accepts `TINY_OUT` as an output parent. Downloads and objects default to `~/.cache/tiny-serial`. Use native Linux paths without spaces for `TINY_CACHE` and `TINY_WORK`.

## Repository layout

| Path | Contents |
|---|---|
| `config/`, `scripts/` | Build inputs, checkers, and launchers |
| `experiments/` | Profile sources, measured snapshots, and experiment guides |
| `images/` | Published release and UEFI images, configs, and checksums |
| `evidence/` | Verification logs, measurement data, and published recordings |
| `dist/` | Ignored local builds, generated apps, and new recordings |

[Upstream notices](notices/README.md)

## Archived profiles

The non-Pareto builds are frozen as published snapshots or reproducible references. Use them for historical comparisons, the prebuilt downloads, or features specific to those profiles.

| Archive | What it preserves |
|---|---|
| [TinyBox offline, 328.5 KiB](experiments/kernel-elf/elf-486-tinyuserspace/bzImage) | Prebuilt serial shell with redirection and pipes |
| [Other 32-bit QEMU snapshots](experiments/kernel-elf/README.md#archived-32-bit-snapshots) | Offline BusyBox, connected and Snake demos, VGA showcase, and the original tabbed desktop |
| [Upstream Linux 6.18 footprint profiles](experiments/minibase/README.md#three-upstream-linux-footprint-profiles) | Unpatched Wi-Fi Minibase and the two nolibc experiments |
| [Published UEFI desktop images](docs/uefi.md#archived-downloads) | Original base desktop and six-app USB build |
| [Cache lab](docs/cache-lab.md) | i386 and UEFI latency benchmark images and recorded measurements |

The `baseline` and `v0.1.0` Git tags preserve the original releases. Use `bash scripts/reproduce.sh release` to compare a clean build with the historical release or `bash scripts/package.sh` to package the tagged snapshot. [Workbench recording](evidence/recordings/tiny-linux-workbench.mp4) · [Full showcase](evidence/recordings/tiny-linux-showcase.mp4)
