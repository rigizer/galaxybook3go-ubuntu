#!/bin/bash
# r131 (from r131_finalize.sh, base = r130 manifest): manifest.md5 regeneration (LAST file change in INST) + postupdate-check --check rc=0.
# Exactly one existing entry may change md5: updates/msm/msm.ko (0019 link bpp patch). No entries added or removed.
set -euo pipefail
INST=${INST:-/root/install-rootfs26}; R1=/root/r131-msm-bpp; EV=/root/port/evidence/r131; OV=/root/port/installed-overlay
CHPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
die() { echo "FAIL r131_finalize: $*"; exit 1; }
m5() { md5sum < "$1" | cut -c1-32; }
MP=/lib/modules/7.3.0-dirty/updates/msm/msm.ko
S=$INST/usr/local/share/book3go/manifest.md5; [ -f $R1/manifest.r130 ] || cp $S $R1/manifest.r130
grep -q " $MP\$" $R1/manifest.r130 || die "base manifest lacks $MP"
awk '{print $2}' $R1/manifest.r130 | awk '!s[$0]++' > $R1/manifest.paths
( cd $INST && while read -r f; do [ -f ".$f" ] && echo "$(m5 .$f)  $f" || echo "MISSING $f" >&2; done < $R1/manifest.paths ) > $R1/manifest.new 2>$R1/manifest.missing
cat $R1/manifest.missing; [ -s $R1/manifest.missing ] && die "manifest has missing files"
join -1 2 -2 2 <(sort -k2 $R1/manifest.r130) <(sort -k2 $R1/manifest.new) | awk '$2!=$3' > $R1/manifest.changed || true
cat $R1/manifest.changed
[ "$(awk '{print $1}' $R1/manifest.changed | tr '\n' ' ')" = "$MP " ] || die "changed entries are not exactly msm.ko: $(awk '{print $1}' $R1/manifest.changed | tr '\n' ' ')"
[ "$(awk -v f=$MP '$2==f{print $1}' $R1/manifest.new)" = "$(m5 /root/kernel73/drivers/gpu/drm/msm/msm.ko)" ] || die "manifest msm != build"
diff $R1/manifest.r130 $R1/manifest.new > $EV/manifest-diff.txt || true; cat $EV/manifest-diff.txt
cp $R1/manifest.new $S; install -m 0644 $S $OV/usr/local/share/book3go/manifest.md5; wc -l $R1/manifest.r130 $S
mountpoint -q $INST/proc || mount -t proc proc $INST/proc; mountpoint -q $INST/dev || mount --bind /dev $INST/dev; mountpoint -q $INST/dev/pts || mount --bind /dev/pts $INST/dev/pts
set +e; chroot $INST env PATH=$CHPATH script -qec "/usr/local/sbin/book3go-postupdate-check --check" /dev/null > $EV/postupdate-check.txt 2>&1; rc=$?; set -e
umount $INST/dev/pts $INST/dev $INST/proc 2>/dev/null || true
cat $EV/postupdate-check.txt; echo "postupdate-check rc=$rc"; [ $rc = 0 ] || die "postupdate-check rc=$rc"
echo R131_FINALIZE_OK
