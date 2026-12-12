#!/bin/bash
# r112: graphical Ubuntu desktop installer in the LIVE session + r112 carry-overs.
# Called by r112build.sh (step r112fix, after fix_rootfs.sh and r111-late.sh) with the two trees.
# Plan: evidence/r112/PLAN.md. Idempotent: every step checks its result.
#
# Design (measured 2026-09-27): the desktop installer is the snap
# ubuntu-desktop-bootstrap 26.04/stable rev 664 (classic, core24). Store snaps
# are xz squashfs; this kernel reads only zlib squashfs, so snapd could not
# mount it. The snap is UNPACKED at /snap/ubuntu-desktop-bootstrap/current like
# subiquity and core24 already are; the live tree gets NO snapd and the install
# tree is not touched by the GUI part at all.
set -euo pipefail
LIVE="$1"; INST="$2"
PORT="${PORT:-/root/port}"
SNAPFILE="${R112_SNAP:-/root/r112/snaps/ubuntu-desktop-bootstrap_664.snap}"
SNAPMD5=6e28cacd4ad1297af54b233679977f89
SD=snap/ubuntu-desktop-bootstrap/current
CHPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
KREL=$(ls -1 "$INST/lib/modules" | head -1)
[ "$(ls -1 "$LIVE/lib/modules")" = "$KREL" ] || { echo "FAIL r112: live/install kernel release differ" >&2; exit 1; }
fail() { echo "FAIL r112: $*" >&2; exit 1; }
m5() { md5sum < "$1" | cut -c1-32; }

echo "== r112-a. desktop installer snap, unpacked in the live tree =="
[ "$(m5 "$SNAPFILE")" = "$SNAPMD5" ] || fail "$SNAPFILE md5 $(m5 "$SNAPFILE"), want $SNAPMD5"
if [ -f "$LIVE/$SD/meta/snap.yaml" ] && [ -f "$LIVE/snap/ubuntu-desktop-bootstrap/.book3go-source-md5" ] \
   && [ "$(cat "$LIVE/snap/ubuntu-desktop-bootstrap/.book3go-source-md5")" = "$SNAPMD5" ]; then
    echo "OK   already unpacked from $SNAPMD5"
else
    rm -rf "$LIVE/snap/ubuntu-desktop-bootstrap"
    mkdir -p "$LIVE/snap/ubuntu-desktop-bootstrap"
    unsquashfs -q -n -d "$LIVE/snap/ubuntu-desktop-bootstrap/664" "$SNAPFILE" >/dev/null
    ln -s 664 "$LIVE/snap/ubuntu-desktop-bootstrap/current"
    echo "$SNAPMD5" > "$LIVE/snap/ubuntu-desktop-bootstrap/.book3go-source-md5"
fi
grep -qx 'name: ubuntu-desktop-bootstrap' "$LIVE/$SD/meta/snap.yaml" && grep -qx 'version: 26.04.1' "$LIVE/$SD/meta/snap.yaml" || fail "snap.yaml"
[ -x "$LIVE/snap/core24/current/lib/ld-linux-aarch64.so.1" ] || [ -e "$LIVE/snap/core24/current/lib/ld-linux-aarch64.so.1" ] || fail "core24 loader missing"

