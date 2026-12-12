#!/bin/bash
# r144 = r143 with msm 0041 (kernel-modules/r154-msm-0041, 6ba41b10; CHANGES §185, plan §G). Generated from r143_build.sh; run with R143_FROM=modules_check on the r143 trees.
# r143 image = r142 trees + r154 kernel (7.3.0-dirty-r154: RCU_LAZY/NOCB + TEO, EDAC_QCOM=m, patches 0024-0030)
#   + all updates/ rebuilt from that tree (s2mm006 v3.12, msm, qmp-combo, q6apm, qcom_edac, a96t396, ...)
#   + r143_step.sh userspace (power-modes/uclamp/PPD fake/ordering fix, dp-maxrate, dp-linkcheck 0644, dp-recover + drop-in,
#     s2-verify, src-test (disabled), office auto-test, perf-tune, qcom_edac hold).
# Plan: notes/r143-image-plan.md, reconciled with CHANGES §144–§183 at build time (2026-10-29): KREL 7.3.0-dirty-r154,
# msm = r154 default + 0040 (kernel-modules/r154-msm-0040, 6ac9099b), office-dp hotplug sweep shipped disabled, gdm no-suspend (§170).
# Usage: R143_OFFICE_WINNER=none|<path to winner.conf> bash /root/port/r143_build.sh
set -euo pipefail
export LIVE=/root/rootfs26 INST=/root/install-rootfs26 PORT=/root/port
K=/work/k154; R154=/work/r154; R=/root/r144; EV=$PORT/evidence/r144
OLDK=7.3.0-dirty
KB=$PORT/kernel-builds/r154; MSM40=$PORT/kernel-modules/r154-msm-0041/msm.ko; MSM40MD5=6ba41b1079520af265368ccb62360818
OUT=$PORT/ubuntu-galaxybook3go-live-mbr.r144.img; R142IMG=$PORT/ubuntu-galaxybook3go-live-mbr.r143.img; CIMG=/root/ubuntu-galaxybook3go-live-mbr.img
CHPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
STEP=start; trap 'rc=$?; [ $rc = 0 ] || echo "FAILED at step: $STEP (rc=$rc) $(date -u +%T)"' EXIT
say() { STEP="$1"; echo; echo "##### STEP $1 $(date -u +%T)"; df -h /root | tail -1; }
die() { echo "FAIL r143_build: $*"; exit 1; }
m5() { md5sum < "$1" | cut -c1-32; }
mkdir -p $R $EV

