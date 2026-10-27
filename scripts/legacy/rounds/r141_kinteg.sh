#!/bin/bash
# r141 kernel integration (r133_kinteg.sh method): 2b kernel (r141_kbuild_b.sh) into both trees.
#  LIVE: deb payload (boot/ + lib/modules/KREL/kernel + modules.builtin*/order). INST: dpkg -i linux-image + headers 1.0 (held).
#  Both: the 18 updates/ files rebuilt with MODVERSIONS (msm, venus x3, q6apm-dai, snd-soc-sc8280xp, fastrpc, hid-book3go-kbd,
#  book3go-ec2, rfcomm, nft 7; s2mm006 v3.0 rebuilt from installed-overlay/charge-limit-2026-10-26/src = $R/mods-img/s2mm006.ko),
#  depmod, initramfs, casper vmlinuz/initrd, 3 offline repos. INST manifest: updates/ lines + /boot kernel lines.
set -euo pipefail
LIVE=/root/rootfs26 INST=/root/install-rootfs26 K=/root/kernel73 KREL=7.3.0-dirty R=/root/r141b EV=/root/port/evidence/r141 OUT=/root/r141b/mods
CHPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
die() { echo "FAIL r141_kinteg: $*"; exit 1; }
m5() { md5sum < "$1" | cut -c1-32; }
mkdir -p $EV
IM=$(m5 $K/arch/arm64/boot/Image); DEB=/root/linux-image-7.3.0-dirty_1.0_arm64.deb; HDEB=/root/linux-headers-7.3.0-dirty_1.0_arm64.deb
grep -q '^CONFIG_SECURITY_APPARMOR=y' $K/.config && grep -q '^CONFIG_MODVERSIONS=y' $K/.config || die "tree .config is not 2b"
[ "$IM" != 77b209a26c75588587ffbef12151f12a ] || die "Image is still r140"
cat $R/run*.log | grep -q R141_KBUILD_B_DONE || die "kbuild not done"
[ "$(modinfo -F version $R/mods-img/s2mm006.ko)" = 3.0 ] && readelf -S $R/mods-img/s2mm006.ko | grep -q __versions || die "image s2mm006 v3.0 (modversions) missing"
rm -rf $R/debx; dpkg-deb -x $DEB $R/debx
[ "$(zcat -f $R/debx/boot/vmlinuz-$KREL | md5sum | cut -c1-32)" = "$IM" ] || die "deb vmlinuz != Image"
MAP="msm.ko:msm/msm.ko venus-core.ko:venus-core.ko venus-dec.ko:venus-dec.ko venus-enc.ko:venus-enc.ko q6apm-dai.ko:q6apm-dai.ko snd-soc-sc8280xp.ko:snd-soc-sc8280xp.ko fastrpc.ko:fastrpc.ko hid-book3go-kbd.ko:hid-book3go-kbd.ko book3go-ec2.ko:book3go-ec2.ko rfcomm.ko:rfcomm.ko s2mm006.ko:s2mm006.ko"
for m in net/netfilter/nft_reject.ko net/netfilter/nft_reject_inet.ko net/netfilter/nft_log.ko net/ipv4/netfilter/nf_reject_ipv4.ko net/ipv4/netfilter/nft_reject_ipv4.ko net/ipv6/netfilter/nf_reject_ipv6.ko net/ipv6/netfilter/nft_reject_ipv6.ko; do MAP="$MAP nft/$m:$m"; done
src() { case $1 in s2mm006.ko) echo $R/mods-img/s2mm006.ko;; *) echo $OUT/$1;; esac; }
for R0 in $LIVE $INST; do N=$(basename $R0); U=$R0/lib/modules/$KREL/updates
  [ -f $R/updates-before-$N.txt ] || ( cd $U && find . -type f | sort | xargs md5sum ) > $R/updates-before-$N.txt
  [ "$(wc -l < $R/updates-before-$N.txt)" = 18 ] || die "$N updates/ before != 18 files"
