#!/bin/bash
# Release pipeline, stage 3: raw MBR disk image from $ROOTFS and $OUT/esp, without loop devices:
#   p1 FAT32 EFI system partition (type ef): EFI/BOOT/BOOTAA64.EFI (standalone GRUB)
#   p2 ext4 root (mkfs.ext4 -d), found by UUID; grown to the disk size on first boot
# Then .img.xz, split into parts below GitHub's 2 GiB release asset limit when needed, and SHA256SUMS.
# Output in $OUT/release/.
export BOOK3GO_CONFIG=${BOOK3GO_CONFIG:-$(cd "$(dirname "$0")/.." && pwd)/config.env.ci}
. "$(dirname "$0")/common.sh"
[ "$(id -u)" = 0 ] || die "run as root (to read every file of the root filesystem)"
for t in mkfs.ext4 mkfs.vfat mcopy mmd sfdisk xz; do command -v $t >/dev/null || die "$t missing"; done
ROOT_UUID=$(cat "$OUT/ROOT_UUID"); K=$(sed -n 's/^KREL=//p' "$ROOTFS/etc/book3go-image.conf")
[ -f "$OUT/esp/EFI/BOOT/BOOTAA64.EFI" ] || die "no BOOTAA64.EFI; run ci-build-rootfs.sh"
VER=${IMG_VERSION:-$(date -u +%Y%m%d)}
NAME=$IMG_NAME-$VER
REL=$OUT/release; mkdir -p "$REL"; rm -f "$REL"/*
RAW=$OUT/$NAME.img
SECT=512; ALIGN_MB=1; ESP_MB=256
used_mb=$(du -s --block-size=1M --one-file-system "$ROOTFS" | cut -f1)
inodes=$(find "$ROOTFS" -xdev | wc -l)
# ext4 size: contents + 20 % + 512 MiB headroom (first boot grows it to the whole disk anyway)
root_mb=$(( used_mb * 12 / 10 + 512 ))
[ "${IMG_SIZE_MB:-0}" -gt 0 ] && root_mb=$(( IMG_SIZE_MB - ESP_MB - 2 * ALIGN_MB ))
echo "rootfs ${used_mb} MiB, ${inodes} inodes -> ext4 ${root_mb} MiB"

rm -f "$RAW"
p1=$(( ALIGN_MB * 1024 * 1024 / SECT )); p1n=$(( ESP_MB * 1024 * 1024 / SECT ))
p2=$(( p1 + p1n )); p2n=$(( root_mb * 1024 * 1024 / SECT ))
total=$(( (p2 + p2n) * SECT + ALIGN_MB * 1024 * 1024 ))
truncate -s "$total" "$RAW"
sfdisk -q "$RAW" <<P
label: dos
label-id: 0x$(echo "$ROOT_UUID" | tr -d - | cut -c1-8)
start=$p1, size=$p1n, type=ef, bootable
start=$p2, size=$p2n, type=83
P
# both file systems are written in place at their partition offsets: no intermediate files, no loop devices
mkfs.vfat -F 32 -s 1 -n B3G_EFI --offset=$p1 "$RAW" $(( ESP_MB * 1024 )) >/dev/null
E="$RAW@@$(( p1 * SECT ))"
mmd -i "$E" ::EFI ::EFI/BOOT
mcopy -i "$E" "$OUT/esp/EFI/BOOT/BOOTAA64.EFI" ::EFI/BOOT/BOOTAA64.EFI
mcopy -i "$E" "$REPO/image/ci/ESP-README.txt" ::README.txt
mkfs.ext4 -q -F -L B3G_ROOT -U "$ROOT_UUID" -N $(( inodes * 3 / 2 + 65536 )) -E root_owner=0:0,offset=$(( p2 * SECT )) \
  -d "$ROOTFS" "$RAW" "${root_mb}M"
[ "$(stat -c %s "$RAW")" = "$total" ] || die "mkfs changed the image size"
e2fsck -fn "$RAW?offset=$(( p2 * SECT ))" >/dev/null || die "fresh ext4 does not fsck clean"
sfdisk -l "$RAW"
echo "raw image $(du -h --apparent-size "$RAW" | cut -f1) ($total bytes)"

"$REPO/scripts/ci-check-image.sh" "$RAW"

XZ=$REL/$NAME.img.xz
xz -T0 -${XZ_LEVEL:-6} -c "$RAW" > "$XZ"
raw_sha=$(sha256sum "$RAW" | cut -c1-64)
[ "${KEEP_RAW:-0}" = 1 ] || rm -f "$RAW"
cd "$REL"
whole_sha=$(sha256sum "$NAME.img.xz" | cut -c1-64)
LIMIT=$(( 2000 * 1024 * 1024 ))
if [ "$(stat -c %s "$NAME.img.xz")" -gt "$LIMIT" ]; then
  split -b 1900M -d -a 2 "$NAME.img.xz" "$NAME.img.xz.part"
  rm -f "$NAME.img.xz"
fi
{ sha256sum "$NAME".img.xz* ; echo "$whole_sha  $NAME.img.xz"; echo "$raw_sha  $NAME.img"; } | sort -u -k2 > SHA256SUMS
cp "$OUT/packages.txt" "$NAME.packages.txt" 2>/dev/null || true
ls -la "$REL"; cat SHA256SUMS
echo "CI_IMAGE_OK $REL"
