#!/bin/bash
# r142 = r141 trees + fix_rootfs.sh step 9r142 (user decision 2026-10-28: all security on):
#   signed updates/ (18, sha512, r141 build key), s2mm006 v3.1 (signed 7c344933, laptop-verified with DP),
#   AppArmor enforce (no apparmor=0; Xorg/ibus-hangul profiles complain->enforce, fusermount3 local override),
#   lockdown=integrity (10-book3go.cfg; live grub.cfg), 42_book3go book3go-nolockdown entry, DP EDID override retired.
#   Then initramfs (msm in initrd is now the signed one), casper/initrd, INST manifest.
set -euo pipefail
LIVE=/root/rootfs26 INST=/root/install-rootfs26 KREL=7.3.0-dirty R=/root/r142 EV=/root/port/evidence/r142 OV=/root/port/installed-overlay PORT=/root/port
CHPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
die() { echo "FAIL r142_finalize: $*"; exit 1; }
m5() { md5sum < "$1" | cut -c1-32; }
mkdir -p $R $EV
[ -f $R/manifest.r141 ] || die "no saved r141 manifest ($R/manifest.r141 from the first r142 run)"
cp $R/manifest.r141 $EV/r141-manifest.md5
SKO=$OV/s2mm006-v3.1-2026-10-28/files/lib/modules/$KREL/updates/s2mm006.ko
[ "$(m5 $SKO)" = 7c344933e867b6d9c006346d7c1b0e65 ] && [ "$(modinfo -F version $SKO)" = 3.1 ] && [ -n "$(modinfo -F sig_id $SKO)" ] || die "overlay s2mm006 v3.1 signed"
sed -n '/^echo "== 9r142\./,/^echo FIX_ROOTFS_DONE/p' $PORT/fix_rootfs.sh | sed '$d' > $R/step-9r142.sh; cp $R/step-9r142.sh $EV/
grep -q mods-signed $R/step-9r142.sh || die "step 9r142 not the security version"
LIVE=$LIVE INST=$INST PORT=$PORT bash -euo pipefail $R/step-9r142.sh
MF=$INST/usr/local/share/book3go/manifest.md5
for T in $LIVE $INST; do N=$(basename $T)
  n=0; for f in $(find $T/lib/modules/$KREL -name '*.ko'); do [ -n "$(modinfo -F sig_id $f)" ] || { n=$((n+1)); echo "unsigned $f"; }; done; [ $n = 0 ] || die "$N $n unsigned modules"
  [ "$(find $T/lib/modules/$KREL/updates -type f | wc -l)" = 18 ] || die "$N updates/ count"
  grep -q "^GRUB_CMDLINE.*apparmor=0" $T/etc/default/grub.d/10-book3go.cfg && die "$N apparmor=0 still set"
  grep -qx 'GRUB_CMDLINE_LINUX="$GRUB_CMDLINE_LINUX lockdown=integrity"' $T/etc/default/grub.d/10-book3go.cfg || die "$N lockdown"
  ! grep -lq 'flags=([^)]*complain' $T/etc/apparmor.d/Xorg $T/etc/apparmor.d/usr.libexec.ibus-engine-hangul $T/etc/apparmor.d/usr.libexec.ibus-setup-hangul || die "$N complain flags left"
  for p in $(grep -l 'flags=([^)]*complain' $T/etc/apparmor.d/* 2>/dev/null); do die "$N complain profile $p"; done
  [ ! -e $T/usr/local/sbin/book3go-dp-edid-rb ] && [ ! -e $T/etc/udev/rules.d/99-book3go-dp-edid-rb.rules ] || die "$N dp-edid-rb left"
  mountpoint -q $T/proc || mount -t proc proc $T/proc; mountpoint -q $T/sys || mount -t sysfs sysfs $T/sys; mountpoint -q $T/dev || mount --bind /dev $T/dev
  chroot $T env PATH=$CHPATH update-initramfs -u -k $KREL 2>&1 | tail -1
  rm -rf $T/tmp/r142x; chroot $T env PATH=$CHPATH unmkinitramfs /boot/initrd.img-$KREL /tmp/r142x >/dev/null 2>&1 || die "unmkinitramfs $N"
  y=$(find $T/tmp/r142x -path '*updates/msm/msm.ko' -print -quit); [ -n "$y" ] && cmp -s $y /root/r142/mods-signed/msm.ko || die "$N initrd msm not signed copy"
  rm -rf $T/tmp/r142x; umount $T/dev $T/sys $T/proc 2>/dev/null || true
  echo "OK $N"
done
install -m 0644 $LIVE/boot/initrd.img-$KREL /root/iso/casper/initrd
cp $R/manifest.r141 $MF
for p in /usr/local/sbin/book3go-dp-edid-rb /usr/local/sbin/book3go-dp-edid-mode /etc/systemd/system/book3go-dp-edid-rb.service /etc/udev/rules.d/99-book3go-dp-edid-rb.rules /usr/lib/firmware/edid/zsl-zeuslap-rb144.bin; do sed -i "\|  $p\$|d" $MF; done
grep -q "^entry book3go-nolockdown " $INST/etc/grub.d/42_book3go && ! grep -q "^entry book3go-aa " $INST/etc/grub.d/42_book3go || die "INST 42_book3go not the r142 generator"
PATHS="$(cd $INST && find lib/modules/$KREL/updates -type f | sed 's|^|/|') $(cd $OV/r142-security-2026-10-28/files && find . -type f | sed 's|^\.||') /etc/grub.d/42_book3go /boot/initrd.img-$KREL"
for p in $PATHS; do s=$(m5 $INST$p); if grep -q "  $p\$" $MF; then sed -i "s|^[0-9a-f]\{32\}  $p\$|$s  $p|" $MF; else echo "$s  $p" >> $MF; fi; done
diff $R/manifest.r141 $MF > $EV/manifest-diff.txt || true; cat $EV/manifest-diff.txt | head -60
( cd $INST && md5sum -c --quiet <(sed 's|  /|  ./|' $MF) ) || die "manifest md5"
install -m 0644 $MF $OV/usr/local/share/book3go/manifest.md5
echo R142_FINALIZE_OK
