#!/bin/bash
# r141 finalize = fix_rootfs.sh step 9r141 (extracted by sed) on the r140 trees, then checks + INST manifest.
#   kbd-retrigger helper + unit (§135 1.1), NM wifi.cloned-mac-address=stable (1.4), book3go-rtc-lag + units (4.1),
#   modules-load sch_fq_codel (1.5/2a), book3go-noclkig-guard + 42_book3go noclkig/aa/chgled-panic entries (3, 2b),
#   43_book3go-fallback generator, rtc-pm8xxx in initramfs-tools/modules, apparmor=0 in 10-book3go.cfg (G7).
# Runs BEFORE r141_kinteg.sh (which rebuilds the initrds with rtc-pm8xxx and the new kernel).
set -euo pipefail
LIVE=/root/rootfs26 INST=/root/install-rootfs26 KREL=7.3.0-dirty R=/root/r141 EV=/root/port/evidence/r141 OV=/root/port/installed-overlay PORT=/root/port
CHPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
die() { echo "FAIL r141_finalize: $*"; exit 1; }
m5() { md5sum < "$1" | cut -c1-32; }
mkdir -p $R $EV
MF=$INST/usr/local/share/book3go/manifest.md5; [ -f $R/manifest.r140 ] || cp $MF $R/manifest.r140; cp $R/manifest.r140 $EV/r140-manifest.md5
sed -n '/^echo "== 9r141\./,/^echo FIX_ROOTFS_DONE/p' $PORT/fix_rootfs.sh | sed '$d' > $R/step-9r141.sh
grep -q 'book3go-rtc-lag' $R/step-9r141.sh || die "step 9r141 not found in fix_rootfs.sh"
cp $R/step-9r141.sh $EV/
LIVE=$LIVE INST=$INST PORT=$PORT bash -euo pipefail $R/step-9r141.sh
D=$OV/r141-2026-10-27/files
PATHS="$(cd $D && find . -type f | sed 's|^\.||' | sort | tr '\n' ' ') /etc/grub.d/42_book3go /etc/grub.d/43_book3go-fallback /etc/default/grub.d/10-book3go.cfg /etc/initramfs-tools/modules"
echo "$PATHS" | tr ' ' '\n' | grep . > $EV/r141-paths.txt
for T in $INST $LIVE; do N=$(basename $T)
  ( cd $D && find . -type f ) | while read -r p; do cmp -s $D/$p $T/${p#./} || die "$N ${p#.} differs from overlay"; done
  [ "$(grep '^ExecStart=' $T/etc/systemd/system/book3go-kbd-retrigger.service | tr '\n' '|')" = 'ExecStart=/usr/local/sbin/book3go-kbd-retrigger|ExecStart=/usr/bin/udevadm settle|' ] || die "$N retrigger ExecStart"
  for l in sysinit.target.wants/book3go-rtc-lag.service timers.target.wants/book3go-rtc-lag-learn.timer multi-user.target.wants/book3go-noclkig-guard.service multi-user.target.wants/book3go-kbd-retrigger.service; do
    [ -L $T/etc/systemd/system/$l ] || die "$N $l not enabled"; done
  grep -qx rtc-pm8xxx $T/etc/initramfs-tools/modules || die "$N rtc-pm8xxx"
  grep -q '^GRUB_CMDLINE_LINUX="$GRUB_CMDLINE_LINUX apparmor=0"' $T/etc/default/grub.d/10-book3go.cfg || die "$N apparmor=0"
  [ -x $T/usr/local/sbin/book3go-rtc-lag ] && [ -x $T/usr/local/sbin/book3go-kbd-retrigger ] || die "$N helper mode"
  ! grep -rqiE 'MACAddress=|local-mac-address|cloned-mac-address=([0-9a-f]{2}:){5}' $T/etc/NetworkManager/conf.d $T/etc/systemd/network 2>/dev/null || die "$N hard-coded MAC"
  echo "OK $N: r141 files"
done
for p in $PATHS; do s=$(m5 $INST$p)
  if grep -q "  $p\$" $MF; then sed -i "s|^[0-9a-f]\{32\}  $p\$|$s  $p|" $MF; else echo "$s  $p" >> $MF; fi; done
diff $R/manifest.r140 $MF > $EV/manifest-diff-finalize.txt || true; cat $EV/manifest-diff-finalize.txt
echo R141_FINALIZE_OK