say preflight
[ -e $OUT ] && die "$OUT already exists (never overwrite)"
[ -e $CIMG ] && die "container image $CIMG exists: compare with r142 df8443b0 and remove it first (plan §D5)"
[ "$(m5 $R142IMG)" = b9134df8e021d1fdf6da955fb57eabe1 ] || die "r143 reference image md5"
[ -n "${R143_OFFICE_WINNER:-}" ] || die "set R143_OFFICE_WINNER=none or the winner.conf path (plan §D2)"
grep -q R154_KBUILD_DONE $R154/run.out 2>/dev/null || die "r154 kernel build not done (plan §D1)"
( cd $R154 && md5sum -c --quiet md5.txt ) || die "r154 outputs md5"
KREL=$(cat $K/include/config/kernel.release); case $KREL in 7.3.0-dirty-r154) ;; *) die "KREL $KREL";; esac; export KREL
[ "$(awk '/^## 156./{f=1;n=0} f&&n++<30' $PORT/installed-overlay/CHANGES.md | grep -ci promot)" -gt 0 ] || die "CHANGES §156 (laptop boot + promote of r154) not recorded"
grep -q '^## 154\.' $PORT/installed-overlay/CHANGES.md || die "CHANGES §154 (perf-tune) not recorded"
KDEB=$KB/linux-image-${KREL}_1.0_arm64.deb; HDEB=$KB/linux-headers-${KREL}_1.0_arm64.deb
[ "$(m5 $KDEB)" = 261950bc0423f2ed4cabdfe5dc10e714 ] && [ "$(m5 $HDEB)" = 3d71fbbd8b8df0dceb4301938c5767d6 ] || die "kernel debs md5 (kernel-builds/r154)"
[ "$(m5 $MSM40)" = $MSM40MD5 ] || die "msm 0040 md5"; [ "$(modinfo -F vermagic $MSM40 | cut -d" " -f1)" = $KREL ] || die "msm 0040 vermagic"
( cd $KB/updates && find . -name "*.ko" | sort | xargs md5sum ) | cmp -s - $R154/updates.md5 || die "repo kernel-builds/r154/updates != /work/r154 updates.md5"
sed "s|^[0-9a-f]\{32\}  ./msm/msm.ko\$|$MSM40MD5  ./msm/msm.ko|" $R154/updates.md5 > $EV/r144-updates.md5; grep -q "^$MSM40MD5  ./msm/msm.ko\$" $EV/r144-updates.md5 || die "r144-updates.md5"
rm -rf $R/debx; dpkg-deb -x $KDEB $R/debx
[ "$(zcat -f $R/debx/boot/vmlinuz-$KREL | md5sum | cut -c1-32)" = "$(m5 $R154/Image)" ] || die "deb vmlinuz != r154 Image"
for o in RCU_LAZY RCU_NOCB_CPU RCU_NOCB_CPU_DEFAULT_ALL CPU_IDLE_GOV_TEO MODULE_SIG SECURITY_LOCKDOWN_LSM SECURITY_APPARMOR; do grep -q "^CONFIG_$o=y" $R154/.config || die "config $o"; done
grep -q '^CONFIG_EDAC_QCOM=m' $R154/.config || die "EDAC_QCOM"
# Wi-Fi gate (cleanup 2026-10-29): no Wi-Fi file may reach image p1. wifi.txt was deleted from both places; it must stay gone.
for w in /root/iso/wifi.txt $PORT/wifi.txt; do [ -e $w ] && die "$w exists: Wi-Fi files must not go into the image (notes/cleanup-2026-10-29.md)"; done
[ -z "$(find /root/iso -iname 'wifi*' -o -iname '*.nmconnection' -o -iname 'wpa_supplicant*.conf' | head -1)" ] || die "Wi-Fi file under /root/iso"
avail=$(df --output=avail -B1M /root | tail -1); [ "$avail" -gt 10000 ] || die "only ${avail} MB free on /root (need >10 GB: image + copy, plan §D5)"
cp $R154/md5.txt $EV/r154-md5.txt; cp $R154/updates.md5 $EV/r154-updates.md5; cp $R154/patches.txt $R154/diffconfig.txt $EV/
FROM=${R143_FROM:-start}
if [ $FROM = start ]; then
for T in $LIVE $INST; do [ -d $T/lib/modules/$OLDK ] || die "$T has no $OLDK (trees are not the r142 trees)"; done
else
# Resume (R143_FROM=modules_check): kernel_live..autoinstall already done by an earlier run of this script; check that state
[ $FROM = modules_check ] || die "R143_FROM must be modules_check"
for T in $LIVE $INST; do [ ! -e $T/lib/modules/$OLDK ] && [ -d $T/lib/modules/$KREL/updates ] && [ "$(zcat -f $T/boot/vmlinuz-$KREL | md5sum | cut -c1-32)" = "$(m5 $R154/Image)" ] || die "resume: $T not in post-kernel state"
  case "$(m5 $T/lib/modules/$KREL/updates/msm/msm.ko)" in 6ac9099b743276cb3927e54d6a0f5400|$MSM40MD5) ;; *) die "resume: $T msm not r143 0040 / r144 0041";; esac
  install -m 0644 $MSM40 $T/lib/modules/$KREL/updates/msm/msm.ko   # r144: msm 0041 (CHANGES §185); initrds are rebuilt below
  grep -q "package: linux-image-$KREL\$" $T/autoinstall.yaml || die "resume: $T autoinstall"
  [ "$(m5 $T/usr/local/sbin/book3go-office-dp-test)" = "$(m5 $PORT/installed-overlay/office-1440p144-2026-10-29/files/usr/local/sbin/book3go-office-dp-test)" ] && [ -f $T/etc/systemd/system/book3go-office-dp.service.d/20-off-by-default.conf ] && [ -s $T/etc/dconf/db/gdm ] || die "resume: $T step_9r143 not applied"; done
