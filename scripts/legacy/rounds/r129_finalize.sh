#!/bin/bash
# r129 (from r128_finalize.sh): install q6apm-dai.ko quiet (0fef93ab) and s2mm006.ko v2.8 (3d808323) from
# installed-overlay/battery-fixes-2026-10-24/ into INST and LIVE updates/, update the 2 manifest lines (INST),
# check: manifest diff is exactly those 2 lines, postupdate-check --check rc=0. Neither initrd packs either .ko
# (checked 2026-10-24 with chroot unmkinitramfs: only INST etc/modprobe.d/s2mm006.conf), so no update-initramfs.
# The laptop-only static IP (NetworkManager) is NOT part of this.
set -euo pipefail
INST=${INST:-/root/install-rootfs26}; LIVE=${LIVE:-/root/rootfs26}; R1=/root/r129; EV=/root/port/evidence/r129; OV=/root/port/installed-overlay
KREL=7.3.0-dirty; U=/lib/modules/$KREL/updates; SRC=$OV/battery-fixes-2026-10-24
CHPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
die() { echo "FAIL r129_finalize: $*"; exit 1; }
m5() { md5sum < "$1" | cut -c1-32; }
QM=0fef93abe5f79f4dea2e8d18d9409ad6; SM=3d808323d4bede06834380cd460ffcc5
mkdir -p $R1 $EV
[ "$(m5 $SRC/q6apm-dai.ko)" = $QM ] && [ "$(m5 $SRC/s2mm006.ko)" = $SM ] || die "overlay module md5"
for f in q6apm-dai s2mm006; do [ "$(modinfo -F vermagic $SRC/$f.ko)" = "$KREL SMP preempt mod_unload aarch64" ] || die "$f vermagic"; done
[ "$(modinfo -F version $SRC/s2mm006.ko)" = 2.8 ] || die "s2mm006 version"
S=$INST/usr/local/share/book3go/manifest.md5; [ -f $R1/manifest.r128 ] || cp $S $R1/manifest.r128
[ "$(m5 $R1/manifest.r128)" = b66e1e3efbb2f18041b907afb9e28381 ] || die "base manifest is not the r128 one"
for T in $INST $LIVE; do
  [ -f $R1/$(basename $T).q6apm.r128 ] || cp $T$U/q6apm-dai.ko $R1/$(basename $T).q6apm.r128
  [ -f $R1/$(basename $T).s2mm.r128 ] || cp $T$U/s2mm006.ko $R1/$(basename $T).s2mm.r128
  install -m 0644 -o root -g root $SRC/q6apm-dai.ko $T$U/q6apm-dai.ko; install -m 0644 -o root -g root $SRC/s2mm006.ko $T$U/s2mm006.ko
  [ "$(m5 $T$U/q6apm-dai.ko)" = $QM ] && [ "$(m5 $T$U/s2mm006.ko)" = $SM ] || die "$T install"; echo "OK $T q6apm-dai $QM s2mm006 $SM"
  # depmod so modules.dep is newer than the new .ko (gate); its content must not change (same paths, same symbols)
  MD=$T/lib/modules/$KREL; for f in modules.dep modules.alias modules.symbols modules.softdep; do cp $MD/$f $R1/$(basename $T).$f.before; done
  chroot $T depmod -a $KREL
  for f in modules.dep modules.alias modules.symbols modules.softdep; do cmp -s $MD/$f $R1/$(basename $T).$f.before || die "$T $f content changed after depmod"; done; echo "OK $T depmod, modules.* content unchanged"; done
sed -E -e "s|^[0-9a-f]{32}  ($U/q6apm-dai.ko)\$|$QM  \1|" -e "s|^[0-9a-f]{32}  ($U/s2mm006.ko)\$|$SM  \1|" $R1/manifest.r128 > $R1/manifest.new
diff $R1/manifest.r128 $R1/manifest.new > $EV/manifest-diff.txt || true; cat $EV/manifest-diff.txt
[ "$(grep -c '^>' $EV/manifest-diff.txt)" = 2 ] && [ "$(grep -c '^<' $EV/manifest-diff.txt)" = 2 ] && grep -qx "> $QM  $U/q6apm-dai.ko" $EV/manifest-diff.txt && grep -qx "> $SM  $U/s2mm006.ko" $EV/manifest-diff.txt || die "manifest diff is not exactly the 2 module lines"
cp $R1/manifest.r128 $EV/r128-manifest.md5; cp $R1/manifest.new $S; install -m 0644 $S $OV/usr/local/share/book3go/manifest.md5; wc -l $R1/manifest.r128 $S
mountpoint -q $INST/proc || mount -t proc proc $INST/proc; mountpoint -q $INST/dev || mount --bind /dev $INST/dev; mountpoint -q $INST/dev/pts || mount --bind /dev/pts $INST/dev/pts
set +e; chroot $INST env PATH=$CHPATH script -qec "/usr/local/sbin/book3go-postupdate-check --check" /dev/null > $EV/postupdate-check.txt 2>&1; rc=$?; set -e
umount $INST/dev/pts $INST/dev $INST/proc 2>/dev/null || true
cat $EV/postupdate-check.txt; echo "postupdate-check rc=$rc"; [ $rc = 0 ] || die "postupdate-check rc=$rc"
echo R129_FINALIZE_OK
