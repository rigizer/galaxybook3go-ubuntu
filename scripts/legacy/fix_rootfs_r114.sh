#!/bin/bash
# r114: incremental fixes on the r113 trees (evidence/r114/). Called by
# r114build.sh (step r114fix) with the two trees. Idempotent; every step checks
# its own result.
#   a. installed tree: 3.5 mm headphones UCM (installed-overlay/headphone-r114,
#      verified by the user on the laptop 2026-09-28), dpkg-divert'ed, listed in
#      diversions.list and manifest.md5. The live tree has no card UCM (the live
#      session is "no audio"), so it is not touched.
#   b. junk out: live /tmp/tmp* apt-config dirs, stale r112 /autoinstall.yaml in the
#      install tree (moved to /root/r114/trash, not deleted). lost+found is the
#      ext4 mount root's; it is excluded at mksquashfs time instead.
#   c. book3go-modem.service TimeoutStopSec 300 -> 60 (both trees where present)
set -euo pipefail
LIVE="$1"; INST="$2"
PORT="${PORT:-/root/port}"
CHPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
TRASH=/root/r114/trash
fail() { echo "FAIL r114: $*" >&2; exit 1; }
m5() { md5sum < "$1" | cut -c1-32; }
C() { chroot "$INST" env PATH=$CHPATH "$@"; }

echo "== r114-a. installed tree: headphones UCM =="
# Shipped = the user's headphone-r114/HiFi.conf with the 4 tune csets (HPH mode,
# PWR mode, HPHL/HPHR volume) moved into HeadphoneTune.conf, included LAST: alsa-lib
# appends an Include's EnableSequence after the device's own, so in the user's file
# wcd938x's CLS_H_ULP ran after the local CLS_H_LOHIFI (main-approved 2026-09-28).
# Every routing line is the user's, unchanged (checked below).
U="$PORT/installed-overlay/headphone-r114/HiFi.conf"
OD="$PORT/installed-overlay/usr/share/alsa/ucm2/Samsung/GalaxyBook3Go"
UD=/usr/share/alsa/ucm2/Samsung/GalaxyBook3Go
declare -A WANT=([HiFi.conf]=bf20a6d2f28c296326f58108aa088136 [HeadphoneTune.conf]=7d056f7e5120116ca43e309748df7af9)
[ "$(m5 "$U")" = bac6ddea63b10eabff09d923ad8d31fa ] || fail "user file headphone-r114/HiFi.conf changed"
for f in HiFi.conf HeadphoneTune.conf; do [ "$(m5 "$OD/$f")" = "${WANT[$f]}" ] || fail "overlay $f md5 $(m5 "$OD/$f")"; done
# routing lines identical to the user's file (every cset except the 4 tune ones, in order)
rt() { grep -o "cset \"name='[^']*' [^\"]*\"" "$1" | grep -vE "'(RX HPH Mode|RX_HPH PWR Mode|HPHL Volume|HPHR Volume)'"; }
[ "$(rt "$U")" = "$(rt "$OD/HiFi.conf")" ] || fail "routing csets differ from the user's file"
[ "$(grep -o "cset \"name='[^']*' [^\"]*\"" "$U" | grep -E "'(RX HPH Mode|RX_HPH PWR Mode|HPHL Volume|HPHR Volume)'")" = \
  "$(grep -o "cset \"name='[^']*' [^\"]*\"" "$OD/HeadphoneTune.conf")" ] || fail "tune csets differ from the user's"
for f in HiFi.conf HeadphoneTune.conf; do
    if ! C dpkg-divert --list "$UD/$f" | grep -q " to $UD/$f.distrib"; then
        C dpkg-divert --local --no-rename --divert "$UD/$f.distrib" --add "$UD/$f"
    fi
    install -m 0644 "$OD/$f" "$INST$UD/$f"
    [ "$(m5 "$INST$UD/$f")" = "${WANT[$f]}" ] || fail "installed $f md5"
    d=$(C dpkg-divert --list "$UD/$f"); [ "$d" = "local diversion of $UD/$f to $UD/$f.distrib" ] || fail "divert $f: '$d'"
