#!/bin/bash
# r113: incremental fixes on the r112 trees (evidence/r113/PLAN.md).
# Called by r113build.sh (step r113fix) with the two trees. Idempotent: every
# step checks its own result and fails the build if it did not take.
#   a. installed tree: default cmdline + efi=noruntime (CHANGES 89)
#   b. installed tree: xterm and nsnake purged
#   c. Korean input: exactly English + one Hangul source (both trees)
#   d. live tree: GUI-install fixes (polkit rule for the live user, udisks2-inhibit
#      unit, no automount, installer logs saved to the stick at shutdown)
#   e. live tree: login banner for the two-entry menu (0 GUI, 1 TUI)
#   f. live tree: /autoinstall.yaml = repo copy (keyboard late-command)
#   g. both installers: default layout ESP 200 MiB + ext4 / on the rest (no LVM)
set -euo pipefail
LIVE="$1"; INST="$2"
PORT="${PORT:-/root/port}"
CHPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
fail() { echo "FAIL r113: $*" >&2; exit 1; }
m5() { md5sum < "$1" | cut -c1-32; }
st() {   # dpkg status of <pkg> in <root>; a broken chroot/dpkg is a FAIL, not "not installed"
    local o rc=0; o=$(chroot "$1" dpkg-query -W -f='${db:Status-Status}' "$2" 2>&1) || rc=$?
    if [ $rc = 0 ]; then echo "$o"; return 0; fi
    case "$o" in *"no packages found matching"*) echo not-installed ;; *) fail "dpkg-query $2 in $1 rc=$rc: $o" ;; esac; }

echo "== r113-a. installed default cmdline: console=tty0 efi=noruntime =="
OV="$PORT/installed-overlay/etc/default/grub.d/99-book3go-cmdline.cfg"
[ "$(m5 "$OV")" = 3cc2d234d934e93f1a2ad1f481a5a6a4 ] || fail "overlay 99-book3go-cmdline.cfg md5 $(m5 "$OV")"
install -m 0644 "$OV" "$INST/etc/default/grub.d/99-book3go-cmdline.cfg"
[ "$(m5 "$INST/etc/default/grub.d/99-book3go-cmdline.cfg")" = 3cc2d234d934e93f1a2ad1f481a5a6a4 ] || fail "installed drop-in"
grep -q 'GRUB_CMDLINE_LINUX_DEFAULT="console=tty0 efi=noruntime"' "$PORT/r111-late.sh" || fail "r111-late.sh (source) still writes the old line"
echo "OK   99-book3go-cmdline.cfg = overlay (3cc2d234); r111-late.sh writes the same"

echo "== r113-b. xterm and nsnake purged (installed tree; live has neither) =="
for R in "$INST" "$LIVE"; do
    pk=""; for p in xterm nsnake; do [ "$(st "$R" $p)" = not-installed ] || [ -z "$(st "$R" $p)" ] || pk="$pk $p"; done
    if [ -n "$pk" ]; then
        chroot "$R" env PATH="$CHPATH" DEBIAN_FRONTEND=noninteractive apt-get purge -y $pk
    fi
    for p in xterm nsnake; do
        s=$(st "$R" $p); { [ -z "$s" ] || [ "$s" = not-installed ]; } || fail "$R still has $p ($s)"
        [ ! -e "$R/usr/bin/$p" ] && [ ! -e "$R/usr/games/$p" ] || fail "$R has a $p binary"
    done
done
t=$(chroot "$INST" update-alternatives --query x-terminal-emulator | sed -n 's/^Value: //p')
[ "$t" = /usr/bin/ptyxis ] || fail "x-terminal-emulator is '$t', want /usr/bin/ptyxis"
rc=0; grep -qxE 'xterm|nsnake' "$PORT/installed-overlay/r111-image/pkgs-manual.txt" || rc=$?
[ $rc = 1 ] || fail "pkgs-manual.txt still lists xterm/nsnake or is unreadable (grep rc=$rc)"
echo "OK   no xterm/nsnake in either tree; x-terminal-emulator = ptyxis"

