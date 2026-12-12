#!/bin/bash
# Firmware package v1.4 -- COMPLETE set, in one package.
#
# Why this exists: v1.1 (build_fw_pkg2.sh) only listed the files it was
# *adding* (IPA, GPU zap, venus, board-2.bin, BT NVM, *.jsn). dpkg treats an
# upgrade as "the new version's file list is the truth", so upgrading 1.0 ->
# 1.1 silently DELETED the five subsystem images v1.0 had shipped. That is why
# the first successful boot showed
#   remoteproc0: Direct firmware load for .../qcmpss7280.mbn failed with error -2
# with only ipa_fws.elf / qcdxkmsuc7280.mbn / qcvss7280.mbn left on disk.
#
# So: never ship a partial firmware package again. This one carries every file
# the device needs, and any future revision must do the same.
set -euo pipefail

DIR=qcwlan7280.inf_arm64_abec5aef8da3c895
DX=qcdx7280.inf_arm64_d5cc59153468968d
BT=qcbtfmuart_hsp7280.inf_arm64_4e5c3250922a2b45
E2=/root/extract2/fw2
MFW=/root/modem-fw
FWDIR=lib/firmware/qcom/sc7280/samsung/galaxybook3go
PKG=/root/fw-pkg3
# 1.3, not 1.2, because the CONTENT changed: board-2.bin now advertises
# qmi-board-id=255 (see fix_bdf_255.sh). apt keys off the version string
# alone -- rebuilding the same version with different files makes it report
# "already the newest version" and install nothing, which is exactly what
# happened on the first 26.04 build: the package was rebuilt correctly and
# the old board-2.bin stayed on disk. If the files change, the version
# changes. No exceptions.
VER=1.4
DEB=/root/linux-firmware-galaxybook3go_${VER}_arm64.deb
REPO=/root/local-repo
# Both rootfs trees are overridable so the same pipeline can build the 24.04
# set and the 26.04 set without editing scripts:
#   LIVE=/root/rootfs26 INST=/root/install-rootfs26 bash <script>
LIVE="${LIVE:-/root/rootfs}"
INST="${INST:-/root/install-rootfs}"

echo "== build firmware v${VER} .deb (complete set) =="
rm -rf "$PKG"
mkdir -p "$PKG/DEBIAN" "$PKG/$FWDIR" "$PKG/lib/firmware/ath11k/WCN6750/hw1.0" "$PKG/lib/firmware/qca" "$PKG/lib/firmware"

# --- the five Hexagon subsystem images from v1.0 (the ones 1.1 dropped) ---
cp "$MFW/qcmpss7280.mbn"     "$PKG/$FWDIR/"   # modem (MPSS)
cp "$MFW/qcmpss7280_gps.mbn" "$PKG/$FWDIR/"   # modem GPS blob
cp "$MFW/qcadsp7280.mbn"     "$PKG/$FWDIR/"   # ADSP
cp "$MFW/qccdsp7280.mbn"     "$PKG/$FWDIR/"   # CDSP
cp "$MFW/wpss.mbn"           "$PKG/$FWDIR/"   # WLAN subsystem (WPSS)

# --- v1.1 additions ---
cp "$E2/$DX/qcdxkmsuc7280.mbn" "$PKG/$FWDIR/"     # GPU zap shader
cp "$E2/$DX/qcvss7280.mbn"     "$PKG/$FWDIR/"     # venus (video codec)
cp "$E2/qcipa7280.inf_arm64_9ba3dcd564b9c871/ipa_fws.elf" "$PKG/$FWDIR/"

cp /root/bdf-work/board-2-samsung.bin "$PKG/lib/firmware/ath11k/WCN6750/hw1.0/board-2.bin"
cp "$E2/$BT/msnv11.b01" "$E2/$BT/msnv11.b09" "$E2/$BT/msnv11.b0a" "$PKG/lib/firmware/qca/"

cp "$E2/qcsubsys_ext_mpss7280.inf_arm64_4836a8d4271fc0bf/modemr.jsn" "$PKG/lib/firmware/"
cp "$E2/qcsubsys_ext_adsp7280.inf_arm64_4bb053c8482f578c/adspr.jsn" \
   "$E2/qcsubsys_ext_adsp7280.inf_arm64_4bb053c8482f578c/adspua.jsn" "$PKG/lib/firmware/"
cp "$E2/qcsubsys_ext_cdsp7280.inf_arm64_b8008eb1cfcc1612/cdspr.jsn" "$PKG/lib/firmware/"
cp "$E2/qcwlan_ext_wpss7280.inf_arm64_ad22a587e710fcee/wpssr.jsn" "$PKG/lib/firmware/"

