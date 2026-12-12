#!/bin/bash
# r133 kernel integration: MGLRU kernel (r133_kbuild.sh) into both trees.
#  LIVE: deb payload (boot/ files + lib/modules/KREL/kernel + modules.builtin*/order) copied in (LIVE never had the deb dpkg-installed).
#  INST: dpkg -i the rebuilt linux-image 1.0 (same version, held) in the chroot.
#  Both: the 9 updates/ modules from /root/r133/mods, depmod, initramfs; casper/vmlinuz + casper/initrd; 3 offline repos (image/headers/libc-dev) + Packages(.gz) via dpkg-scanpackages -m.
#  INST manifest.md5: only the updates/ lines change (md5 of the new modules).
set -euo pipefail
LIVE=/root/rootfs26 INST=/root/install-rootfs26 K=/root/kernel73 KREL=7.3.0-dirty R=/root/r133 EV=/root/port/evidence/r133 OUT=/root/r133/mods
CHPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
die() { echo "FAIL r133_kinteg: $*"; exit 1; }
m5() { md5sum < "$1" | cut -c1-32; }
mkdir -p $EV
IM=$(m5 $K/arch/arm64/boot/Image); DEB=/root/linux-image-7.3.0-dirty_1.0_arm64.deb
grep -q '^CONFIG_LRU_GEN_ENABLED=y' $K/.config || die "tree .config lacks LRU_GEN_ENABLED"
[ "$IM" != d14e99521db28446e90cd813ac9f9fd6 ] || die "Image is still r132"
grep -q R133_KBUILD_DONE /root/r133-kbuild.out || die "kbuild not done"
rm -rf $R/debx; dpkg-deb -x $DEB $R/debx
[ "$(zcat $R/debx/boot/vmlinuz-$KREL | md5sum | cut -c1-32)" = "$IM" ] || die "deb vmlinuz (gzip) != Image"
MODS="msm/msm.ko venus-core.ko venus-dec.ko venus-enc.ko q6apm-dai.ko snd-soc-sc8280xp.ko s2mm006.ko hid-book3go-kbd.ko rfcomm.ko"
for R0 in $LIVE $INST; do N=$(basename $R0); U=$R0/lib/modules/$KREL/updates
  [ -f $R/updates-before-$N.txt ] || ( cd $U && find . -name '*.ko' | sort | xargs md5sum ) > $R/updates-before-$N.txt
  [ "$(wc -l < $R/updates-before-$N.txt)" = 9 ] || die "$N updates/ before != 9 modules"