echo "== r113-c. Korean input: English + exactly one Hangul source =="
# Installed: keep exactly what the laptop runs today and the user confirmed
# (CHANGES 81: sources=[('ibus','hangul')], ibus-hangul switch-keys 'Hangul',
# xkb-options korean:ralt_hangul, /etc/default/keyboard XKBLAYOUT="us").
# The r112 duplicate came from the installers writing XKBLAYOUT="kr": GNOME's
# first login adds the localed layout (kr = "Korean") next to ibus Hangul. The
# autoinstall late-command maps kr -> us; under "us" the Hangul key still gives
# the Hangul keysym (xkb symbols/pc: key <HNGL> {[ Hangul ]}), which ibus-hangul
# uses as its only toggle. The ibus engine has its own English mode.
G="$INST/etc/dconf/db/local.d/10-book3go-gnome"
[ "$(grep -c '^sources=' "$G")" = 1 ] && grep -qx "sources=\[('ibus', 'hangul')\]" "$G" || fail "install input-sources changed from the laptop value"
grep -qx "switch-keys='Hangul'" "$G" && grep -qx "xkb-options=\['korean:ralt_hangul'\]" "$G" || fail "Hangul-key-only toggle settings"
grep -q 'key <HNGL> *{\[ *Hangul *\]}' "$INST/usr/share/X11/xkb/symbols/pc" || fail "xkb pc symbols lack HNGL -> Hangul"
[ "$(st "$INST" ibus-hangul)" = installed ] || fail "install tree lacks ibus-hangul"
rc=0; grep -rq "input-sources" "$INST/etc/dconf/db/local.d" --exclude=10-book3go-gnome || rc=$?
[ $rc = 1 ] || fail "a second input-sources default in the install tree, or local.d unreadable (grep rc=$rc)"
grep -qx 'XKBLAYOUT="us"' "$INST/etc/default/keyboard" || fail "install tree /etc/default/keyboard is not us"
mkdir -p "$LIVE/etc/dconf/db/local.d"
cat > "$LIVE/etc/dconf/db/local.d/10-book3go-live-input" <<'EOF'
# r113 live session: English only. The live tree has no ibus/ibus-hangul, so a
# Hangul source there would be a dead entry; the installed system gets
# [ibus hangul] (laptop value). Exactly one layout: no second (kr) source either.
[org/gnome/desktop/input-sources]
sources=[('xkb', 'us')]
# r113: GNOME must not mount the internal disk's old partitions while the
# installer repartitions it (and must not ask for a password to do so).
[org/gnome/desktop/media-handling]
automount=false
automount-open=false
EOF
for R in "$INST" "$LIVE"; do
    chroot "$R" env PATH="$CHPATH" dconf update
    fx=$(chroot "$R" dpkg-query -W -f='${Package} ${db:Status-Abbrev}\n' 'fcitx*' 'libfcitx*' 'uim*' 'nimf*' 2>/dev/null | awk '$2 ~ /^i/ {print $1}' || true)
    [ -z "$fx" ] || fail "$R has another input method: $fx"
done
echo "OK   install input-sources = [ibus hangul] (laptop value, Hangul key only), keyboard us; live = [us]; no fcitx/uim/nimf"

echo "== r113-d. live GUI install: no password prompt, automount paused, logs kept =="
# casper 44pk_allow_ubuntu writes a .pkla, but polkitd 127 reads only JS rules
# (polkitd-pkla is not installed): every polkit action of the live session asked
# for a password. LIVE TREE ONLY (the install tree is server.squashfs).
mkdir -p "$LIVE/etc/polkit-1/rules.d"
cat > "$LIVE/etc/polkit-1/rules.d/10-book3go-live.rules" <<'EOF'
// r113 (book3go live session only; this file is not in the installed system):
// the live user "ubuntu" is never asked for a password. casper's .pkla grant
// is ignored by polkitd >= 121, so without this every udisks/NetworkManager/
// logind action of the installer session showed an authentication dialog.
polkit.addRule(function(action, subject) {
    if (subject.user == "ubuntu" && subject.local) {
        return polkit.Result.YES;
    }
});
EOF
chmod 0644 "$LIVE/etc/polkit-1/rules.d/10-book3go-live.rules"
[ -x "$LIVE/usr/lib/udisks2/udisks2-inhibit" ] || fail "live lacks /usr/lib/udisks2/udisks2-inhibit"
cat > "$LIVE/etc/systemd/system/udisks2-inhibit.service" <<'EOF'
[Unit]
Description=Pause udisks2 automounting while the installer runs (book3go r113)
# Started/stopped by the desktop installer's own launcher
# (sudo systemctl start udisks2-inhibit.service), and wanted by both installer
# servers so the text installer gets it too.

