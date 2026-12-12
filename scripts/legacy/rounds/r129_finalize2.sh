#!/bin/bash
# r129 part 2 (after r129_finalize.sh): into INST and LIVE
#  - "5G 모뎀" toggle: polkit rule + GNOME Shell extension book3go-modem@book3go (installed-overlay/modem-toggle/)
#  - dconf 30-book3go-user-defaults (installed-overlay/etc/dconf/db/local.d/) + dconf update
#  - Docker 29.9.2 + deps from extra-debs/r129-docker (sha256 pinned in installed-overlay/r129-debs-urls.txt),
#    apt source + keyring (installed-overlay/docker/); Docker DNS left at its default (the laptop DNS workaround is laptop-only)
#  - LIVE /autoinstall.yaml = $PORT/autoinstall.yaml (adds the docker group late-command)
#  - INST manifest += the new book3go files; postupdate-check --check rc=0
# The laptop-only static IP is NOT part of this.
set -euo pipefail
INST=${INST:-/root/install-rootfs26}; LIVE=${LIVE:-/root/rootfs26}; R1=/root/r129; EV=/root/port/evidence/r129; PORT=/root/port; OV=$PORT/installed-overlay
CHPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
die() { echo "FAIL r129_finalize2: $*"; exit 1; }
m5() { md5sum < "$1" | cut -c1-32; }
mkdir -p $R1 $EV
EXT=/usr/share/gnome-shell/extensions/book3go-modem@book3go
FILES="/etc/polkit-1/rules.d/50-book3go-modem.rules:$OV/modem-toggle $EXT/metadata.json:$OV/modem-toggle $EXT/extension.js:$OV/modem-toggle /etc/dconf/db/local.d/30-book3go-user-defaults:$OV /etc/apt/keyrings/docker.asc:$OV/docker /etc/apt/sources.list.d/docker.sources:$OV/docker"
D=$PORT/extra-debs/r129-docker
# sha256 pins from the URL list
grep -E '^# sha256 ' $OV/r129-debs-urls.txt | awk '{print $3"  "$7}' | sed "s|  extra-debs/|  $PORT/extra-debs/|" > $R1/debs.sha256
[ "$(wc -l < $R1/debs.sha256)" = 15 ] || die "expected 15 pinned debs"
sha256sum -c --quiet $R1/debs.sha256 || die "deb sha256"
[ "$(sha256sum < $OV/docker/etc/apt/keyrings/docker.asc | cut -c1-64)" = 1500c1f56fa9e26b9b8f42452a553675796ade0807cdce11975eb98170b3a570 ] || die "docker.asc sha256"
cmp -s $PORT/autoinstall.yaml $LIVE/autoinstall.yaml || cp -a $LIVE/autoinstall.yaml $R1/autoinstall.yaml.r128 2>/dev/null || true
for T in $INST $LIVE; do
  echo "== $T"
  for e in $FILES; do p=${e%%:*}; s=${e#*:}$p; install -D -m 0644 -o root -g root $s $T$p; [ "$(m5 $T$p)" = "$(m5 $s)" ] || die "$T$p"; echo "OK $p $(m5 $T$p)"; done
  chmod 0755 $T$EXT
  mountpoint -q $T/proc || mount -t proc proc $T/proc; mountpoint -q $T/dev || mount --bind /dev $T/dev; mountpoint -q $T/dev/pts || mount --bind /dev/pts $T/dev/pts
  rm -rf $T/tmp/r129debs; mkdir -p $T/tmp/r129debs; cp $D/*.deb $T/tmp/r129debs/
  printf '#!/bin/sh\nexit 101\n' > $T/usr/sbin/policy-rc.d.r129; chmod 755 $T/usr/sbin/policy-rc.d.r129
  [ -e $T/usr/sbin/policy-rc.d ] && HAD=1 || { HAD=0; cp $T/usr/sbin/policy-rc.d.r129 $T/usr/sbin/policy-rc.d; }
  set +e; chroot $T env PATH=$CHPATH DEBIAN_FRONTEND=noninteractive LC_ALL=C sh -c 'dpkg -i /tmp/r129debs/*.deb' > $EV/dpkg-$(basename $T).log 2>&1; rc=$?; set -e
  [ $HAD = 0 ] && rm -f $T/usr/sbin/policy-rc.d; rm -f $T/usr/sbin/policy-rc.d.r129; rm -rf $T/tmp/r129debs
  tail -3 $EV/dpkg-$(basename $T).log; [ $rc = 0 ] || die "$T dpkg -i rc=$rc"
  chroot $T env PATH=$CHPATH sh -c 'dpkg --audit' > $EV/dpkg-audit-$(basename $T).txt; [ -s $EV/dpkg-audit-$(basename $T).txt ] && die "$T dpkg --audit not clean"
  chroot $T env PATH=$CHPATH systemctl enable docker.service containerd.service docker.socket >/dev/null 2>&1 || true
  for u in docker.service containerd.service; do [ "$(chroot $T systemctl is-enabled $u)" = enabled ] || die "$T $u not enabled"; done
  chroot $T getent group docker >/dev/null || die "$T no docker group"
  chroot $T env PATH=$CHPATH dconf update || die "$T dconf update"
  chroot $T dpkg-query -W -f='${Package} ${Version}\n' docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin docker-ce-rootless-extras iptables git pigz | tee $EV/docker-versions-$(basename $T).txt
  [ $T = $INST ] || { umount $T/dev/pts $T/dev $T/proc 2>/dev/null || true; }
done
install -m 0644 $PORT/autoinstall.yaml $LIVE/autoinstall.yaml; cmp $PORT/autoinstall.yaml $LIVE/autoinstall.yaml
grep -q 'usermod -aG docker' $LIVE/autoinstall.yaml || die "autoinstall docker late-command"
# INST manifest += new files (book3go-owned; the debs' own files are dpkg's business)
S=$INST/usr/local/share/book3go/manifest.md5
for e in $FILES; do p=${e%%:*}; grep -q "  $p\$" $S && sed -i "\|  $p\$|d" $S; echo "$(m5 $INST$p)  $p" >> $S; done
wc -l < $S; install -m 0644 $S $OV/usr/local/share/book3go/manifest.md5
diff $EV/r128-manifest.md5 $S > $EV/manifest-diff-final.txt || true; cat $EV/manifest-diff-final.txt
set +e; chroot $INST env PATH=$CHPATH script -qec "/usr/local/sbin/book3go-postupdate-check --check" /dev/null > $EV/postupdate-check2.txt 2>&1; rc=$?; set -e
umount $INST/dev/pts $INST/dev $INST/proc 2>/dev/null || true
cat $EV/postupdate-check2.txt; echo "postupdate-check rc=$rc"; [ $rc = 0 ] || die "postupdate-check rc=$rc"
echo R129_FINALIZE2_OK
