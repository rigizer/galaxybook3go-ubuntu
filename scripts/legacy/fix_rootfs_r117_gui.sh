#!/bin/bash
# r117 (B): live GUI session fixes (user report on r116 entry 0, R111-PLAN.md
# "Next round (r117)"). LIVE TREE ONLY. Idempotent; prints what it changes.
# Usage: LIVE=/root/rootfs26 [PORT=/root/port] fix_rootfs_r117_gui.sh
#   a. 100 % scale: the laptop's user-confirmed monitors.xml (scale 1, md5
#      0dcce8bb, same file as the install tree) in /etc/xdg (mutter's system
#      config: user session AND greeter), /etc/skel/.config (casper's adduser
#      copies skel into /home/ubuntu), /var/lib/gdm3/.config (gdm migrates it
#      into seat0/config); plus a dconf fallback for any monitor the file does
#      not match: mutter without 'scale-monitor-framebuffer' can only pick an
#      integer scale (1 on this panel), for the user and for the greeter.
#   b. password prompts: no lock on suspend (ubuntu-lock-on-suspend), and if
#      gdm's autologin fails the greeter logs the live user in by itself
#      (TimedLogin) instead of asking for the SSH password.
#   c. installer: the r117 client wrapper (visible errors, starts the server
#      unit if it is not up, one instance, software-GL retry), autostart and
#      app-grid entries rewritten and checked.
set -euo pipefail
LIVE="${LIVE:?set LIVE=/path/to/live/tree}"
PORT="${PORT:-/root/port}"
CHPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
fail() { echo "FAIL r117-gui: $*" >&2; exit 1; }
m5() { md5sum < "$1" | cut -c1-32; }
changed() { echo "CHANGED $*"; }
put() {  # put <src> <dst> <mode> [owner] -- copy only when different
    local s=$1 d=$2 mode=$3 own=${4:-}
    if [ -f "$d" ] && cmp -s "$s" "$d"; then echo "same    ${d#"$LIVE"}"
    else install -D -m "$mode" "$s" "$d"; changed "${d#"$LIVE"}"; fi
    chmod "$mode" "$d"
    [ -z "$own" ] || chroot "$LIVE" chown "$own" "${d#"$LIVE"}"
}
putstr() {  # putstr <dst> <mode> <<< content
    local t; t=$(mktemp); cat > "$t"; put "$t" "$1" "$2" "${3:-}"; rm -f "$t"
}
[ -d "$LIVE/etc" ] && [ -x "$LIVE/usr/bin/gnome-shell" ] || fail "$LIVE is not the live GNOME tree"
[ -d "$LIVE/snap/ubuntu-desktop-bootstrap/current/bin" ] || fail "$LIVE has no unpacked desktop installer"
[ "$(awk -v r="$LIVE/" 'index($2, r) == 1' /proc/mounts | wc -l)" = 0 ] || fail "something is mounted under $LIVE"

echo "== r117-a. 100 % scale (user session, new users, greeter) =="
MX="$PORT/installed-overlay/var/lib/gdm3/.config/monitors.xml"
[ "$(m5 "$MX")" = 0dcce8bbac2a3f5f0d000602cc828499 ] || fail "$MX is not the user-confirmed monitors.xml (0dcce8bb)"
grep -q '<connector>eDP-1</connector>' "$MX" && ! grep -q '<scale>[^1]' "$MX" || fail "monitors.xml lacks eDP-1 or has a scale other than 1"
put "$MX" "$LIVE/etc/xdg/monitors.xml" 0644
put "$MX" "$LIVE/etc/skel/.config/monitors.xml" 0644
put "$MX" "$LIVE/var/lib/gdm3/.config/monitors.xml" 0644 gdm:gdm
grep -q '^SKEL=' "$LIVE/etc/adduser.conf" && ! grep -qx 'SKEL=/etc/skel' "$LIVE/etc/adduser.conf" && fail "adduser.conf SKEL is not /etc/skel"
grep -q 'adduser --disabled-password' "$LIVE/usr/lib/user-setup/user-setup-apply" || fail "casper user-setup-apply no longer uses adduser (skel copy not guaranteed)"
MUT="experimental-features=['xwayland-native-scaling']"
grep -q "scale-monitor-framebuffer" "$LIVE/usr/share/glib-2.0/schemas/10_mutter-common.gschema.override" \
    || echo "NOTE mutter override no longer enables scale-monitor-framebuffer (the dconf fallback is then a no-op)"
