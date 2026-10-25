#!/bin/bash
# r136 = r135 trees + zram tuning (CHANGES 119): book3go-zram zram0 = 3x RAM, mem_limit RAM/2 (both trees)
#   + /etc/sysctl.d/99-book3go-swap.conf with vm.watermark_scale_factor = 125 (both trees; LIVE gets the file for the first time).
# Kernel, modules, initrds unchanged. book3go-zram / the sysctl file are not in the INST manifest, so the manifest must be unchanged.
set -euo pipefail
LIVE=/root/rootfs26 INST=/root/install-rootfs26 R=/root/r136 EV=/root/port/evidence/r136 OV=/root/port/installed-overlay PORT=/root/port
CHPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
die() { echo "FAIL r136_finalize: $*"; exit 1; }
s2() { sha256sum < "$1" | cut -c1-64; }
mkdir -p $R $EV
ZO=$OV/zram-tuning-2026-10-25; Z=usr/local/sbin/book3go-zram; S=etc/sysctl.d/99-book3go-swap.conf
ZS=1aac058eaeab5d9e5006b0ecfbfe9d04bb278ebc85db928496b83f15bdae4662; SS=f513d7f641afb2c127f2d118b40207ed369af001c3524e016bfdf506d3151c8f
[ "$(s2 $ZO/$Z)" = $ZS ] && [ "$(s2 $PORT/book3go-zram)" = $ZS ] || die "overlay/repo book3go-zram not 1aac058e"
[ "$(s2 $ZO/$S)" = $SS ] && [ "$(s2 $PORT/99-book3go-swap.conf)" = $SS ] || die "overlay/repo sysctl not f513d7f6"
MF=$INST/usr/local/share/book3go/manifest.md5; [ -f $R/manifest.r135 ] || cp $MF $R/manifest.r135
for T in $INST $LIVE; do N=$(basename $T)
  install -D -m 0755 -o root -g root $ZO/$Z $T/$Z; install -D -m 0644 -o root -g root $ZO/$S $T/$S
  [ "$(s2 $T/$Z)" = $ZS ] && [ "$(s2 $T/$S)" = $SS ] || die "$N sha"
  sh -n $T/$Z || die "$N sh -n"
  [ "$(grep -c '^vm.watermark_scale_factor = 125$' $T/$S)" = 1 ] || die "$N watermark line count"
  [ -L $T/etc/systemd/system/multi-user.target.wants/book3go-zram.service ] || die "$N zram unit not enabled"
  echo "OK $N: book3go-zram 1aac058e (3x RAM, mem_limit RAM/2) + 99-book3go-swap.conf f513d7f6 (watermark 125)"
done
cmp $R/manifest.r135 $MF || die "INST manifest changed"
cp $R/manifest.r135 $EV/r135-manifest.md5
mountpoint -q $INST/proc || mount -t proc proc $INST/proc; mountpoint -q $INST/dev || mount --bind /dev $INST/dev; mountpoint -q $INST/dev/pts || mount --bind /dev/pts $INST/dev/pts
set +e; chroot $INST env PATH=$CHPATH script -qec "/usr/local/sbin/book3go-postupdate-check --check" /dev/null > $EV/postupdate-check.txt 2>&1; rc=$?; set -e
umount $INST/dev/pts $INST/dev $INST/proc 2>/dev/null || true
cat $EV/postupdate-check.txt; [ $rc = 0 ] || die "postupdate-check rc=$rc"
echo R136_FINALIZE_OK
