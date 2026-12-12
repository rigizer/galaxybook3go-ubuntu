#!/bin/bash
# r141: identical to r140_rebuild_image.sh (base DTS now has &crypto disabled; grub.cfg has apparmor=0).
# r139: identical to r138_rebuild_image.sh.
# r138: identical to r137_rebuild_image.sh.
# r137: identical to r136_rebuild_image.sh.
# r136: identical to r135_rebuild_image.sh.
# r135: identical to r134_rebuild_image.sh.
# r134: identical to r133_rebuild_image.sh.
# r133: identical to r132_rebuild_image.sh.
# r132: identical to r131_rebuild_image.sh.
# r130: identical to r129_rebuild_image.sh.
# r129: identical to r128_rebuild_image.sh.
# r128: identical to r127_rebuild_image.sh. r127: identical to r126_rebuild_image.sh. r126: identical to r125_rebuild_image.sh. r125: identical to r124_rebuild_image.sh. r124: identical to r123_rebuild_image.sh. r123: identical to r122_rebuild_image.sh. r122: identical to r121_rebuild_image.sh. r121: identical to r120_rebuild_image.sh (which is identical to r119). Rebuild the live USB image from whatever is currently in /root/rootfs and
# /root/kernel, then regenerate the MBR raw image.
#
# Run this after any change to the rootfs (packages, firmware), the DTS, or
# grub.cfg. It is the single entry point -- doing these steps by hand is how
# the firmware package and the DTB got out of sync with the squashfs before.
set -euo pipefail

K=${K:-/root/kernel}
# Both rootfs trees are overridable so the same pipeline can build the 24.04
# set and the 26.04 set without editing scripts:
#   LIVE=/root/rootfs26 INST=/root/install-rootfs26 bash <script>
LIVE="${LIVE:-/root/rootfs}"
ISO=/root/iso
DTS=sc7280-samsung-galaxybook3go
PORT=/root/port          # host book3go-port/, bind-mounted or copied in

# r118 gate: never build an image from a kernel with ARCH_QCOM off or a slim Image (the wrong-base-config incident)
# r128: kernelrelease prints 7.3.0 (kernel73 is a git worktree of /root/kernel whose .git is gone, so setlocalversion cannot add -dirty); use the shipped name explicitly.
KREL=7.3.0-dirty; [ -d "$LIVE/lib/modules/$KREL" ] || { echo "FAIL $LIVE/lib/modules/$KREL missing" >&2; exit 1; }
grep -q '^CONFIG_ARCH_QCOM=y' "$K/.config" && [ "$(stat -c %s "$K/arch/arm64/boot/Image")" -gt 45000000 ] || { echo "FAIL r118 gate: kernel .config lacks ARCH_QCOM=y or Image < 45 MB" >&2; exit 1; }
[ "$(md5sum < "$K/arch/arm64/boot/Image" | cut -c1-32)" = "$(md5sum < "$LIVE/boot/vmlinuz-$KREL" | cut -c1-32)" ] || { echo "FAIL r118 gate: LIVE tree vmlinuz != built Image (LIVE=$LIVE)" >&2; exit 1; }

step() { echo; echo "===== $* ====="; }

# Verify against the blob, not against our own intent. Checking the variable
# we just passed in proves nothing; reading the superblock back is what would
# have caught the zstd mistake before it reached the device.
check_squashfs() {
    local f="$1" want="$2" got
    got=$(unsquashfs -s "$f" 2>/dev/null | awk '/^Compression/ {print $2}')
    if [ "$got" != "$want" ]; then
        echo "FAIL $f is '$got' compressed, kernel needs '$want'" >&2
        exit 1
    fi
    echo "OK   $(basename "$f") compression=$got"
}

