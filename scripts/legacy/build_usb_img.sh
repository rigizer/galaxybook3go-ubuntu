#!/bin/bash
# Build a plain GPT + single FAT32 ESP raw disk image for the live USB,
# instead of a hybrid El-Torito ISO. Several Windows-on-Snapdragon laptop
# UEFI implementations (this one included, per real-device testing) don't
# scan ISO9660/El-Torito boot catalogs on removable media at all — they
# only enumerate a real GPT with a FAT-formatted ESP, per the UEFI spec's
# baseline "removable media boot" behavior. This produces exactly that.
set -euo pipefail

SRC=/root/iso                     # same casper/EFI/boot/grub layout as before
IMG=/root/ubuntu-galaxybook3go-live-mbr.img
LOOP=""

cleanup() {
    [ -n "$LOOP" ] && losetup -d "$LOOP" 2>/dev/null || true
}
trap cleanup EXIT

echo "== size the image from source content (+10% headroom, min 1.8G) =="
SIZE_KB=$(du -sk --apparent-size "$SRC" | cut -f1)
IMG_MB=$(( SIZE_KB * 11 / 10 / 1024 + 64 ))
[ "$IMG_MB" -lt 1800 ] && IMG_MB=1800
echo "content=${SIZE_KB}KiB -> image=${IMG_MB}MiB"

rm -f "$IMG"
truncate -s "${IMG_MB}M" "$IMG"

echo "== MBR: one partition, whole disk, type 0x0c (FAT32 LBA), marked bootable =="
# Some USB sticks report themselves to the OS as genuinely "removable"
# media (Windows then refuses to touch a GPT on them at all — diskpart's
# "assign letter" fails with "removable media does not support this
# operation" on such drives). Firmware that boots from this class of
# stick generally expects the same thing Windows does: a classic MBR
# with one active FAT32 partition, not a GPT/ESP. UEFI happily boots
# from an MBR-partitioned FAT32 volume too — GPT+ESP is the modern
# convention, not a hard requirement.
parted -s "$IMG" mklabel msdos
parted -s "$IMG" mkpart primary fat32 1MiB 100%
parted -s "$IMG" set 1 boot on
parted -s "$IMG" print

echo "== attach loop device for the partition only (offset 1MiB) =="
LOOP=$(losetup --show -f -o $((2048*512)) "$IMG")
echo "loop device: $LOOP"

echo "== format FAT32, volume label UBUNTU_GB3 (grub.cfg live-media= matches this exactly) =="
mkfs.vfat -F 32 -n UBUNTU_GB3 "$LOOP"

echo "== copy content via mtools (no mount needed) =="
export MTOOLS_SKIP_CHECK=1
mcopy -s -i "$LOOP" "$SRC"/EFI ::EFI
mcopy -s -i "$LOOP" "$SRC"/boot ::boot
mcopy -s -i "$LOOP" "$SRC"/casper ::casper
# Loose files at the root: the diagnostic collector and its instructions.
# Every regular file in the ISO root, not a list. rebuild_image.sh keeps its
# own list of what to stage here; this script used to keep a second copy of
# that list, and the two drifted -- collect-postinstall.sh was staged into
# $SRC and then silently not copied onto the stick, while verify.sh (a third
# list) did not ask for it either. One source of truth: whatever is in $SRC.
for p in "$SRC"/*; do
    [ -f "$p" ] || continue
    f=$(basename "$p")
    mcopy -i "$LOOP" "$p" "::$f"
done

echo "== verify =="
mdir -i "$LOOP" ::
mdir -i "$LOOP" ::casper
mdir -i "$LOOP" ::EFI/BOOT

losetup -d "$LOOP"; LOOP=""
ls -la "$IMG"
echo "== partition table sanity check =="
# fdisk is not installed in this image and its absence used to abort the
# whole script under `set -e`, after the image was already complete.
if command -v fdisk >/dev/null; then fdisk -l "$IMG"; else parted -s "$IMG" print; fi
echo DONE
