#!/bin/bash
# r138 = r137 trees + patched fastrpc.ko (patch 0022, initmem min 3 MB +2 MB unsigned PD; CHANGES 123-fastrpc)
#   in updates/ of both trees (kernel/drivers/misc/ stays stock = deb payload) (md5 5eb8b1b2 == laptop), depmod, INST manifest line + postupdate-check list
#   + QNN overlay (CHANGES 122: book3go-qnn-env, libsocid_shim.so, qnn-htp*.json) in both trees (= fix_rootfs.sh 9r138)
#   + refreshed npu-base profile.d (gcc11.2). No /opt/qcom/aisdk, no QAIRT binaries. Kernel Image unchanged (77b209a2), initrds unchanged (fastrpc not in them).
set -euo pipefail
LIVE=/root/rootfs26 INST=/root/install-rootfs26 KREL=7.3.0-dirty R=/root/r138 EV=/root/port/evidence/r138 OV=/root/port/installed-overlay PORT=/root/port
CHPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
die() { echo "FAIL r138_finalize: $*"; exit 1; }
m5() { md5sum < "$1" | cut -c1-32; }
mkdir -p $R/mods $EV
FK=$OV/fastrpc-initmem-2026-10-25/lib/modules/$KREL/updates/fastrpc.ko
[ "$(m5 $FK)" = 5eb8b1b2403275f2f73d8eb388656a6c ] && cmp -s $FK $R/mods/fastrpc.ko || die "fastrpc.ko overlay/secured copy not 5eb8b1b2"
[ "$(modinfo -F vermagic $FK)" = "7.3.0-dirty SMP preempt mod_unload aarch64" ] || die "vermagic"
( cd /root/kernel73 && patch -p1 -R --dry-run < $PORT/patches/0022-misc-fastrpc-unsigned-pd-initmem.patch >/dev/null ) || die "0022 not applied in /root/kernel73"
cmp -s /root/kernel73/drivers/misc/fastrpc.c /root/r138/fastrpc-build/fastrpc.c || die "kernel73 fastrpc.c != r138 build source"
# rebuilt-from-source module (icecc) has the same code as the laptop module (only build-id/path differ)
diff <(aarch64-linux-gnu-objdump -d /root/r138/fastrpc-build/fastrpc.ko | tail -n +4) <(aarch64-linux-gnu-objdump -d $FK | tail -n +4) >/dev/null || die "rebuilt fastrpc.ko code != laptop module"
QN=$OV/npu-qnn-2026-10-25; ( cd $QN && sha256sum -c --quiet SHA256SUMS ) || die "npu-qnn SHA256SUMS"
NPU=$OV/npu-base-2026-10-25; ( cd $NPU && sha256sum -c --quiet SHA256SUMS ) || die "npu-base SHA256SUMS"
MF=$INST/usr/local/share/book3go/manifest.md5; [ -f $R/manifest.r137 ] || cp $MF $R/manifest.r137
for T in $INST $LIVE; do N=$(basename $T)
  K=$T/lib/modules/$KREL/kernel/drivers/misc/fastrpc.ko
  [ -f $R/mods/fastrpc-stock-$N.ko ] || cp $K $R/mods/fastrpc-stock-$N.ko
  [ "$(m5 $R/mods/fastrpc-stock-$N.ko)" = 89d18db1a0b569b2be5af7a0f767085c ] || die "$N stock fastrpc.ko not 89d18db1"
  install -D -m 0644 -o root -g root $FK $T/lib/modules/$KREL/updates/fastrpc.ko
  install -m 0644 -o root -g root $R/mods/fastrpc-stock-$N.ko $K   # kernel/ stays == linux-image deb payload (stock 89d18db1); updates/ wins via depmod, as on the laptop
  chroot $T env PATH=$CHPATH depmod -a $KREL
  [ "$(chroot $T env PATH=$CHPATH modinfo -k $KREL -n fastrpc)" = /lib/modules/$KREL/updates/fastrpc.ko ] || die "$N modinfo -n fastrpc"
  # QNN files (= fix_rootfs.sh 9r138)
  install -D -m 0755 -o root -g root $QN/files/usr/local/bin/book3go-qnn-env $T/usr/local/bin/book3go-qnn-env
  install -D -m 0644 -o root -g root $QN/files/usr/local/lib/book3go/libsocid_shim.so $T/usr/local/lib/book3go/libsocid_shim.so
  install -D -m 0644 -o root -g root $QN/files/etc/book3go/qnn-htp.json $T/etc/book3go/qnn-htp.json
  install -D -m 0644 -o root -g root $QN/files/etc/book3go/qnn-htp-backend.json $T/etc/book3go/qnn-htp-backend.json
  install -D -m 0644 -o root -g root $NPU/files/etc/profile.d/book3go-npu.sh $T/etc/profile.d/book3go-npu.sh
  [ ! -e $T/opt/qcom/aisdk ] || die "$N has /opt/qcom/aisdk"
  echo "OK $N: fastrpc.ko 5eb8b1b2 (updates/; kernel/ stock), QNN 4 files, profile.d $(sha256sum < $T/etc/profile.d/book3go-npu.sh | cut -c1-8)"
done
# INST manifest + postupdate-check (as on the laptop, CHANGES 123-fastrpc)
grep -q "  /lib/modules/$KREL/updates/fastrpc.ko\$" $MF || echo "5eb8b1b2403275f2f73d8eb388656a6c  /lib/modules/$KREL/updates/fastrpc.ko" >> $MF
install -m 0755 -o root -g root $OV/usr/local/sbin/book3go-postupdate-check $INST/usr/local/sbin/book3go-postupdate-check
grep -q '^for m in .* fastrpc; do$' $INST/usr/local/sbin/book3go-postupdate-check || die "postupdate-check list"
diff $R/manifest.r137 $MF > $EV/manifest-diff.txt || true; cat $EV/manifest-diff.txt
[ "$(grep -c '^>' $EV/manifest-diff.txt)" = 1 ] && [ "$(grep -c '^<' $EV/manifest-diff.txt)" = 0 ] || die "manifest diff not exactly +fastrpc"
cp $R/manifest.r137 $EV/r137-manifest.md5
install -m 0644 $MF $OV/usr/local/share/book3go/manifest.md5
mountpoint -q $INST/proc || mount -t proc proc $INST/proc; mountpoint -q $INST/dev || mount --bind /dev $INST/dev; mountpoint -q $INST/dev/pts || mount --bind /dev/pts $INST/dev/pts
set +e; chroot $INST env PATH=$CHPATH script -qec "/usr/local/sbin/book3go-postupdate-check --check" /dev/null > $EV/postupdate-check.txt 2>&1; rc=$?; set -e
umount $INST/dev/pts $INST/dev $INST/proc 2>/dev/null || true
cat $EV/postupdate-check.txt; [ $rc = 0 ] || die "postupdate-check rc=$rc"
echo R138_FINALIZE_OK