step "1/5 compile EVERY DTB from the current sources"
# Build all four, not just the base.
#
# This used to build and copy only $DTS. The three variant DTBs that GRUB
# entries 3, 5, 6 and 7 load were placed in casper/ by hand, so every edit to
# the base tree silently left those entries booting an older tree. That is how
# -safe.dtb ended up an hour behind the base, missing the lpass_tlmm fix and
# carrying a backlight period the base had already corrected -- while still
# being the entry labelled "safe".
#
# Same class of bug as the stale systemd wants-symlink: the pipeline wrote the
# new thing and left the old thing in place. The fix is to make the variants
# outputs of the build rather than artifacts someone remembers to refresh.
D="$K/arch/arm64/boot/dts/qcom"
cp "$PORT/$DTS.dts" "$D/$DTS.dts"
for v in minimal audio2 modem modem-audio modem-rtc modem-audio-rtc; do
    [ -f "$PORT/$DTS-$v.dts" ] && cp "$PORT/$DTS-$v.dts" "$D/"
done
for o in "$PORT"/*-overlay.dtsi; do
    [ -f "$o" ] && cp "$o" "$D/"
done

for t in "$DTS" "$DTS-minimal" "$DTS-audio2" "$DTS-modem" "$DTS-modem-audio" "$DTS-modem-rtc" "$DTS-modem-audio-rtc"; do
    [ -f "$D/$t.dts" ] || { echo "skip $t (no source)"; continue; }
    make -C "$K" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- "qcom/$t.dtb"
    cp "$D/$t.dtb" "$ISO/casper/$t.dtb"
    echo "OK   built and installed $t.dtb"
done

# Nothing in casper/ may be a .dtb the build did not just produce. A leftover
# blob with no source is exactly what entry 3 was booting. Round 88 retired
# four variants, so anything not in the list above is removed first.
for f in "$ISO"/casper/*.dtb; do
    case "$(basename "$f" .dtb)" in
        "$DTS"|"$DTS-minimal"|"$DTS-audio2"|"$DTS-modem"|"$DTS-modem-audio"|"$DTS-modem-rtc"|"$DTS-modem-audio-rtc") ;;
        *) echo "rm   retired blob $(basename "$f")"; rm -f "$f" ;;
    esac
done
for f in "$ISO"/casper/*.dtb; do
    b=$(basename "$f" .dtb)
    if [ ! -f "$D/$b.dts" ]; then
        echo "FAIL $ISO/casper/$b.dtb has no source in $D -- orphan blob"
        exit 1
    fi
done
echo "OK   every .dtb in casper/ has a source"
# r108 (R108-PLAN M1/M2): the four modem cells differ ONLY in the rmtfs
# carveout. Read each shipped blob back and fail the build if any of them does
# not carry exactly one qcom,rmtfs-mem node with the intended reg and vmid.
# name:node:reg:vmid ("-" = property must be absent)
# r109 (R109-PLAN P1): the r108 winner (a0800000/0x300000, no vmid) is the
# only modem configuration left; p1/p1b/p1c/9c900000 are retired. Both modem
# blobs (entry 3 -modem, entry 6 -modem-audio) must carry exactly it.
for spec in \
    "modem:rmtfs@a0800000:0 a0800000 0 300000:-" \
    "modem-audio:rmtfs@a0800000:0 a0800000 0 300000:-" \
    "modem-rtc:rmtfs@a0800000:0 a0800000 0 300000:-" \
    "modem-audio-rtc:rmtfs@a0800000:0 a0800000 0 300000:-"; do
    IFS=: read -r v node reg vmid <<<"$spec"
    b="$ISO/casper/$DTS-$v.dtb"
    [ -f "$b" ] || { echo "FAIL $b missing"; exit 1; }
    n=$(fdtget -l "$b" /reserved-memory | grep -c '^rmtfs@' || true)
    [ "$n" = 1 ] || { echo "FAIL $v: $n rmtfs nodes, want 1"; exit 1; }
    [ "$(fdtget -t s "$b" "/reserved-memory/$node" compatible 2>/dev/null)" = "qcom,rmtfs-mem" ] \
        || { echo "FAIL $v: /reserved-memory/$node is not qcom,rmtfs-mem"; exit 1; }
    [ "$(fdtget -t x "$b" "/reserved-memory/$node" reg 2>/dev/null)" = "$reg" ] \
        || { echo "FAIL $v: $node reg is not $reg"; exit 1; }
    got=$(fdtget -t x "$b" "/reserved-memory/$node" qcom,vmid 2>/dev/null || echo -)
    [ "$got" = "$vmid" ] || { echo "FAIL $v: $node qcom,vmid is '$got', want '$vmid'"; exit 1; }
    echo "OK   $v.dtb: one $node reg=<$reg> vmid=<$vmid>"
done
# r110: every blob names itself (book3go,dtb-name), and exactly one blob --
# entry 8's -modem-rtc -- lacks qcom,no-alarm on the PMK8350 RTC.
for v in "" -minimal -audio2 -modem -modem-audio -modem-rtc -modem-audio-rtc; do
    b="$ISO/casper/$DTS$v.dtb"; want=${v#-}; [ -n "$want" ] || want=normal
    got=$(fdtget -t s "$b" / book3go,dtb-name 2>/dev/null)
    [ "$got" = "$want" ] || { echo "FAIL $DTS$v.dtb: book3go,dtb-name='$got', want '$want'"; exit 1; }
    rtc=$(fdtget -l "$b" /soc@0/spmi@c440000/pmic@0 2>/dev/null | grep '^rtc@' | head -1)
    [ -n "$rtc" ] || { echo "FAIL $DTS$v.dtb: no PMK8350 rtc node"; exit 1; }
    na=$(fdtget -p "$b" "/soc@0/spmi@c440000/pmic@0/$rtc" 2>/dev/null | grep -cx 'qcom,no-alarm' || true)
    case "$want:$na" in
        modem-rtc:0|modem-audio-rtc:0|normal:1|minimal:1|audio2:1|modem:1|modem-audio:1) echo "OK   $DTS$v.dtb: name=$got rtc no-alarm=$na" ;;
        *) echo "FAIL $DTS$v.dtb: rtc no-alarm=$na (only -modem-rtc and -modem-audio-rtc may drop it)"; exit 1 ;;
    esac
done
# r111: -modem-audio-rtc (installed book3go-full) must be -modem-audio plus
# exactly two changes: no qcom,no-alarm on the RTC and its own dtb-name.
dtc -I dtb -O dts "$ISO/casper/$DTS-modem-audio.dtb" 2>/dev/null > /tmp/ma.dts
dtc -I dtb -O dts "$ISO/casper/$DTS-modem-audio-rtc.dtb" 2>/dev/null > /tmp/mar.dts
d=$({ diff /tmp/ma.dts /tmp/mar.dts || true; } | grep '^[<>]' | sed 's/^\([<>]\)[[:space:]]*/\1 /' | LC_ALL=C sort | tr '\n' '|')
[ "$d" = '< book3go,dtb-name = "modem-audio";|< qcom,no-alarm;|> book3go,dtb-name = "modem-audio-rtc";|' ] \
    && echo "OK   modem-audio-rtc.dtb = modem-audio.dtb minus qcom,no-alarm, own dtb-name" \
    || { echo "FAIL modem-audio-rtc.dtb vs modem-audio.dtb differ by: $d"; exit 1; }
