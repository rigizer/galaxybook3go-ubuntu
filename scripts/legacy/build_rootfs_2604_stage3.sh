#!/bin/bash
# Stage 3: put the port's own content into the 26.04 trees and build an image.
#
# Everything here is a call into a script that already exists and is already
# parameterised by LIVE/INST, so the 26.04 build uses exactly the same code
# path as the 24.04 one. That is the point: two divergent pipelines would be
# two sets of bugs.
set -euo pipefail

export LIVE=/root/rootfs26
export INST=/root/install-rootfs26
OLD_LIVE=/root/rootfs
PORT=/root/port
ISO=/root/iso
CHPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

step() { echo; echo "===== $* ====="; }

step "1/7 Samsung firmware package (v1.4 + the board-id 255 fix)"
bash "$PORT/build_fw_pkg3.sh" 2>&1 | tail -12

step "2/7 kernel, modules and initramfs"
bash "$PORT/install_kernel.sh" 2>&1 | tail -12

step "3/7 cloud-init seed"
# This used to be an inline copy of install_cloudinit.sh's config block. Two
# copies of the same settings meant edits to the script were silently undone
# here: the apt pinning that stops cloud-init from replacing ports.ubuntu.com
# with the arm64-less archive.ubuntu.com went into the script, and this block
# overwrote it. One source of truth.
LIVE="$LIVE" bash "$PORT/install_cloudinit.sh" 2>&1 | tail -4

step "4/7 autoinstall + local repo"
# Take this from the repo, NOT from the 24.04 tree. $OLD_LIVE still carries the
# pre-reconciliation id (book3go-ubuntu-2604) that fix_rootfs.sh used to patch
# with a sed; that sed was the bug that broke the last image, and now that it
# is gone, copying from there would silently reintroduce the stale id.
cp "$PORT/autoinstall.yaml" "$LIVE/autoinstall.yaml"
# r114: no install-tree copy (nothing reads it; a stale r112 one shipped until r113)
chmod 644 "$LIVE/autoinstall.yaml"

step "5/7 userspace fixes from the real-hardware collections"
# tail -30 used to cut this off at section 6; sections 1-5 (including the
# cloud-init seed verifier) never appeared in the log even though they ran.
bash "$PORT/fix_rootfs.sh" "$LIVE" "$INST" 2>&1 | tail -80

step "6/7 sanity checks before we spend 20 minutes on squashfs"
fail=0
check() {  # check <description> <path>
    if [ -e "$2" ]; then echo "OK   $1"; else echo "FAIL $1 ($2)"; fail=1; fi
}
# Every one of these was, at some point, the thing that broke a boot.
check "ssh-keygen (subiquity dies without it)"   "$LIVE/usr/bin/ssh-keygen"
check "cloud-init"                               "$LIVE/usr/bin/cloud-init"
check "subiquity"                                "$LIVE/snap/subiquity/current"
check "casper init script"                       "$LIVE/usr/share/initramfs-tools/scripts/casper"
check "rmtfs"                                    "$LIVE/usr/bin/rmtfs"
check "curtin storage resolver guard"            "$LIVE/snap/subiquity/current/lib/python3.12/site-packages/curtin/block_meta.py"
check "LUN serial udev rule"                      "$LIVE/etc/udev/rules.d/59-book3go-serial-lun.rules"
check "initramfs LUN serial hook"                 "$LIVE/etc/initramfs-tools/hooks/book3go-serial-lun"
if grep -q 'book3go: reject ambiguous or path-mismatched serial resolution' \
    "$LIVE/snap/subiquity/current/lib/python3.12/site-packages/curtin/block_meta.py"; then
    echo "OK   curtin serial/path guard is in the shipped live snap"
else
    echo "FAIL curtin serial/path guard is absent from the shipped live snap"; fail=1
fi
for pkg in parted gdisk dosfstools; do
    if chroot "$LIVE" dpkg-query -W -f='${db:Status-Status}' "$pkg" 2>/dev/null | grep -qx installed; then
        echo "OK   live package $pkg"
    else
        echo "FAIL live package $pkg is missing"; fail=1
    fi
done
for pkg in parted gdisk dosfstools grub-efi-arm64 grub-efi-arm64-signed shim-signed efibootmgr; do
    if chroot "$INST" dpkg-query -W -f='${db:Status-Status}' "$pkg" 2>/dev/null | grep -qx installed; then
        echo "OK   target package $pkg"
    else
        echo "FAIL target package $pkg is missing"; fail=1
    fi
done
check "bluez (hciconfig was missing before)"     "$LIVE/usr/bin/bluetoothctl"
check "i2c-tools"                                "$LIVE/usr/sbin/i2cdetect"
check "modem firmware"                           "$LIVE/lib/firmware/qcom/sc7280/samsung/galaxybook3go/qcmpss7280.mbn"
check "wpss firmware"                            "$LIVE/lib/firmware/qcom/sc7280/samsung/galaxybook3go/wpss.mbn"
check "ath11k board data"                        "$LIVE/lib/firmware/ath11k/WCN6750/hw1.0/board-2.bin"
check "rtl_nic firmware"                         "$LIVE/lib/firmware/rtl_nic/rtl8153a-4.fw"
check "autoinstall"                              "$LIVE/autoinstall.yaml"
check "bluetooth patch firmware"                 "$LIVE/usr/lib/firmware/qca/msbtfw11.mbn"
check "regulatory.db"                            "$LIVE/usr/lib/firmware/regulatory.db"
check "wpa_supplicant"                           "$LIVE/usr/sbin/wpa_supplicant"
check "grub-probe (cloud-init wrote an empty install_devices without it)" "$INST/usr/sbin/grub-probe"
check "gpioinfo"                                 "$LIVE/usr/bin/gpioinfo"
check "sshd (the recovery path README 3.61.14 assumed existed)" "$LIVE/usr/sbin/sshd"
check "pvscan  (probert dies without it)"        "$LIVE/usr/sbin/pvscan"
check "ntfsresize (no Windows shrink without it)" "$LIVE/usr/sbin/ntfsresize"
check "mdadm"                                    "$LIVE/usr/sbin/mdadm"
check "dmidecode"                                "$LIVE/usr/sbin/dmidecode"
check "ntfsresize in target"                     "$INST/usr/sbin/ntfsresize"

