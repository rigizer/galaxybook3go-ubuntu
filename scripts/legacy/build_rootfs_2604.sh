#!/bin/bash
# Stage 1 of moving the port from Ubuntu 24.04 (noble) to 26.04 (resolute).
#
# Builds a fresh arm64 base for both the live session and the install target,
# in NEW directories. The working 24.04 trees are left untouched until the new
# ones are proven on real hardware, because a bad rootfs is not something we
# want to discover with no way back.
#
# resolute really is 26.04 -- from http://ports.ubuntu.com/ubuntu-ports/dists/resolute/Release:
#     Origin: Ubuntu / Suite: resolute / Version: 26.04 / Codename: resolute
#     Date: Thu, 23 Apr 2026 17:07:15 UTC
#     Architectures: amd64 amd64v3 arm64 armhf i386 ppc64el riscv64 s390x
set -euo pipefail

SUITE=resolute
MIRROR=http://ports.ubuntu.com/ubuntu-ports
LIVE=/root/rootfs26
INST=/root/install-rootfs26
OLD_LIVE=/root/rootfs

step() { echo; echo "===== $* ====="; }

step "0/3 prerequisites"
# debootstrap 1.0.134 predates 26.04 and has no script for it. Every modern
# Ubuntu suite uses the same bootstrap procedure, so pointing resolute at the
# noble script is the normal way to do this, not a hack.
if [ ! -e "/usr/share/debootstrap/scripts/$SUITE" ]; then
    ln -sf noble "/usr/share/debootstrap/scripts/$SUITE"
    echo "linked debootstrap script $SUITE -> noble"
fi
# Proof that arm64 binaries can execute here; without it debootstrap's second
# stage silently produces a broken tree.
chroot "$OLD_LIVE" /bin/true && echo "arm64 execution OK (binfmt + qemu-aarch64-static)"

step "1/3 debootstrap the live base"
if [ -d "$LIVE/usr" ]; then
    echo "$LIVE already bootstrapped; skipping"
else
    rm -rf "$LIVE"
    # minbase keeps the live image small; everything else is installed
    # deliberately in stage 2 so the package list is explicit and reviewable.
    debootstrap --arch=arm64 --variant=minbase \
        --components=main,universe,restricted,multiverse \
        "$SUITE" "$LIVE" "$MIRROR"
fi
chroot "$LIVE" cat /etc/os-release | grep -E "PRETTY_NAME|VERSION_ID|VERSION_CODENAME"

step "2/3 debootstrap the install target base"
if [ -d "$INST/usr" ]; then
    echo "$INST already bootstrapped; skipping"
else
    rm -rf "$INST"
    debootstrap --arch=arm64 --variant=minbase \
        --components=main,universe,restricted,multiverse \
        "$SUITE" "$INST" "$MIRROR"
fi
chroot "$INST" cat /etc/os-release | grep -E "PRETTY_NAME|VERSION_ID"

step "3/3 apt sources"
for R in "$LIVE" "$INST"; do
    cat > "$R/etc/apt/sources.list" <<EOF
deb $MIRROR $SUITE main universe restricted multiverse
deb $MIRROR $SUITE-updates main universe restricted multiverse
deb $MIRROR $SUITE-security main universe restricted multiverse
EOF
    echo "-- $R"; cat "$R/etc/apt/sources.list"
done

echo
echo "sizes:"
du -sh "$LIVE" "$INST"
echo BOOTSTRAP_2604_DONE
