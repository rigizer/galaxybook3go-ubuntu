#!/bin/bash
# r131 kernel integration (from r131_kinteg.sh): msm.ko only, 0018+0019 build af920993 replaces dc8e521c. Kernel Image, deb, kernel/ (dpkg-owned) unchanged; the active msm is updates/msm/msm.ko (as since r119).
# Install new msm into updates/ of both trees, depmod, regenerate both initrds (msm is packed in them), casper/initrd.
set -euo pipefail
LIVE=/root/rootfs26 INST=/root/install-rootfs26 K=/root/kernel73 KREL=7.3.0-dirty R3=/root/r131-msm-bpp EV=/root/port/evidence/r131
NEWMSM=$K/drivers/gpu/drm/msm/msm.ko; CHPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
die() { echo "FAIL r131_kinteg: $*"; exit 1; }
m5() { md5sum < "$1" | cut -c1-32; }
[ "$(m5 $NEWMSM)" = af9209937ecb1a7bae018f853985798c ] || die "tree msm.ko is not af920993"
[ "$(m5 $R3/msm.before.ko)" = dc8e521c0fb21d7fe4c0c9f78ed4ab67 ] || die "reference msm.before.ko is not dc8e521c"
mkdir -p $EV
[ "$(make -s -C $K ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- kernelrelease)" = $KREL ] || die kernelrelease
[ "$(modinfo -F vermagic $NEWMSM)" = "$(modinfo -F vermagic $INST/lib/modules/$KREL/updates/s2mm006.ko)" ] || die "msm vermagic"
for R in $LIVE $INST; do
  if [ ! -f $R3/kernel-before-$(basename $R).txt ]; then  # resume-safe: before-lists are taken once, on the untouched r130 tree
  [ "$(m5 $R/lib/modules/$KREL/updates/msm/msm.ko)" = "$(m5 $R3/msm.before.ko)" ] || die "$R updates msm is not the r130 (dc8e521c) one before install"
  ( cd $R/lib/modules/$KREL/updates && find . -name '*.ko' | sort | xargs md5sum ) > $R3/updates-before-$(basename $R).txt
  ( cd $R/lib/modules/$KREL/kernel && find . -name '*.ko*' | sort | xargs md5sum ) > $R3/kernel-before-$(basename $R).txt
  fi
  grep -q "$(m5 $R3/msm.before.ko)  ./msm/msm.ko" $R3/updates-before-$(basename $R).txt || die "$R before-list lacks r130 msm"
  mountpoint -q $R/proc || mount -t proc proc $R/proc; mountpoint -q $R/sys || mount -t sysfs sysfs $R/sys
  mountpoint -q $R/dev || mount --bind /dev $R/dev; mountpoint -q $R/dev/pts || mount --bind /dev/pts $R/dev/pts
  install -D -m 0644 $NEWMSM $R/lib/modules/$KREL/updates/msm/msm.ko
  chroot $R env PATH=$CHPATH depmod -a $KREL
  p=$(chroot $R env PATH=$CHPATH modinfo -k $KREL -n msm); case "$p" in */updates/msm/msm.ko) ;; *) die "$R msm -> $p";; esac
  ( cd $R/lib/modules/$KREL/updates && find . -name '*.ko' | sort | xargs md5sum ) > $R3/updates-after-$(basename $R).txt
  d=$(diff $R3/updates-before-$(basename $R).txt $R3/updates-after-$(basename $R).txt | grep '^[<>]' | awk '{print $1, $3}' | tr '\n' ' ' || true)
  [ "$d" = "< ./msm/msm.ko > ./msm/msm.ko " ] || die "$R updates diff not msm-only: $d"
  ( cd $R/lib/modules/$KREL/kernel && find . -name '*.ko*' | sort | xargs md5sum ) | cmp -s - $R3/kernel-before-$(basename $R).txt || die "$R kernel/ changed"
  chroot $R env PATH=$CHPATH update-initramfs -u -k $KREL 2>&1 | tail -2
  rm -rf "$R/tmp/r131x"; cp $R/boot/initrd.img-$KREL $R/tmp/r131-ird
  chroot $R env PATH=$CHPATH unmkinitramfs /tmp/r131-ird /tmp/r131x >/dev/null 2>&1 || die "unmkinitramfs $R"
  y=$(find $R/tmp/r131x -path '*updates/msm/msm.ko' | head -1); [ -n "$y" ] && [ "$(m5 $y)" = "$(m5 $NEWMSM)" ] || die "initrd $R msm"
  x=$(find $R/tmp/r131x -path '*etc/modprobe.d/book3go-regdom.conf' | head -1); [ -n "$x" ] && grep -q 'ieee80211_regdom=KR' $x || die "regdom not in $R initrd"
  echo "OK $R: updates/msm/msm.ko $(m5 $NEWMSM), initrd has it"
  rm -rf "$R/tmp/r131x" "$R/tmp/r131-ird"
  for x in $R/run/reboot-required*; do [ -e $x ] && mv -f $x $R3/; done
  umount $R/dev/pts $R/dev $R/sys $R/proc 2>/dev/null || true
done
install -m 0644 $LIVE/boot/initrd.img-$KREL /root/iso/casper/initrd
cp $R3/updates-*.txt $EV/
echo R131_KINTEG_OK
