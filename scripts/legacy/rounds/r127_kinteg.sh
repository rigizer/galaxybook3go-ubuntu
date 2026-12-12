#!/bin/bash
# r127 kernel integration: msm.ko only. Kernel Image, deb, kernel/ (dpkg-owned) unchanged; the active msm is updates/msm/msm.ko (as since r119).
# Install new msm into updates/ of both trees, depmod, regenerate both initrds (msm is packed in them), casper/initrd.
set -euo pipefail
LIVE=/root/rootfs26 INST=/root/install-rootfs26 K=/root/kernel73 KREL=7.3.0-dirty R3=/root/r127 EV=/root/port/evidence/r127
NEWMSM=$K/drivers/gpu/drm/msm/msm.ko; CHPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
die() { echo "FAIL r127_kinteg: $*"; exit 1; }
m5() { md5sum < "$1" | cut -c1-32; }
[ "$(make -s -C $K ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- kernelrelease)" = $KREL ] || die kernelrelease
[ "$(modinfo -F vermagic $NEWMSM)" = "$(modinfo -F vermagic $INST/lib/modules/$KREL/updates/s2mm006.ko)" ] || die "msm vermagic"
for R in $LIVE $INST; do
  if [ ! -f $R3/kernel-before-$(basename $R).txt ]; then  # resume-safe: before-lists are taken once, on the untouched r126 tree
  [ "$(m5 $R/lib/modules/$KREL/updates/msm/msm.ko)" = "$(m5 $R3/msm.r126.ko)" ] || die "$R updates msm is not the r126 one before install"
  ( cd $R/lib/modules/$KREL/updates && find . -name '*.ko' | sort | xargs md5sum ) > $R3/updates-before-$(basename $R).txt
  ( cd $R/lib/modules/$KREL/kernel && find . -name '*.ko*' | sort | xargs md5sum ) > $R3/kernel-before-$(basename $R).txt
  fi
  grep -q "$(m5 $R3/msm.r126.ko)  ./msm/msm.ko" $R3/updates-before-$(basename $R).txt || die "$R before-list lacks r126 msm"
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
  rm -rf "$R/tmp/r127x"; cp $R/boot/initrd.img-$KREL $R/tmp/r127-ird
  chroot $R env PATH=$CHPATH unmkinitramfs /tmp/r127-ird /tmp/r127x >/dev/null 2>&1 || die "unmkinitramfs $R"
  y=$(find $R/tmp/r127x -path '*updates/msm/msm.ko' | head -1); [ -n "$y" ] && [ "$(m5 $y)" = "$(m5 $NEWMSM)" ] || die "initrd $R msm"
  x=$(find $R/tmp/r127x -path '*etc/modprobe.d/book3go-regdom.conf' | head -1); [ -n "$x" ] && grep -q 'ieee80211_regdom=KR' $x || die "regdom not in $R initrd"
  echo "OK $R: updates/msm/msm.ko $(m5 $NEWMSM), initrd has it"
  rm -rf "$R/tmp/r127x" "$R/tmp/r127-ird"
  for x in $R/run/reboot-required*; do [ -e $x ] && mv -f $x $R3/; done
  umount $R/dev/pts $R/dev $R/sys $R/proc 2>/dev/null || true
done
install -m 0644 $LIVE/boot/initrd.img-$KREL /root/iso/casper/initrd
cp $R3/updates-*.txt $EV/
echo R127_KINTEG_OK
