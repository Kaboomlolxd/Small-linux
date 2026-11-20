# Tiny Serial Linux

Baseline: Linux 6.1.192 and static BusyBox 1.38.0 (ash), for 32-bit x86.
From this directory, in a Linux terminal:

```sh
qemu-system-i386 -machine pc,accel=tcg -cpu pentium3 -m 32M -nodefaults -nic none -display none -monitor none -serial stdio -no-reboot -kernel images/baseline/bzImage -initrd images/baseline/rootfs.cpio.gz -append 'console=ttyS0,115200 rdinit=/bin/sh quiet'
```

```console
# echo hello > /demo.txt
# cat /demo.txt | wc -c
6
```

Rebuild on x86_64 Linux with `bash scripts/build.sh baseline`. The build pins and verifies the upstream sources and cross compiler. Baseline payload: 700,928 bytes for bzImage plus 79,206 bytes for the compressed initramfs (780,134 bytes).
