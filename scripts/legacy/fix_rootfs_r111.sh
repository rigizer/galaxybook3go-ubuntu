#!/bin/bash
# r111: port the installed laptop's working state into the image.
# Called by fix_rootfs.sh (section 9r111) with the two trees. Every file comes
# byte-for-byte from installed-overlay/ (captured read-only from the laptop on
# 2026-09-27) and is checked against its md5 before it is installed.
# Plan: evidence/r111/PLAN.md. Sources: installed-overlay/CHANGES.md 52b-52l,
# 53-57, 60, 66-79; docs/INSTALLED-TO-IMAGE.md.
#
# User decisions for r111 (relayed by main): 15:10 desktop + Chrome in;
# 16:40 KST SCOPE CHANGE: Ubuntu GNOME (gdm3, Wayland) instead of Xubuntu,
# as the laptop now runs (CHANGES 81). Google Chrome arm64 is the default
# browser, ptyxis the terminal, ibus-hangul the input method. NOT shipped:
# Firefox (pinned -1), snapd (pinned -1), Falkon, Lubuntu, qterminal, Xfce,
# lightdm, plymouth.
set -euo pipefail
LIVE="$1"; INST="$2"
PORT="${PORT:-/root/port}"
O="$PORT/installed-overlay"
RI="$O/r111-image"
CHPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
KREL=$(ls -1 "$INST/lib/modules" | head -1); [ "$(ls -1 "$INST/lib/modules" | wc -l)" = 1 ] || { echo "FAIL r111: want one kernel in $INST/lib/modules" >&2; exit 1; }
fail() { echo "FAIL r111: $*" >&2; exit 1; }

# put <src> <dst-in-tree> <mode> <md5>: install one overlay file, md5-checked
put() {
    local src="$1" dst="$2" mode="$3" want="$4" got
    [ -f "$src" ] || fail "missing source $src"
    got=$(md5sum < "$src" | cut -c1-32)
    [ "$got" = "$want" ] || fail "$src md5 $got, want $want"
    install -D -m "$mode" "$src" "$dst"
    echo "OK   $dst ($want)"
}

echo "== r111-a. files for BOTH trees =="
for R in "$LIVE" "$INST"; do
    put "$O/etc/wireplumber/wireplumber.conf.d/52-book3go-follow-default.conf" \
        "$R/etc/wireplumber/wireplumber.conf.d/52-book3go-follow-default.conf" 0644 64b317b55eb1ab517165ad70e1adf7ea
done

echo "== r111-b. installed tree: audio (tplg E, UCM v4, WirePlumber wait) =="
TPLG="$O/usr/lib/firmware/book3go-spk3e/qcom/qcs6490/SC7280-GalaxyBook3Go-tplg.bin"
# The GRUB entries pass firmware_class.path=/usr/lib/firmware/book3go-spk3e as on
# the laptop; tplg E also replaces the default-path topology so a boot without
# that parameter (the stock 10_linux entries) still gets the speaker graph.
put "$TPLG" "$INST/usr/lib/firmware/book3go-spk3e/qcom/qcs6490/SC7280-GalaxyBook3Go-tplg.bin" 0644 e5978c1721f9fa3f7aa169ce63046b4f
put "$TPLG" "$INST/usr/lib/firmware/qcom/qcs6490/SC7280-GalaxyBook3Go-tplg.bin" 0644 e5978c1721f9fa3f7aa169ce63046b4f
put "$O/usr/share/alsa/ucm2/conf.d/qcs6490/SAMSUNGELECTRONICSCO.LTD.-GalaxyBook3Go5G-1.0-NT345XPA_K14AS.conf" \
    "$INST/usr/share/alsa/ucm2/conf.d/qcs6490/SAMSUNGELECTRONICSCO.LTD.-GalaxyBook3Go5G-1.0-NT345XPA_K14AS.conf" 0644 f0771fbaa938165f5f2a8b4ee515d657
put "$O/usr/share/alsa/ucm2/Samsung/GalaxyBook3Go/HiFi.conf" \
    "$INST/usr/share/alsa/ucm2/Samsung/GalaxyBook3Go/HiFi.conf" 0644 bf20a6d2f28c296326f58108aa088136  # r114 headphones (was 84943490)
put "$O/usr/share/alsa/ucm2/Samsung/GalaxyBook3Go/HeadphoneTune.conf" \
    "$INST/usr/share/alsa/ucm2/Samsung/GalaxyBook3Go/HeadphoneTune.conf" 0644 7d056f7e5120116ca43e309748df7af9  # r114
put "$O/etc/systemd/user/wireplumber.service.d/book3go-wait-audio.conf" \
    "$INST/etc/systemd/user/wireplumber.service.d/book3go-wait-audio.conf" 0644 036f86c91fc53cefbb871a2a83ec93d7
