#!/bin/bash
# Release pipeline, stage 1: kernel .debs, DTBs and out-of-tree modules, collected into $OUT/kernel/.
# Run with BOOK3GO_CONFIG=<repo>/config.env.ci (the default when called from CI).
#
# Module signing key, in order of preference:
#   1. MODULE_SIGNING_KEY  environment variable holding a PEM (private key + self-signed cert), e.g. from a
#                          repository secret. Builds signed with it can load modules you build later.
#   2. $SIGNING_DIR/signing_key.pem  an existing key file.
#   3. otherwise an ephemeral key is generated for this build and destroyed at the end; nothing built
#      afterwards can be signed for this kernel (DKMS etc. need lockdown off or your own kernel).
# The private key is shredded from the build tree on exit, and so is a key from 1 or 3; the file of 2 is kept.
# Only the public certificate is kept, as $OUT/kernel/signing_cert.pem.
export BOOK3GO_CONFIG=${BOOK3GO_CONFIG:-$(cd "$(dirname "$0")/.." && pwd)/config.env.ci}
. "$(dirname "$0")/common.sh"
mkdir -p "$CI_ROOT" "$OUT/kernel"
EPHEMERAL=0
# A key from the environment or an ephemeral one lives in a private directory; an existing key file is never removed.
TMPKEY=
if [ -n "${MODULE_SIGNING_KEY:-}" ] || [ ! -f "$SIGNING_DIR/signing_key.pem" ]; then TMPKEY=$(mktemp -d "$CI_ROOT/key.XXXXXX"); export SIGNING_DIR=$TMPKEY; fi
scrub() {
  local f
  for f in ${TMPKEY:+"$TMPKEY/signing_key.pem"} "${KOUT:-$KSRC}/certs/signing_key.pem"; do
    if [ -f "$f" ]; then shred -u "$f" || rm -f "$f"; fi
  done
  if [ -n "$TMPKEY" ]; then rm -rf "${TMPKEY:?}"; fi
}
trap scrub EXIT
if [ -n "${MODULE_SIGNING_KEY:-}" ]; then
  umask 077; printf '%s\n' "$MODULE_SIGNING_KEY" > "$SIGNING_DIR/signing_key.pem"; umask 022
  grep -q "PRIVATE KEY" "$SIGNING_DIR/signing_key.pem" && grep -q "BEGIN CERTIFICATE" "$SIGNING_DIR/signing_key.pem" \
    || die "MODULE_SIGNING_KEY must hold a private key and a certificate (see scripts/gen-signing-key.sh)"
  echo "signing: key from MODULE_SIGNING_KEY"
elif [ -f "$SIGNING_DIR/signing_key.pem" ]; then
  echo "signing: existing $SIGNING_DIR/signing_key.pem"
else
  EPHEMERAL=1; "$REPO/scripts/gen-signing-key.sh" >/dev/null; echo "signing: ephemeral key for this build only"
fi
openssl x509 -in "$SIGNING_DIR/signing_key.pem" -noout -fingerprint -sha256

[ -d "$KSRC" ] || "$REPO/scripts/fetch-kernel.sh"
"$REPO/scripts/build-kernel.sh"
"$REPO/scripts/build-dtbs.sh"
"$REPO/scripts/build-modules.sh"

K=$(KREL); P=$(dirname "${KOUT:-$KSRC}")
cp "$P/linux-image-${K}_1.0_arm64.deb" "$OUT/kernel/"
# linux-headers is not part of the image but is published for building modules; refuse it if it carries a key
H="$P/linux-headers-${K}_1.0_arm64.deb"
if [ -f "$H" ]; then
  if dpkg-deb -c "$H" | grep -Eq 'signing_key\.pem|\.priv$'; then die "linux-headers contains a private key"; fi
  cp "$H" "$OUT/kernel/"
fi
rm -rf "$OUT/kernel/dtbs" "$OUT/kernel/updates"; cp -r "$WORK/dtbs" "$WORK/updates" "$OUT/kernel/"
openssl x509 -in "${KOUT:-$KSRC}/certs/signing_key.x509" -inform DER -out "$OUT/kernel/signing_cert.pem"
echo "$K" > "$OUT/kernel/KREL"
echo "$EPHEMERAL" > "$OUT/kernel/EPHEMERAL_KEY"
(cd "$OUT/kernel" && find . -type f ! -name SHA256SUMS -printf '%P\n' | sort | xargs sha256sum > SHA256SUMS)
ls -la "$OUT/kernel"
echo "CI_KERNEL_OK $K"