echo "== r112-b. curtin guards in EVERY curtin copy of the live tree =="
# Copies (2026-09-27): the text installer's subiquity snap and the desktop
# installer snap. Each copy is patched with the r108 serial guard AND the r112
# EFS/firmware-LUN refusal, then tested with ITS OWN snap's python. An unknown
# extra copy fails the build (it would be an unguarded installer path).
mapfile -t COPIES < <(find "$LIVE/snap/" -path '*/curtin/commands/block_meta.py' | LC_ALL=C sort)
printf '   curtin copy: %s\n' "${COPIES[@]}"
[ "${#COPIES[@]}" -ge 2 ] || fail "expected the subiquity and the desktop-installer curtin copies, found ${#COPIES[@]}"
for CM in "${COPIES[@]}"; do
    case "$CM" in
        "$LIVE"/snap/subiquity/current/*|"$LIVE"/snap/ubuntu-desktop-bootstrap/664/*) ;;
        *) fail "unknown curtin copy $CM" ;;
    esac
    python3 "$PORT/patch_curtin_disk_guard.py" "$CM"
    python3 "$PORT/patch_curtin_efs_guard.py" "$CM"
    grep -q 'book3go: reject ambiguous or path-mismatched serial resolution' "$CM" || fail "r108 guard mark missing in $CM"
    grep -qF '_BOOK3GO_LUN_SERIAL = _book3go_re.compile(r"^.+_LUN[0-9]+$")' "$CM" || fail "r108 LUN pattern missing in $CM"
    grep -qF 'book3go: refuse firmware/EFS LUNs (r112)' "$CM" || fail "r112 EFS guard missing in $CM"
    python3 "$PORT/fixtures/test-r108-installer.py" --shipped "$CM" || fail "r108 fixture on the shipped bytes of $CM"
    rm -f "$(dirname "$CM")"/__pycache__/block_meta.*.pyc
    SR=${CM#"$LIVE"}; SR=${SR%/lib/python3.12/site-packages/curtin/commands/block_meta.py}   # e.g. /snap/subiquity/current
    install -m 0644 "$PORT/fixtures/test-r112-efs-guard.py" "$LIVE/tmp/test-r112-efs-guard.py"
    chroot "$LIVE" env -i PYTHONDONTWRITEBYTECODE=1 PYTHONPATH="$SR/lib/python3.12/site-packages:$SR/usr/lib/python3/dist-packages:$SR/usr/lib/python3/site-packages" \
        "$SR/usr/bin/python3.12" /tmp/test-r112-efs-guard.py "${CM#"$LIVE"}" || { rm -f "$LIVE/tmp/test-r112-efs-guard.py"; fail "r112 EFS fixture with $SR's python"; }
    rm -f "$LIVE/tmp/test-r112-efs-guard.py"
done
# the desktop installer: python3 (build host) fixture with the patcher too
python3 "$PORT/fixtures/test-r108-installer.py" "$PORT/patch_curtin_disk_guard.py" "$LIVE/$SD/lib/python3.12/site-packages/curtin/commands/block_meta.py" || fail "r108 fixture (patcher + desktop module)"

echo "== r112-c. live GNOME (gdm3 + Ubuntu session), no plymouth, no snapd =="
LIVEPKGS="gdm3 ubuntu-session yaru-theme-gtk yaru-theme-icon yaru-theme-gnome-shell fonts-noto-cjk ptyxis gnome-settings-daemon xwayland dconf-cli"
missing=""
for p in $LIVEPKGS; do
    [ "$(chroot "$LIVE" dpkg-query -W -f='${db:Status-Status}' "$p" 2>/dev/null || true)" = installed ] || missing="$missing $p"
done
if [ -n "$missing" ]; then
    cleanup_mounts() { for d in dev/pts dev sys proc; do umount "$LIVE/$d" 2>/dev/null || umount -l "$LIVE/$d" 2>/dev/null || true; done
                       rm -f "$LIVE/etc/resolv.conf"; ln -s ../run/systemd/resolve/stub-resolv.conf "$LIVE/etc/resolv.conf"
                       rm -f "$LIVE/usr/sbin/policy-rc.d"; }
    trap cleanup_mounts EXIT
    [ -e "$LIVE/usr/sbin/policy-rc.d" ] && fail "unexpected policy-rc.d in the live tree"
    printf '#!/bin/sh\nexit 101\n' > "$LIVE/usr/sbin/policy-rc.d"; chmod 0755 "$LIVE/usr/sbin/policy-rc.d"
    rm -f "$LIVE/etc/resolv.conf"; cp -L /etc/resolv.conf "$LIVE/etc/resolv.conf"
    for d in proc sys dev dev/pts; do mount --bind "/$d" "$LIVE/$d"; done
    chroot "$LIVE" env PATH="$CHPATH" DEBIAN_FRONTEND=noninteractive apt-get update -qq
    chroot "$LIVE" env PATH="$CHPATH" DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends $missing
    chroot "$LIVE" apt-get clean
    cleanup_mounts; trap - EXIT
fi
for p in $LIVEPKGS; do
    [ "$(chroot "$LIVE" dpkg-query -W -f='${db:Status-Status}' "$p" 2>/dev/null || true)" = installed ] || fail "live lacks $p"
done
for p in plymouth snapd firefox; do
    [ "$(chroot "$LIVE" dpkg-query -W -f='${db:Status-Status}' "$p" 2>/dev/null || true)" = installed ] && fail "live has $p"
done
[ "$(awk -v r="$LIVE/" 'index($2, r) == 1' /proc/mounts | wc -l)" = 0 ] || fail "something is still mounted under $LIVE"
[ "$(readlink "$LIVE/etc/resolv.conf")" = ../run/systemd/resolve/stub-resolv.conf ] || fail "live resolv.conf not the stub link"
# gdm must NOT start on the text/test entries: no static display-manager link;
# the generator adds it only for book3go.gui=1.
rm -f "$LIVE/etc/systemd/system/display-manager.service" "$LIVE/etc/systemd/system/graphical.target.wants/gdm.service"
echo "OK   live GNOME packages present; display-manager left to the generator"

echo "== r112-d. mode switch, installer server, LUN guard ordering (live only) =="
install -D -m 0755 "$PORT/book3go-live-mode" "$LIVE/usr/lib/systemd/system-generators/book3go-live-mode"
install -D -m 0755 "$PORT/book3go-assert-luns-ro" "$LIVE/usr/local/sbin/book3go-assert-luns-ro"
install -D -m 0755 "$PORT/book3go-desktop-installer-server" "$LIVE/usr/local/lib/book3go/desktop-installer-server"
install -D -m 0755 "$PORT/book3go-desktop-installer" "$LIVE/usr/local/bin/book3go-desktop-installer"
cat > "$LIVE/etc/systemd/system/book3go-desktop-installer-server.service" <<'EOF'
[Unit]
Description=Ubuntu desktop installer server (unpacked snap, book3go r112)
# The firmware/EFS LUNs must be read-only BEFORE the installer probes disks.
# Requires= as well as After=: if protect-luns fails, this unit does not start.
Requires=book3go-protect-luns.service
After=book3go-protect-luns.service book3go-zram.service network.target
ConditionKernelCommandLine=book3go.gui=1

[Service]
# Fail closed: refuse to start while any firmware/EFS disk is writable.
ExecStartPre=/usr/local/sbin/book3go-assert-luns-ro
ExecStart=/usr/local/lib/book3go/desktop-installer-server
Restart=on-failure
RestartSec=5
StandardOutput=journal
StandardError=journal
EOF
mkdir -p "$LIVE/etc/systemd/system/book3go-protect-luns.service.d"
cat > "$LIVE/etc/systemd/system/book3go-protect-luns.service.d/r112-gui.conf" <<'EOF'
# r112: also before the GUI installer's server and before gdm/the GNOME session
# (so nothing in the desktop can see a writable firmware LUN). The text
# installer ordering (Before=subiquity-server.service) is unchanged.
[Unit]
Before=book3go-desktop-installer-server.service gdm.service display-manager.service
EOF
# The TEXT installer (entry 9) fails closed the same way (main 2026-09-27):
# Requires= + After= protect-luns and the read-only assertion before start.
mkdir -p "$LIVE/etc/systemd/system/subiquity-server.service.d"
cat > "$LIVE/etc/systemd/system/subiquity-server.service.d/r112-luns.conf" <<'EOF'
# r112: fail closed. No firmware/EFS LUN may be writable when the installer starts.
[Unit]
Requires=book3go-protect-luns.service
After=book3go-protect-luns.service

[Service]
ExecStartPre=/usr/local/sbin/book3go-assert-luns-ro
EOF
mkdir -p "$LIVE/etc/udev/rules.d"
cat > "$LIVE/etc/udev/rules.d/62-book3go-udisks-ignore.rules" <<'EOF'
# r112 (live GNOME): udisks/GNOME never offer or automount the firmware LUNs.
ACTION!="remove", SUBSYSTEM=="block", ENV{BOOK3GO_FW_LUN}=="1", ENV{UDISKS_IGNORE}="1"
ACTION!="remove", SUBSYSTEM=="block", ENV{DEVTYPE}=="disk", KERNEL=="sd*", DEVPATH=="*/1d84000.ufshc/host*/target*/*:0:0:[1-5]/block/sd*", ENV{UDISKS_IGNORE}="1"
ACTION!="remove", SUBSYSTEM=="block", ENV{DEVTYPE}=="partition", ENV{ID_PART_ENTRY_NAME}=="XBL|XBL_CONFIG|cdt|ddr|limits|SSD|SECDATA|TZ|TZAPPS|HYP|AOP|DEVCFG|CPUCP|SHRM|QUP|DPP|SMBIOS|PLAT|ToolsFv|ImageFv|EnterpriseFv|LogFs|APDP|MULTIIMGOEM|SYSFW_VERSION|modemst1|modemst2|fsg|fsc|BACKUP_*", ENV{UDISKS_IGNORE}="1"
EOF
mkdir -p "$LIVE/etc/book3go/desktop-postinst.d"
find "$LIVE/etc/book3go/desktop-postinst.d" -mindepth 1 -delete
install -m 0755 "$LIVE/$SD/etc/subiquity/postinst.d/10_configure_auto_login" "$LIVE/etc/book3go/desktop-postinst.d/10_configure_auto_login"
mkdir -p "$LIVE/etc/xdg/autostart" "$LIVE/usr/share/applications"
for f in "$LIVE/etc/xdg/autostart/book3go-desktop-installer.desktop" "$LIVE/usr/share/applications/book3go-desktop-installer.desktop"; do
cat > "$f" <<'EOF'
[Desktop Entry]
Type=Application
Name=Install Ubuntu
Name[ko]=우분투 설치
Comment=Install Ubuntu 26.04 on the Galaxy Book3 Go
Exec=/usr/local/bin/book3go-desktop-installer
Icon=ubuntu-desktop-installer
Terminal=false
Categories=System;
X-GNOME-Autostart-enabled=true
EOF
done
# gdm autologin of the live user (casper 15autologin does the same at boot).
LU=$(sed -n 's/^export USERNAME="\(.*\)"/\1/p' "$LIVE/etc/casper.conf"); [ "$LU" = ubuntu ] || fail "casper live user '$LU'"
cat > "$LIVE/etc/gdm3/custom.conf" <<EOF
# r112 live session: log the live user straight into GNOME (installer autostarts).
[daemon]
AutomaticLoginEnable=true
AutomaticLogin=$LU

[security]

[xdmcp]

[chooser]

[debug]
EOF
# gdm greeter PipeWire masks, as in the install tree (CHANGES 52j/81): the
# greeter must never hold the sound card.
GU="$LIVE/var/lib/gdm3/.config/systemd/user"; mkdir -p "$GU"
for u in pipewire.socket pipewire.service pipewire-pulse.socket pipewire-pulse.service wireplumber.service; do
    ln -sfn /dev/null "$GU/$u"
    [ "$(readlink "$INST/var/lib/gdm3/.config/systemd/user/$u")" = /dev/null ] || fail "install tree lacks greeter mask $u (reference)"
done
chroot "$LIVE" chown -hR gdm:gdm /var/lib/gdm3/.config
# No screen lock / blanking while the installer runs.
mkdir -p "$LIVE/etc/dconf/db/local.d" "$LIVE/etc/dconf/profile"
cat > "$LIVE/etc/dconf/db/local.d/00-book3go-live" <<'EOF'
[org/gnome/desktop/screensaver]
lock-enabled=false
[org/gnome/desktop/session]
idle-delay=uint32 0
[org/gnome/desktop/lockdown]
disable-lock-screen=true
EOF
[ -f "$LIVE/etc/dconf/profile/user" ] || printf 'user-db:user\nsystem-db:local\n' > "$LIVE/etc/dconf/profile/user"
chroot "$LIVE" env PATH="$CHPATH" dconf update
[ -s "$LIVE/etc/dconf/db/local" ] || fail "live dconf db not compiled"
# fixtures for the generator (build-time; verify repeats them on the image)
G=$(mktemp -d); printf 'boot=casper book3go.entry=0 book3go.gui=1 ---\n' > "$G/c1"; printf 'boot=casper book3go.entry=9 ---\n' > "$G/c0"
mkdir -p "$G/n1" "$G/e1" "$G/n0" "$G/e0"
BOOK3GO_CMDLINE="$G/c1" sh "$LIVE/usr/lib/systemd/system-generators/book3go-live-mode" "$G/n1" "$G/e1" "$G/l1"
BOOK3GO_CMDLINE="$G/c0" sh "$LIVE/usr/lib/systemd/system-generators/book3go-live-mode" "$G/n0" "$G/e0" "$G/l0"
[ "$(readlink "$G/e1/subiquity-server.service")" = /dev/null ] && [ -L "$G/n1/graphical.target.wants/gdm.service" ] || fail "generator GUI mode"
[ -z "$(find "$G/n0" "$G/e0" -mindepth 1)" ] || fail "generator text mode generated something"
rm -rf "$G"
echo "OK   generator: gui=1 -> gdm + desktop server, subiquity masked; otherwise nothing"

# entry-9 banner (source: fix_rootfs.sh 8x banner heredoc, same line)
B="$LIVE/usr/local/sbin/book3go-entry-banner"
grep -q '^    9) what=' "$B" || sed -i 's/^    \*) what="unknown entry" ;;$/    9) what="INSTALL with the text installer (r112 fallback; entry 0 is the graphical installer), modem ON" ;;\n&/' "$B"
grep -q '^    9) what="INSTALL with the text installer' "$B" && sh -n "$B" || fail "banner entry 9"

echo "== r112-e. /autoinstall.yaml against the desktop installer's own schema =="
cmp -s "$PORT/autoinstall.yaml" "$LIVE/autoinstall.yaml" || fail "live /autoinstall.yaml differs from the repo copy"
chroot "$LIVE" env -i PYTHONPATH=/$SD/lib/python3.12/site-packages:/$SD/usr/lib/python3/dist-packages \
    /$SD/usr/bin/python3.12 - <<'PY' || fail "autoinstall schema"
import json, yaml, jsonschema, sys
sd = "/snap/ubuntu-desktop-bootstrap/current"
schema = json.load(open(sd + "/bin/subiquity/autoinstall-schema.json"))
cfg = yaml.safe_load(open("/autoinstall.yaml"))["autoinstall"]
jsonschema.validate(cfg, schema)
print("OK   /autoinstall.yaml validates against the desktop installer's autoinstall-schema.json;",
      "interactive-sections =", cfg["interactive-sections"], "late-commands =", len(cfg["late-commands"]))
import curtin.commands.block_meta as bm
assert bm.__file__.startswith(sd + "/lib/python3.12/site-packages/curtin/"), bm.__file__
assert hasattr(bm, "_BOOK3GO_LUN_SERIAL"), "imported block_meta has no book3go guard"
print("OK   the snap's python imports the PATCHED curtin:", bm.__file__)
PY
# Restore store bytecode that earlier r112 runs removed (run 3 deleted whole curtin
# __pycache__ dirs); only the stale block_meta pyc stays removed. Then drop any
# bytecode our own python runs added (not in the store file).
T112=$(mktemp -d); unsquashfs -q -n -d "$T112/s" "$SNAPFILE" lib/python3.12/site-packages/curtin >/dev/null
(cd "$T112/s" && find . -path '*__pycache__*' -type f ! -name 'block_meta.cpython-312.pyc' -print0) | while IFS= read -r -d '' f; do
    [ -e "$LIVE/snap/ubuntu-desktop-bootstrap/664/$f" ] || install -D -m 0644 "$T112/s/$f" "$LIVE/snap/ubuntu-desktop-bootstrap/664/$f"
done
rm -rf "$T112"
rm -f "$LIVE/snap/ubuntu-desktop-bootstrap/664/lib/python3.12/site-packages/curtin/commands/__pycache__/block_meta.cpython-312.pyc"
# any bytecode that is NOT in the store file is ours -> remove it
unsquashfs -l -d '' "$SNAPFILE" | sed -n 's|^/||p' | grep '\.pyc$' | LC_ALL=C sort > /root/r112/snap-pyc.lst
(cd "$LIVE/snap/ubuntu-desktop-bootstrap/664" && find . -name '*.pyc' | sed 's|^\./||' | LC_ALL=C sort) | comm -13 /root/r112/snap-pyc.lst - | while read -r f; do rm -f "$LIVE/snap/ubuntu-desktop-bootstrap/664/$f"; echo "   removed non-store bytecode $f"; done

echo "== r112-f. patch 0016 msm.ko into the LIVE tree too (+ live initrd) =="
MSM=/root/hdmiboot/msm-0016.ko
[ "$(m5 "$MSM")" = 99da52405221975751724867c93d4a5e ] || fail "msm-0016.ko md5"
(cd /root/kernel && patch --dry-run -R -s -f -p1 < "$PORT/patches/0016-drm-msm-dpu-bind-primary-cursor-plane-to-crtc.patch") >/dev/null || fail "0016 not in the kernel tree"
[ "$(m5 "$MSM")" = "$(m5 "$INST/lib/modules/$KREL/updates/msm/msm.ko")" ] || fail "install tree msm differs from msm-0016.ko"
install -D -m 0644 "$MSM" "$LIVE/lib/modules/$KREL/updates/msm/msm.ko"
chroot "$LIVE" env PATH="$CHPATH" depmod -a "$KREL"
p=$(chroot "$LIVE" env PATH="$CHPATH" modinfo -k "$KREL" -n msm); case "$p" in */updates/msm/msm.ko) echo "OK   live msm -> $p";; *) fail "live msm resolves to $p";; esac
# Baseline = the r111 live initrd (casper/initrd of r111, md5 a194e878, saved
# before anything in r112 touched it). NOT the tree's current initrd: the GNOME
# apt install already re-ran update-initramfs, and that must be caught too.
[ -f /root/r112/live-initrd.r111 ] || cp /root/iso/casper/initrd /root/r112/live-initrd.r111
[ "$(m5 /root/r112/live-initrd.r111)" = a194e87879cee74b23236ca2edbf2f67 ] || fail "r111 live initrd baseline md5"
cp /root/r112/live-initrd.r111 /root/r112/live-initrd.before
chroot "$LIVE" env PATH="$CHPATH" update-initramfs -u -k "$KREL"
lsi() { cp "$1" "$INST/tmp/r112-ird"; chroot "$INST" lsinitramfs /tmp/r112-ird; rm -f "$INST/tmp/r112-ird"; }
lsi /root/r112/live-initrd.before | sort > /root/r112/live-initrd.before.lst
lsi "$LIVE/boot/initrd.img-$KREL" | sort > /root/r112/live-initrd.after.lst
[ "$(wc -l < /root/r112/live-initrd.after.lst)" -gt 1000 ] || fail "live initrd listing too short"
diff /root/r112/live-initrd.before.lst /root/r112/live-initrd.after.lst > /root/r112/live-initrd.diff || true
cat /root/r112/live-initrd.diff
# allowed differences: msm moves from kernel/ to updates/ (0016), and udev
# copies the new live rule 62-book3go-udisks-ignore.rules into the initrd.
grep '^[<>]' /root/r112/live-initrd.diff | grep -vE '^> .*lib/modules/[^/]+/updates(/msm(/msm\.ko)?)?$|^< .*lib/modules/[^/]+/kernel/drivers/gpu/drm/msm(/msm\.ko)?$|^> usr/lib/udev/rules\.d/62-book3go-udisks-ignore\.rules$' && fail "live initrd changed beyond msm 0016 + the udisks rule"
grep -q 'updates/msm/msm.ko' /root/r112/live-initrd.after.lst || fail "live initrd lacks updates/msm/msm.ko"
rm -rf "$INST/tmp/r112x"; cp "$LIVE/boot/initrd.img-$KREL" "$INST/tmp/r112-ird"
chroot "$INST" unmkinitramfs /tmp/r112-ird /tmp/r112x >/dev/null; rm -f "$INST/tmp/r112-ird"
[ "$(m5 "$(find "$INST/tmp/r112x" -path '*updates/msm/msm.ko' | head -1)")" = 99da52405221975751724867c93d4a5e ] || fail "live initrd msm is not 0016"
rm -rf "$INST/tmp/r112x"
cp "$LIVE/boot/initrd.img-$KREL" /root/iso/casper/initrd
cmp "$LIVE/boot/initrd.img-$KREL" /root/iso/casper/initrd || fail "casper/initrd differs from the live initrd"
echo "OK   casper/initrd = live initrd with the 0016 msm"

