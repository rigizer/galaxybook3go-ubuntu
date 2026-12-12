#!/bin/bash
# subiquity refuses to start without cloud-init present.
#
# From the first successful boot's /var/log/installer/subiquity-server-debug.log:
#   subiquity.cloudinit:81 cloud-init not installed
#   arun_command called: ['cloud-init', 'status', '--wait']
#   FileNotFoundError: [Errno 2] No such file or directory: 'cloud-init'
# i.e. subiquity detects that cloud-init is missing, logs it, and then executes
# the binary anyway -- a fatal top-level error. Ubuntu's stock live ISO always
# ships cloud-init so upstream never hits this; our debootstrap-minimal rootfs
# does not. Install it into the live rootfs.
#
# The live session must not actually go hunting for cloud metadata (no network
# datasource here, and subiquity waits up to 600s on `cloud-init status
# --wait`), so pin the datasource list to NoCloud/None and drop in an empty
# seed. That makes cloud-init reach "done" almost immediately.
set -euo pipefail

# Overridable so the same script builds the 24.04 and 26.04 trees. This one
# was missed when the others were parameterised, so `LIVE=... bash` silently
# edited the 24.04 tree while reporting success.
LIVE="${LIVE:-/root/rootfs}"
CHPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

mount_chroot() {
    mkdir -p "$1/proc" "$1/sys" "$1/dev/pts"
    mountpoint -q "$1/proc" || mount -t proc proc "$1/proc"
    mountpoint -q "$1/sys"  || mount -t sysfs sysfs "$1/sys"
    mountpoint -q "$1/dev"  || mount --bind /dev "$1/dev"
    mountpoint -q "$1/dev/pts" || mount --bind /dev/pts "$1/dev/pts"
    rm -f "$1/etc/resolv.conf"; cp -L /etc/resolv.conf "$1/etc/resolv.conf"
}
umount_chroot() {
    # r111 (CHANGES.md 41): never leave the build host DNS in the tree.
    rm -f "$1/etc/resolv.conf"; ln -s ../run/systemd/resolve/stub-resolv.conf "$1/etc/resolv.conf"
    for m in dev/pts dev sys proc; do umount "$1/$m" 2>/dev/null || true; done
}

echo "== installing cloud-init into live rootfs =="
mount_chroot "$LIVE"
chroot "$LIVE" env PATH=$CHPATH apt-get update -qq
DEBIAN_FRONTEND=noninteractive chroot "$LIVE" env PATH=$CHPATH \
    apt-get install -y -qq cloud-init 2>&1 | tail -10

echo "== pinning datasource to NoCloud/None =="
mkdir -p "$LIVE/etc/cloud/cloud.cfg.d" "$LIVE/var/lib/cloud/seed/nocloud-net"
cat > "$LIVE/etc/cloud/cloud.cfg.d/99-book3go-live.cfg" <<'EOF'
# Live session: no cloud metadata exists here. Without this, cloud-init probes
# every datasource it knows and subiquity sits on `cloud-init status --wait`.
datasource_list: [ NoCloud, None ]
network:
  config: disabled

# Real-hardware finding (2026-09-20): cc_apt_configure logged
#   "handling apt config: {}"
# and then rewrote our apt configuration anyway, because preserve_sources_list
# defaults to false and the module has built-in defaults -- so it never lands in
# the "no applicable config" skip list. On arm64 that is not cosmetic: it
# replaced ports.ubuntu.com with archive.ubuntu.com and renamed 27 list files,
# pointing the live system at a mirror that carries no arm64 packages at all.
apt:
  preserve_sources_list: true
  primary:
    - arches: [default]
      uri: http://ports.ubuntu.com/ubuntu-ports
  security:
    - arches: [default]
      uri: http://ports.ubuntu.com/ubuntu-ports

# cloud-init runs `passwd -l ubuntu` and writes a 0-byte authorized_keys, so a
# live session whose installer aborts has no console password and no SSH key --
# exactly the state we were left in. This is a live image for bring-up, not a
# deployed system; keep a way back in.
users:
  - name: ubuntu
    lock_passwd: false
    plain_text_passwd: ubuntu
    groups: [adm, cdrom, dip, sudo]
    shell: /bin/bash
    sudo: "ALL=(ALL) NOPASSWD:ALL"

# SSH host keys: ed25519 only.
#
# Why this exists at all. openssh-client went in because subiquity's
# set_installer_password() -> user_key_fingerprints() shells out to ssh-keygen
# and an earlier image died with FileNotFoundError (README 3.58.5). That is the
# BINARY. Separately I wrote in README 3.61.14 that with no host keys "there is
# no way in by any route" -- i.e. the intent was a remote recovery path for a
# machine whose internal keyboard does not work.
#
# That intent was never actually fulfilled: openssh-SERVER was never installed,
# sshd does not exist in the image, and no sshd line appears anywhere in the
# real-hardware journal. cloud-init was spending 0.613s per boot generating host
# keys for a server that cannot run -- 0.558s of it on RSA alone.
#
# So: install the server (see build_rootfs_2604_stage2.sh) and generate ONE
# modern key instead of three. ed25519 took 0.019s on real hardware versus
# 0.558s for RSA. The recovery path becomes real at 3% of the cost.
ssh_genkeytypes: [ed25519]

# Both of these are no-ops on a casper overlay root and produce the only
# WARNING in an otherwise clean cloud-init log:
#   cc_resizefs.py[WARNING]: Device '/dev/cow' did not exist. cannot resize
# Turning them off means a warning in this log is a real warning.
growpart:
  mode: 'off'
resize_rootfs: false

# The recovery path only works if sshd will accept the password we just set.
ssh_pwauth: true
EOF
printf 'instance-id: book3go-live\nlocal-hostname: ubuntu\n' \
    > "$LIVE/var/lib/cloud/seed/nocloud-net/meta-data"
# A zero-length (or comment-only) user-data parses to None and cloud-init logs
# "empty cloud config" every boot. Give it a document that actually parses.
printf '#cloud-config
{}
' > "$LIVE/var/lib/cloud/seed/nocloud-net/user-data"

echo "== verify =="
chroot "$LIVE" env PATH=$CHPATH which cloud-init
chroot "$LIVE" env PATH=$CHPATH dpkg-query -W -f='${Package} ${Version}\n' cloud-init cloud-init-base 2>&1 || true
umount_chroot "$LIVE"
echo CLOUDINIT_DONE