put "$O/usr/local/lib/book3go/wait-audio-card.sh" "$INST/usr/local/lib/book3go/wait-audio-card.sh" 0755 d40dd76a4d2050025ce295396f003a55

echo "== r111-c. installed tree: boot, power, memory, input =="
put "$O/etc/initramfs-tools/hooks/book3go-no-q6v5-pas" "$INST/etc/initramfs-tools/hooks/book3go-no-q6v5-pas" 0755 21e6594ea10bfbd952b192c6f21a32dc
# r111 user change: red = charging, green = full (two LEDs); the service re-arms both.
put "$RI/book3go-chgled.service" "$INST/etc/systemd/system/book3go-chgled.service" 0644 9cae2cee256898a3c5b30425d0692914
mkdir -p "$INST/etc/systemd/system/multi-user.target.wants"
ln -sfn ../book3go-chgled.service "$INST/etc/systemd/system/multi-user.target.wants/book3go-chgled.service"
put "$O/etc/systemd/logind.conf.d/20-book3go-lid-suspend.conf" "$INST/etc/systemd/logind.conf.d/20-book3go-lid-suspend.conf" 0644 1874e2a35f92449e68408538efc13016
put "$O/usr/lib/systemd/system-sleep/book3go-efs" "$INST/usr/lib/systemd/system-sleep/book3go-efs" 0755 e3cf5bd7463ed0f14712bc6c1dec5875
# GNOME (CHANGES 81): system dconf defaults (touchpad, ibus-hangul, ptyxis, lid
# suspend) and the no-firefox-snap pin. monitors.xml (scale 1) is placed by r111-late.sh.
put "$O/etc/dconf/profile/user" "$INST/etc/dconf/profile/user" 0644 e97546f682227566fc06fcaf65993846
put "$O/etc/dconf/db/local.d/10-book3go-gnome" "$INST/etc/dconf/db/local.d/10-book3go-gnome" 0644 70645b53cfd150632fb13831ec0848ed
put "$O/etc/apt/preferences.d/no-firefox-snap-transitional" "$INST/etc/apt/preferences.d/no-firefox-snap-transitional" 0644 1a533572830ad412dbcca36e4c82c0f8
printf 'Package: snapd
Pin: release *
Pin-Priority: -1
' > "$INST/etc/apt/preferences.d/no-snapd"
# alsa-base (pulled by the desktop) ships `install snd ...` lines that fail on
# this kernel -> snd_soc_wcd938x never loads -> no sound card (CHANGES 81).
# Placed BEFORE apt so --force-confold keeps it; every install line commented.
put "$O/etc/modprobe.d/alsa-base.conf" "$INST/etc/modprobe.d/alsa-base.conf" 0644 2c127a76e19f5ecc8adb8e22f0dcfa6f
put "$O/usr/local/sbin/book3go-zram" "$INST/usr/local/sbin/book3go-zram" 0755 dae1de7b1b736deb4a498a17999538e5
put "$O/etc/sysctl.d/99-book3go-swap.conf" "$INST/etc/sysctl.d/99-book3go-swap.conf" 0644 3324316b2dacd77750409523577a5c04
put "$O/etc/X11/xorg.conf.d/40-book3go-touchpad.conf" "$INST/etc/X11/xorg.conf.d/40-book3go-touchpad.conf" 0644 2f5c8f602d71eaa3c345ca86b1782ff9
put "$O/etc/modprobe.d/s2mm006.conf" "$INST/etc/modprobe.d/s2mm006.conf" 0644 e7a1095b23258466d8f16523ae8d4b85
put "$O/etc/modules-load.d/book3go-kbd.conf" "$INST/etc/modules-load.d/book3go-kbd.conf" 0644 b8a3752b75e23464ba6e614152c2840a
put "$O/etc/mpv/mpv.conf" "$INST/etc/mpv/mpv.conf" 0644 03340f246710b168e0579d3e06edd967
put "$O/etc/yt-dlp.conf" "$INST/etc/yt-dlp.conf" 0644 6e9da4ad1bbaa0968f28772e4ec1c988
# yt-dlp 2026.08.19 official standalone (yt-dlp_linux_aarch64; SHA2-256SUMS of
# that release lists b16e4dab..., checked 2026-09-27). Same file as the laptop's.
got=$(sha256sum < "$O/usr/local/bin/yt-dlp" | cut -c1-64)
[ "$got" = b16e4dab368a816cd05d477d698a605a6ae87ccee1c8ffd38fa21d7254141fcc ] || fail "yt-dlp sha256 $got"
install -D -m 0755 "$O/usr/local/bin/yt-dlp" "$INST/usr/local/bin/yt-dlp"

