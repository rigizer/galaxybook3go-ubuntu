#!/bin/bash
# r139 = r138 trees + nftables REJECT/LOG modules (modules-only; Image 77b209a2 unchanged, BT LE Audio already in r133 config + bluez main.conf).
#   7 modules (icecc build from kernel73 + r139 config, strip-debug) -> updates/net/... in both trees (survive a linux-image deb reinstall, like the other updates/),
#   /boot/config-KREL = patches/config/r139-kernel.config, depmod, INST manifest +7 lines (overlay copy too). initrds not regenerated (nft/bluetooth not packed in them).
set -euo pipefail
LIVE=/root/rootfs26 INST=/root/install-rootfs26 KREL=7.3.0-dirty R=/root/r139 EV=/root/port/evidence/r139 OV=/root/port/installed-overlay PORT=/root/port
CHPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
die() { echo "FAIL r139_finalize: $*"; exit 1; }
m5() { md5sum < "$1" | cut -c1-32; }
mkdir -p $EV
NO=$OV/nft-reject-log-2026-10-26; ( cd $NO && sha256sum -c --quiet SHA256SUMS ) || die "overlay SHA256SUMS"
CF=$PORT/patches/config/r139-kernel.config; cmp -s $CF $NO/files/boot/config-$KREL || die "overlay config != r139 config"
for o in NFT_REJECT NFT_REJECT_INET NFT_REJECT_IPV4 NFT_REJECT_IPV6 NFT_LOG NF_REJECT_IPV4 NF_REJECT_IPV6; do grep -qx "CONFIG_$o=m" $CF || die "$o"; done
for o in BT_LE BT_LE_L2CAP_ECRED; do grep -qx "CONFIG_$o=y" $CF || die "$o"; done
[ "$(diff <(grep -v "^#" $PORT/patches/config/r133-kernel.config | grep .) <(grep -v "^#" $CF | grep .) | grep -c "^[<>]")" = 7 ] || die "config diff vs r133 not exactly 7 set lines"
MODS=$(cd $NO/files/lib/modules/$KREL/updates && find . -name "*.ko" | sort); [ "$(echo "$MODS" | wc -l)" = 7 ] || die "7 modules"
MF=$INST/usr/local/share/book3go/manifest.md5; [ -f $R/manifest.r138 ] || cp $MF $R/manifest.r138; cp $R/manifest.r138 $EV/r138-manifest.md5
for T in $INST $LIVE; do N=$(basename $T)
  for m in $MODS; do install -D -m 0644 -o root -g root $NO/files/lib/modules/$KREL/updates/$m $T/lib/modules/$KREL/updates/${m#./}; done
  install -m 0644 -o root -g root $CF $T/boot/config-$KREL
  chroot $T env PATH=$CHPATH depmod -a $KREL
  for m in nft_reject nft_reject_inet nft_reject_ipv4 nft_reject_ipv6 nft_log nf_reject_ipv4 nf_reject_ipv6; do
    case "$(chroot $T env PATH=$CHPATH modinfo -k $KREL -n $m)" in /lib/modules/$KREL/updates/net/*) ;; *) die "$N modinfo -n $m";; esac; done
  for m in $MODS; do [ "$(modinfo -F vermagic $T/lib/modules/$KREL/updates/$m)" = "7.3.0-dirty SMP preempt mod_unload aarch64" ] || die "$N vermagic $m"; done
  echo "OK $N: 7 nft modules in updates/net, config r139, depmod"
done
for m in $MODS; do p=/lib/modules/$KREL/updates/${m#./}; grep -q "  $p\$" $MF || echo "$(m5 $INST$p)  $p" >> $MF; done
diff $R/manifest.r138 $MF > $EV/manifest-diff.txt || true; cat $EV/manifest-diff.txt
[ "$(grep -c "^>" $EV/manifest-diff.txt)" = 7 ] && [ "$(grep -c "^<" $EV/manifest-diff.txt)" = 0 ] || die "manifest diff not exactly +7"
install -m 0644 $MF $OV/usr/local/share/book3go/manifest.md5
mountpoint -q $INST/proc || mount -t proc proc $INST/proc; mountpoint -q $INST/dev || mount --bind /dev $INST/dev; mountpoint -q $INST/dev/pts || mount --bind /dev/pts $INST/dev/pts
set +e; chroot $INST env PATH=$CHPATH script -qec "/usr/local/sbin/book3go-postupdate-check --check" /dev/null > $EV/postupdate-check.txt 2>&1; rc=$?; set -e
umount $INST/dev/pts $INST/dev $INST/proc 2>/dev/null || true
cat $EV/postupdate-check.txt; [ $rc = 0 ] || die "postupdate-check rc=$rc"
echo R139_FINALIZE_OK