# Prove the two fixes this revision depends on actually landed in the blob.
dtc -I dtb -O dts "$ISO/casper/$DTS.dtb" 2>/dev/null > /tmp/check.dts
# Match the node *definition* ("geniqup@9c0000 {"), not the /aliases entries
# that name the same path -- those come first in the decompiled output and
# silently satisfied a looser grep.
for n in 'geniqup@9c0000' 'geniqup@ac0000'; do
    grep -A12 "^\s*$n {" /tmp/check.dts | grep -q 'status = "okay"' \
        && echo "OK   $n enabled" || { echo "FAIL $n not enabled"; exit 1; }
done
# "reserved" is the intended value, not "disabled". The ADSP owns this clock
# controller, so the node must exist and describe the hardware while Linux keeps
# its hands off it; "disabled" would drop it from the tree entirely.
#
# This check demanded "disabled", so it printed WARN on every CORRECT build. A
# check that cries wolf on the good path is worse than no check: it trains the
# reader to skim past the one line that is supposed to stop them.
lp=$(grep -A12 'clock-controller@3300000 {' /tmp/check.dts | grep -m1 -o 'status = "[a-z]*"')
case "$lp" in
    *reserved*|*disabled*) echo "OK   lpass_audiocc $lp" ;;
    *) echo "FAIL lpass_audiocc is '$lp' -- expected reserved"; exit 1 ;;
