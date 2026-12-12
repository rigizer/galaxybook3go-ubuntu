#!/bin/bash
# r135 = r134 trees + VA-API driver fix (CHANGES 116: venus_drv_video.so 9268aa1b, patches 0003+0004 in /usr/local/src/venus-vaapi-patches/)
#   + LIVE /etc/modprobe.d/s2mm006.conf `options s2mm006 charger=1 dp=1 reset_pulses=1` (bus-powered monitor in the live session) + LIVE initramfs.
# Kernel and modules unchanged. Re-runnable: manifest.r134 is taken once.
set -euo pipefail
LIVE=/root/rootfs26 INST=/root/install-rootfs26 KREL=7.3.0-dirty R=/root/r135 EV=/root/port/evidence/r135 OV=/root/port/installed-overlay
CHPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
die() { echo "FAIL r135_finalize: $*"; exit 1; }
m5() { md5sum < "$1" | cut -c1-32; }
mkdir -p $R $EV
VA=$OV/vaapi-1440p-2026-10-25; SO=usr/lib/aarch64-linux-gnu/dri/venus_drv_video.so; PD=usr/local/src/venus-vaapi-patches
P3=0003-capture-from-cached-dma-heap.patch; P4=0004-cap-decode-size-1920.patch
[ "$(m5 $VA/venus_drv_video.so)" = 9268aa1b9d01eb0c2315cd2cc461fee5 ] || die "overlay .so is not 9268aa1b"
[ "$(m5 $VA/$P3)" = 640832f6894e6ae7b0d4f465b82bc366 ] && [ "$(m5 $VA/$P4)" = 3b6c2582350eac461875a53fe3cd70af ] || die "overlay patch md5 (== laptop 640832f6 / 3b6c2582)"
MF=$INST/usr/local/share/book3go/manifest.md5; [ -f $R/manifest.r134 ] || cp $MF $R/manifest.r134
for T in $INST $LIVE; do N=$(basename $T)
  [ -f $T/$SO ] || die "$N has no $SO to replace"
  install -m 0644 -o root -g root $VA/venus_drv_video.so $T/$SO
  install -D -m 0644 -o root -g root $VA/$P3 $T/$PD/$P3; install -m 0644 -o root -g root $VA/$P4 $T/$PD/$P4
  [ "$(ls $T/$PD | tr '\n' ' ')" = "0001-decode-pump-thread-and-startup-sync-no-green-frames.patch 0002-raise-surface-limit-to-256.patch $P3 $P4 " ] || die "$N patch dir"
  l=$(chroot $T env PATH=$CHPATH ldd /$SO 2>&1); echo "$l" | grep -q 'not found' && die "$N ldd .so"
  echo "OK $N: venus_drv_video.so 9268aa1b + patches 0003/0004"
done
# manifest: .so line updated, 0003/0004 lines added after 0002 (same form as the existing patch lines)
sed -i "s|^[0-9a-f]\{32\}  /$SO\$|$(m5 $INST/$SO)  /$SO|" $MF
for p in $P3 $P4; do grep -q "  /$PD/$p\$" $MF || echo "$(m5 $INST/$PD/$p)  /$PD/$p" >> $MF; done
# LIVE s2mm006.conf (INST has had it; same content since r134)
CONF=etc/modprobe.d/s2mm006.conf
install -D -m 0644 -o root -g root $INST/$CONF $LIVE/$CONF
[ "$(grep -v '^#' $LIVE/$CONF | grep .)" = "options s2mm006 charger=1 dp=1 reset_pulses=1" ] || die "LIVE conf content"
T=$LIVE; mountpoint -q $T/proc || mount -t proc proc $T/proc; mountpoint -q $T/sys || mount -t sysfs sysfs $T/sys
mountpoint -q $T/dev || mount --bind /dev $T/dev; mountpoint -q $T/dev/pts || mount --bind /dev/pts $T/dev/pts
chroot $T env PATH=$CHPATH update-initramfs -u -k $KREL 2>&1 | tail -1
rm -rf $T/tmp/r135x; cp $T/boot/initrd.img-$KREL $T/tmp/r135-ird
chroot $T env PATH=$CHPATH unmkinitramfs /tmp/r135-ird /tmp/r135x >/dev/null 2>&1 || die "unmkinitramfs LIVE"
c=$(find $T/tmp/r135x -path '*etc/modprobe.d/s2mm006.conf' -print -quit); k=$(find $T/tmp/r135x -name 's2mm006.ko*' -print -quit)
[ -n "$c" ] && cmp -s $c $T/$CONF || die "LIVE initrd lacks the new s2mm006.conf"
echo "LIVE initrd: s2mm006.conf present (reset_pulses=1); s2mm006.ko in initrd: ${k:+yes}${k:-no (module loads from the rootfs, conf applies there too)}" | tee $EV/live-initrd-s2mm006.txt
y=$(find $T/tmp/r135x -path '*updates/msm/msm.ko' -print -quit); [ -n "$y" ] && [ "$(m5 $y)" = 3977b578b25a9d926d41f2e9921ca864 ] || die "LIVE initrd msm"
rm -rf $T/tmp/r135x $T/tmp/r135-ird; for x in $T/run/reboot-required*; do [ -e $x ] && mv -f $x $R/; done
umount $T/dev/pts $T/dev $T/sys $T/proc 2>/dev/null || true
install -m 0644 $LIVE/boot/initrd.img-$KREL /root/iso/casper/initrd
mountpoint -q $INST/proc || mount -t proc proc $INST/proc; mountpoint -q $INST/dev || mount --bind /dev $INST/dev; mountpoint -q $INST/dev/pts || mount --bind /dev/pts $INST/dev/pts
set +e; chroot $INST env PATH=$CHPATH script -qec "/usr/local/sbin/book3go-postupdate-check --check" /dev/null > $EV/postupdate-check.txt 2>&1; rc=$?; set -e
umount $INST/dev/pts $INST/dev $INST/proc 2>/dev/null || true
cat $EV/postupdate-check.txt; [ $rc = 0 ] || die "postupdate-check rc=$rc"
diff $R/manifest.r134 $MF > $EV/manifest-diff.txt || true; cat $EV/manifest-diff.txt
[ "$(grep -c '^<' $EV/manifest-diff.txt)" = 1 ] && [ "$(grep -c '^>' $EV/manifest-diff.txt)" = 3 ] || die "manifest diff not (.so changed + 0003 + 0004 added)"
install -m 0644 $MF $OV/usr/local/share/book3go/manifest.md5
echo R135_FINALIZE_OK
