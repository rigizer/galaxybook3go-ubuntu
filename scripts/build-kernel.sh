#!/bin/bash
# Configure and build the kernel (Image, modules, dtbs) and the .deb packages from $KSRC.
# Rules learned the hard way: run Kconfig with the real compiler only, and never switch CC between plain gcc
# and icecc inside one tree (kbuild sees a different command line and rebuilds everything).
. "$(dirname "$0")/common.sh"
[ -d "$KSRC" ] || die "no $KSRC; run scripts/fetch-kernel.sh"
D=${KOUT:-$KSRC}; mkdir -p "$D/certs"
cp "$REPO/kernel/config-7.3.8-r154" "$D/.config"
if [ -f "$SIGNING_DIR/signing_key.pem" ]; then install -m 0600 "$SIGNING_DIR/signing_key.pem" "$D/certs/signing_key.pem"
else echo "note: no $SIGNING_DIR/signing_key.pem; the build will autogenerate a throwaway key (run gen-signing-key.sh to keep one)"; fi
make -C "$KSRC" ${KOUT:+O=$KOUT} ARCH=$ARCH CROSS_COMPILE=$CROSS_COMPILE olddefconfig </dev/null
"$KSRC/scripts/config" --file "$D/.config" --set-str LOCALVERSION "$LOCALVERSION"
make -C "$KSRC" ${KOUT:+O=$KOUT} ARCH=$ARCH CROSS_COMPILE=$CROSS_COMPILE olddefconfig </dev/null
command -v pahole >/dev/null || die "pahole (dwarves >= 1.25) is required, or BTF options silently drop out of the config"
# the resolved config must equal the reference (only LOCALVERSION may differ)
diff <(grep -v "^CONFIG_LOCALVERSION=" "$D/.config" | grep "^CONFIG_" | sort) <(grep -v "^CONFIG_LOCALVERSION=" "$REPO/kernel/config-7.3.8-r154" | grep "^CONFIG_" | sort) || die "config differs from kernel/config-7.3.8-r154 (toolchain or pahole version?)"
for o in MODULE_SIG RCU_LAZY CPU_IDLE_GOV_TEO SECURITY_LOCKDOWN_LSM; do grep -q "^CONFIG_$o=y" "$D/.config" || die "config $o"; done
grep -qx '# CONFIG_VIDEO_QCOM_IRIS is not set' "$D/.config" || die "IRIS must stay off (venus is used)"
if [ "${USE_ICECC:-0}" = 1 ]; then timeout 3 bash -c "cat </dev/null >/dev/tcp/$ICECC_SCHEDULER/8765" || die "icecc scheduler $ICECC_SCHEDULER unreachable (set USE_ICECC=0)"; fi
KMAKE -j"$JOBS" Image modules dtbs
KMAKE -j"$JOBS" KDEB_PKGVERSION=1.0 bindeb-pkg
echo "KREL=$(KREL)"; ls -la "$(dirname "$D")"/linux-image-*.deb
echo "BUILD_KERNEL_OK"