[Service]
ExecStart=/usr/lib/udisks2/udisks2-inhibit sleep infinity
EOF
for u in book3go-desktop-installer-server subiquity-server; do
    mkdir -p "$LIVE/etc/systemd/system/$u.service.d"
    printf '# r113: no automount of the target disk while the installer runs.\n[Unit]\nWants=udisks2-inhibit.service\nAfter=udisks2-inhibit.service\n' \
        > "$LIVE/etc/systemd/system/$u.service.d/r113-inhibit.conf"
done
grep -qx 'sudo systemctl start udisks2-inhibit.service' "$LIVE/snap/ubuntu-desktop-bootstrap/current/bin/launcher" || fail "launcher no longer starts udisks2-inhibit (unit name drift)"
# the live user's sudo stays NOPASSWD (casper 25adduser) -> the launcher's sudo never prompts
# Installer logs: the live session is RAM; keep them on the stick for the next round.
install -D -m 0755 /dev/stdin "$LIVE/usr/local/sbin/book3go-save-installer-logs" <<'EOF'
#!/bin/sh
# r113: copy the installer logs to the stick (/cdrom/results/installer-<UTC>/).
# Run at shutdown (book3go-save-installer-logs.service ExecStop) and after the
# desktop installer window closes. Password hashes and the user-data file are
# not copied; lines naming a password are dropped.
set -u
[ -d /var/log/installer ] || [ -f /home/ubuntu/book3go-desktop-installer.log ] || exit 0
[ -d /cdrom/results ] || exit 0
grep -q ' /cdrom [^ ]* rw[, ]' /proc/mounts || /usr/local/sbin/book3go-cdrom-rw save-installer-logs || exit 0
d=/cdrom/results/installer-$(date -u +%Y%m%dT%H%M%SZ); mkdir -p "$d" || exit 0
scrub() { sed -E '/[Pp]ass(word|wd|phrase)|[Pp][Ss][Kk]|[Ss]ecret|\$[0-9y]\$|crypted/d' "$1" > "$2" 2>/dev/null; }
if [ -d /var/log/installer ]; then
    find /var/log/installer -type f ! -name 'autoinstall-user-data' ! -name '*identity*' ! -path '*/cloud-init*' -size -20M | while read -r f; do
        o="$d/var-log-installer${f#/var/log/installer}"; mkdir -p "$(dirname "$o")"; scrub "$f" "$o"
    done
fi
[ -f /home/ubuntu/book3go-desktop-installer.log ] && scrub /home/ubuntu/book3go-desktop-installer.log "$d/desktop-installer-client.log"
journalctl -b --no-pager -u book3go-desktop-installer-server -u subiquity-server -u udisks2 -u udisks2-inhibit -u polkit > "$d/journal-units.txt.raw" 2>&1
scrub "$d/journal-units.txt.raw" "$d/journal-units.txt"; rm -f "$d/journal-units.txt.raw"
journalctl -b --no-pager -p warning > "$d/journal-warnings.txt.raw" 2>&1
scrub "$d/journal-warnings.txt.raw" "$d/journal-warnings.txt"; rm -f "$d/journal-warnings.txt.raw"
sync
exit 0
EOF
sh -n "$LIVE/usr/local/sbin/book3go-save-installer-logs"
cat > "$LIVE/etc/systemd/system/book3go-save-installer-logs.service" <<'EOF'
[Unit]
Description=Keep the installer logs on the stick at shutdown (book3go r113)
# Stopped BEFORE book3go-cdrom-guard (which remounts /cdrom read-only at stop).
After=book3go-cdrom-guard.service local-fs.target
RequiresMountsFor=/cdrom

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/bin/true
ExecStop=/usr/local/sbin/book3go-save-installer-logs
TimeoutStopSec=60

[Install]
WantedBy=multi-user.target
EOF
mkdir -p "$LIVE/etc/systemd/system/multi-user.target.wants"
ln -sfn ../book3go-save-installer-logs.service "$LIVE/etc/systemd/system/multi-user.target.wants/book3go-save-installer-logs.service"
[ -f "$LIVE/etc/systemd/system/book3go-cdrom-guard.service" ] || fail "book3go-cdrom-guard.service missing (ordering anchor)"
[ -x "$LIVE/usr/local/sbin/book3go-cdrom-rw" ] || fail "book3go-cdrom-rw missing"
# client wrapper: save logs when the installer window closes (sudo is NOPASSWD for the live user)
install -m 0755 "$PORT/book3go-desktop-installer" "$LIVE/usr/local/bin/book3go-desktop-installer"
grep -q 'sudo -n /usr/local/sbin/book3go-save-installer-logs' "$LIVE/usr/local/bin/book3go-desktop-installer" || fail "client wrapper does not save logs"
bash -n "$LIVE/usr/local/bin/book3go-desktop-installer"
echo "OK   polkit rule, udisks2-inhibit unit (+ Wants from both servers), automount off, installer logs -> /cdrom/results"

