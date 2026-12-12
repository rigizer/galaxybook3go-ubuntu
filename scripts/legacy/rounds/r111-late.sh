#!/bin/bash
# r111 late overlay (runs after fixroot, before the squashfs). Inputs from the
# laptop agents that arrived after the chain started (main 2026-09-27):
#   update-proofing, CHANGES 82 (agent a8660ef8): alsa-base diversion, patched
#   modules also in updates/, holds, the apt post-invoke check + boot unit, and
#   the manifest/diversion list generated from THIS tree (not the laptop's).
# verify_r111.sh 28h reads every file placed here.
set -eu   # no pipefail: `cmd | grep -q` would die of SIGPIPE (it did: strings | grep -q)
LIVE="$1"; INST="$2"
PORT="${PORT:-/root/port}"; O="$PORT/installed-overlay"
CHPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
KREL=$(ls -1 "$INST/lib/modules" | head -1)
fail() { echo "FAIL r111-late: $*" >&2; exit 1; }
put() { local s="$1" d="$2" m="$3" w="$4" g; g=$(md5sum < "$s" | cut -c1-32)
    [ "$g" = "$w" ] || fail "$s md5 $g, want $w"; install -D -m "$m" "$s" "$d"; echo "OK   $d ($w)"; }
C() { chroot "$INST" env PATH=$CHPATH "$@"; }

echo "== late-1. update-proofing files =="
put "$O/usr/local/sbin/book3go-postupdate-check" "$INST/usr/local/sbin/book3go-postupdate-check" 0755 b1de561b5b7052d13c556761e9f4edd7
put "$O/etc/apt/apt.conf.d/99book3go-postinvoke" "$INST/etc/apt/apt.conf.d/99book3go-postinvoke" 0644 eb8902a7d8484bd6069e68f08e311e17
put "$O/etc/apt/preferences.d/book3go-no-foreign-kernel" "$INST/etc/apt/preferences.d/book3go-no-foreign-kernel" 0644 e42a2d3b111b8a1b153f9e5ec70646c3
put "$O/etc/systemd/system/book3go-postupdate-check.service" "$INST/etc/systemd/system/book3go-postupdate-check.service" 0644 ce152e8d0e1ba5c232a22ab196fb7b76
ln -sfn ../book3go-postupdate-check.service "$INST/etc/systemd/system/multi-user.target.wants/book3go-postupdate-check.service"

echo "== late-2. alsa-base.conf diverted (package updates cannot bring the install lines back) =="
A=/etc/modprobe.d/alsa-base.conf
cp "$INST$A" "$INST/tmp/alsa-base.ours"
C dpkg-divert --list "$A" | grep -q distrib || C dpkg-divert --local --rename --divert "$A.distrib" --add "$A"
cp "$INST/tmp/alsa-base.ours" "$INST$A"; rm -f "$INST/tmp/alsa-base.ours"
[ "$(md5sum < "$INST$A" | cut -c1-32)" = 2c127a76e19f5ecc8adb8e22f0dcfa6f ] || fail "alsa-base.conf after divert"
grep -qE '^\s*install' "$INST$A" && fail "alsa-base.conf active install line"

echo "== late-3. patched modules also in updates/ (same build as kernel/) =="
M="$INST/lib/modules/$KREL"
for m in q6apm-dai snd-soc-sc8280xp venus-core venus-dec venus-enc; do
    src=$(find "$M/kernel" -name "$m.ko*" | head -1); [ -n "$src" ] || fail "no $m in kernel/"
    install -D -m 0644 "$src" "$M/updates/$(basename "$src")"