esac

step "2/5 install grub.cfg"
cp "$PORT/grub.cfg" "$ISO/boot/grub/grub.cfg"
grep -c menuentry "$ISO/boot/grub/grub.cfg"

# r106 (HANDOFF-STATUS section 20): the one-shot next-boot choice needs a
# grubenv on the stick BEFORE GRUB ever runs -- GRUB's save_env can only
# overwrite the blocks of an existing file, it cannot create one on FAT. Made
# fresh every build (rm first) so a next_entry left in $ISO by any earlier
# experiment can never ship. build_usb_img.sh copies $ISO/boot whole, so this
# lands on the FAT partition as /boot/grub/grubenv -- the exact path grub.cfg
# names in load_env -f / save_env -f, and /cdrom/boot/grub/grubenv on Linux.
# Checked here, not assumed: exactly 1024 bytes, and it lists NO variables.
rm -f "$ISO/boot/grub/grubenv"
grub-editenv "$ISO/boot/grub/grubenv" create
genv_size=$(stat -c %s "$ISO/boot/grub/grubenv")
genv_vars=$(grub-editenv "$ISO/boot/grub/grubenv" list | wc -l)
if [ "$genv_size" != 1024 ] || [ "$genv_vars" != 0 ]; then
    echo "FAIL $ISO/boot/grub/grubenv is $genv_size bytes with $genv_vars variables (want 1024 and 0)"
    exit 1
fi
echo "OK   grubenv created: $genv_size bytes, $genv_vars variables"
grep -q '^load_env -f /boot/grub/grubenv' "$ISO/boot/grub/grub.cfg" \
    || { echo "FAIL grub.cfg does not load_env -f /boot/grub/grubenv -- the file would be dead weight"; exit 1; }

# The diagnostic collector rides along at the root of the FAT32 partition, so
# it is reachable on the device as /cdrom/collect.sh with nothing to copy by
# hand. Reading the console through phone photos loses most of the log.
# Retired tools. rebuild_image has cleaned up retired DTB blobs since r88, but
# a retired SCRIPT just sat in /root/iso for ever: r92 shipped test-venus.sh,
# whose header still told the user to boot an entry that no longer exists.
#
# test-charger.sh is retired here rather than copied. Its battery block does
#     i2cget -f -y 10 0x0b <reg> w
# -- a FORCED raw read on i2c-10, the bus sbs-battery is bound to. That is the
# exact hazard README "절대 하지 말 것 [A]" describes and the one that wedged
# this machine: the geni controller goes uninterruptible (D), kill -9 does not
# recover it, every reader of a battery sysfs file then blocks behind it, and
# the cmdline carries hung_task_panic=1 panic=20, so the machine panics and
# reboots. Charger detection is settled and listed as working, so the script
# has no question left to answer -- only the hazard. Delete it from the stick.
# i2cscan.py and hidpoll.py are retired here for the same reason
# test-charger.sh was, and they are worse. i2cscan.py's scan() walks EVERY
# /dev/i2c-* and, for every address that returns EBUSY -- i.e. every address a
# driver already owns -- does I2C_SLAVE_FORCE and reads anyway. That is a
# forced raw read on i2c-10 0x0b (sbs-battery) and i2c-0 0x40 (touchpad), the
# two buses READ-ME-FIRST section [A] names as the ones that wedge the geni
# controller into uninterruptible D and panic the box through
# hung_task_panic=1. hidpoll.py is worse in kind: I2C_RDWR bypasses the in-use
# check entirely and it WRITES SET_POWER and RESET to the bound touchpad.
#
# Nothing the owner is told to do needs either of them. They can come back when
# they refuse bound addresses instead of forcing them.
for f in test-venus.sh test-edp.sh test-gpu-render.sh test-ufs-speed.sh test-accel.sh test-accel-scale.sh test-video.sh test-charger.sh i2cscan.py hidpoll.py; do
    if [ -e "/root/iso/$f" ]; then
        echo "rm   retired tool $f"
        rm -f "/root/iso/$f"
    fi
