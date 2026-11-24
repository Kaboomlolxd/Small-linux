# Minimal interactive userspace

The [tiny userspace profile](../kernel-elf/elf-486-tinyuserspace/) replaces the static BusyBox binary with a small static i386 program that acts as `/bin/sh`, `/bin/cat`, and `/bin/wc` through symlinks. Linux 6.1.192, the 486 serial configuration, the x86 setup specialization, the shell's `fork`/`exec` path, and the filesystem remain the same as the BusyBox serial profile.

## Verified result

| Measurement | BusyBox hush profile | Tiny userspace | Change |
|---|---:|---:|---:|
| Raw initramfs cpio | 113,152 bytes | 34,816 bytes | −78,336 |
| Static command ELF | 111,764 bytes | 33,564 bytes | −78,200 |
| Raw kernel ELF with embedded cpio | 780,316 bytes | 702,492 bytes | −77,824 |
| XZ stream including Kbuild trailer | 342,380 bytes | 306,436 bytes | −35,944 |
| Complete `bzImage` | 373,248 bytes | **336,384 bytes** | **−36,864** |
| QEMU RAM, lowest passing whole-MiB setting | 3 MiB | 3 MiB observed | unchanged so far |

The target is 358,400 bytes. This profile is **22,016 bytes below it**. The smaller cpio appears once inside the kernel ELF and is compressed as part of the XZ member; it must not be added again to the complete boot image. The raw ELF has not been separately stripped or repacked beyond the same process used by the BusyBox profile.

The required clean-boot test was run by the build script at 4 MiB and 3 MiB. It typed the literal commands `echo hello > /demo.txt`, `cat /demo.txt | wc -c`, and `cat /demo.txt`, verified that `wc` printed exactly `6`, and read back `hello`. Each run used a fresh QEMU process and root filesystem. It uses shell parsing for redirection and a kernel pipe; `cat` and `wc` run as separate shipped programs.

## Feature boundary

This is a real but deliberately small command shell, not a BusyBox or POSIX shell replacement. It has an interactive prompt, `echo` and `exit` builtins, simple whitespace-separated arguments, output redirection with `>`, and one `|` pipeline. Other commands are executed from `/bin`. It does not implement quotes, variables, globbing, shell scripts, input redirection, multiple pipes, job control, or line editing beyond the kernel TTY's normal canonical input and echo. The only shipped external commands are `cat` and `wc -c`; `cat` accepts file arguments or standard input, and `wc` implements only `-c` on standard input.

The original pinned BusyBox 1.38.0 build and its `hush`, `cat`, and `wc` applets remain available in the standard profile at [elf-486-serialsetup](../kernel-elf/elf-486-serialsetup/). Use that image when the broader shell and BusyBox command set matter more than crossing 350 KiB.

## Rebuild and run

From the repository root in Fedora WSL with the verified cache and QEMU installed:

```sh
bash scripts/build-stream-cut.sh elf-486-tinyuserspace
python3 scripts/smoke.py experiments/kernel-elf/elf-486-tinyuserspace --ram 3 --cpu 486
```

One command to boot the checked-in image:

```sh
qemu-system-i386 -machine pc,accel=tcg -cpu 486 -m 3M -nodefaults -nic none -display none -monitor none -serial stdio -no-reboot -kernel experiments/kernel-elf/elf-486-tinyuserspace/bzImage -append 'console=ttyS0,115200 rdinit=/bin/sh quiet'
```

The image has no external initramfs requirement. Type the two demo commands at the prompt. The [manifest](rootfs.list), [shell and multicall command source](tinybox.c), and [static build script](build.sh) define this userspace. The program uses the project's pinned Bootlin i686 musl toolchain; the outer build script verifies the pinned Linux and BusyBox input archives and keeps the normal BusyBox release profile intact.

The measured kernel sections, function list, resolved config, exact image hash, and serial transcript are in the associated [profile directory](../kernel-elf/elf-486-tinyuserspace/).
