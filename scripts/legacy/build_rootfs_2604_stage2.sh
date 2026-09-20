#!/bin/bash
# Stage 2 of the move to Ubuntu 26.04: install packages into the bootstrapped
# trees and carry over everything this port needs.
#
# The package list is written out by hand rather than copied from `apt-mark
# showmanual` on the 24.04 tree. That listing had 200+ entries because every
# pulled-in library had been marked manual, and most of those names are
# version-stamped (libpython3.12-stdlib, libapt-pkg6.0t64, gcc-14-base) and
# simply do not exist on 26.04. Naming only the top-level packages lets apt
# resolve the rest for the new release.
set -euo pipefail

LIVE=/root/rootfs26
INST=/root/install-rootfs26
OLD_LIVE=/root/rootfs
REPO=/root/local-repo
PORT=/root/port
CHPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

step() { echo; echo "===== $* ====="; }

mount_chroot() {
    mkdir -p "$1/proc" "$1/sys" "$1/dev/pts"
    mountpoint -q "$1/proc" || mount -t proc proc "$1/proc"
    mountpoint -q "$1/sys"  || mount -t sysfs sysfs "$1/sys"
    mountpoint -q "$1/dev"  || mount --bind /dev "$1/dev"
    mountpoint -q "$1/dev/pts" || mount --bind /dev/pts "$1/dev/pts"
    rm -f "$1/etc/resolv.conf"; cp -L /etc/resolv.conf "$1/etc/resolv.conf"
    # Keep services from being started inside the chroot; there is no init here
    # and a package that tries will hang the build.
    cat > "$1/usr/sbin/policy-rc.d" <<'EOF'
#!/bin/sh
exit 101
EOF
    chmod +x "$1/usr/sbin/policy-rc.d"
}
umount_chroot() {
    rm -f "$1/usr/sbin/policy-rc.d"
    # r111 (CHANGES.md 41): never leave the build host DNS in the tree.
    rm -f "$1/etc/resolv.conf"; ln -s ../run/systemd/resolve/stub-resolv.conf "$1/etc/resolv.conf"
    for m in dev/pts dev sys proc; do umount "$1/$m" 2>/dev/null || true; done
}

# Shared between both trees.
COMMON="ubuntu-minimal ubuntu-keyring ca-certificates locales tzdata sudo less
         vim-tiny whiptail kbd console-setup keyboard-configuration iso-codes
         cron rsyslog logrotate dbus udev systemd-sysv systemd-resolved
         systemd-timesyncd initramfs-tools e2fsprogs eject netbase iproute2
         iputils-ping netcat-openbsd dhcpcd-base network-manager netplan.io
         networkd-dispatcher python3 python3-yaml python3-apt distro-info
         lsb-release openssl parted gdisk dosfstools"

# Qualcomm userspace: the modem side of the port.
QCOM="rmtfs qrtr-tools tqftpserv protection-domain-mapper libqmi-utils
      modemmanager"

# Added because of what the first collections could not answer or outright
# broke on:
#   openssh-client        -- subiquity dies without ssh-keygen:
#                            FileNotFoundError: [Errno 2] ... 'ssh-keygen'
#                            in set_installer_password(); it also fixes
#                            cloud-init's three host-key warnings.
#   bluez, rfkill         -- hciconfig/bluetoothctl/rfkill were all "command
#                            not found", so Bluetooth userspace state was
#                            unmeasurable even though hci0 was up.
#   i2c-tools             -- no i2cdetect, which is why the i2c scanner had to
#                            be written from scratch in Python.
#   linux-firmware-realtek -- rtl_nic firmware for the USB ethernet dock.
#   gpiod                 -- gpioinfo/gpiomon. /sys/kernel/debug/gpio tells us
#                            a pin's electrical state but never which driver
#                            claimed it, and it cannot watch a line for edges.
#                            Two images were spent inferring the keyboard IRQ
#                            from bias settings; gpiomon measures it directly.
#   wpasupplicant         -- NetworkManager retried 6 times over 65s and gave
#                            up: "Failed to D-Bus activate wpa_supplicant
#                            service". The ath11k radio was up the whole time;
#                            wifi was unusable purely for want of this package.
#   wireless-regdb        -- "Direct firmware load for regulatory.db failed
#                            with error -2"; without it the radio is locked to
#                            world-roaming limits.
#   grub2-common          -- cc_grub_dpkg found no grub-probe and wrote an
#                            EMPTY string into the debconf key
#                            `grub-pc grub-efi/install_devices`. It was skipped
#                            this boot only because the merged cloud-config was
#                            empty; that is luck, not a fix.
# gpiod                 -- gpioinfo/gpiomon. debugfs shows a pin's electrical
#                          state but never which driver claimed it.
# wpasupplicant         -- NetworkManager retried 6 times over 65s and gave up:
#                          "Failed to D-Bus activate wpa_supplicant service".
# wireless-regdb        -- regulatory.db failed to load (-2).
# grub2-common          -- cc_grub_dpkg found no grub-probe and wrote an EMPTY
#                          string into grub-pc grub-efi/install_devices.
# linux-firmware-qualcomm-wireless
#                       -- qca/msbtfw11.{mbn,tlv}. Present in the 24.04 tree,
#                          lost in the move to 26.04.
# openssh-server        -- README 3.61.14 said that with no host keys "there is
#                          no way in by any route", but the SERVER was never
#                          installed, so that recovery path did not exist. On a
#                          machine whose internal keyboard does not work and
#                          whose installer has aborted three times, a second
#                          way in is worth ~1.5 MB.
#
# The five below are what subiquity's storage probe shells out to. Without them
# probert throws and the block probe falls back to restricted mode:
#   FileNotFoundError: [Errno 2] No such file or directory: 'pvscan'
#   ERROR probert.raid:39 Failed mdadm_assemble, mdadm command not found
#   ERROR probert.multipath:37 Failed to run cmd: ['multipathd', ...]
#   could not determine bios bios-vendor: dmidecode not found
#   ntfs volume size not found: ntfsresize not found
#
# ntfs-3g is the one that matters most on THIS machine. The internal disk is
# 116348928 of 116350976 KiB allocated -- Windows owns all of it, 2 MB spare.
# Without ntfsresize subiquity cannot even OFFER to shrink Windows, so guided
# partitioning has no candidate at all.
NEW="openssh-client bluez rfkill i2c-tools linux-firmware-realtek      gpiod wpasupplicant wireless-regdb grub2-common      linux-firmware-qualcomm-wireless openssh-server      lvm2 mdadm multipath-tools dmidecode ntfs-3g"

