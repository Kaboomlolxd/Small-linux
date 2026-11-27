#!/usr/bin/env bash
# Create a removable-media image in a regular file. No device access needed.
set -euo pipefail
umask 022
repo=$(cd "$(dirname "$0")/.." && pwd)
profile=$(realpath "${1:-"$repo/dist/uefi-desktop"}")
apps=${2:-}
efi="$profile/EFI/BOOT/BOOTX64.EFI"
[[ -f $efi ]] || { echo "Missing EFI executable: $efi" >&2; exit 1; }
export LC_ALL=C TZ=UTC SOURCE_DATE_EPOCH=1704067200
work=$(mktemp -d)
trap 'rm -f "$work/fat" "$work/usb.img" "$work/BOOTX64.EFI"; rmdir "$work"' EXIT

# 512-byte sectors, a 1 MiB aligned 34 MiB FAT32 ESP and space for backup GPT.
truncate -s 36M "$work/usb.img"
sfdisk --quiet "$work/usb.img" <<'GPT'
label: gpt
label-id: 9F7F5085-2D77-4985-B2B1-4E82F9A66C1B
unit: sectors

start=2048, size=69632, type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, uuid=A40D707E-351C-47B3-A0A9-16BF41587CF2, name="Tiny Linux EFI"
GPT
truncate -s 34M "$work/fat"
mkfs.fat --invariant -F 32 -s 1 -h 2048 -n TINYLINUX "$work/fat" >/dev/null
cp "$efi" "$work/BOOTX64.EFI"
touch -d "@$SOURCE_DATE_EPOCH" "$work/BOOTX64.EFI"
mmd -i "$work/fat" ::/EFI ::/EFI/BOOT
mcopy -m -i "$work/fat" "$work/BOOTX64.EFI" ::/EFI/BOOT/
if [[ -n $apps ]]; then
    shopt -s nullglob
    files=("$apps/"*.elf)
    ((${#files[@]})) || { echo "No .elf files in $apps" >&2; exit 1; }
    mmd -i "$work/fat" ::/TINYAPPS
    mcopy -i "$work/fat" "${files[@]}" ::/TINYAPPS/
fi
dd if="$work/fat" of="$work/usb.img" bs=512 seek=2048 conv=notrunc status=none
cp "$work/usb.img" "$profile/tiny-linux-uefi.img"
gzip -nc "$work/usb.img" > "$profile/tiny-linux-uefi.img.gz"
(
    cd "$profile"
    sha256sum EFI/BOOT/BOOTX64.EFI tiny-linux-uefi.img tiny-linux-uefi.img.gz > SHA256SUMS
)
wc -c "$efi" "$profile/tiny-linux-uefi.img.gz" "$profile/tiny-linux-uefi.img"
