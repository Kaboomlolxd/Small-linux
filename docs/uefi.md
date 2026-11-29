# x86-64 UEFI RAM desktop

The recommended Pareto desktop builds a **1.58 MiB** compressed USB image and passed at **72 MiB** in QEMU with OVMF. It uses the firmware framebuffer and a USB keyboard. **T** opens BusyBox Ash, `exit` returns Home, and **X** powers off. Changes in the RAM filesystem disappear on reboot. Physical PC boot remains unverified.

## Build and boot

Install the [project build tools](../README.md#build-from-source), plus util-linux, dosfstools, and mtools. Install OVMF for a QEMU test.

```sh
TINY_PARETO=1 bash scripts/build-uefi-desktop.sh
bash scripts/pack-uefi-usb.sh dist/pareto/uefi-desktop
```

To prepare USB media manually, copy `dist/pareto/uefi-desktop/EFI/BOOT/BOOTX64.EFI` to `EFI/BOOT/BOOTX64.EFI` on a FAT32 EFI System Partition. You can also decompress the USB image and write it to a spare stick with a raw image writer. Raw imaging replaces that stick's partition table. The EFI binary is unsigned.

For QEMU, use the uncompressed `.img` and a matching OVMF code and variables pair from your installed firmware package. Set `OVMF_CODE` and `OVMF_VARS` to their paths before running:

```sh
python3 scripts/uefi-desktop-smoke.py dist/pareto/uefi-desktop/tiny-linux-uefi.img \
  --ovmf-code "$OVMF_CODE" --ovmf-vars "$OVMF_VARS" --ram 72 \
  --log dist/pareto/uefi-desktop/serial.log
```

Add `--interactive --display gtk` for a visible run on a QEMU build with GTK. A published `.img.gz` can also be decompressed and used with the same runner.

## Archived downloads

These published non-Pareto images are frozen.

| Download | Compressed USB image | Verified guest RAM |
|---|---:|---:|
| [Base desktop](../images/uefi-desktop/tiny-linux-uefi.img.gz) | 1.59 MiB | 72 MiB in KVM |
| [Desktop with six USB apps](../images/uefi-desktop-usb-apps/tiny-linux-uefi.img.gz) | 1.84 MiB | 128 MiB in KVM |
| [Cache lab](cache-lab.md) | 1.62 MiB | 72 MiB in KVM |

[Archived base EFI binary](../images/uefi-desktop/EFI/BOOT/BOOTX64.EFI) · [Base checksums](../images/uefi-desktop/SHA256SUMS) · [Base boot log](../images/uefi-desktop/kvm-core-ultra-smoke.log)

### Load apps from USB

```sh
TINY_UEFI_USB_APPS=1 bash scripts/build-uefi-desktop.sh
bash scripts/build-uefi-apps.sh
bash scripts/pack-uefi-usb.sh dist/uefi-desktop-usb-apps dist/uefi-apps
```

The disk holds the desktop EFI file and the separate `TINYAPPS` directory. Press **A**, then **I** to import the apps into RAM. Select one by number. Pong uses **W/S** to move and **Q** to quit. Use the smoke runner with the app image and `--apps` to verify imports. [USB app boot log](../images/uefi-desktop-usb-apps/kvm-apps-smoke.log)