# The installer server died with
#   AttributeError: 'SubiquityServer' object has no attribute 'snapdinfo'
# because filesystem.py dereferences it with no guard and this image has no
# snapd. There are TWO call sites; guarding only the one in the traceback
# would move the crash rather than remove it.
SUBIQ="$LIVE/snap/subiquity/current/lib/python3.12/site-packages/subiquity/server/controllers/filesystem.py"
if [ -f "$SUBIQ" ]; then
    if grep -q "await self.app.snapdinfo" "$SUBIQ"; then
        echo "FAIL subiquity has an unguarded app.snapdinfo dereference"; fail=1
    else
        echo "OK   subiquity snapdinfo guarded ($(grep -c '_sdi = getattr' "$SUBIQ") call sites)"
    fi
else
    echo "FAIL subiquity filesystem.py not found"; fail=1
fi
check "clock epoch stamp"                        "$LIVE/usr/lib/book3go-clock-epoch"

# cloud-init rewrote our arm64 apt sources to the x86 mirror on the last image,
# and the fix went missing once because stage 3 carried a second copy of the
# config block. Check the shipped file, not the script that writes it.
if grep -q "preserve_sources_list: true" "$LIVE/etc/cloud/cloud.cfg.d/99-book3go-live.cfg" 2>/dev/null    && grep -q "ports.ubuntu.com" "$LIVE/etc/cloud/cloud.cfg.d/99-book3go-live.cfg" 2>/dev/null; then
    echo "OK   cloud-init apt pinning present (ports.ubuntu.com preserved)"
else
    echo "FAIL cloud-init would rewrite apt sources to an arm64-less mirror"; fail=1
fi

# The image that shipped before this one died in yaml.safe_load() because a sed
# in fix_rootfs.sh dropped the `id:` key and left a literal 0x01 behind. The
# check above only proved the file EXISTED. Parse it.
for R in "$LIVE" "$INST"; do
    [ -f "$R/autoinstall.yaml" ] || continue
    if python3 - "$R/autoinstall.yaml" <<'PYEOF_AI'
import sys, yaml
p = sys.argv[1]
raw = open(p, 'rb').read()
bad = sorted({c for c in raw if c < 32 and c not in (9, 10, 13)})
if bad:
    sys.exit('control bytes %s' % [hex(c) for c in bad])
cfg = yaml.safe_load(raw.decode('utf-8'))
ai = (cfg or {}).get('autoinstall')
if not isinstance(ai, dict):
    sys.exit('no autoinstall mapping')
sid = ai.get('source', {}).get('id')
if not sid:
    sys.exit('autoinstall.source.id is missing')
print(sid)
PYEOF_AI
    then
        echo "OK   $R/autoinstall.yaml parses"
    else
        echo "FAIL $R/autoinstall.yaml is unusable"; fail=1
    fi
done

# ...and that the id it asks for is one the catalog actually offers. This is
# the bare, message-less KeyError from get_matching_source().
AI_ID=$(grep -E '^ *id:' "$LIVE/autoinstall.yaml" 2>/dev/null | head -1 | sed 's/.*: *//')
if grep -q "id: *$AI_ID" "$ISO/casper/install-sources.yaml" 2>/dev/null; then
    echo "OK   autoinstall source id '$AI_ID' exists in the catalog"
else
    echo "FAIL autoinstall asks for source id '$AI_ID', catalog does not offer it"; fail=1
fi
check "target kernel"                            "$INST/boot"
# qrtr-ns masked would stop rmtfs, which stops the modem -- see README 3.58.3
if [ -L "$LIVE/etc/systemd/system/qrtr-ns.service" ]; then
    echo "FAIL qrtr-ns is masked; that breaks rmtfs (Requires=) and the modem"; fail=1
else
    echo "OK   qrtr-ns not masked"
fi
# the BDF the device actually asks for
if python3 /root/qca-swiss-army-knife/tools/scripts/ath11k/ath11k-bdencoder \
     -i "$LIVE/lib/firmware/ath11k/WCN6750/hw1.0/board-2.bin" 2>/dev/null \
     | grep -q "BoardNames.*qmi-board-id=255"; then
    echo "OK   board-2.bin advertises qmi-board-id=255"
else
    echo "FAIL board-2.bin has no qmi-board-id=255; ath11k will not find a BDF"; fail=1
fi
[ "$fail" = 0 ] || { echo "aborting before the image build" >&2; exit 1; }

step "7/7 build the image"
bash "$PORT/rebuild_image.sh" 2>&1 | tail -25

echo
echo STAGE3_2604_DONE
