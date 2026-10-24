#!/bin/bash
# r128 (from r127_finalize.sh): install the touchpad udev rule (CHANGES.md §95) into INST and LIVE,
# append its manifest line (LAST file change in INST), regenerate check: every other entry unchanged, postupdate-check --check rc=0.
set -euo pipefail
INST=${INST:-/root/install-rootfs26}; LIVE=${LIVE:-/root/rootfs26}; R1=/root/r128; EV=/root/port/evidence/r128; OV=/root/port/installed-overlay
CHPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
die() { echo "FAIL r128_finalize: $*"; exit 1; }
m5() { md5sum < "$1" | cut -c1-32; }
RP=/etc/udev/rules.d/63-book3go-touchpad.rules; RS=$OV/touchpad-fingercount$RP; RMD5=c5eb76789caf9f2e665363ea94094b38
mkdir -p $R1 $EV
[ "$(m5 $RS)" = $RMD5 ] || die "overlay rule md5 $(m5 $RS) != $RMD5"
S=$INST/usr/local/share/book3go/manifest.md5; [ -f $R1/manifest.r127 ] || cp $S $R1/manifest.r127
[ "$(m5 $R1/manifest.r127)" = 2337e69d864e8430f7428881553fc29d ] || die "base manifest is not the r127 one"
for T in $INST $LIVE; do install -m 0644 -o root -g root $RS $T$RP; [ "$(m5 $T$RP)" = $RMD5 ] && [ "$(stat -c %a $T$RP)" = 644 ] || die "$T$RP"; echo "OK $T$RP $(stat -c '%a %U:%G %s' $T$RP)"; done
grep -v " $RP\$" $R1/manifest.r127 | awk '{print $2}' | awk '!s[$0]++' > $R1/manifest.paths
grep -q " $RP\$" $R1/manifest.r127 && die "base manifest already has $RP"
echo $RP >> $R1/manifest.paths
( cd $INST && while read -r f; do [ -f ".$f" ] && echo "$(m5 .$f)  $f" || echo "MISSING $f" >&2; done < $R1/manifest.paths ) > $R1/manifest.new 2>$R1/manifest.missing
cat $R1/manifest.missing; [ -s $R1/manifest.missing ] && die "manifest has missing files"
diff $R1/manifest.r127 $R1/manifest.new > $EV/manifest-diff.txt || true; cat $EV/manifest-diff.txt
[ "$(grep -c '^[<>]' $EV/manifest-diff.txt)" = 1 ] && grep -qx "> $RMD5  $RP" $EV/manifest-diff.txt || die "manifest diff is not exactly the one added rule line"
cp $R1/manifest.r127 $EV/r127-manifest.md5; cp $R1/manifest.new $S; install -m 0644 $S $OV/usr/local/share/book3go/manifest.md5; wc -l $R1/manifest.r127 $S
mountpoint -q $INST/proc || mount -t proc proc $INST/proc; mountpoint -q $INST/dev || mount --bind /dev $INST/dev; mountpoint -q $INST/dev/pts || mount --bind /dev/pts $INST/dev/pts
set +e; chroot $INST env PATH=$CHPATH script -qec "/usr/local/sbin/book3go-postupdate-check --check" /dev/null > $EV/postupdate-check.txt 2>&1; rc=$?; set -e
umount $INST/dev/pts $INST/dev $INST/proc 2>/dev/null || true
cat $EV/postupdate-check.txt; echo "postupdate-check rc=$rc"; [ $rc = 0 ] || die "postupdate-check rc=$rc"
echo R128_FINALIZE_OK
