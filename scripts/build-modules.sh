#!/bin/bash
# Build the out-of-tree drivers in drivers/ against the built kernel, strip and sign them.
# Output: $WORK/updates/*.ko  (install into /lib/modules/<krel>/updates/ in both rootfs trees, then depmod).
. "$(dirname "$0")/common.sh"
D=${KOUT:-$KSRC}; O=$WORK/updates; mkdir -p "$O"
for n in s2mm006 hid-book3go-kbd book3go-ec2 book3go-a96t396; do
  B=$WORK/build-$n; rm -rf "$B"; cp -r "$REPO/drivers/$n" "$B"
  KMAKE M="$B" modules
  ${CROSS_COMPILE}strip --strip-debug -o "$O/$n.ko" "$B/$n.ko"
  "$D/scripts/sign-file" sha512 "$D/certs/signing_key.pem" "$D/certs/signing_key.x509" "$O/$n.ko"
  echo "$n: $(modinfo -F vermagic "$O/$n.ko") version=$(modinfo -F version "$O/$n.ko")"
done
[ "$(modinfo -F version "$O/s2mm006.ko")" = 3.12 ] || die "s2mm006 is not v3.12"
echo "MODULES_OK $O"
