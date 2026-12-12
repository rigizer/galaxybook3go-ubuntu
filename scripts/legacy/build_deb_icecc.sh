#!/bin/bash
# Package the CURRENT kernel tree as .debs, using the SAME compiler the tree
# was built with.
#
# Why the CC matters here and not just for speed.
#
# build_kernel_icecc.sh's own header states the rule: kbuild records the exact
# compile command line per object in its .cmd file and recompiles anything
# whose recorded line differs from the current one. Running `make bindeb-pkg`
# with the plain cross-compiler after building with `CC="icecc ..."` therefore
# rebuilds the entire kernel -- which is exactly what happened on the first
# attempt at this step, and it had to be killed.
#
# So: same CC, same ICECC_VERSION, same everything as line 74-75 of
# build_kernel_icecc.sh.
#
# What this step is FOR. The installer's /opt/local-repo used to hold a kernel
# deb from a SEPARATE build whose .config differed from the live kernel's in 87
# options -- including CONFIG_DRM_SIMPLEDRM and CONFIG_SYSFB_SIMPLEFB being
# unset. simpledrm is the only working display path on this machine, so a
# successful install produced a laptop that booted to a black screen. curtin
# apt-installs the package named in install-sources.yaml over the top of the
# squashfs, so the deb wins. Building it from this tree makes the installed
# kernel byte-identical to the one the live session boots.
set -euo pipefail

ICECC_ENV=${ICECC_VERSION}
cd /root/kernel

if [ -f "$ICECC_ENV" ]; then
    export ICECC_VERSION="$ICECC_ENV"
    CCSET='icecc aarch64-linux-gnu-gcc'
    JOBS=8
    echo "== packaging with icecc (matches how the tree was built) =="
else
    CCSET='aarch64-linux-gnu-gcc'
    JOBS=4
    echo "== icecc env tarball missing; falling back to local CC =="
    echo "   (expect a full rebuild -- the tree was built with icecc)"
fi

# -dbg packages are ~100 MB and nothing installs them. Skipping keeps the
# offline repo small; the FAT partition it rides on is not large.
make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- \
     CC="$CCSET" -j"$JOBS" \
     KDEB_PKGVERSION=1.0 \
     bindeb-pkg

echo
echo "== debs for this kernel release =="
KREL=$(make -s ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- kernelrelease)
ls -la /root/linux-image-"$KREL"_*.deb /root/linux-headers-"$KREL"_*.deb 2>/dev/null || true
echo "KREL=$KREL"