done
echo "== LIVE: deb payload"
install -m 0644 $K/arch/arm64/boot/Image $LIVE/boot/vmlinuz-$KREL; cp $R/debx/boot/config-$KREL $R/debx/boot/System.map-$KREL $LIVE/boot/
rsync -a --delete $R/debx/lib/modules/$KREL/kernel/ $LIVE/lib/modules/$KREL/kernel/
for f in modules.builtin modules.builtin.modinfo modules.order; do [ -f $R/debx/lib/modules/$KREL/$f ] && cp $R/debx/lib/modules/$KREL/$f $LIVE/lib/modules/$KREL/; done
echo "== INST: dpkg -i"
mountpoint -q $INST/proc || mount -t proc proc $INST/proc; mountpoint -q $INST/sys || mount -t sysfs sysfs $INST/sys
mountpoint -q $INST/dev || mount --bind /dev $INST/dev; mountpoint -q $INST/dev/pts || mount --bind /dev/pts $INST/dev/pts
cp $DEB $HDEB $INST/tmp/
set +e; chroot $INST env PATH=$CHPATH DEBIAN_FRONTEND=noninteractive LC_ALL=C dpkg -i /tmp/$(basename $DEB) /tmp/$(basename $HDEB) > $EV/kinteg-dpkg.log 2>&1; rc=$?; set -e
rm -f $INST/tmp/$(basename $DEB) $INST/tmp/$(basename $HDEB); tail -3 $EV/kinteg-dpkg.log; [ $rc = 0 ] || die "INST dpkg rc=$rc"
install -m 0644 $K/arch/arm64/boot/Image $INST/boot/vmlinuz-$KREL
[ "$(m5 $INST/boot/vmlinuz-$KREL)" = "$IM" ] || die "INST vmlinuz"
chroot $INST env PATH=$CHPATH apt-mark hold linux-image-7.3.0-dirty linux-headers-7.3.0-dirty >/dev/null
[ "$(chroot $INST dpkg-query -W -f='${db:Status-Abbrev}' linux-image-7.3.0-dirty)" = "hi " ] || die "INST linux-image not held"
[ "$(readlink $INST/lib/modules/$KREL/build)" = /usr/src/linux-headers-$KREL ] && [ -f $INST/usr/src/linux-headers-$KREL/Makefile ] || die "INST headers/build link"
for R0 in $LIVE $INST; do N=$(basename $R0); U=$R0/lib/modules/$KREL/updates
  ( cd $R/debx/lib/modules/$KREL/kernel && find . -type f | sort | xargs md5sum ) | cmp -s - <( cd $R0/lib/modules/$KREL/kernel && find . -type f | sort | xargs md5sum ) || die "$N kernel/ != deb payload"
  for e in $MAP; do install -D -m 0644 $(src ${e%%:*}) $U/${e##*:}; done
  ( cd $U && find . -type f | sort | xargs md5sum ) > $R/updates-after-$N.txt
  [ "$(awk '{print $2}' $R/updates-after-$N.txt)" = "$(awk '{print $2}' $R/updates-before-$N.txt)" ] || die "$N updates/ file list changed"
  mountpoint -q $R0/proc || mount -t proc proc $R0/proc; mountpoint -q $R0/sys || mount -t sysfs sysfs $R0/sys
  mountpoint -q $R0/dev || mount --bind /dev $R0/dev; mountpoint -q $R0/dev/pts || mount --bind /dev/pts $R0/dev/pts
  chroot $R0 env PATH=$CHPATH depmod -a $KREL
  for m in msm venus_core q6apm_dai snd_soc_sc8280xp s2mm006 hid_book3go_kbd rfcomm fastrpc book3go_ec2 nft_log; do p=$(chroot $R0 env PATH=$CHPATH modinfo -k $KREL -n $m); case "$p" in */updates/*) ;; *) die "$N $m -> $p";; esac; done
  for f in $(find $R0/lib/modules/$KREL -name '*.ko*'); do v=$(modinfo -F vermagic $f); [ "$v" = "7.3.0-dirty SMP preempt mod_unload modversions aarch64" ] || die "vermagic $f"; done
  chroot $R0 env PATH=$CHPATH update-initramfs -u -k $KREL 2>&1 | tail -1
  rm -rf $R0/tmp/r141x; cp $R0/boot/initrd.img-$KREL $R0/tmp/r141-ird
  chroot $R0 env PATH=$CHPATH unmkinitramfs /tmp/r141-ird /tmp/r141x >/dev/null 2>&1 || die "unmkinitramfs $N"
  y=$(find $R0/tmp/r141x -path '*updates/msm/msm.ko' -print -quit); [ -n "$y" ] && [ "$(m5 $y)" = "$(m5 $OUT/msm.ko)" ] || die "initrd $N msm"
  y=$(find $R0/tmp/r141x -path '*kernel/drivers/*' -name '*.ko*' -print -quit); [ -n "$y" ] && cmp -s $y $R/debx/lib/modules/$KREL/${y#*lib/modules/$KREL/} || die "initrd $N kernel/ module is not from the new deb"
  echo "OK $N: updates/ 18 files rebuilt, initrd has new msm + kernel/ modules"
  rm -rf $R0/tmp/r141x $R0/tmp/r141-ird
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
MF=$INST/usr/local/share/book3go/manifest.md5; [ -f $R/manifest.r140 ] || cp $MF $R/manifest.r140
for e in $MAP; do p=/lib/modules/$KREL/updates/${e##*:}; grep -q "  $p\$" $MF || die "manifest lacks $p"; sed -i "s|^[0-9a-f]\{32\}  $p\$|$(m5 $INST$p)  $p|" $MF; done
for p in /boot/vmlinuz-$KREL /boot/config-$KREL /boot/System.map-$KREL /boot/initrd.img-$KREL; do grep -q "  $p\$" $MF && sed -i "s|^[0-9a-f]\{32\}  $p\$|$(m5 $INST$p)  $p|" $MF || true; done
diff $R/manifest.r140 $MF > $EV/kinteg-manifest-diff.txt || true
echo "manifest: $(grep -c "^>" $EV/kinteg-manifest-diff.txt) lines changed"
echo R141_KINTEG_OK
