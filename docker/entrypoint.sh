#!/bin/bash
# Entrypoint: loop-mount the ext4 data images (Linux owners, modes, symlinks and case sensitivity survive a
# Windows/macOS host), bind the repository at /root/port, register nothing else. Optional iceccd worker.
set -u
for i in $(seq 8 31); do [ -e /dev/loop$i ] || mknod -m 0660 /dev/loop$i b 7 $i; done
IMG=/data/images
log(){ echo "[entrypoint $(date +%T)] $*"; }
mount_img(){  # name mountpoint
    local img=$IMG/$1.ext4 dst=$2
    mountpoint -q "$dst" && { log "$dst already mounted"; return 0; }
    [ -f "$img" ] || { log "$img missing, skipped"; return 0; }
    if [ -n "$(losetup -j "$img" 2>/dev/null)" ]; then log "FATAL: $img is already attached"; exit 1; fi
    e2fsck -p "$img" >/dev/null 2>&1; rc=$?
    [ $rc -le 1 ] || { log "FATAL: e2fsck $img rc=$rc (run e2fsck -f by hand)"; exit 1; }
    mkdir -p "$dst"; mount -o loop,noatime "$img" "$dst" || { log "FATAL: mount $img"; exit 1; }
    log "mounted $1 on $dst"
}
bind(){ mkdir -p "$2"; mountpoint -q "$2" || mount --bind "$1" "$2"; log "bound $1 on $2"; }
shutdown(){
    log "stopping"; pkill iceccd 2>/dev/null; sync
    for d in /root/port /root/rootfs26 /root/install-rootfs26 /root; do
        for m in $(awk -v d="$d/" 'index($2,d)==1{print $2}' /proc/mounts | sort -r); do umount -l "$m" 2>/dev/null; done
        mountpoint -q "$d" && { umount "$d" || umount -l "$d"; }
    done
    sync; log "unmounted"; exit 0
}
trap shutdown TERM INT
# Create the images once on the host side, e.g.:  truncate -s 48G home.ext4 && mkfs.ext4 -F home.ext4
mount_img home /root
mount_img install-rootfs26 /root/install-rootfs26
mount_img rootfs26 /root/rootfs26
bind /data/repo /root/port
[ -d /proc/sys/fs/binfmt_misc ] && ! mountpoint -q /proc/sys/fs/binfmt_misc && mount -t binfmt_misc binfmt_misc /proc/sys/fs/binfmt_misc 2>/dev/null
if ls /proc/sys/fs/binfmt_misc/ | grep -qx -e aarch64 -e qemu-aarch64; then log "binfmt aarch64 registered"
else log "WARNING: binfmt aarch64 missing; run once: docker run --rm --privileged tonistiigi/binfmt --install arm64"; fi
if [ -n "${ICECC_SCHEDULER:-}" ]; then
    : > /tmp/iceccd.log; chown icecc:icecc /tmp/iceccd.log 2>/dev/null
    iceccd -d -s "$ICECC_SCHEDULER" -N kernelbuild -m "$(nproc)" -b /var/cache/icecc -l /tmp/iceccd.log && log "iceccd started"
fi
log "ready"; sleep infinity & wait $!