chmod -R go+r "$PKG/lib"

# Note on the control fields below: we declare Replaces (a file-level override)
# but deliberately NOT Conflicts. A Conflicts made apt REMOVE
# linux-firmware-qualcomm-wireless on install, taking qca/msbtfw11.{mbn,tlv}
# with it -- so Bluetooth came up on the chip's ROM image with the bogus
# address 00:00:00:00:5A:AD. The two packages do not actually collide: Ubuntu
# ships its payloads .zst-compressed, ours are plain, so the paths differ. The
# firmware sweep in fix_rootfs.sh keeps them apart at runtime; it never
# overwrites a file we already installed.
#
# Also: a DEBIAN/control file has NO comment syntax. Do not put '#' lines in
# the heredoc below -- dpkg-deb rejects the whole package.
cat > "$PKG/DEBIAN/control" <<EOF
Package: linux-firmware-galaxybook3go
Version: $VER
Architecture: arm64
Maintainer: book3go-port <local@localhost>
Section: kernel
Priority: optional
Replaces: linux-firmware-qualcomm-wireless
Description: Samsung-signed Qualcomm firmware for Galaxy Book3 Go (SC7280)
 v1.4 is the complete set in a single package: the five Hexagon subsystem
 images (modem, modem-GPS, ADSP, CDSP, WPSS), IPA, GPU zap, venus, a
 Samsung-specific ath11k board-2.bin, Bluetooth NVM and pd-mapper's *.jsn
 service registries. v1.1 shipped only the additions, so upgrading from
 v1.0 deleted the five subsystem images -- do not split this package again.
EOF
dpkg-deb --build --root-owner-group "$PKG" "$DEB"

echo "== package contents =="
dpkg-deb -c "$DEB" | grep -E '\.mbn|\.elf|board-2|msnv|\.jsn'

echo "== refresh local repo =="
# Remove every other version, not a hand-listed set: a stale deb left in the
# repo is what lets apt pick the wrong one.
find "$REPO" -name "linux-firmware-galaxybook3go_*_arm64.deb" ! -name "linux-firmware-galaxybook3go_${VER}_arm64.deb" -delete
cp "$DEB" "$REPO/"
( cd "$REPO" && dpkg-scanpackages . /dev/null > Packages && gzip -9 -c Packages > Packages.gz )
for r in "$LIVE/var/lib/local-repo" "$INST/opt/local-repo"; do
    find "$r" -name "linux-firmware-galaxybook3go_*_arm64.deb" ! -name "linux-firmware-galaxybook3go_${VER}_arm64.deb" -delete
    cp "$REPO"/*.deb "$REPO"/Packages "$REPO"/Packages.gz "$r/"
done

mount_chroot() {
    mkdir -p "$1/proc" "$1/sys" "$1/dev/pts"
    mountpoint -q "$1/proc" || mount -t proc proc "$1/proc"
    mountpoint -q "$1/sys"  || mount -t sysfs sysfs "$1/sys"
    mountpoint -q "$1/dev"  || mount --bind /dev "$1/dev"
    mountpoint -q "$1/dev/pts" || mount --bind /dev/pts "$1/dev/pts"
}
umount_chroot() {
    for m in dev/pts dev sys proc; do umount "$1/$m" 2>/dev/null || true; done
}

CHPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
for r in "$LIVE" "$INST"; do
    echo "== $r: install firmware v${VER} =="
    mount_chroot "$r"
    chroot "$r" env PATH=$CHPATH apt-get update -qq
    DEBIAN_FRONTEND=noninteractive chroot "$r" env PATH=$CHPATH \
        apt-get install -y -qq --allow-downgrades linux-firmware-galaxybook3go 2>&1 | tail -5
    umount_chroot "$r"
    echo "-- resulting firmware dir:"
    ls -la "$r/lib/firmware/qcom/sc7280/samsung/galaxybook3go/"
done
# Prove the install actually replaced the files. Comparing the built package
# against what landed on disk is the only check that catches an apt no-op.
echo
echo "== verify board-2.bin really was replaced =="
fail=0
for r in "$LIVE" "$INST"; do
    a=$(md5sum /root/bdf-work/board-2-samsung.bin | cut -d" " -f1)
    b=$(md5sum "$r/lib/firmware/ath11k/WCN6750/hw1.0/board-2.bin" 2>/dev/null | cut -d" " -f1)
    if [ "$a" = "$b" ]; then echo "OK   $r board-2.bin matches"; else
        echo "FAIL $r board-2.bin is stale ($b != $a)"; fail=1; fi
done
[ "$fail" = 0 ] || exit 1
echo FW_PKG3_DONE
