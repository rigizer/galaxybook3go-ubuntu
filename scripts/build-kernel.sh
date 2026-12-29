#!/bin/bash
# Configure and build the kernel (Image, modules, dtbs) and the .deb packages from $KSRC.
# Rules learned the hard way: run Kconfig with the real compiler only, and never switch CC between plain gcc
# and icecc inside one tree (kbuild sees a different command line and rebuilds everything).
. "$(dirname "$0")/common.sh"
[ -d "$KSRC" ] || die "no $KSRC; run scripts/fetch-kernel.sh"
D=${KOUT:-$KSRC}; mkdir -p "$D/certs"
REF=$REPO/kernel/config-7.3.11-r154
cp "$REF" "$D/.config"
if [ -f "$SIGNING_DIR/signing_key.pem" ]; then install -m 0600 "$SIGNING_DIR/signing_key.pem" "$D/certs/signing_key.pem"
else echo "note: no $SIGNING_DIR/signing_key.pem; the build will autogenerate a throwaway key (run gen-signing-key.sh to keep one)"; fi
make -C "$KSRC" ${KOUT:+O=$KOUT} ARCH=$ARCH CROSS_COMPILE=$CROSS_COMPILE olddefconfig </dev/null
"$KSRC/scripts/config" --file "$D/.config" --set-str LOCALVERSION "$LOCALVERSION"
# Optional fragment of allowed deltas (KCONFIG_FRAGMENT, e.g. kernel/ci.config). Its symbols are excluded from the
# reference comparison below and checked on their own instead.
FRAG_SYMS=()
if [ -n "${KCONFIG_FRAGMENT:-}" ]; then
  [ -f "$KCONFIG_FRAGMENT" ] || die "KCONFIG_FRAGMENT $KCONFIG_FRAGMENT missing"
  while IFS= read -r l; do
    if [[ $l =~ ^CONFIG_([A-Za-z0-9_]+)=(.*)$ ]]; then
      FRAG_SYMS+=("${BASH_REMATCH[1]}"); "$KSRC/scripts/config" --file "$D/.config" --set-val "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}"
    elif [[ $l =~ ^#\ CONFIG_([A-Za-z0-9_]+)\ is\ not\ set$ ]]; then
      FRAG_SYMS+=("${BASH_REMATCH[1]}"); "$KSRC/scripts/config" --file "$D/.config" --disable "${BASH_REMATCH[1]}"
    fi
  done < "$KCONFIG_FRAGMENT"
  echo "config fragment $KCONFIG_FRAGMENT: ${FRAG_SYMS[*]}"
fi
make -C "$KSRC" ${KOUT:+O=$KOUT} ARCH=$ARCH CROSS_COMPILE=$CROSS_COMPILE olddefconfig </dev/null
command -v pahole >/dev/null || die "pahole (dwarves >= 1.25) is required, or BTF options silently drop out of the config"
# the resolved config must equal the reference (only LOCALVERSION, the compiler banner and fragment symbols may differ;
# RUSTC_* only describe a rustc found on the host and are unused while CONFIG_RUST is off, which is still compared)
skip="^CONFIG_(LOCALVERSION|CC_VERSION_TEXT|RUSTC_[A-Z0-9_]+$( for s in "${FRAG_SYMS[@]}"; do printf '|%s' "$s"; done ))="
diff <(grep "^CONFIG_" "$D/.config" | grep -Ev "$skip" | sort) <(grep "^CONFIG_" "$REF" | grep -Ev "$skip" | sort) || die "config differs from kernel/config-7.3.11-r154 (toolchain or pahole version?)"
for s in "${FRAG_SYMS[@]}"; do
  want=$(grep -E "^(CONFIG_$s=|# CONFIG_$s is not set)" "$KCONFIG_FRAGMENT"); grep -qxF "$want" "$D/.config" || die "fragment symbol $s did not take ($want)"
done
for o in MODULE_SIG RCU_LAZY CPU_IDLE_GOV_TEO SECURITY_LOCKDOWN_LSM; do grep -q "^CONFIG_$o=y" "$D/.config" || die "config $o"; done
grep -qx '# CONFIG_VIDEO_QCOM_IRIS is not set' "$D/.config" || die "IRIS must stay off (venus is used)"
if [ "${USE_ICECC:-0}" = 1 ]; then timeout 3 bash -c "cat </dev/null >/dev/tcp/$ICECC_SCHEDULER/8765" || die "icecc scheduler $ICECC_SCHEDULER unreachable (set USE_ICECC=0)"; fi
KMAKE -j"$JOBS" Image modules dtbs
# DPKG_FLAGS=-d: build dependencies are checked above, and their names differ between cross and native hosts
KMAKE -j"$JOBS" KDEB_PKGVERSION=1.0 DPKG_FLAGS=-d bindeb-pkg
echo "KREL=$(KREL)"; ls -la "$(dirname "$D")"/linux-image-*.deb
echo "BUILD_KERNEL_OK"