echo "== r111-d. installed tree: out-of-tree modules (kbd, s2mm006 v2.5) =="
for m in hid-book3go-kbd s2mm006; do
    ko="${EXTMOD:-/root/r111-extmod}/$m.ko"
    [ -s "$ko" ] || fail "$ko not built (r111build.sh extmod step)"
    for R in "$LIVE" "$INST"; do
        install -D -m 0644 "$ko" "$R/lib/modules/$KREL/updates/$m.ko"
    done
    echo "OK   $m.ko $(md5sum < "$ko" | cut -c1-32) -> updates/ in both trees"
done
for R in "$LIVE" "$INST"; do chroot "$R" env PATH=$CHPATH depmod -a "$KREL"; done

echo "== r111-e. installed tree: packages (laptop set, Ubuntu GNOME minimal, Chrome) =="
policy="$INST/usr/sbin/policy-rc.d"
printf '#!/bin/sh\nexit 101\n' > "$policy"; chmod 0755 "$policy"
rm -f "$INST/etc/resolv.conf"; cp -L /etc/resolv.conf "$INST/etc/resolv.conf"
cleanup_e() {
    rm -f "$INST/usr/sbin/policy-rc.d" "$INST/etc/resolv.conf"
    ln -s ../run/systemd/resolve/stub-resolv.conf "$INST/etc/resolv.conf"
}
trap cleanup_e EXIT
# Google's signed apt repo, arm64 only (key EB4C 1BFD 4F04 2F6D DDCC EC91 7721 F63B D38B 4796).
put "$RI/google-chrome.gpg" "$INST/usr/share/keyrings/google-chrome.gpg" 0644 84540005088eb83f8cf588cf708c0b02
# The laptop's file as Chrome's postinst writes it (it rewrites this file on
# every upgrade; shipping the same bytes means no duplicate source appears).
put "$O/etc/apt/sources.list.d/google-chrome.sources" "$INST/etc/apt/sources.list.d/google-chrome.sources" 0644 5e05848d71f39f3c69ea16b0ff2c308e
A() { chroot "$INST" env PATH=$CHPATH DEBIAN_FRONTEND=noninteractive "$@"; }
# Our md5-checked /etc files (mpv.conf, yt-dlp.conf, ...) are placed before the
# packages: keep them at the conffile prompt (trial 1 died there on mpv).
DPKGO="-o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold"
A apt-get update -qq
# Keep only names apt can resolve (the laptop list may carry a name that the
# archive has since dropped); a dropped name is printed, never silent.
A apt-cache pkgnames | LC_ALL=C sort -u > /tmp/r111-pkgnames
avail() { LC_ALL=C sort -u | while read -r p; do [ -n "$p" ] || continue
    if grep -qxF "$p" /tmp/r111-pkgnames; then echo "$p"; else echo "SKIP not in archive: $p" >&2; fi; done; }
MAN=$(avail < "$RI/pkgs-manual.txt" | tr '\n' ' ')
AUTO=$(avail < "$RI/pkgs-auto.txt" | tr '\n' ' ')
# shellcheck disable=SC2086
A apt-get install -y $DPKGO --no-install-recommends $MAN google-chrome-stable
# shellcheck disable=SC2086
A apt-get install -y $DPKGO --no-install-recommends $AUTO
# shellcheck disable=SC2086
A apt-mark auto $AUTO >/dev/null
A apt-get clean
# The repo file Chrome's postinst may drop next to ours: keep exactly one.
rm -f "$INST/etc/apt/sources.list.d/google-chrome.list"
cleanup_e; trap - EXIT
st() { chroot "$INST" dpkg-query -W -f='${db:Status-Status}' "$1" 2>/dev/null || true; }
for p in ubuntu-desktop-minimal gdm3 gnome-shell nautilus ptyxis ibus-hangul pipewire-pulse wireplumber gdebi          mesa-vulkan-drivers vulkan-tools mpv ffmpeg nodejs powertop exfat-fuse exfatprogs language-pack-ko google-chrome-stable; do
    [ "$(st $p)" = installed ] || fail "$p not installed"
done
for p in firefox falkon qterminal snapd lightdm slick-greeter xfce4-session xfwm4 sddm lxqt-core plymouth xubuntu-default-settings; do
    [ "$(st $p)" = installed ] && fail "$p must not be installed"
done
echo "OK   GNOME set + Chrome installed; firefox/falkon/qterminal/snapd/lightdm/xfce/plymouth absent"

