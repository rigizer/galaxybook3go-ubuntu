#!/bin/bash
# r126 (from r125_finalize.sh, base = r125 manifest): manifest.md5 regeneration (LAST file change in INST) + postupdate-check --check rc=0.
# No existing entry may change md5 (no kernel/module change this round). Three new entries are appended:
# the rebuilt libspa-bluez5.so, libspa-codec-bluez5-ssc.so and the SSC encoder, so postupdate-check alerts if apt reverts them.
set -euo pipefail
INST=${INST:-/root/install-rootfs26}; R1=/root/r126; EV=/root/port/evidence/r126; OV=/root/port/installed-overlay
CHPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
die() { echo "FAIL r126_finalize: $*"; exit 1; }
m5() { md5sum < "$1" | cut -c1-32; }
D=/usr/lib/aarch64-linux-gnu/spa-0.2/bluez5
NEWP="$D/libspa-bluez5.so $D/libspa-codec-bluez5-ssc.so /usr/local/lib/ssc/libScalable_Encoder.so"
S=$INST/usr/local/share/book3go/manifest.md5; [ -f $R1/manifest.r125 ] || cp $S $R1/manifest.r125
for p in $NEWP; do grep -q " $p\$" $R1/manifest.r125 && die "base manifest already lists $p (rerun on a modified manifest?)"; done
awk '{print $2}' $R1/manifest.r125 | awk '!s[$0]++' > $R1/manifest.paths
for p in $NEWP; do echo $p >> $R1/manifest.paths; done
( cd $INST && while read -r f; do [ -f ".$f" ] && echo "$(m5 .$f)  $f" || echo "MISSING $f" >&2; done < $R1/manifest.paths ) > $R1/manifest.new 2>$R1/manifest.missing
cat $R1/manifest.missing; [ -s $R1/manifest.missing ] && die "manifest has missing files"
join -1 2 -2 2 <(sort -k2 $R1/manifest.r125) <(sort -k2 $R1/manifest.new) | awk '$2!=$3' > $R1/manifest.changed || true
cat $R1/manifest.changed; [ -s $R1/manifest.changed ] && die "existing manifest entries changed: $(awk '{print $1}' $R1/manifest.changed | tr '\n' ' ')"
diff $R1/manifest.r125 $R1/manifest.new > $EV/manifest-diff.txt || true; cat $EV/manifest-diff.txt
[ "$(grep -c '^>' $EV/manifest-diff.txt)" = 3 ] && [ "$(grep -c '^<' $EV/manifest-diff.txt)" = 0 ] || die "manifest diff is not exactly 3 additions"
[ "$(awk -v f=$D/libspa-bluez5.so '$2==f{print $1}' $R1/manifest.new)" = "$(m5 /root/r126/out/libspa-bluez5.so)" ] || die "manifest bluez5 != build"
cp $R1/manifest.new $S; install -m 0644 $S $OV/usr/local/share/book3go/manifest.md5; wc -l $R1/manifest.r125 $S
mountpoint -q $INST/proc || mount -t proc proc $INST/proc; mountpoint -q $INST/dev || mount --bind /dev $INST/dev; mountpoint -q $INST/dev/pts || mount --bind /dev/pts $INST/dev/pts
set +e; chroot $INST env PATH=$CHPATH script -qec "/usr/local/sbin/book3go-postupdate-check --check" /dev/null > $EV/postupdate-check.txt 2>&1; rc=$?; set -e
umount $INST/dev/pts $INST/dev $INST/proc 2>/dev/null || true
cat $EV/postupdate-check.txt; echo "postupdate-check rc=$rc"; [ $rc = 0 ] || die "postupdate-check rc=$rc"
echo R126_FINALIZE_OK