[ "$(chroot $INST dpkg-query -W -f='${db:Status-Abbrev}' linux-image-$KREL)" = "hi " ] || die "resume: INST kernel pkg not held"
chroot $INST dpkg-query -W linux-image-$OLDK >/dev/null 2>&1 && die "resume: old kernel pkg still installed"
[ -f $EV/r142-manifest.md5 ] || die "resume: no saved r142 manifest"
fi

if [ $FROM = start ]; then
say kernel_live
rm -rf $LIVE/lib/modules/$KREL; tar xf $R154/modules-$KREL.tar -C $LIVE
install -m 0644 $R154/Image $LIVE/boot/vmlinuz-$KREL; install -m 0644 $R154/System.map $LIVE/boot/System.map-$KREL; install -m 0644 $R154/.config $LIVE/boot/config-$KREL
install -m 0644 $MSM40 $LIVE/lib/modules/$KREL/updates/msm/msm.ko
rm -rf $LIVE/lib/modules/$OLDK $LIVE/boot/vmlinuz-$OLDK $LIVE/boot/System.map-$OLDK $LIVE/boot/config-$OLDK $LIVE/boot/initrd.img-$OLDK
say kernel_inst
cp $KDEB $INST/tmp/k.deb; cp $HDEB $INST/tmp/h.deb
mountpoint -q $INST/proc || mount -t proc proc $INST/proc; mountpoint -q $INST/sys || mount -t sysfs sysfs $INST/sys
mountpoint -q $INST/dev || mount --bind /dev $INST/dev; mountpoint -q $INST/dev/pts || mount --bind /dev/pts $INST/dev/pts
chroot $INST env PATH=$CHPATH apt-mark unhold linux-headers-$OLDK linux-image-$OLDK >/dev/null 2>&1 || true
set +e; chroot $INST env PATH=$CHPATH DEBIAN_FRONTEND=noninteractive LC_ALL=C dpkg -i /tmp/k.deb /tmp/h.deb > $EV/kinteg-dpkg.log 2>&1; rc=$?; set -e; tail -3 $EV/kinteg-dpkg.log; [ $rc = 0 ] || die "INST dpkg -i rc=$rc"
rm -f $INST/tmp/k.deb $INST/tmp/h.deb
rm -rf $INST/lib/modules/$KREL/updates; mkdir -p $INST/lib/modules/$KREL; tar xf $R154/modules-$KREL.tar -C $INST lib/modules/$KREL/updates
install -m 0644 $MSM40 $INST/lib/modules/$KREL/updates/msm/msm.ko
set +e; chroot $INST env PATH=$CHPATH DEBIAN_FRONTEND=noninteractive LC_ALL=C dpkg --purge linux-headers-$OLDK linux-image-$OLDK >> $EV/kinteg-dpkg.log 2>&1; rc=$?; set -e; [ $rc = 0 ] || die "INST purge rc=$rc"
umount $INST/dev/pts $INST/dev $INST/sys $INST/proc 2>/dev/null || true
rm -rf $INST/lib/modules/$OLDK
chroot $INST env PATH=$CHPATH apt-mark hold linux-image-$KREL linux-headers-$KREL >/dev/null

say step_9r143
LIVE=$LIVE INST=$INST PORT=$PORT KREL=$KREL R143_OFFICE_WINNER=$R143_OFFICE_WINNER bash -euo pipefail $PORT/r143_step.sh
cp $PORT/r143_step.sh $EV/step-9r143.sh

