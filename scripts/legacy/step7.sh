#!/bin/bash
# Step 7: make the INSTALLED kernel identical to the LIVE one.
#
# Before this, /opt/local-repo carried a kernel deb from a separate build whose
# .config differed in 87 options -- including CONFIG_DRM_SIMPLEDRM and
# CONFIG_SYSFB_SIMPLEFB being unset. simpledrm is the only display path that
# works on this machine, so a successful install produced a laptop that booted
# to a black screen. curtin apt-installs the package named in
# install-sources.yaml on top of the squashfs, so the deb wins over whatever
# install_kernel.sh put in the tree.
set -euo pipefail

I=/root/install-rootfs26
L=/root/rootfs26
REPO_SRC=/root/local-repo
REPO_INST="$I/opt/local-repo"
# The live stick has its own offline repo, wired up by
# /etc/apt/sources.list.d/local-kernel.list -> file:///var/lib/local-repo.
# It was NOT in the swap loop below for three rounds, so it still served the
# round-89 DTB (1.3) and a kernel deb built 17 hours before the one that
# ships -- same release string, same package version, different modules.
# Any apt operation on the live system would have reverted the devicetree and
# the accel fix with nothing to make that visible.
REPO_LIVE="$L/var/lib/local-repo"
KREL=$(make -s -C /root/kernel ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- kernelrelease)
IMG_DEB=/root/linux-image-${KREL}_1.0_arm64.deb
HDR_DEB=/root/linux-headers-${KREL}_1.0_arm64.deb

echo "KREL = $KREL"
[ -f "$IMG_DEB" ] || { echo "FAIL $IMG_DEB missing"; exit 1; }

echo
echo "=== 7-0. does the deb's config MATCH the live kernel? ==="
# This is the assertion the whole step exists for. Compare the config shipped
# inside the deb against the one the live kernel was built from.
rm -rf /tmp/debchk && mkdir -p /tmp/debchk && cd /tmp/debchk
dpkg-deb -x "$IMG_DEB" . 2>/dev/null
DC=$(find . -name "config-*" | head -1)
[ -n "$DC" ] || { echo "FAIL no config in the deb"; exit 1; }
n=$(diff <(grep -E "^CONFIG_" "$DC" | sort) \
         <(grep -E "^CONFIG_" /root/kernel/.config | sort) | grep -c "^[<>]" || true)
echo "config lines differing from the live kernel: $n"
if [ "$n" -ne 0 ]; then
    echo "FAIL the deb is NOT the same build as the live kernel"
    diff <(grep -E "^CONFIG_" "$DC" | sort) <(grep -E "^CONFIG_" /root/kernel/.config | sort) | head -20
    exit 1
fi
echo "OK   byte-identical config -- installed kernel == live kernel"
for k in DRM_SIMPLEDRM SYSFB_SIMPLEFB PSTORE_RAM PSTORE_CONSOLE ZRAM ATH11K_DEBUG; do
    printf '  %-18s %s\n' "$k" "$(grep -E "^CONFIG_$k=|^# CONFIG_$k is not set" "$DC" | head -1)"
done
cd /root && rm -rf /tmp/debchk

echo
echo "=== 7a. fix the dpkg registration in the installer tree ==="
echo "-- before --"
chroot "$I" dpkg-query -W -f='${Package}\n' 2>/dev/null | grep -E '^linux-(image|headers)-[0-9]' || echo "  (none)"

# The old package's files are already gone (install_kernel.sh removed them), so
# purge cannot run its own removal scripts cleanly -- force the database edit.
for p in $(chroot "$I" dpkg-query -W -f='${Package}\n' 2>/dev/null \
           | grep -E '^linux-(image|headers)-[0-9]' | grep -v "$KREL" || true); do
    echo "  purging stale registration: $p"
    chroot "$I" dpkg --purge --force-all "$p" >/dev/null 2>&1 || true
done

cp -f "$IMG_DEB" "$I/tmp/" && cp -f "$HDR_DEB" "$I/tmp/" 2>/dev/null || true
chroot "$I" env DEBIAN_FRONTEND=noninteractive \
    dpkg -i --force-confnew "/tmp/$(basename "$IMG_DEB")" 2>&1 | tail -4 || true
rm -f "$I"/tmp/linux-*.deb

echo "-- after --"
chroot "$I" dpkg-query -W -f='${Package}\n' 2>/dev/null | grep -E '^linux-(image|headers)-[0-9]' || echo "  (none)"

