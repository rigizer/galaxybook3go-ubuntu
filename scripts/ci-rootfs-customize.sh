#!/bin/bash
# mmdebstrap customize hook for ci-build-rootfs.sh. $1 = the root filesystem directory.
# Environment from ci-build-rootfs.sh: REPO OUT K ROOT_UUID PROFILE.
set -euo pipefail
R=$1
C=$REPO/image/ci
inch() { chroot "$R" env DEBIAN_FRONTEND=noninteractive LC_ALL=C.UTF-8 PATH=/usr/sbin:/usr/bin:/sbin:/bin "$@"; }
step() { echo "== customize: $*"; }

step "redistributable firmware from the Ubuntu archive (image/ci/firmware-allow.txt)"
rm -f "$R/etc/apt/preferences.d/book3go-ci-no-linux-firmware"
D=$R/tmp/fwdeb; mkdir -p "$D"
fwpkgs=$(grep -v '^\s*#' "$C/firmware-allow.txt" | awk 'NF{print $1}' | sort -u)
(cd "$D" && for p in $fwpkgs; do inch sh -c "cd /tmp/fwdeb && apt-get download -q $p"; done)
DOC=$R/usr/share/doc/book3go-firmware-free; mkdir -p "$DOC"
SRC=$DOC/SOURCES
echo "# Firmware in this image that did not come from an installed package. Format:" > "$SRC"
echo "# <sha256>  <path>  <source package>=<version>  <file in the package>" >> "$SRC"
for p in $fwpkgs; do
  deb=$(ls "$D"/${p}_*.deb); ver=$(dpkg-deb -f "$deb" Version)
  X=$D/x-$p; mkdir -p "$X"; dpkg-deb -x "$deb" "$X"
  for lic in "$X"/usr/share/doc/$p/*; do [ -f "$lic" ] && cp "$lic" "$DOC/$p.$(basename "$lic")"; done
  grep -v '^\s*#' "$C/firmware-allow.txt" | awk -v p="$p" '$1==p{print $2}' | while read -r f; do
    if [ -f "$X/$f" ]; then s="$X/$f"; n=$f
    elif [ -f "$X/$f.zst" ]; then zstd -q -d -f "$X/$f.zst" -o "$X/$f"; s="$X/$f"; n=$f.zst
    else echo "FAIL firmware $f not in $p $ver" >&2; exit 1; fi
    install -D -m 0644 "$s" "$R/$f"
    echo "$(sha256sum < "$R/$f" | cut -c1-64)  /$f  $p=$ver  $n" >> "$SRC"
  done
done
rm -rf "$D"
cat "$SRC"

step "audio topology (built from audio/topology/ by scripts/build-topology.sh)"
T=SC7280-GalaxyBook3Go-tplg.bin
AC=$(cat "$OUT/topology/COMMIT")
install -m 0644 "$OUT/topology/LICENSE.BSD-3-Clause" "$DOC/audioreach-topology.LICENSE.BSD-3-Clause"
echo "# Built from source, not a package: audio/topology/B3G-SPK-LPI-E.m4 with the macros of" >> "$SRC"
echo "# https://github.com/linux-msm/audioreach-topology (BSD-3-Clause, audioreach-topology.LICENSE.BSD-3-Clause)" >> "$SRC"
# second path: the firmware_class.path of /etc/grub.d/42_book3go, used if grub-mkconfig writes the menu
for f in usr/lib/firmware/qcom/qcs6490/$T usr/lib/firmware/book3go-spk3e/qcom/qcs6490/$T; do
  install -D -m 0644 "$OUT/topology/$T" "$R/$f"
  echo "$(sha256sum < "$R/$f" | cut -c1-64)  /$f  audioreach-topology=$AC  audio/topology/B3G-SPK-LPI-E.m4" >> "$SRC"
done

step "diversions (package updates must not replace these files)"
# only files this image replaces: the list also names a Bluetooth library that only the installer image ships
while IFS='|' read -r f d; do
  [ -n "$f" ] && [ -e "$REPO/rootfs-overlay$f" ] || continue
  if [ -e "$R$f" ]; then inch dpkg-divert --local --rename --divert "$d" --add "$f"
  else inch dpkg-divert --local --no-rename --divert "$d" --add "$f"; fi
done < "$REPO/rootfs-overlay/usr/local/share/book3go/diversions.list"
# Kernel hooks and the postinst of grub-efi-arm64 run update-grub, which would replace the image's GRUB menu.
inch dpkg-divert --local --rename --divert /usr/sbin/update-grub.distrib --add /usr/sbin/update-grub

step "rootfs-overlay (minus image/ci/overlay-exclude.txt) and image/ci/overlay"
EXC=$(mktemp); grep -v '^\s*#' "$C/overlay-exclude.txt" | sed '/^$/d; s|^|/|' > "$EXC"
tar -C "$REPO/rootfs-overlay" --exclude-from=<(sed 's|^/|./|' "$EXC") --owner=0 --group=0 --mode=u=rwX,go=rX -cf - . | tar -C "$R" -xf - --no-same-owner --no-overwrite-dir
rm -f "$EXC"
tar -C "$C/overlay" --owner=0 --group=0 --mode=u=rwX,go=rX -cf - . | tar -C "$R" -xf - --no-same-owner --no-overwrite-dir
for x in $(grep -v '^\s*#' "$C/overlay-exclude.txt" | sed '/^$/d'); do [ ! -e "$R/$x" ] || { echo "FAIL excluded $x present" >&2; exit 1; }; done

step "kernel $K, out-of-tree modules, DTBs"
cp "$OUT/kernel/linux-image-${K}_1.0_arm64.deb" "$R/tmp/"
inch dpkg -i "/tmp/linux-image-${K}_1.0_arm64.deb"
rm -f "$R/tmp/linux-image-${K}_1.0_arm64.deb"
install -d "$R/usr/lib/modules/$K/updates"
install -m 0644 "$OUT"/kernel/updates/*.ko "$R/usr/lib/modules/$K/updates/"
inch depmod -a "$K"
install -d "$R/boot/dtbs"
install -m 0644 "$OUT"/kernel/dtbs/*.dtb "$R/boot/dtbs/"
install -D -m 0644 "$OUT/kernel/signing_cert.pem" "$R/usr/share/doc/book3go-firmware-free/module-signing-cert.pem"

install -m 0755 "$REPO/scripts/install-firmware.sh" "$R/usr/local/sbin/book3go-install-firmware"
install -D -m 0644 "$REPO/firmware-checklist.md5" "$R/usr/share/book3go/firmware-checklist.md5"

step "system settings"
echo galaxybook3go > "$R/etc/hostname"
printf '127.0.0.1\tlocalhost\n127.0.1.1\tgalaxybook3go\n::1\tlocalhost ip6-localhost ip6-loopback\n' > "$R/etc/hosts"
printf 'UUID=%s\t/\text4\terrors=remount-ro,noatime\t0\t1\n' "$ROOT_UUID" > "$R/etc/fstab"
printf 'ROOT_UUID=%s\nPROFILE=%s\nKREL=%s\n' "$ROOT_UUID" "$PROFILE" "$K" > "$R/etc/book3go-image.conf"
: > "$R/etc/machine-id"; rm -f "$R/var/lib/dbus/machine-id"
inch sh -c 'grep -q "^en_US.UTF-8" /etc/locale.gen 2>/dev/null || echo "en_US.UTF-8 UTF-8" >> /etc/locale.gen; locale-gen >/dev/null; update-locale LANG=en_US.UTF-8'
# default user: ubuntu / ubuntu, password must be changed at the first login
inch sh -c 'id ubuntu >/dev/null 2>&1 || useradd -m -s /bin/bash -G sudo,adm,audio,video,plugdev,netdev,dialout ubuntu 2>/dev/null || useradd -m -s /bin/bash -G sudo,adm,audio,video,plugdev ubuntu'
echo 'ubuntu:ubuntu' | inch chpasswd
inch chage -d 0 ubuntu
inch sh -c 'command -v dconf >/dev/null && dconf update || true'
if [ "$PROFILE" = desktop ]; then inch systemctl set-default graphical.target; else inch systemctl set-default multi-user.target; fi
grep -v '^\s*#' "$C/units-enable.txt" | sed '/^$/d' | while read -r u; do
  inch systemctl enable "$u" >/dev/null 2>&1 && echo "enabled $u" || echo "WARN could not enable $u"
done

# Only book3go-rmtfs-ro.service may serve the modem EFS partitions, and only behind the gate in book3go-modem.
inch systemctl mask rmtfs.service
# The kernel has its own protection-domain mapper (qcom_pd_mapper); the user-space one registers the same services.
inch systemctl mask pd-mapper.service
# The login screen must not run PipeWire: it would hold the sound card and the user session gets "Dummy Output".
# gdm copies /var/lib/gdm3/.config to its own place on the first boot; the package does not create the directory.
if [ -x "$R/usr/sbin/gdm3" ]; then
  G=/var/lib/gdm3/.config/systemd/user
  mkdir -p "$R$G"
  for u in pipewire.service pipewire.socket pipewire-pulse.service pipewire-pulse.socket wireplumber.service; do
    ln -sfn /dev/null "$R$G/$u"; done
  inch chown -R -h gdm:gdm /var/lib/gdm3/.config
fi
# Keys that packages generate at install time would be the same on every machine that uses this image.
# ssl-cert.service (Ubuntu) and book3go-brlapi-key.service create them again on the first boot.
rm -f "$R/etc/ssl/private/ssl-cert-snakeoil.key" "$R/etc/ssl/certs/ssl-cert-snakeoil.pem" "$R/etc/brlapi.key"
find "$R/etc/ssl/certs" -type l -lname ssl-cert-snakeoil.pem -delete
# Lower bound for the clock: the RTC can come up years in the past.
date -u +%s > "$R/usr/lib/book3go-clock-epoch"

step "initramfs and boot loader"
inch update-initramfs -u -k "$K"
# the ADSP/CDSP driver must load from the root file system, where its firmware is
n=$(inch lsinitramfs "/boot/initrd.img-$K" | grep -c qcom_q6v5_pas || true)
[ "$n" = 0 ] || { echo "FAIL qcom_q6v5_pas is in the initramfs" >&2; exit 1; }
install -d "$R/boot/grub"
inch /usr/local/sbin/book3go-write-grubcfg "$K"
cat > "$R/tmp/grub-embed.cfg" <<G
search --no-floppy --fs-uuid --set=root $ROOT_UUID
set prefix=(\$root)/boot/grub
configfile (\$root)/boot/grub/grub.cfg
G
# Every module the menu needs must be built in: the config above moves $prefix to the root partition, which has none.
# gzio: the arm64 kernel package installs Image.gz as /boot/vmlinuz-*. efifwsetup: the fwsetup command of the menu.
# ci-check-image.sh compares the menu's commands with this list.
inch grub-mkstandalone -O arm64-efi -o /tmp/BOOTAA64.EFI \
  --modules="part_msdos part_gpt ext2 fat search search_fs_uuid configfile normal linux gzio fdt efifwsetup efi_gop" \
  "boot/grub/grub.cfg=/tmp/grub-embed.cfg"
install -D -m 0644 "$R/tmp/BOOTAA64.EFI" "$OUT/esp/EFI/BOOT/BOOTAA64.EFI"
install -m 0644 "$R/tmp/grub-embed.cfg" "$OUT/esp/EFI/BOOT/grub-embed.cfg"
rm -f "$R/tmp/BOOTAA64.EFI" "$R/tmp/grub-embed.cfg"

step "clean"
inch apt-get clean
rm -rf "$R"/var/lib/apt/lists/* "$R"/tmp/* "$R"/var/tmp/* "$R"/var/cache/apt/*.bin
find "$R/var/log" -type f -exec truncate -s 0 {} +
inch dpkg -l | awk '/^ii/{print $2"="$3}' > "$OUT/packages.txt"
echo "customize done"