done
echo "== LIVE: deb payload"
install -m 0644 $K/arch/arm64/boot/Image $LIVE/boot/vmlinuz-$KREL; cp $R/debx/boot/config-$KREL $R/debx/boot/System.map-$KREL $LIVE/boot/
rsync -a --delete $R/debx/lib/modules/$KREL/kernel/ $LIVE/lib/modules/$KREL/kernel/
for f in modules.builtin modules.builtin.modinfo modules.order; do [ -f $R/debx/lib/modules/$KREL/$f ] && cp $R/debx/lib/modules/$KREL/$f $LIVE/lib/modules/$KREL/; done
echo "== INST: dpkg -i"
mountpoint -q $INST/proc || mount -t proc proc $INST/proc; mountpoint -q $INST/sys || mount -t sysfs sysfs $INST/sys
mountpoint -q $INST/dev || mount --bind /dev $INST/dev; mountpoint -q $INST/dev/pts || mount --bind /dev/pts $INST/dev/pts
cp $DEB $INST/tmp/
set +e; chroot $INST env PATH=$CHPATH DEBIAN_FRONTEND=noninteractive LC_ALL=C dpkg -i /tmp/$(basename $DEB) > $EV/kinteg-dpkg.log 2>&1; rc=$?; set -e
rm -f $INST/tmp/$(basename $DEB); tail -3 $EV/kinteg-dpkg.log; [ $rc = 0 ] || die "INST dpkg rc=$rc"
install -m 0644 $K/arch/arm64/boot/Image $INST/boot/vmlinuz-$KREL  # deb ships Image.gz; trees and laptop boot the uncompressed Image (as r125)
[ "$(m5 $INST/boot/vmlinuz-$KREL)" = "$IM" ] || die "INST vmlinuz"
chroot $INST env PATH=$CHPATH apt-mark hold linux-image-7.3.0-dirty >/dev/null; [ "$(chroot $INST dpkg-query -W -f='${db:Status-Abbrev}' linux-image-7.3.0-dirty)" = "hi " ] || die "INST linux-image not held"
for R0 in $LIVE $INST; do N=$(basename $R0); U=$R0/lib/modules/$KREL/updates
  ( cd $R/debx/lib/modules/$KREL/kernel && find . -type f | sort | xargs md5sum ) | cmp -s - <( cd $R0/lib/modules/$KREL/kernel && find . -type f | sort | xargs md5sum ) || die "$N kernel/ != deb payload"
  for m in $MODS; do install -D -m 0644 $OUT/$(basename $m) $U/$m; done
  ( cd $U && find . -name '*.ko' | sort | xargs md5sum ) > $R/updates-after-$N.txt
  [ "$(awk '{print $2}' $R/updates-after-$N.txt)" = "$(awk '{print $2}' $R/updates-before-$N.txt)" ] || die "$N updates/ file list changed"
  mountpoint -q $R0/proc || mount -t proc proc $R0/proc; mountpoint -q $R0/sys || mount -t sysfs sysfs $R0/sys
  mountpoint -q $R0/dev || mount --bind /dev $R0/dev; mountpoint -q $R0/dev/pts || mount --bind /dev/pts $R0/dev/pts
  chroot $R0 env PATH=$CHPATH depmod -a $KREL
  for m in msm venus_core q6apm_dai snd_soc_sc8280xp s2mm006 hid_book3go_kbd rfcomm; do p=$(chroot $R0 env PATH=$CHPATH modinfo -k $KREL -n $m); case "$p" in */updates/*) ;; *) die "$N $m -> $p";; esac; done
  for f in $(find $R0/lib/modules/$KREL -name '*.ko*'); do v=$(modinfo -F vermagic $f); [ "$v" = "7.3.0-dirty SMP preempt mod_unload aarch64" ] || die "vermagic $f"; done
  chroot $R0 env PATH=$CHPATH update-initramfs -u -k $KREL 2>&1 | tail -1
  rm -rf $R0/tmp/r133x; cp $R0/boot/initrd.img-$KREL $R0/tmp/r133-ird
  chroot $R0 env PATH=$CHPATH unmkinitramfs /tmp/r133-ird /tmp/r133x >/dev/null 2>&1 || die "unmkinitramfs $N"
  y=$(find $R0/tmp/r133x -path '*updates/msm/msm.ko' -print -quit); [ -n "$y" ] && [ "$(m5 $y)" = "$(m5 $OUT/msm.ko)" ] || die "initrd $N msm"
  x=$(find $R0/tmp/r133x -path '*etc/modprobe.d/book3go-regdom.conf' -print -quit); [ -n "$x" ] && grep -q 'ieee80211_regdom=KR' $x || die "regdom not in $N initrd"
  y=$(find $R0/tmp/r133x -path '*kernel/drivers/*' -name '*.ko*' -print -quit); [ -n "$y" ] && cmp -s $y $R/debx/lib/modules/$KREL/${y#*lib/modules/$KREL/} || die "initrd $N kernel/ module is not from the new deb"
  echo "OK $N: updates/ 9 modules, initrd has new msm + kernel/ modules"
  rm -rf $R0/tmp/r133x $R0/tmp/r133-ird
  for x in $R0/run/reboot-required*; do [ -e $x ] && mv -f $x $R/; done
  umount $R0/dev/pts $R0/dev $R0/sys $R0/proc 2>/dev/null || true
done
cp $R/updates-*.txt $EV/
install -m 0644 $LIVE/boot/vmlinuz-$KREL /root/iso/casper/vmlinuz
install -m 0644 $LIVE/boot/initrd.img-$KREL /root/iso/casper/initrd
echo "== offline repos"
for repo in /root/local-repo $INST/opt/local-repo $LIVE/var/lib/local-repo; do
  for d in linux-image-7.3.0-dirty_1.0_arm64.deb linux-headers-7.3.0-dirty_1.0_arm64.deb linux-libc-dev_1.0_arm64.deb; do cp /root/$d $repo/$d; done
  ( cd $repo && dpkg-scanpackages -m . > Packages 2>/dev/null && gzip -9nc Packages > Packages.gz )
  grep -q "^MD5sum: $(m5 $DEB)" $repo/Packages || die "$repo Packages lacks new image md5"
  echo "OK $repo: $(ls $repo/*.deb | wc -l) debs"
done
MF=$INST/usr/local/share/book3go/manifest.md5; cp $MF $R/manifest.r132
for m in $MODS; do p=/lib/modules/$KREL/updates/$m; grep -q "  $p\$" $MF || die "manifest lacks $p"; sed -i "s|^[0-9a-f]\{32\}  $p\$|$(m5 $INST$p)  $p|" $MF; done
diff $R/manifest.r132 $MF > $EV/kinteg-manifest-diff.txt || true
echo "manifest: $(grep -c "^>" $EV/kinteg-manifest-diff.txt) module lines changed"
echo R133_KINTEG_OK
