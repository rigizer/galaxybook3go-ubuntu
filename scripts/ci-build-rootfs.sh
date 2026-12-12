#!/bin/bash
# Release pipeline, stage 2: the Ubuntu 26.04 arm64 root filesystem as a directory ($ROOTFS), built with
# mmdebstrap from the Ubuntu archive, plus the kernel from stage 1 ($OUT/kernel), rootfs-overlay/ and
# image/ci/overlay/. No proprietary firmware goes in: only the files listed in image/ci/firmware-allow.txt,
# taken from Ubuntu archive packages. Needs root (mmdebstrap root mode: chroot, no loop devices).
# On a non-arm64 host, qemu-user-static with binfmt for aarch64 must be registered.
export BOOK3GO_CONFIG=${BOOK3GO_CONFIG:-$(cd "$(dirname "$0")/.." && pwd)/config.env.ci}
. "$(dirname "$0")/common.sh"
[ "$(id -u)" = 0 ] || die "run as root"
command -v mmdebstrap >/dev/null || die "mmdebstrap missing"
K=$(cat "$OUT/kernel/KREL") || die "no $OUT/kernel/KREL; run ci-build-kernel.sh first"
[ -f "$OUT/kernel/linux-image-${K}_1.0_arm64.deb" ] || die "kernel deb for $K missing"
(cd "$OUT/kernel" && sha256sum --quiet -c SHA256SUMS) || die "kernel artifact checksums"
"$REPO/scripts/build-topology.sh" "$OUT/topology"
C=$REPO/image/ci
pkgs() { grep -hv '^\s*#' "$@" | tr -s ' \n' ',' | sed 's/^,//; s/,$//'; }
case "$PROFILE" in
  desktop) INC=$(pkgs "$C/packages-common.txt" "$C/packages-desktop.txt"); REC=true ;;
  console) INC=$(pkgs "$C/packages-common.txt" "$C/packages-console.txt"); REC=false ;;
  *) die "PROFILE must be desktop or console" ;;
esac
if [ -e "$ROOTFS" ]; then
  findmnt -R "$ROOTFS" >/dev/null 2>&1 && die "$ROOTFS has mounts below it; unmount first"
  rm -rf --one-file-system "$ROOTFS"
fi
mkdir -p "$(dirname "$ROOTFS")" "$OUT/esp"
ROOT_UUID=${ROOT_UUID:-$(cat /proc/sys/kernel/random/uuid)}
echo "$ROOT_UUID" > "$OUT/ROOT_UUID"
export REPO OUT K ROOT_UUID PROFILE
T0=$(date +%s)
mmdebstrap --arch=arm64 --variant=apt --mode=root \
  --components="main restricted universe" \
  --aptopt="APT::Install-Recommends \"$REC\"" \
  --dpkgopt='path-exclude=/usr/share/doc/*' --dpkgopt='path-include=/usr/share/doc/*/copyright' \
  --dpkgopt='path-include=/usr/share/doc/book3go-firmware-free/*' \
  --setup-hook='mkdir -p "$1/etc/apt/preferences.d" && cp "$REPO/rootfs-overlay/etc/apt/preferences.d/book3go-no-foreign-kernel" "$1/etc/apt/preferences.d/" && cp "$REPO/image/ci/no-linux-firmware.pref" "$1/etc/apt/preferences.d/book3go-ci-no-linux-firmware"' \
  --include="$INC" \
  --customize-hook='"$REPO/scripts/ci-rootfs-customize.sh" "$1"' \
  "$SUITE" "$ROOTFS" \
  "deb $MIRROR $SUITE main restricted universe" \
  "deb $MIRROR $SUITE-updates main restricted universe" \
  "deb $MIRROR $SUITE-security main restricted universe"
echo "rootfs: $(du -sh --one-file-system "$ROOTFS" | cut -f1) in $(( $(date +%s) - T0 ))s"
echo "CI_ROOTFS_OK $ROOTFS ($PROFILE, kernel $K, root UUID $ROOT_UUID)"