putstr "$LIVE/etc/dconf/db/local.d/20-book3go-live-scale" 0644 <<EOF
# r117 live session: 100 %. monitors.xml (scale 1) covers the laptop panel;
# without 'scale-monitor-framebuffer' mutter's automatic choice is integer only,
# so an unmatched monitor also comes up at 1 instead of 1.25.
[org/gnome/mutter]
$MUT
[org/gnome/desktop/interface]
scaling-factor=uint32 1
text-scaling-factor=1.0
# r117: never ask the (SSH-only) live password to unlock after a suspend.
[org/gnome/desktop/screensaver]
ubuntu-lock-on-suspend=false
lock-enabled=false
EOF
# greeter: gdm's ExecStartPre generate-config compiles /usr/share/gdm/dconf at every start
putstr "$LIVE/usr/share/gdm/dconf/95-book3go-live-scale" 0644 <<EOF
# r117 (live only): login screen at 100 % as well
[org/gnome/mutter]
$MUT
EOF
chroot "$LIVE" env PATH="$CHPATH" dconf update
DB="$LIVE/etc/dconf/db/local"
P=$(mktemp); printf 'file-db:%s\n' "$DB" > "$P"
dread() { DCONF_PROFILE=$P "$LIVE/usr/lib/ld-linux-aarch64.so.1" --library-path "$LIVE/usr/lib/aarch64-linux-gnu" "$LIVE/usr/bin/dconf" read "$1"; }
[ "$(dread /org/gnome/mutter/experimental-features)" = "['xwayland-native-scaling']" ] || fail "compiled db: mutter experimental-features"
[ "$(dread /org/gnome/desktop/interface/scaling-factor)" = "uint32 1" ] || fail "compiled db: scaling-factor"
[ "$(dread /org/gnome/desktop/screensaver/ubuntu-lock-on-suspend)" = false ] || fail "compiled db: ubuntu-lock-on-suspend"
rm -f "$P"
T=$(mktemp -d); chroot "$LIVE" env PATH="$CHPATH" dconf compile /tmp/.r117-gdm-db /usr/share/gdm/dconf && mv "$LIVE/tmp/.r117-gdm-db" "$T/gdm-db"
grep -aq 'xwayland-native-scaling' "$T/gdm-db" || fail "greeter dconf does not compile with the scale key"
rm -rf "$T"
echo "OK   monitors.xml x3 (0dcce8bb), dconf user+greeter integer scale, no lock on suspend"

echo "== r117-b. no password prompt: gdm falls back to a timed login of the live user =="
LU=$(sed -n 's/^export USERNAME="\(.*\)"/\1/p' "$LIVE/etc/casper.conf"); [ "$LU" = ubuntu ] || fail "casper live user '$LU'"
putstr "$LIVE/etc/gdm3/custom.conf" 0644 <<EOF
# r112 live session: log the live user straight into GNOME (installer autostarts).
# r117: if the automatic login fails (r116: a password prompt), the greeter
# logs the live user in after 3 s instead of asking for the password (which
# exists only for SSH, book3go-net-up).
[daemon]
AutomaticLoginEnable=true
AutomaticLogin=$LU
TimedLoginEnable=true
TimedLogin=$LU
TimedLoginDelay=3

[security]

[xdmcp]

[chooser]

[debug]
EOF
R="$LIVE/etc/polkit-1/rules.d/10-book3go-live.rules"
grep -q 'subject.user == "ubuntu"' "$R" && grep -q 'polkit.Result.YES' "$R" || fail "r113 polkit rule missing"
for p in gnome-keyring libpam-gnome-keyring; do
    [ "$(chroot "$LIVE" dpkg-query -W -f='${db:Status-Status}' "$p" 2>/dev/null || true)" = installed ] && fail "live has $p (keyring unlock prompt)"
done
echo "OK   gdm autologin + timed-login fallback, polkit rule present, no gnome-keyring"

echo "== r117-c. installer: wrapper, autostart and app-grid entries =="
W=/usr/local/bin/book3go-desktop-installer
bash -n "$PORT/book3go-desktop-installer" || fail "wrapper syntax"
grep -q '|| systemctl start --no-block "\$UNIT"' "$PORT/book3go-desktop-installer" || fail "repo wrapper is not the r117 one"
put "$PORT/book3go-desktop-installer" "$LIVE$W" 0755
# The live user may start exactly the installer server (no sudo needed; the
# unit's ExecStartPre LUN assertion still fails closed).
putstr "$LIVE/etc/polkit-1/rules.d/11-book3go-installer-server.rules" 0644 <<'RULE'
// r117 (book3go live session only): the live user "ubuntu" may start the GUI
// installer's server unit; this rule grants nothing else.
polkit.addRule(function(action, subject) {
    if (action.id == "org.freedesktop.systemd1.manage-units" &&
        action.lookup("unit") == "book3go-desktop-installer-server.service" &&
        (action.lookup("verb") == "start" || action.lookup("verb") == "restart") &&
        subject.user == "ubuntu" && subject.local && subject.active) {
        return polkit.Result.YES;
    }
});
RULE
for f in etc/xdg/autostart usr/share/applications; do
putstr "$LIVE/$f/book3go-desktop-installer.desktop" 0644 <<EOF
[Desktop Entry]
Type=Application
Name=Install Ubuntu
Name[ko]=우분투 설치
Comment=Install Ubuntu 26.04 on the Galaxy Book3 Go
Exec=$W
Icon=ubuntu-desktop-installer
Terminal=false
Categories=System;
X-GNOME-Autostart-enabled=true
EOF
done
[ -x "$LIVE/usr/local/lib/book3go/desktop-installer-server" ] || fail "server wrapper missing"
U="$LIVE/etc/systemd/system/book3go-desktop-installer-server.service"
grep -qx 'ExecStartPre=/usr/local/sbin/book3go-assert-luns-ro' "$U" && grep -qx 'Requires=book3go-protect-luns.service' "$U" || fail "server unit lost its LUN guards"
grep -q 'book3go-desktop-installer-server.service' "$LIVE/usr/lib/systemd/system-generators/book3go-live-mode" || fail "generator no longer wants the server"
[ -f "$LIVE/etc/sudoers.d/casper" ] && echo "NOTE live tree already has a sudoers.d/casper (casper writes it at boot)"
echo "OK   wrapper $(m5 "$LIVE$W"), autostart + app-grid entries -> $W"
echo "r117-gui: done"
