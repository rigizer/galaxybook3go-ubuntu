#!/bin/bash
# r133 finalize: memory tuning files (CHANGES.md 110) into INST and LIVE from installed-overlay/mm-tuning-2026-10-25/.
#   /etc/systemd/system/{user.slice.d,user-.slice.d,user@.service.d}/60-book3go-memlow.conf  MemoryLow=1G (generic: every user-UID slice / user@UID manager)
#   /etc/systemd/user/session.slice.d/60-book3go-memlow.conf                                MemoryLow=512M (user manager session.slice)
#   /etc/tmpfiles.d/book3go-mm.conf  THP enabled=madvise, lru_gen/min_ttl_ms=1000 (tmpfiles "w" skips a missing file)
# r119 50-book3go-ui.conf (CPUWeight) left as is. Not in manifest.md5 (r119 drop-ins never were; nothing package-owned is replaced).
set -euo pipefail
INST=${INST:-/root/install-rootfs26}; LIVE=${LIVE:-/root/rootfs26}; EV=/root/port/evidence/r133; O=/root/port/installed-overlay/mm-tuning-2026-10-25
die() { echo "FAIL r133_finalize: $*"; exit 1; }
m5() { md5sum < "$1" | cut -c1-32; }
mkdir -p $EV
FILES="etc/systemd/system/user.slice.d/60-book3go-memlow.conf etc/systemd/system/user-.slice.d/60-book3go-memlow.conf etc/systemd/system/user@.service.d/60-book3go-memlow.conf etc/systemd/user/session.slice.d/60-book3go-memlow.conf etc/tmpfiles.d/book3go-mm.conf"
for T in $INST $LIVE; do
  b1=$(m5 $T/etc/systemd/system/user.slice.d/50-book3go-ui.conf); b2=$(m5 $T/etc/systemd/user/session.slice.d/50-book3go-ui.conf)
  for f in $FILES; do install -D -m 0644 -o root -g root $O/$f $T/$f; [ "$(m5 $T/$f)" = "$(m5 $O/$f)" ] || die "$T/$f"; done
  [ "$b1" = "$(m5 $T/etc/systemd/system/user.slice.d/50-book3go-ui.conf)" ] && [ "$b2" = "$(m5 $T/etc/systemd/user/session.slice.d/50-book3go-ui.conf)" ] || die "r119 CPUWeight drop-ins changed"
  echo "OK $T: $(echo $FILES | wc -w) files"
done
# DP EDID 144 Hz/8 bpc (CHANGES 112): 4 files + enable book3go-dp-edid-rb.service (graphical.target.wants) in both trees
E=/root/port/installed-overlay/dp-edid-rb144-2026-10-25
( cd $E && grep " files/" SHA256SUMS | sha256sum -c --quiet ) || die "dp-edid overlay sha256"
for T in $INST $LIVE; do
  install -D -m 0644 -o root -g root $E/files/usr/lib/firmware/edid/zsl-zeuslap-rb144.bin $T/usr/lib/firmware/edid/zsl-zeuslap-rb144.bin
  install -D -m 0755 -o root -g root $E/files/usr/local/sbin/book3go-dp-edid-rb $T/usr/local/sbin/book3go-dp-edid-rb
  install -D -m 0644 -o root -g root $E/files/etc/udev/rules.d/99-book3go-dp-edid-rb.rules $T/etc/udev/rules.d/99-book3go-dp-edid-rb.rules
  install -D -m 0644 -o root -g root $E/files/etc/systemd/system/book3go-dp-edid-rb.service $T/etc/systemd/system/book3go-dp-edid-rb.service
  mkdir -p $T/etc/systemd/system/graphical.target.wants; ln -sfn /etc/systemd/system/book3go-dp-edid-rb.service $T/etc/systemd/system/graphical.target.wants/book3go-dp-edid-rb.service
  ( cd $T && sed -n "s|  files/|  ./|p" $E/SHA256SUMS | sha256sum -c --quiet ) || die "$T dp-edid sha256"
  echo "OK $T: dp-edid-rb 4 files + enabled"
