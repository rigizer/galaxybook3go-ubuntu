#!/bin/bash
# r140 = r139 trees + fix_rootfs.sh step 9r140 (run from fix_rootfs.sh itself, extracted by sed):
#   s2mm006.ko v3.0 charge limit (db672a40, CHANGES 130), book3go-ec2.ko (a1787463) + /etc/modules-load.d/book3go-ec2.conf (131),
#   airplane mode -> modem (book3go-modem@book3go v4, book3go-modem-state airplane-on/off, 2 units, polkit; 132),
#   "충전 한도" QS item (book3go-charge@book3go, book3go-charge-limit helper, template unit, polkit; 133),
#   dconf default enabled-extensions += book3go-charge@book3go. Charge limit default OFF (no modprobe.d conf).
# INST manifest: s2mm006 line replaced, the other paths replaced/added. No kernel Image / DTB change.
# initrds: s2mm006.ko / book3go-ec2.ko must not be packed (checked); if they are, this script stops.
set -euo pipefail
LIVE=/root/rootfs26 INST=/root/install-rootfs26 KREL=7.3.0-dirty R=/root/r140 EV=/root/port/evidence/r140 OV=/root/port/installed-overlay PORT=/root/port
CHPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
die() { echo "FAIL r140_finalize: $*"; exit 1; }
m5() { md5sum < "$1" | cut -c1-32; }
mkdir -p $R $EV
SKO=$OV/charge-limit-2026-10-26/files/lib/modules/$KREL/updates/s2mm006.ko
EKO=$OV/fn-hotkeys-ec2-2026-10-26/files/lib/modules/$KREL/updates/book3go-ec2.ko
[ "$(m5 $SKO)" = db672a40b61f58cfeb819919d3673eab ] || die "s2mm006 v3.0 md5"
[ "$(m5 $EKO)" = a17874638dec10cac8f1c8b889664725 ] || die "book3go-ec2 md5"
for k in $SKO $EKO; do [ "$(modinfo -F vermagic $k)" = "7.3.0-dirty SMP preempt mod_unload aarch64" ] || die "vermagic $k"; done
[ "$(modinfo -F version $SKO)" = 3.0 ] || die "s2mm006 version"
# initrds must not pack the two modules (they load from updates/ in the squashfs)
for T in $LIVE $INST; do src=$T/boot/initrd.img-$KREL
  rm -rf $T/tmp/r140irx; mkdir -p $T/tmp/r140irx; chroot $T env PATH=$CHPATH unmkinitramfs /boot/initrd.img-$KREL /tmp/r140irx >/dev/null 2>&1 || die "unmkinitramfs $src"
  n=$(find $T/tmp/r140irx -name 's2mm006.ko*' -o -name 'book3go-ec2.ko*' | wc -l); [ $n = 0 ] || die "$src packs s2mm006/book3go-ec2 ($n): initrd needs regenerating"
  nt=$(find $T/tmp/r140irx -name "*.ko*" | wc -l); [ $nt -gt 10 ] || die "$src only $nt .ko unpacked"; echo "OK $src: $nt .ko, no s2mm006/book3go-ec2 inside"; rm -rf $T/tmp/r140irx
done
MF=$INST/usr/local/share/book3go/manifest.md5; [ -f $R/manifest.r139 ] || cp $MF $R/manifest.r139; cp $R/manifest.r139 $EV/r139-manifest.md5
# --- run fix_rootfs.sh step 9r140 verbatim
sed -n '/^echo "== 9r140\./,/^echo FIX_ROOTFS_DONE/p' $PORT/fix_rootfs.sh | sed '$d' > $R/step-9r140.sh
grep -q 'book3go-charge-limit.conf' $R/step-9r140.sh || die "step 9r140 not found in fix_rootfs.sh"
cp $R/step-9r140.sh $EV/
LIVE=$LIVE INST=$INST PORT=$PORT bash -euo pipefail $R/step-9r140.sh
# --- checks in both trees
PATHS="/lib/modules/$KREL/updates/s2mm006.ko /lib/modules/$KREL/updates/book3go-ec2.ko /etc/modules-load.d/book3go-ec2.conf /etc/dconf/db/local.d/30-book3go-user-defaults"
for d in airplane-modem-2026-10-27 charge-limit-ui-2026-10-27; do PATHS="$PATHS $(cd $OV/$d && find etc usr -type f | sed 's|^|/|' | sort | tr '\n' ' ')"; done
echo "$PATHS" | tr ' ' '\n' | grep . > $EV/r140-paths.txt
for T in $INST $LIVE; do N=$(basename $T)
  for m in s2mm006 book3go-ec2; do [ "$(chroot $T env PATH=$CHPATH modinfo -k $KREL -n $m)" = /lib/modules/$KREL/updates/$m.ko ] || die "$N modinfo -n $m"; done
  [ "$(m5 $T/lib/modules/$KREL/updates/s2mm006.ko)" = db672a40b61f58cfeb819919d3673eab ] || die "$N s2mm006"
  [ ! -e $T/etc/modprobe.d/book3go-charge-limit.conf ] || die "$N charge-limit conf present"
  [ "$(grep -v '^#' $T/etc/modprobe.d/s2mm006.conf | grep .)" = "options s2mm006 charger=1 dp=1 reset_pulses=1" ] || die "$N s2mm006.conf changed"
  [ -x $T/usr/local/sbin/book3go-charge-limit ] && [ -x $T/usr/local/libexec/book3go-modem-state ] || die "$N helper mode"
  chroot $T env PATH=$CHPATH DCONF_PROFILE=/etc/dconf/profile/user dconf read /org/gnome/shell/enabled-extensions > $R/ext-$N.txt 2>/dev/null || true
  echo "INFO $N dconf enabled-extensions: $(cat $R/ext-$N.txt)"
  echo "OK $N: r140 files + modules"
done
# --- INST manifest: replace or add each path
for p in $PATHS; do s=$(m5 $INST$p)
  if grep -q "  $p\$" $MF; then sed -i "s|^[0-9a-f]\{32\}  $p\$|$s  $p|" $MF; else echo "$s  $p" >> $MF; fi; done
diff $R/manifest.r139 $MF > $EV/manifest-diff.txt || true; cat $EV/manifest-diff.txt
( cd $INST && md5sum -c --quiet <(sed 's|  /|  ./|' $MF) ) || die "INST manifest md5 check"
install -m 0644 $MF $OV/usr/local/share/book3go/manifest.md5
mountpoint -q $INST/proc || mount -t proc proc $INST/proc; mountpoint -q $INST/dev || mount --bind /dev $INST/dev; mountpoint -q $INST/dev/pts || mount --bind /dev/pts $INST/dev/pts
set +e; chroot $INST env PATH=$CHPATH script -qec "/usr/local/sbin/book3go-postupdate-check --check" /dev/null > $EV/postupdate-check.txt 2>&1; rc=$?; set -e
umount $INST/dev/pts $INST/dev $INST/proc 2>/dev/null || true
cat $EV/postupdate-check.txt; [ $rc = 0 ] || die "postupdate-check rc=$rc"
echo R140_FINALIZE_OK
