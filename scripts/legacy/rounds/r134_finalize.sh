#!/bin/bash
# r134 = r133 trees + msm.ko 3977b578 (0018+0019+0020+0021; copy secured in /root/r134/mods) + s2mm006 v2.9 5b3533e7 (reset_pulses)
#   + dp-edid-rb144 final (5 files + s2mm006.conf, service enabled) + LIVE wireplumber book3go-wait-audio.conf. Kernel Image unchanged (77b209a2).
# s2mm006.conf (`options s2mm006 charger=1 dp=1 reset_pulses=1`) goes to INST only: LIVE has never had s2mm006.conf (r123 design), and has no manifest.md5.
# Re-runnable: before-lists and manifest.r133 are taken once, on the first run.
set -euo pipefail
LIVE=/root/rootfs26 INST=/root/install-rootfs26 KREL=7.3.0-dirty R=/root/r134 EV=/root/port/evidence/r134 OV=/root/port/installed-overlay
CHPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
die() { echo "FAIL r134_finalize: $*"; exit 1; }
m5() { md5sum < "$1" | cut -c1-32; }
mkdir -p $EV $R/mods; M=$R/mods/msm.ko; MSM=3977b578b25a9d926d41f2e9921ca864
E=$OV/dp-edid-rb144-2026-10-25; S=$R/mods/s2mm006.ko; S2M=5b3533e770f074ed75fd1ed7f8d552ee; CONF=etc/modprobe.d/s2mm006.conf
[ "$(m5 $M)" = $MSM ] || die "secured msm.ko is not 3977b578"
( cd $E && grep -v orig-zsl SHA256SUMS | sha256sum -c --quiet ) || die "dp-edid overlay sha256 (incl. s2mm006-v2.9)"
[ "$(m5 $E/s2mm006-v2.9/s2mm006.ko)" = $S2M ] || die "overlay s2mm006.ko is not 5b3533e7"
cp $E/s2mm006-v2.9/s2mm006.ko $S; [ "$(m5 $S)" = $S2M ] || die "secured s2mm006.ko"
for k in $M $S; do [ "$(modinfo -F vermagic $k)" = "7.3.0-dirty SMP preempt mod_unload aarch64" ] || die "vermagic $k"; done
modinfo -F parm $S | grep -q '^reset_pulses:' || die "s2mm006 v2.9 has no reset_pulses parm"
[ "$(grep -v '^#' $E/files/$CONF | grep .)" = "options s2mm006 charger=1 dp=1 reset_pulses=1" ] || die "overlay s2mm006.conf content"
[ "$(m5 /root/port/patches/0020-drm-msm-dp-power-cycle-phy-on-link-clk-failure.patch)" = 16bd86660a6f212d2e5704b94234cff1 ] || die "0020 md5"
[ "$(m5 /root/port/patches/0021-drm-msm-dpu-dither-dp-to-link-bpc.patch)" = af9724d43480e1333b037835015cd25c ] || die "0021 md5"
grep -qx 'WantedBy=graphical.target' $E/files/etc/systemd/system/book3go-dp-edid-rb.service || die "dp-edid WantedBy"
MF=$INST/usr/local/share/book3go/manifest.md5; [ -f $R/manifest.r133 ] || cp $MF $R/manifest.r133
grep -v -e orig-zsl -e 's2mm006-v2.9/' $E/SHA256SUMS > $EV/dp-edid-rb144-SHA256SUMS.r134   # the 6 files/ entries
[ "$(grep -c . $EV/dp-edid-rb144-SHA256SUMS.r134)" = 6 ] || die "dp-edid: expected 6 files/ entries"
WA=etc/systemd/user/wireplumber.service.d/book3go-wait-audio.conf
for T in $INST $LIVE; do N=$(basename $T)
  ( cd $E/files && find . -type f ) | while read -r f; do
    [ "$f" = ./$CONF ] && [ $T = $LIVE ] && continue
    case $f in ./usr/local/sbin/*) md=0755;; *) md=0644;; esac; install -D -m $md -o root -g root $E/files/$f $T/$f; done
  mkdir -p $T/etc/systemd/system/graphical.target.wants
  ln -sfn /etc/systemd/system/book3go-dp-edid-rb.service $T/etc/systemd/system/graphical.target.wants/book3go-dp-edid-rb.service
  if [ $T = $INST ]; then L=$EV/dp-edid-rb144-SHA256SUMS.r134; else grep -v "files/$CONF" $EV/dp-edid-rb144-SHA256SUMS.r134 > $R/dp-live.sums; L=$R/dp-live.sums; fi
  ( cd $T && sed 's|  files/|  ./|' $L | sha256sum -c --quiet ) || die "$T dp-edid sha256"
  [ -n "$(find $T/usr/lib/firmware $T/etc $T/usr/local -name orig-zsl-zeuslap.bin -print -quit 2>/dev/null)" ] && die "$T ships orig-zsl-zeuslap.bin"
  echo "OK $N: dp-edid-rb final files + enabled"
done
[ -e $LIVE/$CONF ] && die "LIVE has s2mm006.conf (never shipped there)"
[ -f $LIVE/$WA ] || install -D -m 0644 -o root -g root $INST/$WA $LIVE/$WA
cmp -s $LIVE/$WA $INST/$WA || die "LIVE wait-audio.conf != INST"
[ -x $LIVE/usr/local/lib/book3go/wait-audio-card.sh ] || die "LIVE wait-audio-card.sh missing"
for T in $LIVE $INST; do N=$(basename $T); U=$T/lib/modules/$KREL/updates
  [ -f $R/updates-before-$N.txt ] || ( cd $U && find . -name '*.ko' | sort | xargs md5sum ) > $R/updates-before-$N.txt
  install -m 0644 $M $U/msm/msm.ko; install -m 0644 $S $U/s2mm006.ko
  ( cd $U && find . -name '*.ko' | sort | xargs md5sum ) > $R/updates-after-$N.txt
  d=$(diff $R/updates-before-$N.txt $R/updates-after-$N.txt | grep '^[<>]' | awk '{print $1, $3}' | sort | tr '\n' ' ' || true)
  [ "$d" = "< ./msm/msm.ko < ./s2mm006.ko > ./msm/msm.ko > ./s2mm006.ko " ] || die "$N updates diff not msm+s2mm006: $d"
  mountpoint -q $T/proc || mount -t proc proc $T/proc; mountpoint -q $T/sys || mount -t sysfs sysfs $T/sys
  mountpoint -q $T/dev || mount --bind /dev $T/dev; mountpoint -q $T/dev/pts || mount --bind /dev/pts $T/dev/pts
  chroot $T env PATH=$CHPATH depmod -a $KREL
  for m in msm s2mm006; do case "$(chroot $T env PATH=$CHPATH modinfo -k $KREL -n $m)" in */updates/*) ;; *) die "$N $m path";; esac; done
  chroot $T env PATH=$CHPATH update-initramfs -u -k $KREL 2>&1 | tail -1
  rm -rf $T/tmp/r134x; cp $T/boot/initrd.img-$KREL $T/tmp/r134-ird
  chroot $T env PATH=$CHPATH unmkinitramfs /tmp/r134-ird /tmp/r134x >/dev/null 2>&1 || die "unmkinitramfs $N"
  y=$(find $T/tmp/r134x -path '*updates/msm/msm.ko' -print -quit); [ -n "$y" ] && [ "$(m5 $y)" = $MSM ] || die "$N initrd msm"
  y=$(find $T/tmp/r134x -name s2mm006.ko -print -quit); [ -z "$y" ] || [ "$(m5 $y)" = $S2M ] || die "$N initrd has an old s2mm006.ko"
  c=$(find $T/tmp/r134x -path '*etc/modprobe.d/s2mm006.conf' -print -quit)
  if [ $T = $INST ]; then [ -n "$c" ] && cmp -s $c $T/$CONF || die "INST initrd s2mm006.conf != tree"; else [ -z "$c" ] || die "LIVE initrd has s2mm006.conf"; fi
  rm -rf $T/tmp/r134x $T/tmp/r134-ird
  for x in $T/run/reboot-required*; do [ -e $x ] && mv -f $x $R/; done
  umount $T/dev/pts $T/dev $T/sys $T/proc 2>/dev/null || true
  echo "OK $N: msm.ko $MSM + s2mm006.ko $S2M in updates/; initrd msm new$( [ $T = $INST ] && echo ', s2mm006.conf reset_pulses=1')"
done
install -m 0644 $LIVE/boot/initrd.img-$KREL /root/iso/casper/initrd
for p in /lib/modules/$KREL/updates/msm/msm.ko /lib/modules/$KREL/updates/s2mm006.ko /$CONF; do
  grep -q "  $p\$" $MF && sed -i "s|^[0-9a-f]\{32\}  $p\$|$(m5 $INST$p)  $p|" $MF; done
mountpoint -q $INST/proc || mount -t proc proc $INST/proc; mountpoint -q $INST/dev || mount --bind /dev $INST/dev; mountpoint -q $INST/dev/pts || mount --bind /dev/pts $INST/dev/pts
set +e; chroot $INST env PATH=$CHPATH script -qec "/usr/local/sbin/book3go-postupdate-check --check" /dev/null > $EV/postupdate-check.txt 2>&1; rc=$?; set -e
umount $INST/dev/pts $INST/dev $INST/proc 2>/dev/null || true
cat $EV/postupdate-check.txt; [ $rc = 0 ] || die "postupdate-check rc=$rc"
diff $R/manifest.r133 $MF > $EV/manifest-diff.txt || true; cat $EV/manifest-diff.txt
grep -q "^> $MSM  /lib/modules/$KREL/updates/msm/msm.ko" $EV/manifest-diff.txt && grep -q "^> $S2M  /lib/modules/$KREL/updates/s2mm006.ko" $EV/manifest-diff.txt || die "manifest lacks new msm/s2mm006 lines"
[ "$(grep '^>' $EV/manifest-diff.txt | grep -vc -e 'updates/msm/msm.ko$' -e 'updates/s2mm006.ko$' -e " /$CONF\$" || true)" = 0 ] || die "manifest diff has other lines"
install -m 0644 $MF $OV/usr/local/share/book3go/manifest.md5
cp $R/updates-*.txt $EV/
# USB hub awake rule (CHANGES 115), both trees
UH=etc/udev/rules.d/71-book3go-usb-hub-awake.rules
for T in $INST $LIVE; do install -D -m 0644 -o root -g root $OV/usb-hub-awake-2026-10-25/$UH $T/$UH; cmp -s $OV/usb-hub-awake-2026-10-25/$UH $T/$UH || die "$T usb-hub rule"; done
echo R134_FINALIZE_OK