done
# msm: patch 0016 (DPU primary/cursor planes bound to their CRTC; fixes the
# GNOME/Wayland DP+eDP freeze, CHANGES 83), built from this /root/kernel tree
# (0016 is applied there) with icecc by agent acfcc47e. Only msm.ko changes.
MSM=/root/r113-extmod/msm-0016.ko   # r113: the in-tree msm.ko of the r113 kernel build (was /root/hdmiboot/msm-0016.ko, 99da5240)
[ "$(md5sum < "$MSM" | cut -c1-32)" = 32068cabafb5d21d9813fb0ac3d65e4d ] || fail "msm-0016.ko md5"
(cd /root/kernel && patch --dry-run -R -s -f -p1 < "$PORT/patches/0016-drm-msm-dpu-bind-primary-cursor-plane-to-crtc.patch") || fail "0016 not in the kernel tree"
rm -f "$M"/updates/msm.ko*
# s2mm006 v2.6 (main 2026-09-27, laptop-tested: right-port charge path "forced C path
# off" when idle). Source md5 8eb68248; built like the extmod step (M= against this
# tree, strip-debug) -> /root/r113-extmod/s2mm006.ko (r113 rebuild; the r111 v2.5 is /root/r111-extmod/s2mm006-v25.ko).
[ "$(md5sum < "$PORT/kernel-modules/s2mm006/s2mm006.c" | cut -c1-32)" = 8eb68248f3226252779ce0caae49ceb3 ] || fail "s2mm006.c is not v2.6"
strings /root/r113-extmod/s2mm006.ko | grep -q 'forced C path off' || fail "s2mm006.ko is not v2.6"
for R in "$LIVE" "$INST"; do install -D -m 0644 /root/r113-extmod/s2mm006.ko "$R/lib/modules/$KREL/updates/s2mm006.ko"; done
chroot "$LIVE" env PATH=$CHPATH depmod -a "$KREL"
install -D -m 0644 "$MSM" "$M/updates/msm/msm.ko"
C depmod -a "$KREL"
for m in msm q6apm-dai snd-soc-sc8280xp venus-core s2mm006 hid-book3go-kbd; do
    p=$(C modinfo -k "$KREL" -n "$m"); case "$p" in */updates/*) echo "OK   $m -> $p";; *) fail "$m resolves to $p";; esac
done

C update-initramfs -u -k "$KREL"
irdchk() {   # lsinitramfs is not in the container: use the tree's own tools; unreadable = fail
    chroot "$INST" lsinitramfs "/boot/initrd.img-$KREL" > /tmp/r111-initrd.lst || fail "cannot read initrd"
    [ "$(wc -l < /tmp/r111-initrd.lst)" -gt 100 ] || fail "initrd listing too short"
    grep -q 'qcom_q6v5_pas' /tmp/r111-initrd.lst && fail "initrd carries qcom_q6v5_pas"
    if grep -q '/msm\.ko' /tmp/r111-initrd.lst; then
        rm -rf "$INST/tmp/irdx"; chroot "$INST" unmkinitramfs "/boot/initrd.img-$KREL" /tmp/irdx >/dev/null 2>&1 || fail "unmkinitramfs"
        f=$(find "$INST/tmp/irdx" -name 'msm.ko*' | head -1)
        [ "$(md5sum < "$f" | cut -c1-32)" = 32068cabafb5d21d9813fb0ac3d65e4d ] || fail "initrd msm.ko is not 0016"
        a=$(find "$INST/tmp/irdx" -name alsa-base.conf | head -1)
        [ -z "$a" ] || ! grep -qE '^\s*install' "$a" || fail "initrd alsa-base.conf has install lines"
        rm -rf "$INST/tmp/irdx"; echo "OK   initrd: msm.ko is 0016, no q6v5_pas"
    else echo "OK   initrd: no msm, no q6v5_pas"; fi
}
irdchk
echo "== late-3b. main-approved laptop items (2026-09-27 evening) =="
# monitors.xml, user-confirmed scale 1 (eDP alone; DP-1 + eDP): /etc/xdg for new
# users and the greeter copy (gdm 50 moves .config into seat0/config on first boot;
# seat0/config itself belongs to the dynamic greeter uid, so it is not pre-created).
MX="$O/var/lib/gdm3/.config/monitors.xml"
put "$MX" "$INST/etc/xdg/monitors.xml" 0644 0dcce8bbac2a3f5f0d000602cc828499
put "$MX" "$INST/var/lib/gdm3/.config/monitors.xml" 0644 0dcce8bbac2a3f5f0d000602cc828499
# greeter PipeWire masks (idempotent; fixroot wrote them too)
GU="$INST/var/lib/gdm3/.config/systemd/user"; mkdir -p "$GU"
for u in pipewire.socket pipewire.service pipewire-pulse.socket pipewire-pulse.service wireplumber.service; do ln -sfn /dev/null "$GU/$u"; done
C chown -R gdm:gdm /var/lib/gdm3/.config
# touchpad scroll shim for gnome-shell (factor 0.4) + Chrome unscaled touchpad scrolling
put "$O/usr/local/lib/book3go/b3g-scroll.c" "$INST/usr/local/lib/book3go/b3g-scroll.c" 0644 7550de8965cd97e58c4b8bd752b271d2
put "$O/usr/local/lib/book3go/b3g-scroll.so" "$INST/usr/local/lib/book3go/b3g-scroll.so" 0644 1266f1e4083385920b962c7580ef87eb
put "$O/etc/systemd/user/org.gnome.Shell@.service.d/b3g-scroll.conf" "$INST/etc/systemd/user/org.gnome.Shell@.service.d/b3g-scroll.conf" 0644 2efa89b3c4b746841fbd3e761c31619a
put "$O/usr/local/share/applications/google-chrome.desktop" "$INST/usr/local/share/applications/google-chrome.desktop" 0644 d7cf3a0c317434ceb3e5415db5cdb293
v=$(C env LD_BIND_NOW=1 LD_PRELOAD=/usr/local/lib/book3go/b3g-scroll.so gnome-shell --version 2>&1); echo "$v"
echo "$v" | grep -q '^GNOME Shell 50' && ! echo "$v" | grep -qi 'ld.so\|error' || fail "b3g-scroll.so does not load into gnome-shell"
# packages from the parity check: ibus-gtk3 ibus-gtk zstd fdisk
rm -f "$INST/etc/resolv.conf"; cp -L /etc/resolv.conf "$INST/etc/resolv.conf"; printf '#!/bin/sh
exit 101
' > "$INST/usr/sbin/policy-rc.d"; chmod 755 "$INST/usr/sbin/policy-rc.d"
C env DEBIAN_FRONTEND=noninteractive apt-get install -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold --no-install-recommends ibus-gtk3 ibus-gtk zstd fdisk
# fcitx5 is not used under GNOME (ibus-hangul is the IM; main 2026-09-27): purge it.
C env DEBIAN_FRONTEND=noninteractive apt-get purge -y $(C dpkg-query -W -f='${Package} ${db:Status-Status}
' 'fcitx5*' 'libfcitx5*' 2>/dev/null | awk '$2=="installed"{print $1}')
C apt-get clean
rm -f "$INST/usr/sbin/policy-rc.d" "$INST/etc/resolv.conf"; ln -s ../run/systemd/resolve/stub-resolv.conf "$INST/etc/resolv.conf"
[ -z "$(C dpkg-query -W -f='${Package} ${db:Status-Status}
' 'fcitx5*' 2>/dev/null | awk '$2=="installed"')" ] || fail "fcitx5 still installed"
for p in ibus-gtk3 ibus-gtk zstd fdisk language-pack-ko language-pack-gnome-ko fonts-noto-cjk fonts-noto-cjk-extra hunspell-ko; do [ "$(C dpkg-query -W -f='${db:Status-Status}' $p)" = installed ] || fail "$p"; done
# default cmdline = the laptop's proven line: console=tty0, no "quiet splash" (no plymouth).
# 99- sorts after curtin's 50-curtin-settings.cfg, so it wins.
# r113: + efi=noruntime (CHANGES 89: poweroff via PSCI, not EFI ResetSystem, which
# rebooted the board). Byte-identical to installed-overlay/etc/default/grub.d/99-book3go-cmdline.cfg (md5 3cc2d234).
printf '# r111: laptop-proven default cmdline (no quiet splash; plymouth is not installed)
GRUB_CMDLINE_LINUX_DEFAULT="console=tty0 efi=noruntime"
' > "$INST/etc/default/grub.d/99-book3go-cmdline.cfg"
[ "$(md5sum < "$PORT/kernel-modules/hid-book3go-kbd/hid-book3go-kbd.c" | cut -c1-32)" = 083fd13d916923d8d52c057ac51bee8a ] || fail "hid-book3go-kbd source changed"
C update-initramfs -u -k "$KREL"
irdchk
# Korean UI by default (user): LANG=ko_KR.UTF-8 (formats follow); XDG folders stay English.
C locale-gen ko_KR.UTF-8 en_US.UTF-8 >/dev/null
C localedef --list-archive | grep -qx ko_KR.utf8 || fail "no ko_KR.utf8"
printf 'LANG=ko_KR.UTF-8
' > "$INST/etc/default/locale"
cp -f "$PORT/autoinstall.yaml" "$LIVE/autoinstall.yaml"; cp -f "$PORT/autoinstall.yaml" "$INST/autoinstall.yaml"
mkdir -p "$INST/etc/skel/.config"
echo en_US > "$INST/etc/skel/.config/user-dirs.locale"
cat > "$INST/etc/skel/.config/user-dirs.dirs" <<'UD'
XDG_DESKTOP_DIR="$HOME/Desktop"
XDG_DOWNLOAD_DIR="$HOME/Downloads"
XDG_TEMPLATES_DIR="$HOME/Templates"
XDG_PUBLICSHARE_DIR="$HOME/Public"
XDG_DOCUMENTS_DIR="$HOME/Documents"
XDG_MUSIC_DIR="$HOME/Music"
XDG_PICTURES_DIR="$HOME/Pictures"
XDG_VIDEOS_DIR="$HOME/Videos"
UD
# Bluetooth earphones become the default output on connect (CHANGES 87, user-tested).
# The .conf marks the script "required": ship both or neither.
put "$O/usr/share/wireplumber/scripts/book3go-bt-autoswitch.lua" "$INST/usr/share/wireplumber/scripts/book3go-bt-autoswitch.lua" 0644 2acd0915d2ff5b74175d3e3472c6bdf9
put "$O/etc/wireplumber/wireplumber.conf.d/53-book3go-bt-autoswitch.conf" "$INST/etc/wireplumber/wireplumber.conf.d/53-book3go-bt-autoswitch.conf" 0644 443ea706778e627be2d9a224ab88c8a3
echo "== late-4. holds =="
C apt-mark hold "linux-image-$KREL" linux-dtb-galaxybook3go linux-firmware-galaxybook3go
for p in "linux-image-$KREL" linux-dtb-galaxybook3go linux-firmware-galaxybook3go; do C apt-mark showhold | grep -qx "$p" || fail "$p not held"; done

echo "== late-5. manifest + diversion list from THIS tree =="
S="$INST/usr/local/share/book3go"; mkdir -p "$S"
echo "$A|$A.distrib" > "$S/diversions.list"
( cd "$INST" && {
    find usr/lib/firmware/qcom/sc7280 usr/lib/firmware/qcom/qcs6490 usr/lib/firmware/qcom/qcm6490 usr/lib/firmware/ath11k/WCN6750 \
         usr/lib/firmware/book3go-spk3e -type f 2>/dev/null
    find usr/lib/firmware/qcom -maxdepth 1 -name 'a660_*' -type f 2>/dev/null
    find usr/lib/firmware -name '*.jsn' -type f 2>/dev/null
    find usr/lib/firmware/qca -name 'msnv11*' -type f 2>/dev/null
    echo usr/share/alsa/ucm2/conf.d/qcs6490/SAMSUNGELECTRONICSCO.LTD.-GalaxyBook3Go5G-1.0-NT345XPA_K14AS.conf
    echo usr/share/alsa/ucm2/Samsung/GalaxyBook3Go/HiFi.conf
    echo usr/share/alsa/ucm2/Samsung/GalaxyBook3Go/HeadphoneTune.conf
    echo usr/share/wireplumber/scripts/book3go-bt-autoswitch.lua; echo etc/wireplumber/wireplumber.conf.d/53-book3go-bt-autoswitch.conf
    echo "boot/dtb-$KREL"; ls boot/dtbs/*.dtb
    find "lib/modules/$KREL/updates" -type f
    echo etc/modprobe.d/alsa-base.conf; echo etc/grub.d/42_book3go
    ls etc/initramfs-tools/hooks/book3go-*
  } | LC_ALL=C sort -u | sed 's|^/*|/|' | while read -r f; do [ -f "$INST$f" ] && echo "$(md5sum < "$INST$f" | cut -c1-32)  $f"; done ) > "$S/manifest.md5"
echo "OK   manifest: $(wc -l < "$S/manifest.md5") files"
C /usr/local/sbin/book3go-postupdate-check --check 2>&1 | tail -20 || true
C /usr/local/sbin/book3go-postupdate-check --check >/dev/null 2>&1 || {
    out=$(C /usr/local/sbin/book3go-postupdate-check --check 2>&1 || true)
    # Before the first boot GRUB has no grubenv on the image tree; that is the only accepted complaint.
    echo "$out" | grep 'FAIL' | grep -v 'saved_entry' | grep -q . && fail "postupdate-check --check reports problems"; }
echo "== late-6. held items stay out =="
for f in etc/dconf/profile/gdm etc/dconf/db/local.d/11-book3go-scale etc/dconf/db/gdm.d/10-book3go-scale; do
    [ -e "$INST/$f" ] && fail "held file present: $f"
done
# Build-time runtime leftovers: both trees carried run/systemd/resolve/stub-resolv.conf
# written by Docker in Sep 20/25 (192.168.65.x). /run is a tmpfs at boot, but the
# file must not ship (verify 23h follows the stub symlink into it).
for R in "$LIVE" "$INST"; do rm -f "$R/run/systemd/resolve/stub-resolv.conf" "$R/run/systemd/resolve/resolv.conf"; done
echo R111_LATE_DONE