done
# modem-state (CHANGES 113) and dp-audio-eld-gate (CHANGES 114): files from SHA256SUMS, modes per overlay BUILD notes; /var/lib/book3go/modem-off must never ship.
MS=/root/port/installed-overlay/modem-state-2026-10-25; DA=/root/port/installed-overlay/dp-audio-eld-gate-2026-10-25
( cd $MS && sha256sum -c --quiet SHA256SUMS ) || die "modem-state overlay sha256"; ( cd $DA && grep -v "^#" SHA256SUMS | sha256sum -c --quiet ) || die "dp-audio overlay sha256"
for T in $INST $LIVE; do
  for f in usr/local/libexec/book3go-modem-state:755 etc/systemd/system/book3go-modem.service.d/20-remember-state.conf:644 etc/systemd/system/book3go-modem-guard.service.d/20-remember-state.conf:644; do install -D -m ${f#*:} -o root -g root $MS/${f%:*} $T/${f%:*}; done
  for f in etc/systemd/system/book3go-dp-audio-boot.service:644 usr/local/sbin/book3go-dp-audio-eval:755 usr/local/sbin/book3go-dp-audio-refresh:755 usr/local/lib/book3go/wait-audio-card.sh:755 usr/share/alsa/ucm2/Samsung/GalaxyBook3Go/HiFi.conf:644; do install -D -m ${f#*:} -o root -g root $DA/${f%:*} $T/${f%:*}; done
  mkdir -p $T/etc/systemd/system/multi-user.target.wants; ln -sfn /etc/systemd/system/book3go-dp-audio-boot.service $T/etc/systemd/system/multi-user.target.wants/book3go-dp-audio-boot.service
  ( cd $T && sed 's| \*|  ./|' $MS/SHA256SUMS | sha256sum -c --quiet ) || die "$T modem-state sha256"; ( cd $T && grep -v "^#" $DA/SHA256SUMS | sha256sum -c --quiet ) || die "$T dp-audio sha256"
  [ -f $T/etc/udev/rules.d/90-book3go-dp-audio.rules ] || die "$T 90-book3go-dp-audio.rules missing"
  [ $T = $LIVE ] || [ -f $T/etc/systemd/user/wireplumber.service.d/book3go-wait-audio.conf ] || die "INST book3go-wait-audio.conf missing"  # LIVE never had it (r132 live neither)
  rm -f $T/var/lib/book3go/modem-off
  echo "OK $T: modem-state 3 + dp-audio-eld-gate 5 files + boot service enabled"
done
MF=$INST/usr/local/share/book3go/manifest.md5
for p in /usr/share/alsa/ucm2/Samsung/GalaxyBook3Go/HiFi.conf /usr/local/sbin/book3go-dp-audio-refresh /usr/local/sbin/book3go-dp-audio-eval /usr/local/lib/book3go/wait-audio-card.sh; do grep -q "  $p$" $MF && sed -i "s|^[0-9a-f]\{32\}  $p\$|$(m5 $INST$p)  $p|" $MF; done
INSTX=$INST; mountpoint -q $INSTX/proc || mount -t proc proc $INSTX/proc; mountpoint -q $INSTX/dev || mount --bind /dev $INSTX/dev; mountpoint -q $INSTX/dev/pts || mount --bind /dev/pts $INSTX/dev/pts
set +e; chroot $INST env PATH=/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin script -qec "/usr/local/sbin/book3go-postupdate-check --check" /dev/null > $EV/postupdate-check.txt 2>&1; rc=$?; set -e
umount $INST/dev/pts $INST/dev $INST/proc 2>/dev/null || true
cat $EV/postupdate-check.txt; [ $rc = 0 ] || die "postupdate-check rc=$rc"
install -m 0644 $INST/usr/local/share/book3go/manifest.md5 /root/port/installed-overlay/usr/local/share/book3go/manifest.md5
# FastRPC (CHANGES 111) changed the repo autoinstall.yaml (+3 lines: fastrpc group late-command); the LIVE copy is what the installer reads.
a=$(diff $LIVE/autoinstall.yaml /root/port/autoinstall.yaml | grep -c "^>" || true); r=$(diff $LIVE/autoinstall.yaml /root/port/autoinstall.yaml | grep -c "^<" || true); [ "$r" = 0 ] && { [ "$a" = 0 ] || { [ "$a" = 3 ] && grep -q "usermod -aG fastrpc" /root/port/autoinstall.yaml; }; } || die "autoinstall diff is not the 3 fastrpc lines (+$a -$r)"
install -m 0644 /root/port/autoinstall.yaml $LIVE/autoinstall.yaml
echo R133_FINALIZE_OK
