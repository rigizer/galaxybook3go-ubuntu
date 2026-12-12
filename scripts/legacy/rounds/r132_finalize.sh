#!/bin/bash
# r132 = r131 trees + Pretendard as the default UI/document font (CHANGES.md 109). No kernel/module change.
#  - fonts-pretendard 1.3.9-2 (extra-debs/r132-fonts, sha256 pinned in installed-overlay/r132-debs-urls.txt) into INST and LIVE
#  - /etc/fonts/conf.d/56-book3go-fonts.conf (sans-serif + lang=ko: Pretendard, NanumBarunGothic; monospace: D2Coding ligature)
#  - 10-book3go-gnome font-name/document-font-name 'Pretendard 11' (INST: overlay etc/..., LIVE: overlay r119/10-book3go-gnome.live) + dconf update
#  - INST manifest += 56-book3go-fonts.conf (exactly one line added, nothing else changes); postupdate-check --check rc=0
set -euo pipefail
INST=${INST:-/root/install-rootfs26}; LIVE=${LIVE:-/root/rootfs26}; R1=/root/r132-fonts; EV=/root/port/evidence/r132; PORT=/root/port; OV=$PORT/installed-overlay
FO=$OV/fonts-pretendard-2026-10-25; DEB=$PORT/extra-debs/r132-fonts/fonts-pretendard_1.3.9-2_all.deb; FC=/etc/fonts/conf.d/56-book3go-fonts.conf; DC=/etc/dconf/db/local.d/10-book3go-gnome
CHPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
die() { echo "FAIL r132_finalize: $*"; exit 1; }
m5() { md5sum < "$1" | cut -c1-32; }
mkdir -p $R1 $EV
[ "$(sha256sum < $DEB | cut -c1-64)" = d0cb68b4cf95b5ba7c3f6d1896dc24f2bc8aeed11f3225455e1d13a5363af9ab ] || die "deb sha256"
grep -q d0cb68b4cf95b5ba7c3f6d1896dc24f2bc8aeed11f3225455e1d13a5363af9ab $OV/r132-debs-urls.txt || die "url list pin"
S=$INST/usr/local/share/book3go/manifest.md5; [ -f $R1/manifest.r131 ] || cp $S $R1/manifest.r131
for T in $INST $LIVE; do
  echo "== $T"; N=$(basename $T)
  [ $T = $INST ] && DS=$OV$DC || DS=$OV/r119/10-book3go-gnome.live
  install -D -m 0644 -o root -g root $FO$FC $T$FC; install -m 0644 -o root -g root $DS $T$DC
  [ "$(m5 $T$FC)" = "$(m5 $FO$FC)" ] && [ "$(m5 $T$DC)" = "$(m5 $DS)" ] || die "$T copy"
  mountpoint -q $T/proc || mount -t proc proc $T/proc; mountpoint -q $T/dev || mount --bind /dev $T/dev
  cp $DEB $T/tmp/
  set +e; chroot $T env PATH=$CHPATH DEBIAN_FRONTEND=noninteractive LC_ALL=C dpkg -i /tmp/$(basename $DEB) > $EV/dpkg-$N.log 2>&1; rc=$?; set -e
  rm -f $T/tmp/$(basename $DEB); tail -2 $EV/dpkg-$N.log; [ $rc = 0 ] || die "$T dpkg rc=$rc"
  chroot $T env PATH=$CHPATH dpkg --audit > $EV/dpkg-audit-$N.txt; [ -s $EV/dpkg-audit-$N.txt ] && die "$T dpkg --audit"
  chroot $T env PATH=$CHPATH fc-cache -s >/dev/null 2>&1 || die "$T fc-cache"
  chroot $T env PATH=$CHPATH dconf update || die "$T dconf update"
  for p in sans-serif sans-serif:lang=ko monospace monospace:lang=ko serif; do echo "$p -> $(chroot $T fc-match "$p")"; done | tee $EV/fc-match-$N.txt
  grep -q '^sans-serif -> Pretendard-Regular.otf' $EV/fc-match-$N.txt && grep -q '^sans-serif:lang=ko -> Pretendard-Regular.otf' $EV/fc-match-$N.txt && grep -q '^monospace -> D2Coding-Ver1.3.2-20180524-ligature.ttf' $EV/fc-match-$N.txt || die "$T fc-match"
  ( cd $T && sed 's|  /|  ./|' $FO/pretendard-otf.sha256 | sha256sum -c --quiet ) || die "$T otf sha256"
  umount $T/dev $T/proc 2>/dev/null || true
done
grep -q "  $FC\$" $S && die "manifest already has $FC"
echo "$(m5 $INST$FC)  $FC" >> $S
diff $R1/manifest.r131 $S > $EV/manifest-diff.txt || true; cat $EV/manifest-diff.txt
[ "$(grep -c '^[<>]' $EV/manifest-diff.txt)" = 1 ] && grep -q "^> .*  $FC\$" $EV/manifest-diff.txt || die "manifest diff not exactly +$FC"
install -m 0644 $S $OV/usr/local/share/book3go/manifest.md5
mountpoint -q $INST/proc || mount -t proc proc $INST/proc; mountpoint -q $INST/dev || mount --bind /dev $INST/dev; mountpoint -q $INST/dev/pts || mount --bind /dev/pts $INST/dev/pts
set +e; chroot $INST env PATH=$CHPATH script -qec "/usr/local/sbin/book3go-postupdate-check --check" /dev/null > $EV/postupdate-check.txt 2>&1; rc=$?; set -e
umount $INST/dev/pts $INST/dev $INST/proc 2>/dev/null || true
cat $EV/postupdate-check.txt; echo "postupdate-check rc=$rc"; [ $rc = 0 ] || die "postupdate-check rc=$rc"
echo R132_FINALIZE_OK