done
python3 "$PORT/check_ucm_r114.py" "$INST$UD/HiFi.conf" "$INST/usr/share/alsa/ucm2" || fail "check_ucm_r114 on the installed tree"
S="$INST/usr/local/share/book3go"
for f in HiFi.conf HeadphoneTune.conf; do grep -qx "$UD/$f|$UD/$f.distrib" "$S/diversions.list" || echo "$UD/$f|$UD/$f.distrib" >> "$S/diversions.list"; done
[ "$(wc -l < "$S/diversions.list")" = 3 ] || fail "diversions.list has $(wc -l < "$S/diversions.list") lines, want 3"
grep -qx '/etc/modprobe.d/alsa-base.conf|/etc/modprobe.d/alsa-base.conf.distrib' "$S/diversions.list" || fail "alsa-base diversion line lost"
[ -f "$PORT/evidence/r114/manifest.r113.md5" ] || cp "$S/manifest.md5" "$PORT/evidence/r114/manifest.r113.md5"
n0=$(wc -l < "$PORT/evidence/r114/manifest.r113.md5")
sed -i "s|^[0-9a-f]\{32\}  $UD/HiFi.conf\$|${WANT[HiFi.conf]}  $UD/HiFi.conf|" "$S/manifest.md5"
grep -q "  $UD/HeadphoneTune.conf\$" "$S/manifest.md5" || echo "${WANT[HeadphoneTune.conf]}  $UD/HeadphoneTune.conf" >> "$S/manifest.md5"
LC_ALL=C sort -k2 -u -o "$S/manifest.md5" "$S/manifest.md5"
[ "$(wc -l < "$S/manifest.md5")" = $((n0 + 1)) ] || fail "manifest has $(wc -l < "$S/manifest.md5") lines, want $((n0 + 1))"
for f in HiFi.conf HeadphoneTune.conf; do [ "$(grep -c "^${WANT[$f]}  $UD/$f\$" "$S/manifest.md5")" = 1 ] || fail "manifest $f line"; done
C md5sum -c --quiet /usr/local/share/book3go/manifest.md5 || fail "manifest -c"
grep -q '  //' "$S/manifest.md5" && fail "manifest has // paths"
(cd "$INST" && sed 's|  /|  |' usr/local/share/book3go/manifest.md5 | md5sum --quiet -c -) || fail "manifest from outside"
prc=0; out=$(C sh -x /usr/local/sbin/book3go-postupdate-check --check 2>&1) || prc=$?
case "$out" in *"+ FAIL=0"*) ;; *) fail "postupdate-check did not run";; esac
rest=$(printf '%s\n' "$out" | sed -n 's/^+ bad //p' | grep -v '^GRUB saved_entry is not a book3go entry$' | grep -v '^$' || true)
[ -z "$rest" ] || fail "postupdate-check reports: $rest"
echo "OK   HiFi.conf + HeadphoneTune.conf diverted, diversions.list 3 lines, manifest $n0 -> $((n0 + 1)) lines, postupdate-check clean (rc=$prc)"
[ ! -e "$LIVE$UD/HiFi.conf" ] || fail "live tree now has $UD/HiFi.conf -- decide whether to update it"
echo "OK   live tree has no card UCM (unchanged; live session is no-audio)"

echo "== r114-b. junk =="
mkdir -p "$TRASH/live-tmp" "$TRASH/inst"
for d in "$LIVE"/tmp/tmp*; do [ -e "$d" ] || continue; mv "$d" "$TRASH/live-tmp/"; done
[ -e "$INST/autoinstall.yaml" ] && mv "$INST/autoinstall.yaml" "$TRASH/inst/autoinstall.yaml.r112"
n=$(find "$LIVE/tmp" -mindepth 1 -maxdepth 1 -name 'tmp*' | wc -l); [ "$n" = 0 ] || fail "$n live /tmp/tmp* left"
[ ! -e "$INST/autoinstall.yaml" ] || fail "install /autoinstall.yaml left"
[ -f "$LIVE/autoinstall.yaml" ] || fail "LIVE /autoinstall.yaml (the real one) missing"
echo "OK   live /tmp/tmp* gone ($(ls "$TRASH/live-tmp" | wc -l) in trash), install /autoinstall.yaml gone"

echo "== r114-c. book3go-modem.service TimeoutStopSec 300 -> 60 =="
# 13 recorded stops (r107-r110 evidence, "stop: state before" -> "stop rc=0") took
# 0.68-5.72 s; hung_task_panic=1 fires at 120 s, so 300 could panic first.
# book3go-safe-reboot's own `timeout 300 systemctl stop` wrapper is unchanged.
grep -qx 'TimeoutStopSec=60' "$PORT/installed-overlay/etc/systemd/system/book3go-modem.service" || fail "overlay modem unit not 60"
n=$(awk '/<<.MODEMUNIT/{f=1} f&&/^TimeoutStopSec=/{print; f=0}' "$PORT/fix_rootfs.sh"); [ "$n" = TimeoutStopSec=60 ] || fail "fix_rootfs.sh modem heredoc has '$n'"
for R in "$LIVE" "$INST"; do
    u="$R/etc/systemd/system/book3go-modem.service"
    [ -f "$u" ] || fail "no $u"
    sed -i 's/^TimeoutStopSec=300$/TimeoutStopSec=60/' "$u"
    [ "$(grep -c '^TimeoutStopSec=' "$u")" = 1 ] && grep -qx 'TimeoutStopSec=60' "$u" || fail "$u TimeoutStopSec"
    cmp -s "$u" "$PORT/installed-overlay/etc/systemd/system/book3go-modem.service" || fail "$u != overlay unit"
done
echo "OK   modem unit TimeoutStopSec=60 in both trees = overlay"
echo R114FIX_OK
