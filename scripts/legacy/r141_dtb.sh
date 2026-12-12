#!/bin/bash
# r141: linux-dtb-galaxybook3go 2.5 = 2.4 + crypto@1dfa000 status = "disabled" (CHANGES §135).
# Builds the 6 blobs from /root/port sources with cpp+dtc (no kernel tree writes). Each new blob must equal
# its 2.4 copy with only `fdtput -t s /soc@0/crypto@1dfa000 status disabled` applied (dtc -O dts compared).
# Packs 2.5, replaces 2.4 in the three apt repos and installs it into INST and LIVE (held as before).
set -euo pipefail
INST=${INST:-/root/install-rootfs26}; LIVE=${LIVE:-/root/rootfs26}; W=/root/r141/dtb; EV=/root/port/evidence/r141; OV=/root/port/installed-overlay
KREL=7.3.0-dirty; DTS=sc7280-samsung-galaxybook3go; OLD=/root/linux-dtb-galaxybook3go_2.4_arm64.deb; NEW=/root/linux-dtb-galaxybook3go_2.5_arm64.deb
die() { echo "FAIL r141_dtb: $*"; exit 1; }
m5() { md5sum < "$1" | cut -c1-32; }
mkdir -p $W $EV; [ "$(m5 $OLD)" = 1e02f05872398047850423207828dd40 ] || die "2.4 deb md5"
grep -q 'status = "disabled";' /root/port/$DTS.dts || die 'base dts has no crypto disable'
rm -rf $W/old $W/pkg; mkdir -p $W/old $W/pkg/DEBIAN $W/pkg/boot/dtbs; dpkg-deb -x $OLD $W/old
for v in "" -chgled -chgled-nodp -modem-audio-rtc-typec -modem-audio-rtc -modem; do
  bash /root/r130/dtb/mkdtb.sh "${v#-}" $W/pkg/boot/dtbs 2>/dev/null || true
done
# base dts has no "-<variant>" name: build it directly
WB=$(mktemp -d); cp /root/port/$DTS*.dts /root/port/*-overlay.dtsi $WB/; K=/root/kernel73
cpp -nostdinc -I $WB -I $K/arch/arm64/boot/dts/qcom -I $K/arch/arm64/boot/dts -I $K/include -I $K/scripts/dtc/include-prefixes -undef -D__DTS__ -x assembler-with-cpp $WB/$DTS.dts > $WB/pp.dts
dtc -q -I dts -O dtb -o $W/pkg/boot/dtb-$KREL $WB/pp.dts; rm -rf $WB
rm -f $W/pkg/boot/dtbs/$DTS-.dtb
for f in boot/dtb-$KREL boot/dtbs/$DTS-chgled.dtb boot/dtbs/$DTS-chgled-nodp.dtb boot/dtbs/$DTS-modem-audio-rtc-typec.dtb boot/dtbs/$DTS-modem-audio-rtc.dtb boot/dtbs/$DTS-modem.dtb; do
  [ -s $W/pkg/$f ] || die "not built: $f"
  cp $W/old/$f $W/exp.dtb; fdtput -t s $W/exp.dtb /soc@0/crypto@1dfa000 status disabled
  d=$(diff <(dtc -s -q -I dtb -O dts $W/exp.dtb) <(dtc -s -q -I dtb -O dts $W/pkg/$f) || true)
  [ -z "$d" ] && [ "$(fdtget -t s $W/pkg/$f /soc@0/crypto@1dfa000 status)" = disabled ] || { echo "$d" | head -20; die "$f differs from 2.4 beyond crypto status"; }
  echo "OK $f: only crypto status changed ($(m5 $W/old/$f) -> $(m5 $W/pkg/$f))"
done
chmod 0644 $W/pkg/boot/dtb-$KREL $W/pkg/boot/dtbs/*.dtb
dpkg-deb -f $OLD | sed 's/^Version: 2.4$/Version: 2.5/' > $W/pkg/DEBIAN/control
grep -qx 'Version: 2.5' $W/pkg/DEBIAN/control || die control
touch -d '2026-10-27 12:00 UTC' $W/pkg/boot $W/pkg/boot/dtbs $W/pkg/boot/dtb-$KREL $W/pkg/boot/dtbs/*.dtb
dpkg-deb --build --root-owner-group $W/pkg $NEW >/dev/null; dpkg-deb -c $NEW; m5 $NEW | tee $EV/linux-dtb-2.5.md5
( cd $W/pkg && find boot -type f | sort | xargs md5sum ) | tee $EV/linux-dtb-2.5-contents.md5
for R in /root/local-repo $LIVE/var/lib/local-repo $INST/opt/local-repo; do
  rm -f $R/linux-dtb-galaxybook3go_2.4_arm64.deb; install -m 0644 $NEW $R/
  ( cd $R && dpkg-scanpackages -m . /dev/null > Packages 2>/dev/null && gzip -9nc Packages > Packages.gz )
  grep -A1 '^Package: linux-dtb-galaxybook3go' $R/Packages | grep -qx 'Version: 2.5' || die "$R Packages"
  [ $(grep -c '^Package: linux-dtb-galaxybook3go' $R/Packages) = 1 ] || die "$R Packages has 2 dtb entries"; echo "OK repo $R"
done
for T in $INST $LIVE; do
  HELD=$(dpkg-query --admindir=$T/var/lib/dpkg -W -f '${Status}' linux-dtb-galaxybook3go | cut -d" " -f1)
  cp $NEW $T/tmp/dtb.deb; chroot $T dpkg -i --force-hold /tmp/dtb.deb >/dev/null; rm -f $T/tmp/dtb.deb
  [ "$HELD" = hold ] && echo "linux-dtb-galaxybook3go hold" | chroot $T dpkg --set-selections  # dpkg -i resets the selection to install
  [ "$(dpkg-query --admindir=$T/var/lib/dpkg -W -f '${Version}' linux-dtb-galaxybook3go)" = 2.5 ] || die "$T not 2.5"
  for f in dtb-$KREL dtbs/$DTS-chgled.dtb; do [ "$(m5 $T/boot/$f)" = "$(m5 $W/pkg/boot/$f)" ] || die "$T /boot/$f"; done
  chroot $T apt-mark showhold | grep -qx linux-dtb-galaxybook3go && echo "OK $T 2.5 installed, still held" || echo "INFO $T linux-dtb not held (as before?)"
done
S=$INST/usr/local/share/book3go/manifest.md5
for f in $(cd $W/pkg && find boot -type f | sort); do p=/$f; grep -q "  $p\$" $S && sed -i "\|  $p\$|d" $S; echo "$(m5 $INST$p)  $p" >> $S; done
install -m 0644 $S $OV/usr/local/share/book3go/manifest.md5
mkdir -p $OV/linux-dtb-2.5; cp $NEW $OV/linux-dtb-2.5/
echo R141_DTB_OK
