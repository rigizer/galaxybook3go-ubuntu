#!/bin/bash
# r137 = r136 trees + CHANGES 121 (book3go-zram 8c0a7e40 2x RAM no mem_limit, 70-book3go-oomd.conf 943ecb7f)
#   + CHANGES 120 NPU base (Samsung CDSP 24 files, /opt/qcom/README, /etc/profile.d/book3go-npu.sh, licence)
#   + cmake 4.2.3 / ninja-build 1.13.2 (+ libjsoncpp26, librhash1) via dpkg -i in both trees (= fix_rootfs.sh 9r137b).
# Kernel, modules, initrds unchanged. None of these paths is in the INST manifest, so the manifest must be unchanged.
set -euo pipefail
LIVE=/root/rootfs26 INST=/root/install-rootfs26 R=/root/r137 EV=/root/port/evidence/r137 OV=/root/port/installed-overlay PORT=/root/port
CHPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
die() { echo "FAIL r137_finalize: $*"; exit 1; }
s2() { sha256sum < "$1" | cut -c1-64; }
mkdir -p $R $EV
ZO=$OV/zram-oomd-fix-2026-10-25; Z=usr/local/sbin/book3go-zram; OD=etc/systemd/system/user@.service.d/70-book3go-oomd.conf
ZS=8c0a7e405770c7ca2f07cc16416a96ef3551da60b37990e7b4dc83ec7d4dd589; OS=943ecb7f35e2327483b0836837ef32a2f8d720bdc6fe3474af0db9e2f209ea93
[ "$(s2 $ZO/$Z)" = $ZS ] && [ "$(s2 $PORT/book3go-zram)" = $ZS ] || die "overlay/repo book3go-zram not 8c0a7e40"
[ "$(s2 $ZO/$OD)" = $OS ] && [ "$(s2 $PORT/70-book3go-oomd.conf)" = $OS ] || die "overlay/repo oomd drop-in not 943ecb7f"
NPU=$OV/npu-base-2026-10-25; ( cd $NPU && sha256sum -c --quiet SHA256SUMS ) || die "npu SHA256SUMS"
BT=$PORT/extra-debs/r137-build; ( cd $BT && sha256sum -c --quiet SHA256SUMS ) || die "r137-build SHA256SUMS"
MF=$INST/usr/local/share/book3go/manifest.md5; [ -f $R/manifest.r136 ] || cp $MF $R/manifest.r136
for T in $INST $LIVE; do N=$(basename $T)
  install -D -m 0755 -o root -g root $ZO/$Z $T/$Z; install -D -m 0644 -o root -g root $ZO/$OD $T/$OD
  install -D -m 0644 -o root -g root $PORT/99-book3go-swap.conf $T/etc/sysctl.d/99-book3go-swap.conf
  sh -n $T/$Z || die "$N sh -n"
  # NPU base, same as fix_rootfs.sh 9r137
  install -d -m 0755 $T/usr/share/qcom/dsp/cdsp $T/opt/qcom $T/usr/share/doc/book3go-npu-base
  find $T/usr/share/qcom/dsp/cdsp -maxdepth 1 -type f ! -name .keep -delete
  install -m 0644 -o root -g root $NPU/files/usr/share/qcom/dsp/cdsp/* $T/usr/share/qcom/dsp/cdsp/
  install -m 0644 -o root -g root $NPU/files/opt/qcom/README $T/opt/qcom/README
  install -D -m 0644 -o root -g root $NPU/files/etc/profile.d/book3go-npu.sh $T/etc/profile.d/book3go-npu.sh
  install -m 0644 -o root -g root $NPU/license/* $T/usr/share/doc/book3go-npu-base/
  [ "$(find $T/usr/share/qcom/dsp/cdsp -maxdepth 1 -type f ! -name .keep | wc -l)" = 24 ] || die "$N cdsp count"
  # cmake / ninja, same as fix_rootfs.sh 9r137b
  rm -rf $T/tmp/r137-build; mkdir -p $T/tmp/r137-build; cp $BT/*.deb $T/tmp/r137-build/
  chroot $T env PATH=$CHPATH sh -c 'dpkg -i /tmp/r137-build/*.deb' > $EV/dpkg-$N.txt 2>&1 || { tail -20 $EV/dpkg-$N.txt; die "$N dpkg -i"; }
  rm -rf $T/tmp/r137-build
  echo "OK $N: zram 8c0a7e40, oomd 943ecb7f, npu 24 cdsp, $(chroot $T env PATH=$CHPATH cmake --version | head -1), ninja $(chroot $T env PATH=$CHPATH ninja --version)"
done
cmp $R/manifest.r136 $MF || die "INST manifest changed"
cp $R/manifest.r136 $EV/r136-manifest.md5
mountpoint -q $INST/proc || mount -t proc proc $INST/proc; mountpoint -q $INST/dev || mount --bind /dev $INST/dev; mountpoint -q $INST/dev/pts || mount --bind /dev/pts $INST/dev/pts
set +e; chroot $INST env PATH=$CHPATH script -qec "/usr/local/sbin/book3go-postupdate-check --check" /dev/null > $EV/postupdate-check.txt 2>&1; rc=$?; set -e
umount $INST/dev/pts $INST/dev $INST/proc 2>/dev/null || true
cat $EV/postupdate-check.txt; [ $rc = 0 ] || die "postupdate-check rc=$rc"
df -h $LIVE $INST | tee $EV/tree-df.txt
echo R137_FINALIZE_OK
