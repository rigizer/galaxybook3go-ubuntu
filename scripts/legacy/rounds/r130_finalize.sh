#!/bin/bash
# r130 finalize (after r129 trees): into INST and LIVE
#  1. modem: GNOME Shell extension v3 (QuickMenuToggle ">" menu: status + "설정"), 모바일 네트워크 app
#     /usr/local/bin/book3go-mobile-network + io.book3go.MobileNetwork.desktop (installed-overlay/modem-toggle/)
#  2. APN profiles skt-lte / kt-lte / lguplus (installed-overlay/apn-profiles-2026-10-24/, root 0600)  [CHANGES §98]
#  3. SSC 48k/96k switch: libspa-bluez5.so + libspa-codec-bluez5-ssc.so with the "ssc_uhq" codec variant
#     (/root/r130/ssc-out from r130_ssc_uhq_build.sh; md5 pinned) + pipewire-ssc-uhq.patch in /usr/local/src/pipewire-ssc/
#  4. brightness: GNOME Shell extension book3go-bl-fade@book3go v2.1 (installed-overlay/brightness-smooth-2026-10-24/v2/),
#     enabled through the dconf defaults; the v1 daemon book3go-bl-smooth is NOT shipped (flickered, CHANGES §102/§104)
#     and is removed if an earlier interim run put it in. DTB 1600 steps = linux-dtb 2.4 (r130_dtb.sh, run before this).
#  4b. codec-switch hold (WirePlumber lua + conf, installed-overlay/codec-switch-2026-10-24/), rfcomm.ko in updates/ +
#     depmod + /etc/modules-load.d/book3go-rfcomm.conf (installed-overlay/bt-mic-2026-10-24/), dconf 30-book3go-user-defaults.
#  5. INST only: apt-mark manual of the must-keep list, then purge the autoremove set (the 128 leftovers of the old
#     Qt/LXQt desktop, list pinned in installed-overlay/package-cleanup-2026-10-24/purge.list); afterwards
#     apt-get -s autoremove must be empty. LIVE (installer session) is not touched by 5.
#  6. LIVE /autoinstall.yaml = $PORT/autoinstall.yaml (adds the apt-mark manual late-command)
#  INST manifest += / updated for every book3go file above; postupdate-check --check rc=0.
# No kernel, no DTB, no initrd change. The laptop-only static IP is NOT part of this.
set -euo pipefail
INST=${INST:-/root/install-rootfs26}; LIVE=${LIVE:-/root/rootfs26}; R1=/root/r130; EV=/root/port/evidence/r130; PORT=/root/port; OV=$PORT/installed-overlay
CHPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
die() { echo "FAIL r130_finalize: $*"; exit 1; }
m5() { md5sum < "$1" | cut -c1-32; }
mkdir -p $R1 $EV
EXT=/usr/share/gnome-shell/extensions/book3go-modem@book3go
D=/usr/lib/aarch64-linux-gnu/spa-0.2/bluez5; SSCOUT=/root/r130/ssc-out
BLS=$OV/brightness-smooth-2026-10-24/v2; CS=$OV/codec-switch-2026-10-24; PKG=$OV/package-cleanup-2026-10-24
# path:srcroot:mode
FILES="$EXT/metadata.json:$OV/modem-toggle:0644 $EXT/extension.js:$OV/modem-toggle:0644
/usr/local/bin/book3go-mobile-network:$OV/modem-toggle:0755 /usr/share/applications/io.book3go.MobileNetwork.desktop:$OV/modem-toggle:0644
/etc/NetworkManager/system-connections/skt-lte.nmconnection:$OV/apn-profiles-2026-10-24:0600
/etc/NetworkManager/system-connections/kt-lte.nmconnection:$OV/apn-profiles-2026-10-24:0600
/etc/NetworkManager/system-connections/lguplus.nmconnection:$OV/apn-profiles-2026-10-24:0600
/usr/share/gnome-shell/extensions/book3go-bl-fade@book3go/extension.js:$BLS:0644 /usr/share/gnome-shell/extensions/book3go-bl-fade@book3go/metadata.json:$BLS:0644
/usr/share/wireplumber/scripts/book3go-bt-codec-hold.lua:$CS:0644 /etc/wireplumber/wireplumber.conf.d/54-book3go-bt-codec-hold.conf:$CS:0644
/etc/modules-load.d/book3go-rfcomm.conf:$OV/bt-mic-2026-10-24:0644 /etc/dconf/db/local.d/30-book3go-user-defaults:$OV:0644
/usr/local/src/pipewire-ssc/pipewire-ssc-uhq.patch:$OV/r126-ssc-src:0644"
# the uhq patch lives in installed-overlay/r126-ssc/; stage it under a path-shaped root
mkdir -p $OV/r126-ssc-src/usr/local/src/pipewire-ssc; install -m 0644 $OV/r126-ssc/pipewire-ssc-uhq.patch $OV/r126-ssc-src/usr/local/src/pipewire-ssc/
# pinned SSC build output (r130_ssc_uhq_build.sh, also installed on the laptop 2026-10-24)
BZ=a4cf593c2aca8d01a521339747e62f6e; CZ=0d6b259cdf788216a1f68fae2dfcbc68
[ "$(m5 $SSCOUT/libspa-bluez5.so)" = $BZ ] && [ "$(m5 $SSCOUT/libspa-codec-bluez5-ssc.so)" = $CZ ] || die "ssc-out md5"
for f in purge.list manual.list; do [ -s $PKG/$f ] || die "missing $PKG/$f"; done
for T in $INST $LIVE; do
  echo "== $T"
  for e in $FILES; do p=${e%%:*}; r=${e#*:}; md=${r##*:}; s=${r%:*}$p
    install -D -m $md -o root -g root $s $T$p; [ "$(m5 $T$p)" = "$(m5 $s)" ] || die "$T$p"; echo "OK $p $md $(m5 $T$p)"; done
  chmod 0755 $T$EXT
  # SSC: the distro .so stays diverted (r126); replace ours
  chroot $T dpkg-divert --list $D/libspa-bluez5.so | grep -q libspa-bluez5.so.orig || die "$T r126 diversion missing"
  install -m 0644 $SSCOUT/libspa-bluez5.so $SSCOUT/libspa-codec-bluez5-ssc.so $T$D/
  [ "$(m5 $T$D/libspa-bluez5.so)" = $BZ ] && [ "$(m5 $T$D/libspa-codec-bluez5-ssc.so)" = $CZ ] || die "$T ssc install"
  grep -q 'ssc_uhq' $T/usr/local/src/pipewire-ssc/README || cat >> $T/usr/local/src/pipewire-ssc/README <<EOF

r130: + pipewire-ssc-uhq.patch (on top of pipewire-ssc.patch): codec variant "ssc_uhq" (Samsung Seamless Codec
UHQ 96 kHz) sharing endpoint "ssc". Switch 48k <-> 96k with GNOME Settings > Sound > output device >
Configuration (card profile a2dp-sink-ssc / a2dp-sink-ssc_uhq) or wpctl set-profile; no config edit.
EOF
  # v1 daemon out (an interim r130 run had installed + enabled it)
  rm -f $T/etc/systemd/system/graphical.target.wants/book3go-bl-smooth.service $T/etc/systemd/system/book3go-bl-smooth.service $T/usr/local/sbin/book3go-bl-smooth
  [ ! -e $T/usr/local/sbin/book3go-bl-smooth ] || die "$T bl-smooth still there"
  chmod 0755 $T/usr/share/gnome-shell/extensions/book3go-bl-fade@book3go
  chroot $T env PATH=$CHPATH dconf update || die "$T dconf update"
  # rfcomm (CONFIG_BT_RFCOMM=m built against this exact tree; vermagic checked)
  RF=$OV/bt-mic-2026-10-24/rfcomm.ko; U=/lib/modules/7.3.0-dirty/updates
  [ "$(m5 $RF)" = a6b44dc9c8c5796e2951494a65c950d7 ] || die "rfcomm.ko md5"
  [ "$(modinfo -F vermagic $RF)" = "7.3.0-dirty SMP preempt mod_unload aarch64" ] || die "rfcomm vermagic"
  install -m 0644 -o root -g root $RF $T$U/rfcomm.ko
  chroot $T depmod -a 7.3.0-dirty
  grep -qE "^updates/rfcomm.ko: .*net/bluetooth/bluetooth.ko" $T/lib/modules/7.3.0-dirty/modules.dep || die "$T modules.dep rfcomm"
  [ "$(chroot $T modinfo -k 7.3.0-dirty -n rfcomm)" = $U/rfcomm.ko ] || die "$T modinfo rfcomm"
  chroot $T env PATH=$CHPATH desktop-file-validate /usr/share/applications/io.book3go.MobileNetwork.desktop || die "$T desktop file"
done
# 5. INST packages
mountpoint -q $INST/proc || mount -t proc proc $INST/proc; mountpoint -q $INST/dev || mount --bind /dev $INST/dev; mountpoint -q $INST/dev/pts || mount --bind /dev/pts $INST/dev/pts
CHI() { chroot $INST env PATH=$CHPATH DEBIAN_FRONTEND=noninteractive LC_ALL=C "$@"; }
CHI apt-mark manual $(grep -v '^#' $PKG/manual.list) > $EV/apt-mark-manual-inst.txt
CHI apt-get -s autoremove --purge | awk '/^Purg /{print $2}' | sort > $R1/autoremove-before.lst
grep -v '^#' $PKG/purge.list | sort > $R1/purge.expected
if [ -s $R1/autoremove-before.lst ]; then
  diff $R1/purge.expected $R1/autoremove-before.lst > $EV/autoremove-vs-expected.diff || die "INST autoremove set != pinned purge.list (see $EV/autoremove-vs-expected.diff)"
  printf '#!/bin/sh\nexit 101\n' > $INST/usr/sbin/policy-rc.d; chmod 755 $INST/usr/sbin/policy-rc.d
  set +e; CHI apt-get -y autoremove --purge > $EV/autoremove-inst.log 2>&1; rc=$?; set -e
  rm -f $INST/usr/sbin/policy-rc.d; tail -3 $EV/autoremove-inst.log; [ $rc = 0 ] || die "autoremove rc=$rc"
fi
n=$(CHI apt-get -s autoremove --purge | grep -c '^Purg ' || true); [ "$n" = 0 ] || die "INST still has $n autoremove candidates"
for p in $(grep -v '^#' $PKG/purge.list); do ! CHI dpkg-query -W -f='${db:Status-Status}\n' $p 2>/dev/null | grep -qx installed || die "INST $p still installed"; done
a=$(CHI dpkg --audit); [ -z "$a" ] || die "INST dpkg --audit: $a"
CHI apt-mark showhold | sort > $EV/holds-inst.txt; for h in linux-image-7.3.0-dirty linux-dtb-galaxybook3go linux-firmware-galaxybook3go libspa-0.2-bluetooth pipewire; do grep -qx $h $EV/holds-inst.txt || die "INST hold $h missing"; done
echo "OK INST autoremove empty, $(wc -l < $R1/purge.expected) purged, holds intact"
# 6. autoinstall
install -m 0644 $PORT/autoinstall.yaml $LIVE/autoinstall.yaml; cmp $PORT/autoinstall.yaml $LIVE/autoinstall.yaml
grep -q 'r130.*apt-mark manual\|apt-mark manual' $LIVE/autoinstall.yaml || die "autoinstall manual late-command"
# manifest
S=$INST/usr/local/share/book3go/manifest.md5; [ -f $R1/manifest.r129 ] || cp $S $R1/manifest.r129
for p in /usr/local/sbin/book3go-bl-smooth /etc/systemd/system/book3go-bl-smooth.service; do sed -i "\|  $p\$|d" $S; done
for p in $(for e in $FILES; do echo ${e%%:*}; done) $D/libspa-bluez5.so $D/libspa-codec-bluez5-ssc.so /lib/modules/7.3.0-dirty/updates/rfcomm.ko; do
  grep -q "  $p\$" $S && sed -i "\|  $p\$|d" $S; echo "$(m5 $INST$p)  $p" >> $S; done
wc -l < $S; install -m 0644 $S $OV/usr/local/share/book3go/manifest.md5
diff $R1/manifest.r129 $S > $EV/manifest-diff.txt || true; cat $EV/manifest-diff.txt
set +e; chroot $INST env PATH=$CHPATH script -qec "/usr/local/sbin/book3go-postupdate-check --check" /dev/null > $EV/postupdate-check.txt 2>&1; rc=$?; set -e
umount $INST/dev/pts $INST/dev $INST/proc 2>/dev/null || true
cat $EV/postupdate-check.txt; echo "postupdate-check rc=$rc"; [ $rc = 0 ] || die "postupdate-check rc=$rc"
echo R130_FINALIZE_OK