say autoinstall
# Kernel package pin (autoinstall.yaml line "package: linux-image-7.3.0-dirty") -> $KREL, and the noatime late-command
# (§154 perf-tune; the target fstab is written by curtin, so it is edited at install time, after update-grub's predecessor
# lines). $PORT/autoinstall.yaml stays the single source of truth (fix_rootfs.sh 9z): the edit is written back there.
AI=$PORT/autoinstall.yaml; cp $AI $EV/autoinstall.r142.yaml
NOAT="    - 'curtin in-target -- sh -c ''sed -i -E \"\\\\%^[^#].*[[:space:]]/[[:space:]]+ext4[[:space:]]% s%[[:space:]]defaults[[:space:]]% defaults,noatime %\" /etc/fstab; grep -Eq \"[[:space:]]/[[:space:]]+ext4[[:space:]]+[^[:space:]]*noatime\" /etc/fstab'''"
python3 - "$AI" "$KREL" "$NOAT" <<'PY'
import sys, yaml
p, krel, line = sys.argv[1], sys.argv[2], sys.argv[3]
t = open(p).read()
assert t.count("package: linux-image-7.3.0-dirty") == 1
t = t.replace("package: linux-image-7.3.0-dirty", "package: linux-image-" + krel)
if "defaults,noatime" not in t:
    anchor = "    - curtin in-target -- update-grub\n"
    assert t.count(anchor) == 1
    t = t.replace(anchor, "    # r143 (CHANGES §154 perf-tune): noatime on / in the target fstab (curtin writes it; fails the install if not applied)\n" + line + "\n" + anchor)
d = yaml.safe_load(t)
lc = d["autoinstall"]["late-commands"] if "autoinstall" in d else d["late-commands"]
assert any("defaults,noatime" in c for c in lc), "noatime late-command not parsed"
open(p, "w").write(t)
PY
diff $EV/autoinstall.r142.yaml $AI > $EV/autoinstall-diff.txt || true; cat $EV/autoinstall-diff.txt
for T in $LIVE $INST; do install -m 0644 $AI $T/autoinstall.yaml; done

fi
say modules_check
for T in $LIVE $INST; do N=$(basename $T); U=$T/lib/modules/$KREL/updates
  ( cd $U && find . -name '*.ko' | sort | xargs md5sum ) | diff - $EV/r144-updates.md5 >/dev/null || die "$N updates/ != r144-updates.md5 (r154 + msm 0041)"
  n=0; for f in $(find $T/lib/modules/$KREL -name '*.ko'); do [ "$(modinfo -F signer $f)" = "Build time autogenerated kernel key" ] || n=$((n+1)); done; [ $n = 0 ] || die "$N $n unsigned"
  [ "$(modinfo -F version $U/s2mm006.ko)" = 3.12 ] || die "$N s2mm006"
  chroot $T depmod -a $KREL
  [ -z "$(find $T -xdev \( -name 'signing_key.pem' -o -name 'signing_key.x509' -o -name '*.priv' \) | head -1)" ] || die "$N signing key in tree"
done

say initrd
for T in $LIVE $INST; do N=$(basename $T)
  mountpoint -q $T/proc || mount -t proc proc $T/proc; mountpoint -q $T/sys || mount -t sysfs sysfs $T/sys; mountpoint -q $T/dev || mount --bind /dev $T/dev
  rm -f $T/boot/initrd.img-$KREL; chroot $T env PATH=$CHPATH update-initramfs -c -k $KREL > $R/initrd-$N.log 2>&1 || die "$N update-initramfs"; tail -1 $R/initrd-$N.log
  umount $T/dev $T/sys $T/proc 2>/dev/null || true
  [ -s $T/boot/initrd.img-$KREL ] || die "$N initrd"; done
install -m 0644 $LIVE/boot/initrd.img-$KREL /root/iso/casper/initrd
install -m 0644 $LIVE/boot/vmlinuz-$KREL /root/iso/casper/vmlinuz