[ "$(md5sum < "$INST/etc/modprobe.d/alsa-base.conf" | cut -c1-32)" = 2c127a76e19f5ecc8adb8e22f0dcfa6f ] || fail "alsa-base.conf replaced by the package"
grep -q '^install' "$INST/etc/modprobe.d/alsa-base.conf" && fail "alsa-base.conf has an active install line"
echo "== r111-f. installed tree: defaults (DM, browser, terminal, greeter, dconf) =="
echo /usr/sbin/gdm3 > "$INST/etc/X11/default-display-manager"
ln -sfn /usr/lib/systemd/system/gdm.service "$INST/etc/systemd/system/display-manager.service"
echo 'gdm3 shared/default-x-display-manager select gdm3' | chroot "$INST" debconf-set-selections
chroot "$INST" env PATH=$CHPATH update-alternatives --set x-www-browser /usr/bin/google-chrome-stable
chroot "$INST" env PATH=$CHPATH update-alternatives --set gnome-www-browser /usr/bin/google-chrome-stable 2>/dev/null || true
if chroot "$INST" update-alternatives --list x-terminal-emulator 2>/dev/null | grep -q ptyxis; then
    chroot "$INST" env PATH=$CHPATH update-alternatives --set x-terminal-emulator "$(chroot "$INST" update-alternatives --list x-terminal-emulator | grep ptyxis | head -1)"
fi
# The greeter must not run its own PipeWire (it grabbed the card; CHANGES 52j, 81).
GU="$INST/var/lib/gdm3/.config/systemd/user"
mkdir -p "$GU"
for u in pipewire.socket pipewire.service pipewire-pulse.socket pipewire-pulse.service wireplumber.service; do ln -sfn /dev/null "$GU/$u"; done
chroot "$INST" chown -R gdm:gdm /var/lib/gdm3/.config
# Chrome in the dock instead of the Ubuntu default firefox_firefox.desktop,
# and Chrome as the system-wide handler (GNOME/xdg-open read mimeapps, not
# the x-www-browser alternative).
cat > "$INST/etc/dconf/db/local.d/20-book3go-r111" <<'DC'
# r111 image (not on the laptop file): dock favourites without Firefox.
[org/gnome/shell]
favorite-apps=['google-chrome.desktop', 'org.gnome.Nautilus.desktop', 'org.gnome.Ptyxis.desktop']
DC
cat > "$INST/etc/xdg/mimeapps.list" <<'MA'
[Default Applications]
x-scheme-handler/http=google-chrome.desktop
x-scheme-handler/https=google-chrome.desktop
text/html=google-chrome.desktop
application/xhtml+xml=google-chrome.desktop
application/vnd.debian.binary-package=gdebi.desktop
MA
# ibus under GNOME: no fcitx IM environment anywhere (it broke Hangul in
# GTK4 Ptyxis on the laptop, CHANGES 81); im-config run_im ibus sets the rest.
if grep -rqs 'GTK_IM_MODULE=fcitx\|QT_IM_MODULE=fcitx\|XMODIFIERS=@im=fcitx' "$INST/etc/environment" "$INST/etc/environment.d" "$INST/etc/skel"; then fail "fcitx IM environment present"; fi
chroot "$INST" env PATH=$CHPATH dconf update
[ -s "$INST/etc/dconf/db/local" ] || fail "dconf update wrote no /etc/dconf/db/local"
for u in snapd.service snapd.socket snapd.seeded.service; do rm -f "$INST/etc/systemd/system/"*.wants/$u; done

echo "== r111-g. installed tree: /etc/skel (new users) =="
SK="$RI/skel"
( cd "$SK" && find . -type f ) | while read -r f; do install -D -m 0644 "$SK/$f" "$INST/etc/skel/$f"; done
grep -qx 'run_im ibus' "$INST/etc/skel/.xinputrc" || fail "skel .xinputrc"
grep -qx 'Hidden=true' "$INST/etc/skel/.config/autostart/org.fcitx.Fcitx5.desktop" || fail "fcitx5 autostart not hidden"
echo "OK   /etc/skel: $(cd "$INST/etc/skel" && find . -type f | wc -l) files"

echo "== r111-h. installed tree: initramfs without qcom_q6v5_pas =="
chroot "$INST" env PATH=$CHPATH update-initramfs -u -k "$KREL"
# lsinitramfs is NOT installed in the build container: read the initrd with the tree's own tool,
# and fail if it cannot be read (an empty listing must never look like "absent").
chroot "$INST" lsinitramfs "/boot/initrd.img-$KREL" > /tmp/r111-initrd.lst || fail "cannot read initrd"
[ "$(wc -l < /tmp/r111-initrd.lst)" -gt 100 ] || fail "initrd listing too short"
if grep -q 'qcom_q6v5_pas' /tmp/r111-initrd.lst; then fail "initrd still carries qcom_q6v5_pas"; fi
echo "OK   $INST initrd.img-$KREL has no qcom_q6v5_pas"
echo R111_DONE
