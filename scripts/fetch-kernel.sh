#!/bin/bash
# Download vanilla Linux 7.3 and the 7.3.11 stable patch, verify both against pinned sha256 values (taken from
# kernel.org's signed sha256sums.asc), unpack to $KSRC, apply the stable patch, then kernel/patches/series.
. "$(dirname "$0")/common.sh"
KBASE=7.3; KSTABLE=7.3.11
T=linux-$KBASE.tar.xz; T_SHA=87363c24f10e06321eb362765521094e94471f6bff8bce2d6b3e40f39f004953
P=patch-$KSTABLE.xz;   P_SHA=7a7aae6b19978e8131960787c1d12beaede28143abb5885ecef5bc9e9104a7ee
URL=https://cdn.kernel.org/pub/linux/kernel/v7.x
DL=$(cd "$(dirname "$KSRC")" && pwd); cd "$DL"
[ -f $T ] || curl -fSLO $URL/$T
[ -f $P ] || curl -fSLO $URL/$P
echo "$T_SHA  $T" | sha256sum -c - || die "tarball checksum"
echo "$P_SHA  $P" | sha256sum -c - || die "stable patch checksum"
[ -e "$KSRC" ] && die "$KSRC exists; remove it or point KSRC elsewhere"
[ "$(basename "$KSRC")" = linux-$KBASE ] || [ ! -e linux-$KBASE ] || die "$DL/linux-$KBASE exists; remove it first"
tar xf $T; [ "$(basename "$KSRC")" = linux-$KBASE ] || mv linux-$KBASE "$KSRC"
cd "$KSRC"
echo "apply $P"; xzcat "$DL/$P" | patch -p1 --forward -s --no-backup-if-mismatch || die "$P does not apply"
grep -qx "SUBLEVEL = ${KSTABLE##*.}" Makefile || die "Makefile SUBLEVEL is not ${KSTABLE##*.} after $P"
while read -r p; do [ -z "$p" ] || [ "${p#\#}" != "$p" ] && continue
  echo "apply $p"; patch -p1 --forward -s --no-backup-if-mismatch < "$REPO/kernel/patches/$p" || die "$p does not apply"
done < "$REPO/kernel/patches/series"
# gate: every patch must now reverse-apply (the tree really carries the series)
while read -r p; do [ -z "$p" ] && continue; patch -R -p1 --dry-run -s -f < "$REPO/kernel/patches/$p" >/dev/null || die "$p not reversible"; done < "$REPO/kernel/patches/series"
echo "FETCH_OK $KSRC ($KSTABLE + $(grep -c . "$REPO/kernel/patches/series") patches)"