echo "== r112-g. fcitx5 purged, Docker DNS backup deleted (both trees) =="
for R in "$LIVE" "$INST"; do
    fx=$(chroot "$R" dpkg-query -W -f='${Package} ${db:Status-Abbrev}\n' 'fcitx5*' 'libfcitx5*' 2>/dev/null | awk '$2 !~ /^un/ {print $1}' || true)
    if [ -n "$fx" ]; then chroot "$R" env PATH="$CHPATH" DEBIAN_FRONTEND=noninteractive apt-get purge -y $fx; fi
    fx=$(chroot "$R" dpkg-query -W -f='${Package} ${db:Status-Abbrev}\n' 'fcitx5*' 'libfcitx5*' 2>/dev/null | awk '$2 !~ /^un/ {print $1}' || true)
    [ -z "$fx" ] || fail "$R still has fcitx5 packages: $fx"
    rm -f "$R/etc/.resolv.conf.systemd-resolved.bak"
    grep -rls '192\.168\.65\.7' "$R/etc" 2>/dev/null && fail "$R/etc still names Docker DNS 192.168.65.7"
    echo "OK   $R: no fcitx5/libfcitx5 package, no .resolv.conf.systemd-resolved.bak, no 192.168.65.7 in etc"
done

echo "== r112-h. greeter scale fallback (install tree) =="
install -D -m 0755 "$PORT/book3go-greeter-monitors" "$INST/usr/local/sbin/book3go-greeter-monitors"
cat > "$INST/etc/systemd/system/book3go-greeter-monitors.service" <<'EOF'
[Unit]
Description=Login screen at 100%: seat0/config monitors.xml fallback (book3go r112)
After=gdm.service
ConditionPathExists=/var/lib/gdm3/.config/monitors.xml

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/book3go-greeter-monitors
TimeoutStartSec=60

[Install]
WantedBy=graphical.target
EOF
mkdir -p "$INST/etc/systemd/system/graphical.target.wants"
ln -sfn ../book3go-greeter-monitors.service "$INST/etc/systemd/system/graphical.target.wants/book3go-greeter-monitors.service"
G=$(mktemp -d); mkdir -p "$G/var/lib/gdm3/.config" "$G/var/lib/gdm3/seat0/config"
cp "$INST/var/lib/gdm3/.config/monitors.xml" "$G/var/lib/gdm3/.config/"; chown 60578:60578 "$G/var/lib/gdm3/seat0/config"
BOOK3GO_ROOT=$G BOOK3GO_WAIT=0 sh "$INST/usr/local/sbin/book3go-greeter-monitors"
[ "$(stat -c %u "$G/var/lib/gdm3/seat0/config/monitors.xml")" = 60578 ] && cmp -s "$G/var/lib/gdm3/seat0/config/monitors.xml" "$INST/var/lib/gdm3/.config/monitors.xml" || fail "greeter fallback fixture"
rm -rf "$G"
echo "OK   greeter fallback copies monitors.xml with the seat0/config owner"
echo "r112 fix OK"