say manifest
MF=$INST/usr/local/share/book3go/manifest.md5
if [ $FROM = start ]; then cp $MF $EV/r142-manifest.md5; else cp $EV/r142-manifest.md5 $MF; fi; cp $EV/r142-manifest.md5 $R/manifest.r142
# drop every old-kernel path (/lib/modules/7.3.0-dirty/..., /boot/*-7.3.0-dirty); keep /boot/dtb-7.3.0-dirty (linux-dtb package, fixed name)
awk -v o="$OLDK" '{p=$2} p=="/boot/dtb-" o {print; next} index(p, "/lib/modules/" o "/")==1 {next} substr(p, length(p)-length(o)) == "-" o {next} {print}' $R/manifest.r142 > $MF
grep -E "7\.3\.0-dirty(/|\$)" $MF | grep -v "  /boot/dtb-$OLDK\$" && die "manifest: stale $OLDK line left"
PATHS="$(cd $INST && find lib/modules/$KREL/updates -type f | sed 's|^|/|') /boot/vmlinuz-$KREL /boot/initrd.img-$KREL /etc/modprobe.d/book3go-qcom-edac-hold.conf $(sed -n 's/^\([a-z][^ ]*\) 0[0-9]\{3\} [0-9a-f]\{64\} .*/\/\1/p' $PORT/r143_step.sh)"
for p in $PATHS; do s=$(m5 $INST$p); if grep -q "  $p\$" $MF; then sed -i "s|^[0-9a-f]\{32\}  $p\$|$s  $p|" $MF; else echo "$s  $p" >> $MF; fi; done
diff $R/manifest.r142 $MF > $EV/manifest-diff.txt || true
( cd $INST && md5sum -c --quiet <(sed 's|  /|  ./|' $MF) ) || die "manifest md5"
install -m 0644 $MF $PORT/installed-overlay/usr/local/share/book3go/manifest.md5

say postupdate
mountpoint -q $INST/proc || mount -t proc proc $INST/proc; mountpoint -q $INST/dev || mount --bind /dev $INST/dev; mountpoint -q $INST/dev/pts || mount --bind /dev/pts $INST/dev/pts
set +e; chroot $INST env PATH=$CHPATH script -qec "/usr/local/sbin/book3go-postupdate-check --check" /dev/null > $EV/postupdate-check.txt 2>&1; rc=$?; set -e
umount $INST/dev/pts $INST/dev $INST/proc 2>/dev/null || true
cat $EV/postupdate-check.txt; [ $rc = 0 ] || die "postupdate-check rc=$rc"

say rebuild_image
# r141_rebuild_image.sh hard-codes KREL=7.3.0-dirty; the r143 copy takes it from the environment.
# It also drops wifi.txt from FATTOOLS, so no Wi-Fi file is copied to p1 (cleanup 2026-10-29).
sed -e "s|^KREL=7.3.0-dirty;|KREL=$KREL;|" -e '/^FATTOOLS=/s| wifi\.txt||' $PORT/r141_rebuild_image.sh > $R/r143_rebuild_image.sh
grep -q "^KREL=$KREL;" $R/r143_rebuild_image.sh && bash -n $R/r143_rebuild_image.sh || die "rebuild script patch"
grep '^FATTOOLS=' $R/r143_rebuild_image.sh | grep -q wifi && die "wifi.txt still in FATTOOLS"
cp $R/r143_rebuild_image.sh $EV/
sync; echo 3 > /proc/sys/vm/drop_caches; K=$K LIVE=$LIVE INST=$INST nice -n 10 bash $R/r143_rebuild_image.sh

[ -e /root/iso/wifi.txt ] && die "wifi.txt appeared in /root/iso during the rebuild"
say copy
havail=$(df --output=avail -B1M $PORT | tail -1); [ "$havail" -gt 6000 ] || die "host C: only ${havail} MB free (image 4.3 GB + margin)"
[ -e $OUT ] && die "$OUT appeared during the build"
md5sum $CIMG | tee $EV/container-img.md5; cp $CIMG $OUT; sync
[ "$(m5 $OUT)" = "$(cut -c1-32 $EV/container-img.md5)" ] || die "host copy md5 != container md5"
ls -la $OUT; md5sum $OUT | tee $EV/host-img.md5
echo "R144_BUILD_DONE (next: bash $PORT/r144_gate.sh $OUT, then record md5 in README/CHANGES)"