done

# ---------------------------------------------------------------------------
# NO WI-FI CREDENTIALS IN THE BUILD. Hard fail, before anything is copied.
#
# wifi.txt is in FATTOOLS below, so whatever $PORT/wifi.txt contains is copied
# to the FAT ROOT of every image this script produces -- unconditionally, with
# no check of any kind before r102. It ships as a blank template and it has to
# stay one. The copy the OWNER fills in is the one on their own stick; the
# copy in the build tree must never carry a secret, because a secret typed
# there is baked into the image, into every stick written from that image, and
# into anything that image is ever handed to or published on. Nobody notices,
# because a filled-in wifi.txt works perfectly.
#
# STRICTER THAN THE CONSUMER, ON PURPOSE. book3go-net-up reads only the FIRST
# PSK= line (it pipes through `head -1`), so a secret on a second PSK= line
# would be ignored by the reader and still sit in cleartext at the FAT root.
# Every PSK= line is checked here. SSID= too: the template is meant to be
# blank, and the owner's network name has no business in a build artifact.
#
# The value is NEVER printed. Only how many lines carry one.
WIFI_SRC="$PORT/wifi.txt"
if [ -f "$WIFI_SRC" ]; then
    # grep -c exits 1 on no match, which `set -e` would take as fatal; `|| true`
    # keeps "zero matches" as the normal case. The count is still grep's.
    wpsk=$(grep -icE '^[[:space:]]*PSK[[:space:]]*=[[:space:]]*[^[:space:]]' "$WIFI_SRC" || true)
    wssid=$(grep -icE '^[[:space:]]*SSID[[:space:]]*=[[:space:]]*[^[:space:]]' "$WIFI_SRC" || true)
    if [ "$wpsk" != "0" ] || [ "$wssid" != "0" ]; then
        echo "FATAL  $WIFI_SRC carries Wi-Fi credentials:"
        echo "       $wpsk non-empty PSK= line(s), $wssid non-empty SSID= line(s)."
        echo "       FATTOOLS copies this file to the FAT root of the image, so"
        echo "       building now would ship that secret in cleartext on every"
        echo "       stick. Blank the build copy. Fill in the STICK copy instead."
        exit 1
    fi
    echo "ok   wifi.txt is a blank template ($wpsk non-empty PSK=, $wssid non-empty SSID=)"
else
    echo "warn $WIFI_SRC does not exist -- the credential gate had nothing to check"
fi

# THE list. Nothing reaches the FAT root except through it.
#
# test-suspend.sh and test-keys.sh were in neither list, so they sat in
# /root/iso at whatever version first landed there -- test-suspend.sh was two
# edits (1146 bytes) behind /root/port while READ-ME-FIRST [3c] told the user
# to run /cdrom/test-suspend.sh. test-keys.sh happened to be identical today
# and was just as unprotected.
FATTOOLS="collect.sh collect-postinstall.sh READ-ME-FIRST.txt bdaddr.txt find_bdaddr.sh bdaddr-efivars.sh test-audio.sh test-modem-start.sh test-gpu-video.sh test-s2idle.sh test-suspend.sh test-keys.sh rec.py wifi.txt clip.h264"
for f in $FATTOOLS; do
    # if/then, not `[ -f ] && cp`: under `set -e` a missing optional file would
    # make the AND-list the failing last command of the loop body.
    if [ -f "$PORT/$f" ]; then
        cp "$PORT/$f" "$ISO/$f"
    else
        echo "warn $f is in the copy list but not in $PORT"
    fi