step "1/6 apt update in both trees"
for R in "$LIVE" "$INST"; do
    mount_chroot "$R"
    chroot "$R" env PATH=$CHPATH apt-get update -qq
    umount_chroot "$R"
done

step "2/6 live session packages"
mount_chroot "$LIVE"
DEBIAN_FRONTEND=noninteractive chroot "$LIVE" env PATH=$CHPATH \
    apt-get install -y --no-install-recommends $COMMON $QCOM $NEW cloud-init casper 2>&1 | tail -6
umount_chroot "$LIVE"

step "3/6 install-target packages"
mount_chroot "$INST"
DEBIAN_FRONTEND=noninteractive chroot "$INST" env PATH=$CHPATH \
    apt-get install -y --no-install-recommends $COMMON $QCOM $NEW parted gdisk dosfstools grub-efi-arm64 grub-efi-arm64-signed shim-signed efibootmgr 2>&1 | tail -6
umount_chroot "$INST"

step "4/6 local repo (our kernel, dtb and Samsung firmware)"
for R in "$LIVE:var/lib/local-repo" "$INST:opt/local-repo"; do
    d="${R%%:*}"; sub="${R##*:}"
    mkdir -p "$d/$sub"
    cp "$REPO"/*.deb "$REPO"/Packages "$REPO"/Packages.gz "$d/$sub/"
    # [trusted=yes] because these are locally built and unsigned.
    echo "deb [trusted=yes] file:///$sub ./" > "$d/etc/apt/sources.list.d/local-kernel.list"
    echo "-- $d/$sub: $(ls "$d/$sub"/*.deb | wc -l) debs"
done

step "5/6 kernel, dtb and firmware from the local repo"
mount_chroot "$INST"
chroot "$INST" env PATH=$CHPATH apt-get update -qq
KIMG=$(ls "$REPO"/linux-image-*_arm64.deb | head -1 | xargs -n1 basename | cut -d_ -f1)
DEBIAN_FRONTEND=noninteractive chroot "$INST" env PATH=$CHPATH \
    apt-get install -y -qq "$KIMG" linux-dtb-galaxybook3go linux-firmware-galaxybook3go 2>&1 | tail -5
umount_chroot "$INST"

# The live session needs the firmware but not the kernel package: its kernel
# comes from the ISO's vmlinuz, and installing the deb would only bloat the
# squashfs.
mount_chroot "$LIVE"
chroot "$LIVE" env PATH=$CHPATH apt-get update -qq
DEBIAN_FRONTEND=noninteractive chroot "$LIVE" env PATH=$CHPATH \
    apt-get install -y -qq linux-firmware-galaxybook3go 2>&1 | tail -5
umount_chroot "$LIVE"

step "6/6 carry over the installer"
# subiquity and its base snap are unpacked directories, not snaps managed by
# snapd -- there is no snapd in this image. Copying them is the whole install.
mkdir -p "$LIVE/snap"
cp -a "$OLD_LIVE/snap/core24" "$OLD_LIVE/snap/subiquity" "$LIVE/snap/"
for u in subiquity-server.service subiquity-tui.service subiquity-tui-serial.service; do
    cp "$PORT/$u" "$LIVE/etc/systemd/system/$u" 2>/dev/null \
        || cp "$OLD_LIVE/etc/systemd/system/$u" "$LIVE/etc/systemd/system/$u"
done
mkdir -p "$LIVE/etc/systemd/system/multi-user.target.wants"
for u in subiquity-server.service subiquity-tui.service; do
    ln -sf "../$u" "$LIVE/etc/systemd/system/multi-user.target.wants/$u"
done
ls -la "$LIVE/snap/" "$LIVE/etc/systemd/system/" | grep -E "subiquity|core24|total"

echo
echo "=== resulting sizes ==="
du -sh "$LIVE" "$INST"
chroot "$LIVE" env PATH=$CHPATH cat /etc/os-release | grep PRETTY_NAME
echo "ssh-keygen: $(ls "$LIVE"/usr/bin/ssh-keygen 2>/dev/null || echo MISSING)"
echo STAGE2_2604_DONE