echo
echo "=== 7b. rebuild the DTB package for this KREL ==="
# /boot/dtb-<KREL> is what the installed system's grub/flash-kernel expects.
# The old package hardcoded the rc2 name, so after a bump the target would have
# a DTB for a kernel that is no longer there.
# r111: the package also carries /boot/dtbs/ with the modem and the
# modem-audio-rtc blobs for the installed GRUB entries book3go-modem and
# book3go-full (/etc/grub.d/42_book3go, fix_rootfs.sh 9v2; installed-overlay/
# CHANGES.md steps 5 and 13). The late-command `apt-get install -y
# linux-dtb-galaxybook3go` therefore lands them on the installed disk, and its
# update-grub then sees them. They are compiled here from $PORT, the same
# sources rebuild_image.sh step 1 compiles, because step 7 runs before
# rebuild_image.sh and the kernel tree may still hold last round's variants.
# Version 2.1: a new payload under an old version is how 1.3 went stale.
DTBVER=2.2
DTBDEB=/root/linux-dtb-galaxybook3go_${DTBVER}_arm64.deb
PORT=${PORT:-/root/port}
KD=/root/kernel/arch/arm64/boot/dts/qcom
DTS=sc7280-samsung-galaxybook3go
cp "$PORT/$DTS.dts" "$KD/"
# r111: + the merged default chgled (DP audio), its fallback chgled-nodp and
# the plain typec safety blob, with the typec/spk3b chain they include.
for v in modem modem-audio modem-audio-rtc modem-audio-rtc-typec modem-audio-rtc-typec-spk3b chgled-nodp chgled; do cp "$PORT/$DTS-$v.dts" "$KD/"; done
for o in "$PORT"/*-overlay.dtsi; do [ -f "$o" ] && cp "$o" "$KD/"; done
for v in modem modem-audio-rtc modem-audio-rtc-typec chgled-nodp chgled; do
    make -s -C /root/kernel ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- "qcom/$DTS-$v.dtb"
    got=$(fdtget -t s "$KD/$DTS-$v.dtb" / book3go,dtb-name 2>/dev/null || true)
    [ "$got" = "$v" ] || { echo "FAIL $DTS-$v.dtb names itself '$got', want '$v'"; exit 1; }
done
PKG=/tmp/dtbpkg
rm -rf "$PKG"; mkdir -p "$PKG/DEBIAN" "$PKG/boot/dtbs"
cp /root/kernel/arch/arm64/boot/dts/qcom/sc7280-samsung-galaxybook3go.dtb \
   "$PKG/boot/dtb-$KREL"
for v in modem modem-audio-rtc modem-audio-rtc-typec chgled-nodp chgled; do cp "$KD/$DTS-$v.dtb" "$PKG/boot/dtbs/"; done
cat > "$PKG/DEBIAN/control" <<EOF
Package: linux-dtb-galaxybook3go
Version: $DTBVER
Architecture: arm64
Maintainer: book3go-port <root@localhost>
Section: kernel
Priority: optional
Description: Device tree blob for Samsung Galaxy Book3 Go (SC7280)
 Installs /boot/dtb-$KREL for the board device tree built alongside
 the linux-image package of the same kernel release, and /boot/dtbs/
 (chgled default, chgled-nodp, typec, modem-audio-rtc, modem) for the
 installed GRUB entries generated by /etc/grub.d/42_book3go.
EOF
dpkg-deb --build --root-owner-group "$PKG" "$DTBDEB" >/dev/null
dpkg-deb -c "$DTBDEB" | sed 's/^/  /'
# r111: list once; `dpkg-deb -c | grep -q` under pipefail dies of SIGPIPE when
# grep exits early (it did at the 2nd of 5 blobs).
DEBLIST=$(dpkg-deb -c "$DTBDEB")
for v in modem modem-audio-rtc modem-audio-rtc-typec chgled-nodp chgled; do
    printf '%s
' "$DEBLIST" | grep -q "\./boot/dtbs/$DTS-$v.dtb\$" || { echo "FAIL $DTBDEB lacks boot/dtbs/$DTS-$v.dtb"; exit 1; }
done
rm -rf "$PKG"

echo
echo "=== 7c. swap the repos: drop every deb for another kernel release ==="
for REPO in "$REPO_SRC" "$REPO_INST" "$REPO_LIVE"; do
    [ -d "$REPO" ] || continue
    echo "-- $REPO --"
    for f in "$REPO"/linux-image-*.deb "$REPO"/linux-headers-*.deb "$REPO"/linux-dtb-galaxybook3go_*.deb; do
        [ -e "$f" ] || continue
        case "$(basename "$f")" in
            *"$KREL"*|"$(basename "$DTBDEB")") continue ;;
        esac
        echo "  removing $(basename "$f")"
        rm -f "$f"
    done
    cp -f "$IMG_DEB" "$HDR_DEB" "$DTBDEB" "$REPO/"
    ( cd "$REPO" && dpkg-scanpackages -m . /dev/null > Packages 2>/dev/null \
      && gzip -9 -c Packages > Packages.gz )
    echo "  now: $(ls -1 "$REPO"/*.deb | wc -l) debs, $(du -sh "$REPO" | cut -f1)"
done

echo
echo "=== VERIFY: read the indexes back ==="
# apt caches the index it last read under a mangled name. Leaving the round-89
# copy there means apt keeps describing the repo it no longer has.
rm -f "$L/var/lib/apt/lists/_var_lib_local-repo_._Packages" \
      "$I/var/lib/apt/lists/_opt_local-repo_._Packages" 2>/dev/null || true

for REPO in "$REPO_SRC" "$REPO_INST" "$REPO_LIVE"; do
    [ -f "$REPO/Packages" ] || continue
    echo "-- $REPO --"
    grep -E "^Package: (linux-image|linux-headers|linux-dtb|grub-efi-arm64|shim-signed|efibootmgr)" "$REPO/Packages" | sed 's/^/  /'
    # Name the DTB version and prove the deb's dtb is the one that boots.
    for d in "$REPO"/linux-dtb-galaxybook3go_*.deb; do
        [ -e "$d" ] || continue
        echo "  $(basename "$d")"
        t=$(mktemp -d); dpkg-deb -x "$d" "$t"
        a=$(sha256sum "$t/boot/dtb-$KREL" 2>/dev/null | cut -c1-16)
        b=$(sha256sum /root/iso/casper/sc7280-samsung-galaxybook3go.dtb 2>/dev/null | cut -c1-16)
        if [ -n "$a" ] && [ "$a" = "$b" ]; then
            echo "    OK   its dtb matches casper/ ($a)"
        else
            echo "    FAIL its dtb is $a, casper/ is $b"
        fi
        rm -rf "$t"
    done
done
