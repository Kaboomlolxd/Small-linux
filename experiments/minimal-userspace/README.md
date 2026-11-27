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

The pinned BusyBox 1.38.0 build remains available in two measured profiles. The [standard hush profile](../kernel-elf/elf-486-serialsetup/) provides the original `hush`, `cat`, and `wc` set in 373,248 bytes. The [command-rich profile](../kernel-elf/elf-486-bbdemo/) adds `ls`, `mkdir`, `rm`, `cp`, `mv`, and `grep`, plus a separately compiled `/bin/ramapp` ELF. It is 397,824 bytes and runs the expanded demo at 3 MiB RAM. The current Windows recorder runs the connected Ash profile described below; use the smoke command in that profile directory to run this offline image. The app is included in the initramfs; new ELF files are not received over serial.

## BusyBox Ash or Dash?

For this command-rich workbench, keep BusyBox Ash. Dash is a shell; BusyBox supplies the shell and the `ls`, file, text, process, networking, and power applets around it. The cited 131 KiB Dash figure is not enough to compare builds: the CPU target, static or dynamic linking, stripping, and selected shell features must match. I did not produce a matched Dash image, so I am not claiming a measured Dash size here. A fair trial would turn Ash off in BusyBox, keep the same applets, build Dash as a static i386 ELF, and compare the combined userspace and full boot image. That may be worthwhile if Dash-specific shell behavior is needed; it does not replace the required utilities. For the current demo, Ash already handles the interactive shell, redirection, pipelines, and script startup in the same multicall ELF as those commands.

The connected profile uses size-optimized BusyBox Ash in the same static multicall ELF as its applets. It disables job control, aliases, and other optional shell polish, and keeps a small pager (`more`) instead of `less`. It also includes BusyBox `rx` for XMODEM file transfer. The measured [connected profile](../kernel-elf/elf-486-netdemo/) is 905,728 bytes with Snake and 901,632 bytes without it. Both profiles pass the full network demo and a host-to-guest static ELF upload at 6 MiB RAM. It is a useful minimal Unix-style terminal, not a complete POSIX distribution: many optional utilities and dynamic linking are absent.

## Is mksh worth adding?

Not as an unmeasured extra executable. A stripped static mksh around 400 KiB would be larger than the current complete BusyBox ELF in the connected profile, and BusyBox would still be needed for file tools, networking, and system commands. Turning off BusyBox Ash would recover some space, but the net increase in the initramfs and compressed boot image has not been measured. mksh is attractive if Korn-shell features, job control, and a richer interactive command line are the goal. The current Ash build deliberately disables line editing, history, tab completion, and job control, so it is not yet a fair comparison against a configured interactive mksh.

For this size target, the next trial should first enable BusyBox's built-in line editing, history, tab completion, and Ash job control in a separate connected profile. Those features keep the commands in the same multicall binary and should cost much less than adding a second shell, while addressing the most visible interactive gaps. Then a matched static i386 mksh build can be compared against that profile by both BusyBox ELF size and complete `bzImage` size. Until that comparison exists, retain Ash for the 900 KiB profile and treat mksh as a measured experiment rather than a size win.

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
