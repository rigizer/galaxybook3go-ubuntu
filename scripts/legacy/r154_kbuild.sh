#!/bin/bash
# r154 kernel (CHANGES §156): /root/kernel73 copied to /work/k154 (the tree itself stays the 7.3.0-dirty tree),
# config = tree .config (r141b + EDAC_QCOM=m) + LOCALVERSION=-r154 + RCU_LAZY/RCU_NOCB_CPU(_DEFAULT_ALL) + CPU_IDLE_GOV_TEO.
# Full icecc build (r119_build_kernel_icecc.sh, scheduler ${ICECC_SCHEDULER}), modules_install (strip + sign, r141 key in
# certs/), then every updates/ module of the laptop rebuilt from the same tree and signed. No laptop access here.
set -euo pipefail
S=/root/kernel73; K=/work/k154; R=/work/r154; P=/root/port; X="ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu-"
CCI="icecc aarch64-linux-gnu-gcc"; export ICECC_VERSION=${ICECC_VERSION}
die() { echo "FAIL r154_kbuild: $*"; exit 1; }
mkdir -p $R
timeout 3 bash -c "cat </dev/null >/dev/tcp/${ICECC_SCHEDULER}/8765" || die "icecc scheduler unreachable"
if [ ! -d $K ]; then echo "== copy tree $(date -u +%T)"; cp -a $S $K; fi
cd $K
cp $S/.config $R/config.base
for p in $P/patches/00[0-9][0-9]*.patch; do patch -R -p1 --dry-run -s -f < $p >/dev/null 2>&1 && echo "IN $(basename $p)" || echo "NOT-REVERSIBLE $(basename $p)"; done > $R/patches.txt
scripts/config --file .config --set-str LOCALVERSION "-r154" -e RCU_EXPERT -e RCU_NOCB_CPU -e RCU_NOCB_CPU_DEFAULT_ALL -e RCU_LAZY -e CPU_IDLE_GOV_TEO
make $X olddefconfig </dev/null >/dev/null
# RCU_EXPERT (needed for RCU_NOCB_CPU) makes TASKS_TRACE_RCU_NO_MB visible with default y (ARCH_WANTS_NO_INSTR);
# before it was n (invisible). Keep it n so nothing but the requested features changes.
scripts/config --file .config -d TASKS_TRACE_RCU_NO_MB
make $X olddefconfig </dev/null >/dev/null
grep -q '^# CONFIG_TASKS_TRACE_RCU_NO_MB is not set' .config || die "TASKS_TRACE_RCU_NO_MB"
for o in RCU_NOCB_CPU RCU_NOCB_CPU_DEFAULT_ALL RCU_LAZY CPU_IDLE_GOV_TEO CPU_IDLE_GOV_MENU MODULE_SIG DEBUG_INFO_BTF MODVERSIONS; do grep -q "^CONFIG_$o=y" .config || die "$o not y"; done
grep -q '^# CONFIG_RCU_LAZY_DEFAULT_OFF is not set' .config || die "RCU_LAZY_DEFAULT_OFF"
scripts/diffconfig $R/config.base .config | tee $R/diffconfig.txt
echo "== kbuild $(date -u +%T)"
export ICECC_DEBUG=debug ICECC_LOGFILE=$R/icecc-client.log
K=$K bash $P/r119_build_kernel_icecc.sh Image modules dtbs > $R/kbuild.log 2>&1 || { tail -30 $R/kbuild.log; die "kernel build"; }
unset ICECC_DEBUG ICECC_LOGFILE
echo "icecc remote jobs: $(grep -c 'Have to use host ${ICECC_SCHEDULER}' $R/icecc-client.log || true)"
KREL=$(cat include/config/kernel.release); echo "KREL=$KREL"; case $KREL in 7.3.0-dirty-r154) ;; *) die "krel $KREL";; esac
readelf -S vmlinux | grep -q '\.BTF' || die "no BTF"
cp .config $R/.config.kbuilt
echo "== modules_install $(date -u +%T)"
ST=$R/stage; rm -rf $ST
make $X CC="$CCI" INSTALL_MOD_PATH=$ST INSTALL_MOD_STRIP=1 modules_install > $R/modinst.log 2>&1 || die modules_install
M=$ST/lib/modules/$KREL; rm -f $M/build $M/source; U=$M/updates; mkdir -p $U/msm $U/net/ipv4/netfilter $U/net/ipv6/netfilter $U/net/netfilter
# in-tree modules that live in updates/ on the laptop (tree already carries every patch; q6apm-dai.c == /root/bf-q6apm copy)
cpk() { install -m 0644 $M/kernel/$1 $2; }
cpk drivers/gpu/drm/msm/msm.ko $U/msm/msm.ko
cpk drivers/phy/qualcomm/phy-qcom-qmp-combo.ko $U/
cpk drivers/misc/fastrpc.ko $U/
cpk sound/soc/qcom/qdsp6/snd-q6apm.ko $U/
cpk sound/soc/qcom/qdsp6/q6apm-dai.ko $U/
cpk sound/soc/qcom/snd-soc-sc8280xp.ko $U/
cpk drivers/edac/qcom_edac.ko $U/
for m in venus-core venus-dec venus-enc; do cpk drivers/media/platform/qcom/venus/$m.ko $U/; done
for m in net/netfilter/nft_reject.ko net/netfilter/nft_reject_inet.ko net/netfilter/nft_log.ko net/ipv4/netfilter/nf_reject_ipv4.ko net/ipv4/netfilter/nft_reject_ipv4.ko net/ipv6/netfilter/nf_reject_ipv6.ko net/ipv6/netfilter/nft_reject_ipv6.ko; do cpk $m $U/$m; done
[ "$(strings -a $U/venus-core.ko | grep -c 'qcom,sc7280-venus')" -gt 0 ] || die "venus sc7280"
# out-of-tree
for m in s2mm006-v3.12:s2mm006 hid-book3go-kbd:hid-book3go-kbd book3go-ec2:book3go-ec2 book3go-a96t396:book3go-a96t396; do
  d=${m%%:*}; n=${m##*:}; rm -rf $R/em-$n; mkdir $R/em-$n; cp $P/kernel-modules/$d/*.c $P/kernel-modules/$d/Makefile $R/em-$n/
  [ -f $P/kernel-modules/$d/Kbuild ] && cp $P/kernel-modules/$d/Kbuild $R/em-$n/
  make $X CC="$CCI" -C $K M=$R/em-$n modules > $R/$n.log 2>&1 || die $n
  aarch64-linux-gnu-strip --strip-debug -o $U/$n.ko $R/em-$n/$n.ko; done
[ "$(modinfo -F version $U/s2mm006.ko)" = 3.12 ] || die "s2mm006 not 3.12"
# rfcomm: BT_RFCOMM is off in the config; build it with a temporary config, restore, vmlinux must not change
B=$R/rfc-bak; rm -rf $B; mkdir -p $B
cp -a .config include/config/auto.conf include/generated/autoconf.h include/config/auto.conf.cmd $B/; cp -a include/generated/rustc_cfg $B/ 2>/dev/null || true
V0=$(md5sum < vmlinux)
scripts/config --file .config -m BT_RFCOMM -e BT_RFCOMM_TTY
make $X olddefconfig >/dev/null </dev/null
make $X CC="$CCI" -j8 modules_prepare > $R/rfcomm.log 2>&1
make $X CC="$CCI" -j8 M=net/bluetooth/rfcomm modules >> $R/rfcomm.log 2>&1 || die rfcomm
aarch64-linux-gnu-strip --strip-debug -o $U/rfcomm.ko net/bluetooth/rfcomm/rfcomm.ko
cp $B/.config .config; cp $B/auto.conf include/config/; cp $B/autoconf.h include/generated/; cp $B/auto.conf.cmd include/config/; [ -f $B/rustc_cfg ] && cp $B/rustc_cfg include/generated/
cmp -s .config $R/.config.kbuilt || die ".config not restored"
[ "$(md5sum < vmlinux)" = "$V0" ] || die "vmlinux changed by rfcomm step"
# sign the non-modules_install ones (sign_modules.sh skips already-signed)
K=$K bash $P/sign_modules.sh $U
for m in $(find $M -name '*.ko'); do
  [ "$(modinfo -F vermagic $m)" = "$KREL SMP preempt mod_unload modversions aarch64" ] || die "vermagic $m"
  [ "$(modinfo -F signer $m)" = "Build time autogenerated kernel key" ] || die "unsigned $m"; done
depmod -b $ST -e -F System.map $KREL 2> $R/depmod.err; [ ! -s $R/depmod.err ] || { cat $R/depmod.err; die depmod; }
cp arch/arm64/boot/Image System.map .config $R/
( cd $ST && tar cf $R/modules-$KREL.tar lib/modules/$KREL )
echo "nmods $(find $M -name '*.ko' | wc -l), updates $(find $U -name '*.ko' | wc -l)"
( cd $R && md5sum Image System.map .config modules-$KREL.tar ) | tee $R/md5.txt
( cd $U && find . -name '*.ko' | sort | xargs md5sum ) | tee $R/updates.md5
echo "R154_KBUILD_DONE $KREL $(date -u +%T)"