echo "== r113-e. login banner for the two-entry menu =="
B="$LIVE/usr/local/sbin/book3go-entry-banner"
python3 - "$B" <<'PY'
import re, sys
p = sys.argv[1]; s = open(p).read()
lines = s.split('\n'); out = []
for l in lines:
    m = re.match(r'^    ([1-9])\) what=', l)
    if m: continue                      # drop every old 1-9 label
    if l.startswith('    0) what='):
        l = '    0) what="INSTALL with the graphical installer (desktop installer opens by itself), modem ON" ;;'
    if l == '    *) what="unknown entry" ;;':
        out.append('    1) what="INSTALL with the text installer (fallback; entry 0 is the graphical installer), modem ON" ;;')
    out.append(l)
open(p, 'w').write('\n'.join(out))
PY
sh -n "$B"
[ "$(grep -cE '^    [0-9]\) what=' "$B")" = 2 ] && grep -q '^    1) what="INSTALL with the text installer' "$B" && grep -q '^    0) what="INSTALL with the graphical installer' "$B" || fail "banner labels"
echo "OK   banner: 0 and 1 only"

echo "== r113-f. /autoinstall.yaml (keyboard late-command) =="
install -m 0644 "$PORT/autoinstall.yaml" "$LIVE/autoinstall.yaml"
cmp -s "$PORT/autoinstall.yaml" "$LIVE/autoinstall.yaml" || fail "live /autoinstall.yaml"
grep -q 'XKBLAYOUT=\\"us\\"' "$LIVE/autoinstall.yaml" || fail "keyboard late-command missing"
echo "OK   live /autoinstall.yaml = repo"

echo "== r113-h. book3go-next-boot accepts only the two entries =="
NB="$LIVE/usr/local/sbin/book3go-next-boot"
[ -f "$NB" ] || fail "no $NB"
sed -i -e 's/^    \[0-8\]) ;;$/    [0-1]) ;;   # r113: two entries (0 GUI, 1 TUI)/' -e 's/book3go-next-boot <0-8> \[reboot\]/book3go-next-boot <0-1> [reboot]/' "$NB"
sh -n "$NB" 2>/dev/null || bash -n "$NB"
grep -q '^    \[0-1\]) ;;' "$NB" && ! grep -q '\[0-8\]\|<0-8>' "$NB" || fail "next-boot still accepts 0-8"
echo "OK   next-boot: [0-1]"

echo "== r113-i. GUI server wrapper: snapd's *_ORIG environment (r112 GUI install failure) =="
# Without PYTHONPATH_ORIG etc., subiquity's orig_environ() handed the snap's
# PYTHONPATH to the system python and postinstall/configure_cloud_init crashed
# (evidence/r113/sanity run A; fixed in run C). The GUI keeps the stick catalog
# (variant server) like the text installer: the variant was NOT the cause.
install -D -m 0755 "$PORT/book3go-desktop-installer-server" "$LIVE/usr/local/lib/book3go/desktop-installer-server"
W="$LIVE/usr/local/lib/book3go/desktop-installer-server"
cmp -s "$PORT/book3go-desktop-installer-server" "$W" || fail "server wrapper copy"
bash -n "$W"
for l in 'export PATH_ORIG=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/usr/games:/usr/local/games' 'export PYTHONPATH_ORIG=' 'export PYTHON_ORIG=' 'export APPORT_DATA_DIR_ORIG='; do
    grep -qxF "$l" "$W" || fail "wrapper lacks: $l"
done
grep -q 'source-catalog' "$W" && fail "wrapper must use the stick catalog"
echo "OK   GUI server wrapper exports the snapd *_ORIG variables"

echo "== r113-g. default storage layout: ESP 200 MiB + ext4 / on the rest =="
. "$PORT/fix_rootfs_r113_storage.sh"
echo "r113 fix OK"
