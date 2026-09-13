#!/bin/bash
# Give subiquity something to install.
#
# Without this the installer gets as far as the disk screen and then has no
# filesystem to lay down. subiquity reads its catalog from
# /cdrom/casper/install-sources.yaml (SOURCES_DEFAULT_PATH in
# subiquity/server/controllers/source.py); with no such file it falls back to
# legacy_server_entry, which points at /media/filesystem -- a path that does
# not exist on our media. So: ship the target rootfs as its own squashfs and
# name it in a catalog.
#
# subiquity turns each entry into a curtin source URI as
#   "<type>://" + os.path.join(dirname(catalog), variation.path)
# and curtin's get_handler_for_source accepts type "fsimage" for a single
# squashfs, which is what we have.
set -euo pipefail

# Both rootfs trees are overridable so the same pipeline can build the 24.04
# set and the 26.04 set without editing scripts:
#   LIVE=/root/rootfs26 INST=/root/install-rootfs26 bash <script>
INST="${INST:-/root/install-rootfs}"
ISO=/root/iso
# THE NAME IS LOAD-BEARING. Do not "clean it up" back to something
# descriptive.
#
# casper globs <media>/<live-media-path>/*.squashfs alphabetically and PREPENDS
# each hit to rofslist (scripts/casper:650-651, 670), so the list ends up
# reverse-alphabetical and the LAST-sorted name becomes the FIRST lowerdir --
# which in overlayfs is the TOP layer. With the old descriptive name the media
# mounted as
#     lowerdir=/ubuntu-server-galaxybook3go.squashfs:/filesystem.squashfs
# (measured: results/0-120818/79-overlay-mounts.txt), i.e. the INSTALL TARGET
# root shadowed the LIVE root. That root has 305 packages and no cloud-init, so
# subiquity's dpkg-query for cloud-init/cloud-init-base exited 1, its version
# came back "", "" >= "22.4" is False, it fell to the legacy status parser,
# which only accepts a line STARTING "status:" while cloud-init prints progress
# dots first -- None -> TypeError (server.py:936) -> {"state":"ERROR"} -> "An
# error occurred. Press enter to start a shell".
#
# casper skips exactly two basenames, unconditionally, by exact string compare
# (scripts/casper:653-657, verified in the SHIPPED initrd, not just the source
# tree): "ltsp.squashfs" and "server.squashfs". Naming our install source
# server.squashfs is therefore casper's own escape hatch: the live root becomes
# filesystem.squashfs alone. The catalog below is generated from this same
# variable, and subiquity resolves path: against dirname(catalog)
# (subiquity/models/source.py:124,167), so the installer still finds it.
#
# The id: field below is NOT the path and must stay as it is -- autoinstall.yaml
# and build_rootfs_2604_stage3.sh match on the id.
SQFS=server.squashfs

# The LIVE root's name, needed below by the stale-blob sweep. It is NOT written
# by this script -- rebuild_image.sh writes it -- so it is restated here, and a
# restated literal that drives an `rm -f` is exactly the drift this round is
# fixing elsewhere. So it is cross-checked against the file that owns it, and a
# mismatch refuses instead of deleting: if rebuild_image.sh ever renames the
# live squashfs, the worst case must be a failed build, never a build that
# deletes the live root and ships an image with nothing to boot.
LIVESQ=filesystem.squashfs
SELFDIR=$(cd "$(dirname "$0")" && pwd)
if [ -f "$SELFDIR/rebuild_image.sh" ]; then
    grep -q "mksquashfs \"\$LIVE\" \"\$ISO/casper/$LIVESQ\"" "$SELFDIR/rebuild_image.sh" || {
        echo "FAIL rebuild_image.sh no longer builds \$ISO/casper/$LIVESQ -- refusing to run a sweep whose keep-list is stale" >&2
        exit 1
    }
else
    echo "FAIL cannot find $SELFDIR/rebuild_image.sh to confirm the live squashfs name" >&2
    exit 1
fi

echo "== squash the install target rootfs =="
# Inherited from rebuild_image.sh, which reads it out of the kernel config.
# Standalone runs fall back to gzip, the one decompressor every Ubuntu
# arm64 kernel has built in.
COMP="${SQUASHFS_COMP:-gzip}"
echo "squashfs compressor: $COMP"
rm -f "$ISO/casper/$SQFS"
# A rename leaves the OLD blob behind. `rm -f $SQFS` only removes the new name,
# and build_usb_img.sh copies the whole casper directory with `mcopy -s`, not a
# list -- so a leftover would ship, casper would glob it, and lowerdir= would be
# byte-for-byte the bug this rename exists to fix while server.squashfs sat
# beside it looking like the fix landed. Remove every squashfs that is neither
# the live root nor the current install source.
for stale in "$ISO"/casper/*.squashfs; do
    [ -f "$stale" ] || continue
    case "$(basename "$stale")" in
        "$LIVESQ"|"$SQFS") ;;
        *) echo "rm   stale install squashfs $(basename "$stale")"; rm -f "$stale" ;;
    esac
done
mksquashfs "$INST" "$ISO/casper/$SQFS" \
    -mem 1G -processors 3 -comp gzip -noappend -no-xattrs \
    -e 'var/cache/apt/archives/*.deb' 'var/lib/apt/lists/*' 'tmp/*' 'lost+found'
ls -la "$ISO/casper/$SQFS"
# Same superblock check as rebuild_image.sh: trust the blob, not the flag.
GOT=$(unsquashfs -s "$ISO/casper/$SQFS" 2>/dev/null | awk '/^Compression/ {print $2}')
[ "$GOT" = "$COMP" ] || { echo "FAIL $SQFS is '$GOT', expected '$COMP'" >&2; exit 1; }
echo "OK   $SQFS compression=$GOT"

# `size` is what the installer shows the user and what it uses to sanity-check
# free space, so it must be the *uncompressed* size, not the squashfs size.
SIZE=$(du -sx --block-size=1 "$INST" | cut -f1)

# Our own kernel is already inside that squashfs. If the catalog left this at
# the upstream default of linux-generic, curtin would pull a stock arm64
# kernel onto the target that has no devicetree for this machine and will not
# boot it.
KVER=$(chroot "$INST" env PATH=/usr/sbin:/usr/bin:/sbin:/bin \
       dpkg-query -W -f='${Package}\n' 2>/dev/null | awk '/^linux-image-[0-9]/ && !x {print; x=1}')  # r111: awk not grep -m1 (SIGPIPE rc=141 under pipefail)

echo "== write install-sources.yaml (size=$SIZE kernel=$KVER) =="
cat > "$ISO/casper/install-sources.yaml" <<EOF
version: 1
sources:
  - variant: server
    id: ubuntu-server-galaxybook3go
    name:
      en: Ubuntu Server (Galaxy Book3 Go)
    description:
      en: Ubuntu 26.04 with the SC7280 kernel, hand-written devicetree and Samsung-signed Qualcomm firmware.
    path: $SQFS
    type: fsimage
    default: true
    size: $SIZE
    locale_support: none
kernel:
  default: $KVER
EOF
cat "$ISO/casper/install-sources.yaml"
echo INSTALL_SOURCE_DONE