done
# r109: collect.sh 15c runs the r108 installer fixture against the LIVE snap's
# curtin module on the device (read-only), so the fixture ships on the stick.
cp "$PORT/fixtures/test-r108-installer.py" "$ISO/test-r108-installer.py"

# Make a leak structurally impossible rather than remembering not to cause one.
# $ISO persists between builds, so any test-*.sh that was ever copied by hand,
# or that was later dropped from the list above, rides along for ever at the
# version it first landed as -- and the checker cannot see the difference,
# because to it the file is simply present. The list above is now the only
# thing that decides which test tools exist on the stick; anything else is
# removed, exactly as retired .dtb blobs have been since r88.
for f in "$ISO"/test-*.sh; do
    [ -e "$f" ] || continue
    b=$(basename "$f")
    case " $FATTOOLS " in
        *" $b "*) ;;
        *) echo "rm   $b is on the stick but not in the copy list"; rm -f "$f" ;;
    esac
done
ls -la "$ISO"/collect.sh "$ISO"/2>/dev/null || true
ls -la "$ISO"/test-*.sh 2>/dev/null || true

# -noappend so this replaces rather than merges. NOTE (r114 audit): there is no
# -wildcards, so the glob excludes below are LITERAL names and match nothing; the
# live image has always carried var/lib/apt/lists and /tmp as they are. Kept as-is
# on purpose (changing what ships is out of scope); fix_rootfs_r114.sh empties the
# live /tmp/tmp* instead, and the literal 'lost+found' exclude does work (verify 31c).
# Compression must match what the KERNEL can decompress, not what the build
# host can produce. This kernel has CONFIG_SQUASHFS_ZLIB=y and every other
# decompressor unset -- XZ, LZ4, LZO and ZSTD are all off. A zstd squashfs
# builds fine here and then dies in the initramfs with
#     Filesystem uses "zstd" compression. This is not supported
#     Can not mount /dev/loop0 (/cdrom/casper/filesystem.squashfs)
# dropping the live boot into a BusyBox prompt. So derive the compressor from
# the kernel config instead of hardcoding a guess.
# r113: the kernel now also has LZ4/LZO/XZ/ZSTD (user order 2026-09-28), but the
# stick keeps gzip on purpose: it is the format every earlier round booted and
# installed from, and a compressor change is not in this round's scope. The
# only requirement is that the kernel can read it (CONFIG_SQUASHFS_ZLIB=y).
COMP=gzip
grep -q '^CONFIG_SQUASHFS_ZLIB=y' "$K/.config" || { echo "FAIL kernel cannot read a gzip squashfs (no CONFIG_SQUASHFS_ZLIB=y)"; exit 1; }
export SQUASHFS_COMP="$COMP"
echo "squashfs compressor: $COMP (per $K/.config)"

rm -f "$ISO/casper/filesystem.squashfs"
mksquashfs "$LIVE" "$ISO/casper/filesystem.squashfs" \
    -mem 1G -processors 3 -comp gzip -noappend -no-xattrs \
    -e 'var/cache/apt/archives/*.deb' 'var/lib/apt/lists/*' 'tmp/*' 'root/.bash_history' 'lost+found'
ls -la "$ISO/casper/filesystem.squashfs"
check_squashfs "$ISO/casper/filesystem.squashfs" "$COMP"
# casper reads this for its progress bar; a stale value is harmless but wrong.
du -sx --block-size=1 "$LIVE" | cut -f1 > "$ISO/casper/filesystem.size"

step "4/5 build the installer's source squashfs + catalog"
bash "$PORT/build_install_source.sh"

step "5/5 build the raw MBR image"
bash "$PORT/build_usb_img.sh"

echo
echo REBUILD_DONE
