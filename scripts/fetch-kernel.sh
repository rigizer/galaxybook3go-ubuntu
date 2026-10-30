#!/bin/bash
# Download vanilla Linux 7.3, verify it against kernel.org's sha256sums, unpack to $KSRC and apply kernel/patches/series.
. "$(dirname "$0")/common.sh"
T=linux-7.3.tar.xz; SHA=87363c24f10e06321eb362765521094e94471f6bff8bce2d6b3e40f39f004953
cd "$(dirname "$KSRC")"
[ -f $T ] || curl -fSLO https://cdn.kernel.org/pub/linux/kernel/v7.x/$T
echo "$SHA  $T" | sha256sum -c - || die "tarball checksum"
[ -e "$KSRC" ] && die "$KSRC exists; remove it or point KSRC elsewhere"
tar xf $T; [ "$(basename "$KSRC")" = linux-7.3 ] || mv linux-7.3 "$KSRC"
cd "$KSRC"
while read -r p; do [ -z "$p" ] || [ "${p#\#}" != "$p" ] && continue
  echo "apply $p"; patch -p1 --forward -s --no-backup-if-mismatch < "$REPO/kernel/patches/$p" || die "$p does not apply"
done < "$REPO/kernel/patches/series"
# gate: every patch must now reverse-apply (the tree really carries the series)
while read -r p; do [ -z "$p" ] && continue; patch -R -p1 --dry-run -s -f < "$REPO/kernel/patches/$p" >/dev/null || die "$p not reversible"; done < "$REPO/kernel/patches/series"
echo "FETCH_OK $KSRC"
