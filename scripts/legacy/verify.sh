#!/bin/bash
# Verify the BUILT IMAGE, not the build inputs.
#
# Everything below is read back out of /root/ubuntu-galaxybook3go-live-mbr.img
# through a loop mount, and out of BOTH squashfs images inside it. Checking the
# source tree proves only that we edited a file; this proves the bytes a USB
# stick would receive actually say what we think.
#
# This check earned its keep once already: it caught the stale
# multi-user.target.wants symlink that the source edit alone did not remove.
#
# ---------------------------------------------------------------------------
# Two holes that were in the previous version, both worth stating plainly.
#
# 1. If the squashfs failed to mount, $S stayed an EMPTY DIRECTORY, so every
#    negative assertion ([ -e ... ] false -> ok) passed. The one check written
#    to catch a stale symlink would have announced "the stale link is gone" on
#    a filesystem it never opened. A verifier that reports success when it
#    cannot see anything is worse than no verifier. Now: mount failure is
#    fatal, and each mount is proved by a sentinel file before anything is
#    asserted about its contents.
#
# 2. Only filesystem.squashfs was checked. fix_rootfs.sh patches the INSTALLER
#    tree identically, so the installed system could have carried every stale
#    artifact the live session had been cleaned of, invisibly. Both are checked
#    now.
# ---------------------------------------------------------------------------
set -u
IMG=/root/ubuntu-galaxybook3go-live-mbr.img
M=/mnt/vimg
S=/mnt/vsq          # live rootfs   (filesystem.squashfs)
T=/mnt/vsqi         # target rootfs (casper/$INSTSQ)
# The two squashfs names are constants HERE and nowhere else in this file, so a
# future rename cannot leave half of verify.sh looking at a file that no longer
# exists and reporting "did not mount" as if it were a build defect.
#
# LIVESQ is the one casper stacks under /. INSTSQ is the one it must NOT stack:
# casper skips the basenames ltsp.squashfs and server.squashfs unconditionally
# (scripts/casper:653-657), and that is the whole reason the install source is
# called server.squashfs. Section 4b below asserts exactly that, out of the
# built image.
LIVESQ=filesystem.squashfs
INSTSQ=server.squashfs
CASPER_SKIPS="ltsp.squashfs server.squashfs"
FAILS=0
ok()  { echo "OK    $*"; }
bad() { echo "FAIL  $*"; FAILS=$((FAILS+1)); }
info(){ echo "INFO  $*"; }
# grub.cfg-only checks (shared with verify_trees.sh pretree mode)
. /root/port/verify_grub.sh

cleanup() {
    set +e
    umount "$T" 2>/dev/null
    umount "$S" 2>/dev/null
    umount "$M" 2>/dev/null
    [ -n "${LO:-}" ] && losetup -d "$LO" 2>/dev/null
}
trap cleanup EXIT

mkdir -p "$M" "$S" "$T"
cleanup

# --partscan gives us no /dev/loopNp1 in this container, so attach the single
# FAT partition directly at its byte offset, read from the image's own table.
OFF=$(parted -sm "$IMG" unit B print 2>/dev/null | awk -F: '/^1:/{sub(/B$/,"",$2); print $2}')
echo "partition 1 starts at byte ${OFF:-1048576}"
LO=$(losetup --find --show --offset "${OFF:-1048576}" "$IMG") || { echo "losetup failed"; exit 1; }
mount -o ro "$LO" "$M" || { echo "FATAL cannot mount the image"; exit 1; }
[ -f "$M/casper/vmlinuz" ] || { echo "FATAL image mounted but has no casper/vmlinuz"; exit 1; }
ok "image mounted and looks like our media"

# ---------------------------------------------------------------------------
# r99: PATH-BASED DTB QUERIES.
#
# Everything below that asserts "node X has property Y with value Z" now asks
# the BLOB by path with fdtget instead of grepping the decompiled DTS. The
# decompile is a RENDERING. Its indentation, property order and line grouping
# are incidental, and every defect the r99 audit found rode on one of those
# incidentals:
#
#   * tlmm_ph's `grep -m1 -o` returned the four tokens of a `reg` line, which
#     interpolated into a grep pattern as alternatives -- one of them `0x00`,
#     matching ~881 lines. FAILED OPEN: five checks passed unconditionally.
#   * tlmm_ph's awk range ran past the closing brace into a foreign node if
#     the node's own phandle line was missing.
#   * the hex-digit `case` guard enumerated 1-3 digits, so a legitimate
#     4-digit phandle reported BAD on a good image.
#   * the backlight check was anchored on `/^\tbacklight \{/`, i.e. ONE TAB,
#     i.e. tree depth 1. Re-indent or re-parent the node and the range matches
#     nothing and the check reports clean. FAILED OPEN.
#
# fdtget is immune to all four: a path is not a rendering. Text greps are kept
# ON PURPOSE where the question is genuinely textual -- "does this string
# appear ANYWHERE in the tree" and absence assertions over nodes whose paths
# are not fixed. Those are marked where they occur.
#
# All the helpers fail CLOSED and name WHAT could not be resolved. An
# unreadable query must never be reported as a verdict on the artifact: the
# variant-drift loop used to say "$v has drifted from base" when the real
# fault was an unreadable phandle, which sends the next person after the
# wrong thing entirely.
# ---------------------------------------------------------------------------
BDTB="$M/casper/sc7280-samsung-galaxybook3go.dtb"
MINDTB="$M/casper/sc7280-samsung-galaxybook3go-minimal.dtb"
A2DTB="$M/casper/sc7280-samsung-galaxybook3go-audio2.dtb"
MODTB="$M/casper/sc7280-samsung-galaxybook3go-modem.dtb"
MAUDTB="$M/casper/sc7280-samsung-galaxybook3go-modem-audio.dtb"   # r109 entry 6
MRDTB="$M/casper/sc7280-samsung-galaxybook3go-modem-rtc.dtb"     # r110 entry 8 (RTC alarm)
FWDIR=qcom/sc7280/samsung/galaxybook3go

KBD_N=/soc@0/geniqup@ac0000/i2c@a90000/keyboard@5
TP_N=/soc@0/geniqup@9c0000/i2c@980000/touchpad@40
AC_N=/soc@0/geniqup@9c0000/i2c@990000/accelerometer@1d
BAT_N=/soc@0/geniqup@ac0000/i2c@a88000/battery@b
RAMOOPS_N=/reserved-memory/ramoops@9c700000
PANEL_N=/soc@0/display-subsystem@ae00000/edp@aea0000/aux-bus/panel
EDPPHY_N=/soc@0/display-subsystem@ae00000/phy@aec2a00
ZAP_N=/soc@0/gpu@3d00000/zap-shader
IPA_N=/soc@0/ipa@1e40000
GLINK_N=/soc@0/remoteproc@3700000/glink-edge

dt_node() {   # dt_node <blob> <path> -- 0 if that node exists
    fdtget -l "$1" "$2" >/dev/null 2>&1
}
# dt_is <blob> <type> <path> <prop> <expected> <label>
# NOTE fdtget prints `4c`, not `0x4c`, and multi-cell values space-separated
# ("4c 83 8"). Comparisons below use that form deliberately.
dt_is() {
    _b=$1; _t=$2; _p=$3; _k=$4; _e=$5; _l=$6
    if ! dt_node "$_b" "$_p"; then
        bad "$_l: node $_p is not in $(basename "$_b") at all -- the query could not be resolved; this is NOT a verdict on the property"
        return 1
    fi
    if ! _v=$(fdtget -t "$_t" "$_b" "$_p" "$_k" 2>/dev/null); then
        bad "$_l: $_p in $(basename "$_b") has no property '$_k'"
        return 1
    fi
    if [ "$_v" = "$_e" ]; then
        ok "$_l ($_k = $_v)"
    else
        bad "$_l: $_p/$_k is '$_v', expected '$_e'"
        return 1
    fi
}
# dt_has <blob> <path> <prop> <label> -- property must be PRESENT, any value
dt_has() {
    _b=$1; _p=$2; _k=$3; _l=$4
    if ! dt_node "$_b" "$_p"; then
        bad "$_l: node $_p is not in $(basename "$_b") at all -- query unresolvable"
        return 1
    fi
    if fdtget "$_b" "$_p" "$_k" >/dev/null 2>&1; then ok "$_l"; else
        bad "$_l: $_p has no '$_k'"; return 1; fi
}
# dt_hasnt <blob> <path> <prop> <label-if-absent> <label-if-present>
dt_hasnt() {
    _b=$1; _p=$2; _k=$3; _lok=$4; _lbad=$5
    if ! dt_node "$_b" "$_p"; then
        bad "$_lok: node $_p is not in $(basename "$_b") at all -- query unresolvable, so its ABSENCE is unproven"
        return 1
    fi
    if fdtget "$_b" "$_p" "$_k" >/dev/null 2>&1; then bad "$_lbad"; return 1; else ok "$_lok"; fi
}
# dt_status <blob> <path> -> okay | disabled | ... | unset | NODE-ABSENT
dt_status() {
    dt_node "$1" "$2" || { echo "NODE-ABSENT"; return; }
    fdtget -t s "$1" "$2" status 2>/dev/null || echo "unset"
}

echo "=========== 1. base DTB (GRUB entry 0) must stay frozen ==========="
dtc -I dtb -O dts "$M/casper/sc7280-samsung-galaxybook3go.dtb" 2>/dev/null > /tmp/v-base.dts
[ -s /tmp/v-base.dts ] || bad "base DTB did not decompile"

# The tlmm phandle is NOT a constant. It shifts whenever a node is added
# earlier in the tree -- r98 added a regulator and a pinctrl state and moved it
# 0x4a -> 0x4c, which made three checks below fail on a perfectly good image.
# Resolve it from the blob being checked.
# r99: this took a BLOB argument now, not a decompile. All three of its old
# failure modes (four-token return, range overrun past the closing brace, and
# the 1-3-hex-digit `case` guard that reported BAD on a legitimate 4-digit
# phandle) came from scraping a rendering and from guessing the shape of the
# answer instead of asking for the value. fdtget returns the cell itself.
tlmm_ph() {   # tlmm_ph <blob>  -> "0x<hex>" on stdout, rc 1 if unreadable
    _v=$(fdtget -t x "$1" /soc@0/pinctrl@f100000 phandle 2>/dev/null) || return 1
    case "$_v" in ""|*[!0-9a-fA-F]*) return 1 ;; esac
    printf '0x%s\n' "$_v"
}
if TLMM_BASE=$(tlmm_ph "$BDTB"); then
    ok "resolved tlmm phandle in base ($TLMM_BASE)"
else
    TLMM_BASE=""
    bad "cannot read /soc@0/pinctrl@f100000 phandle out of the base DTB -- the irq checks below could not run. This is a CHECKER fault, not a verdict on the blob."
fi

# r99: these three were greps for a rendered token string. The two irq ones
# interpolated $TLMM_BASE into the PATTERN -- the exact mechanism by which a
# multi-token tlmm_ph result turned into grep alternatives and made them pass
# on anything. Ask the property for its cells instead. hid-descr-addr was
# worse than it looked: it asserted the value appeared SOMEWHERE, naming no
# node, so the touchpad could have lost it entirely and the keyboard's own
# 0x20 would not have saved the check only by luck of the constant.
if [ -n "$TLMM_BASE" ]; then
    dt_is "$BDTB" x "$KBD_N" interrupts-extended "${TLMM_BASE#0x} 83 8" "keyboard irq = tlmm 131 level-low"
    dt_is "$BDTB" x "$TP_N"  interrupts-extended "${TLMM_BASE#0x} 33 8" "touchpad irq = tlmm 51 level-low"
else
    bad "keyboard irq: unchecked, the tlmm phandle could not be read (CHECKER fault)"
    bad "touchpad irq: unchecked, the tlmm phandle could not be read (CHECKER fault)"
fi
dt_is "$BDTB" x "$TP_N" hid-descr-addr "e" "touchpad hid-descr-addr = 0x0e"
# Round 88: WiFi is in base, so base names wpss.mbn (asserted in section 2).
# r89: ADSP + CDSP are in base too; only the modem stays a test (entry 3).
# r99: was "does this filename appear anywhere in the tree", which does not
# say WHICH node names it. A firmware-name landing on the wrong remoteproc --
# the ADSP string on the CDSP node, say -- read perfectly clean. Node +
# property + exact string.
dt_is "$BDTB" s /soc@0/remoteproc@3700000  firmware-name "$FWDIR/qcadsp7280.mbn" "base: ADSP firmware-name"
dt_is "$BDTB" s /soc@0/remoteproc@a300000  firmware-name "$FWDIR/qccdsp7280.mbn" "base: CDSP firmware-name"
dt_is "$BDTB" s /soc@0/video-codec@aa00000 firmware-name "$FWDIR/qcvss7280.mbn"  "base: Venus firmware-name (r92: the codec is in base)"
grep -q 'qcmpss7280' /tmp/v-base.dts \
  && bad "base DTB names the MPSS firmware -- the modem belongs to test entry 3" \
  || ok "base DTB names no MPSS firmware (test entry 3 only)"

# New this round: two nodes that were enabled with their providers off.
# d starts at 1, not 0: the opening line IS the brace that puts us inside
# the node. Skipping it with next while leaving d = 0 shifted every depth by
# one, so d == 1 selected the CHILDREN and a node own status read as unset --
# the very bug this helper exists to avoid, reintroduced one line lower down.
# The explanation lives out here because the awk program below is wrapped in
# bash single quotes, where an apostrophe silently ends the quote.
# r99: this walked the decompiled DTS with a brace-depth awk. Depth counting
# is better than an indentation range -- it is why this helper survived the
# audit -- but it still scrapes a rendering, and it keys on the FIRST
# `<name> {` line anywhere in the file. `ldo6` alone matches two different
# regulators on two different PMICs. A path cannot be ambiguous.
#
# The name -> path table is the whole mechanism. A name that is not in it
# yields CHECKER-PATH-UNKNOWN, which is deliberately not a status value: if
# you see it in a FAIL line, the checker is broken, the DTB is not.
dt_path() {
    case "$1" in
    backlight)                  echo /backlight ;;
    audio-codec-1)              echo /audio-codec-1 ;;
    sound)                      echo /sound ;;
    gpio-keys)                  echo /gpio-keys ;;
    mmc@8804000)                echo /soc@0/mmc@8804000 ;;
    usb@8c00000)                echo /soc@0/usb@8c00000 ;;
    gpu@3d00000)                echo /soc@0/gpu@3d00000 ;;
    wifi@17a10040)              echo /soc@0/wifi@17a10040 ;;
    video-codec@aa00000)        echo /soc@0/video-codec@aa00000 ;;
    display-subsystem@ae00000)  echo /soc@0/display-subsystem@ae00000 ;;
    edp@aea0000)                echo /soc@0/display-subsystem@ae00000/edp@aea0000 ;;
    phy@aec2a00)                echo /soc@0/display-subsystem@ae00000/phy@aec2a00 ;;
    phy@88e4000)                echo /soc@0/phy@88e4000 ;;
    remoteproc@3700000)         echo /soc@0/remoteproc@3700000 ;;
    remoteproc@4080000)         echo /soc@0/remoteproc@4080000 ;;
    remoteproc@8a00000)         echo /soc@0/remoteproc@8a00000 ;;
    remoteproc@a300000)         echo /soc@0/remoteproc@a300000 ;;
    soundwire@3210000)          echo /soc@0/soundwire@3210000 ;;
    soundwire@3230000)          echo /soc@0/soundwire@3230000 ;;
    clock-controller@3300000)   echo /soc@0/clock-controller@3300000 ;;
    codec@3200000)              echo /soc@0/codec@3200000 ;;
    codec@3220000)              echo /soc@0/codec@3220000 ;;
    codec@3370000)              echo /soc@0/codec@3370000 ;;
    pinctrl@33c0000)            echo /soc@0/pinctrl@33c0000 ;;
    i2c@994000)                 echo /soc@0/geniqup@9c0000/i2c@994000 ;;
    adc-tm@3400)                echo /soc@0/spmi@c440000/pmic@0/adc-tm@3400 ;;
    rtc@6100)                   echo /soc@0/spmi@c440000/pmic@0/rtc@6100 ;;
    *) return 1 ;;
    esac
}
# dtb_of </tmp/v-NAME.dts> -> the blob that decompile came from. The call
# sites below still name the .dts file; only the mechanism changed.
dtb_of() {
    _n=${1##*/v-}; _n=${_n%.dts}
    case "$_n" in
        base) echo "$M/casper/sc7280-samsung-galaxybook3go.dtb" ;;
        *)    echo "$M/casper/sc7280-samsung-galaxybook3go-$_n.dtb" ;;
    esac
}
node_status() {
    _p=$(dt_path "$1") || { echo "CHECKER-PATH-UNKNOWN"; return; }
    dt_status "$BDTB" "$_p"
}
# Round 88: backlight is on in base (proven full-range in round 85), PWM-only.
case "$(node_status 'backlight')" in
    okay) ok "backlight enabled in base" ;;
    *) bad "backlight is '$(node_status backlight)' in base -- round 88 promoted it" ;;
esac
# r99: BOTH of these were anchored on /^\tbacklight \{/ -- one tab, i.e. tree
# depth 1. Re-indent or re-parent the node and the awk range matches nothing:
# the first check then reports "PWM-only" (FAILS OPEN, it is the clean answer)
# and the second reports a missing default (fails closed). The artifact was
# fine; the anchor was the defect. fdtget does not care where the node sits.
dt_hasnt "$BDTB" /backlight enable-gpios \
    "backlight is PWM-only (no gpio7 enable)" \
    "backlight has enable-gpios again (pm8350c gpio7 drove BL_EN low)"
dt_is "$BDTB" x /backlight default-brightness-level "50" \
    "backlight default level 80 with a brightness table (not the 18% pwm_bl default)"
case "$(node_status 'audio-codec-1')" in
    disabled) ok "wcd9385 disabled in base (no reset pulse, no vreg_bob)" ;;
    *) bad "wcd9385 is NOT disabled -- it pulses gpio83 for a dead subsystem" ;;
esac

# ramoops: the carveout is what makes CONFIG_PSTORE_RAM mean anything. Without
# it the kernel has the driver and nowhere to put the ring.
# r99: `grep -A6`/`grep -A8` are fixed windows over a rendering -- they miss a
# property pushed further down the node and they happily read a property out
# of the NEXT node when the window overruns. Both of those are the same defect
# class as the backlight anchor. Path + property.
if dt_node "$BDTB" "$RAMOOPS_N"; then
    ok "ramoops carveout present at 0x9c700000"
    dt_has "$BDTB" "$RAMOOPS_N" console-size "ramoops has console-size (a hang is not an oops, so this is the one that matters)"
    dt_has "$BDTB" "$RAMOOPS_N" no-map       "ramoops is no-map (survives reboot)"

# --- new this round: hardware the Windows install finally identified -------
dt_is "$BDTB" s /aliases serial0 "/soc@0/geniqup@9c0000/serial@994000" \
    "serial0 -> serial@994000 (the DBG2 UART, not the SPCR decoy)"
grep -q 'swctrl-gpios' /tmp/v-base.dts   && bad "swctrl-gpios still present (the DSDT declares only one BT GPIO)"   || ok "swctrl-gpios removed (BTH0._CRS has one GpioIo: pin 85)"
dt_is "$BDTB" s "$BAT_N" compatible "sbs,sbs-battery" "sbs-battery node present at i2c10 0x0b"
# This line used to demand 'ti,bq25710' -- a compatible that exists nowhere in
# the kernel. It PASSED against a stale DTS, and because it passed the build
# reported 0 failures while shipping none of that round's devicetree work.
#
# Assert the new string AND the absence of the old one. A check that only looks
# for what should be present cannot notice what should be gone, and "the old
# thing is still here" is exactly the shape a lost edit takes.
# There must be NO charger node at 0x09, and this assertion has now been
# inverted twice -- worth stating why so it is not flipped back a third time.
#
#   round N-1: demanded 'ti,bq25710', a compatible that exists nowhere in the
#              kernel. It passed on a stale DTS while nothing bound.
#   round N:   demanded 'sbs,sbs-charger'. That one BOUND -- and reported
#              PRESENT=0 while the battery at 0x0b was answering at 100%.
#              One bit of register 0x13 provably wrong leaves no reason to
#              trust ONLINE from the same word. A BQ25710 uses TI's register
#              map; 0x13 is not SBS ChargerStatus there.
#
# A bound driver emitting confident nonsense is worse than an unclaimed
# address, because userspace acts on it. Same call as &pmk8350_adc_tm.
grep -q 'charger@9' /tmp/v-base.dts \
  && bad "a charger node is back at 0x09 -- sbs-charger reports garbage on this part" \
  || ok "0x09 left unclaimed (no driver fits a BQ25710 register map)"
grep -q 'ti,bq25710' /tmp/v-base.dts \
  && bad "DTB names ti,bq25710 -- that compatible does not exist in the kernel" \
  || ok "ti,bq25710 is absent"

# Each of these vanished silently once already. Assert them on the artifact.
if dt_node "$BDTB" /soc@0/pinctrl@f100000/sd-cd-state; then
    ok "sd_cd pin state present"
else
    bad "no sd_cd pin state at /soc@0/pinctrl@f100000/sd-cd-state -- card detect floats"
fi
# pinctrl-names alone was NOT enough, and asserting only that is how a second
# wrong fix shipped. sc7280.dtsi gives sdc2_clk/cmd/data a pin list and no
# config; pinctrl builds its map from the config, so those states produced zero
# maps and sdhci kept printing "no valid maps for state default" even with
# pinctrl-0 sitting in the DTB. A phandle resolving is not a state existing.
# r99: node_has was the same brace-depth scrape as node_status, with the same
# first-match-anywhere ambiguity. These are plain path+property questions.
dt_has "$BDTB" /soc@0/mmc@8804000 pinctrl-names "sdhc_2 has pinctrl-names"
for g in sdc2-clk-state sdc2-cmd-state sdc2-data-state; do
    dt_has "$BDTB" "/soc@0/pinctrl@f100000/$g" drive-strength \
        "$g carries pad config (without it the state makes no maps)"
done
dt_has "$BDTB" /soc@0/phy@88e4000 vdda-pll-supply "usb_2 hsphy has real supplies (it ran on dummy regulators)"
# This is the THIRD assertion in this file that had to be inverted because it
# demanded the exact thing a round of evidence removed. The pattern is now
# familiar enough to name: an assertion written at the moment a change lands
# encodes the hope, not the requirement, and it then blesses the old build and
# fails the corrected one.
#
#   console=ttyMSM0     demanded on all 8 entries -> live-locked the boot
#   ti,bq25710          demanded present          -> passed on a stale DTS
#   pm7325_die_temp     demanded present          -> here
#
# pm7325_die_temp and pm8350c_die_temp were proven to be aliases of
# pmk8350_die_temp: 30 samples, 24 distinct codes, a 272-LSB load transient,
# and byte-identical values on all three channels every single time. Assert
# their ABSENCE, and assert that the one real channel survived.
grep -q 'pm7325_die_temp\|pm8350c_die_temp' /tmp/v-base.dts \
  && bad "aliased die-temp channels are back -- they measure pmk8350, not their own PMIC" \
  || ok "aliased die-temp channels absent (SID mux does not switch)"
grep -q 'pmk8350_die_temp' /tmp/v-base.dts \
  && ok "pmk8350_die_temp kept (the channel actually being read)" \
  || bad "pmk8350_die_temp is gone -- no PMIC die temperature at all"

# The accelerometer, identified by WHO_AM_I rather than guessed.
dt_is "$BDTB" s "$AC_N" compatible "st,lis2ds12" "LIS2DS12 accelerometer node present (WHO_AM_I 0x43)"
grep -qE 'st,lis2d[wh]|st,lis3dh|st,lsm6' /tmp/v-base.dts \
  && bad "a GUESSED ST compatible is back -- WHO_AM_I said 0x43 = lis2ds12 and nothing else" \
  || ok "no guessed ST accelerometer compatibles"

# serial0 -> uart5 at 0x994000 is the debug UART. The SAME serial engine could be
# claimed as i2c@994000 (kodiak defines both); assert that one stays off.
[ "$(node_status 'i2c@994000')" = "disabled" ] \
  && ok "i2c@994000 disabled (serial engine belongs to uart5)" \
  || bad "i2c@994000 is not disabled -- it shares SE5 with the debug UART"

# RTC: restored after being lost in a rollback. uefi-rtc-info reads Windows'
# RTCInfo variable; it defers (harmlessly) if efivars is absent.
[ "$(node_status 'rtc@6100')" = "okay" ] && ok "pmk8350 rtc enabled" || bad "pmk8350 rtc is not enabled -- README 3.62.4 fix lost again"
dt_has "$BDTB" /soc@0/spmi@c440000/pmic@0/rtc@6100 qcom,uefi-rtc-info "rtc reads the Windows RTCInfo offset"

# l6c ceiling: 2950000 made the mmc core's 3.0 V vqmmc request fail (bit 18 came
# from our own l9c widening) and parked vqmmc at 2.704 V.
# r99: `grep -A3 'ldo6 {'` matched BOTH ldo6 nodes -- pm7325's (regulators-0)
# and pm8350c's (regulators-1) -- and then asked only whether 0x2de600 appeared
# in either window. It asserted "some ldo6 somewhere has this ceiling", not
# "l6c has it". l6c is the pm8350c one; the ldo7/ldo12 checks below already
# use regulators-1 for the same reason.
dt_is "$BDTB" i /soc@0/rsc@18200000/regulators-1/ldo6 regulator-max-microvolt "3008000" \
    "l6c ceiling 3008000 (vqmmc can reach 3.0 V)"
# ============ round 98: firmware-declared rails + the restored volume key ====
#
# Every assertion in this block traces to a named firmware table; the DTS
# comments carry the full quotes. In short:
#
#   \_SB.PEP0.TPXC   touchpad = LDO18_B 1.8 V + LDO7_C 3.3 V, and its TLMMGPIO
#                    payload is all zeros, i.e. NO enable pin
#   \_SB.PEP0.OPCC   ACC1     = LDO12_C 1.8 V, tagged "HLOS_DRV"/"REQUIRED"
#   \_SB.BTNS._DSD   declares a Consumer-page 0xE9 (Volume Increment) button
#   \_SB.GPU0 G0MD   the ONLY "PMICGPIO" in the whole DSDT, and it is the PWM
#                    pin -- the panel enable there is TLMMGPIO 0x60 = TLMM 96
#
# Checked against the BLOB, and by RESOLVING phandles rather than hardcoding
# them: phandle numbers shift whenever a node is added earlier in the tree, so
# a literal like <0x6b> would silently start matching the wrong regulator.
# r99: $BDTB is defined once, at the top, with the other blob paths. It used
# to be re-assigned here to the same value; two definitions of one path is
# how they eventually stop agreeing.
r98_get() { fdtget -t x "$BDTB" "$1" "$2" 2>/dev/null; }
R98_L7C=$(r98_get  /soc@0/rsc@18200000/regulators-1/ldo7  phandle)
R98_L18B=$(r98_get /soc@0/rsc@18200000/regulators-0/ldo18 phandle)
R98_L12C=$(r98_get /soc@0/rsc@18200000/regulators-1/ldo12 phandle)
# r101: R98_PM7325 and R98_VUPST are deleted. The five volume-up assertions in
# section 4 were their only consumers, and those assertions are gone too.
R98_TP=/soc@0/geniqup@9c0000/i2c@980000/touchpad@40
R98_AC=/soc@0/geniqup@9c0000/i2c@990000/accelerometer@1d

# --- 1. LDO12_C had to be DECLARED before it could be voted for.
[ -n "$R98_L12C" ] \
  && ok "ldo12 (LDO12_C) is declared on pm8350c" \
  || bad "ldo12 is gone -- the accelerometer's OPCC rail is undeclared again"
# 1800000..1980000 = 0x1b7740..0x1e34e0. A window, not a point: a min==max
# window can DRAG a rail (see the l9c comment in the DTS). The firmware's
# 1.8 V is inside this, so the kernel can never move it.
[ "$(fdtget -t i "$BDTB" /soc@0/rsc@18200000/regulators-1/ldo12 regulator-min-microvolt 2>/dev/null)" = "1800000" ] \
  && [ "$(fdtget -t i "$BDTB" /soc@0/rsc@18200000/regulators-1/ldo12 regulator-max-microvolt 2>/dev/null)" = "1980000" ] \
  && ok "ldo12 window 1800000-1980000 contains the firmware's 1.8 V" \
  || bad "ldo12 window changed -- a narrow window can drag a rail Linux cannot see the load on"

# --- 2. Touchpad rails. Before this the touchpad ran on rails nothing voted
#        for; ldo7_c in particular had ZERO consumers in regulator_summary.
[ -n "$R98_L7C" ] && [ "$(r98_get $R98_TP vdd-supply)" = "$R98_L7C" ] \
  && ok "touchpad vdd-supply = ldo7_c (TPXC: 0x00325AA0 = 3.3 V)" \
  || bad "touchpad vdd-supply is not ldo7_c -- TPXC names LDO7_C at 3.3 V"
[ -n "$R98_L18B" ] && [ "$(r98_get $R98_TP vddl-supply)" = "$R98_L18B" ] \
  && ok "touchpad vddl-supply = ldo18_b (TPXC: 0x001B7740 = 1.8 V)" \
  || bad "touchpad vddl-supply is not ldo18_b -- TPXC names LDO18_B at 1.8 V"
# TPXC's TLMMGPIO payload is { 0x33, 0,0,0,0,0 } -- all zeros, unlike the SAR
# entries' { 0x68, One, Zero, One, Zero, Zero }. The touchpad is rail-powered.
fdtget -t x "$BDTB" $R98_TP enable-gpios >/dev/null 2>&1 \
  && bad "touchpad grew an enable-gpios -- TPXC says it has no enable pin" \
  || ok "touchpad has no enable-gpios (TPXC declares none)"

# --- 3. Accelerometer rail. OPCC names exactly one rail for ACC1, so both of
#        st_sensors_core.c's supply names point at it.
[ -n "$R98_L12C" ] && [ "$(r98_get $R98_AC vdd-supply)" = "$R98_L12C" ] \
  && ok "accelerometer vdd-supply = ldo12_c (OPCC ACC1)" \
  || bad "accelerometer vdd-supply is not ldo12_c -- OPCC says LDO12_C, HLOS_DRV/REQUIRED"
[ -n "$R98_L12C" ] && [ "$(r98_get $R98_AC vddio-supply)" = "$R98_L12C" ] \
  && ok "accelerometer vddio-supply = ldo12_c (one rail, two supply names)" \
  || bad "accelerometer vddio-supply is not ldo12_c"

# --- 4. Volume up: THERE IS NO VOLUME BUTTON, so there is nothing to assert.
#        The five assertions that used to live here chased a pin on a button
#        this machine does not have. The user settled it: "볼륨업은 Fn+F8이야.
#        부정하지마. 그 외의 볼륨키는 없어" -- volume up is Fn+F8; there is no
#        other volume key. The node they guarded was a placeholder copied from
#        sc7280-idp.dts, and its pin (pm7325 gpio6) was INFERRED from an
#        electrical signature, never measured. Asserting the exact shape of an
#        inference is how an inference gets mistaken for a measurement, so the
#        assertions go with the node rather than being loosened.
#
#        Two positive checks REPLACE them: the node and its orphaned pinctrl
#        state must both stay absent from every shipped DTB. A deletion that is
#        not asserted is a deletion that comes back.
# AN ABSENCE CHECK NEEDS A POSITIVE CONTROL OR IT CANNOT FAIL.
# `fdtget ... || ok "it is absent"` reports success for EVERY reason fdtget
# can exit non-zero: an unmatched glob (bash leaves it unexpanded, so the loop
# runs once on a literal path containing *), a DTB that never got copied, a
# corrupt or non-DTB file, a renamed file, a typo in the node path, or fdtget
# missing from the image. Two of those were REPRODUCED before this control was
# added -- an unmatched glob and a text file named like a DTB both printed
# "no key-volume-up node ... deleted". That is the hole this file's own header
# names: a verifier that reports success when it cannot see anything is worse
# than no verifier.
#
# switch-lid is the control. It is the sibling that must SURVIVE in the same
# /gpio-keys node, so reading it proves the file parses, fdtget works and the
# node path is right. The `continue` is load-bearing: without it a failed
# control still lets the two bogus OKs print.
for r101d in "$M"/casper/sc7280-samsung-galaxybook3go*.dtb; do
    [ -f "$r101d" ] || { bad "DTB glob matched nothing: $r101d -- the checks below would have passed on it"; continue; }
    [ "$(fdtget -t i "$r101d" /gpio-keys/switch-lid linux,input-type 2>/dev/null)" = "5" ] \
      && ok "$(basename "$r101d"): parses and /gpio-keys is readable (switch-lid EV_SW) -- control for the two checks below" \
      || { bad "$(basename "$r101d"): cannot read /gpio-keys/switch-lid -- the absence checks below would prove nothing, skipping them"; continue; }
    fdtget -t i "$r101d" /gpio-keys/key-volume-up linux,code >/dev/null 2>&1       && bad "$(basename "$r101d"): key-volume-up is back -- Fn+F8 is volume up, there is no side button"       || ok "$(basename "$r101d"): no key-volume-up node (no side volume button exists)"
    fdtget -t s "$r101d" /soc@0/spmi@c440000/pmic@1/gpio@8800/key-vol-up-state pins >/dev/null 2>&1       && bad "$(basename "$r101d"): key-vol-up-state is back -- a pinctrl state wired to nothing"       || ok "$(basename "$r101d"): no key-vol-up-state (deleted with the button it served)"
done

# --- 5. Backlight enable: DISCONFIRMED, and must stay absent everywhere.
#        The DSDT contains exactly one PMICGPIO and it is the PWM pin
#        (pm8350c gpio8, func1). pm7325 gpio8 appears in no power sequence at
#        all. No shipped DTB may drive a backlight enable pin on a guess.
for r98d in "$M"/casper/sc7280-samsung-galaxybook3go*.dtb; do
    # r101: the same one-line guard as the loop above. This absence check
    # shipped in r98 with the same weakness -- an unmatched glob or an
    # unreadable DTB printed "backlight has no enable-gpios". Not a regression
    # of this round, but it is three lines from the fix and the fix is the
    # same line.
    [ -f "$r98d" ] || { bad "DTB glob matched nothing: $r98d -- the backlight check would have passed on it"; continue; }
    fdtget -t x "$r98d" /backlight enable-gpios >/dev/null 2>&1 \
      && bad "$(basename "$r98d"): backlight enable-gpios is back -- no PMIC GPIO in the DSDT is a panel enable" \
      || ok "$(basename "$r98d"): backlight has no enable-gpios"
done

dt_is "$BDTB" s "$ZAP_N" firmware-name "$FWDIR/qcdxkmsuc7280.mbn" "zap-shader firmware-name set"
# r99: grep -A9 'switch-lid' is a fixed window again, and it also matched the
# pinctrl state node of the same name before reaching the key node.
dt_is "$BDTB" i /gpio-keys/switch-lid linux,input-type "5" "lid switch is EV_SW on gpio35"

# These three were disabled and are now deliberately on. Assert the VALUE,
# not merely that the node exists -- a node can be present and off.
#
# node_status uses brace depth rather than a fixed grep window. A window is
# wrong in both directions: it misses a status further down a long node, and
# it can pick up a CHILD's status and report it as the parent's. That
# happened while preparing this round -- display-subsystem read as "enabled"
# when it is disabled -- so this does it properly.

check_on() {
    st=$(node_status "$1")
    if [ "$st" = "okay" ]; then
        ok "$2 enabled ($1)"
    else
        bad "$2 is \"${st:-unset}\" ($1), expected okay"
    fi
}
check_on "mmc@8804000"  "microSD reader"
# usb@8c00000: disabled since round 88 (no connector) -- asserted further down.
# Deliberately DISABLED now, not enabled. adc_tm5_get_dt_data() returns -EINVAL
# when the node has no channel children, and we do not know which AMUX_THM line
# each board thermistor sits on. A guessed channel does not fail loudly: it
# registers a zone that reports plausible, wrong temperatures.
st=$(node_status "adc-tm@3400")
[ "$st" = "disabled" ] && ok "PMIC ADC-TM stays disabled (channel map still unknown)" \
  || bad "adc-tm@3400 is \"${st:-unset}\" -- enabling it without channels probes -EINVAL"

# And the freeze still has to hold after all of that.
# Round 88: gpu and wifi are promoted into base; the display pipeline is not.
# r92: r91 lit the panel from Linux (README 3.95), so the whole display
# pipeline and the codec moved into the base tree. These four used to be
# asserted OFF here; asserting them ON is the regression guard now.
for n in display-subsystem@ae00000 edp@aea0000 phy@aec2a00 video-codec@aa00000; do
    [ "$(node_status $n)" = "okay" ] && ok "base: $n enabled (r92 promotion)" || bad "base: $n is '$(node_status $n)' -- r92 promoted it"
done
# r99: three scrapes in a row. `grep -A14 'panel {'` is a fixed window; the
# phy awk range ends at the FIRST `};` line, which is the first child node's
# close, not the node's own -- so a property moved below any child became
# invisible. Both are the range-overrun defect in the other direction.
dt_is  "$BDTB" s "$PANEL_N" compatible "edp-panel" "base: edp-panel node on the AUX bus"
dt_has "$BDTB" "$PANEL_N" enable-gpios "base: panel enable-gpios present (TLMM 96)"
dt_has "$BDTB" "$EDPPHY_N" vdda-phy-supply "base: eDP PHY has vdda-phy-supply"
dt_has "$BDTB" "$EDPPHY_N" vdda-pll-supply "base: eDP PHY has vdda-pll-supply"
[ "$(node_status gpu@3d00000)" = "okay" ] && ok "gpu enabled in base (render-only, 3.90)" || bad "gpu is '$(node_status gpu@3d00000)' in base"
[ "$(node_status wifi@17a10040)" = "okay" ] && ok "wifi enabled in base (3.87)" || bad "wifi is '$(node_status wifi@17a10040)' in base"
[ "$(node_status remoteproc@8a00000)" = "okay" ] && ok "WPSS remoteproc enabled in base" || bad "WPSS remoteproc is '$(node_status remoteproc@8a00000)' in base"
for n in remoteproc@3700000 remoteproc@a300000; do
    [ "$(node_status $n)" = "okay" ] && ok "$n (ADSP/CDSP) enabled in base (r89)" || bad "$n is '$(node_status $n)' in base"
done
[ "$(node_status remoteproc@4080000)" = "disabled" ] && ok "MPSS stays off in base -- test entry 3 only" || bad "MPSS is on in base"
# r99: one grep asked "anywhere in the tree", which cannot tell an APR child
# of the ADSP glink edge from the string turning up anywhere else, and folded
# two independent facts into a single ok/bad. Ask the edge for its children.
dt_is "$BDTB" s "$GLINK_N/apr" compatible "qcom,apr-v2" "base keeps kodiak's APR child on the ADSP glink edge"
if dt_node "$BDTB" "$GLINK_N/gpr"; then
    bad "base has a GPR child on the ADSP glink edge -- GPR belongs to the -audio test only"
else
    ok "base has no GPR child (GPR only in the -audio test)"
fi
[ "$(node_status usb@8c00000)" = "disabled" ] && ok "usb_2 disabled (no external connector, 3.86)" || bad "usb_2 is '$(node_status usb@8c00000)'"

else
    bad "no ramoops carveout at $RAMOOPS_N -- PSTORE_RAM has nowhere to write"
fi

echo "=========== 2. base features + variant DTBs ==========="
# WiFi now lives in base. Its carveout MUST be the one this unit's TZ accepts
# (README 3.56.2: 0x9ae00000 -> -22, 0x84800000 -> "wpss is now up").
# r99: the memory-region check here was the WORST anchor in the file --
# /^\t\t\};/, TWO tabs, i.e. tree depth 2 exactly. It is the same failure as
# the backlight one and it fails open the same way.
if dt_node "$BDTB" /reserved-memory/wpss@84800000; then
    ok "base: WPSS carveout at 0x84800000 (the address Samsung TZ accepts)"
else
    bad "base: no /reserved-memory/wpss@84800000 -- WiFi will fail with -22 setting up firmware"
fi
dt_has "$BDTB" /soc@0/remoteproc@8a00000 memory-region "base: remoteproc_wpss has its memory-region override"
dt_is  "$BDTB" s /soc@0/remoteproc@8a00000 firmware-name "$FWDIR/wpss.mbn" "base: names wpss.mbn"
dt_is  "$BDTB" s "$ZAP_N" firmware-name "$FWDIR/qcdxkmsuc7280.mbn" "base: zap firmware-name set"

for v in minimal audio2 modem modem-rtc modem-audio-rtc; do
    f="$M/casper/sc7280-samsung-galaxybook3go-$v.dtb"
    [ -s "$f" ] && ok "$v dtb present ($(stat -c%s "$f") bytes)" || bad "$v dtb MISSING"
    dtc -I dtb -O dts "$f" 2>/dev/null > /tmp/v-$v.dts
    # r99: this used to print "$v has drifted from base" for EVERY way the
    # grep could miss -- including an unreadable phandle, which is a checker
    # fault and says nothing whatever about $v. That sends the next person
    # after the DTB when the DTB is fine. The two outcomes are now separate
    # and each one names itself.
    if tlmm_v=$(tlmm_ph "$f"); then
        dt_is "$f" x "$KBD_N" interrupts-extended "${tlmm_v#0x} 83 8" \
            "$v carries the base keyboard irq (built from base, no drift)"
    else
        bad "$v: /soc@0/pinctrl@f100000 phandle is unreadable in this blob -- the drift check COULD NOT RUN. This is a checker/blob-parse fault, not a drift verdict."
    fi
done
n_old=$(ls "$M"/casper/*.dtb | grep -cE -- '-(wifi|bl|safe|gpu|venus|edp)\.dtb$')
[ "$n_old" = "0" ] && ok "no retired variant DTBs left in casper/" || bad "$n_old retired variant DTBs still shipped"
# r99: same scrape as node_status, parameterised by file. Same fix: resolve
# the name to a path and ask the blob the .dts was decompiled from.
nst() {
    _p=$(dt_path "$1") || { echo "CHECKER-PATH-UNKNOWN"; return; }
    dt_status "$(dtb_of "$2")" "$_p"
}
for n in gpu@3d00000 wifi@17a10040 remoteproc@8a00000; do
    [ "$(nst $n /tmp/v-minimal.dts)" = "disabled" ] && ok "-minimal: $n off" || bad "-minimal: $n is '$(nst $n /tmp/v-minimal.dts)'"
done
bst=$(dt_status "$MINDTB" /backlight)
[ "$bst" = "disabled" ] && ok "-minimal: backlight off" || bad "-minimal: backlight is '$bst', expected disabled"
for n in remoteproc@3700000 remoteproc@a300000; do
    [ "$(nst $n /tmp/v-minimal.dts)" = "disabled" ] && ok "-minimal: $n off" || bad "-minimal: $n is '$(nst $n /tmp/v-minimal.dts)'"
done
# Recovery has to undo the r92 promotions too, or it is no longer a recovery.
for n in display-subsystem@ae00000 edp@aea0000 phy@aec2a00 video-codec@aa00000; do
    [ "$(nst $n /tmp/v-minimal.dts)" = "disabled" ] && ok "-minimal: $n off" || bad "-minimal: $n is '$(nst $n /tmp/v-minimal.dts)' -- recovery must not drive the panel"
done
# r99: three tree-wide greps folded into one verdict, none of which said the
# services were under the ADSP glink edge at all. Ask the edge.
dt_is "$A2DTB" s "$GLINK_N/gpr"           compatible "qcom,gpr"   "-audio: GPR on the ADSP glink edge"
dt_is "$A2DTB" s "$GLINK_N/gpr/service@1" compatible "qcom,q6apm" "-audio: q6apm is GPR service 1"
dt_is "$A2DTB" s "$GLINK_N/gpr/service@2" compatible "qcom,q6prm" "-audio: q6prm is GPR service 2"
if dt_node "$A2DTB" "$GLINK_N/apr"; then
    bad "-audio: APR child still present on the ADSP glink edge"
else
    ok "-audio: APR child deleted"
fi
# r90 step 2a: the audiocc (qcm6490 compatible = SoundWire resets only, no
# PLL/GDSC -- the escape from the -110 lock), rx/tx/va macros and lpass_tlmm
# come up; lpass_cpu, the WSA macro, SoundWire, the codec and the card stay
# off until step 2b.
dt_is "$A2DTB" s /soc@0/clock-controller@3300000 compatible "qcom,qcm6490-lpassaudiocc" "-audio: audiocc uses the qcm6490 compatible"
for n in clock-controller@3300000 codec@3200000 codec@3220000 codec@3370000 pinctrl@33c0000; do
    st=$(nst $n /tmp/v-audio2.dts); [ "$st" = "okay" ] && ok "-audio: LPASS $n on (step 2a)" || bad "-audio: LPASS $n is '$st'"
done
# r94: the 2b-i variant is retired. It could never build a card: the VA
# microphone bias widgets live on the WCD9385, and 2b-i is by definition the
# configuration with that codec off, so its routes can never resolve. r93
# proved it -- the topology loaded and the card died on
# "Failed to add route VA MIC BIAS1 -> VA DMIC0".
# -audio2 (entry 2) = the full audio configuration: everything above plus SoundWire and the headset.
for n in soundwire@3210000 soundwire@3230000 audio-codec-1; do
    st=$(nst $n /tmp/v-audio2.dts); [ "$st" = "okay" ] && ok "-audio2: $n on (2b-ii)" || bad "-audio2: $n is '$st'"
done
[ "$(nst sound /tmp/v-audio2.dts)" = "okay" ] && ok "-audio2: sound card enabled" || bad "-audio2: sound card is '$(nst sound /tmp/v-audio2.dts)'"
grep -q 'WCD Playback' /tmp/v-audio2.dts && grep -q 'WCD Capture' /tmp/v-audio2.dts \
  && ok "-audio2: both WCD9385 links described" || bad "-audio2: WCD links missing"
if dt_node "$A2DTB" "$GLINK_N/gpr"; then
    ok "-audio2: built on top of 2b-i (GPR present)"
else
    bad "-audio2: no GPR node at $GLINK_N/gpr -- it did not include the 2b-i overlay"
fi

# --- r99 NEW: the r97 SoundWire port counts. ------------------------------
# These were completely unguarded: the one audio change that is actually
# proven could have regressed and nothing in this file would have noticed.
# Upstream sc7280 ships rx din 0 / dout 5 and tx din 3 / dout 0; r97 moved
# them to rx din 1 / dout 6 and tx din 4, and that difference is exactly what
# a silent revert would undo.
dt_is "$A2DTB" i /soc@0/soundwire@3210000 qcom,din-ports  "1" "-audio2: rx SoundWire din-ports (r97)"
dt_is "$A2DTB" i /soc@0/soundwire@3210000 qcom,dout-ports "6" "-audio2: rx SoundWire dout-ports (r97)"
dt_is "$A2DTB" i /soc@0/soundwire@3230000 qcom,din-ports  "4" "-audio2: tx SoundWire din-ports (r97)"
dt_is "$A2DTB" i /soc@0/soundwire@3230000 qcom,dout-ports "0" "-audio2: tx SoundWire dout-ports stays 0"
for n in clock-controller@3300000 codec@3200000 pinctrl@33c0000; do
    st=$(nst $n /tmp/v-base.dts)
    case "$st" in
        disabled|reserved) ok "base: LPASS $n stays '$st' (audio belongs to entry 2)" ;;
        *) bad "base: LPASS $n is '$st' -- audio belongs to entry 2" ;;
    esac
done
# The -edp and -venus variants are retired: both are in the base tree since
# r92, so entry 0 IS the eDP and codec test. They are asserted in section 1.
# r109: the r107/r108 rmtfs cells are retired too (R109-PLAN P1).
for f in "$M"/casper/sc7280-samsung-galaxybook3go-edp.dtb "$M"/casper/sc7280-samsung-galaxybook3go-venus.dtb          "$M"/casper/sc7280-samsung-galaxybook3go-audio.dtb \
         "$M"/casper/sc7280-samsung-galaxybook3go-modem-r107-p1.dtb "$M"/casper/sc7280-samsung-galaxybook3go-modem-r108-p1b.dtb "$M"/casper/sc7280-samsung-galaxybook3go-modem-r108-p1c.dtb; do
    [ -e "$f" ] && bad "retired variant still shipped: $(basename $f)" || ok "retired: $(basename $f) no longer built"
done
[ "$(nst remoteproc@4080000 /tmp/v-modem.dts)" = "okay" ] && ok "-modem: MPSS on" || bad "-modem: MPSS is '$(nst remoteproc@4080000 /tmp/v-modem.dts)'"
dt_is "$MODTB" s /soc@0/remoteproc@4080000 firmware-name "$FWDIR/qcmpss7280.mbn" "-modem: Samsung MPSS firmware named"

echo "=========== 3. GRUB ==========="
vg_sec3

# The pstore console ring is sized by the DT node, NOT by log_buf_len -- that
# is why shrinking the ring is safe for the blind entries' forced reboots.
# Assert the DT number directly so a future log_buf_len cut can neither be
# blamed for, nor hide, a shrunken ramoops.
dt_is "$BDTB" x "$RAMOOPS_N" console-size "100000" \
    "ramoops console-size is still 1 MiB, independent of log_buf_len"

echo "=========== 4. LIVE squashfs ==========="
mount -o ro "$M/casper/$LIVESQ" "$S" || { bad "cannot mount live squashfs"; }
if [ -f "$S/etc/os-release" ]; then
    ok "live squashfs mounted (sentinel /etc/os-release present)"

    [ -e "$S/etc/systemd/system/multi-user.target.wants/book3go-bdaddr.service" ] \
      && bad "stale multi-user wants-link for book3go-bdaddr" \
      || ok "no stale multi-user wants-link for book3go-bdaddr"
    [ -e "$S/etc/systemd/system/bluetooth.target.wants/book3go-bdaddr.service" ] \
      && ok "bdaddr wanted by bluetooth.target" || bad "bdaddr has no wants-link at all"

    # Budget must cover the script's own worst case -- 30 s hci0 wait + 45 s
    # setaddr timeout + 10 s readback = 85 s (book3go-bdaddr, r89) -- without
    # being so large that a hang hides in it (the old 180 s did).
    bt_to=$(grep -oE 'TimeoutStartSec=[0-9]+' "$S/etc/systemd/system/book3go-bdaddr.service" | grep -oE '[0-9]+')
    if [ -n "$bt_to" ] && [ "$bt_to" -ge 90 ] && [ "$bt_to" -le 120 ]; then
        ok "bdaddr budget ${bt_to}s covers its 85 s worst case without hiding a hang"
    else
        bad "bdaddr TimeoutStartSec is '${bt_to:-unset}'; want 90-120s (worst case 85 s)"
    fi
    grep -q 'TimeoutStartSec=2700' "$S/etc/systemd/system/book3go-blind.service" \
      && ok "blind collector has 2700s (60 s + collect + an 1800 s r108 long modem watch)" || bad "blind collector timeout not 2700s"
    grep -q 'udevadm settle' "$S/etc/systemd/system/book3go-protect-luns.service" \
      && ok "protect-luns waits for udev before reading labels" || bad "protect-luns has no settle"
    grep -q 'SMALL_DISK_KB' "$S/usr/local/sbin/book3go-protect-luns" \
      && ok "protect-luns has the size fallback rule" || bad "protect-luns missing size fallback"

    for m in multipathd rmtfs; do
        [ "$(readlink "$S/etc/systemd/system/$m.service" 2>/dev/null)" = "/dev/null" ] \
          && ok "$m masked" || bad "$m not masked"
    done

    [ -x "$S/usr/local/sbin/book3go-zram" ]       && ok "book3go-zram installed" || bad "book3go-zram missing"
    grep -q 'nmi_watchdog=panic' "$S/etc/default/grub.d/10-book3go.cfg" 2>/dev/null && ok "grub.d carries nmi_watchdog=panic into the installed system" || bad "grub.d lacks nmi_watchdog=panic"
    [ -x "$S/usr/local/sbin/book3go-pstore-save" ] && [ -e "$S/etc/systemd/system/sysinit.target.wants/book3go-pstore-save.service" ] \
      && ok "live: previous boot's crash record is saved to the stick automatically" || bad "live: book3go-pstore-save missing"
    grep -q '^Storage=none' "$S/etc/systemd/pstore.conf.d/book3go.conf" 2>/dev/null && ok "live pstore.conf keeps records in /sys/fs/pstore" || bad "live pstore drop-in missing"
    [ -x "$S/usr/local/sbin/book3go-entry-banner" ] && [ -e "$S/etc/systemd/system/sysinit.target.wants/book3go-entry-banner.service" ] \
      && ok "entry banner installed+enabled (the login prompt names the GRUB entry)" || bad "book3go-entry-banner missing"
    [ -x "$S/usr/local/sbin/book3go-wakeup-policy" ] && [ -e "$S/etc/systemd/system/multi-user.target.wants/book3go-wakeup-policy.service" ] \
      && ok "wakeup policy installed+enabled (s2idle survived 23 s with it, 2.5 s without)" || bad "book3go-wakeup-policy missing"

    # r90: the GPU userspace half. Without these the render node is unusable.
    for b in eglinfo vulkaninfo glmark2-es2-drm htop ifconfig; do
        [ -x "$S/usr/bin/$b" ] || [ -x "$S/usr/sbin/$b" ] \
          && ok "live: $b present" || bad "live: $b missing (fix_rootfs 9p did not run?)"
    done
    ls "$S"/usr/lib/aarch64-linux-gnu/dri/*_dri.so >/dev/null 2>&1 || ls "$S"/usr/lib/aarch64-linux-gnu/libgallium*.so* >/dev/null 2>&1 \
      && ok "live: Mesa gallium driver present" || bad "live: no Mesa gallium driver"
    ls "$S"/usr/share/vulkan/icd.d/freedreno_icd*.json >/dev/null 2>&1 \
      && [ -e "$S/usr/lib/aarch64-linux-gnu/libvulkan_freedreno.so" ] \
      && ok "live: turnip (Vulkan) ICD + driver present" || bad "live: no freedreno Vulkan driver"
    [ -x "$S/usr/local/sbin/book3go-efivars" ] && [ -e "$S/etc/systemd/system/sysinit.target.wants/book3go-efivars.service" ] \
      && ok "book3go-efivars unit installed+enabled" || bad "book3go-efivars unit missing"
    [ -e "$S/etc/systemd/system/multi-user.target.wants/book3go-zram.service" ]       && ok "zram unit enabled" || bad "zram unit not enabled"

    # The kernel config ships inside the rootfs; read the options back out of
    # it rather than trusting that the build picked them up.
    KCFG=$(ls "$S"/boot/config-* 2>/dev/null | head -1)
    if [ -n "$KCFG" ]; then
        for kv in PSTORE_RAM=y PSTORE_CONSOLE=y PSTORE_PMSG=y ATH11K_DEBUG=y ZRAM=m SQUASHFS_ZLIB=y DRM_SIMPLEDRM=y SYSFB_SIMPLEFB=y PHY_QCOM_QMP_UFS=y CHARGER_SBS=m IIO_ST_ACCEL_I2C_3AXIS=m; do
            grep -q "^CONFIG_${kv}\$" "$KCFG" && ok "kernel CONFIG_$kv" || bad "kernel CONFIG_$kv NOT set"
        done
        # r113 (user order): the squashfs decompressor set is EXACTLY
        # ZLIB+LZ4+LZO+XZ+ZSTD+XATTR, with FILE_CACHE and DECOMP_SINGLE as the
        # choice options. The images stay gzip this round (checked below).
        r113_sqcfg() {   # <config>
            local c="$1" o f=0 got
            [ -s "$c" ] || { echo "no config $c"; return 1; }
            for o in ZLIB LZ4 LZO XZ ZSTD XATTR FILE_CACHE DECOMP_SINGLE; do
                grep -qx "CONFIG_SQUASHFS_$o=y" "$c" || { echo "CONFIG_SQUASHFS_$o is not =y"; f=1; }
            done
            got=$(grep -E '^CONFIG_SQUASHFS_(ZLIB|LZ4|LZO|XZ|ZSTD|XATTR|FILE_CACHE|FILE_DIRECT|DECOMP_SINGLE|DECOMP_MULTI|DECOMP_MULTI_PERCPU|CHOICE_DECOMP_BY_MOUNT)=y' "$c" | LC_ALL=C sort | tr '\n' ' ')
            [ "$got" = "CONFIG_SQUASHFS_DECOMP_SINGLE=y CONFIG_SQUASHFS_FILE_CACHE=y CONFIG_SQUASHFS_LZ4=y CONFIG_SQUASHFS_LZO=y CONFIG_SQUASHFS_XATTR=y CONFIG_SQUASHFS_XZ=y CONFIG_SQUASHFS_ZLIB=y CONFIG_SQUASHFS_ZSTD=y " ] \
                || { echo "squashfs options are [$got], want exactly the r113 set"; f=1; }
            return $f
        }
        out=$(r113_sqcfg "$KCFG" 2>&1) && ok "squashfs decompressors are exactly the r113 set (ZLIB LZ4 LZO XZ ZSTD XATTR, FILE_CACHE, DECOMP_SINGLE)" \
            || bad "squashfs kernel options: $out"
        if [ -s /root/r113/config.r112 ]; then
            r113_sqcfg /root/r113/config.r112 >/dev/null 2>&1 && bad "FIXTURE DID NOT FAIL: r112 config (/root/r113/config.r112) passes the r113 squashfs set" \
                || ok "fixture fails as it must: the r112 config (ZLIB only)"
        else bad "no /root/r113/config.r112 -- the squashfs-set fixture did not run"; fi
        # r113: the images stay gzip (no compressor change in the same round),
        # so the kernel must be able to read gzip.
        grep -qx 'CONFIG_SQUASHFS_ZLIB=y' "$KCFG" && ok "kernel reads gzip squashfs (SQUASHFS_ZLIB=y)" || bad "kernel lacks SQUASHFS_ZLIB=y -- the gzip images will not mount"
        for sq in "$LIVESQ" "$INSTSQ"; do
            c=$(unsquashfs -s "$M/casper/$sq" 2>/dev/null | awk '/^Compression/ {print $2}')
            [ "$c" = gzip ] && ok "casper/$sq is gzip (r113 keeps gzip)" || bad "casper/$sq compression is '${c:-unreadable}', want gzip"
        done
    else
        bad "no /boot/config-* in the live rootfs"
    fi

    # zram.ko: find it rather than constructing a path. CONFIG_ZRAM=m is only
    # half the story -- the module has to have been installed into the rootfs.
    if find "$S/lib/modules" -name 'zram.ko*' 2>/dev/null | grep -q .; then
        ok "zram.ko installed in the rootfs"
    else
        bad "CONFIG_ZRAM=m but zram.ko is not in the rootfs"
    fi

    d=$(find "$S/usr/lib/firmware" -xtype l 2>/dev/null | wc -l)
    [ "$d" = "0" ] && ok "live: no dangling firmware symlinks (was 94)" || bad "live: $d dangling firmware symlinks"
    [ -e "$S/usr/lib/firmware/qca/hpnv21.bin" ] \
      && ok "live: qca/hpnv21.bin resolves again" || bad "live: qca/hpnv21.bin still missing"

    # The live rootfs carries its OWN apt repo at /var/lib/local-repo, wired up
    # by etc/apt/sources.list.d/local-kernel.list. Nothing in the pipeline
    # updated it on a kernel bump because nothing knew it was there, so it sat
    # full of debs for a kernel that no longer exists in the image.
    LR="$S/var/lib/local-repo"
    if [ ! -d "$LR" ]; then
        # r99: this `if` had no else, so the repo simply not being there was
        # SILENT -- and the whole reason this check exists is that the repo
        # sat three rounds out of date. Absence is not cleanliness.
        bad "live rootfs has no /var/lib/local-repo -- etc/apt/sources.list.d/local-kernel.list points at a directory that is not there"
    else
        lkv=$(ls "$S"/boot/vmlinuz-* 2>/dev/null | head -1 | sed "s|.*/vmlinuz-||")
        strays=$(ls -1 "$LR"/linux-image-*.deb "$LR"/linux-headers-*.deb 2>/dev/null                  | grep -v -- "$lkv" || true)
        if [ -z "$strays" ]; then
            ok "live /var/lib/local-repo holds only this kernel ($lkv)"
        else
            echo "$strays" | sed "s|.*/|      |"
            bad "live /var/lib/local-repo carries debs for another kernel"
        fi
    fi


    for f in qcom/a660_sqe.fw qcom/a660_gmu.bin ath11k/WCN6750/hw1.0/board-2.bin \
             qcom/sc7280/samsung/galaxybook3go/wpss.mbn; do
        [ -s "$S/usr/lib/firmware/$f" ] && ok "firmware $f" || bad "firmware $f missing"
    done
else
    bad "live squashfs did not mount -- every check above it is meaningless"
fi

echo "=========== 4b. r104: exactly ONE squashfs may reach the root overlay ==="
# THE SHIP BLOCKER OF r104, and the check that should have existed since the
# install source was introduced.
#
# casper globs <live-media-path>/*.squashfs alphabetically and PREPENDS each
# hit to rofslist (scripts/casper:650-651,670), so the last-sorted name becomes
# the FIRST lowerdir, which in overlayfs is the TOP lower layer. Two squashfs on
# the media therefore do not "both get mounted somewhere harmless": the one
# whose name sorts last SHADOWS the live root. Measured on the shipped media:
#     lowerdir=/ubuntu-server-galaxybook3go.squashfs:/filesystem.squashfs
# (results/0-120818/79-overlay-mounts.txt). The live session then ran on a dpkg
# database with 305 packages and no cloud-init, subiquity's version probe exited
# 1, and the installer died into "An error occurred. Press enter to start a
# shell".
#
# Every check in this file was green through that. None of them asked how many
# squashfs casper would mount.
#
# This block asks three separable questions, and each can fail on its own:
#   (1) after subtracting the names casper skips, is exactly ONE squashfs left,
#       and is it the live root?
#   (2) is the install source present, and is its name really in casper's skip
#       list AS SHIPPED -- read out of the initrd on the image, not out of a
#       source tree we could have edited without rebuilding?
#   (3) does the generated catalog point at that same file?
#
# It is deliberately an ENUMERATION with a subtraction, not "is there a file
# called filesystem.squashfs". The failure mode being caught is an EXTRA file,
# and a presence test cannot see one.
casper_mountables() {   # <dir> -> basenames casper would stack, one per line
    local d="$1" f b s skip seen=0
    [ -d "$d" ] || return 2
    for f in "$d"/*.squashfs; do
        [ -e "$f" ] || continue
        seen=1
        b=$(basename "$f")
        skip=0
        for s in $CASPER_SKIPS; do [ "$b" = "$s" ] && skip=1; done
        [ "$skip" = "1" ] || echo "$b"
    done
    [ "$seen" = "1" ] || return 3
    return 0
}

cm_out=$(casper_mountables "$M/casper"); cm_rc=$?
if [ "$cm_rc" = "2" ]; then
    bad "no $M/casper directory at all -- the squashfs count check examined nothing"
elif [ "$cm_rc" = "3" ]; then
    bad "$M/casper holds no *.squashfs -- the glob matched nothing, so this check proved nothing"
else
    cm_n=$(printf '%s\n' "$cm_out" | grep -c .)
    cm_list=$(printf '%s\n' "$cm_out" | tr '\n' ' ')
    if [ "$cm_n" != "1" ]; then
        bad "casper would stack $cm_n squashfs under / ($cm_list) -- whichever sorts last SHADOWS the live root"
    elif [ "$cm_out" != "$LIVESQ" ]; then
        bad "the one squashfs casper would stack is '$cm_out', not $LIVESQ"
    else
        ok "casper would stack exactly one squashfs under /: $LIVESQ"
    fi
fi

# (2a) the install source must still BE there. Renaming it out of casper's way
# and renaming it off the media look identical to check (1).
if [ -s "$M/casper/$INSTSQ" ]; then
    ok "install source casper/$INSTSQ present ($(stat -c %s "$M/casper/$INSTSQ") bytes)"
else
    bad "install source casper/$INSTSQ is missing or empty -- subiquity would have nothing to lay down"
fi

# (2b) the skip is an exact basename compare in casper. Prove OUR name is in
# the list that SHIPS. A source-tree grep would pass on a stale initrd.
if [ -f "$M/casper/initrd" ]; then
    if gzip -dc "$M/casper/initrd" 2>/dev/null | grep -qa "= \"$INSTSQ\" \]"; then
        ok "the SHIPPED initrd's casper skips \"$INSTSQ\" by exact basename"
    else
        bad "the SHIPPED initrd's casper does NOT skip \"$INSTSQ\" -- the rename buys nothing"
    fi
else
    bad "no casper/initrd on the image -- cannot say what the shipped casper skips"
fi

# (3) the catalog subiquity actually reads. It is GENERATED by
# build_install_source.sh, and subiquity resolves path: against dirname of the
# catalog (subiquity/models/source.py:124,167), so path: must be the basename
# we just proved is on the media. An `mv` done by hand in $ISO/casper would
# pass (1) and (2) and fail here -- which is the point.
CAT="$M/casper/install-sources.yaml"
if [ -f "$CAT" ]; then
    cat_path=$(sed -n 's/^[[:space:]]*path:[[:space:]]*//p' "$CAT" | head -1)
    if [ -z "$cat_path" ]; then
        bad "install-sources.yaml on the image has no path: line"
    elif [ "$cat_path" = "$INSTSQ" ]; then
        ok "install-sources.yaml path: $cat_path matches the shipped install source"
    else
        bad "install-sources.yaml path: '$cat_path' but the media carries '$INSTSQ' -- the INSTALL would fail"
    fi

    # --- r105: and its size:, which nothing has ever asserted ---------------
    # TWO QUANTITIES THAT ARE NOT THE SAME QUANTITY, COMPARED AS IF THEY WERE.
    # This is the THIRD instance of that pattern in three rounds: unequal watch
    # windows (README 3.107.3), lifetime count vs window delta (3.108.7), and
    # now compressed vs uncompressed size. R104-RESULTS flagged the catalog
    # advertising 1,246,433,280 for a 498,061,312-byte file as a "2.5x" lead.
    # IT IS NOT A DEFECT AND MUST NOT BE "FIXED": build_install_source.sh:102 is
    #     SIZE=$(du -sx --block-size=1 "$INST")
    # i.e. the UNCOMPRESSED tree, and uncompressed is the correct semantics --
    # subiquity uses this number to size the target filesystem, not to validate
    # a download. 2.5x is the gzip ratio. An assertion comparing size: against
    # the squashfs FILE size would encode the confusion and go red on a correct
    # build; so this asserts the SEMANTICS instead, and explicitly asserts that
    # the two are NOT equal.
    INSTDIR=${INSTDIR:-/root/install-rootfs26}
    cat_size=$(sed -n 's/^[[:space:]]*size:[[:space:]]*//p' "$CAT" | head -1 | tr -d '[:space:]')
    if [ -z "$cat_size" ]; then
        bad "#4b install-sources.yaml on the image has no size: line -- subiquity sizes the target filesystem from it"
    elif ! printf '%s' "$cat_size" | grep -qE '^[0-9]+$'; then
        bad "#4b install-sources.yaml size: '$cat_size' is not a plain integer"
    elif [ "$cat_size" -le 0 ] 2>/dev/null; then
        bad "#4b install-sources.yaml size: is $cat_size -- zero or negative"
    else
        ok "#4b install-sources.yaml size: is present and numeric ($cat_size)"
        sqfs_bytes=$(stat -c %s "$M/casper/$INSTSQ" 2>/dev/null)
        if [ -z "$sqfs_bytes" ]; then
            bad "#4b cannot stat $M/casper/$INSTSQ -- size: cannot be checked against anything"
        elif [ "$cat_size" = "$sqfs_bytes" ]; then
            bad "#4b size: EQUALS the squashfs file size ($cat_size). That is the COMPRESSED size; subiquity needs the UNCOMPRESSED tree size to size the target filesystem. Someone 'fixed' the 2.5x that R104-RESULTS flagged, and the 2.5x was the gzip ratio, not a bug."
        else
            ok "#4b size: ($cat_size) is not the squashfs file size ($sqfs_bytes) -- it is not the compressed number"
        fi
        if [ -d "$INSTDIR" ]; then
            du_bytes=$(du -sx --block-size=1 "$INSTDIR" 2>/dev/null | cut -f1)
            if [ -z "$du_bytes" ]; then
                bad "#4b du -sx on $INSTDIR produced nothing -- size: could not be checked against the tree it claims to measure"
            elif [ "$cat_size" = "$du_bytes" ]; then
                ok "#4b size: is exactly du -sx --block-size=1 $INSTDIR ($du_bytes) -- the quantity build_install_source.sh:102 computes"
            else
                bad "#4b size: is $cat_size but du -sx --block-size=1 $INSTDIR is $du_bytes. The catalog does not describe the tree that was packed. Do NOT edit this assertion to match; find out which of the two moved."
            fi
        else
            bad "#4b $INSTDIR is not a directory, so size: could not be checked against the tree it measures -- a check on a path that is not there proves nothing"
        fi
    fi
else
    bad "no casper/install-sources.yaml on the image"
fi

# --- 4b's own blind spot, closed -------------------------------------------
# Everything above reasons about casper's glob branch (scripts/casper:648-673).
# If `layerfs-path=` is ever on the kernel command line, casper takes the
# ${layers} branch at 603-645 instead, which builds its list from LAYERFS_PATH
# and never consults the ltsp/server skip list -- the rename would buy nothing
# and every check above would still be green. Nothing else in this file gates
# that. Read it out of the grub.cfg ON THE IMAGE, not the source tree.
vg_layerfs

# --- and the thing the shadowing actually broke ------------------------------
# subiquity asks the LIVE root's dpkg for cloud-init, and falls back to a parser
# that returns None when the version string is empty (subiquity/cloudinit.py:
# 72-81,88,106-114). It tries BOTH names, so both must be absent for "" -- and
# both WERE absent from the shadowing root. Assert against the live squashfs's
# own admindir, and prove the assertion can go red by running the identical
# query against the install squashfs, where the answer is legitimately 1.
# NOT one bad() per name: cloud_init_version() returns on the FIRST non-empty
# answer, so one of the two is enough for the model. Asserting both would be
# stricter than the code it models -- a check that can go red on an image that
# boots, which is how assertions get edited to pass.
CIOK=0
CIWHO=""
for cip in cloud-init cloud-init-base; do
    civ=$(dpkg-query --admindir="$S/var/lib/dpkg" -W -f='${Version}' "$cip" 2>/dev/null); circ=$?
    info "live root dpkg-query $cip -> exit $circ version '${civ:-}'"
    if [ "$circ" = "0" ] && [ -n "$civ" ]; then
        CIOK=1
        [ -n "$CIWHO" ] || CIWHO="$cip=$civ"
    fi
done
if [ "$CIOK" = "1" ]; then
    ok "live root dpkg answers a cloud-init version ($CIWHO) -- subiquity takes the --format=json path"
else
    bad "live root dpkg-query answers NEITHER cloud-init NOR cloud-init-base -- subiquity falls to the legacy parser and dies with TypeError (this is the r103 boot failure)"
fi
# NEGATIVE CONTROL. Same command, same flags, pointed at the install root. It
# must go red there, or the check above is not reading what it claims to read.
mkdir -p /mnt/vsqn
umount /mnt/vsqn 2>/dev/null
if mount -o ro "$M/casper/$INSTSQ" /mnt/vsqn 2>/dev/null; then
    ncv=$(dpkg-query --admindir=/mnt/vsqn/var/lib/dpkg -W -f='${Version}' cloud-init 2>/dev/null); ncrc=$?
    # r111: the GNOME install root knows cloud-init as "unknown ok not-installed"
    # (a Recommends seen by apt), so dpkg-query exits 0 with an EMPTY version.
    # No version is the control's real meaning: not installed there.
    if [ -z "$ncv" ]; then
        ok "control: the identical query on the INSTALL root exits $ncrc with no version, as it must"
    else
        bad "control: the install root answered cloud-init='$ncv' exit $ncrc -- the live-root check above distinguishes nothing"
    fi
    npk=$(grep -c '^Package: ' /mnt/vsqn/var/lib/dpkg/status 2>/dev/null)
    lpk=$(grep -c '^Package: ' "$S/var/lib/dpkg/status" 2>/dev/null)
    info "dpkg status package counts -- live $lpk, install $npk (they must differ; if they are equal the two mounts are the same blob)"
    if [ "$npk" != "$lpk" ]; then
        ok "the two roots are genuinely different databases"
    else
        bad "live and install dpkg databases have the same package count -- one of the two mounts is wrong"
    fi
    umount /mnt/vsqn 2>/dev/null
else
    bad "could not mount the install squashfs for the negative control -- the cloud-init check above is unfalsified"
fi

echo "=========== 5. INSTALLER squashfs (what lands on the disk) ==========="
mount -o ro "$M/casper/$INSTSQ" "$T" 2>/dev/null
if [ -f "$T/etc/os-release" ]; then
    ok "installer squashfs mounted (sentinel present)"

    # THE fix of this round: curtin installs the bootloader last, after the
    # partitions are already written. Missing packages meant a destroyed
    # Windows install and nothing bootable.
    R="$T/opt/local-repo"
    for p in grub-efi-arm64 grub-efi-arm64-signed shim-signed efibootmgr; do
        grep -q "^Package: $p\$" "$R/Packages" 2>/dev/null \
          && ok "offline repo has $p" || bad "offline repo MISSING $p -- install will fail after partitioning"
    done
    # Do NOT hardcode a kernel version here. This check named rc2 and then
    # reported "offline repo lost the board kernel" the moment the tree moved
    # to rc3 -- while the repo was in fact correct. Fifth time this round that
    # a check blamed a correct artifact. Ask whether A kernel is indexed, name
    # it, and then assert the thing that actually matters.
    kp=$(grep -E "^Package: linux-image-[0-9]" "$R/Packages" 2>/dev/null | head -1 | cut -d" " -f2)
    if [ -n "$kp" ]; then
        ok "offline repo has a board kernel: $kp"
        # It must be the SAME kernel the live session boots. Until this round
        # it was not: the repo carried a separate build with DRM_SIMPLEDRM and
        # SYSFB_SIMPLEFB unset, so a successful install booted to a black
        # screen. curtin apt-installs this package over the squashfs, so the
        # deb wins.
        lk=$(ls "$S"/boot/vmlinuz-* 2>/dev/null | head -1 | sed "s|.*/vmlinuz-||")
        if [ -n "$lk" ]; then
            case "$kp" in
                *"$lk") ok "installer kernel matches the live kernel ($lk)" ;;
                *) bad "installer kernel '"'"'$kp'"'"' != live kernel '"'"'$lk'"'"'" ;;
            esac
        fi
    else
        bad "offline repo indexes no board kernel at all"
    fi
    info "offline repo: $(ls -1 "$R"/*.deb 2>/dev/null | wc -l) debs, $(du -sh "$R" 2>/dev/null | cut -f1)"

    [ -e "$T/etc/systemd/system/multi-user.target.wants/book3go-bdaddr.service" ] \
      && bad "installer tree has the stale bdaddr wants-link" \
      || ok "installer tree has no stale bdaddr wants-link"
    di=$(find "$T/usr/lib/firmware" -xtype l 2>/dev/null | wc -l)
    [ "$di" = "0" ] && ok "installer: no dangling firmware symlinks" || bad "installer: $di dangling firmware symlinks"

    # The DTB ships as its own package named after the kernel release, so a
    # bump leaves the old /boot/dtb-<oldKREL> behind: dpkg does not consider it
    # "the same file" as the new one. The old package also declared a hard
    # Depends on the kernel package that was just removed, which breaks any
    # dependency check apt runs on the installed system.
    ndtb=$(ls -1 "$T"/boot/dtb-* 2>/dev/null | wc -l)
    ikv=$(ls "$T"/boot/vmlinuz-* 2>/dev/null | head -1 | sed "s|.*/vmlinuz-||")
    if [ "$ndtb" = "1" ] && [ -e "$T/boot/dtb-$ikv" ]; then
        ok "installer has exactly one DTB and it matches the kernel (dtb-$ikv)"
    else
        ls -1 "$T"/boot/dtb-* 2>/dev/null | sed "s|.*/|      |"
        bad "installer /boot has $ndtb DTB(s); expected exactly dtb-$ikv"
    fi

    # The DTB curtin installs is whatever the target tree carries. It was a
    # Sep-21 08:56 blob -- no sdhc_2, no accelerometer, no lid switch -- for two
    # whole rounds while the live DTB moved on. Compare CONTENT, not versions.
    tdtb=$(ls "$T"/boot/dtb-* 2>/dev/null | head -1)
    if [ -n "$tdtb" ] && cmp -s "$tdtb" "$M/casper/sc7280-samsung-galaxybook3go.dtb"; then
        ok "installer DTB is byte-identical to the live base DTB"
    else
        bad "installer /boot/dtb-* differs from the live DTB -- the installed system would boot an untested tree"
    fi

    # curtin carries only cmdline tokens after '---' into the installed grub.
    # Without this drop-in the installed system boots with no module_blacklist
    # =msm and reproduces the dispcc black screen on its first boot.
    gd="$T/etc/default/grub.d/10-book3go.cfg"
    if [ -f "$gd" ] && grep -q 'clk_ignore_unused' "$gd" && grep -q 'nmi_watchdog=panic' "$gd" \
       && ! grep -q 'module_blacklist=msm' "$gd" && ! grep -q 'initcall_blacklist' "$gd" && ! grep -q 'separate_gpu_kms' "$gd"; then
        ok "target carries 10-book3go.cfg and it matches entry 0 (dispcc probes, msm does KMS)"
    else
        bad "target grub.d drop-in missing or out of step with entry 0"
    fi

    [ -f "$T/etc/udev/rules.d/61-book3go-protect-luns.rules" ] \
      && ok "target has the udev LUN-protect rule (RO at the add event, no window)" \
      || bad "target lacks 61-book3go-protect-luns.rules"

    # Any Depends pointing at a kernel package that is not the installed one.
    dep=$(grep -E "^Depends: linux-image-[0-9]" "$T/var/lib/dpkg/status" 2>/dev/null           | grep -v -- "$ikv" || true)
    if [ -z "$dep" ]; then
        ok "no package depends on a missing kernel"
    else
        echo "$dep" | sed "s/^/      /"
        bad "a package still Depends on a kernel that is not installed"
    fi

    # bluetooth pairable/autoenable. This lived here, checking $T, but was
    # first written ~200 lines earlier in the file -- before $T is mounted.
    # An unmounted directory has no /etc/bluetooth/main.conf, so both checks
    # failed on an empty mount point regardless of what fix_rootfs.sh wrote.
    # Same class of bug as everything else in this file's history: assert
    # against the artifact, in the place where the artifact actually exists.
    if [ -f "$T/etc/bluetooth/main.conf" ]; then
        grep -qE '^Pairable[[:space:]]*=[[:space:]]*true' "$T/etc/bluetooth/main.conf" \
          && ok "bluetooth: Pairable=true in the target's main.conf" \
          || bad "bluetooth: Pairable is not set true in the target's main.conf"
        grep -qE '^AutoEnable[[:space:]]*=[[:space:]]*true' "$T/etc/bluetooth/main.conf" \
          && ok "bluetooth: AutoEnable=true in the target's main.conf" \
          || bad "bluetooth: AutoEnable is not set true in the target's main.conf"
    else
        bad "bluetooth: no main.conf in the target at all"
    fi

else
    bad "installer squashfs did not mount -- the installed system is unverified"
fi

echo "=========== 5b. things that shipped broken last round ==========="

# The autoinstall kernel pin. This one nearly destroyed an install: the pin
# still named the rc2 package after the rc3 bump, and curtin resolves it
# AFTER partitioning -- the worst possible moment to discover a typo. Nothing
# checked that the pinned name corresponds to a package that exists.
#
# Asserting the two against each other is the whole fix. A pin that names a
# package the repo does not carry is a build error, not an install-time
# surprise.
AI="$S/autoinstall.yaml"   # r114: the install tree no longer carries a (stale) copy; subiquity reads the live one
[ -f "$AI" ] || AI="$M/autoinstall.yaml"
if [ -f "$AI" ]; then
    pin=$(grep -E '^\s*package:\s*linux-image-' "$AI" | head -1 | sed 's/.*package:\s*//' | tr -d '\r')
    if [ -z "$pin" ]; then
        bad "autoinstall.yaml has no linux-image package pin"
    elif grep -q "^Package: ${pin}$" "$T/opt/local-repo/Packages" 2>/dev/null; then
        ok "autoinstall kernel pin '$pin' exists in the offline repo"
    else
        bad "autoinstall pins '$pin' but the offline repo has no such package"
    fi
else
    bad "autoinstall.yaml not found in the image"
fi

# The bootloader packages curtin needs AFTER it has already partitioned.
# $T is the TARGET squashfs -- the installed root -- which is the only copy
# that matters. autoinstall renders file:///opt/local-repo into the target and
# curtin runs apt in-target; a repo that exists only in the live session fails
# once the disk has already been rewritten.
for pkg in grub-efi-arm64 grub-efi-arm64-signed shim-signed grub-common efibootmgr; do
    if grep -q "^Package: ${pkg}$" "$T/opt/local-repo/Packages" 2>/dev/null; then
        ok "offline repo carries $pkg"
    else
        bad "offline repo is MISSING $pkg -- curtin would fail after partitioning"
    fi
done

# The diagnostic tools the post-boot checklist names. Last round the checklist
# said "run evtest" and "run lsusb" and neither binary was in the image, so the
# lid switch and the second USB port simply went unmeasured. A diagnostic image
# that cannot run its own diagnostics wastes a whole boot.
# grub2-common is NOT in the repo, and does not need to be: it is already
# installed in the target root, which is what satisfies grub-efi-arm64's
# dependency. A chroot dry-run of the exact package set curtin installs
# resolved cleanly -- 9 packages, no conflicts. Assert the precondition that
# makes that true, because if a future rebuild drops grub2-common from the
# target rootfs the repo has no copy to fall back on and the install dies
# after partitioning.
if grep -q "^Package: grub2-common$" "$T/var/lib/dpkg/status" 2>/dev/null; then
    ok "grub2-common preinstalled in the target (satisfies grub-efi-arm64)"
else
    bad "grub2-common is neither installed in the target nor in the repo"
fi

if grep -q "^Package: linux-dtb-galaxybook3go$" "$T/opt/local-repo/Packages" 2>/dev/null; then
    ok "offline repo carries linux-dtb-galaxybook3go (late-commands installs it by name)"
else
    bad "no linux-dtb-galaxybook3go -- the install would finish with no devicetree"
fi

for t in evtest lsusb v4l2-ctl efibootmgr efivar gpioinfo hciconfig bluetoothctl rfkill zramctl; do
    if [ -x "$S/usr/bin/$t" ] || [ -x "$S/usr/sbin/$t" ]; then
        ok "live tree has $t"
    else
        bad "live tree is missing $t -- the checklist asks the user to run it"
    fi
done

# sbs-charger. The DTS used to name "ti,bq25710", which exists nowhere in the
# kernel; the node instantiated and never bound, and an absent probe logs
# nothing. Check the module is actually present, not merely configured.
# The module stays BUILT (harmless, and it costs nothing to keep the option
# open), but with no DT node nothing instantiates it. What matters is that the
# battery driver is there.
if find "$S/usr/lib/modules" -name 'sbs-battery.ko*' 2>/dev/null | grep -q .; then
    ok "sbs-battery module present in the live tree"
else
    bad "sbs-battery.ko absent -- no battery reporting at all"
fi

echo

# Without this the diagnostic collector kills the machine it is diagnosing.
# collect.sh asks the user to tap POWER and close the LID so their interrupt
# counts can be compared; logind default policy answers with poweroff and
# suspend. The power tap did shut a run down, and the lid would have suspended
# into a state this port cannot resume from.
LC="$S/etc/systemd/logind.conf.d/10-book3go-no-button-actions.conf"
if [ -f "$LC" ]; then
    miss=""
    for k in HandlePowerKey HandleLidSwitch HandleSuspendKey HandleLidSwitchExternalPower; do
        grep -q "^${k}=ignore$" "$LC" || miss="$miss $k"
    done
    [ -z "$miss" ] && ok "logind ignores power key and lid (collector cannot kill its own run)" \
      || bad "logind drop-in is missing:$miss"
else
    bad "no logind drop-in -- pressing power during collect.sh will power the machine off"
fi

echo "=========== 5c. what the audit caught that nothing checked ==========="
# Round 92: an independent audit of a finished image found three rots that
# every one of the 234 checks above walked straight past, because a checker
# only looks where it was told to. These are the assertions that would have
# caught them.

# (a) The live stick's own offline apt repo. It sat at round 89 for three
# rounds: DTB package 1.3 and a kernel deb with the SAME release string and
# the SAME package version as the shipped one but a different build. One
# apt operation on the live system reverted the devicetree and the accel fix
# with no version change to make it visible.
BASE_DTB_SHA=$(sha256sum "$M/casper/sc7280-samsung-galaxybook3go.dtb" | cut -d" " -f1)
for pair in "live:$S/var/lib/local-repo" "installer:$T/opt/local-repo"; do
    which=${pair%%:*}; repo=${pair#*:}
    if [ ! -d "$repo" ]; then bad "$which apt repo missing at ${repo#*/mnt/*/}"; continue; fi
    n=$(ls -1 "$repo"/linux-dtb-galaxybook3go_*.deb 2>/dev/null | wc -l)
    [ "$n" = "1" ] && ok "$which repo ships exactly one DTB deb" || bad "$which repo ships $n DTB debs"
    for d in "$repo"/linux-dtb-galaxybook3go_*.deb; do
        [ -e "$d" ] || continue
        t=$(mktemp -d); dpkg-deb -x "$d" "$t" 2>/dev/null
        sha=$(sha256sum "$t"/boot/dtb-* 2>/dev/null | cut -d" " -f1)
        if [ "$sha" = "$BASE_DTB_SHA" ]; then
            ok "$which repo: $(basename "$d") carries the DTB that actually boots"
        else
            bad "$which repo: $(basename "$d") carries a DIFFERENT DTB than casper/ -- apt would revert the tree"
        fi
        rm -rf "$t"
    done
    # The kernel deb must be the build that shipped. Same release string is
    # not the same build: compare the module count and one module's hash.
    kd=$(ls -1 "$repo"/linux-image-*.deb 2>/dev/null | head -1)
    if [ -n "$kd" ]; then
        t=$(mktemp -d); dpkg-deb -x "$kd" "$t" 2>/dev/null
        a=$(find "$t" -name "*.ko" | wc -l)
        # r111: updates/ holds out-of-tree modules (hid-book3go-kbd, s2mm006) that no
        # linux-image deb carries; compare the deb against the kernel's own tree only.
        b=$(find "$S/usr/lib/modules" -name "*.ko" -not -path "*/updates/*" 2>/dev/null | wc -l)
        [ "$a" = "$b" ] && ok "$which repo kernel deb has the shipped module count ($a)" \
                        || bad "$which repo kernel deb has $a modules, the stick ships $b -- different build under the same version"
        ha=$(find "$t" -name st_accel.ko -exec sha256sum {} \; 2>/dev/null | cut -d" " -f1)
        hb=$(find "$S/usr/lib/modules" -name st_accel.ko -exec sha256sum {} \; 2>/dev/null | cut -d" " -f1)
        if [ -n "$ha" ] && [ "$ha" = "$hb" ]; then
            ok "$which repo kernel deb carries the r92 accel fix (st_accel.ko matches)"
        else
            bad "$which repo kernel deb st_accel.ko differs from the shipped one"
        fi
        rm -rf "$t"
    fi
    # apt's cached index for a repo that has since changed is a lie of its own.
    stale=$(ls "${repo%%/var/lib/local-repo}"/var/lib/apt/lists/*local-repo* 2>/dev/null | wc -l)
    [ "$stale" = "0" ] && ok "$which tree has no cached index for the local repo" \
                       || info "$which tree caches a local-repo index (apt update will refresh it)"
done

vg_banner

# (c) modules/<rel>/build pointing into the build host. A missing link fails
# honestly; a dangling one sends DKMS somewhere that does not exist.
dang=""
for R in "$S" "$T"; do
    for l in "$R"/usr/lib/modules/*/build "$R"/usr/lib/modules/*/source; do
        [ -L "$l" ] || continue
        case "$(readlink "$l")" in /root/*) dang="$dang $(readlink "$l")" ;; esac
    done
done
[ -z "$dang" ] && ok "no modules build/source symlink points into the build host" \
              || bad "dangling module symlink(s) into the container:$dang"

# (d) Retired tools do not get removed by being deleted from a source list.
# r93: the standing rule is that a separate hand-run script exists only when
# a human's physical action IS the measurement. Everything else became a
# collector section, and a retired script must not linger on the stick telling
# the user to run something that no longer means anything.
for f in test-venus.sh test-edp.sh test-gpu-render.sh test-ufs-speed.sh \
         test-accel.sh test-accel-scale.sh test-video.sh; do
    [ -e "$M/$f" ] && bad "retired tool still at the FAT root: $f" || ok "retired tool $f is gone"
done

echo "=========== 5d. round-93 fixes, read back out of the image ==========="

# (a) The AudioReach topology binary. Without it the sound card cannot exist,
# whatever the devicetree says: the DSP graph lives in that file. r92 died on
# "Direct firmware load ... failed with error -2".
for pair in "live:$S" "installer:$T"; do
    which=${pair%%:*}; root=${pair#*:}
    f="$root/lib/firmware/qcom/qcs6490/SC7280-GalaxyBook3Go-tplg.bin"
    if [ -s "$f" ]; then
        if [ "$(head -c4 "$f")" = "CoSA" ]; then
            ok "$which tree: audio topology present, $(stat -c%s "$f") bytes, ASoC signature"
        else
            bad "$which tree: audio topology has no ASoC signature"
        fi
    else
        bad "$which tree: no audio topology at qcom/qcs6490/SC7280-GalaxyBook3Go-tplg.bin"
    fi
done

# (b) The subiquity netlink guards. This is what made the installer crash-loop
# on two boots out of five, with no error report to read.
NLF="$S/snap/subiquity/current/lib/python3.12/site-packages/probert/nl80211.py"
NETF="$S/snap/subiquity/current/lib/python3.12/site-packages/subiquitycore/controllers/network.py"
if grep -q "NetlinkDumpInterrupted" "$NLF" 2>/dev/null; then
    ok "subiquity: nl80211 scan dump tolerates an interrupted dump"
    awk '/def dump_scan_results/{f=1} f&&/NL80211_CMD_GET_SCAN/{g=1} f&&/NetlinkDumpInterrupted/{if(g) print "in_scan"; exit}' "$NLF" \
      | grep -q in_scan && ok "subiquity: the guard is inside dump_scan_results" \
      || bad "subiquity: the guard is not in the GET_SCAN path"
else
    bad "subiquity: nl80211.py has no interrupted-dump guard -- the installer will loop again"
fi
grep -q "netlink observer failed" "$NETF" 2>/dev/null \
  && ok "subiquity: a netlink observer exception can no longer end the install" \
  || bad "subiquity: _data_ready still lets observer exceptions escape"

# (c) Stable v4l2 names. The decoder was video0, video1 and video2 on different
# boots of the same image; uvcvideo and qcom_iris race at module load.
for pair in "live:$S" "installer:$T"; do
    which=${pair%%:*}; root=${pair#*:}
    r="$root/etc/udev/rules.d/70-book3go-v4l2.rules"
    if [ -s "$r" ] && grep -q "video-decoder" "$r" && grep -q "webcam" "$r"; then
        ok "$which tree: v4l2 symlink rules present"
    else
        bad "$which tree: no v4l2 symlink rules"
    fi
done

# (d) The blind unit must put the results stick down cleanly. r92 left it dirty
# on three reboots out of five.
U="$S/etc/systemd/system/book3go-blind.service"
SAFE_REBOOT="$S/usr/local/sbin/book3go-safe-reboot"
if grep -q '^ExecStopPost=/usr/local/sbin/book3go-safe-reboot$' "$U" 2>/dev/null \
   && [ -x "$SAFE_REBOOT" ] \
   && grep -qF '/usr/local/sbin/book3go-arm-bootnext' "$SAFE_REBOOT" \
   && grep -q 'refusing reboot' "$SAFE_REBOOT" \
   && awk '/mount -o remount,ro \/cdrom/ { ro=NR } /^if ! \/usr\/local\/sbin\/book3go-arm-bootnext/ { arm=NR } /\/sbin\/reboot -f/ { reboot=NR } END { exit !(ro && arm > ro && reboot > arm) }' "$SAFE_REBOOT" \
   && grep -q '^sync$' "$SAFE_REBOOT" \
   && grep -q 'mount -o remount,ro /cdrom' "$SAFE_REBOOT" \
   && grep -q '/proc/mounts' "$SAFE_REBOOT" \
   && grep -q '/sbin/reboot -f' "$SAFE_REBOOT"; then
    ok "blind unit calls the verified sync/remount-ro/reboot helper"
else
    bad "blind unit lacks the final USB BootNext guard or sync/remount-ro/reboot sequence"
fi

# (e) Collector repairs.
C="$M/collect.sh"
grep -q "msm_dpu" "$C" && ok "collector: the GPU check knows about msm_dpu" \
  || bad "collector: the GPU check still whitelists only the old driver names"
grep -q "state=activating" "$C" && ok "collector: failed-unit check sees restart loops" \
  || bad "collector: failed-unit check still cannot go red on a crash loop"
for sec in 53b-edp 53c-gpu-render 15b-ufs-speed 96b-video-decode; do
    grep -q "$sec" "$C" && ok "collector has section $sec (was a hand script)" \
      || bad "collector is missing section $sec"
done

# (f) IPA is handed to the modem, not loaded by us.
# r93 asserted that modem-init must be present here. r94 proved the opposite:
# the base tree already sets qcom,gsi-loader, and ipa_firmware_loader() treats
# the boolean and the string together as a contradiction, so the driver fails
# -EINVAL in silence. Section 5e carries the assertions that are true now.
# r99: was a tree-wide grep for one filename, so ANY other AP-side firmware
# string on the IPA node would have passed. The requirement is that the IPA
# node carries no firmware-name at all.
dt_hasnt "$MODTB" "$IPA_N" firmware-name \
    "-modem: no AP-side IPA firmware-name" \
    "-modem: the IPA node has a firmware-name -- an AP-side load goes into IPA SRAM and cannot pass the AP path"

# r109: BOTH modem DTBs (entry 3 -modem, entry 6 -modem-audio) carry one
# rmtfs carveout at the firmware-reserved address, with no VMID assignment.
P1_RMTFS=/reserved-memory/rmtfs@a0800000
for P1MODTB in "$MODTB" "$MAUDTB"; do
  if [ -f "$P1MODTB" ]; then
    lb=$(basename "$P1MODTB")
    dt_is "$P1MODTB" s "$P1_RMTFS" compatible "qcom,rmtfs-mem" "$lb: rmtfs compatible node present"
    dt_is "$P1MODTB" x "$P1_RMTFS" reg "0 a0800000 0 300000" "$lb: rmtfs reserved address and size"
    dt_hasnt "$P1MODTB" "$P1_RMTFS" qcom,vmid \
        "$lb: no qcom,vmid property" \
        "$lb: qcom,vmid unexpectedly present"
    pn=$(fdtget -l "$P1MODTB" /reserved-memory 2>/dev/null | grep -c '^rmtfs@')
    [ "$pn" = "1" ] && ok "$lb: exactly one rmtfs carveout" || bad "$lb has $pn rmtfs carveouts"
  else
    bad "r109 modem DTB is missing from the image: $P1MODTB"
  fi
done

# (g) One WPSS carveout, not two.
n=$(fdtget -l "$BDTB" /reserved-memory 2>/dev/null | grep -c '^wpss@')
[ "$n" = "1" ] && ok "base: exactly one WPSS carveout under /reserved-memory (25 MiB recovered)" \
  || bad "base: $n wpss@ nodes under /reserved-memory -- kodiak's dead one is back"

echo "=========== 5e. round-94 fixes, read back out of the image ==========="

# (a) panic=20 must reach the KERNEL, not init. casper gives everything after
# --- to init, so r93's attended entry was set to panic on a lockup and then
# had no reboot timer -- it would have sat dead for ever.
vg_panic20
grep -q "panic=20" "$T/etc/default/grub.d/10-book3go.cfg"   && ok "the installed system also reboots after a panic"   || bad "the grub.d drop-in has no panic=20"

# (b) The udev rules must match vdev->name. r93 matched the QUERYCAP card
# string, which udev never sees, so no symlink was ever created.
for pair in "live:$S" "installer:$T"; do
    which=${pair%%:*}; root=${pair#*:}
    r="$root/etc/udev/rules.d/70-book3go-v4l2.rules"
    if grep -q "qcom-iris-decoder" "$r" 2>/dev/null; then
        ok "$which tree: v4l2 rules match the sysfs device name"
    else
        bad "$which tree: v4l2 rules still match the QUERYCAP card string"
    fi
done

# (c) IPA must not carry both loader descriptions. ipa_firmware_loader()
# returns IPA_LOADER_INVALID for the pair and the driver fails -EINVAL in
# silence, which is what r93 shipped.
dt_hasnt "$MODTB" "$IPA_N" modem-init \
    "-modem: no modem-init" \
    "-modem: modem-init is back on the IPA node, and it collides with qcom,gsi-loader"
dt_is "$MODTB" s "$IPA_N" qcom,gsi-loader "modem" "-modem: the loader property says modem"

# (d) The collector must cover what r93 could not answer.
C="$M/collect.sh"
for sec in 96c-codec-after-decode 33b-qrtr-announce; do
    grep -q "$sec" "$C" && ok "collector has section $sec" || bad "collector is missing $sec"
done
grep -q "no user session on this boot" "$C"   && ok "collector says so when there is no user session to check"   || bad "the user-unit probe can still print nothing and look clean"
grep -q "qcs6490" "$C"   && ok "collector lists the firmware directory holding the audio topology"   || bad "collector still cannot see the audio topology"

# (e) r99: this demanded the literal string "VERDICT: SILENCE".
#
# That string encoded a premise RETRACTED today. A full capture ring lap
# arrives in ~1.4 ms, which is impossible for 0.52 s of audio, so the silence
# proves nothing whatever about the microphones -- the buffer is probably
# never written by the DSP at all. The assertion therefore BLOCKED ITS OWN
# FIX: any rewrite that stopped emitting that verdict would have been
# reported here as a regression.
#
# Every defect this round's audit found is a check bound to the FORM OF AN
# ANSWER rather than to the thing being measured. So assert the INSTRUMENT:
# that the test invokes rec.py, and that rec.py is on the stick and still
# carries the elapsed-time / real-time-ratio measurement that is what made
# the old premise untenable. What the measurement SAYS is for a boot to
# decide, not for this file.
#
# The negative half is kept deliberately: the retracted verdict must not come
# back, because it would be believed.
A="$M/test-audio.sh"
if [ -s "$A" ]; then
    grep -q 'rec\.py' "$A" \
      && ok "the audio test invokes rec.py (the instrument, not a verdict string)" \
      || bad "test-audio.sh does not invoke rec.py -- it cannot measure delivery timing, only enumerate devices"
    grep -q "VERDICT: SILENCE" "$A" \
      && bad "test-audio.sh declares SILENCE a verdict again -- that rests on a premise retracted in r99 (a full ring lap arrives in ~1.4 ms, so silence says nothing about the microphones)" \
      || ok "test-audio.sh no longer declares SILENCE a verdict"
else
    bad "test-audio.sh is not on the stick at all"
fi
RECPY="$M/rec.py"
if [ -s "$RECPY" ]; then
    grep -q "of actual read time" "$RECPY" \
      && ok "rec.py reports elapsed read time" \
      || bad "rec.py no longer reports elapsed read time -- that measurement IS the instrument"
    grep -q "x real time" "$RECPY" \
      && ok "rec.py reports a real-time ratio (the measurement that retracted the silence premise)" \
      || bad "rec.py no longer computes a real-time ratio"
else
    bad "rec.py is not on the stick -- the build's copy loop is [ -f \"\$PORT/\$f\" ] && cp, so a listed-but-absent file is skipped silently with exit 0"
fi

# (e2) r104: THE ROUND'S AUDIO PAYLOAD NEEDS ITS OWN FINGERPRINT.
#
# r100's lesson again: section 6's md5 proves image == /root/port, not that the
# sampler is in either. Revert the eight added clocks or delete the whole
# source-side block and every other check in this file still passes -- 4b and 6b
# are about other files, and the rec.py assertions above are about rec.py. These
# three match CODE and OUTPUT strings, not prose, for the same reason the 96d
# TS_PRE grep had to be changed from a token to an expression.
A="$M/test-audio.sh"
if [ -f "$A" ]; then
    grep -qaF 'LPASS_CLK_ID_QAIF_IF0_IBIT' "$A"       && ok "sampler whitelist still carries r104's widened LPASS audio-if clocks"       || bad "sampler whitelist has lost the r104 audio-if clocks -- it is back to the six macro-core MCLKs that proved only that the macros are powered"
    grep -qaF '01c-source-side-during-capture' "$A"       && ok "test-audio.sh still writes the source-side snapshot file"       || bad "test-audio.sh no longer writes 01c-source-side-during-capture.txt -- the ADC/SoundWire/TX state during the capture is uninstrumented again"
    grep -qaF 'MEASURED t=' "$A"       && ok "source-side snapshots still carry their measured offset (the header cannot lie about when it ran)"       || bad "source-side snapshot headers no longer print a measured offset -- a sample that drifted out of the capture window would be labelled DURING with no way to tell"
else
    bad "test-audio.sh is not on the stick -- none of the r104 audio instrumentation can be asserted"
fi

# (f) The suspend test must settle the codec question in one boot.
# r99: note that rebind_codec here unbinds/rebinds the IRIS VIDEO codec, not
# the audio codec -- it does not touch the ADSP. Note also the shape of what
# went wrong with this check: both strings below are present in the STALE
# 04:50 copy that shipped for rounds, so it passed on a file no pipeline step
# could update. A content assertion on a file whose provenance is unverified
# is worth nothing; section 6 now proves the provenance first.
U="$M/test-suspend.sh"
grep -q "rebind_codec" "$U" && grep -q "rtcwake" "$U"   && ok "the suspend test rebinds the codec between attempts and arms the clock"   || bad "the suspend test cannot separate the codec from the rest"

echo "=========== 5f. the install blocker: /cdrom must not be an apt source ==========="
# subiquity's server/apt.py, configure_for_install(), writes
#     deb [check-date=no] file:///cdrom <codename> main restricted
# into the install overlay's sources.list and then runs apt-get update --
# UNLESS the install tree already carries etc/apt/sources.list.d/cdrom.sources
# (its "new_style_iso" test is a bare .exists()). Our media is a casper live
# tree with no dists/ and no pool/, so that update exits 100 and the install
# dies at "configuring apt", before curtin ever partitions.
#
# Measured on the live machine with apt 3.2.0, same options subiquity uses:
#   Enabled: no  -> exit 0
#   Enabled: yes -> Err file:/cdrom resolute Release ... exit 100
#
# fix_rootfs.sh section 11 ships a DISABLED cdrom.sources so the line is never
# written and the file itself never fetches anything.
CS="$T/etc/apt/sources.list.d/cdrom.sources"
if [ -f "$CS" ]; then
    ok "installer tree carries etc/apt/sources.list.d/cdrom.sources"
    if grep -qiE "^[[:space:]]*Enabled:[[:space:]]*(no|false)[[:space:]]*$" "$CS"; then
        ok "cdrom.sources is disabled -- apt will not try to fetch file:///cdrom"
    else
        bad "cdrom.sources is not disabled -- apt-get update will hit file:///cdrom and exit 100"
    fi
    # Enabled: applies per stanza. A second stanza would not be covered by the
    # single "Enabled: no" above, so there must be exactly one.
    # r99: this was `... || echo 0`. grep -c PRINTS 0 and then EXITS 1 when
    # there is no match, so the fallback appended a second 0 and st became
    # the two-line string "0 0" -- which then reported "declares 0 0 stanzas".
    # A check whose failure message is malformed sends the reader nowhere.
    st=$(grep -ciE "^[[:space:]]*Types:" "$CS" 2>/dev/null)
    st=${st:-0}
    [ "$st" = "1" ] \
      && ok "cdrom.sources declares exactly one stanza" \
      || bad "cdrom.sources declares $st stanzas -- 'Enabled: no' only covers the first"
else
    bad "installer tree has NO cdrom.sources -- subiquity will register file:///cdrom and the install dies at 'configuring apt' (exit 100)"
fi

# Nothing ELSE in the install tree may point apt at the stick either. The
# disabled file above is the only permitted mention.
other=$(grep -rlsiE "file:/+cdrom" "$T/etc/apt/sources.list" "$T/etc/apt/sources.list.d" 2>/dev/null \
        | grep -v "/cdrom\.sources$" || true)
if [ -z "$other" ]; then
    ok "no other apt source in the installer tree mentions /cdrom"
else
    echo "$other" | sed 's|^|      |'
    bad "something other than the disabled cdrom.sources points apt at /cdrom"
fi

# The premise. If the media ever grows a real pool this section is the wrong
# answer and cdrom.sources should be enabled instead.
if [ -d "$M/dists" ] || [ -d "$M/pool" ]; then
    info "media now has dists/ or pool/ -- revisit fix_rootfs.sh section 11"
else
    ok "media has no dists/ or pool/ (registering /cdrom as a repo would still fail)"
fi

# The source that DOES have to keep working. curtin's late-command
# `apt-get install -y linux-dtb-galaxybook3go` resolves against this one, and
# a tidy-up of sources.list.d could take it away without anything noticing.
if grep -qs "local-repo" "$T/etc/apt/sources.list.d/local-kernel.sources"; then
    ok "installer tree still points apt at the offline repo (late-commands needs it)"
else
    bad "installer tree lost its file:///opt/local-repo apt source -- late-commands will fail"
fi

# autoinstall.yaml must not put the cdrom back, and must not go back to
# rendering the distro template against a flat repo (the 'primary:' stanza
# that used to abort the install at "Configuring apt" -- see its own comment).
AY="$S/autoinstall.yaml"   # r114: live copy (install-tree copy removed)
if [ -f "$AY" ]; then
    grep -qiE "cdrom" "$AY" \
      && bad "autoinstall.yaml mentions cdrom -- it must not register the stick" \
      || ok "autoinstall.yaml does not register the stick as a repo"
    grep -qE "^[[:space:]]*preserve_sources_list:[[:space:]]*true" "$AY" \
      && ok "autoinstall.yaml keeps preserve_sources_list: true" \
      || bad "autoinstall.yaml no longer sets preserve_sources_list: true"
    grep -qE "^[[:space:]]*primary:" "$AY" \
      && bad "autoinstall.yaml has a 'primary:' stanza again -- curtin will render dists/ against a flat repo and abort" \
      || ok "autoinstall.yaml has no 'primary:' stanza"
else
    bad "installer tree has no /autoinstall.yaml"
fi

echo "=========== 6. FAT root tools ==========="
# r99: this loop was EXISTENCE ONLY -- `[ -s "$M/$f" ] && ok || bad` over 12
# names. Existence proves a copy happened ONCE, not that it happened THIS
# time, and that is exactly how a stale test-suspend.sh (1.1 kB behind) and
# test-charger.sh (1.9 kB behind) rode along for rounds. Worse, 5e(f) then
# made CONTENT assertions against the stale test-suspend.sh and passed: a
# content check on a file whose provenance is unverified is worth nothing.
#
# Two things had to change together, and the second is the more important.
#
# 1. md5 equality against $PORT. Be precise about what this can prove. It
#    guards EDIT-AFTER-IMAGING: a source edited after the image was built,
#    which is the hazard that actually bit us. It does NOT and CANNOT prove
#    "the fix was written correctly" -- nothing in this file can. A checker
#    can show the image matches its sources; it can never show the sources
#    are right. Do not over-read a green here.
#
# 2. The list must NOT be derived from the build's copy list. Section 6 used
#    to check exactly the twelve files rebuild_image.sh refreshes, because
#    one list was copied from the other. They agreed perfectly and were blind
#    to the same three files -- test-charger.sh, test-suspend.sh and
#    test-keys.sh, all dated hours before everything else on the stick and
#    refreshed by no step at all. That is not two checks corroborating each
#    other; it is one source counted twice, the same error as comparing an
#    artifact against itself.
#
#    So this section ENUMERATES THE STICK and asserts against that, and the
#    expected list below is maintained here independently, so the two can
#    disagree. build_usb_img.sh copies `for p in "$SRC"/*` -- EVERY regular
#    file in /root/iso ships -- so a file can reach the stick with no step
#    refreshing it, which is precisely how the stragglers survived.
PORT=/root/port
FAT_WANT="collect.sh collect-postinstall.sh READ-ME-FIRST.txt \
          bdaddr.txt find_bdaddr.sh bdaddr-efivars.sh \
          test-audio.sh test-modem-start.sh test-suspend.sh test-keys.sh \
          test-gpu-video.sh test-s2idle.sh \
          rec.py wifi.txt clip.h264"
# r109: the installer fixture ships at the FAT root (collect.sh 15c runs it
# against the live snap's curtin module); its source is under fixtures/.
if cmp -s "$M/test-r108-installer.py" "$PORT/fixtures/test-r108-installer.py"; then ok "cdrom/test-r108-installer.py identical to fixtures/test-r108-installer.py"
else bad "cdrom/test-r108-installer.py missing or differs from $PORT/fixtures/test-r108-installer.py"; fi
# test-charger.sh is RETIRED, not repaired: charger detection is settled, and
# the script's own comment calls its forced `i2cget -f -y 10 0x0b` "safe",
# which is the belief being retired. The old presence-only loop could not
# express an absence at all.
# r100: i2cscan.py and hidpoll.py join it, and they are worse. scan() does
# I2C_SLAVE_FORCE on every address that returns EBUSY -- every address a
# driver owns -- and reads it, on every bus. hidpoll.py uses I2C_RDWR, which
# bypasses the in-use check entirely, and WRITES SET_POWER and RESET to the
# bound touchpad. Both reach i2c-0 and i2c-10, the buses README [A] names as
# the ones that wedge the controller and panic the box.
FAT_GONE="test-charger.sh i2cscan.py hidpoll.py"

for f in $FAT_WANT; do
    if [ ! -s "$M/$f" ]; then
        bad "cdrom/$f missing from the stick"
    elif [ ! -f "$PORT/$f" ]; then
        bad "cdrom/$f is on the stick but $PORT/$f does not exist -- nothing can say whether the shipped copy is current"
    else
        fa=$(md5sum "$PORT/$f" | cut -d" " -f1)
        fb=$(md5sum "$M/$f"    | cut -d" " -f1)
        if [ "$fa" = "$fb" ]; then
            ok "cdrom/$f present and identical to $PORT/$f ($fa)"
        else
            bad "cdrom/$f is STALE: stick $fb, $PORT/$f $fa -- the image was built before the source was last edited"
        fi
    fi
done
for f in $FAT_GONE; do
    [ -e "$M/$f" ] \
      && bad "retired tool still at the FAT root: $f -- deleting it from a source list does not remove it from /root/iso, which is what build_usb_img.sh copies" \
      || ok "retired tool $f is gone from the stick"
done
# Anything on the stick that no list above names. This is the half that makes
# the section independent of the build: a file nothing refreshes and nothing
# checks is exactly the shape the three stragglers had.
fat_unk=""
for p in "$M"/*; do
    [ -f "$p" ] || continue
    fb=$(basename "$p")
    case " $FAT_WANT $FAT_GONE test-r108-installer.py " in *" $fb "*) continue ;; esac
    fat_unk="$fat_unk $fb"
done
if [ -z "$fat_unk" ]; then
    ok "every regular file at the FAT root is named by a check above"
else
    bad "unaccounted file(s) at the FAT root -- refreshed by no step and checked by nothing:$fat_unk"
fi
grep -q '볼륨 축소' "$M/READ-ME-FIRST.txt" 2>/dev/null \
  && ok "READ-ME-FIRST carries the shrink-Windows-first warning" \
  || bad "READ-ME-FIRST has no install guidance"

# r102: THE [C] IRIS WARNING MUST CARRY BOTH OBSERVATIONS, NOT ONE.
# README 3.104.8 forbids resolving the #21 dispute and orders both sides to be
# carried. r101 shipped only one side -- the 3.104.2 non-reproduction -- not
# because it chose to, but because the 6-of-7 trials had no citable path when
# [C] was written: they were still in a scratchpad that no longer exists. They
# are in evidence/iris-r101-trials/ now, so r102 adds them as observation 3.
#
# Both halves are asserted, so a future round cannot quietly delete either side
# and leave a one-sided warning behind, and so that ADDING a side can never be
# mistaken for RESOLVING the dispute. Read out of the SHIPPED copy, not $PORT.
#
# BE CLEAR ABOUT WHAT THESE FOUR CAN PROVE. They are token-presence greps, the
# weakest shape this file ships -- the same shape section 11 of the handoff
# names for pgate and the 0001/0002 content gates. All four would pass on a
# paragraph reduced to a line listing those four strings. They prove the
# CITATIONS ARE STILL THERE, which is exactly the regression they exist to
# catch: r101 shipped [C] with one side because the other had no citable path.
# They do NOT prove the argument around the citations is still intact, and no
# grep can. A human has to read the paragraph for that.
RMF="$M/READ-ME-FIRST.txt"
if [ ! -f "$RMF" ]; then
    bad "READ-ME-FIRST.txt is not on the stick -- the four [C] checks below cannot run"
else
    grep -q '관측 3' "$RMF" \
      && ok "[C] carries observation 3 (the #21 trials that DO reproduce the wedge)" \
      || bad "[C] has lost observation 3 -- the iris warning is one-sided again"
    grep -q 'evidence/iris-r101-trials' "$RMF" \
      && ok "[C] cites where the #21 trials live (evidence/iris-r101-trials)" \
      || bad "[C] states the #21 trials without citing the files -- an unsourced number, which this project does not ship"
    grep -q '3\.104\.2' "$RMF" \
      && ok "[C] still carries observation 2, the 3.104.2 four-instrument non-reproduction" \
      || bad "[C] has lost observation 2 -- adding one side must not delete the other"
    grep -q '3\.104\.8' "$RMF" \
      && ok "[C] cites README 3.104.8, the instruction not to resolve the dispute" \
      || bad "[C] no longer cites 3.104.8 -- it may have picked a side instead of carrying both"
fi

# r103: THE SAME #21 CLAIM LIVES IN THREE SHIPPED FILES, AND IN r102 IT DRIFTED.
# r102 taught [C] to carry both observations and touched nothing else. grub.cfg
# and collect.sh went on telling the reader the wedge "did NOT reproduce on #21
# ... in the one instrumented trial there". There are nine trials in
# evidence/iris-r101-trials/ -- seven valid, six of those wedged, one clean
# (T4b, delta 0), two excluded on OUT_BYTES=0 -- so that sentence was false in
# two shipped files while the third had already been fixed. A claim that lives
# in several files drifts. This is the check that makes the drift loud.
#
# WHAT THIS CAN AND CANNOT DO, said plainly because the four checks above are
# exactly the shape that hid this for a round. The six positive gates are
# token-presence greps and would pass on a stub that merely names the two
# citations; they prove only that neither side of the dispute has been deleted
# from any of the three. The NEGATIVE sweep is stronger in one specific way: it
# enumerates EVERY regular file at the FAT root, plus the grub.cfg read back out
# of the image, rather than a hand-list, so a stale copy of the sentence sitting
# in a file nobody remembered is still caught. It still cannot tell you the
# prose AROUND the citations argues the same thing, it cannot catch a paraphrase
# that avoids those exact words, and it cannot see a file that does not ship.
# MEASURED LIMIT, not a guessed one: collect.sh cites 3.104.2 in three separate
# paragraphs (929, 944, 957), so deleting it from the 96c header alone leaves
# this gate green -- a per-file presence gate cannot see a deletion from one of
# several paragraphs in the same file. Falsified in both directions before
# shipping: deleting ALL of collect.sh's citations fails it, deleting one does
# not. A human has to read the three paragraphs for the rest.
GC=$(mktemp)
if mcopy -n -i "$IMG@@1048576" ::boot/grub/grub.cfg "$GC" 2>/dev/null && [ -s "$GC" ]; then
    ok "read grub.cfg back out of the image for the #21 agreement check"
    # r113: grub.cfg is retired from this pair check. Its #21 citations lived in
    # the r112 tail comments beside the test entries ("Two tests still need a
    # person ... test-suspend.sh"); the two-entry menu dropped them with those
    # entries (archive: evidence/r113/grub.cfg.r112). collect.sh and
    # READ-ME-FIRST.txt still carry both sides of the dispute.
    for pair in "collect.sh:$M/collect.sh"                 "READ-ME-FIRST.txt:$M/READ-ME-FIRST.txt"; do
        lbl=${pair%%:*}; pth=${pair#*:}
        if [ ! -f "$pth" ]; then
            bad "shipped $lbl is missing -- the #21 agreement check could not run on it"
            continue
        fi
        grep -qaF 'evidence/iris-r101-trials' "$pth"           && ok "shipped $lbl cites evidence/iris-r101-trials (the #21 trials that DO wedge)"           || bad "shipped $lbl does not cite evidence/iris-r101-trials -- it carries only one side of the #21 dispute"
        grep -qaF '3.104.2' "$pth"           && ok "shipped $lbl still cites README 3.104.2 (the four-instrument non-reproduction)"           || bad "shipped $lbl has dropped README 3.104.2 -- adding one side must not delete the other"
    done
    # The third edit r103 makes is one word: [C]'s lead-in said to read "the
    # two observations below" while the body has carried three since r102.
    # Nothing else in this file looks at that line -- the r102 assertion above
    # greps '관측 3', which the r102 bytes ALREADY satisfied. So a revert of
    # the lead-in alone would ship silently. Presence AND absence, because a
    # presence gate alone would stay green on a file that says both.
    if [ -f "$M/READ-ME-FIRST.txt" ]; then
        grep -qaF '세 관측' "$M/READ-ME-FIRST.txt"           && ok "[C] tells the reader to read all THREE observations"           || bad "[C] does not say 세 관측 -- its lead-in no longer matches the three observations in its body"
        grep -qaF '두 관측' "$M/READ-ME-FIRST.txt"           && bad "[C] still says 두 관측 -- the lead-in has been reverted and undercounts its own body"           || ok "[C] no longer miscounts its observations as two"
    fi
    ir_seen=0; ir_bad=""
    for f in "$GC" "$M"/*; do
        [ -f "$f" ] || continue
        ir_seen=$((ir_seen + 1))
        if grep -qaF 'one instrumented trial' "$f"; then
            case "$f" in
              "$GC") ir_bad="$ir_bad boot/grub/grub.cfg" ;;
              *)     ir_bad="$ir_bad $(basename "$f")" ;;
            esac
        fi
    done
    if [ "$ir_seen" -lt 5 ]; then
        bad "the #21 stale-phrase sweep examined only $ir_seen file(s) -- it proved nothing"
    elif [ -n "$ir_bad" ]; then
        bad "shipped file(s) still call it 'the one instrumented trial' on #21:$ir_bad -- there are nine trials in evidence/iris-r101-trials/"
    else
        ok "no shipped file claims 'the one instrumented trial' on #21 ($ir_seen files swept)"
    fi

    # --- r104: THE WINDOW CAVEAT MUST TRAVEL WITH THE NUMBERS ----------------
    # Third round running, a claim that lives in several shipped files has
    # drifted. r102 rewrote [C] and left grub.cfg and collect.sh behind; r103
    # fixed those two and left READ-ME-FIRST.txt:364-369 printing the raw
    # descending series 38,39,38,29,27,26 with NO window caveat, while the other
    # two had one.
    #
    # The windows were not equal. iristrial.sh takes the watch length as its
    # third argument and each trial file prints it: T1/T2/T3/T4b watched 60 s,
    # T5/T6/T7/V1 watched 45 s, and the step-down falls exactly on that
    # boundary. Normalised by each trial's own D_ACTIVE_MS + D_SUSPENDED_MS
    # (D_SUSPENDED_MS is 0 in every wedged trial, so the divisor is effectively
    # D_ACTIVE_MS) the rate is 0.619 / 0.627 / 0.612 / 0.617 / 0.586 / 0.557 per
    # second. NORMALISING REMOVES THE STEP. It does not remove a residual ~10%
    # decline over the last three, and at n=3 per group with no dispersion
    # estimate that residual is neither a trend nor its absence. This checker
    # asserts that the WINDOW is stated; it does not, and must not, decide the
    # dispute (README 3.104.8). An earlier draft of this comment said "no trend
    # at all" -- that was an adjudication living in the file that polices the
    # record, which is worse than one in the record.
    #
    # So: a RULE, not a hand-list. Any shipped file that prints the series must
    # also carry a window figure. The sweep is over every regular file at the
    # FAT root plus the grub.cfg read back out of the image, because the failure
    # mode is a copy nobody remembered.
    # PROXIMITY, not file-wide co-occurrence. A whole-file test would be
    # satisfied by an unrelated "60 s" elsewhere -- collect.sh has four, from
    # the all-core load test at :541-562 -- so deleting the real caveat could
    # leave half the gate green by accident. Both figures must appear within 15
    # lines of the series they are supposed to qualify.
    window_caveat_ok() {   # <file> -> 0 caveat near series, 1 series with none, 2 no series
        awk -v R=15 '
          { L[NR] = $0 }
          END {
            ns = 0
            for (i = 1; i <= NR; i++)
                if (L[i] ~ /delta 38|deltas 26-39|38\/39\/38|38, 39, 38|38,39,38/) S[++ns] = i
            if (ns == 0) exit 2
            for (k = 1; k <= ns; k++) {
                a = 0; b = 0
                lo = S[k] - R; hi = S[k] + R
                if (lo < 1) lo = 1
                if (hi > NR) hi = NR
                for (i = lo; i <= hi; i++) {
                    if (L[i] ~ /45 ?s|45 초/) a = 1
                    if (L[i] ~ /60 ?s|60 초/) b = 1
                }
                if (a && b) exit 0
            }
            exit 1
          }' "$1"
    }
    wc_seen=0; wc_bad=""; wc_hit=0
    for f in "$GC" "$M"/*; do
        [ -f "$f" ] || continue
        wc_seen=$((wc_seen + 1))
        window_caveat_ok "$f"; wrc=$?
        [ "$wrc" = "2" ] && continue
        wc_hit=$((wc_hit + 1))
        if [ "$wrc" != "0" ]; then
            case "$f" in
              "$GC") wc_bad="$wc_bad boot/grub/grub.cfg" ;;
              *)     wc_bad="$wc_bad $(basename "$f")" ;;
            esac
        fi
    done
    if [ "$wc_hit" = "0" ]; then
        bad "the window-caveat sweep found NO shipped file printing the delta series -- either the series wording changed or the pattern is a typo; either way it proved nothing"
    fi
    if [ "$wc_seen" -lt 5 ]; then
        bad "the window-caveat sweep examined only $wc_seen file(s) -- it proved nothing"
    elif [ -n "$wc_bad" ]; then
        bad "shipped file(s) print the failed_to_suspend delta series with no 45 s/60 s window figure within 15 lines of it:$wc_bad -- the six numbers were taken over UNEQUAL windows (60 s for T1/T2/T3/T4/T4b, 45 s for T5/T6/T7/V1) so reading them as a time series is unsound; what is underneath is not for this checker to say (README 3.104.8)"
    else
        ok "every shipped file that prints the delta series also names both watch windows ($wc_seen files swept)"
    fi
    # CONTROL. An absence-style sweep that finds nothing anywhere is
    # indistinguishable from a typo in its own pattern, so prove both halves
    # fire: one file that has the series and no window, and one that has
    # neither and must be ignored.
    wfx=$(mktemp -d)
    printf 'T1 delta 38, T2 delta 39, T3 delta 38
' > "$wfx/series-no-window.txt"
    printf 'nothing to see here
'                   > "$wfx/unrelated.txt"
    printf 'T1 delta 38, T2 delta 39
(60 s here)
' > "$wfx/series-half-window.txt"
    printf 'watched 60 s and 45 s
T1 delta 38, T2 delta 39
' > "$wfx/series-with-window.txt"
    wctl_bad=""; wctl_seen=0
    for f in "$wfx"/*; do
        [ -f "$f" ] || continue
        wctl_seen=$((wctl_seen + 1))
        window_caveat_ok "$f"; wrc=$?
        [ "$wrc" = "2" ] && continue
        [ "$wrc" != "0" ] && wctl_bad="$wctl_bad $(basename "$f")"
    done
    # Four fixtures: series+no window (must flag), series+only one figure (must
    # flag -- this is the r103 wording), series+both (must pass), neither (must
    # be ignored entirely).
    if [ "$wctl_bad" = " series-half-window.txt series-no-window.txt" ] && [ "$wctl_seen" = "4" ]; then
        ok "control: the window sweep flags series-with-no-window and series-with-only-one-figure, passes series-with-both, ignores the unrelated file"
    else
        bad "control: the window sweep returned [$wctl_bad] over $wctl_seen file(s) -- expected ' series-half-window.txt series-no-window.txt' over 4"
    fi
    rm -f "$wfx/series-no-window.txt" "$wfx/unrelated.txt" "$wfx/series-half-window.txt" "$wfx/series-with-window.txt"
    rmdir "$wfx" 2>/dev/null
else
    bad "could not read grub.cfg out of the image -- the #21 agreement check did not run"
fi
rm -f "$GC"

echo "=========== 6b. r104: section 96d must not count a wiped ring ==========="
# THE FOURTH DEFECT OF THIS KIND, and the first one with a check.
#
# collect.sh section 96d counts "skip power collapse" / "failed to suspend" /
# "error in etb done" out of the live kernel ring, and 96c forwards the reader
# to it for "the later picture" -- the number the iris-wedge dispute consumes.
# test-audio.sh:98 runs `dmesg -C`, section 54 invokes test-audio.sh, and 54
# runs BEFORE 96d. So on entries 2 and 3 -- every entry that runs a test -- 96d
# has been counting a ring that was wiped minutes earlier. Measured, same code,
# same boot family: entry 0 (no test) reported etb=31, entry 2 (test ran)
# reported etb=0, and that boot's own pstore console-ramoops holds 31.
#
# What is asserted here is ORDER and CONTENT in the SHIPPED collect.sh, because
# the defect is structural and invisible to every content grep that does not
# know about line numbers:
#   - the pre-54 snapshot exists,
#   - it is ABOVE the section-54 hook,
#   - section 96d is BELOW the hook (i.e. it is still the late reading it is
#     supposed to be -- this check must not be satisfiable by moving 96d up and
#     dropping the detector),
#   - section 96d carries the ring-clear detector and consumes the snapshot.
# A round that deletes the snapshot, or moves it below the test hook, goes red.
check_96d_order() {   # <collect.sh path>   echoes findings, returns non-zero on failure
    local f="$1" rc=0 a b d
    if [ ! -f "$f" ]; then echo "  no such file: $f"; return 9; fi
    a=$(grep -n '^ETB_PRE=\$(dmesg' "$f" | head -1 | cut -d: -f1)
    b=$(grep -nE 'capsh_t ([0-9]+|"\$T54") 54-test-' "$f" | head -1 | cut -d: -f1)
    d=$(grep -n "^capsh 96d-codec-at-end" "$f" | head -1 | cut -d: -f1)
    echo "  snapshot line=${a:-NONE}  section-54 hook line=${b:-NONE}  section-96d line=${d:-NONE}"
    [ -n "$a" ] || { echo "  the pre-54 ring snapshot (ETB_PRE=) is GONE"; rc=1; }
    [ -n "$b" ] || { echo "  the section-54 test hook is GONE -- cannot reason about order"; rc=1; }
    [ -n "$d" ] || { echo "  section 96d is GONE"; rc=1; }
    if [ -n "$a" ] && [ -n "$b" ] && [ "$a" -ge "$b" ]; then
        echo "  the snapshot is at line $a, AT OR BELOW the test hook at $b -- it snapshots a ring the test already wiped"
        rc=1
    fi
    if [ -n "$b" ] && [ -n "$d" ] && [ "$d" -le "$b" ]; then
        echo "  section 96d is at line $d, at or above the test hook at $b -- it is no longer the late reading 96c points at"
        rc=1
    fi
    # Scoped to section 96d's OWN block, and matching code rather than prose.
    # A file-wide grep for 'RING CLEARED' or 'ring_ts' is satisfied by a comment
    # anywhere in collect.sh -- a gutted 96d plus one historical note would have
    # passed. The block runs from the capsh line to the `dmesg -n 4` that ends
    # the collector's sections.
    local body
    body=$(awk '/^capsh 96d-codec-at-end/,/^dmesg -n 4/' "$f")
    if [ -z "$body" ]; then
        echo "  could not delimit section 96d (no capsh..dmesg -n 4 range) -- the content checks examined nothing"
        rc=1
    else
        printf '%s\n' "$body" | grep -q 'ring_ts=\$(' \
            || { echo "  96d does not read the ring's first timestamp into ring_ts"; rc=1; }
        printf '%s\n' "$body" | grep -q 'RING DOES NOT REACH BACK TO BOOT' \
            || { echo "  96d has no ring-clear/wrap detector"; rc=1; }
        # The EXPRESSION, not the token: section 96d's own comment block
        # explains TS_PRE at length, so a bare 'TS_PRE' grep stays satisfied
        # by the explanation after the gate itself has been deleted.
        printf '%s\n' "$body" | grep -q 'ring_ts" -gt "$TS_PRE' \
            || { echo "  96d does not gate its arithmetic on ring_ts > TS_PRE -- it can double-count a wrapped ring"; rc=1; }
        printf '%s\n' "$body" | grep -q 'LIFETIME LOWER BOUND' \
            || { echo "  96d no longer labels its sum a lower bound"; rc=1; }
        printf '%s\n' "$body" | grep -q '\${ETB_PRE' \
            || { echo "  96d never consumes the snapshot"; rc=1; }
    fi
    return $rc
}
if [ -f "$M/collect.sh" ]; then
    o96=$(check_96d_order "$M/collect.sh"); r96=$?
    echo "$o96"
    if [ "$r96" = "0" ]; then
        ok "shipped collect.sh: 96d-pre snapshot above section 54, 96d below it, detector present"
    else
        bad "shipped collect.sh: section 96d can be reached with a wiped ring and no way to notice"
    fi
    # TWO controls, built here from the shipped file, not hand-written.
    #
    # (i) THE ORDER CONTROL -- the snapshot MOVED to just below the test hook.
    #     Every line is still present, so every content grep still passes; only
    #     the line numbers moved. This is the regression a content check cannot
    #     see, and it is the one this block exists for.
    # (ii) the presence control -- the snapshot deleted outright.
    fxd=$(mktemp -d)
    awk '
      /^(ETB|SKIP|FAIL|TS)_PRE=\$\(dmesg/ || /^export ETB_PRE/ { snap[++n]=$0; next }
      { print }
      /capsh_t ([0-9]+|"\$T54") 54-test-/ { for (i = 1; i <= n; i++) print snap[i]; n = 0 }
    ' "$M/collect.sh" > "$fxd/moved.sh"
    if check_96d_order "$fxd/moved.sh" >/dev/null 2>&1; then
        bad "ORDER control: the 96d check PASSED a collect.sh whose snapshot was moved BELOW the test hook -- it is a content check wearing an order check's name"
    else
        ok "ORDER control: the 96d check fails when the snapshot is moved below the test hook"
    fi
    awk '/^(ETB|SKIP|FAIL|TS)_PRE=\$\(dmesg/{next} {print}' "$M/collect.sh" > "$fxd/nosnap.sh"
    if check_96d_order "$fxd/nosnap.sh" >/dev/null 2>&1; then
        bad "presence control: the 96d check PASSED a collect.sh with the snapshot deleted -- it proves nothing"
    else
        ok "presence control: the 96d check fails on a collect.sh with the snapshot deleted"
    fi
    rm -f "$fxd/moved.sh" "$fxd/nosnap.sh"
    rmdir "$fxd" 2>/dev/null

    # --- a defect r104 introduced into itself, and the check that catches it --
    # collect.sh passes each section body to capsh as a SINGLE-QUOTED argument.
    # An apostrophe in English prose inside such a body -- "the snapshot's last
    # line" -- silently CLOSES the quote, and everything after it becomes extra
    # arguments that capsh drops on the floor. `bash -n` does not notice: the
    # file still parses. r104 shipped three of these into section 96d while
    # writing the section, and found them only because a fixture ran the
    # extracted body and the output stopped early.
    #
    # The scan walks each capsh body and reports any interior line carrying an
    # apostrophe that is not the body's closing delimiter.
    #
    # It matches `capsh` and `capsh_t` ONLY, deliberately. `cap` is defined as
    # <name> <command...> and legitimately takes extra words (`cap 02-cmdline
    # cat /proc/cmdline`), so extending this to `cap` would go red on five
    # correct lines. Its blind spot: it models quoting rather than parsing it,
    # so a body containing a legitimately nested quote construct could confuse
    # it. An independent parser-level sweep -- stubbing cap/capsh/capsh_t and
    # asserting $# -- was run over all 93 call sites while this was written and
    # agreed: 0 truncated capsh bodies remain.
    stray_quote_in_capsh() {   # <file> -> "line: text" per offender
        awk '
          BEGIN { q = sprintf("%c", 39) }
          inbody {
              n = gsub(q, q)
              if (n == 0) next
              if (n == 1 && $0 ~ q "[[:space:]]*$") { inbody = 0; next }
              print NR ": " $0
              next
          }
          /^capsh(_t)? / { if (gsub(q, q) == 1) inbody = 1 }
        ' "$1"
    }
    sq=$(stray_quote_in_capsh "$M/collect.sh")
    if [ -z "$sq" ]; then
        ok "no apostrophe inside a single-quoted capsh body in the shipped collect.sh"
    else
        echo "$sq" | sed 's/^/      /'
        bad "shipped collect.sh has $(echo "$sq" | grep -c .) apostrophe(s) inside capsh bodies -- each one truncates its section silently"
    fi
    # CONTROL: plant one and prove the scanner sees it.
    fxq=$(mktemp)
    awk '
      BEGIN { q = sprintf("%c", 39); done = 0 }
      { print }
      done == 0 && /^capsh 96d-codec-at-end/ { print "echo \"  planted: the ring" q "s first line\""; done = 1 }
    ' "$M/collect.sh" > "$fxq"
    if [ -n "$(stray_quote_in_capsh "$fxq")" ]; then
        ok "control: the apostrophe scanner fires on a planted one"
    else
        bad "control: the apostrophe scanner did NOT fire on a planted apostrophe -- it proves nothing"
    fi
    rm -f "$fxq"
else
    bad "no collect.sh on the FAT root -- the 96d ordering check examined nothing"
fi

echo "=========== 7. the shipped kernel is the one we built ==========="
# Round 98 shipped squashfs modules from the 11:44 build and a vmlinuz/initrd
# from an 08:44 build, because the pipeline skipped install_kernel.sh. All 309
# checks passed and the machine booted. The panel patch looked ineffective --
# the initramfs carried an OLD panel-edp.ko and the panel is probed from the
# initramfs, before the root switch.
#
# A green checker on a half-updated image is the worst failure shape there is.
# Everything below reads SHIPPED BYTES, never the build's intention.
KSRC=/root/kernel
IRD=/tmp/v-initrd
MODS=/root/port/initrd_mods.py

# 7a. vmlinuz must be the Image this tree just built.
if [ -f "$KSRC/arch/arm64/boot/Image" ]; then
    a=$(md5sum "$KSRC/arch/arm64/boot/Image" | cut -d" " -f1)
    b=$(md5sum "$M/casper/vmlinuz" | cut -d" " -f1)
    if [ "$a" = "$b" ]; then
        # r106 wording (README 3.112): this is an md5 comparison against the
        # Image sitting in $KSRC. It proves the two are the same bytes, NOT that
        # the Image was rebuilt this round -- a stale Image matches itself.
        ok "casper/vmlinuz is byte-identical to $KSRC/arch/arm64/boot/Image (md5; not proof it was rebuilt this round)"
    else
        bad "casper/vmlinuz is NOT the built Image ($b vs $a) -- install_kernel.sh was skipped"
    fi
else
    bad "no $KSRC/arch/arm64/boot/Image to compare casper/vmlinuz against"
fi

# 7b. Every module present in BOTH the initramfs and the live rootfs must be
#     the same file. This is the general form of the panel bug.
rm -rf "$IRD"
if python3 "$MODS" "$M/casper/initrd" extract "$IRD" >/dev/null 2>&1; then
    n_cmp=0; n_bad=0
    for f in "$IRD"/*.ko; do
        [ -e "$f" ] || continue
        base=$(basename "$f")
        # r112: prefer the updates/ copy (depmod search order: updates before kernel)
        live=$(find "$S/lib/modules" "$T/lib/modules" -path '*/updates/*' -name "$base" 2>/dev/null | head -1)
        [ -n "$live" ] || live=$(find "$S/lib/modules" "$T/lib/modules" -name "$base" 2>/dev/null | head -1)
        [ -n "$live" ] || continue
        n_cmp=$((n_cmp+1))
        if [ "$(md5sum "$f" | cut -d" " -f1)" != "$(md5sum "$live" | cut -d" " -f1)" ]; then
            n_bad=$((n_bad+1))
            # r99: the detail lines are capped at 5 so a wholesale mismatch
            # does not print hundreds of lines. The cap means FAILS counts at
            # most 5 of them, so the summary below reports the true total and
            # this line says when it is holding some back.
            [ "$n_bad" -le 5 ] && bad "initramfs $base differs from the live rootfs copy -- stale initramfs"
            [ "$n_bad" -eq 6 ] && info "further per-module differences suppressed; the total is reported below"
        fi
    done
    if [ "$n_cmp" -gt 100 ]; then
        ok "compared $n_cmp modules shared by initramfs and live rootfs"
    else
        bad "only $n_cmp shared modules compared -- the comparison did not really run"
    fi
    if [ "$n_bad" -eq 0 ]; then
        ok "every shared module is identical in initramfs and live rootfs"
    else
        bad "$n_bad shared modules differ -- the initramfs is from a different build"
    fi
else
    bad "could not read casper/initrd with $MODS -- cannot prove its modules are current"
fi

# 7c. Each patch leaves a fingerprint. Require it in EVERY copy the image
#     ships, initramfs included. "It is in the source" is not the question.
pat_in() {   # pat_in <module basename> <python bytes expr> <label>
    base="$1"; expr="$2"; label="$3"; found=0; miss=0
    for f in $(find "$S/lib/modules" "$T/lib/modules" "$IRD" -name "$base" 2>/dev/null); do
        found=$((found+1))
        python3 -c "
import sys
d = open(sys.argv[1], 'rb').read()
sys.exit(0 if ($expr) in d else 1)
" "$f" || { miss=$((miss+1)); bad "$label MISSING from $f"; }
    done
    if [ "$found" -eq 0 ]; then
        bad "$label: no copy of $base found at all"
    elif [ "$miss" -eq 0 ]; then
        ok "$label present in all $found copies of $base"
    fi
}

# drm_edid_encode_panel_id('B','O','E',0x0868) == 0x09e50868, stored LE.
pat_in panel-edp.ko  "(0x09E50868).to_bytes(4,'little')"  "panel-edp BOE 0x0868 entry"
pat_in q6apm-dai.ko  "b'BOOK3GO'"                         "q6apm-dai diagnostic printks"
pat_in snd-q6apm.ko  "b'BOOK3GO'"                         "q6apm diagnostic printks (snd-q6apm.ko)"
pat_in qrtr.ko       "b'qrtr_ns:'"                        "qrtr-ns retry warnings (qrtr.ko)"
# r106 (R106-PLAN D2, from I3): patch 0004's printk now names the peer node,
# port, call site, cmd and svc. The format literal as it sits in .rodata:
pat_in qrtr.ko       "b'(node %u port %d, %s, cmd %u svc %d)'" "0004 r106 destination-node printk (qrtr.ko)"
# ...and the r105 wording must be GONE from every copy. It exists only in the
# r105 build, so a stale qrtr.ko anywhere (initramfs included) fails here even
# if the new literal was also added somewhere.
QRTR_OLD="b'endpoint HELLO window was open; control'"
pat_absent_file() {   # 0 if the python bytes expr is NOT in the file
    python3 -c "
import sys
d = open(sys.argv[1], 'rb').read()
sys.exit(1 if ($2) in d else 0)
" "$1"
}
q_found=0; q_stale=0
for f in $(find "$S/lib/modules" "$T/lib/modules" "$IRD" -name qrtr.ko 2>/dev/null); do
    q_found=$((q_found+1))
    pat_absent_file "$f" "$QRTR_OLD" || { q_stale=$((q_stale+1)); bad "0004: $f still carries the r105 printk wording -- stale qrtr.ko"; }
done
if [ "$q_found" -eq 0 ]; then bad "0004: no qrtr.ko found at all -- the stale-wording check examined nothing"
elif [ "$q_stale" -eq 0 ]; then ok "0004: the r105 printk wording is gone from all $q_found copies of qrtr.ko"; fi
# FIXTURE: a byte file holding only the old string must be caught.
QFX=$(mktemp); printf 'xx endpoint HELLO window was open; control packet sent after %%u ms xx' > "$QFX"
pat_absent_file "$QFX" "$QRTR_OLD" \
    && bad "0004 FIXTURE DID NOT FAIL: a file carrying the r105 wording passed the stale check" \
    || ok "0004 fixture: a file carrying the r105 wording is caught by the stale check"
rm -f "$QFX"

# ---- r101: patch 0006 gets its OWN fingerprints ----------------------------
#
# The three lines above are not enough for 0006, and r100build.sh cited them as
# if they were. It weakens 0001/0002 to content gates and defends that with
# "the strong check still exists downstream -- verify.sh section 7 reads the
# fingerprints out of the SHIPPED modules". But b'BOOK3GO' is satisfied by
# patch 0002 ALONE -- 0002 is literally titled "q6apm-BOOK3GO-diagnostic-
# printks" and its whole job is to put BOOK3GO strings into these same two
# modules. So if 0006 were reverted, dropped, or silently failed to apply,
# both assertions above would still pass and this file would still come up
# green on a round whose entire payload is 0006. A check that cannot fail on
# the thing it is cited to prove is not a check.
#
# These three CAN fail on it. The byte strings are read out of the module that
# was actually built, not copied from the patch file, so they are the bytes gcc
# emitted rather than the bytes we hoped it would. Each was also falsified in
# the other direction -- one byte flipped inside the target string in a /tmp
# copy, and pat_in reported MISSING -- because a fingerprint that has only ever
# been seen to pass is untested.
pat_in snd-q6apm.ko "b'BOOK3GO: graph_start NOT SENT, start_count='"                     "0006 graph_start SENT/NOT-SENT discriminator (snd-q6apm.ko)"
pat_in snd-q6apm.ko "b'programmed=%d skipped=%d'"                     "0006 media_format_pcm programmed/skipped counters (snd-q6apm.ko)"
pat_in q6apm-dai.ko "b'BOOK3GO: graph_start rc='"                     "0006 q6apm-dai graph_start call site"

# ---- r104: patch 0001's state machine, fingerprinted on the BINARY ---------
#
# The two q6apm-dai.ko fingerprints above do not cover 0001. b'BOOK3GO' is
# satisfied by 0002 alone (r101 already identified it as insufficient) and
# b'BOOK3GO: graph_start rc=' is 0006's. So 0001 -- the patch that makes
# start_stream run from trigger, and whose state-transition printk is what
# HANDOFF section 13 quotes as the proof it works ("IDLE -> PREPARED
# @q6apm_dai_prepare:374") -- was the only load-bearing observation in the round
# with no fingerprint on the shipped artifact.
#
# A SOURCE token is not a substitute here, and the reason is worth keeping:
# r104build.sh gates BOOK3GO_SET_STATE in q6apm-dai.c, which is right for a
# source gate, but BOOK3GO_SET_STATE is a MACRO and a macro name cannot survive
# into a binary. Delete every call site and leave the definition, and the source
# gate stays green while the module carries nothing. What survives compilation
# is the EXPANSION, and that is what is asserted here.
pat_in q6apm-dai.ko "b'BOOK3GO: state %s -> %s @%s:%d'"                     "0001 state-transition printk, expanded, in the shipped module"

# ---- r104: patch 0007 gets its own fingerprints, for the same reason -------
#
# r100's lesson, verbatim: verify.sh had no fingerprint for the round's own
# payload and would have gone green with 0006 fully reverted. 0007 is r104's
# only kernel payload, and b'BOOK3GO' is satisfied by 0002 alone, so these two
# strings are the only thing standing between "0007 shipped" and "we believe
# 0007 shipped".
#
# Both are format strings unique to 0007 -- no earlier patch emits either -- and
# both are read out of the module gcc actually produced. Falsified in the other
# direction the same way 0006's were: one byte flipped inside the target string
# in a /tmp copy makes pat_in report MISSING.
#
# NOTE for whoever edits 0006 next: 0007 appended " seen=%d" to the
# media_format_pcm summary line, so the 0006 fingerprint above
# (b'programmed=%d skipped=%d') still matches as a prefix. Keep it that way, or
# update it deliberately.
pat_in snd-q6apm.ko "b'BOOK3GO: pcm walk graph_id='"                     "0007 per-module id walk in media_format_pcm (snd-q6apm.ko)"
pat_in snd-q6apm.ko "b'BOOK3GO: APM_CMD_GET_SPF_STATE retry #'"                     "0007 SPF-state retry before graph_start (snd-q6apm.ko)"

# ---- r99: patch 0003 (q6dsp-lpass-clocks) is no longer uncovered ----------
#
# The line that used to sit here read:
#   INFO q6dsp-lpass-clocks NULL guard has no string fingerprint -- only a
#        boot confirms it
# The first clause is true. The conclusion was false, and repeating it told
# the next reader the thing was unknowable when it is merely not a string.
#
# 0003 is a reordering plus four `if (!cc)` guards, so there is nothing to
# grep -- but it IS structurally visible in the compiled module. In each of
# the four clk ops the compiler emits
#
#     ldr  xN, [x?, #120]      <- dev->driver_data
#     cbz  xN, <bail>          <- the guard
#     ...
#     ldr  x?, [xN, #848]      <- cc->desc   (0x350 = 8 + 105*8)
#
# and the two INT-returning ops (clk_q6dsp_prepare, clk_vote_q6dsp_block)
# carry `mov w0, #0xffffffed` (-ENODEV) on the bail path. Unguarded code
# dereferences straight through, so the fingerprint is the DOMINANCE: the
# #848 deref must come after a cbz on the very register the #120 load
# produced. Order, not presence -- presence alone would pass on either.
#
# Falsified in BOTH directions on a mutated disassembly before shipping:
#   real module                 -> 4x GUARDED, rc 0
#   cbz lines stripped          -> 4x UNGUARDED "no cbz on the loaded pointer"
#   #120 loads stripped         -> 4x UNGUARDED
#   0xffffffed movs stripped    -> the 2 int-returning ops UNGUARDED
#   #848 deref hoisted above cbz-> that op "NOT dominated by the cbz"
#   function renamed away       -> UNRESOLVED (a named checker fault)
cat > /tmp/v-q6guard.py <<'Q6PYEOF'
import re, sys
WANT = {"clk_q6dsp_prepare": True, "clk_q6dsp_unprepare": False,
        "clk_vote_q6dsp_block": True, "clk_unvote_q6dsp_block": False}
funcs, cur = {}, None
for line in sys.stdin:
    m = re.match(r'^[0-9a-f]+ <([^>]+)>:', line)
    if m:
        cur = m.group(1); funcs.setdefault(cur, []); continue
    if cur is not None:
        funcs[cur].append(line.rstrip())
rc = 0
for fn, needs_enodev in sorted(WANT.items()):
    body = funcs.get(fn)
    if not body:
        print("UNRESOLVED %s: not present in the disassembly" % fn); rc = 2; continue
    i120 = i848 = icbz = -1; reg120 = None
    for i, l in enumerate(body):
        mm = re.search(r'\bldr\s+(x\d+),\s*\[x\d+,\s*#120\]', l)
        if mm and i120 < 0:
            i120, reg120 = i, mm.group(1)
        if reg120 and icbz < 0 and re.search(r'\bcbz\s+%s\b' % reg120, l):
            icbz = i
        if re.search(r'\bldr\s+x\d+,\s*\[%s,\s*#848\]' % (reg120 or "xNONE"), l) and i848 < 0:
            i848 = i
    why = []
    if i120 < 0: why.append("no ldr [.., #120] (dev->driver_data)")
    if icbz < 0: why.append("no cbz on the loaded pointer")
    if i848 < 0: why.append("no ldr [%s, #848] (cc->desc)" % (reg120 or "?"))
    if not why and not (i120 < icbz < i848):
        why.append("the #848 deref is NOT dominated by the cbz (%d/%d/%d)" % (i120, icbz, i848))
    if needs_enodev and not any("0xffffffed" in l for l in body):
        why.append("no mov w0, #0xffffffed (-ENODEV) bail path")
    if why:
        print("UNGUARDED %s: %s" % (fn, "; ".join(why))); rc = 1
    else:
        print("GUARDED %s" % fn)
sys.exit(rc)
Q6PYEOF
OBJD=""
for c in aarch64-linux-gnu-objdump objdump; do
    command -v "$c" >/dev/null 2>&1 && { OBJD="$c"; break; }
done
if [ -z "$OBJD" ]; then
    bad "patch 0003: no objdump in this container, so the q6dsp NULL guard is UNCHECKED. This is a checker-environment fault, not a verdict on the module."
else
    q6n=0
    for f in $(find "$S/lib/modules" "$T/lib/modules" "$IRD" -name 'snd-q6dsp-common.ko' 2>/dev/null); do
        q6n=$((q6n+1))
        q6out=$("$OBJD" -d "$f" 2>/dev/null | python3 /tmp/v-q6guard.py 2>&1)
        q6rc=$?
        case "$q6rc" in
            0) ok "patch 0003: all four q6dsp clk ops are NULL-guarded in $f" ;;
            2) echo "$q6out" | sed 's/^/      /'
               bad "patch 0003: a clk op is missing from $f -- the check could not run over all four (checker/build-shape fault, not a guard verdict)" ;;
            *) echo "$q6out" | sed 's/^/      /'
               bad "patch 0003: an unguarded q6dsp clk op in $f -- cc->desc is dereferenced before the NULL test" ;;
        esac
    done
    if [ "$q6n" -eq 0 ]; then
        bad "patch 0003: no copy of snd-q6dsp-common.ko found in the live tree, the installer tree or the initramfs -- the guard is UNCHECKED"
    fi
fi
rm -f /tmp/v-q6guard.py
rm -rf "$IRD"

echo
echo "=========== 8. line endings on everything a parser must read ==========="
CRLFCTL=$(mktemp)
printf 'clean line\r\n' > "$CRLFCTL"

n=$(crlf_count "$CRLFCTL")
if [ "$n" = "1" ]; then ok "CRLF detector fires on a known-CRLF file (control)"
else bad "CRLF detector is broken -- control file reported $n, expected 1"; fi
rm -f "$CRLFCTL"

n=$(crlf_count /nonexistent/path/xyz)
if [ "$n" = "MISSING" ]; then ok "CRLF detector says MISSING, not 0, for an absent file (control)"
else bad "CRLF detector returned $n for an absent file -- it would pass on a wrong path"; fi

# THREE FILES ARE EXEMPT, AND EACH FOR A REASON THAT IS WRITTEN DOWN.
#   READ-ME-FIRST.txt  prose the owner opens in Notepad. Nothing parses it.
#   wifi.txt           the owner EDITS this one in Notepad on the stick, so it
#                      comes back CRLF by design. book3go-net-up strips it:
#                      its sed 's/[[:space:]]*$//' eats \r, which is a space
#                      character to POSIX.
#   bdaddr.txt         same, and book3go-bdaddr's read_file() says so in its
#                      own comment -- "tolerate CRLF because this file is meant
#                      to be edited from Windows" -- and does sed -e 's/\r$//'.
#
# WHY CHECKING THE $PORT COPY IS ENOUGH FOR THE SHIPPED ONES, AND WHY GRUB.CFG
# IS THE EXCEPTION THAT IS READ BACK OUT OF THE IMAGE BELOW. Section 6 md5s
# EVERY FAT_WANT file against its $PORT source and fails on any difference, so
# for those files "the source is LF-only" plus "the stick byte-for-byte equals
# the source" does compose into "the shipped copy is LF-only". grub.cfg is not
# in that list -- it is written into boot/grub/ by the image step, nothing
# md5s it against a source, and that is exactly why r101's CRLF reached an
# image unnoticed. So it, and only it, is re-read from the image below.
#
# r102 ADDS the three shipped shell scripts this list was missing:
# collect-postinstall.sh, find_bdaddr.sh and bdaddr-efivars.sh. All three are
# copied to the FAT root by FATTOOLS, all three are run by bash on the target,
# and none of them was checked. That is exactly the shape grub.cfg had in r101
# -- a parsed file nobody thought to list -- and it was only found after CRLF
# had already been baked into an image. The three are CR=0 today, so adding
# them costs nothing now and is worth everything the first time one is edited
# from Windows. The hand-list stays hand-maintained (see section 6: deriving
# it from the build's own copy list is one source counted twice), but the
# cross-check below makes an omission LOUD instead of silent.
for f in /root/port/verify.sh /root/port/grub.cfg /root/port/collect.sh \
         /root/port/test-audio.sh /root/port/test-keys.sh /root/port/test-suspend.sh \
         /root/port/test-modem-start.sh /root/port/rec.py \
         /root/port/test-gpu-video.sh /root/port/test-s2idle.sh /root/port/fixtures/test-r108-installer.py \
         /root/port/collect-postinstall.sh /root/port/find_bdaddr.sh \
         /root/port/bdaddr-efivars.sh \
         /root/port/sc7280-samsung-galaxybook3go.dts          /root/port/sc7280-samsung-galaxybook3go-modem-rtc.dts          /root/port/book3go-gpu-gov /root/port/book3go-iris-pm /root/port/book3go-rtc-wake          /root/port/fixtures/test-r110-multipath.py /root/port/fixtures/r110-modem-checks.sh          /root/port/fixtures/r110-audio-checks.sh /root/port/r110build.sh \
         /root/port/fixtures/r111-udev-change.sh /root/port/grub-42_book3go \
         /root/port/sc7280-samsung-galaxybook3go-modem-audio-rtc.dts; do
    n=$(crlf_count "$f")
    case "$n" in
      MISSING) bad "$(basename $f) is missing -- cannot check its line endings" ;;
      0)       ok   "$(basename $f) is LF-only" ;;
      *)       bad  "$(basename $f) has $n CR bytes -- bash and GRUB will not parse this" ;;
    esac
done

# and the copy that actually ships, read back out of the image
G=$(mktemp)
if mcopy -n -i "$IMG@@1048576" ::boot/grub/grub.cfg "$G" 2>/dev/null; then
    vg_image_grub "$G"
else
    bad "could not read grub.cfg back out of the image to check it"
fi
rm -f "$G"

# CROSS-CHECK: every executable-by-a-parser file that actually SHIPS to the FAT
# root must be named in the loop above. This is the half that makes an omission
# impossible to make quietly: the list above is hand-written and can forget a
# file, but this enumerates the IMAGE and fails on anything it finds that the
# list does not name. Same shape as section 6's fat_unk check, and the same
# reason -- r101 found CRLF in grub.cfg only after it had been baked in.
crlf_listed="verify.sh grub.cfg collect.sh test-audio.sh test-keys.sh \
             test-suspend.sh test-modem-start.sh rec.py collect-postinstall.sh \
             find_bdaddr.sh bdaddr-efivars.sh sc7280-samsung-galaxybook3go.dts \
             test-gpu-video.sh test-s2idle.sh test-r108-installer.py"
# POSITIVE CONTROL FIRST. An unmatched glob leaves "$M"/*.sh literal, [ -f ]
# skips it, crlf_unk stays empty and this would print OK having examined
# NOTHING -- the exact shape of the DTB-absence assertions that passed on
# garbage until r101, and a contradiction of the MISSING-not-0 standard the
# detector above sets. So the enumeration must SEE a file it knows ships
# before it is allowed to say anything succeeded.
# SCOPE, stated rather than left implicit: this globs *.sh and *.py only. A
# future FATTOOLS entry with another extension that some parser reads -- a
# .cfg, .conf or .yaml -- would be invisible here. It would still be caught by
# section 6, which enumerates EVERY regular file at the FAT root, but it would
# get no line-ending check, and whoever adds one must add it to $crlf_listed
# and widen this glob.
crlf_unk=""
crlf_seen=0
for p in "$M"/*.sh "$M"/*.py; do
    [ -f "$p" ] || continue
    fb=$(basename "$p")
    crlf_seen=$((crlf_seen + 1))
    case " $crlf_listed " in *" $fb "*) continue ;; esac
    crlf_unk="$crlf_unk $fb"
done
if [ "$crlf_seen" -eq 0 ]; then
    bad "the FAT-root script enumeration found NO .sh or .py at all -- it examined nothing, so it cannot report that everything is named"
elif [ -n "$crlf_unk" ]; then
    bad "script(s) ship to the FAT root but no line-ending check names them:$crlf_unk"
elif [ ! -f "$M/collect.sh" ]; then
    bad "the FAT-root script enumeration saw $crlf_seen file(s) but not collect.sh -- it is not looking at this image's FAT root"
else
    ok "every one of the $crlf_seen .sh/.py files at the FAT root is named in the line-ending list above (collect.sh seen, positive control)"
fi

echo
echo "=========== 9. no Wi-Fi credentials anywhere in the build =========="
# THE HAZARD. FATTOOLS copies $PORT/wifi.txt to the FAT root unconditionally.
# It has always shipped as a blank template, so nobody has ever been hurt by
# that -- but the first person who fills the BUILD copy in, instead of the copy
# on their own stick, ships their PSK in cleartext at the FAT root of every
# stick written from that image, and every existing check stays green, because
# to all of them the file is simply present and matches its source.
#
# rebuild_image.sh now refuses to build on a filled-in wifi.txt. This section
# is the SECOND, INDEPENDENT gate, and it is the one that matters, because it
# reads the bytes back OUT OF THE IMAGE rather than out of the build tree. A
# build gate can be bypassed by a hand-copied file or a future edit to the
# copy list; the image cannot lie about what is in it.
#
# STRICTER THAN THE CONSUMER, DELIBERATELY: book3go-net-up takes only the first
# PSK= line, so a secret on a second one would be invisible to the reader and
# still be on the stick. Every PSK= line counts here.
#
# The secret is NEVER printed, on any path. Only the number of lines carrying
# one, and their length.
psk_lines() {   # psk_lines <file> -> count of non-empty PSK= lines, or MISSING
    [ -f "$1" ] || { echo MISSING; return; }
    grep -icE '^[[:space:]]*PSK[[:space:]]*=[[:space:]]*[^[:space:]]' "$1" || true
}
ssid_lines() {
    [ -f "$1" ] || { echo MISSING; return; }
    grep -icE '^[[:space:]]*SSID[[:space:]]*=[[:space:]]*[^[:space:]]' "$1" || true
}

# --- three controls, run every time, because a leak detector that cannot fire
# --- is worse than none. This project has shipped two checks that passed on
# --- any input; both were found by feeding them garbage. So feed this one
# --- garbage on every run instead of trusting that someone did it once.
WCTL=$(mktemp)
printf 'SSID=HomeNet\nPSK=hunter2hunter2\n' > "$WCTL"
n=$(psk_lines "$WCTL")
if [ "$n" = "1" ]; then ok "PSK detector fires on a filled-in wifi.txt (control)"
else bad "PSK detector is BROKEN -- filled-in control reported '$n', expected 1"; fi
n=$(ssid_lines "$WCTL")
if [ "$n" = "1" ]; then ok "SSID detector fires on a filled-in wifi.txt (control)"
else bad "SSID detector is BROKEN -- filled-in control reported '$n', expected 1"; fi
# The awkward shapes the real file will never have but a hand-edit will:
# lowercase key, spaces around the =, and a SECOND PSK line that the consumer's
# head -1 would skip straight past.
printf 'SSID=\npsk = s3cret\nPSK=\nPSK=second-one\n' > "$WCTL"
n=$(psk_lines "$WCTL")
if [ "$n" = "2" ]; then ok "PSK detector catches lowercase/spaced and NON-FIRST PSK lines (control, found 2)"
else bad "PSK detector missed a credential shape -- reported '$n', expected 2"; fi
rm -f "$WCTL"
WCTL=$(mktemp)
printf '# a comment\nSSID=\nPSK=\n' > "$WCTL"
n=$(psk_lines "$WCTL")
if [ "$n" = "0" ]; then ok "PSK detector stays quiet on a blank template (control)"
else bad "PSK detector FALSE-POSITIVES on a blank template -- reported '$n'"; fi
rm -f "$WCTL"
n=$(psk_lines /nonexistent/path/wifi.txt)
if [ "$n" = "MISSING" ]; then ok "PSK detector says MISSING, not 0, for an absent file (control)"
else bad "PSK detector returned '$n' for an absent file -- it would pass on a wrong path"; fi

# --- the real artifacts. The build tree first, then the copy INSIDE THE IMAGE.
for pair in "source:$PORT/wifi.txt" "SHIPPED(image FAT root):$M/wifi.txt"; do
    wlab=${pair%%:*}; wf=${pair#*:}
    np=$(psk_lines "$wf"); ns=$(ssid_lines "$wf")
    if [ "$np" = "MISSING" ]; then
        bad "wifi.txt $wlab is missing at $wf -- cannot say whether it carries a PSK"
    elif [ "$np" != "0" ]; then
        bad "wifi.txt $wlab CARRIES A PSK: $np non-empty PSK= line(s) (value not printed). A Wi-Fi password is in the build and would ship in cleartext at the FAT root."
    elif [ "$ns" != "0" ]; then
        bad "wifi.txt $wlab carries a non-empty SSID= ($ns line(s)) -- the shipped template must stay blank"
    else
        ok "wifi.txt $wlab is a blank template -- no non-empty PSK= or SSID= line"
    fi
done

# --- and the gate that is supposed to stop it at build time actually exists.
# Without this, deleting the gate from rebuild_image.sh would be silent: the
# blank template would still pass everything above, and the next filled-in file
# would sail through.
if grep -q 'WIFI_SRC' "$PORT/rebuild_image.sh" && \
   grep -q 'carries Wi-Fi credentials' "$PORT/rebuild_image.sh"; then
    ok "rebuild_image.sh still carries the build-time credential gate"
else
    bad "rebuild_image.sh has LOST its wifi.txt credential gate -- nothing refuses a filled-in template before it is copied"
fi

# --- nothing else in the two root filesystems may carry a pre-shared key
# --- either. A NetworkManager profile with psk= in it is the same leak by a
# --- different route, and it would be invisible to every check above.
nmleak=""
for pair in "live:$S" "installer:$T"; do
    nmlab=${pair%%:*}; nmr=${pair#*:}
    d="$nmr/etc/NetworkManager/system-connections"
    [ -d "$d" ] || continue
    for c in "$d"/*; do
        [ -f "$c" ] || continue
        grep -qiE '^[[:space:]]*psk[[:space:]]*=[[:space:]]*[^[:space:]]' "$c" \
            && nmleak="$nmleak $nmlab:$(basename "$c")"
    done
done
if [ -z "$nmleak" ]; then
    ok "no NetworkManager profile in either rootfs carries a psk="
else
    bad "NetworkManager profile(s) ship with a pre-shared key:$nmleak"
fi

# ---- r105: THIS ROUND'S PAYLOAD, FINGERPRINTED ON THE BUILT IMAGE ---------
# r100's lesson was that verify.sh carried fingerprints for every EARLIER
# round's payload and none for its own, so the one thing the round actually
# shipped was the one thing nothing asserted. Every string below is read back
# out of the MOUNTED IMAGE ($M), never out of $PORT: the tree is what we
# edited, the image is what the user boots, and r101 shipped a build from a
# stale tree while every source-side check stayed green.
echo
echo "== 22. r105 payload, read back out of the built image =="

if [ ! -d "$M" ] || [ ! -f "$M/collect.sh" ]; then
    bad "#22: the image FAT root is not mounted at $M (or carries no collect.sh) -- none of the r105 payload checks below could run"
else
    # 22a. The second, independent reading of the overlay stack (P2).
    for pair in         "79c is its own section, not a clause inside 79b::79c-overlay-mountinfo"         "79c reads the second kernel file::/proc/self/mountinfo"         "79c refuses to average a disagreement::DISAGREE: THE TWO KERNEL FILES DO NOT REPORT THE SAME"; do
        lab=${pair%%::*}; ndl=${pair#*::}
        grep -qaF "$ndl" "$M/collect.sh"             && ok "#22a $lab"             || bad "#22a the shipped collect.sh does not carry: $lab [$ndl]"
    done
    # AND IT MUST BE A SEPARATE capsh. A presence check on the string cannot
    # tell an independent section from the same text pasted inside 79b, which
    # is the whole point of the change: shared delivery is a shared failure.
    if grep -qaE '^capsh 79c-overlay-mountinfo ' "$M/collect.sh"; then
        ok "#22a 79c is invoked as its own capsh section (independent delivery, not just an independent parse)"
    else
        bad "#22a 79c's text is present but it is NOT its own capsh invocation -- both readings would be lost together"
    fi

    # 22b. The two procedures, in the file the user actually opens (P3).
    if [ -f "$M/READ-ME-FIRST.txt" ]; then
        for pair in             "the failed-install step exists::설치가 **실패**했을 때"             "it tells the user to re-run collect.sh::sudo bash /cdrom/collect.sh"             "it says WHY (the log is in RAM)::즉 **램에** 있고 재부팅하면 통째로 사라진다"             "the entry-3 extra-boot step exists::6, 7, 8 번을 돌린 뒤에는 한 번 더 부팅한다"             "it says WHY (only the next boot reads pstore)::다음 부팅의 collect.sh 만** 읽어낸다"; do
            lab=${pair%%::*}; ndl=${pair#*::}
            grep -qaF "$ndl" "$M/READ-ME-FIRST.txt"                 && ok "#22b $lab"                 || bad "#22b READ-ME-FIRST.txt on the stick does not carry: $lab [$ndl]"
        done
        # A procedure with no reason attached is a procedure the user skips
        # when they are tired and want to reboot and try again. Assert the
        # reason is NEAR the instruction, not merely somewhere in a 484-line
        # file -- the whole-file grep above passes on a reason buried 300
        # lines away.
        near=$(awk 'index($0,"설치가 **실패**했을 때"){f=NR} f && NR>=f && NR<=f+20 && index($0,"램에"){print "hit"; exit}' "$M/READ-ME-FIRST.txt")
        [ "$near" = "hit" ]             && ok "#22b the reason (/cow is RAM) is within 20 lines of the failed-install instruction"             || bad "#22b the failed-install instruction and its reason are more than 20 lines apart -- the reason is what makes the step get done"
        # CONTROL: the same proximity rule must be able to FAIL. Run it for a
        # phrase that is in the file but nowhere near that instruction.
        # The control phrase is chosen to be FAR below the anchor (>=80 lines),
        # not merely somewhere else: a phrase 26 lines away would make this
        # control pass today and silently stop controlling after six added lines.
        ctl=$(awk 'index($0,"설치가 **실패**했을 때"){f=NR} f && NR>=f && NR<=f+20 && index($0,"볼륨 업은 Fn+F8"){print "hit"; exit}' "$M/READ-ME-FIRST.txt")
        [ "$ctl" = "hit" ]             && bad "#22b CONTROL FAILED: the proximity test also matches an unrelated distant heading, so it proves nothing"             || ok "#22b proximity control: the same test correctly finds no match for an unrelated distant heading"
    else
        bad "#22b READ-ME-FIRST.txt is not on the stick -- neither r105 procedure could be checked"
    fi

    # 22c. The three measured collect.sh items (P4).
    for pair in         "54b names the medium-refused case separately::MEDIUM REFUSED THE COPY"         "54b names the partial case separately::54b: PARTIAL -- copied"         "54b names the nothing-produced case separately::no cp was attempted"         "a refused lock leaves an artifact on the stick::00-LOCK-REFUSED"         "the lock states its honest limit::The lock keeps the two"         "genpd, an unreadable file is not an absent domain::NOTHING WAS READ"         "the dmesg NOTE matches the branch actually taken::the console was NOT quieted"; do
        lab=${pair%%::*}; ndl=${pair#*::}
        grep -qaF "$ndl" "$M/collect.sh"             && ok "#22c $lab"             || bad "#22c the shipped collect.sh does not carry: $lab [$ndl]"
    done
    # The old single message must be GONE, not merely joined by new ones.
    # Absence, not presence: leaving it in place would let the ambiguous
    # sentence still print while every presence check above stayed green.
    if grep -qaF 'held no copyable files" | tee' "$M/collect.sh"; then
        bad "#22c 54b still carries the old unconditional \"held no copyable files\" message -- the two zero cases can still share it"
    else
        ok "#22c the old ambiguous 54b message is gone, not merely supplemented"
    fi

    # 22d. POSITIVE CONTROL for this whole section. Every check above is a
    # grep on a file at $M; if that path were wrong, or the file empty, they
    # would all fail loudly -- but if grep itself were mis-invoked they could
    # all pass vacuously. Assert a string that MUST be there and one that must
    # NOT, on the same file, with the same idiom.
    grep -qaF 'collecting into' "$M/collect.sh"         && ok "#22d control: the same grep idiom finds a string that must be in collect.sh"         || bad "#22d CONTROL FAILED: the grep idiom used by every #22 check cannot find a string known to be in collect.sh -- section 22 proved nothing"
    grep -qaF 'BOOK3GO_R105_CANARY_MUST_NOT_EXIST' "$M/collect.sh"         && bad "#22d CONTROL FAILED: the same grep idiom matched a string that is nowhere in the tree"         || ok "#22d control: the same grep idiom correctly finds nothing for a string that does not exist"
fi

# ---- r106: THIS ROUND'S PAYLOAD, READ BACK OUT OF THE BUILT IMAGE ----------
# R106-PLAN A1/A2/A3/A4, B, D1/D3, E. Every checker below is a FUNCTION that
# prints one line per complaint and returns non-zero if it has any. Each one
# is run TWICE: on the real artifact, and on at least one fixture built to
# make it fail. A checker that has never been seen to fail proves nothing --
# this project shipped two that passed on any input (section 9's comment).
# The fixtures are derived from the real artifact where possible (one defect
# injected), so a fixture failure is attributable to that one defect.
echo
echo "== 23. r106 payload, read back out of the built image =="

R6X=$(mktemp -d /tmp/r106fx.XXXXXX)
# ---------------------------------------------------------------- 23b. grubenv logic in grub.cfg
r6_grub_env() {
    local g="$1" f=0 ll dl pl
    [ -f "$g" ] || { echo "no such file $g"; return 1; }
    pl=$(grep -n '^set prefix=(memdisk)/boot/grub$' "$g" | head -1 | cut -d: -f1)
    [ -n "$pl" ] || { echo "no exact set prefix=(memdisk)/boot/grub -- standalone EFI modules may not load"; f=1; }
    ll=$(grep -n '^load_env -f /boot/grub/grubenv' "$g" | head -1 | cut -d: -f1)
    [ -n "$ll" ] || { echo "no 'load_env -f /boot/grub/grubenv' line -- GRUB never reads the choice"; f=1; }
    grep -q '^[[:space:]]*save_env -f /boot/grub/grubenv next_entry' "$g" || { echo "no 'save_env -f /boot/grub/grubenv next_entry' -- the choice is never cleared, it would stick"; f=1; }
    grep -q '^[[:space:]]*set default="${next_entry}"' "$g"            || { echo "no 'set default=\"\${next_entry}\"' -- the choice is read and ignored"; f=1; }
    grep -q '^set timeout=20' "$g" || { echo "timeout is not 20 -- a person must always be able to override"; f=1; }
    dl=$(grep -n '^set default=0' "$g" | tail -1 | cut -d: -f1)
    [ -n "$dl" ] || { echo "no 'set default=0'"; f=1; }
    [ -n "$ll" ] && [ -n "$dl" ] && [ "$dl" -gt "$ll" ] && { echo "set default=0 at line $dl comes AFTER load_env (line $ll) and overrides the choice"; f=1; }
    [ -n "$pl" ] && [ -n "$ll" ] && [ "$pl" -lt "$ll" ] || { echo "GRUB prefix must be set before load_env"; f=1; }
    return $f
}
# ---------------------------------------------------------------- 23c. the grubenv file
r6_grubenv_file() {
    local e="$1" f=0 sz l
    [ -f "$e" ] || { echo "$e does not exist -- GRUB cannot create it on FAT, so save_env would fail"; return 1; }
    sz=$(stat -c %s "$e"); [ "$sz" = 1024 ] || { echo "$e is $sz bytes, GRUB needs exactly 1024"; f=1; }
    [ "$(head -1 "$e")" = "# GRUB Environment Block" ] || { echo "$e does not start with '# GRUB Environment Block'"; f=1; }
    l=$(grub-editenv "$e" list 2>&1) || { echo "grub-editenv list failed: $l"; return 1; }
    [ -z "$l" ] || { echo "$e ships with variables set: $(echo "$l" | tr '\n' ' ') -- a next_entry here would send the FIRST boot of every stick to a test"; f=1; }
    return $f
}
# ---------------------------------------------------------------- 23d. autoinstall
r6_autoinstall() {
    python3 - "$1" <<'R6PY'
import sys, json
try:
    import yaml
    d = yaml.safe_load(open(sys.argv[1], encoding='utf-8'))
except Exception as e:
    print('cannot parse %s: %s' % (sys.argv[1], e)); sys.exit(1)
a = (d or {}).get('autoinstall') or {}
bad = []
isec = a.get('interactive-sections') or []
if 'storage' not in isec and '*' not in isec:
    bad.append('storage is not in interactive-sections -- the disk screen would not be shown to the user')
if 'storage' in a:
    bad.append('an autoinstall "storage:" section is present -- the disk would be laid out without the user choosing')
apt = a.get('apt') or {}
if 'sources' in apt:
    bad.append('apt has a "sources:" stanza again -- the r105 duplicate /opt/local-repo definition that stopped apt')
if apt.get('preserve_sources_list') is not True:
    bad.append('apt.preserve_sources_list is not true -- local-kernel.sources would not reach the target')
if 'local-repo' in json.dumps(a):
    bad.append('the autoinstall itself names local-repo somewhere -- a second definition of the repo')
for b in bad: print(b)
sys.exit(1 if bad else 0)
R6PY
}
# ---------------------------------------------------------------- 23e. exactly one /opt/local-repo source in the target
r6_localrepo_once() {
    local r="$1" f=0 n files ln lf
    files=$(ls "$r/etc/apt/sources.list" "$r"/etc/apt/sources.list.d/*.list "$r"/etc/apt/sources.list.d/*.sources 2>/dev/null)
    [ -n "$files" ] || { echo "no apt source files under $r/etc/apt at all"; return 1; }
    n=$(for x in $files; do grep -v '^[[:space:]]*#' "$x" | grep -c 'local-repo'; done | awk '{s+=$1} END {print s+0}')
    [ "$n" = 1 ] || { echo "$n non-comment lines name local-repo across the target's apt sources (want exactly 1):"; for x in $files; do grep -Hn -v '^[[:space:]]*#' "$x" | grep 'local-repo'; done; return 1; }
    lf=$(for x in $files; do grep -v '^[[:space:]]*#' "$x" | grep -q 'local-repo' && echo "$x"; done)
    ln=$(grep -v '^[[:space:]]*#' "$lf" | grep 'local-repo')
    case "$ln" in
        *'file:///opt/local-repo'*) ;;
        *) echo "the one local-repo line does not point at file:///opt/local-repo: $ln"; f=1 ;;
    esac
    if ! printf '%s' "$ln" | grep -q 'trusted=yes' && ! grep -qiE '^Trusted:[[:space:]]*yes' "$lf"; then
        echo "the one local-repo definition ($lf) is not trusted=yes -- the flat repo has no Release file"; f=1
    fi
    return $f
}
# ---------------------------------------------------------------- 23f. next-boot helper + boot-time clear, installed
r6_nextboot() {
    local r="$1" f=0 nb gc u bn bl safe
    nb="$r/usr/local/sbin/book3go-next-boot"; gc="$r/usr/local/sbin/book3go-grubenv-clear"
    u="$r/etc/systemd/system/book3go-grubenv-clear.service"
    bn="$r/usr/local/sbin/book3go-arm-bootnext"; bl="$r/usr/local/sbin/book3go-efi-bootlog"
    safe="$r/usr/local/sbin/book3go-safe-reboot"
    [ -x "$nb" ] || { echo "no executable $nb"; f=1; }
    [ -x "$gc" ] || { echo "no executable $gc"; f=1; }
    [ -x "$r/usr/bin/grub-editenv" ] || { echo "no /usr/bin/grub-editenv in the tree -- neither helper can work"; f=1; }
    [ -f "$u" ] || { echo "no $u"; f=1; }
    [ -e "$r/etc/systemd/system/sysinit.target.wants/book3go-grubenv-clear.service" ] || { echo "book3go-grubenv-clear.service is not enabled (no sysinit.target.wants link, or it dangles)"; f=1; }
    [ -x "$bn" ] || { echo "no executable $bn"; f=1; }
    [ -x "$bl" ] || { echo "no executable $bl"; f=1; }
    [ -x "$safe" ] || { echo "no executable $safe"; f=1; }
    [ -f "$r/etc/systemd/system/book3go-arm-bootnext.service" ] || { echo "no BootNext oneshot unit"; f=1; }
    [ -f "$r/etc/systemd/system/book3go-efi-bootlog.service" ] || { echo "no per-boot EFI log unit"; f=1; }
    [ -e "$r/etc/systemd/system/multi-user.target.wants/book3go-arm-bootnext.service" ] || { echo "BootNext oneshot is not enabled"; f=1; }
    [ -e "$r/etc/systemd/system/multi-user.target.wants/book3go-efi-bootlog.service" ] || { echo "per-boot EFI log unit is not enabled"; f=1; }
    if [ -f "$nb" ]; then
        sh -n "$nb" 2>/dev/null || { echo "book3go-next-boot does not parse"; f=1; }
        grep -q '^G=/cdrom/boot/grub/grubenv$' "$nb"             || { echo "book3go-next-boot does not name /cdrom/boot/grub/grubenv"; f=1; }
        grep -qF 'grub-editenv "$G" set next_entry="$A"' "$nb"   || { echo "book3go-next-boot does not set next_entry"; f=1; }
        grep -qF 'after=$(grub-editenv "$G" list' "$nb"          || { echo "book3go-next-boot does not read the file back"; f=1; }
        grep -q '^sync$' "$nb"                                   || { echo "book3go-next-boot does not sync"; f=1; }
        grep -qF '/usr/local/sbin/book3go-arm-bootnext' "$nb"     || { echo "book3go-next-boot does not set/read back firmware BootNext"; f=1; }
    fi
    if [ -f "$gc" ]; then
        sh -n "$gc" 2>/dev/null || { echo "book3go-grubenv-clear does not parse"; f=1; }
        grep -q '^G=/cdrom/boot/grub/grubenv$' "$gc"             || { echo "book3go-grubenv-clear does not name /cdrom/boot/grub/grubenv"; f=1; }
        grep -qF 'grub-editenv "$G" unset next_entry; urc=$?' "$gc" || { echo "book3go-grubenv-clear does not unset next_entry AND keep its exit code"; f=1; }
        grep -qF '/dev/kmsg' "$gc"                               || { echo "book3go-grubenv-clear does not log to /dev/kmsg (a failure would be invisible after a reset)"; f=1; }
    fi
    if [ -f "$bn" ]; then
        sh -n "$bn" 2>/dev/null || { echo "book3go-arm-bootnext does not parse"; f=1; }
        grep -Fq 's/^BootCurrent:' "$bn" || { echo "BootNext helper does not read BootCurrent"; f=1; }
        grep -q 'efibootmgr -n "\$current"' "$bn" || { echo "BootNext helper does not select the current EFI entry"; f=1; }
        grep -Fq 'readback=${next:-empty}' "$bn" || { echo "BootNext helper does not log read-back"; f=1; }
    fi
    if [ -f "$bl" ]; then
        sh -n "$bl" 2>/dev/null || { echo "book3go-efi-bootlog does not parse"; f=1; }
        grep -q 'efibootmgr -v' "$bl" || { echo "per-boot logger does not save efibootmgr -v"; f=1; }
    fi
    if [ -f "$safe" ]; then
        sh -n "$safe" 2>/dev/null || { echo "book3go-safe-reboot does not parse"; f=1; }
        grep -q 'sync' "$safe" && grep -q 'mount -o remount,ro /cdrom' "$safe" && grep -q '/sbin/reboot -f' "$safe" \
            || { echo "safe reboot does not sync, remount /cdrom read-only, then reboot"; f=1; }
        grep -qF '/usr/local/sbin/book3go-arm-bootnext' "$safe" && grep -q 'refusing reboot' "$safe" \
            || { echo "safe reboot does not re-arm/read back USB BootNext and fail closed"; f=1; }
        awk '/mount -o remount,ro \/cdrom/ { ro=NR } /^if ! \/usr\/local\/sbin\/book3go-arm-bootnext/ { arm=NR } /\/sbin\/reboot -f/ { reboot=NR } END { exit !(ro && arm > ro && reboot > arm) }' "$safe" \
            || { echo "safe reboot must perform the final BootNext read-back after remount-ro, immediately before reboot"; f=1; }
    fi
    return $f
}
# ---------------------------------------------------------------- 23g. READ-ME-FIRST
r6_readme() {
    local p="$1" f=0 d nocr near
    [ -f "$p" ] || { echo "no $p"; return 1; }
    d=$(tr -d '\r' < "$p" | grep -oE '^ \[[0-9A-Za-z]+\]' | sort | uniq -d | tr '\n' ' ')
    [ -z "$d" ] || { echo "duplicate step labels: $d(r105 had [4b] twice)"; f=1; }
    nocr=$(( $(wc -l < "$p") - $(grep -c $'\r$' "$p") )); [ "$nocr" = 0 ] || { echo "$nocr lines have no CR -- the file is CRLF on purpose (Notepad)"; f=1; }
    for ndl in '0 -> 2 -> 0 -> 3 -> 0 -> 5 -> 0 -> 6 -> 0 -> 7 -> 0 -> 8 -> 0' 'sudo book3go-next-boot' 'wifi.txt' 'KM5L9001DM-B424' 'Use an entire' '글자(sda 등)로 알아보지 않는다' '메뉴는 아홉이다(0~8)' '숫자는 0~8.' '멈출 수 있음 (자동, may hang' 'book3go-live-run' 'book3go-suspend' 'multipath'; do
        grep -qaF "$ndl" "$p" || { echo "missing: [$ndl]"; f=1; }
    done
    near=$(tr -d '\r' < "$p" | awk 'index($0,"설치가 **실패**했을 때"){a=NR} a && NR>a && NR<=a+30 && index($0,"**저널에** 있다"){print "hit"; exit}')
    [ "$near" = hit ] || { echo "the failed-install step does not say, within 30 lines, that the cause is in the journal"; f=1; }
    return $f
}
# ---------------------------------------------------------------- 23i. collect.sh r106 items
r6_collect() {
    local c="$1" f=0 b84
    [ -f "$c" ] || { echo "no $c"; return 1; }
    for ndl in 'cp -rL /var/log/installer/curtin-install' 'installer-curtin-install/' 'lock acquired: method=flock' 'lock acquired: method=pidfile' \
               'for run in 1 2 3' 'GLMARK2 SUMMARY' 'cur_freq DURING run' 'trans_stat BEFORE run' 'only the parser is' \
               'LIVE install overlays still mounted this boot'; do
        grep -qaF -- "$ndl" "$c" || { echo "missing: [$ndl]"; f=1; }
    done
    grep -qaE '^capsh 02c-grubenv ' "$c" || { echo "no 02c-grubenv section"; f=1; }
    grep -qaF 'before the decode these all read suspended' "$c" && { echo "96c still carries the stale '(before the decode these all read suspended)' header"; f=1; }
    b84=$(awk '/^capsh 84-local-repo /{on=1} on{print} on && /^# 90 /{exit}' "$c")
    printf '%s\n' "$b84" | grep -qF 'cat -A "$f"'            || { echo "section 84 does not cat -A the target's apt sources"; f=1; }
    printf '%s\n' "$b84" | grep -qF 'etc/apt/sources.list.d' || { echo "section 84 does not read sources.list.d"; f=1; }
    # comments may NAME it (they explain the ban); only a non-comment read counts
    grep -av '^[[:space:]]*#' "$c" | grep -qa 'cat[^|]*clk_summary\|< */sys/kernel/debug/clk/clk_summary' && { echo "collect.sh READS clk_summary -- that hard-locks CPU 2"; f=1; }
    return $f
}
# ---------------------------------------------------------------- 23j. test-modem-start.sh (I3's items)
r6_modem_script() {   # r109: K3's assertions on the shipped copy (observe mode p2, read-only diagnostics)
    local s="$1" f=0 ndl
    [ -f "$s" ] || { echo "no $s"; return 1; }
    bash -n "$s" 2>/dev/null || { echo "bash -n fails"; f=1; }
    for ndl in 'ROUND=r110' 'p2|default|online)' '00000000a08000000000000000300000' 'MODE=observe' 'qmi_redact' \
               'RMTFS_OWNER" = script ] && kill' 'whole=${h:-READ-FAILED}' 'modem.started' 'VERDICT' 'UIM absent expected' \
               'CANARY writing start to' '/dev/kmsg' 'O_RDWR-open is NOT a write test'; do
        grep -qaF -- "$ndl" "$s" || { echo "missing: [$ndl]"; f=1; }
    done
    [ "$(grep -c '9c9000000000000000280000' "$s")" = 0 ] || { echo "the retired 9c900000 expectation is back"; f=1; }
    grep -av '^[[:space:]]*#' "$s" | grep -qa -- '--dms-get-ids' && { echo "--dms-get-ids is back in code (prints IMEI)"; f=1; }
    # r110: the ONE approved write (online) and its optional low-power set-back
    # are excluded here; fixtures/r110-modem-checks.sh (A1-A3) pins them.
    grep -av '^[[:space:]]*#' "$s" | grep -avE -- '--dms-set-operating-mode=(online|low-power)' | grep -qaE -- '--(dms|nas|wds|uim|pdc)-(set|start|reset|verify|change)' \
        && { echo "a writing qmicli call: $(grep -anE -- '--(dms|nas|wds|uim|pdc)-(set|start|reset|verify|change)' "$s" | grep -vE -- '--dms-set-operating-mode=(online|low-power)' | head -2 | tr '\n' ' ')"; f=1; }
    grep -av '^[[:space:]]*#' "$s" | grep -qaE 'clk_summary|grep -r[^ ]* /sys/kernel/debug' && { echo "clk_summary / recursive debugfs grep"; f=1; }
    # every start/stop write sits inside a MODE=self branch (observe mode never writes state)
    awk '/^[[:space:]]*#/ {next}
         /echo (start|stop) > "\$R\/state"/ { g=0; for (i=1;i<=d;i++) if (st[i]) g=1; if ($0 ~ /"\$MODE" = self/) g=1; if (!g) { print "unguarded: " NR ": " $0; bad=1 } }
         /^[[:space:]]*if .*[; ]fi([[:space:];]|$)/ {next}
         /^[[:space:]]*if \[ "\$MODE" = self \]; then/ {d++; st[d]=1; next}
         /^[[:space:]]*if \[ "\$MODE" = observe \]; then/ {d++; st[d]=2; next}
         /^[[:space:]]*else([[:space:]]|$)/ {if (d>0 && st[d]==2) st[d]=1; else if (d>0 && st[d]==1) st[d]=0; next}
         /^[[:space:]]*elif / {if (d>0) st[d]=0; next}
         /^[[:space:]]*if / {d++; st[d]=0; next}
         /^[[:space:]]*fi([[:space:];]|$)/ {if (d>0) d--; next}
         END { exit bad }' "$s" || { echo "a start/stop write to \$R/state is outside every MODE=self branch"; f=1; }
    grep -qaF 'echo "r95:' "$s" && { echo "still carries the stale 'r95:' label"; f=1; }
    grep -av '^[[:space:]]*#' "$s" | grep -qaE '>[^|&]*qcom_rmtfs_mem' && { echo "writes to /dev/qcom_rmtfs_mem*: $(grep -anE '>[^|&]*qcom_rmtfs_mem' "$s" | grep -v ':[[:space:]]*#' | head -2 | tr '\n' ' ')"; f=1; }
    grep -av '^[[:space:]]*#' "$s" | grep -qaE 'of=/dev/|of="?\$d([^a-zA-Z0-9_]|$)|> *"?\$d([^a-zA-Z0-9_]|$)' \
        && { echo "something that looks like a write to a block device / EFS partition: $(grep -anE 'of=/dev/|of="?\$d([^a-zA-Z0-9_]|$)|> *"?\$d([^a-zA-Z0-9_]|$)' "$s" | head -3 | tr '\n' ' ')"; f=1; }
    return $f
}

# ---------------------------------------------------------------- 23k. entry 2 audio stages (r107 K0/D0/D2/P1/P2/A1/A2/P3)
r6_audio() {   # r6_audio <test-audio.sh> <rec.py> -- r108: J2's assertions A1-A9 (A10 = pinned md5, in #24)
    local A="$1" R="$2" f=0 ndl names n
    [ -f "$A" ] || { echo "no $A"; return 1; }
    [ -f "$R" ] || { echo "no $R"; return 1; }
    # A9 syntax
    if command -v dash >/dev/null 2>&1; then dash -n "$A" 2>/dev/null || { echo "dash -n fails"; f=1; }; else sh -n "$A" 2>/dev/null || { echo "sh -n fails"; f=1; }; fi
    python3 -c 'import ast,sys; ast.parse(open(sys.argv[1], encoding="utf-8").read())' "$R" 2>/dev/null || { echo "rec.py does not parse"; f=1; }
    # A1 rec.py never READS a control value (docstrings/comments may name it)
    # A call needs an attribute access (lib.snd_ctl_elem_read) or the symbol
    # as a string (getattr/dlsym); the two docstrings that NAME it have neither.
    grep -vE '^\s*#' "$R" | grep -qE "\.snd_ctl_elem_read\b|[\"']snd_ctl_elem_read[\"']" \
        && { echo "rec.py calls snd_ctl_elem_read (a mixer READ): $(grep -nE "\.snd_ctl_elem_read\b|[\"']snd_ctl_elem_read[\"']" "$R" | head -2 | tr '\n' ' ')"; f=1; }
    grep -q '^import subprocess' "$R" && { echo "rec.py imports subprocess again"; f=1; }
    # A2 L0 modes
    for ndl in '"--check"' '"--list"' 'snd_ctl_elem_list' '"--sets-file"'; do
        grep -qF -- "$ndl" "$R" || { echo "rec.py missing L0 piece: [$ndl]"; f=1; }
    done
    # A3 r107's wrong names are gone from the writer
    grep -qE 'INT[01]_1 DEM MUX' "$A" && { echo "test-audio.sh still names RX INTn_1 DEM MUX (the real name has no _1)"; f=1; }
    for ndl in 'MIC BIAS2 Switch' 'AMIC2 Switch' 'INP0=AUX_OUT'; do
        grep -qF -- "$ndl" "$A" && { echo "test-audio.sh still names a control that does not exist: [$ndl]"; f=1; }
    done
    # A4 correct names present
    for ndl in 'RX INT0 DEM MUX=CLSH_DSM_OUT' 'TX DMIC MUX0=DMIC$tn' 'ADC1 Volume=20' 'HDR12 MUX=NO_HDR12' 'ADC2_MIXER Switch=1' 'RX INT2_1 INTERP=RX INT2_1 MIX1'; do
        grep -qF -- "$ndl" "$A" || { echo "test-audio.sh missing r108 route: [$ndl]"; f=1; }
    done
    # A5 every control a stage writes has a reset line (behavioural: parsed, not grepped for one name)
    names=$(awk '/^FE_PB=/{on=1} on' "$A" | grep -oE '"[^"]*"' | tr -d '"' \
            | grep -E '^[A-Za-z0-9_ ]+=[A-Za-z0-9_$ ]*$' | sed 's/=[^=]*$//' | sort -u)
    [ -n "$names" ] || { echo "A5: extracted no stage controls -- the parser examined nothing"; f=1; }
    reset=$(awk '/<<.EOF_RESET.$/{on=1; next} /^EOF_RESET$/{on=0} on' "$A")
    [ -n "$reset" ] || { echo "A5: no EOF_RESET reset table"; f=1; }
    while IFS= read -r n; do
        [ -n "$n" ] || continue
        printf '%s\n' "$reset" | grep -qF -- "$n=" || { echo "A5: stage writes [$n] but the reset table never resets it"; f=1; }
    done <<< "$names"
    # A6 RX mux ZERO-before-set: rx_macro_mux_put is not idempotent
    printf '%s\n' "$reset" | grep -qxF 'RX_MACRO RX0 MUX=ZERO' || { echo "A6: reset table lacks RX_MACRO RX0 MUX=ZERO"; f=1; }
    # A7 forbidden reads (code, not comment/echo)
    grep -vE '^\s*#' "$A" | grep -vE '^\s*echo ' | grep -qE 'clk_summary|amixer|codec_reg|regmap|grep -r[a-zA-Z]* [^|]*/sys/kernel/debug' \
        && { echo "A7: forbidden read in code: $(grep -nvE '^\s*#' "$A" | grep -vE '^[0-9]+:\s*echo ' | grep -E 'clk_summary|amixer|codec_reg|regmap|grep -r[a-zA-Z]* [^|]*/sys/kernel/debug' | head -2 | tr '\n' ' ')"; f=1; }
    # A8 canaries + summary file
    for ndl in 'kmsg "stage=$1 start"' 'kmsg "stage=$1 end"' 'kmsg "all-stages done"' '09-stage-summary.txt'; do
        grep -qF -- "$ndl" "$A" || { echo "A8: missing [$ndl]"; f=1; }
    done
    grep -qF "printf '<4>BOOK3GO-AUDIO %s" "$A" && grep -q '> /dev/kmsg' "$A" || { echo "A8: canaries do not reach /dev/kmsg"; f=1; }
    return $f
}

# ======================= run: fixtures first, then the real artifacts =======
GC6="$R6X/grub.cfg"
if mcopy -n -i "$IMG@@1048576" ::boot/grub/grub.cfg "$GC6" 2>/dev/null; then
    # 23a
    vg_23a "$GC6"
    # 23b
    r6_real "23b grub.cfg reads, applies and clears the one-shot next_entry" r6_grub_env "$GC6"
    grep -v '^load_env ' "$GC6" > "$R6X/fx-noload.cfg"
    r6_fx "grub.cfg with no load_env line" r6_grub_env "$R6X/fx-noload.cfg"
    grep -v '^set prefix=' "$GC6" > "$R6X/fx-noprefix.cfg"
    r6_fx "grub.cfg with standalone EFI memdisk prefix removed" r6_grub_env "$R6X/fx-noprefix.cfg"
    grep -v 'save_env' "$GC6" > "$R6X/fx-nosave.cfg"
    r6_fx "grub.cfg with no save_env (the choice would stick)" r6_grub_env "$R6X/fx-nosave.cfg"
    awk '{print} /^fi$/ && !d {print "set default=0"; d=1}' "$GC6" > "$R6X/fx-lateddefault.cfg"
    r6_fx "grub.cfg with set default=0 after the load_env block" r6_grub_env "$R6X/fx-lateddefault.cfg"
    sed 's/ noprompt / /g' "$GC6" > "$R6X/fx-noprompt.cfg"
    r6_fx "all kernel lines with noprompt removed" r6_grub_menu "$R6X/fx-noprompt.cfg"
else
    bad "#23 could not read grub.cfg back out of the image -- 23a/23b did not run"
fi

# 23c: the grubenv, by two routes -- the loop mount and mcopy -- and they must agree.
GE6="$R6X/grubenv"
if mcopy -n -i "$IMG@@1048576" ::boot/grub/grubenv "$GE6" 2>/dev/null; then
    r6_real "23c grubenv on the image (mcopy): 1024 bytes, GRUB header, no variables" r6_grubenv_file "$GE6"
    r6_real "23c grubenv on the image (loop mount)" r6_grubenv_file "$M/boot/grub/grubenv"
    if [ "$(md5sum < "$GE6")" = "$(md5sum < "$M/boot/grub/grubenv" 2>/dev/null)" ]; then ok "#23c the two routes read the same grubenv bytes"
    else bad "#23c mcopy and the loop mount disagree about boot/grub/grubenv"; fi
    head -c 1023 "$GE6" > "$R6X/fx-1023"
    r6_fx "grubenv of 1023 bytes" r6_grubenv_file "$R6X/fx-1023"
    cp "$GE6" "$R6X/fx-set"; grub-editenv "$R6X/fx-set" set next_entry=3
    r6_fx "grubenv shipped with next_entry=3" r6_grubenv_file "$R6X/fx-set"
    r6_fx "no grubenv at all" r6_grubenv_file "$R6X/does-not-exist"
else
    bad "#23c there is no boot/grub/grubenv on the image -- remote next-boot selection cannot work"
    r6_fx "no grubenv at all" r6_grubenv_file "$R6X/does-not-exist"
fi

# 23d: autoinstall, in BOTH trees. The live copy is the one subiquity reads.
for pair in "live:$S/autoinstall.yaml"; do   # r114: installer-tree copy removed (stale r112, read by nothing; 31c checks it is gone)
    r6_real "23d ${pair%%:*} autoinstall: storage interactive, no storage: layout, no sources:, preserve_sources_list" r6_autoinstall "${pair#*:}"
done
if [ -f "$S/autoinstall.yaml" ]; then
    python3 - "$S/autoinstall.yaml" "$R6X" <<'R6FX'
import sys, yaml, copy
src, out = sys.argv[1], sys.argv[2]
d = yaml.safe_load(open(src, encoding='utf-8'))
def dump(name, x): yaml.safe_dump(x, open(out + '/' + name, 'w', encoding='utf-8'))
x = copy.deepcopy(d); x['autoinstall'].setdefault('apt', {})['sources'] = {'book3go-local': {'source': 'deb [trusted=yes] file:///opt/local-repo ./'}}; dump('fx-sources.yaml', x)
x = copy.deepcopy(d); x['autoinstall']['interactive-sections'] = [s for s in x['autoinstall'].get('interactive-sections', []) if s != 'storage']; dump('fx-nostorage.yaml', x)
x = copy.deepcopy(d); x['autoinstall']['storage'] = {'layout': {'name': 'lvm'}}; dump('fx-layout.yaml', x)
R6FX
    r6_fx "autoinstall with the r105 sources: stanza back" r6_autoinstall "$R6X/fx-sources.yaml"
    r6_fx "autoinstall with storage dropped from interactive-sections" r6_autoinstall "$R6X/fx-nostorage.yaml"
    r6_fx "autoinstall with a storage: layout" r6_autoinstall "$R6X/fx-layout.yaml"
fi

# 23e: the target's apt sources, read out of server.squashfs.
r6_real "23e target (server.squashfs): exactly ONE /opt/local-repo source, trusted=yes" r6_localrepo_once "$T"
mkdir -p "$R6X/r2/etc/apt/sources.list.d" "$R6X/r0/etc/apt/sources.list.d" "$R6X/ru/etc/apt/sources.list.d"
cp "$T"/etc/apt/sources.list.d/* "$R6X/r2/etc/apt/sources.list.d/" 2>/dev/null
echo 'deb file:///opt/local-repo ./' > "$R6X/r2/etc/apt/sources.list.d/book3go-local.list"
r6_fx "target with a second /opt/local-repo definition (the r105 shape)" r6_localrepo_once "$R6X/r2"
echo '# only a comment naming /opt/local-repo' > "$R6X/r0/etc/apt/sources.list.d/x.list"
r6_fx "target with no /opt/local-repo source" r6_localrepo_once "$R6X/r0"
echo 'deb file:///opt/local-repo ./' > "$R6X/ru/etc/apt/sources.list.d/local-kernel.list"
r6_fx "target whose one local-repo line is not trusted=yes" r6_localrepo_once "$R6X/ru"

# ---------------------------------------------------------------- 23h. r111 apt + DNS (CHANGES.md 41, trial T27)
# resolv.conf: both trees must carry the systemd-resolved stub symlink, and no
# Docker Desktop DNS (192.168.65.x) may be baked in anywhere resolv/resolved.
r11_resolv() {
    local r="$1" f=0 t hits
    if [ -L "$r/etc/resolv.conf" ]; then
        t=$(readlink "$r/etc/resolv.conf")
        [ "$t" = ../run/systemd/resolve/stub-resolv.conf ] || { echo "$r/etc/resolv.conf -> $t (want ../run/systemd/resolve/stub-resolv.conf)"; f=1; }
    else
        echo "$r/etc/resolv.conf is not a symlink (a static file bakes one network's DNS into every install)"; f=1
    fi
    hits=$(grep -lsF "192.168.65." "$r/etc/resolv.conf" "$r"/etc/systemd/resolved.conf "$r"/etc/systemd/resolved.conf.d/* 2>/dev/null)
    [ -z "$hits" ] || { echo "Docker Desktop DNS 192.168.65.x in: $hits"; f=1; }
    return $f
}
# apt sources of the installed system: deb822 only, both files with the fields.
r11_aptsrc() {
    local r="$1" f=0 u="$1/etc/apt/sources.list.d/ubuntu.sources" l="$1/etc/apt/sources.list.d/local-kernel.sources" one s
    one=$(grep -HnsE '^[[:space:]]*deb(-src)?[[:space:]]' "$r/etc/apt/sources.list" "$r"/etc/apt/sources.list.d/*.list 2>/dev/null)
    [ -z "$one" ] || { echo "one-line apt entries remain (apt will ask for modernize-sources):"; echo "$one"; f=1; }
    if [ -f "$u" ]; then
        grep -qx 'Types: deb' "$u" || { echo "ubuntu.sources: no 'Types: deb'"; f=1; }
        grep -qx 'URIs: http://ports.ubuntu.com/ubuntu-ports/\?' "$u" || { echo "ubuntu.sources: URIs is not ports.ubuntu.com/ubuntu-ports"; f=1; }
        for s in resolute resolute-updates resolute-security; do
            grep -E '^Suites:' "$u" | tr ' ' '\n' | grep -qx "$s" || { echo "ubuntu.sources: suite $s missing"; f=1; }
        done
        [ "$(grep -c '^Components: main universe restricted multiverse$' "$u")" = "$(grep -c '^Types:' "$u")" ] \
            || { echo "ubuntu.sources: not every stanza has Components: main universe restricted multiverse"; f=1; }
        [ "$(grep -c '^Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg$' "$u")" = "$(grep -c '^Types:' "$u")" ] \
            || { echo "ubuntu.sources: not every stanza has the stock Signed-By keyring"; f=1; }
    else echo "no $u"; f=1; fi
    if [ -f "$l" ]; then
        grep -qx 'URIs: file:///opt/local-repo/\?' "$l" || { echo "local-kernel.sources: URIs is not file:///opt/local-repo"; f=1; }
        grep -qx 'Suites: \./' "$l"    || { echo "local-kernel.sources: Suites is not ./ (flat repo)"; f=1; }
        grep -qix 'Trusted: yes' "$l"  || { echo "local-kernel.sources: no 'Trusted: yes' (flat repo has no Release)"; f=1; }
        grep -qx 'Languages: none' "$l" || { echo "local-kernel.sources: no 'Languages: none' (Ign Translation-en noise)"; f=1; }
    else echo "no $l"; f=1; fi
    return $f
}
# autoinstall: hold kernel + DTB after the DTB install, name derived in-target.
r11_hold() {
    python3 - "$1" <<'R11PY'
import sys, yaml
a = (yaml.safe_load(open(sys.argv[1], encoding='utf-8')) or {}).get('autoinstall') or {}
lc = [c if isinstance(c, str) else ' '.join(c) for c in (a.get('late-commands') or [])]
bad = []
hold = [i for i, c in enumerate(lc) if 'apt-mark hold' in c]
dtb = [i for i, c in enumerate(lc) if 'apt-get install' in c and 'linux-dtb-galaxybook3go' in c]
if len(hold) != 1:
    bad.append('want exactly one apt-mark hold late-command, found %d' % len(hold))
else:
    c = lc[hold[0]]
    if not c.startswith('curtin in-target --'): bad.append('hold does not run via curtin in-target')
    if 'linux-dtb-galaxybook3go' not in c: bad.append('hold does not name linux-dtb-galaxybook3go')
    if 'dpkg-query -W "linux-image-[0-9]*"' not in c: bad.append('kernel package is not derived from dpkg-query linux-image-[0-9]*')
    if not dtb or hold[0] < dtb[0]: bad.append('hold runs before the DTB package is installed')
for b in bad: print(b)
sys.exit(1 if bad else 0)
R11PY
}
for pair in "live:$S" "installer:$T"; do
    r6_real "23h ${pair%%:*}: /etc/resolv.conf is the resolved stub symlink, no 192.168.65.x" r11_resolv "${pair#*:}"
done
r6_real "23h target: apt sources deb822 only (ubuntu.sources + local-kernel.sources)" r11_aptsrc "$T"
r6_real "23h live autoinstall: kernel+DTB apt-mark hold late-command" r11_hold "$S/autoinstall.yaml"   # r114: live copy
R11X="$R6X/r11"; rm -rf "$R11X"; mkdir -p "$R11X/st/etc" "$R11X/dk/etc/systemd/resolved.conf.d"
echo 'nameserver 1.1.1.1' > "$R11X/st/etc/resolv.conf"
r6_fx "tree with a static resolv.conf" r11_resolv "$R11X/st"
ln -s ../run/systemd/resolve/stub-resolv.conf "$R11X/dk/etc/resolv.conf"
printf '[Resolve]\nDNS=192.168.65.7\n' > "$R11X/dk/etc/systemd/resolved.conf.d/x.conf"
r6_fx "tree with the Docker DNS string in resolved.conf.d" r11_resolv "$R11X/dk"
if [ -d "$T/etc/apt/sources.list.d" ]; then
    for n in ol nt nu; do mkdir -p "$R11X/$n/etc/apt"; cp -a "$T/etc/apt/sources.list.d" "$R11X/$n/etc/apt/"; cp -a "$T/etc/apt/sources.list" "$R11X/$n/etc/apt/" 2>/dev/null; done
    echo 'deb [trusted=yes] file:///opt/local-repo ./' > "$R11X/ol/etc/apt/sources.list.d/local-kernel.list"
    r6_fx "target with the old one-line local-kernel.list back" r11_aptsrc "$R11X/ol"
    sed -i '/^Trusted:/d' "$R11X/nt/etc/apt/sources.list.d/local-kernel.sources" 2>/dev/null
    r6_fx "target whose local-kernel.sources lost Trusted: yes" r11_aptsrc "$R11X/nt"
    rm -f "$R11X/nu/etc/apt/sources.list.d/ubuntu.sources"
    r6_fx "target with no ubuntu.sources" r11_aptsrc "$R11X/nu"
fi
if [ -f "$S/autoinstall.yaml" ]; then
    grep -v 'apt-mark hold' "$S/autoinstall.yaml" > "$R11X/fx-nohold.yaml"
    r6_fx "autoinstall without the hold late-command" r11_hold "$R11X/fx-nohold.yaml"
    python3 -c 'import sys; s=open(sys.argv[1]).read(); open(sys.argv[2],"w").write(s.replace("dpkg-query -W \"linux-image-[0-9]*\"", "echo linux-image-7.3.0-rc3-dirty"))' "$S/autoinstall.yaml" "$R11X/fx-hard.yaml"
    r6_fx "autoinstall with the kernel name hard-coded" r11_hold "$R11X/fx-hard.yaml"
fi

# 23f: the Linux half of section B, in the LIVE tree (the only one with /cdrom).
r6_real "23f live: book3go-next-boot + book3go-grubenv-clear installed and enabled" r6_nextboot "$S"
mkdir -p "$R6X/nb/usr/local/sbin" "$R6X/nb/usr/bin" "$R6X/nb/etc/systemd/system"
cp -p "$S/usr/local/sbin/book3go-next-boot" "$S/usr/local/sbin/book3go-grubenv-clear" "$R6X/nb/usr/local/sbin/" 2>/dev/null
cp -p "$S/usr/bin/grub-editenv" "$R6X/nb/usr/bin/" 2>/dev/null
cp -p "$S/etc/systemd/system/book3go-grubenv-clear.service" "$R6X/nb/etc/systemd/system/" 2>/dev/null
r6_fx "live tree with the helpers but the clear unit NOT enabled" r6_nextboot "$R6X/nb"
mkdir -p "$R6X/empty"
    r6_fx "a tree with none of it" r6_nextboot "$R6X/empty"

# 23g: READ-ME-FIRST on the stick.
r6_real "23g READ-ME-FIRST: unique step labels, CRLF, r110 boot order, next-boot, wifi.txt, storage warning, journal line, live helpers" r6_readme "$M/READ-ME-FIRST.txt"
if [ -f "$M/READ-ME-FIRST.txt" ]; then
    sed 's/^ \[4a\]/ [4b]/' "$M/READ-ME-FIRST.txt" > "$R6X/fx-dup4b.txt"
    r6_fx "READ-ME-FIRST with [4b] twice again" r6_readme "$R6X/fx-dup4b.txt"
    grep -avF '0 -> 2 -> 0 -> 3 -> 0 -> 5 -> 0 -> 6 -> 0 -> 7 -> 0 -> 8 -> 0' "$M/READ-ME-FIRST.txt" > "$R6X/fx-noorder.txt"
    sed 's/숫자는 0~8\./숫자는 0~7./' "$M/READ-ME-FIRST.txt" > "$R6X/fx-readme09.txt"
    r6_fx "READ-ME-FIRST still saying 0~7 (r109)" r6_readme "$R6X/fx-readme09.txt"
    r6_fx "READ-ME-FIRST without the boot order" r6_readme "$R6X/fx-noorder.txt"
    tr -d '\r' < "$M/READ-ME-FIRST.txt" > "$R6X/fx-lf.txt"
    r6_fx "READ-ME-FIRST converted to LF" r6_readme "$R6X/fx-lf.txt"
fi

# 23i: collect.sh on the stick.
r6_real "23i collect.sh: curtin-install copy, 84 cat -A, live overlays, lock line, glmark2 x3 + in-run freq, 02c, 79c/96c wording" r6_collect "$M/collect.sh"
if [ -f "$M/collect.sh" ]; then
    grep -avF 'lock acquired: method=' "$M/collect.sh" > "$R6X/fx-nolock.sh"
    r6_fx "collect.sh without the lock-acquired line" r6_collect "$R6X/fx-nolock.sh"
    sed '/^capsh 84-local-repo /,/^# 90 /{/cat -A/d}' "$M/collect.sh" > "$R6X/fx-84nocat.sh"
    r6_fx "collect.sh whose section 84 lost cat -A" r6_collect "$R6X/fx-84nocat.sh"
    sed 's/read AFTER the decode (this section takes no before-decode reading; do not assume one)/(before the decode these all read suspended)/' "$M/collect.sh" > "$R6X/fx-96c.sh"
    r6_fx "collect.sh with the stale 96c header restored" r6_collect "$R6X/fx-96c.sh"
    { cat "$M/collect.sh"; echo 'capsh 99-x "cat /sys/kernel/debug/clk/clk_summary"'; } > "$R6X/fx-clk.sh"
    r6_fx "collect.sh with a clk_summary read injected" r6_collect "$R6X/fx-clk.sh"
fi

# 23j: test-modem-start.sh on the stick (r108: J3's assertions). Fixture: the r105 script (pinned).
r6_real "23j test-modem-start.sh (K3 r109, r110 round): ROUND=r110, p2 observe mode, a0800000/no-vmid, redaction, no writing qmicli, guarded start/stop, no rmtfs_mem or block-device writes" r6_modem_script "$M/test-modem-start.sh"
MFX=/root/port/fixtures/r106-test-modem-start.pre-r106.sh
if [ "$(md5sum < "$MFX" 2>/dev/null | cut -c1-32)" = "17ec8904a226eb99cf6d759f54d4f2ed" ]; then
    r6_fx "the r105 test-modem-start.sh (fixtures/, md5 17ec8904)" r6_modem_script "$MFX"
else
    bad "#23j fixture $MFX is missing or not the pinned r105 copy -- the modem-script checker was not shown to fail"
fi
if [ -f "$M/test-modem-start.sh" ]; then
    { cat "$M/test-modem-start.sh"; printf '%s\n' 'd=/dev/disk/by-partlabel/modemst1' 'dd if=/dev/zero of=$d bs=4k count=1'; } > "$R6X/fx-efswrite.sh"
    r6_fx "test-modem-start.sh with an EFS write injected" r6_modem_script "$R6X/fx-efswrite.sh"
    { cat "$M/test-modem-start.sh"; echo 'echo x > /dev/qcom_rmtfs_mem1'; } > "$R6X/fx-rmtfsmem.sh"
    r6_fx "test-modem-start.sh with a write to /dev/qcom_rmtfs_mem1 (J3 fixture)" r6_modem_script "$R6X/fx-rmtfsmem.sh"
    sed 's/^ROUND=r110/ROUND=r109/' "$M/test-modem-start.sh" > "$R6X/fx-r108round.sh"
    r6_fx "test-modem-start.sh still labelled ROUND=r109" r6_modem_script "$R6X/fx-r108round.sh"
    { cat "$M/test-modem-start.sh"; echo 'EXP=000000009c9000000000000000280000'; } > "$R6X/fx-k3-2.sh"
    r6_fx "K3-2 old 9c900000 table restored" r6_modem_script "$R6X/fx-k3-2.sh"
    { sed -n '1,/^ROUND=/p' "$M/test-modem-start.sh"; echo 'echo stop > "$R/state"'; sed '1,/^ROUND=/d' "$M/test-modem-start.sh"; } > "$R6X/fx-k3-3b.sh"
    r6_fx "K3-3 an unguarded echo stop > \$R/state (outside MODE=self)" r6_modem_script "$R6X/fx-k3-3b.sh"
    { cat "$M/test-modem-start.sh"; echo 'qmicli -d qrtr://0 --dms-get-ids'; } > "$R6X/fx-k3-4.sh"
    r6_fx "K3-4 --dms-get-ids re-added" r6_modem_script "$R6X/fx-k3-4.sh"
    { cat "$M/test-modem-start.sh"; echo 'qmicli -d qrtr://0 --wds-start-network=apn=x'; } > "$R6X/fx-k3-5.sh"
    r6_fx "K3-5 --wds-start-network added" r6_modem_script "$R6X/fx-k3-5.sh"
    sed 's/RMTFS_OWNER" = script \] && kill/RMTFS_OWNER" = anyone ] \&\& kill/' "$M/test-modem-start.sh" > "$R6X/fx-k3-6.sh"
    r6_fx "K3-6 rmtfs kill no longer restricted to the script's own daemon" r6_modem_script "$R6X/fx-k3-6.sh"
    grep -vF 'UIM absent expected' "$M/test-modem-start.sh" > "$R6X/fx-k3-9.sh"
    r6_fx "K3-9 verdict without the no-SIM note" r6_modem_script "$R6X/fx-k3-9.sh"
fi

# 23k: entry 2's audio scripts on the stick (r108: J2's A1-A9).
# r110: test-audio.sh was rewritten by L2 (VA mode, name-resolved FE/PCM);
# its assertions are fixtures/r110-audio-checks.sh (#26h). 23k/25e still run
# their must-fail fixtures (the checkers can fire) but their verdict on the
# r110 file is informational.
r6_info() { local lab="$1"; shift; local out; out=$("$@" 2>&1) && info "#23 $lab: passes" || { info "#23 $lab: superseded by #26h (r110-audio-checks):"; printf '%s\n' "$out" | sed 's/^/          /'; }; }
r6_info "23k test-audio.sh + rec.py: L0 name check, r108 routes, reset table covers every stage write, RX0 ZERO-first, no reads, canaries" r6_audio "$M/test-audio.sh" "$M/rec.py"
if [ -f "$M/test-audio.sh" ] && [ -f "$M/rec.py" ]; then
    { cat "$M/rec.py"; echo '        a.snd_ctl_elem_read(self.h, val)'; } > "$R6X/fx-r-read.py"
    r6_fx "A1 rec.py with a snd_ctl_elem_read call" r6_audio "$M/test-audio.sh" "$R6X/fx-r-read.py"
    grep -vF '"--sets-file"' "$M/rec.py" > "$R6X/fx-r-nosets.py"
    r6_fx "A2 rec.py without --sets-file" r6_audio "$M/test-audio.sh" "$R6X/fx-r-nosets.py"
    { cat "$M/test-audio.sh"; echo 'X="RX INT0_1 DEM MUX=CLSH_DSM_OUT"'; } > "$R6X/fx-a-oldname.sh"
    r6_fx "A3 test-audio.sh with the r107 name RX INT0_1 DEM MUX" r6_audio "$R6X/fx-a-oldname.sh" "$M/rec.py"
    sed 's/ADC1 Volume=20/ADC1 Volume=0/g' "$M/test-audio.sh" > "$R6X/fx-a-novol.sh"
    r6_fx "A4 test-audio.sh without ADC1 Volume=20" r6_audio "$R6X/fx-a-novol.sh" "$M/rec.py"
    grep -vx 'LO Switch=0' "$M/test-audio.sh" > "$R6X/fx-a-nolo.sh"
    r6_fx "A5 test-audio.sh with the 'LO Switch=0' reset line deleted (J2 fixture)" r6_audio "$R6X/fx-a-nolo.sh" "$M/rec.py"
    grep -vx 'RX_MACRO RX0 MUX=ZERO' "$M/test-audio.sh" > "$R6X/fx-a-nozero.sh"
    r6_fx "A6 test-audio.sh without RX_MACRO RX0 MUX=ZERO in the reset table" r6_audio "$R6X/fx-a-nozero.sh" "$M/rec.py"
    { cat "$M/test-audio.sh"; echo 'cat /sys/kernel/debug/clk/clk_summary'; } > "$R6X/fx-a-clk.sh"
    r6_fx "A7 test-audio.sh with a clk_summary read (J2 fixture)" r6_audio "$R6X/fx-a-clk.sh" "$M/rec.py"
    grep -vF 'kmsg "stage=$1 end"' "$M/test-audio.sh" > "$R6X/fx-a-noend.sh"
    r6_fx "A8 test-audio.sh without the stage-end kmsg (J2 fixture)" r6_audio "$R6X/fx-a-noend.sh" "$M/rec.py"
    { cat "$M/test-audio.sh"; echo 'if then fi fi'; } > "$R6X/fx-a-syntax.sh"
    r6_fx "A9 test-audio.sh that does not parse" r6_audio "$R6X/fx-a-syntax.sh" "$M/rec.py"
fi
# the r105 audio scripts (pinned copies in fixtures/) must fail as a pair and one at a time
AFX=/root/port/fixtures/r106-test-audio.pre-r106.sh; RFX=/root/port/fixtures/r106-rec.pre-r106.py
if [ "$(md5sum < "$AFX" 2>/dev/null | cut -c1-32)" = "ac3a0c89e1b0af98a3c678ce9892b216" ] && [ "$(md5sum < "$RFX" 2>/dev/null | cut -c1-32)" = "9820597e83a787aff0ba0fc000f48fc8" ]; then
    r6_fx "the r105 test-audio.sh (fixtures/, md5 ac3a0c89)" r6_audio "$AFX" "$M/rec.py"
    r6_fx "the r105 rec.py (fixtures/, md5 9820597e)" r6_audio "$M/test-audio.sh" "$RFX"
else
    bad "#23k fixtures $AFX / $RFX are missing or not the pinned r105 copies -- the audio checker was not shown to fail on the old scripts"
fi
# and the r107 pair (pinned, fixtures/r107-*): J2's "pre-r108" fixtures
AFX7=/root/port/fixtures/r107-test-audio.sh; RFX7=/root/port/fixtures/r107-rec.py
if [ "$(md5sum < "$AFX7" 2>/dev/null | cut -c1-32)" = "34fb98747bd64387e2bbc6780236666f" ] && [ "$(md5sum < "$RFX7" 2>/dev/null | cut -c1-32)" = "0146367603b27cd41fe9ba4b7041a61d" ]; then
    r6_fx "the r107 test-audio.sh (fixtures/r107-test-audio.sh; wrong names, no reset table)" r6_audio "$AFX7" "$M/rec.py"
    r6_fx "the r107 rec.py (fixtures/r107-rec.py; no L0 modes)" r6_audio "$M/test-audio.sh" "$RFX7"
else
    bad "#23k r107 fixtures $AFX7 / $RFX7 are missing or not the pinned copies"
fi
# (r113: the entry-2 devkmsg fixture went with entry 2; 23a now fails on any printk.devkmsg=)

echo "== 24. r108 payload, read back out of the built image =="
# R108-PLAN: modem 2x2 DTBs + menu, installer guard on the REAL serial format,
# boot-infrastructure records (remount-ro, efibootmgr, reboot trigger, early
# ESP fsck + EFS md5), collect.sh order/sections, and J2/J3's pinned scripts.
# Every checker has at least one fixture that MUST fail.
R8X=$(mktemp -d /tmp/r108fx.XXXXXX)
# Pinned by the r108 implementers (J2 audio, J3 modem). A changed script must
# change these, on purpose, in the same round.
# r109: re-pinned to K3's test-modem-start.sh and K2's test-audio.sh/rec.py.
# r110: re-pinned to L3's test-modem-start.sh and L2's test-audio.sh.
R108_MODEM_MD5=372598b2d3dcf9d7df2322fc3cf7f4a1
R108_TA_MD5=f693fcd2e7edbbb10f64dda5295b26a9
R108_REC_MD5=ed4b7e535034c970c523bb4fad1740e3

# ---------------------------------------------------------------- 24a. rmtfs carveout per modem DTB
# r8_rmtfs <dtb> <reg "0 a0800000 0 300000"> <vmid: absent | present | exact cells "f 2b">
# Exactly ONE node under /reserved-memory whose compatible is qcom,rmtfs-mem
# (by compatible, not by node name), with that reg and that vmid.
r8_rmtfs() {
    local b="$1" reg="$2" vm="$3" f=0 nodes n got
    [ -f "$b" ] || { echo "no such DTB $b"; return 1; }
    nodes=""
    for n in $(fdtget -l "$b" /reserved-memory 2>/dev/null); do
        [ "$(fdtget -t s "$b" "/reserved-memory/$n" compatible 2>/dev/null)" = "qcom,rmtfs-mem" ] && nodes="$nodes $n"
    done
    set -- $nodes
    [ "$#" = 1 ] || { echo "$(basename "$b"): $# qcom,rmtfs-mem nodes [${nodes# }], want exactly 1"; return 1; }
    n=$1
    got=$(fdtget -t x "$b" "/reserved-memory/$n" reg 2>/dev/null)
    [ "$got" = "$reg" ] || { echo "$(basename "$b") $n: reg <$got>, want <$reg>"; f=1; }
    got=$(fdtget -t x "$b" "/reserved-memory/$n" qcom,vmid 2>/dev/null) || got=absent
    case "$vm" in
        absent)  [ "$got" = absent ] || { echo "$(basename "$b") $n: qcom,vmid <$got> present, want absent"; f=1; } ;;
        present) [ "$got" != absent ] || { echo "$(basename "$b") $n: no qcom,vmid, want one"; f=1; } ;;
        *)       [ "$got" = "$vm" ] || { echo "$(basename "$b") $n: qcom,vmid <$got>, want <$vm>"; f=1; } ;;
    esac
    return $f
}
C="$M/casper/sc7280-samsung-galaxybook3go"
r8_real "24a modem.dtb (entry 3): one rmtfs a0800000/300000, no vmid (R109 P1)"        r8_rmtfs "$C-modem.dtb"       "0 a0800000 0 300000" absent
r8_real "24a modem-audio.dtb (entry 6): one rmtfs a0800000/300000, no vmid"            r8_rmtfs "$C-modem-audio.dtb" "0 a0800000 0 300000" absent
r8_real "24a modem-rtc.dtb (entry 8): one rmtfs a0800000/300000, no vmid"              r8_rmtfs "$C-modem-rtc.dtb"   "0 a0800000 0 300000" absent
r8_real "24a modem-audio-rtc.dtb (r111 book3go-full): one rmtfs a0800000/300000, no vmid" r8_rmtfs "$C-modem-audio-rtc.dtb" "0 a0800000 0 300000" absent
r8_fx "modem.dtb fed to a vmid-present check"                     r8_rmtfs "$C-modem.dtb" "0 a0800000 0 300000" "f 2b"
r8_fx "modem.dtb fed to the retired 9c900000 check"                r8_rmtfs "$C-modem.dtb" "0 9c900000 0 280000" absent
if [ -f "$C-modem.dtb" ]; then
    cp "$C-modem.dtb" "$R8X/two.dtb"
    fdtput -c "$R8X/two.dtb" /reserved-memory/rmtfs@9c900000 2>/dev/null \
      && fdtput -t s "$R8X/two.dtb" /reserved-memory/rmtfs@9c900000 compatible qcom,rmtfs-mem 2>/dev/null
    r8_fx "modem.dtb with a second qcom,rmtfs-mem node added" r8_rmtfs "$R8X/two.dtb" "0 a0800000 0 300000" absent
    cp "$C-modem.dtb" "$R8X/vm.dtb"
    fdtput -t x "$R8X/vm.dtb" /reserved-memory/rmtfs@a0800000 qcom,vmid f 2b 2>/dev/null
    r8_fx "modem.dtb with qcom,vmid <f 2b> added (the r108 entry-6 shape)" r8_rmtfs "$R8X/vm.dtb" "0 a0800000 0 300000" absent
fi
for v in modem modem-audio modem-rtc modem-audio-rtc; do
    a=$(fdtget -t s "$C-$v.dtb" /soc@0/remoteproc@4080000 status 2>/dev/null); i=$(fdtget -t s "$C-$v.dtb" /soc@0/ipa@1e40000 qcom,gsi-loader 2>/dev/null)
    [ "$a" = okay ] && [ "$i" = modem ] && ok "#24a $v.dtb: MPSS okay and IPA gsi-loader=modem" \
        || bad "#24a $v.dtb: MPSS status '$a', IPA gsi-loader '$i'"
done
# entry 6's DTB must carry the audio2 sound card exactly as entry 2's does
r8_sound() {   # <audio2.dtb> <candidate.dtb>
    local sa sm sc
    sa=$(fdtget -t s "$1" /sound status 2>/dev/null || echo okay-by-default); sm=$(fdtget -t s "$2" /sound status 2>/dev/null || echo okay-by-default)
    sc=$(fdtget -t s "$2" /sound compatible 2>/dev/null)
    [ -n "$sc" ] && [ "$sa" = "$sm" ] && [ "$sm" != disabled ] || { echo "$(basename "$2"): /sound compatible '$sc' status '$sm' vs audio2 '$sa'"; return 1; }
    [ "$(fdtget -t s "$1" /soc@0/soundwire@3210000 status 2>/dev/null)" = "$(fdtget -t s "$2" /soc@0/soundwire@3210000 status 2>/dev/null)" ] || { echo "soundwire@3210000 status differs from audio2"; return 1; }
}
r8_real "24a modem-audio.dtb (entry 6) carries the audio2 sound card" r8_sound "$C-audio2.dtb" "$C-modem-audio.dtb"
r8_fx "the entry-0 DTB offered as entry 6's (no sound card)" r8_sound "$C-audio2.dtb" "$C.dtb"

# ---------------------------------------------------------------- 24b. menu: modemvar -> DTB, and the script knows every modemvar
[ -f "$GC6" ] && vg_24b "$GC6" "$M/test-modem-start.sh"

# ---------------------------------------------------------------- 24c. pinned test scripts on the stick (J3 #3/#5, J2 A10)
for pair in "test-modem-start.sh:$R108_MODEM_MD5" "test-audio.sh:$R108_TA_MD5" "rec.py:$R108_REC_MD5"; do
    fn=${pair%%:*}; want=${pair#*:}
    got=$(md5sum < "$M/$fn" 2>/dev/null | cut -c1-32)
    [ "$got" = "$want" ] && ok "#24c stick $fn md5 $got = the pinned implementer's copy" \
        || bad "#24c stick $fn md5 ${got:-MISSING}, want $want (host copy not synced, or changed after pinning)"
    pg=$(md5sum < "/root/port/$fn" 2>/dev/null | cut -c1-32)
    [ "$pg" = "$got" ] || bad "#24c /root/port/$fn ($pg) differs from the stick copy ($got)"
done

# ---------------------------------------------------------------- 24d. installer guard, SHIPPED code, real serial format
IFX=/root/port/fixtures/test-r108-installer.py
CM=$(find "$S/snap/subiquity" -path '*/site-packages/curtin/commands/block_meta.py' -type f 2>/dev/null)
if [ "$(printf '%s\n' "$CM" | grep -c .)" = 1 ] && [ -f "$IFX" ]; then
    r8_real "24d live snap block_meta.py: guard pattern ^.+_LUN[0-9]+\$ present, BOOK3GO-UFS-LUN prefix gate gone" \
        sh -c 'grep -qF "_BOOK3GO_LUN_SERIAL = _book3go_re.compile(r\"^.+_LUN[0-9]+\$\")" "$1" && ! grep -qF "serial.startswith(\"BOOK3GO-UFS-LUN\")" "$1"' _ "$CM"
    r8_real "24d SHIPPED guard code: 2SAMSUNG_LUN0 -> sda; ambiguity, mismatch (no wwn) and absence all raise" python3 "$IFX" --shipped "$CM"
    r8_real "24d source patcher against a stub and the shipped module" python3 "$IFX" /root/port/patch_curtin_disk_guard.py "$CM"
    r8_fx "the r107 patcher (prefix BOOK3GO-UFS-LUN only; fixtures/r107-patch_curtin_disk_guard.py)" python3 "$IFX" /root/port/fixtures/r107-patch_curtin_disk_guard.py
    sed 's/_BOOK3GO_LUN_SERIAL.match(serial)/serial.startswith("BOOK3GO-UFS-LUN")/' "$CM" > "$R8X/old-guard-block_meta.py"
    r8_fx "the shipped module with the guard gate reverted to the old prefix" python3 "$IFX" --shipped "$R8X/old-guard-block_meta.py"
    for fx in /root/port/fixtures/test-r107-installer.py; do
        [ -f "$fx" ] && r8_real "24d r107 API-shape fixture still passes" python3 "$fx"
    done
else
    bad "#24d expected exactly one live curtin block_meta.py and $IFX; found [$CM]"
fi

# ---------------------------------------------------------------- 24e. live tree: reboot records, early state
r8_safe() {   # <book3go-safe-reboot>
    local s="$1" f=0
    [ -f "$s" ] || { echo "no $s"; return 1; }
    sh -n "$s" 2>/dev/null || { echo "does not parse"; f=1; }
    # the remount result is logged UNCONDITIONALLY: the log line comes right
    # after the remount and before the failure branch that tests rrc.
    awk '/^mount -o remount,ro \/cdrom; rrc=\$\?$/ {m=NR} m && !l && /^k "remount,ro exit=\$rrc opts=\$opts"$/ {l=NR} m && !i && /^if \[ "\$rrc" != 0 \]/ {i=NR} END { exit !(m && l && i && m < l && l < i) }' "$s" \
        || { echo "remount,ro exit=/opts= is not logged unconditionally between the remount and its failure branch"; f=1; }
    grep -qF 'BOOK3GO-REBOOT trigger=book3go-safe-reboot' "$s" || { echo "no BOOK3GO-REBOOT trigger line"; f=1; }
    grep -qF 'BOOK3GO-REBOOT final efi=' "$s" || { echo "no efibootmgr record right before the reboot"; f=1; }
    grep -q 'service_result=\${SERVICE_RESULT' "$s" || { echo "the trigger line does not carry the blind unit's SERVICE_RESULT"; f=1; }
    # r109: modem unit stopped (clean EFS-after) and the return reboot on the
    # stick's reboot-requests.log, both BEFORE the remount-ro.
    awk '/timeout 300 systemctl stop book3go-modem.service/ {m=NR} />> \/cdrom\/results\/reboot-requests.log/ {r=NR} /^mount -o remount,ro \/cdrom; rrc=\$\?$/ {o=NR} END { exit !(m && r && o && m < o && r < o) }' "$s" \
        || { echo "modem stop and reboot-requests.log append are not both before the remount-ro"; f=1; }
    return $f
}
r8_nextboot() {   # <book3go-next-boot>
    local s="$1" f=0
    [ -f "$s" ] || { echo "no $s"; return 1; }
    sh -n "$s" 2>/dev/null || { echo "does not parse"; f=1; }
    # r113: the accepted entry range (0-1 only) is checked by BEHAVIOUR in verify_r113.sh 30k
    awk '/BOOK3GO-REBOOT \$who/ {k=NR} /reboot-requests\.log/ {r=NR} /efi-reboot-/ {e=NR} /^    systemctl reboot$/ {s=NR} END { exit !(k && r && e && s && k < s && r < s && e < s) }' "$s" \
        || { echo "the reboot trigger (kmsg + reboot-requests.log + efi-reboot-*.txt) is not recorded before systemctl reboot"; f=1; }
    return $f
}
r8_early() {   # <root>: book3go-early-state installed, enabled, ordered first, read-only
    local r="$1" f=0 e u
    e="$r/usr/local/sbin/book3go-early-state"; u="$r/etc/systemd/system/book3go-early-state.service"
    [ -x "$e" ] || { echo "no executable $e"; return 1; }
    sh -n "$e" 2>/dev/null || { echo "early-state does not parse"; f=1; }
    [ -e "$r/etc/systemd/system/sysinit.target.wants/book3go-early-state.service" ] || { echo "early-state is not enabled"; f=1; }
    grep -q '^Before=.*book3go-pstore-save.service.*book3go-grubenv-clear.service' "$u" 2>/dev/null \
        || { echo "early-state is not ordered before pstore-save and grubenv-clear (they remount /cdrom rw)"; f=1; }
    grep -qF 'fsck.fat -n "$src"' "$e" || { echo "no read-only fsck.fat -n of the stick"; f=1; }
    grep -qF 'fsck.fat -a' "$e" && { echo "fsck.fat -a (a WRITING fsck) in early-state"; f=1; }
    for p in modemst1 modemst2 fsg fsc; do grep -qw "$p" "$e" || { echo "EFS partition $p is not hashed"; f=1; }; done
    grep -qF 'dd if="$d" bs=4096 count=1' "$e" || { echo "modemst is not hashed as its first 4 KiB"; f=1; }
    grep -v '^[[:space:]]*#' "$e" | grep -qE 'of=|>[[:space:]]*"?\$d|>[[:space:]]*/dev/(sd|disk|mmc|block)' \
        && { echo "early-state has a write: $(grep -nE 'of=|>[[:space:]]*"?\$d|>[[:space:]]*/dev/(sd|disk|mmc|block)' "$e" | head -2 | tr '\n' ' ')"; f=1; }
    bl="$r/usr/local/sbin/book3go-efi-bootlog"
    grep -q 'efibootmgr -v' "$bl" && grep -qF 'BOOK3GO-REBOOT' "$bl" && grep -qF '/run/book3go/early-state.txt' "$bl" \
        || { echo "efi-bootlog does not record efibootmgr -v, the previous reboot trigger and the early state"; f=1; }
    return $f
}
r8_real "24e live book3go-safe-reboot: remount,ro exit/opts always logged, trigger + efibootmgr to kmsg, BootNext guard kept" r8_safe "$S/usr/local/sbin/book3go-safe-reboot"
r8_real "24e live book3go-next-boot: 0-8, trigger + efibootmgr recorded before reboot" r8_nextboot "$S/usr/local/sbin/book3go-next-boot"
r8_real "24e live book3go-early-state: every boot, before any rw remount, fsck.fat -n + EFS md5, read-only" r8_early "$S"
if [ -f "$S/usr/local/sbin/book3go-safe-reboot" ]; then
    grep -vxF 'k "remount,ro exit=$rrc opts=$opts"' "$S/usr/local/sbin/book3go-safe-reboot" > "$R8X/fx-safe.sh"
    r8_fx "safe-reboot that logs the remount only on failure (the r107 shape)" r8_safe "$R8X/fx-safe.sh"
    grep -vF 'timeout 300 systemctl stop book3go-modem.service' "$S/usr/local/sbin/book3go-safe-reboot" > "$R8X/fx-safe-nomodem.sh"
    r8_fx "safe-reboot that no longer stops the modem unit (r109)" r8_safe "$R8X/fx-safe-nomodem.sh"
    grep -vF '>> /cdrom/results/reboot-requests.log' "$S/usr/local/sbin/book3go-safe-reboot" > "$R8X/fx-safe-nolog.sh"
    r8_fx "safe-reboot that no longer logs the return reboot to reboot-requests.log (r109)" r8_safe "$R8X/fx-safe-nolog.sh"
fi
if [ -f "$S/usr/local/sbin/book3go-next-boot" ]; then
    grep -vF 'BOOK3GO-REBOOT $who' "$S/usr/local/sbin/book3go-next-boot" > "$R8X/fx-nb.sh"
    r8_fx "next-boot without the kmsg reboot trigger" r8_nextboot "$R8X/fx-nb.sh"
    # r113: the accepted-range fixture moved to verify_r113.sh 30k (behaviour, 0-1 only)
fi
if [ -x "$S/usr/local/sbin/book3go-early-state" ]; then
    mkdir -p "$R8X/es/usr/local/sbin" "$R8X/es/etc/systemd/system/sysinit.target.wants"
    cp -p "$S/usr/local/sbin/book3go-early-state" "$S/usr/local/sbin/book3go-efi-bootlog" "$R8X/es/usr/local/sbin/"
    cp -p "$S/etc/systemd/system/book3go-early-state.service" "$R8X/es/etc/systemd/system/"
    ln -s ../book3go-early-state.service "$R8X/es/etc/systemd/system/sysinit.target.wants/book3go-early-state.service"
    r8_real "24e the fixture tree itself passes (control)" r8_early "$R8X/es"
    echo 'dd if=/dev/zero of=/dev/disk/by-partlabel/fsg bs=4k count=1' >> "$R8X/es/usr/local/sbin/book3go-early-state"
    r8_fx "early-state with an fsg write appended" r8_early "$R8X/es"
    cp -p "$S/usr/local/sbin/book3go-early-state" "$R8X/es/usr/local/sbin/"
    sed -i 's/^Before=.*/Before=sysinit.target/' "$R8X/es/etc/systemd/system/book3go-early-state.service"
    r8_fx "early-state no longer ordered before the rw remounts" r8_early "$R8X/es"
fi

# ---------------------------------------------------------------- 24f. collect.sh on the stick
r8_collect() {   # <collect.sh>
    local c="$1" f=0 h n
    [ -f "$c" ] || { echo "no $c"; return 1; }
    bash -n "$c" 2>/dev/null || { echo "does not parse"; f=1; }
    # section 54 BEFORE every section 96 (R108-PLAN M1)
    h=$(grep -nE 'capsh_t ([0-9]+|"\$T54") 54-test-' "$c" | head -1 | cut -d: -f1)
    n=$(grep -nE '^(capsh|capsh_t [0-9]+|cap) +96' "$c" | head -1 | cut -d: -f1)
    [ -n "$h" ] && [ -n "$n" ] && [ "$h" -lt "$n" ] || { echo "section 54 (line ${h:-none}) is not above the first section 96 (line ${n:-none})"; f=1; }
    grep -q "grep -q 'book3go.modemwatch=long' /proc/cmdline && T54=1800" "$c" || { echo "54 has no 1800 s budget for book3go.modemwatch=long"; f=1; }
    for n in '^capsh 02d-early-state ' '^capsh 02e-efi-reboot ' '^capsh 05b-failed-units-diff ' '^capsh 63d-i2c-a88000 '; do
        grep -qE "$n" "$c" || { echo "missing section: $n"; f=1; }
    done
    # thermal + a single cur_freq BEFORE each glmark2 run, inside the loop
    awk '/for run in 1 2 3/ {L=1} L && /PRE-RUN \$run thermal:/ {t=NR} L && /PRE-RUN \$run: .*cur_freq=/ {c=NR} L && /timeout 100 glmark2-es2-drm/ {g=NR; exit} END { exit !(t && c && g && t < g && c < g) }' "$c" \
        || { echo "no thermal zone / cur_freq record before each glmark2 run"; f=1; }
    awk '/^capsh 02d-early-state /,/^capsh 02e-efi-reboot /' "$c" | grep -v '^[[:space:]]*#' | grep -qE 'of=|>[[:space:]]*"?\$d' && { echo "02d writes something"; f=1; }
    grep -qF '/sys/class/rmtfs' "$c" || { echo "/sys/class/rmtfs is not recorded"; f=1; }
    grep -qF 'i2c@a88000' "$c" || { echo "63d does not map i2c@a88000"; f=1; }
    return $f
}
r8_real "24f collect.sh: 54 before every 96, long-watch budget, 02d/02e/05b/63d, thermal before glmark2" r8_collect "$M/collect.sh"
if [ -f "$M/collect.sh" ]; then
    awk 'NR==1{print; print "capsh 96z-early-video \"true\""; next} {print}' "$M/collect.sh" > "$R8X/fx-96first.sh"
    r8_fx "collect.sh with a section 96 above section 54 (the r107 order)" r8_collect "$R8X/fx-96first.sh"
    grep -vF 'PRE-RUN $run thermal:' "$M/collect.sh" > "$R8X/fx-nothermal.sh"
    r8_fx "collect.sh without the pre-run thermal line" r8_collect "$R8X/fx-nothermal.sh"
    grep -v '^capsh 05b-failed-units-diff ' "$M/collect.sh" > "$R8X/fx-no05b.sh"
    r8_fx "collect.sh without 05b" r8_collect "$R8X/fx-no05b.sh"
fi

echo "== 25. r109 payload, read back out of the built image =="
# R109-PLAN + coordinator scope (2026-09-26): modem boot unit (P2), /cdrom
# records, failed units on every boot, whole-modemst early hash, collect.sh
# r109 sections, the two new test scripts. Every checker has a fixture that
# MUST fail, built from the shipped bytes.
R9X=$(mktemp -d /tmp/r109fx.XXXXXX)
r9_real() { local lab="$1"; shift; local out; out=$("$@" 2>&1)
    if [ $? = 0 ]; then ok "#25 $lab"; else bad "#25 $lab:"; printf '%s\n' "$out" | sed 's/^/          /'; fi; }
r9_fx() { local lab="$1"; shift
    if "$@" >/dev/null 2>&1; then bad "#25 FIXTURE DID NOT FAIL: $lab -- that checker cannot fire"
    else ok "#25 fixture fails as it must: $lab"; fi; }
r9_nowrite() {  # <file>: no block-device / EFS / rmtfs_mem write in code lines
    grep -av '^[[:space:]]*#' "$1" | grep -qaE 'of=/dev/|of="?\$d([^a-zA-Z0-9_]|$)|>[[:space:]]*"?\$d([^a-zA-Z0-9_]|$)|>[[:space:]]*/dev/(sd|disk|mmc|block)|>[^|&]*qcom_rmtfs_mem' \
        && { echo "write to a block device / EFS / rmtfs_mem in $(basename "$1"): $(grep -anE 'of=/dev/|of="?\$d([^a-zA-Z0-9_]|$)|>[[:space:]]*"?\$d([^a-zA-Z0-9_]|$)|>[[:space:]]*/dev/(sd|disk|mmc|block)|>[^|&]*qcom_rmtfs_mem' "$1" | grep -v ':[[:space:]]*#' | head -2 | tr '\n' ' ')"; return 1; }
    grep -av '^[[:space:]]*#' "$1" | grep -qaE 'clk_summary|grep -r[^ ]* /sys/kernel/debug' && { echo "clk_summary / recursive debugfs grep in $(basename "$1")"; return 1; }
    return 0
}

# ---------------------------------------------------------------- 25a. modem boot unit (P2)
r9_modem() {   # <root>
    local r="$1" f=0 m u ru w
    m="$r/usr/local/sbin/book3go-modem"; u="$r/etc/systemd/system/book3go-modem.service"; ru="$r/etc/systemd/system/book3go-rmtfs-ro.service"
    w="$r/etc/systemd/system/multi-user.target.wants"
    [ -x "$m" ] || { echo "no executable $m"; return 1; }
    sh -n "$m" 2>/dev/null || { echo "book3go-modem does not parse"; f=1; }
    for x in "$u" "$ru"; do
        [ -f "$x" ] || { echo "no $x"; f=1; continue; }
        grep -qx 'ConditionKernelCommandLine=book3go.modem=on' "$x" || { echo "$(basename "$x") is not limited to book3go.modem=on"; f=1; }
        [ -e "$w/$(basename "$x")" ] || { echo "$(basename "$x") is not enabled"; f=1; }
    done
    grep -qx 'ExecStart=/usr/bin/rmtfs -r -P -v' "$ru" 2>/dev/null || { echo "rmtfs unit does not run exactly 'rmtfs -r -P -v' (read-only)"; f=1; }
    grep -q '^Requires=book3go-rmtfs-ro.service' "$u" && grep -q '^After=book3go-rmtfs-ro.service' "$u" || { echo "modem unit is not ordered after rmtfs -r"; f=1; }
    grep -qx 'ExecStop=/usr/local/sbin/book3go-modem stop' "$u" || { echo "modem unit has no clean-stop ExecStop"; f=1; }
    for ndl in 'blockdev --getro' 'REFUSE: $p is not read-only' 'recovery_disabled' 'echo disabled >' 'REFUSE: rmtfs is not running with -r' \
               '00000000a08000000000000000300000' 'efs before > /run/book3go/efs-before.txt' 'efs after > /run/book3go/efs-after.txt' \
               'EFS=UNCHANGED' 'EFS=CHANGED' 'echo start > "$R/state"' 'echo stop > "$R/state"' '/run/book3go/modem.started' 'qcom_pd_mapper' 'dd if="$d" bs=1M'; do
        grep -qF -- "$ndl" "$m" || { echo "book3go-modem missing [$ndl]"; f=1; }
    done
    # ordering in start): ro gate < efs before < start write
    awk '/^start\)/{s=1} s && /REFUSE: \$p is not read-only/ && !g {g=NR} s && /efs before >/ && !b {b=NR} s && /echo start > "\$R\/state"/ && !w {w=NR} /^stop\)/{s=0}
         END { exit !(g && b && w && g < b && b < w) }' "$m" || { echo "start does not run ro gate -> EFS md5 before -> start, in that order"; f=1; }
    r9_nowrite "$m" || f=1
    # the stock daemons stay masked; this unit is the only owner
    [ "$(readlink "$r/etc/systemd/system/rmtfs.service")" = /dev/null ] || { echo "rmtfs.service is no longer masked"; f=1; }
    [ "$(readlink "$r/etc/systemd/system/pd-mapper.service")" = /dev/null ] || { echo "pd-mapper.service is no longer masked"; f=1; }
    return $f
}
r9_real "25a live: book3go-modem (ro gate, whole-EFS md5 before/after, recovery off, rmtfs -r, clean stop), units only on book3go.modem=on" r9_modem "$S"
if [ -x "$S/usr/local/sbin/book3go-modem" ]; then
    mk() { rm -rf "$R9X/m"; mkdir -p "$R9X/m/usr/local/sbin" "$R9X/m/etc/systemd/system/multi-user.target.wants"
        cp -p "$S/usr/local/sbin/book3go-modem" "$R9X/m/usr/local/sbin/"
        cp -p "$S/etc/systemd/system/book3go-modem.service" "$S/etc/systemd/system/book3go-rmtfs-ro.service" "$R9X/m/etc/systemd/system/"
        cp -P "$S/etc/systemd/system/rmtfs.service" "$S/etc/systemd/system/pd-mapper.service" "$R9X/m/etc/systemd/system/"
        ln -s ../book3go-modem.service "$R9X/m/etc/systemd/system/multi-user.target.wants/book3go-modem.service"
        ln -s ../book3go-rmtfs-ro.service "$R9X/m/etc/systemd/system/multi-user.target.wants/book3go-rmtfs-ro.service"; }
    mk; r9_real "25a fixture tree is a faithful copy (control)" r9_modem "$R9X/m"
    mk; sed -i '/REFUSE: \$p is not read-only/d' "$R9X/m/usr/local/sbin/book3go-modem"
    r9_fx "book3go-modem without the ro=1 refusal" r9_modem "$R9X/m"
    mk; sed -i 's|^ExecStart=/usr/bin/rmtfs -r -P -v|ExecStart=/usr/bin/rmtfs -P -v|' "$R9X/m/etc/systemd/system/book3go-rmtfs-ro.service"
    r9_fx "rmtfs unit without -r (EFS writes would reach the partitions)" r9_modem "$R9X/m"
    mk; echo 'dd if=/dev/zero of=/dev/disk/by-partlabel/fsg bs=4k count=1' >> "$R9X/m/usr/local/sbin/book3go-modem"
    r9_fx "book3go-modem with an fsg write appended" r9_modem "$R9X/m"
    mk; sed -i '/^ConditionKernelCommandLine=/d' "$R9X/m/etc/systemd/system/book3go-modem.service"
    r9_fx "modem unit that would start on every entry (no Condition)" r9_modem "$R9X/m"
    mk; ln -sf /usr/lib/systemd/system/rmtfs.service "$R9X/m/etc/systemd/system/rmtfs.service"
    r9_fx "stock rmtfs.service unmasked (a second, writable rmtfs owner)" r9_modem "$R9X/m"
fi

# ---------------------------------------------------------------- 25b. /cdrom records, failed units, whole-modemst early hash
r9_cdrom() {   # <root>
    local r="$1" f=0 g w h
    g="$r/usr/local/sbin/book3go-cdrom-guard"; w="$r/usr/local/sbin/book3go-cdrom-rw"
    for x in book3go-cdrom-guard book3go-cdrom-rw book3go-failed-units; do
        [ -x "$r/usr/local/sbin/$x" ] || { echo "no executable $x"; f=1; continue; }
        sh -n "$r/usr/local/sbin/$x" 2>/dev/null || { echo "$x does not parse"; f=1; }
    done
    for x in book3go-cdrom-guard book3go-failed-units; do
        [ -e "$r/etc/systemd/system/multi-user.target.wants/$x.service" ] || { echo "$x.service not enabled"; f=1; }
    done
    grep -qx 'ExecStop=/usr/local/sbin/book3go-cdrom-guard stop' "$r/etc/systemd/system/book3go-cdrom-guard.service" 2>/dev/null || { echo "no shutdown ExecStop on the guard"; f=1; }
    grep -qF 'sync; mount -o remount,ro /cdrom; rc=$?' "$g" 2>/dev/null && grep -qF 'remount,ro /cdrom exit=$rc after=[$(grep' "$g" \
        || { echo "guard stop does not log sync+remount,ro with its exit code and /proc/mounts"; f=1; }
    grep -qF 'remount,rw by ${1:-?} exit=$rc' "$w" 2>/dev/null || { echo "cdrom-rw does not log who/exit"; f=1; }
    for x in book3go-pstore-save book3go-grubenv-clear book3go-next-boot book3go-net-up; do
        h="$r/usr/local/sbin/$x"
        [ -f "$h" ] || continue
        grep -q '/usr/local/sbin/book3go-cdrom-rw' "$h" || { echo "$x remounts /cdrom rw without the logged helper"; f=1; }
        grep -v '^[[:space:]]*#' "$h" | grep -q 'mount -o remount,rw /cdrom' && { echo "$x still has a bare remount,rw"; f=1; }
    done
    grep -qF 'book3go-cdrom:' "$r/usr/local/sbin/book3go-efi-bootlog" || { echo "efi-bootlog does not copy the book3go-cdrom: pstore lines (the persistent record)"; f=1; }
    grep -qF "efs-md5 \$p whole=" "$r/usr/local/sbin/book3go-early-state" || { echo "early-state does not hash modemst whole"; f=1; }
    grep -qF "list-units --state=failed" "$r/usr/local/sbin/book3go-failed-units" 2>/dev/null || { echo "failed-units does not list failed units"; f=1; }
    for x in book3go-cdrom-guard book3go-cdrom-rw book3go-failed-units book3go-early-state; do [ -f "$r/usr/local/sbin/$x" ] && { r9_nowrite "$r/usr/local/sbin/$x" || f=1; }; done
    return $f
}
r9_real "25b live: logged /cdrom rw remounts, logged shutdown remount-ro, failed units every boot, whole modemst hash" r9_cdrom "$S"
mkcd() { rm -rf "$R9X/c"; mkdir -p "$R9X/c/usr/local/sbin" "$R9X/c/etc/systemd/system/multi-user.target.wants"
    for x in book3go-cdrom-guard book3go-cdrom-rw book3go-failed-units book3go-pstore-save book3go-grubenv-clear book3go-next-boot book3go-net-up book3go-efi-bootlog book3go-early-state; do
        [ -f "$S/usr/local/sbin/$x" ] && cp -p "$S/usr/local/sbin/$x" "$R9X/c/usr/local/sbin/"; done
    cp -p "$S/etc/systemd/system/book3go-cdrom-guard.service" "$S/etc/systemd/system/book3go-failed-units.service" "$R9X/c/etc/systemd/system/" 2>/dev/null
    for x in book3go-cdrom-guard book3go-failed-units; do ln -s ../$x.service "$R9X/c/etc/systemd/system/multi-user.target.wants/$x.service"; done; }
mkcd; r9_real "25b fixture tree is a faithful copy (control)" r9_cdrom "$R9X/c"
mkcd; sed -i 's|/usr/local/sbin/book3go-cdrom-rw next-boot|mount -o remount,rw /cdrom 2>/dev/null|' "$R9X/c/usr/local/sbin/book3go-next-boot"
r9_fx "next-boot back to a bare, unlogged remount,rw" r9_cdrom "$R9X/c"
mkcd; sed -i '/remount,ro \/cdrom exit=\$rc after=/d' "$R9X/c/usr/local/sbin/book3go-cdrom-guard"
r9_fx "guard that remounts ro at shutdown without logging the exit code" r9_cdrom "$R9X/c"
mkcd; sed -i '/efs-md5 \$p whole=/d' "$R9X/c/usr/local/sbin/book3go-early-state"
r9_fx "early-state back to first-4KiB-only modemst hashes" r9_cdrom "$R9X/c"
mkcd; rm -f "$R9X/c/etc/systemd/system/multi-user.target.wants/book3go-failed-units.service"
r9_fx "failed-units unit not enabled (entry 0 would record nothing)" r9_cdrom "$R9X/c"

# ---------------------------------------------------------------- 25c. collect.sh r109 sections
r9_collect() {   # <collect.sh>
    local c="$1" f=0
    [ -f "$c" ] || { echo "no $c"; return 1; }
    bash -n "$c" 2>/dev/null || { echo "does not parse"; f=1; }
    for ndl in 'TEST2=$(grep -o "book3go.test2=[a-z0-9-]*" /proc/cmdline | cut -d= -f2)' \
               'n=${n%/}' 'INSTALLER-GATE VERDICT' 'test-r108-installer.py --shipped' 'lsblk -d -o NAME,SIZE,MODEL,SERIAL' '/dev/disk/by-id' 'KM5L9001DM' \
               'sleep 0.05' '53c-gpufreq-run$run.txt' 'WEDGE-TIMING decode_start_uptime=' 'WEDGE-ONSET:' '15d-extras' 'lsusb' 'thermal zones' \
               'book3go.modemwatch=[0-9]+m' '54-dmesg-before-test2-$TEST.txt' 'TESTS="$TEST1 $TEST2"' 'for TEST in $TESTS; do'; do
        grep -qaF -- "$ndl" "$c" || { echo "missing: [$ndl]"; f=1; }
    done
    # 15c must stay read-only: no installer run
    awk '/^capsh_t 180 15c-installer-gate /,/INSTALLER-GATE VERDICT/' "$c" | grep -v '^[[:space:]]*#' | grep -qE 'subiquity\.|curtin (install|block-meta)|snap run' && { echo "15c runs an installer"; f=1; }
    return $f
}
r9_05b() {   # <collect.sh>: BEHAVIOURAL -- run the shipped 05b parser on a sample 05-failed-units.txt
    local c="$1" prog out
    prog=$(grep -oE 'old=\$\(awk "[^"]*"' "$c" | head -1 | sed -e 's/^old=\$(awk "//' -e 's/"$//' -e 's/\\\$/$/g')
    [ -n "$prog" ] || { echo "cannot find the 05b awk program"; return 1; }
    printf '%s\n' '$ echo "== system units: failed"' 'for u in $(systemctl list-units | grep "\.service$"); do' '[ x.service ]' \
        '----------------------------------------------------------------' '== system units: failed' 'UNIT LOAD ACTIVE SUB DESCRIPTION' \
        'foo.service loaded failed failed Foo' '' '== system units: activating' 'bar.service loaded activating start start Bar' > "$R9X/05.txt"
    out=$(awk "$prog" "$R9X/05.txt" | grep -vE "^UNIT " | grep -E "\.(service|mount|socket|target|timer|device|scope|path|swap)" | awk '{print $1}' | sort | tr '\n' ' ')
    [ "$out" = "foo.service " ] || { echo "05b parser extracted [$out], want [foo.service ]"; return 1; }
}
r9_real "25c collect.sh: test2 hook, 05b/63d fixes, 15c installer gate, 15d extras, 50 ms GPU sampling, wedge timing" r9_collect "$M/collect.sh"
r9_real "25c 05b parser on a sample file: only the unit after the separator" r9_05b "$M/collect.sh"
if [ -f "$M/collect.sh" ]; then
    sed 's|old=$(awk "/^-----+\\$/{sep=1; next} sep \&\& |old=$(awk "|' "$M/collect.sh" > "$R9X/fx-05b.sh"
    r9_fx "05b parser without the separator gate (the r108 shape)" r9_05b "$R9X/fx-05b.sh"
    grep -vF 'n=${n%/}' "$M/collect.sh" > "$R9X/fx-63d.sh"
    r9_fx "collect.sh with the 63d //status bug back" r9_collect "$R9X/fx-63d.sh"
    sed 's/sleep 0.05; done ) &/sleep 0.5; done ) \&/' "$M/collect.sh" > "$R9X/fx-freq.sh"
    r9_fx "collect.sh sampling cur_freq at 0.5 s again" r9_collect "$R9X/fx-freq.sh"
    grep -vF '54-dmesg-before-test2-$TEST.txt' "$M/collect.sh" > "$R9X/fx-t2dmesg.sh"
    r9_fx "collect.sh that lets test-audio's dmesg -C wipe the modem ring (K2)" r9_collect "$R9X/fx-t2dmesg.sh"
    grep -vF 'for TEST in $TESTS; do' "$M/collect.sh" > "$R9X/fx-test2.sh"
    r9_fx "collect.sh without the test2 loop" r9_collect "$R9X/fx-test2.sh"
    sed 's/INSTALLER-GATE VERDICT: ${V:-PASS}"/"/' "$M/collect.sh" > "$R9X/fx-15c.sh"
    r9_fx "collect.sh without the installer-gate verdict" r9_collect "$R9X/fx-15c.sh"
fi

# ---------------------------------------------------------------- 25d. the two new test scripts
# ---- r110 L4 assertions (replace r9_gv / r9_s2 bodies and their fixtures in 25d)
r10_gv() {   # <test-gpu-video.sh>
    local s="$1" f=0 ndl code
    [ -f "$s" ] || { echo "no $s"; return 1; }
    bash -n "$s" 2>/dev/null || { echo "bash -n fails"; f=1; }
    code=$(grep -v '^[[:space:]]*#' "$s")
    for ndl in 'glrun default-1; glrun default-2' 'echo userspace > $DF/governor' 'echo "$FMAX" > $DF/userspace/set_freq' \
               '$DF/available_frequencies' 'glrun pinned-1; glrun pinned-2' "trap 'restore_gpu; restore_iris' EXIT" \
               'echo "$GOV0" > $DF/governor' 'read -t 0.05' 'EPOCHREALTIME' 'interval_ms:' 'gpuss0-thermal' \
               'echo on > $CV/control' 'echo "$CTL0" > $CV/control' 'echo "$ASD0" > $CV/autosuspend_delay_ms' \
               'error in etb done' 'etb_done_errors=' 'arm A; arm B' 'for n in 1 2 3 4 5; do' 'GPU-VIDEO VERDICT:'; do
        printf '%s\n' "$code" | grep -qF -- "$ndl" || { echo "missing: [$ndl]"; f=1; }
    done
    printf '%s\n' "$code" | grep -qF 'echo performance > $DF/governor' && { echo "performance governor (not in this kernel)"; f=1; }
    printf '%s\n' "$code" | grep -qE '(^|[^.])sleep 0\.05; done' && { echo "fork-per-sample sleep loop (r109 ~75 ms)"; f=1; }
    awk '/glrun pinned-2/ {p=NR} /^    restore_gpu$/ {r=NR} END { exit !(p && r && p < r) }' "$s" || { echo "governor not restored after the pinned runs"; f=1; }
    r9_nowrite "$s" || f=1
    return $f
}
r10_s2() {   # <test-s2idle.sh>
    local s="$1" f=0 z
    [ -f "$s" ] || { echo "no $s"; return 1; }
    bash -n "$s" 2>/dev/null || { echo "bash -n fails"; f=1; }
    [ "$(grep -c 'echo freeze > /sys/power/state' "$s")" = 1 ] || { echo "not exactly one freeze write"; f=1; }
    grep -qF 'rtcwake -m no -s 30' "$s" || { echo "no 30 s RTC wake armed"; f=1; }
    grep -qF 'book3go.s2idlemode=' "$s" || { echo "no mode token"; f=1; }
    z=$(grep -n 'echo freeze > /sys/power/state' "$s" | head -1 | cut -d: -f1)
    # both ARM-FAILED exits must come before the freeze write and end in exit
    [ "$(awk -v z="$z" 'NR<z && /verdict "ARM-FAILED/ && /exit 0/' "$s" | wc -l)" = 2 ] || { echo "ARM-FAILED (missing wakealarm / rtcwake exit!=0) does not exit before the freeze"; f=1; }
    awk '/kmsg "CANARY writing freeze now/ {k=NR} /^sync$/ && !s {s=NR} /echo freeze > \/sys\/power\/state/ {z=NR} END { exit !(k && s && z && k < z && s < z) }' "$s" || { echo "canary/sync not before the freeze write"; f=1; }
    grep -v '^[[:space:]]*#' "$s" | grep -qE 'tail -[0-9]+ "\$(L|D/s2idle)' && { echo "log truncated with tail -N (r109 lost the rtcwake error)"; f=1; }
    for ndl in 'rtcwake arm exit=$arc' 'pwrkey_delta=' 'usb-before.txt' 'usb-after.txt' 'eDP' 'S2IDLE VERDICT:'; do
        grep -qF -- "$ndl" "$s" || { echo "missing: [$ndl]"; f=1; }
    done
    grep -qE 'echo (mem|disk) > /sys/power/state' "$s" && { echo "deep suspend/hibernate write"; f=1; }
    r9_nowrite "$s" || f=1
    return $f
}
r9_real "25d test-gpu-video.sh r110: simple_ondemand vs userspace@max, builtin 50 ms sampler, iris A/B with restore" r10_gv "$M/test-gpu-video.sh"
r9_real "25d test-s2idle.sh r110: ARM-FAILED stops before freeze, button mode, full log" r10_s2 "$M/test-s2idle.sh"
if [ -f "$M/test-gpu-video.sh" ]; then
    grep -vF "trap 'restore_gpu; restore_iris' EXIT" "$M/test-gpu-video.sh" > "$R9X/fx-gv-trap.sh"
    r9_fx "test-gpu-video.sh without the EXIT restore trap" r10_gv "$R9X/fx-gv-trap.sh"
    grep -vF 'echo "$CTL0" > $CV/control' "$M/test-gpu-video.sh" > "$R9X/fx-gv-iris.sh"
    r9_fx "test-gpu-video.sh that leaves the codec held on" r10_gv "$R9X/fx-gv-iris.sh"
    sed 's/echo userspace > \$DF\/governor/echo performance > $DF\/governor/' "$M/test-gpu-video.sh" > "$R9X/fx-gv-perf.sh"
    r9_fx "test-gpu-video.sh back on the missing performance governor" r10_gv "$R9X/fx-gv-perf.sh"
    sed 's/if \[ -n "\${fd:-}" \]; then read -t 0.05 -u \$fd _ 2>\/dev\/null; else sleep 0.05; fi/sleep 0.05; done/' "$M/test-gpu-video.sh" > "$R9X/fx-gv-fork.sh"
    r9_fx "test-gpu-video.sh with the r109 fork-per-sample sleep" r10_gv "$R9X/fx-gv-fork.sh"
    { cat "$M/test-gpu-video.sh"; echo 'cat /sys/kernel/debug/clk/clk_summary'; } > "$R9X/fx-gvclk.sh"
    r9_fx "test-gpu-video.sh with a clk_summary read" r10_gv "$R9X/fx-gvclk.sh"
fi
if [ -f "$M/test-s2idle.sh" ]; then
    { cat "$M/test-s2idle.sh"; echo 'echo freeze > /sys/power/state'; } > "$R9X/fx-s2.sh"
    r9_fx "test-s2idle.sh with a second freeze" r10_s2 "$R9X/fx-s2.sh"
    grep -vF 'kmsg "CANARY writing freeze now' "$M/test-s2idle.sh" > "$R9X/fx-s2c.sh"
    r9_fx "test-s2idle.sh without the pre-freeze canary" r10_s2 "$R9X/fx-s2c.sh"
    sed 's/verdict "ARM-FAILED(rtcwake exit=$arc; not suspended)"; exit 0/verdict "ARM-FAILED(rtcwake exit=$arc; not suspended)"/' "$M/test-s2idle.sh" > "$R9X/fx-s2arm.sh"
    r9_fx "test-s2idle.sh that suspends after rtcwake fails (r109)" r10_s2 "$R9X/fx-s2arm.sh"
    sed 's/^cat "\$L"$/tail -130 "$L"/' "$M/test-s2idle.sh" > "$R9X/fx-s2tail.sh"
    r9_fx "test-s2idle.sh printing only tail -130" r10_s2 "$R9X/fx-s2tail.sh"
fi

# ---------------------------------------------------------------- 25e. K2's r109 audio assertions (B1-B9)
r9_audio() {   # <test-audio.sh> <rec.py>
    local A="$1" R="$2" f=0 ndl code n
    [ -f "$A" ] && [ -f "$R" ] || { echo "no $A or $R"; return 1; }
    code=$(grep -vE '^[[:space:]]*#' "$A")
    # B1 clobber fix
    printf '%s\n' "$code" | grep -qF 'read st ' && { echo "B1: code still does 'read st '"; f=1; }
    printf '%s\n' "$code" | grep -qF '"$W/$st-widgets"' && { echo "B1: code still reads \"\$W/\$st-widgets\""; f=1; }
    grep -qF 'read sst 2>/dev/null < "$d/status"' "$A" || { echo "B1: no local 'read sst' of the slave status"; f=1; }
    # B2 stage-name guard
    for ndl in 'summary_add()' "grep -qE '^(PB|T|AM|HS|V|LB)'"; do grep -qF -- "$ndl" "$A" || { echo "B2 missing [$ndl]"; f=1; }; done
    printf '%s\n' "$code" | grep -E '^[[:space:]]*echo "\$st ' | grep -qF '>> "$SUMMARY"' && { echo "B2: a raw echo \"\$st ...\" >> \$SUMMARY bypasses the guard"; f=1; }
    # B3 INSTRUMENT-FAIL
    for ndl in 'instr_reason()' 'MID read 0 widget files' 'kernel slice has 0 lines'; do grep -qF -- "$ndl" "$A" || { echo "B3 missing [$ndl]"; f=1; }; done
    n=$(grep -c 'instr_reason "' "$A"); [ "$n" = 3 ] || { echo "B3: $n 'instr_reason \"' lines, want 3"; f=1; }
    # B4 tail rule
    for ndl in 'def tail_start' 'TAIL-SIGNAL' 'max(frames // 2, int(TAIL_MIN_S * RATE))'; do grep -qF -- "$ndl" "$R" || { echo "B4 rec.py missing [$ndl]"; f=1; }; done
    grep -qF '[ "$tail" = yes ]' "$A" || { echo "B4: test-audio.sh does not use the tail verdict"; f=1; }
    grep -qF '[ "$other" -gt 0 ]' "$A" && { echo "B4: the old any-nonzero-sample rule is back"; f=1; }
    # B5 LB
    for ndl in 'run_lb "LBT$tn"' 'run_lb "LBV$tn"' 'for tn in 0 1 2 3 4 5 6 7' '(s - c) >= 20 && a >= 2' '--analyze "${SP}capture.wav" --skip 1.0 --freq 1000' 'TX DMIC MUX0=DMIC$tn' 'VA DMIC MUX0=DMIC$tn'; do
        grep -qF -- "$ndl" "$A" || { echo "B5 missing [$ndl]"; f=1; }; done
    for ndl in 'def goertzel_amp' '"--analyze"' '"--compare"'; do grep -qF -- "$ndl" "$R" || { echo "B5 rec.py missing [$ndl]"; f=1; }; done
    # B6 no prompt (nobody is present)
    printf '%s\n' "$code" | grep -qE 'read -p|read ans|read .*< */dev/tty' && { echo "B6: an interactive prompt"; f=1; }
    # B7 modes
    for ndl in 'full|lb|coexist)' 'book3go.audiomode=' 'AUDIO-VERDICT mode='; do grep -qF -- "$ndl" "$A" || { echo "B7 missing [$ndl]"; f=1; }; done
    # B8 PB1 gate
    grep -qF '"RX INT0 DEM MUX|HPHL|HPHR"' "$A" || { echo "B8: PB1 gate does not require HPHL/HPHR"; f=1; }
    # B9 sdw/rproc recorded
    for ndl in 'sdw_compact()' 'rproc_compact()'; do grep -qF -- "$ndl" "$A" || { echo "B9 missing [$ndl]"; f=1; }; done
    n=$(grep -cF 'sdw_pre=$SDW_PRE sdw_post=$(sdw_compact)' "$A"); [ "$n" -ge 3 ] || { echo "B9: sdw pre/post recorded on $n lines, want >= 3"; f=1; }
    return $f
}
r9_info() { local lab="$1"; shift; local out; out=$("$@" 2>&1) && info "#25 $lab: passes" || { info "#25 $lab: superseded by #26h (r110-audio-checks):"; printf '%s\n' "$out" | sed 's/^/          /'; }; }
r9_info "25e test-audio.sh + rec.py (K2 B1-B9): no \$st clobber, stage-name guard, INSTRUMENT-FAIL, tail rule, LB T0-7/V0-7, no prompts, modes, PB1 gate, sdw/rproc" r9_audio "$M/test-audio.sh" "$M/rec.py"
if [ -f "$M/test-audio.sh" ] && [ -f "$M/rec.py" ]; then
    sed 's/read sst 2>\/dev\/null < "$d\/status"/read st 2>\/dev\/null < "$d\/status"/' "$M/test-audio.sh" > "$R9X/k2b1.sh"; r9_fx "K2 B1 read st clobber restored" r9_audio "$R9X/k2b1.sh" "$M/rec.py"
    { cat "$M/test-audio.sh"; echo 'echo "$st pb x" >> "$SUMMARY"'; } > "$R9X/k2b2.sh";                              r9_fx "K2 B2 raw stage echo into SUMMARY" r9_audio "$R9X/k2b2.sh" "$M/rec.py"
    grep -vF 'MID read 0 widget files' "$M/test-audio.sh" > "$R9X/k2b3.sh";                                            r9_fx "K2 B3 INSTRUMENT-FAIL reason dropped" r9_audio "$R9X/k2b3.sh" "$M/rec.py"
    sed 's/TAIL_MIN_S \* RATE/0/' "$M/rec.py" > "$R9X/k2b4.py";                                                         r9_fx "K2 B4 tail window collapsed" r9_audio "$M/test-audio.sh" "$R9X/k2b4.py"
    sed 's/>= 20/>= 0/' "$M/test-audio.sh" > "$R9X/k2b5a.sh";                                                           r9_fx "K2 B5 LB margin 0 dB" r9_audio "$R9X/k2b5a.sh" "$M/rec.py"
    sed 's/0 1 2 3 4 5 6 7/0 1 2 3/' "$M/test-audio.sh" > "$R9X/k2b5b.sh";                                             r9_fx "K2 B5 LB over DMIC0-3 only" r9_audio "$R9X/k2b5b.sh" "$M/rec.py"
    { cat "$M/test-audio.sh"; echo 'read ans < /dev/tty'; } > "$R9X/k2b6.sh";                                         r9_fx "K2 B6 y/n prompt added" r9_audio "$R9X/k2b6.sh" "$M/rec.py"
    sed 's/full|lb|coexist)/full)/' "$M/test-audio.sh" > "$R9X/k2b7.sh";                                               r9_fx "K2 B7 coexist/lb modes dropped" r9_audio "$R9X/k2b7.sh" "$M/rec.py"
    sed 's/RX INT0 DEM MUX|HPHL|HPHR/RX INT0 DEM MUX/' "$M/test-audio.sh" > "$R9X/k2b8.sh";                             r9_fx "K2 B8 PB1 gate without HPHL/HPHR" r9_audio "$R9X/k2b8.sh" "$M/rec.py"
    sed 's/sdw_post=$(sdw_compact)//' "$M/test-audio.sh" > "$R9X/k2b9.sh";                                             r9_fx "K2 B9 sdw post-state dropped" r9_audio "$R9X/k2b9.sh" "$M/rec.py"
fi
echo "== 26. r110 payload, read back out of the built image =="
# R110-PLAN: T-I1 installer (multipath), entry-0 merges (modem guard, shutdown
# remount-ro exit code in pmsg, manual s2idle), boot_id-unique record names,
# return-reboot logging, alt audio topology (entry 3 only), live-experiment
# helpers (user rule 2026-09-26), per-blob names and the entry-8 RTC alarm,
# collect.sh concurrent modem+audio, and L2/L3 fixture scripts. Every checker
# has a fixture that MUST fail.
R10X=$(mktemp -d /tmp/r110fx.XXXXXX)
r10_real() { local lab="$1"; shift; local out; out=$("$@" 2>&1)
    if [ $? = 0 ]; then ok "#26 $lab"; else bad "#26 $lab:"; printf '%s\n' "$out" | tail -40 | sed 's/^/          /'; fi; }
r10_fx() { local lab="$1"; shift
    if "$@" >/dev/null 2>&1; then bad "#26 FIXTURE DID NOT FAIL: $lab -- that checker cannot fire"
    else ok "#26 fixture fails as it must: $lab"; fi; }

# ---------------------------------------------------------------- 26a. T-I1: no multipath binaries; curtin sees no multipath
r10_nompath() {   # <root>
    local r="$1" f=0 b
    [ -d "$r/usr" ] || { echo "no tree at $r"; return 1; }
    for b in usr/sbin/multipath usr/sbin/multipathd sbin/multipath sbin/multipathd usr/bin/multipath usr/bin/multipathd usr/local/sbin/multipath usr/local/sbin/multipathd; do
        { [ -e "$r/$b" ] || [ -L "$r/$b" ]; } && { echo "/$b present (curtin clear-holders would run multipath -r; r109 install failure)"; f=1; }
    done
    grep -q '^Package: multipath-tools$' "$r/var/lib/dpkg/status" 2>/dev/null \
        && awk '/^Package: multipath-tools$/{p=1} p && /^Status:/{print; exit}' "$r/var/lib/dpkg/status" | grep -q 'install ok installed' \
        && { echo "dpkg still lists multipath-tools installed"; f=1; }
    awk '/^Package: kpartx$/{p=1} p && /^Status:/{print; exit}' "$r/var/lib/dpkg/status" 2>/dev/null | grep -q 'install ok installed' \
        || { echo "kpartx is not installed (it must stay)"; f=1; }
    return $f
}
r10_real "26a live squashfs: no multipath/multipathd, kpartx kept" r10_nompath "$S"
r10_real "26a install tree: no multipath/multipathd, kpartx kept" r10_nompath "$T"
mkdir -p "$R10X/mp/usr/sbin" "$R10X/mp/var/lib/dpkg"
cp "$S/var/lib/dpkg/status" "$R10X/mp/var/lib/dpkg/status" 2>/dev/null
printf '#!/bin/sh\nexit 1\n' > "$R10X/mp/usr/sbin/multipath"; chmod +x "$R10X/mp/usr/sbin/multipath"
r10_fx "a tree with /usr/sbin/multipath back (the r109 live tree)" r10_nompath "$R10X/mp"
mapfile -t MPY < <(find "$S/snap/subiquity" -path '*/site-packages/curtin/block/multipath.py' -type f 2>/dev/null)
if [ "${#MPY[@]}" = 1 ]; then
    MSITE=$(dirname "$(dirname "$(dirname "${MPY[0]}")")")
    r10_real "26a shipped snap curtin: multipath_supported() is False on the live tree (and True with fake binaries)" \
        python3 /root/port/fixtures/test-r110-multipath.py "$MSITE" "$S"
    r10_fx "curtin multipath fixture on a tree that has multipath+multipathd" bash -c \
        'cp -p "$1/usr/sbin/multipath" "$1/usr/sbin/multipathd"; python3 /root/port/fixtures/test-r110-multipath.py "$2" "$1"' _ "$R10X/mp" "$MSITE"
else
    bad "#26a expected exactly one shipped curtin/block/multipath.py in the live snap, found ${#MPY[@]}"
fi

# ---------------------------------------------------------------- 26b. alt topology (entry 3 only), default untouched
r10_tplg() {   # <root>
    local r="$1" f=0 d a l
    d="$r/usr/lib/firmware/qcom/qcs6490/SC7280-GalaxyBook3Go-tplg.bin"
    a="$r/usr/lib/firmware/book3go-alt/QCM6490-IDP-tplg.bin"
    l="$r/usr/lib/firmware/book3go-alt/qcom/qcs6490/SC7280-GalaxyBook3Go-tplg.bin"
    [ "$(md5sum < "$d" 2>/dev/null | cut -c1-32)" = 4fcc72c95c0858c54c5b92630e7283c6 ] || { echo "default topology md5 changed/missing: $(md5sum < "$d" 2>/dev/null | cut -c1-32)"; f=1; }
    [ "$(md5sum < "$a" 2>/dev/null | cut -c1-32)" = 2fd1bddb9ddba0daa3cef165d01208be ] || { echo "alt IDP topology missing or wrong md5"; f=1; }
    [ "$(readlink "$l" 2>/dev/null)" = ../../QCM6490-IDP-tplg.bin ] || { echo "book3go-alt/qcom/qcs6490/SC7280-GalaxyBook3Go-tplg.bin is not the ../../QCM6490-IDP-tplg.bin symlink"; f=1; }
    [ "$(find "$r/usr/lib/firmware/book3go-alt" \( -type f -o -type l \) 2>/dev/null | wc -l)" = 2 ] || { echo "book3go-alt holds more than the topology (firmware_class.path would override other firmware)"; f=1; }
    [ -d "$r/usr/lib/firmware/book3go-none" ] && [ -z "$(ls -A "$r/usr/lib/firmware/book3go-none" 2>/dev/null)" ] || { echo "book3go-none (default reload path) missing or not empty"; f=1; }
    return $f
}
r10_real "26b live: default topology unchanged (Radxa md5), IDP only under book3go-alt as the tplg name" r10_tplg "$S"
[ -e "$T/usr/lib/firmware/book3go-alt" ] && bad "#26b the installed system carries book3go-alt (live tree only)" || ok "#26b book3go-alt is live-tree only"
rm -rf "$R10X/tp"; mkdir -p "$R10X/tp/usr/lib/firmware"; cp -a "$S/usr/lib/firmware/qcom" "$S/usr/lib/firmware/book3go-alt" "$S/usr/lib/firmware/book3go-none" "$R10X/tp/usr/lib/firmware/" 2>/dev/null
cp "$R10X/tp/usr/lib/firmware/book3go-alt/QCM6490-IDP-tplg.bin" "$R10X/tp/usr/lib/firmware/qcom/qcs6490/SC7280-GalaxyBook3Go-tplg.bin" 2>/dev/null
r10_fx "default topology overwritten with the IDP file" r10_tplg "$R10X/tp"
rm -rf "$R10X/tp"; mkdir -p "$R10X/tp/usr/lib/firmware"; cp -a "$S/usr/lib/firmware/qcom" "$S/usr/lib/firmware/book3go-alt" "$S/usr/lib/firmware/book3go-none" "$R10X/tp/usr/lib/firmware/" 2>/dev/null
mkdir -p "$R10X/tp/usr/lib/firmware/book3go-alt/qcom/sc7280"; echo x > "$R10X/tp/usr/lib/firmware/book3go-alt/qcom/sc7280/extra.bin"
r10_fx "book3go-alt carrying another firmware file" r10_tplg "$R10X/tp"
r10_tplglog() {   # <book3go-tplg-log>: BEHAVIOURAL, no-op without the token
    local s="$1" out
    [ -x "$s" ] || { echo "no executable $s"; return 1; }
    mkdir -p "$R10X/tl"; sed -e "s|/proc/cmdline|$R10X/tl/cmdline|g" -e "s|/run/book3go|$R10X/tl/run|g" -e 's|> /dev/kmsg|> /dev/null|g' "$s" > "$R10X/tl/t.sh"
    echo "boot=casper book3go.entry=0 panic=20 ---" > "$R10X/tl/cmdline"; rm -rf "$R10X/tl/run"
    out=$(sh "$R10X/tl/t.sh" 2>&1) || { echo "exit non-zero without token"; return 1; }
    [ -z "$out" ] && [ ! -e "$R10X/tl/run/audio-tplg" ] || { echo "not a no-op without book3go.tplg: [$out]"; return 1; }
    echo "boot=casper book3go.entry=3 book3go.tplg=idp panic=20 ---" > "$R10X/tl/cmdline"
    out=$(sh "$R10X/tl/t.sh" 2>&1)
    case "$out" in *"token=idp"*) ;; *) echo "with the token it does not record it: [$out]"; return 1 ;; esac
    [ "$(cat "$R10X/tl/run/audio-tplg" 2>/dev/null)" = idp ] || { echo "no /run/book3go/audio-tplg label"; return 1; }
    grep -qx 'ConditionKernelCommandLine=book3go.tplg' "$(dirname "$s")/../../../etc/systemd/system/book3go-tplg.service" 2>/dev/null || { echo "book3go-tplg.service not conditioned on book3go.tplg"; return 1; }
    return 0
}
r10_real "26b book3go-tplg-log: no-op without book3go.tplg, records the label with it" r10_tplglog "$S/usr/local/sbin/book3go-tplg-log"
mkdir -p "$R10X/tlf/usr/local/sbin" "$R10X/tlf/etc/systemd/system"
grep -v '^\[ -n "\$t" \] || exit 0$' "$S/usr/local/sbin/book3go-tplg-log" > "$R10X/tlf/usr/local/sbin/book3go-tplg-log"; chmod +x "$R10X/tlf/usr/local/sbin/book3go-tplg-log"
cp "$S/etc/systemd/system/book3go-tplg.service" "$R10X/tlf/etc/systemd/system/" 2>/dev/null
r10_fx "book3go-tplg-log without its no-token exit" r10_tplglog "$R10X/tlf/usr/local/sbin/book3go-tplg-log"

# ---------------------------------------------------------------- 26c. live helpers
r10_helpers() {   # <root>
    local r="$1" f=0 h
    for h in book3go-audio-reload book3go-live-run book3go-live-save book3go-suspend book3go-tplg-log; do
        [ -x "$r/usr/local/sbin/$h" ] || { echo "no executable $h"; f=1; continue; }
        sh -n "$r/usr/local/sbin/$h" 2>/dev/null || { echo "$h does not parse"; f=1; }
        r9_nowrite "$r/usr/local/sbin/$h" || f=1
    done
    for h in book3go-gpu-gov book3go-iris-pm book3go-rtc-wake; do
        [ -x "$r/usr/local/sbin/$h" ] || { echo "no executable $h (L4)"; f=1; continue; }
        bash -n "$r/usr/local/sbin/$h" 2>/dev/null || { echo "$h does not parse"; f=1; }
        cmp -s "$r/usr/local/sbin/$h" "/root/port/$h" || { echo "$h differs from /root/port/$h"; f=1; }
    done
    h="$r/usr/local/sbin/book3go-audio-reload"
    for ndl in 'status) status; exit 0 ;;' '/sys/module/firmware_class/parameters/path' '/run/book3go/audio-tplg' 'rmmod "$m"' '"$D/unbind"' '"$D/bind"' 'modprobe "$m"'; do
        grep -qF -- "$ndl" "$h" 2>/dev/null || { echo "audio-reload missing [$ndl]"; f=1; }
    done
    grep -v '^[[:space:]]*#' "$h" 2>/dev/null | grep -qE '(rmmod|modprobe -r).*(wcd|macro|soundwire|q6prm|snd_q6apm( |$))' && { echo "audio-reload unloads a macro/codec/soundwire/q6prm/snd_q6apm module (-110 risk)"; f=1; }
    h="$r/usr/local/sbin/book3go-live-run"
    for ndl in 'export BOOK3GO_CMDLINE="$cl"' 'unshare -m --propagation private' 'mount --bind "$1" /proc/cmdline' '/cdrom/results/live-$bid'; do
        grep -qF -- "$ndl" "$h" 2>/dev/null || { echo "live-run missing [$ndl]"; f=1; }
    done
    grep -qF '/cdrom/results/live-$bid' "$r/usr/local/sbin/book3go-live-save" 2>/dev/null || { echo "live-save does not write under live-<boot_id>"; f=1; }
    grep -qF 'systemctl suspend' "$r/usr/local/sbin/book3go-suspend" 2>/dev/null || { echo "book3go-suspend does not suspend"; f=1; }
    grep -qx 'IdleAction=ignore' "$r/etc/systemd/logind.conf.d/10-book3go-no-button-actions.conf" 2>/dev/null || { echo "logind IdleAction=ignore missing (M0-3: no automatic idle suspend)"; f=1; }
    for h in dtc powertop arecord qmicli qrtr-lookup evtest i2cdetect; do
        [ -x "$r/usr/bin/$h" ] || [ -x "$r/usr/sbin/$h" ] || { echo "live tool $h missing"; f=1; }
    done
    return $f
}
r10_real "26c live helpers: audio-reload, live-run (BOOK3GO_CMDLINE + private /proc/cmdline), live-save, suspend, L4 helpers, tools" r10_helpers "$S"
mkh() { rm -rf "$R10X/h"; mkdir -p "$R10X/h/usr/local/sbin" "$R10X/h/etc/systemd/logind.conf.d" "$R10X/h/usr/bin" "$R10X/h/usr/sbin"
    for h in book3go-audio-reload book3go-live-run book3go-live-save book3go-suspend book3go-tplg-log book3go-gpu-gov book3go-iris-pm book3go-rtc-wake; do cp -p "$S/usr/local/sbin/$h" "$R10X/h/usr/local/sbin/" 2>/dev/null; done
    cp -p "$S/etc/systemd/logind.conf.d/10-book3go-no-button-actions.conf" "$R10X/h/etc/systemd/logind.conf.d/" 2>/dev/null
    for h in dtc powertop arecord qmicli qrtr-lookup evtest i2cdetect; do printf '#!/bin/sh\n' > "$R10X/h/usr/bin/$h"; chmod +x "$R10X/h/usr/bin/$h"; done; }
mkh; r10_real "26c fixture tree is a faithful copy (control)" r10_helpers "$R10X/h"
mkh; echo 'rmmod wcd938x' >> "$R10X/h/usr/local/sbin/book3go-audio-reload"
r10_fx "audio-reload that unloads wcd938x" r10_helpers "$R10X/h"
mkh; sed -i '/export BOOK3GO_CMDLINE=/d' "$R10X/h/usr/local/sbin/book3go-live-run"
r10_fx "live-run without BOOK3GO_CMDLINE" r10_helpers "$R10X/h"
mkh; sed -i '/^IdleAction=ignore$/d' "$R10X/h/etc/systemd/logind.conf.d/10-book3go-no-button-actions.conf"
r10_fx "logind without IdleAction=ignore" r10_helpers "$R10X/h"
mkh; rm -f "$R10X/h/usr/bin/dtc"
r10_fx "live tree without dtc" r10_helpers "$R10X/h"

# ---------------------------------------------------------------- 26d. entry-0 modem guard (M0-2)
r10_mguard() {   # <root>
    local r="$1" f=0 m u
    m="$r/usr/local/sbin/book3go-modem"; u="$r/etc/systemd/system/book3go-modem-guard.service"
    [ -f "$u" ] || { echo "no $u"; return 1; }
    grep -qx 'ConditionKernelCommandLine=book3go.modem=on' "$u" || { echo "guard not limited to book3go.modem=on"; f=1; }
    grep -qx 'ExecStart=/usr/local/sbin/book3go-modem watch' "$u" || { echo "guard does not run book3go-modem watch"; f=1; }
    grep -q '^Requires=book3go-modem.service' "$u" && grep -q '^After=book3go-modem.service' "$u" || { echo "guard not bound after the modem unit"; f=1; }
    [ -e "$r/etc/systemd/system/multi-user.target.wants/book3go-modem-guard.service" ] || { echo "guard not enabled"; f=1; }
    for ndl in 'watch)' 'efs)' 'SAFETY FAIL watch' '"$0" stop' 'blockdev --getro "/dev/disk/by-partlabel/$p"' 'cmp -s /run/book3go/efs-before.txt /run/book3go/efs-now.txt' 'rmtfs-without-r'; do
        grep -qF -- "$ndl" "$m" || { echo "book3go-modem missing [$ndl]"; f=1; }
    done
    awk '/^watch\)/{w=1} w && /SAFETY FAIL/ && !s {s=NR} w && /"\$0" stop/ && !t {t=NR} /^efs\)/{w=0} END { exit !(s && t && s < t) }' "$m" || { echo "watch does not log SAFETY FAIL before stopping"; f=1; }
    grep -av '^[[:space:]]*#' "$m" | grep -qa 'qmicli' && { echo "book3go-modem (entry 0) runs qmicli"; f=1; }
    r9_nowrite "$m" || f=1
    return $f
}
r10_real "26d live: book3go-modem-guard (ro=1 + EFS md5 + rmtfs -r every 120 s; SAFETY FAIL then stop), efs subcommand" r10_mguard "$S"
mkg() { rm -rf "$R10X/g"; mkdir -p "$R10X/g/usr/local/sbin" "$R10X/g/etc/systemd/system/multi-user.target.wants"
    cp -p "$S/usr/local/sbin/book3go-modem" "$R10X/g/usr/local/sbin/"; cp -p "$S/etc/systemd/system/book3go-modem-guard.service" "$R10X/g/etc/systemd/system/"
    ln -s ../book3go-modem-guard.service "$R10X/g/etc/systemd/system/multi-user.target.wants/book3go-modem-guard.service"; }
mkg; r10_real "26d fixture tree is a faithful copy (control)" r10_mguard "$R10X/g"
mkg; sed -i '/SAFETY FAIL watch/d' "$R10X/g/usr/local/sbin/book3go-modem"
r10_fx "watch that stops without a SAFETY FAIL line" r10_mguard "$R10X/g"
mkg; sed -i '/^ConditionKernelCommandLine=/d' "$R10X/g/etc/systemd/system/book3go-modem-guard.service"
r10_fx "guard unit with no Condition" r10_mguard "$R10X/g"
mkg; echo 'qmicli -d qrtr://0 --dms-set-operating-mode=online' >> "$R10X/g/usr/local/sbin/book3go-modem"
r10_fx "book3go-modem with a qmicli write" r10_mguard "$R10X/g"

# ---------------------------------------------------------------- 26e. M0-1 record + base fixes (pmsg, boot_id names, return reboot)
r10_records() {   # <root>
    local r="$1" f=0 g e sr fu
    g="$r/usr/local/sbin/book3go-cdrom-guard"; e="$r/usr/local/sbin/book3go-efi-bootlog"; sr="$r/usr/local/sbin/book3go-safe-reboot"; fu="$r/usr/local/sbin/book3go-failed-units"
    { grep -q '^k() {.*/dev/pmsg0' "$g" && grep -qF 'k "shutdown: sync; mount -o remount,ro /cdrom exit=$rc' "$g"; } 2>/dev/null || { echo "shutdown remount-ro exit code does not reach pmsg (kernel.printk=4 keeps level-4 kmsg off console-ramoops)"; f=1; }
    grep -qF '/sys/fs/pstore/pmsg-ramoops*' "$e" 2>/dev/null || { echo "efi-bootlog does not read pmsg-ramoops"; f=1; }
    grep -qF 'file="$OUT/efi-${entry:-unknown}-${stamp}-${bid:-nobootid}.txt"' "$e" 2>/dev/null || { echo "efi-<entry> file name has no boot_id (r109: 5 boots, 3 files)"; f=1; }
    grep -qF 'random/boot_id' "$fu" 2>/dev/null || { echo "failed-units file name has no boot_id"; f=1; }
    awk '/book3go-cdrom-rw safe-reboot/ {w=NR} />> \/cdrom\/results\/reboot-requests.log/ {a=NR} /^mount -o remount,ro \/cdrom; rrc=\$\?$/ {o=NR} END { exit !(w && a && o && w < a && a < o) }' "$sr" \
        || { echo "safe-reboot does not make /cdrom writable (logged) before the reboot-requests.log append (r109: 2, 5, 7 lost)"; f=1; }
    grep -qF '/dev/pmsg0' "$sr" 2>/dev/null || { echo "safe-reboot does not write pmsg"; f=1; }
    return $f
}
r10_real "26e live: shutdown exit code + safe-reboot in pmsg, efi-bootlog reads pmsg, boot_id-unique names, return reboot logged" r10_records "$S"
mkr() { rm -rf "$R10X/r"; mkdir -p "$R10X/r/usr/local/sbin"; for x in book3go-cdrom-guard book3go-efi-bootlog book3go-safe-reboot book3go-failed-units; do cp -p "$S/usr/local/sbin/$x" "$R10X/r/usr/local/sbin/"; done; }
mkr; r10_real "26e fixture tree is a faithful copy (control)" r10_records "$R10X/r"
mkr; sed -i 's/ | tee -a \/dev\/pmsg0 > \/dev\/kmsg/ > \/dev\/kmsg/' "$R10X/r/usr/local/sbin/book3go-cdrom-guard"
r10_fx "cdrom-guard back to kmsg only (the r109 shape: no exit code survived)" r10_records "$R10X/r"
mkr; sed -i 's/-${bid:-nobootid}\.txt"/.txt"/' "$R10X/r/usr/local/sbin/book3go-efi-bootlog"
r10_fx "efi-bootlog named by clock only" r10_records "$R10X/r"
mkr; sed -i '/book3go-cdrom-rw safe-reboot/d' "$R10X/r/usr/local/sbin/book3go-safe-reboot"
r10_fx "safe-reboot appending to a read-only stick (r109)" r10_records "$R10X/r"

# ---------------------------------------------------------------- 26f. per-blob names, RTC alarm only on entry 8's blob
r10_blobs() {   # <casper dir>
    local d="$1" f=0 b v want rtc na nna=0
    for v in "" -minimal -audio2 -modem -modem-audio -modem-rtc -modem-audio-rtc; do
        b="$d/sc7280-samsung-galaxybook3go$v.dtb"; want=${v#-}; [ -n "$want" ] || want=normal
        [ -f "$b" ] || { echo "no $b"; f=1; continue; }
        [ "$(fdtget -t s "$b" / book3go,dtb-name 2>/dev/null)" = "$want" ] || { echo "$(basename "$b"): book3go,dtb-name is '$(fdtget -t s "$b" / book3go,dtb-name 2>/dev/null)', want $want"; f=1; }
    done
    for b in "$d"/*.dtb; do
        rtc=$(fdtget -l "$b" /soc@0/spmi@c440000/pmic@0 2>/dev/null | grep '^rtc@' | head -1)
        [ -n "$rtc" ] || { echo "$(basename "$b"): no PMK8350 rtc node"; f=1; continue; }
        na=$(fdtget -p "$b" "/soc@0/spmi@c440000/pmic@0/$rtc" 2>/dev/null | grep -cx 'qcom,no-alarm')
        if [ "$na" = 0 ]; then nna=$((nna + 1)); case "$(basename "$b")" in sc7280-samsung-galaxybook3go-modem-rtc.dtb|sc7280-samsung-galaxybook3go-modem-audio-rtc.dtb) ;; *) echo "$(basename "$b") lacks qcom,no-alarm (only entry 8's blob and the r111 book3go-full blob may)"; f=1 ;; esac; fi
    done
    [ "$nna" = 2 ] || { echo "$nna blobs lack qcom,no-alarm, want exactly 2 (modem-rtc, modem-audio-rtc)"; f=1; }
    return $f
}
r10_real "26f every blob names itself; exactly two (modem-rtc entry 8, r111 modem-audio-rtc) drop qcom,no-alarm" r10_blobs "$M/casper"
rm -rf "$R10X/b"; mkdir -p "$R10X/b"; cp "$M"/casper/*.dtb "$R10X/b/" 2>/dev/null
fdtput -d "$R10X/b/sc7280-samsung-galaxybook3go.dtb" /soc@0/spmi@c440000/pmic@0/rtc@6100 qcom,no-alarm 2>/dev/null
r10_fx "the entry-0-family base blob with no-alarm dropped too" r10_blobs "$R10X/b"
rm -rf "$R10X/b"; mkdir -p "$R10X/b"; cp "$M"/casper/*.dtb "$R10X/b/" 2>/dev/null
fdtput -t s "$R10X/b/sc7280-samsung-galaxybook3go-modem.dtb" / book3go,dtb-name normal 2>/dev/null
r10_fx "modem blob mislabelled normal" r10_blobs "$R10X/b"

# ---------------------------------------------------------------- 26g. collect.sh: modem in the background, audio concurrently (T-M2)
r10_conc() {   # <collect.sh>
    local c="$1" f=0
    bash -n "$c" 2>/dev/null || { echo "does not parse"; f=1; }
    for ndl in 'CONC=1; TESTS="$TEST1 $TEST2 $TEST1"' '/run/book3go/modem-watch.ready' 'MODEMJOB=$!' 'wait "$MODEMJOB"' 'bid=$(cut -c1-8 /proc/sys/kernel/random/boot_id)'; do
        grep -qF -- "$ndl" "$c" || { echo "missing: [$ndl]"; f=1; }
    done
    grep -qE 'bash /cdrom/test-\$TEST\.sh" &$' "$c" || { echo "the modem test is not started in the background"; f=1; }
    return $f
}
r10_real "26g collect.sh: modem-start backgrounded, test2 waits for modem-watch.ready, then wait; efi file by boot_id" r10_conc "$M/collect.sh"
sed 's|bash /cdrom/test-$TEST.sh" &$|bash /cdrom/test-$TEST.sh"|' "$M/collect.sh" > "$R10X/fx-seq.sh"
r10_fx "collect.sh running modem and audio one after the other again (r109)" r10_conc "$R10X/fx-seq.sh"

# ---------------------------------------------------------------- 26h. L2 / L3 fixture scripts (they build their own must-fail mutants)
r10_real "26h L3 r110-modem-checks on the shipped test-modem-start.sh (A1-A6 + 12 mutants)" bash /root/port/fixtures/r110-modem-checks.sh "$M/test-modem-start.sh"
r10_real "26h L2 r110-audio-checks on the shipped test-audio.sh + live firmware (A1-A13, T1-T3, mutants)" bash /root/port/fixtures/r110-audio-checks.sh "$M/test-audio.sh" "$S/usr/lib/firmware"
r10_real "26h L2 r110-audio-checks on the repo test-audio.sh" bash /root/port/fixtures/r110-audio-checks.sh /root/port/test-audio.sh
[ "$(md5sum < /root/port/fixtures/r110-test-audio.pre-r110.sh 2>/dev/null | cut -c1-32)" = 8edf1ac636ad7ae78847b1ca34673e1f ] \
    && r10_fx "the pinned r109 test-audio.sh (fixtures/r110-test-audio.pre-r110.sh)" bash /root/port/fixtures/r110-audio-checks.sh /root/port/fixtures/r110-test-audio.pre-r110.sh \
    || bad "#26h fixtures/r110-test-audio.pre-r110.sh missing or not the pinned copy"
# ---------------------------------------------------------------- 26i. ModemManager never runs by itself
r10_mm() {   # <root>
    local r="$1" f=0 d
    { [ -e "$r/etc/systemd/system/multi-user.target.wants/ModemManager.service" ] || [ -L "$r/etc/systemd/system/multi-user.target.wants/ModemManager.service" ]; } && { echo "ModemManager is enabled (multi-user wants link)"; f=1; }
    { [ -e "$r/etc/systemd/system/dbus-org.freedesktop.ModemManager1.service" ] || [ -L "$r/etc/systemd/system/dbus-org.freedesktop.ModemManager1.service" ]; } && { echo "ModemManager D-Bus alias present (bus activation would start it)"; f=1; }
    d="$r/etc/systemd/system/ModemManager.service.d/book3go-gate.conf"
    grep -qx 'ConditionKernelCommandLine=|book3go.test=modem-start' "$d" 2>/dev/null && grep -qx 'ConditionPathExists=|/run/book3go/mm-allow' "$d" \
        || { echo "no gate drop-in on ModemManager.service"; f=1; }
    grep -qx 'ConditionKernelCommandLine=book3go.test=modem-start' "$r/etc/systemd/system/book3go-mm-gate.service" 2>/dev/null || { echo "book3go-mm-gate not limited to modem-start"; f=1; }
    return $f
}
r10_real "26i live: ModemManager disabled, gated to book3go.test=modem-start or an explicit live-run book3go.mm=on" r10_mm "$S"
r10_real "26i install tree: ModemManager disabled and gated" r10_mm "$T"
rm -rf "$R10X/mm"; mkdir -p "$R10X/mm/etc/systemd/system/multi-user.target.wants"; cp -a "$S/etc/systemd/system/ModemManager.service.d" "$S/etc/systemd/system/book3go-mm-gate.service" "$R10X/mm/etc/systemd/system/" 2>/dev/null
r10_real "26i fixture tree is a faithful copy (control)" r10_mm "$R10X/mm"
ln -s /usr/lib/systemd/system/ModemManager.service "$R10X/mm/etc/systemd/system/multi-user.target.wants/ModemManager.service"
r10_fx "ModemManager enabled again (the r109 live tree)" r10_mm "$R10X/mm"
rm -f "$R10X/mm/etc/systemd/system/multi-user.target.wants/ModemManager.service"; rm -rf "$R10X/mm/etc/systemd/system/ModemManager.service.d"
r10_fx "ModemManager without the gate drop-in" r10_mm "$R10X/mm"
grep -qF 'book3go.mm=on' "$S/usr/local/sbin/book3go-live-run" && grep -qF 'rm -f /run/book3go/mm-allow' "$S/usr/local/sbin/book3go-live-run" \
    && ok "#26i live-run starts ModemManager only on book3go.mm=on and removes the allow flag" || bad "#26i live-run ModemManager handling missing"
rm -rf "$R10X"

# ============ R111-PLAN: install failures #2/#3, installed modem stack + GRUB ==
# Every checker below has a must-fail fixture built from the real artifact.
R11X=$(mktemp -d /tmp/r111fx.XXXXXX)
r11_real() { local lab="$1"; shift; local out; out=$("$@" 2>&1)
    if [ $? = 0 ]; then ok "#27 $lab"; else bad "#27 $lab:"; printf '%s\n' "$out" | tail -30 | sed 's/^/          /'; fi; }
r11_fx() { local lab="$1"; shift
    if "$@" >/dev/null 2>&1; then bad "#27 FIXTURE DID NOT FAIL: $lab -- that checker cannot fire"
    else ok "#27 fixture fails as it must: $lab"; fi; }

# ---------------------------------------------------------------- 27a. serial rule runs on change events too (install failure #2)
# The r110 rule was ACTION=="add"; curtin's partitioning ends in change
# uevents that re-run the stock scsi_id rules, so ID_SERIAL fell back to
# 2SAMSUNG and the guard matched 0 disks. The behavioural half is
# fixtures/r111-udev-change.sh (a rule evaluator over add/change/remove).
r11_serial_rule() {   # <rules file>
    local r="$1" f=0 body
    [ -f "$r" ] || { echo "no $r"; return 1; }
    body=$(grep -v '^\s*#' "$r" | sed -e ':a' -e '/\\$/N; s/\\\n//; ta')
    printf '%s\n' "$body" | grep -q 'PROGRAM="/usr/local/sbin/book3go-serial-lun %k"' || { echo "no book3go-serial-lun PROGRAM rule"; f=1; }
    printf '%s\n' "$body" | grep 'book3go-serial-lun' | grep -q 'ACTION!="remove"' || { echo "serial rule is not ACTION!=\"remove\""; f=1; }
    printf '%s\n' "$body" | grep 'book3go-serial-lun' | grep -q 'ACTION=="add"' && { echo "serial rule still add-only"; f=1; }
    bash /root/port/fixtures/r111-udev-change.sh "$r" || { echo "change-event simulation says the rule does not fire on change"; f=1; }
    return $f
}
r11_real "27a live 59-book3go-serial-lun.rules fires on add AND change (not remove)" r11_serial_rule "$S/etc/udev/rules.d/59-book3go-serial-lun.rules"
r11_real "27a install tree 59-book3go-serial-lun.rules fires on add AND change"     r11_serial_rule "$T/etc/udev/rules.d/59-book3go-serial-lun.rules"
sed 's/ACTION!="remove"/ACTION=="add"/' "$S/etc/udev/rules.d/59-book3go-serial-lun.rules" > "$R11X/fx-add.rules"
r11_fx "the r110 add-only serial rule (install failure #2)" r11_serial_rule "$R11X/fx-add.rules"
sed 's/ACTION!="remove"/ACTION!="change"/' "$S/etc/udev/rules.d/59-book3go-serial-lun.rules" > "$R11X/fx-nochange.rules"
r11_fx "serial rule that skips change events" r11_serial_rule "$R11X/fx-nochange.rules"

# ---------------------------------------------------------------- 27b. rsync in the live squashfs (install failure #3)
r11_rsync() {   # <root>
    [ -x "$1/usr/bin/rsync" ] || { echo "no executable $1/usr/bin/rsync (curtin extract: FileNotFoundError 'rsync')"; return 1; }
    grep -q '^Package: rsync$' "$1/var/lib/dpkg/status" 2>/dev/null || { echo "rsync not registered in dpkg"; return 1; }
}
r11_real "27b live squashfs has /usr/bin/rsync (curtin copy_to_target)" r11_rsync "$S"
mkdir -p "$R11X/norsync/usr/bin"; r11_fx "a live tree without rsync (the r110 stick)" r11_rsync "$R11X/norsync"

# ---------------------------------------------------------------- 27c. installed modem stack = live modem stack (CHANGES.md 1-3)
r11_modem() {   # <inst root> <live root>
    local t="$1" l="$2" f=0 u x
    for x in usr/local/sbin/book3go-modem usr/local/sbin/book3go-suspend; do
        [ -x "$t/$x" ] || { echo "$x missing or not executable"; f=1; continue; }
        cmp -s "$t/$x" "$l/$x" || { echo "$x differs from the live tree"; f=1; }
    done
    for u in book3go-rmtfs-ro.service book3go-modem.service book3go-modem-guard.service; do
        [ -f "$t/etc/systemd/system/$u" ] || { echo "$u missing"; f=1; continue; }
        cmp -s "$t/etc/systemd/system/$u" "$l/etc/systemd/system/$u" || { echo "$u differs from the live tree"; f=1; }
        grep -qx 'ConditionKernelCommandLine=book3go.modem=on' "$t/etc/systemd/system/$u" || { echo "$u not gated on book3go.modem=on"; f=1; }
        [ "$(readlink "$t/etc/systemd/system/multi-user.target.wants/$u" 2>/dev/null)" = "../$u" ] || { echo "$u: no multi-user wants link ../$u"; f=1; }
    done
    grep -q 'ExecStart=/usr/bin/rmtfs -r -P -v' "$t/etc/systemd/system/book3go-rmtfs-ro.service" 2>/dev/null || { echo "rmtfs unit is not -r"; f=1; }
    return $f
}
r11_real "27c install tree: book3go-modem, book3go-suspend, 3 gated units + wants links, same bytes as live" r11_modem "$T" "$S"
rm -rf "$R11X/m"; mkdir -p "$R11X/m/usr/local/sbin" "$R11X/m/etc/systemd/system"
cp -a "$T/usr/local/sbin/book3go-modem" "$T/usr/local/sbin/book3go-suspend" "$R11X/m/usr/local/sbin/" 2>/dev/null
cp -a "$T/etc/systemd/system/book3go-rmtfs-ro.service" "$T/etc/systemd/system/book3go-modem.service" "$T/etc/systemd/system/book3go-modem-guard.service" "$T/etc/systemd/system/multi-user.target.wants" "$R11X/m/etc/systemd/system/" 2>/dev/null
r11_real "27c fixture tree is a faithful copy (control)" r11_modem "$R11X/m" "$S"
rm -f "$R11X/m/etc/systemd/system/multi-user.target.wants/book3go-modem-guard.service"
r11_fx "install tree without the modem-guard wants link" r11_modem "$R11X/m" "$S"
ln -s ../book3go-modem-guard.service "$R11X/m/etc/systemd/system/multi-user.target.wants/book3go-modem-guard.service"
sed -i '/^ConditionKernelCommandLine=book3go.modem=on$/d' "$R11X/m/etc/systemd/system/book3go-modem.service"
r11_fx "installed book3go-modem.service with the book3go.modem=on gate removed" r11_modem "$R11X/m" "$S"
r11_fx "an install tree with no modem stack (the r110 install)" r11_modem "$R11X/norsync" "$S"

# ---------------------------------------------------------------- 27d. installed GRUB: saved default, generated entries, menu unchanged
r11_grubd() {   # <root>
    local r="$1" f=0 c="$1/etc/default/grub.d/10-book3go.cfg"
    [ "$(md5sum < "$c" 2>/dev/null | cut -c1-32)" = bc69a5f7e2e2d82160e713c5c3833edc ] || { echo "10-book3go.cfg is not the laptop's step-7 file (bc69a5f7...)"; f=1; }
    [ "$(grep -c '^GRUB_DEFAULT=' "$c" 2>/dev/null)" = 1 ] && [ "$(grep '^GRUB_DEFAULT=' "$c")" = GRUB_DEFAULT=saved ] || { echo "not exactly one GRUB_DEFAULT=saved"; f=1; }
    grep -qE '^GRUB_TIMEOUT|^GRUB_TIMEOUT_STYLE' "$c" && { echo "10-book3go.cfg touches the timeout/hidden menu (user: keep current)"; f=1; }
    return $f
}
r11_real "27d install tree 10-book3go.cfg = laptop step 7 (GRUB_DEFAULT=saved, timeout untouched)" r11_grubd "$T"
r11_real "27d live tree 10-book3go.cfg, same file" r11_grubd "$S"
mkdir -p "$R11X/g/etc/default/grub.d"; grep -v '^GRUB_DEFAULT=saved$' "$T/etc/default/grub.d/10-book3go.cfg" > "$R11X/g/etc/default/grub.d/10-book3go.cfg"
r11_fx "10-book3go.cfg without GRUB_DEFAULT=saved (grub-reboot would do nothing)" r11_grubd "$R11X/g"
{ cat "$T/etc/default/grub.d/10-book3go.cfg"; echo 'GRUB_TIMEOUT=5'; } > "$R11X/g/etc/default/grub.d/10-book3go.cfg"
r11_fx "10-book3go.cfg that changes the timeout" r11_grubd "$R11X/g"

r11_entries() {   # <root> -- run the shipped generator against that root and read its menu
    local r="$1" f=0 o="$R11X/42.out" id
    [ -x "$r/etc/grub.d/42_book3go" ] || { echo "no executable etc/grub.d/42_book3go"; return 1; }
    BOOK3GO_GRUB_ROOT="$r" BOOK3GO_BOOT_SEPARATE=1 GRUB_DEVICE=/dev/mapper/ubuntu--vg-ubuntu--lv GRUB_DEVICE_UUID=0000 \
        GRUB_CMDLINE_LINUX="clk_ignore_unused pd_ignore_unused nmi_watchdog=panic softlockup_panic=1 hung_task_panic=1 panic=20" \
        GRUB_CMDLINE_LINUX_DEFAULT="console=tty0" sh "$r/etc/grub.d/42_book3go" > "$o" 2>/dev/null || { echo "42_book3go exited non-zero"; return 1; }
    grub-script-check "$o" || { echo "generated menu fails grub-script-check"; f=1; }
    for id in "book3go-modem:sc7280-samsung-galaxybook3go-modem.dtb" "book3go-full:sc7280-samsung-galaxybook3go-modem-audio-rtc.dtb"; do
        awk -v id="--id ${id%%:*}" 'index($0,id){on=1} on{print} on&&/^}/{exit}' "$o" > "$R11X/e"
        [ -s "$R11X/e" ] || { echo "no menuentry ${id%%:*}"; f=1; continue; }
        grep -qx "	search --no-floppy --file --set=root /dtbs/${id#*:}" "$R11X/e" || { echo "${id%%:*}: root not found by search --file /dtbs/${id#*:}"; f=1; }
        grep -qx "	devicetree /dtbs/${id#*:}" "$R11X/e" || { echo "${id%%:*}: devicetree is not /dtbs/${id#*:}"; f=1; }
        grep -q 'search.*--fs-uuid\|UUID=' "$R11X/e" && { echo "${id%%:*}: uses a UUID"; f=1; }
        grep -E '^	linux ' "$R11X/e" | grep -q ' clk_ignore_unused pd_ignore_unused nmi_watchdog=panic softlockup_panic=1 hung_task_panic=1 panic=20 console=tty0 book3go.modem=on$' \
            || { echo "${id%%:*}: cmdline is not the default one + book3go.modem=on"; f=1; }
        [ -f "$r/boot/dtbs/${id#*:}" ] || { echo "no $r/boot/dtbs/${id#*:}"; f=1; }
    done
    return $f
}
r11_real "27d install tree: 42_book3go emits book3go-modem and book3go-full (search --file, no UUID, cmdline + book3go.modem=on)" r11_entries "$T"
rm -rf "$R11X/t"; mkdir -p "$R11X/t/etc/grub.d" "$R11X/t/boot/dtbs"
cp -a "$T/etc/grub.d/42_book3go" "$R11X/t/etc/grub.d/" 2>/dev/null; cp -a "$T"/boot/vmlinuz-* "$T"/boot/initrd.img-* "$R11X/t/boot/" 2>/dev/null
cp -a "$T"/boot/dtbs/*.dtb "$R11X/t/boot/dtbs/" 2>/dev/null
r11_real "27d fixture tree is a faithful copy (control)" r11_entries "$R11X/t"
rm -f "$R11X/t/boot/dtbs/sc7280-samsung-galaxybook3go-modem-audio-rtc.dtb"
r11_fx "install tree without the modem-audio-rtc DTB (no book3go-full entry)" r11_entries "$R11X/t"
cp -a "$T"/boot/dtbs/*.dtb "$R11X/t/boot/dtbs/" 2>/dev/null
sed -i 's/ book3go.modem=on" | tr/" | tr/' "$R11X/t/etc/grub.d/42_book3go"
r11_fx "generator that drops book3go.modem=on" r11_entries "$R11X/t"

# ---------------------------------------------------------------- 27e. DTB package carries /boot/dtbs, identical to casper/
r11_dtbpkg() {   # <root> <casper dir>
    local r="$1" c="$2" f=0 d t v
    d=$(ls -1 "$r"/opt/local-repo/linux-dtb-galaxybook3go_*.deb 2>/dev/null | head -1)
    [ -n "$d" ] || { echo "no linux-dtb-galaxybook3go deb in $r/opt/local-repo"; return 1; }
    t=$(mktemp -d); dpkg-deb -x "$d" "$t" || { echo "cannot unpack $d"; rm -rf "$t"; return 1; }
    for v in modem modem-audio-rtc; do
        cmp -s "$t/boot/dtbs/sc7280-samsung-galaxybook3go-$v.dtb" "$c/sc7280-samsung-galaxybook3go-$v.dtb" || { echo "$(basename "$d"): boot/dtbs/$v.dtb absent or differs from casper/"; f=1; }
        cmp -s "$r/boot/dtbs/sc7280-samsung-galaxybook3go-$v.dtb" "$c/sc7280-samsung-galaxybook3go-$v.dtb" || { echo "tree /boot/dtbs/$v.dtb absent or differs from casper/"; f=1; }
    done
    rm -rf "$t"; return $f
}
r11_real "27e install tree: dtb deb and /boot/dtbs carry modem + modem-audio-rtc, byte-identical to casper/" r11_dtbpkg "$T" "$M/casper"
mkdir -p "$R11X/c"; cp "$M"/casper/*.dtb "$R11X/c/" 2>/dev/null
fdtput -t s "$R11X/c/sc7280-samsung-galaxybook3go-modem-audio-rtc.dtb" / book3go,dtb-name stale 2>/dev/null
r11_fx "casper/ modem-audio-rtc.dtb newer than the packaged one" r11_dtbpkg "$T" "$R11X/c"

# ---------------------------------------------------------------- 27f. modem-audio-rtc = modem-audio minus no-alarm, own name
r11_mar() {   # <modem-audio.dtb> <modem-audio-rtc.dtb>
    local d
    d=$(diff <(dtc -I dtb -O dts "$1" 2>/dev/null) <(dtc -I dtb -O dts "$2" 2>/dev/null) | grep '^[<>]' | sed 's/^\([<>]\)[[:space:]]*/\1 /' | LC_ALL=C sort | tr '\n' '|')
    [ "$d" = '< book3go,dtb-name = "modem-audio";|< qcom,no-alarm;|> book3go,dtb-name = "modem-audio-rtc";|' ] || { echo "differs by: $d"; return 1; }
}
r11_real "27f modem-audio-rtc.dtb = modem-audio.dtb minus qcom,no-alarm, dtb-name modem-audio-rtc" r11_mar "$C-modem-audio.dtb" "$C-modem-audio-rtc.dtb"
r11_fx "modem-audio.dtb offered as modem-audio-rtc (alarm still off)" r11_mar "$C-modem-audio.dtb" "$C-modem-audio.dtb"
r11_fx "modem-rtc.dtb offered as modem-audio-rtc (no sound card)" r11_mar "$C-modem-audio.dtb" "$C-modem-rtc.dtb"

# ---------------------------------------------------------------- 27g. keyboard rule: input* AND event* (CHANGES.md 21, trial log T8)
# The laptop's first attempt matched only event*; libinput reads the parent
# inputN tags, so X still opened the keyboard as a tablet pad.
r11_kbd() {   # <rules file>
    local r="$1" f=0 body
    [ -f "$r" ] || { echo "no $r"; return 1; }
    [ "$(md5sum < "$r" | cut -c1-32)" = cf2c23ec32622f49320195263f7c3dcb ] || { echo "not the laptop's 61-book3go-keyboard.rules (cf2c23ec...)"; f=1; }
    body=$(grep -v '^\s*#' "$r")
    printf '%s\n' "$body" | grep 'ATTRS{id/vendor}=="0cf2"' | grep 'ATTRS{id/product}=="9028"' | grep -qF 'KERNEL=="input*|event*"' || { echo "rule does not match both input* and event* for 0cf2:9028"; f=1; }
    printf '%s\n' "$body" | grep -q 'ENV{ID_INPUT_TABLET}=""' && printf '%s\n' "$body" | grep -q 'ENV{ID_INPUT_TABLET_PAD}=""' || { echo "rule does not clear ID_INPUT_TABLET and ID_INPUT_TABLET_PAD"; f=1; }
    return $f
}
r11_real "27g live 61-book3go-keyboard.rules clears the tablet tags on input* and event*" r11_kbd "$S/etc/udev/rules.d/61-book3go-keyboard.rules"
r11_real "27g install tree 61-book3go-keyboard.rules, same"                            r11_kbd "$T/etc/udev/rules.d/61-book3go-keyboard.rules"
sed 's/KERNEL=="input\*|event\*"/KERNEL=="event*"/' "$T/etc/udev/rules.d/61-book3go-keyboard.rules" > "$R11X/fx-kbd-event.rules"
r11_fx "the laptop's first keyboard rule (event* only)" r11_kbd "$R11X/fx-kbd-event.rules"
r11_fx "an install tree without the keyboard rule" r11_kbd "$R11X/norsync/etc/udev/rules.d/61-book3go-keyboard.rules"

# ---------------------------------------------------------------- 27h. late-commands: default entry book3go-full, user groups (CHANGES.md 16, 18)
# Order is checked from the parsed YAML; the usermod line is RUN through sh
# with stub curtin/getent/usermod, so the quoting is what is tested.
r11_late() {   # <autoinstall.yaml>
    local y="$1" f=0 st="$R11X/stub" cmds i c
    [ -f "$y" ] || { echo "no $y"; return 1; }
    cmds=$(python3 -c 'import sys,yaml
lc = yaml.safe_load(open(sys.argv[1]))["autoinstall"].get("late-commands") or []
for c in lc: print(c if isinstance(c, str) else " ".join(c))' "$y" 2>&1) || { echo "late-commands unreadable: $cmds"; return 1; }
    i=$(printf '%s\n' "$cmds" | grep -n -x 'curtin in-target -- update-grub' | cut -d: -f1 | head -1)
    c=$(printf '%s\n' "$cmds" | grep -n -x 'curtin in-target -- grub-set-default book3go-chgled' | cut -d: -f1 | head -1)
    [ -n "$c" ] || { echo "no 'grub-set-default book3go-chgled' late-command"; f=1; }
    [ -n "$i" ] && [ -n "$c" ] && [ "$c" -gt "$i" ] || { echo "grub-set-default is not after update-grub (update-grub:$i set-default:$c)"; f=1; }
    c=$(printf '%s\n' "$cmds" | grep 'usermod' | head -1)
    [ -n "$c" ] || { echo "no usermod late-command"; return 1; }
    rm -rf "$st"; mkdir -p "$st"
    printf '#!/bin/sh\n[ "$1 $2" = "in-target --" ] || exit 9\nshift 2\nexec "$@"\n' > "$st/curtin"
    printf '#!/bin/sh\necho "sudo:x:27:alice,bob"\n' > "$st/getent"
    printf '#!/bin/sh\necho "$*" >> "%s/log"\n' "$st" > "$st/usermod"
    chmod +x "$st"/curtin "$st"/getent "$st"/usermod
    PATH="$st:$PATH" sh -c "$c" || { echo "usermod late-command exits non-zero under stubs"; f=1; }
    for u in alice bob; do
        grep -qx -- "-aG audio,video,render $u" "$st/log" 2>/dev/null || { echo "sudo member $u not added to audio,video,render"; f=1; }
    done
    return $f
}
r11_real "27h autoinstall: grub-set-default book3go-chgled (r111) after update-grub; sudo users get audio,video,render" r11_late "$AI"
python3 - "$AI" "$R11X/fx-late-order.yaml" <<'EOF' 2>/dev/null
import sys, yaml
d = yaml.safe_load(open(sys.argv[1])); lc = d["autoinstall"]["late-commands"]
lc.remove("curtin in-target -- grub-set-default book3go-chgled"); lc.insert(0, "curtin in-target -- grub-set-default book3go-chgled")
yaml.safe_dump(d, open(sys.argv[2], "w"))
EOF
r11_fx "grub-set-default before update-grub (entry not generated yet)" r11_late "$R11X/fx-late-order.yaml"
sed 's/audio,video,render/audio,video/' "$AI" > "$R11X/fx-late-norender.yaml"
r11_fx "usermod without render" r11_late "$R11X/fx-late-norender.yaml"
sed '/usermod/d' "$AI" > "$R11X/fx-late-nousermod.yaml"
r11_fx "no group late-command (the r110 install)" r11_late "$R11X/fx-late-nousermod.yaml"

# ---------------------------------------------------------------- 27i. installed-system packages (CHANGES.md 18, 32)
r11_pkgs() {   # <dpkg status file>
    local s="$1" f=0 p
    for p in htop net-tools btop locales xdg-utils pkexec xinput libnotify-bin; do
        awk -v p="$p" '/^Package: /{n=$2} /^Status: /{if(n==p && $0=="Status: install ok installed") hit=1} END{exit !hit}' "$s" 2>/dev/null \
            || { echo "$p not installed"; f=1; }
    done
    return $f
}
r11_real "27i install tree has htop net-tools btop locales xdg-utils pkexec xinput libnotify-bin" r11_pkgs "$T/var/lib/dpkg/status"
awk 'BEGIN{RS="";ORS="\n\n"} !/^Package: pkexec\n/' "$T/var/lib/dpkg/status" > "$R11X/fx-status-nopkexec"
r11_fx "a dpkg status without pkexec" r11_pkgs "$R11X/fx-status-nopkexec"

# ---------------------------------------------------------------- 27j. UTF-8 locales generated in the install tree (CHANGES.md 32)
r11_locales() {   # <root>
    local a="$1/usr/lib/locale/locale-archive" f=0 l list
    [ -f "$a" ] || { echo "no $a (only C.utf8: the laptop's Qt apps fell back to C)"; return 1; }
    list=$(localedef --list-archive "$a" 2>&1) || { echo "cannot list $a: $list"; return 1; }
    for l in en_US.utf8 ko_KR.utf8; do printf '%s\n' "$list" | grep -qx "$l" || { echo "$l not in locale-archive"; f=1; }; done
    for l in en_US ko_KR; do grep -qx "$l.UTF-8 UTF-8" "$1/etc/locale.gen" || { echo "$l.UTF-8 not enabled in locale.gen"; f=1; }; done
    return $f
}
r11_real "27j install tree locale-archive has en_US.utf8 and ko_KR.utf8" r11_locales "$T"
r11_fx "an install tree with no locale-archive (the r110 install)" r11_locales "$R11X/norsync"
mkdir -p "$R11X/loc/usr/lib/locale" "$R11X/loc/etc"
cp "$T/usr/lib/locale/locale-archive" "$R11X/loc/usr/lib/locale/" 2>/dev/null; cp "$T/etc/locale.gen" "$R11X/loc/etc/" 2>/dev/null
localedef --prefix="$R11X/loc" --delete-from-archive ko_KR.utf8 2>/dev/null
r11_fx "install tree locale-archive without ko_KR.utf8" r11_locales "$R11X/loc"

# ---------------------------------------------------------------- 27l. backlight writable by the video group, no pkexec (coordinator 2026-09-27)
r11_bl() {   # <rules file>
    local r="$1" f=0 body
    [ -f "$r" ] || { echo "no $r"; return 1; }
    [ "$(md5sum < "$r" | cut -c1-32)" = 4d3bd4905167994e2f20888d8180879b ] || { echo "not the laptop's 62-book3go-backlight.rules (4d3bd490...)"; f=1; }
    body=$(grep -v '^\s*#' "$r" | grep 'SUBSYSTEM=="backlight"')
    printf '%s\n' "$body" | grep -qF 'RUN+="/bin/chgrp video /sys/class/backlight/%k/brightness"' || { echo "brightness not chgrp'd to video"; f=1; }
    printf '%s\n' "$body" | grep -qF 'RUN+="/bin/chmod g+w /sys/class/backlight/%k/brightness"' || { echo "brightness not group-writable"; f=1; }
    return $f
}
r11_real "27l install tree 62-book3go-backlight.rules: video group may write brightness" r11_bl "$T/etc/udev/rules.d/62-book3go-backlight.rules"
sed 's/ RUN+="\/bin\/chmod g+w [^"]*"//; s/,$//' "$T/etc/udev/rules.d/62-book3go-backlight.rules" > "$R11X/fx-bl-nochmod.rules"
r11_fx "backlight rule without chmod g+w (group owns it but cannot write)" r11_bl "$R11X/fx-bl-nochmod.rules"
r11_fx "an install tree without the backlight rule" r11_bl "$R11X/norsync/etc/udev/rules.d/62-book3go-backlight.rules"

# ---------------------------------------------------------------- 27k. Fn+F5 touchpad toggle (CHANGES.md 33, user: "터치패드 건도 이미지에 반영할수있게해")
# r11_tpscript runs the script against a stub xinput that lists a disabled
# device as "∼ 7", as real xinput does. The laptop's failed attempt 2 read
# those ids raw, found nothing after one "off" and could not turn it back on.
r11_tpscript() {   # <script>
    local s="$1" st="$R11X/tpstub" f=0 out
    [ -x "$s" ] || { echo "$s missing or not executable"; return 1; }
    rm -rf "$st"; mkdir -p "$st"; echo 1 > "$st/7"; echo 1 > "$st/8"
    cat > "$st/xinput" <<XI
#!/bin/sh
D=$st
XI
    cat >> "$st/xinput" <<'XI'
nm() { case "$1" in 7) echo "hid-over-i2c 14E5:650E Touchpad";; 8) echo "hid-over-i2c 14E5:650E Mouse";; 3) echo "hid-over-i2c 0CF2:9028 Keyboard";; *) return 1;; esac; }
case "$1 ${2:-}" in
  "list ") exit 0;;
  "list --id-only") echo 3; for i in 7 8; do [ "$(cat $D/$i)" = 1 ] && echo "$i" || echo "∼ $i"; done;;
  "list --name-only") nm "$3";;
  "list-props "*) printf 'Device '"'"'%s'"'"':\n\tDevice Enabled (170):\t%s\n' "$(nm "$2")" "$(cat $D/$2)";;
  "enable "*) [ -f "$D/$2" ] && echo 1 > "$D/$2";;
  "disable "*) [ -f "$D/$2" ] && echo 0 > "$D/$2";;
  *) exit 1;;
esac
XI
    chmod +x "$st/xinput"
    out=$(PATH="$st:$PATH" DISPLAY=:9 sh "$s" off 2>&1) || { echo "off failed: $out"; f=1; }
    [ "$(cat "$st/7")$(cat "$st/8")" = 00 ] || { echo "off did not disable Touchpad and Mouse"; f=1; }
    out=$(PATH="$st:$PATH" DISPLAY=:9 sh "$s" 2>&1) || { echo "toggle after off failed: $out"; f=1; }
    [ "$(cat "$st/7")$(cat "$st/8")" = 11 ] || { echo "toggle after off did not re-enable (floating '∼ id' not parsed)"; f=1; }
    out=$(PATH="$st:$PATH" DISPLAY= sh "$s" 2>&1); [ $? = 2 ] || { echo "no DISPLAY should exit 2 and change nothing"; f=1; }
    return $f
}
r11_tp() {   # <root>
    local r="$1" f=0 q
    [ "$(md5sum "$r/etc/udev/hwdb.d/61-book3go-keyboard.hwdb" 2>/dev/null | cut -c1-32)" = 8862bf74c721dcf0bc803217a2f0c42b ] || { echo "61-book3go-keyboard.hwdb missing or not the laptop's (8862bf74...)"; f=1; }
    [ "$(md5sum "$r/usr/local/bin/book3go-touchpad-toggle" 2>/dev/null | cut -c1-32)" = 5eba71ca73090675be1a2e547944f3b7 ] || { echo "book3go-touchpad-toggle missing or not the laptop's (5eba71ca...)"; f=1; }
    # The hwdb cannot be compiled in the build chroot (qemu-user: systemd-hwdb
    # writes an EMPTY 105-byte /etc/udev/hwdb.bin that shadows the full one).
    # It is compiled natively at boot by systemd-hwdb-update.service, so check
    # that the tree leaves that service a reason to run and nothing to shadow.
    grep -v '^#' "$r/etc/udev/hwdb.d/61-book3go-keyboard.hwdb" 2>/dev/null | tr -d '\r' | grep -v '^$' | tr '\n' '|' \
        | grep -qx 'evdev:input:b0018v0CF2p9028\*| KEYBOARD_KEY_70073=f21|' || { echo "hwdb does not map 0cf2:9028 scancode 70073 to f21"; f=1; }
    [ -e "$r/etc/udev/hwdb.bin" ] && { echo "/etc/udev/hwdb.bin exists ($(stat -c %s "$r/etc/udev/hwdb.bin") bytes): a chroot-compiled db shadows /usr/lib/udev/hwdb.bin"; f=1; }
    [ -e "$r/etc/.updated" ] && { echo "/etc/.updated exists: systemd-hwdb-update.service would skip, 70073 stays F24"; f=1; }
    [ "$(stat -c %s "$r/usr/lib/udev/hwdb.bin" 2>/dev/null || echo 0)" -gt 1000000 ] || { echo "/usr/lib/udev/hwdb.bin missing or clobbered"; f=1; }
    grep -qx 'ConditionNeedsUpdate=/etc' "$r/usr/lib/systemd/system/systemd-hwdb-update.service" 2>/dev/null \
        && [ -e "$r/usr/lib/systemd/system/sysinit.target.wants/systemd-hwdb-update.service" ] || { echo "systemd-hwdb-update.service absent or not in sysinit"; f=1; }
    r11_tpscript "$r/usr/local/bin/book3go-touchpad-toggle" || f=1
    r11_retrig "$r" || f=1
    return $f
}
r11_retrig() {   # <root> -- book3go-kbd-retrigger.service closes the first-boot race
    local r="$1" u="$1/etc/systemd/system/book3go-kbd-retrigger.service" f=0 ex
    [ -f "$u" ] || { echo "no book3go-kbd-retrigger.service"; return 1; }
    [ "$(readlink "$r/etc/systemd/system/multi-user.target.wants/book3go-kbd-retrigger.service" 2>/dev/null)" = ../book3go-kbd-retrigger.service ] || { echo "retrigger unit not enabled (multi-user wants link)"; f=1; }
    grep '^After=' "$u" | grep -qw 'systemd-hwdb-update.service' || { echo "retrigger not After=systemd-hwdb-update.service"; f=1; }
    grep '^After=' "$u" | grep -qw 'systemd-udev-trigger.service' || { echo "retrigger not After=systemd-udev-trigger.service"; f=1; }
    grep '^Before=' "$u" | grep -qw 'display-manager.service' || { echo "retrigger not Before=display-manager.service"; f=1; }
    grep -qx 'ConditionPathExists=/etc/udev/hwdb.d/61-book3go-keyboard.hwdb' "$u" || { echo "retrigger lacks the hwdb ConditionPathExists"; f=1; }
    grep -qx 'WantedBy=multi-user.target' "$u" || { echo "retrigger not WantedBy=multi-user.target"; f=1; }
    ex=$(grep '^ExecStart=' "$u" | tr '\n' '|')
    [ "$ex" = 'ExecStart=/usr/local/sbin/book3go-kbd-retrigger|ExecStart=/usr/bin/udevadm settle|' ] \
        || { echo "retrigger ExecStart is not: helper, settle (r141): $ex"; f=1; }
    grep -q -- '--attr-match=[^ ]*/' "$u" && { echo "retrigger uses --attr-match with '/', rejected by udevadm 259"; f=1; }
    local h="$r/usr/local/sbin/book3go-kbd-retrigger"
    [ -x "$h" ] || { echo "no executable /usr/local/sbin/book3go-kbd-retrigger"; f=1; }
    grep -q -- '--parent-match=' "$h" 2>/dev/null && grep -qF '= 0cf2 ]' "$h" 2>/dev/null \
        || { echo "retrigger helper does not select vendor 0cf2 by --parent-match"; f=1; }
    grep -q -- '--attr-match' "$h" 2>/dev/null && { echo "retrigger helper uses --attr-match"; f=1; }
    [ -x "$r/usr/bin/udevadm" ] || { echo "no /usr/bin/udevadm"; f=1; }
    return $f
}
r11_real "27k live tree: F24->F21 hwdb compiled, touchpad toggle script" r11_tp "$S"
r11_real "27k install tree: same"                                       r11_tp "$T"
r11_fx "an install tree without the hwdb or the script" r11_tp "$R11X/norsync"
mkdir -p "$R11X/tph/usr/local/bin"; cp -a "$T/usr/local/bin/book3go-touchpad-toggle" "$R11X/tph/usr/local/bin/" 2>/dev/null
r11_fx "a tree with the script but no hwdb (Fn+F5 stays F24, nothing can bind it)" r11_tp "$R11X/tph"
mkdir -p "$R11X/tpq/etc/udev/hwdb.d" "$R11X/tpq/usr/local/bin" "$R11X/tpq/usr/lib/udev" "$R11X/tpq/usr/lib/systemd/system/sysinit.target.wants"
cp -a "$T/etc/udev/hwdb.d/61-book3go-keyboard.hwdb" "$R11X/tpq/etc/udev/hwdb.d/" 2>/dev/null
cp -a "$T/usr/local/bin/book3go-touchpad-toggle" "$R11X/tpq/usr/local/bin/" 2>/dev/null
cp -a "$T/usr/lib/udev/hwdb.bin" "$R11X/tpq/usr/lib/udev/" 2>/dev/null
cp -a "$T/usr/lib/systemd/system/systemd-hwdb-update.service" "$R11X/tpq/usr/lib/systemd/system/" 2>/dev/null
ln -s ../systemd-hwdb-update.service "$R11X/tpq/usr/lib/systemd/system/sysinit.target.wants/systemd-hwdb-update.service"
mkdir -p "$R11X/tpq/etc/systemd/system" "$R11X/tpq/usr/bin"
cp -a "$T/etc/systemd/system/book3go-kbd-retrigger.service" "$T/etc/systemd/system/multi-user.target.wants" "$R11X/tpq/etc/systemd/system/" 2>/dev/null
cp -a "$T/usr/bin/udevadm" "$R11X/tpq/usr/bin/" 2>/dev/null
mkdir -p "$R11X/tpq/usr/local/sbin"; cp -a "$T/usr/local/sbin/book3go-kbd-retrigger" "$R11X/tpq/usr/local/sbin/" 2>/dev/null
r11_real "27k fixture tree is a faithful copy (control)" r11_tp "$R11X/tpq"
head -c 105 /dev/zero > "$R11X/tpq/etc/udev/hwdb.bin"
r11_fx "a chroot-compiled 105-byte /etc/udev/hwdb.bin (qemu-user)" r11_tp "$R11X/tpq"
rm -f "$R11X/tpq/etc/udev/hwdb.bin"; : > "$R11X/tpq/etc/.updated"
r11_fx "an /etc/.updated stamp (hwdb never recompiled)" r11_tp "$R11X/tpq"
rm -f "$R11X/tpq/etc/.updated"
r11_real "27k fixture tree is clean again (control)" r11_tp "$R11X/tpq"
U="$R11X/tpq/etc/systemd/system/book3go-kbd-retrigger.service"; cp -a "$U" "$R11X/retrig.good"
sed -i 's/^After=.*/After=systemd-udev-trigger.service/' "$U"
r11_fx "retrigger ordered only after udev-trigger (can run before the hwdb compile)" r11_retrig "$R11X/tpq"
cp -a "$R11X/retrig.good" "$U"; sed -i 's|^ExecStart=/usr/local/sbin/book3go-kbd-retrigger$|ExecStart=/usr/bin/udevadm trigger --action=change --subsystem-match=input --attr-match=id/vendor=0cf2|' "$U"
r11_fx "r140 retrigger form (--attr-match=id/vendor, rejected by udevadm 259, unit failed every boot)" r11_retrig "$R11X/tpq"
rm -f "$U"
r11_fx "a tree without book3go-kbd-retrigger.service (first-boot race open)" r11_tp "$R11X/tpq"
cp -a "$R11X/retrig.good" "$U"; rm -f "$R11X/tpq/etc/systemd/system/multi-user.target.wants/book3go-kbd-retrigger.service"
r11_fx "retrigger unit present but not enabled" r11_retrig "$R11X/tpq"
sed "s/ | tr -cd '0-9\\\\n'//" "$T/usr/local/bin/book3go-touchpad-toggle" > "$R11X/fx-tp-attempt2"; chmod +x "$R11X/fx-tp-attempt2"
grep -q "tr -cd" "$R11X/fx-tp-attempt2" && bad "#27 27k fixture build: the tr filter was not removed"
r11_fx "failed attempt 2: xinput '∼ 7' ids read raw (cannot re-enable)" r11_tpscript "$R11X/fx-tp-attempt2"

# ---------------------------------------------------------------- 27m. I21 modem RF files, I22 tqftpserv drop-in, I23 venus names, I25 KST
# docs/INSTALLED-TO-IMAGE.md rows I21/I22/I23/I25; fix_rootfs.sh 9k2b/9k2c/9k3/9k3b.
r11_modemrf() {   # <root>
    local fw="$1/lib/firmware/qcom/sc7280/samsung/galaxybook3go" f=0 n
    [ "$(md5sum < "$fw/modem_pr/so/544_3_0.mbn" 2>/dev/null | cut -c1-32)" = cc17c568ca11033ab3d1bfb8f13ad816 ] || { echo "modem_pr/so/544_3_0.mbn missing or not cc17c568..."; f=1; }
    [ "$(md5sum < "$fw/qdsp6m.qdb" 2>/dev/null | cut -c1-32)" = 147ee24f7efcb35286a472e0bca5dac3 ] || { echo "qdsp6m.qdb missing or not 147ee24f..."; f=1; }
    n=$(find "$fw/modem_pr" -type f 2>/dev/null | wc -l)
    [ "$n" = 151 ] || { echo "modem_pr has $n files, the staged manifest lists 151"; f=1; }
    [ -e "$fw/modem_pr/MANIFEST.md5" ] && { echo "MANIFEST.md5 shipped to the target"; f=1; }
    return $f
}
r11_real "27m live tree: modem RF files (544_3_0.mbn cc17c568, qdsp6m.qdb 147ee24f, 151 files)" r11_modemrf "$S"
r11_real "27m install tree: same"                                                              r11_modemrf "$T"
FWP=lib/firmware/qcom/sc7280/samsung/galaxybook3go
mkdir -p "$R11X/rf/$FWP"; cp -a "$T/$FWP/modem_pr" "$T/$FWP/qdsp6m.qdb" "$R11X/rf/$FWP/" 2>/dev/null
r11_real "27m fixture tree is a faithful copy (control)" r11_modemrf "$R11X/rf"
printf 'x' >> "$R11X/rf/$FWP/modem_pr/so/544_3_0.mbn"
r11_fx "a changed modem_pr/so/544_3_0.mbn" r11_modemrf "$R11X/rf"
cp -a "$T/$FWP/modem_pr/so/544_3_0.mbn" "$R11X/rf/$FWP/modem_pr/so/"; rm -f "$R11X/rf/$FWP/qdsp6m.qdb"
r11_fx "a tree without qdsp6m.qdb" r11_modemrf "$R11X/rf"
cp -a "$T/$FWP/qdsp6m.qdb" "$R11X/rf/$FWP/"; : > "$R11X/rf/$FWP/modem_pr/MANIFEST.md5"
r11_fx "MANIFEST.md5 shipped to the target" r11_modemrf "$R11X/rf"
r11_fx "a tree without modem RF files (the r110 image)" r11_modemrf "$R11X/norsync"

r11_linebuf() {   # <root>
    local d="$1/etc/systemd/system/tqftpserv.service.d/linebuf.conf" f=0
    [ "$(md5sum < "$d" 2>/dev/null | cut -c1-32)" = 5373ed85f1ae061643217ec16f60389e ] || { echo "linebuf.conf missing or not the laptop's (5373ed85...)"; f=1; }
    [ -x "$1/usr/bin/stdbuf" ] || { echo "no executable /usr/bin/stdbuf: the drop-in would stop tqftpserv"; f=1; }
    [ -e "$1/usr/libexec/rust-coreutils/libstdbuf.so" ] || [ -e "$1/usr/libexec/coreutils/libstdbuf.so" ] || { echo "no libstdbuf.so: stdbuf -oL cannot preload it"; f=1; }
    [ -x "$1/usr/bin/tqftpserv" ] || { echo "no /usr/bin/tqftpserv"; f=1; }
    return $f
}
r11_real "27m live tree: tqftpserv line-buffered drop-in + stdbuf" r11_linebuf "$S"
r11_real "27m install tree: same"                                  r11_linebuf "$T"
mkdir -p "$R11X/lb/etc/systemd/system/tqftpserv.service.d" "$R11X/lb/usr/bin"
cp -aL "$T/usr/bin/tqftpserv" "$T/usr/bin/stdbuf" "$R11X/lb/usr/bin/" 2>/dev/null
mkdir -p "$R11X/lb/usr/libexec"; cp -a "$T/usr/libexec/rust-coreutils" "$T/usr/libexec/coreutils" "$R11X/lb/usr/libexec/" 2>/dev/null
cp -a "$T/etc/systemd/system/tqftpserv.service.d/linebuf.conf" "$R11X/lb/etc/systemd/system/tqftpserv.service.d/" 2>/dev/null
r11_real "27m fixture tree is a faithful copy (control)" r11_linebuf "$R11X/lb"
rm -f "$R11X/lb/usr/bin/stdbuf"
r11_fx "drop-in present but no /usr/bin/stdbuf" r11_linebuf "$R11X/lb"
cp -aL "$T/usr/bin/stdbuf" "$R11X/lb/usr/bin/"; mv "$R11X/lb/usr/libexec" "$R11X/lb.libexec"
r11_fx "stdbuf present but no libstdbuf.so (-oL silently does nothing)" r11_linebuf "$R11X/lb"
mv "$R11X/lb.libexec" "$R11X/lb/usr/libexec"; sed -i '/^ExecStart=$/d' "$R11X/lb/etc/systemd/system/tqftpserv.service.d/linebuf.conf"
r11_fx "drop-in without the ExecStart= reset (two ExecStart, unit refuses to load)" r11_linebuf "$R11X/lb"

r11_venus() {   # <root>
    local r="$1" f=0 v="$1/etc/udev/rules.d/70-book3go-v4l2.rules"
    [ "$(md5sum < "$v" 2>/dev/null | cut -c1-32)" = f0f016cd1ab189f6ab68dfc0a53ff7e3 ] || { echo "70-book3go-v4l2.rules is not the venus-inst.sh result (f0f016cd...)"; f=1; }
    [ "$(grep -E '^ATTR\{name\}==' "$v" 2>/dev/null | tr '\n' '|')" = 'ATTR{name}=="qcom-iris-decoder*", SYMLINK+="video-decoder"|ATTR{name}=="qcom-venus-decoder*", SYMLINK+="video-decoder"|ATTR{name}=="qcom-iris-encoder*", SYMLINK+="video-encoder"|ATTR{name}=="qcom-venus-encoder*", SYMLINK+="video-encoder"|' ] \
        || { echo "v4l2 name rules are not iris-dec, venus-dec, iris-enc, venus-enc"; f=1; }
    [ "$(md5sum < "$r/etc/modprobe.d/book3go-video.conf" 2>/dev/null | cut -c1-32)" = 2962ac4495447e0a7defc26728ef6774 ] || { echo "book3go-video.conf missing or not the laptop's (2962ac44...)"; f=1; }
    return $f
}
r11_real "27m live tree: venus v4l2 names + qcom_iris blacklist" r11_venus "$S"
r11_real "27m install tree: same"                                r11_venus "$T"
mkdir -p "$R11X/vn/etc/udev/rules.d" "$R11X/vn/etc/modprobe.d"
cp -a "$T/etc/udev/rules.d/70-book3go-v4l2.rules" "$R11X/vn/etc/udev/rules.d/" 2>/dev/null
cp -a "$T/etc/modprobe.d/book3go-video.conf" "$R11X/vn/etc/modprobe.d/" 2>/dev/null
r11_real "27m fixture tree is a faithful copy (control)" r11_venus "$R11X/vn"
sed -i '/qcom-venus-decoder/d' "$R11X/vn/etc/udev/rules.d/70-book3go-v4l2.rules"
r11_fx "v4l2 rules without the venus decoder line (r110, /dev/video-decoder never appears)" r11_venus "$R11X/vn"
cp -a "$T/etc/udev/rules.d/70-book3go-v4l2.rules" "$R11X/vn/etc/udev/rules.d/"; rm -f "$R11X/vn/etc/modprobe.d/book3go-video.conf"
r11_fx "no book3go-video.conf" r11_venus "$R11X/vn"

r11_tz() {   # <root>
    local f=0
    [ "$(readlink "$1/etc/localtime" 2>/dev/null)" = /usr/share/zoneinfo/Asia/Seoul ] || { echo "/etc/localtime -> $(readlink "$1/etc/localtime" 2>/dev/null), not Asia/Seoul"; f=1; }
    [ -s "$1/usr/share/zoneinfo/Asia/Seoul" ] || { echo "no zoneinfo/Asia/Seoul in the tree (dangling localtime)"; f=1; }
    [ "$(cat "$1/etc/timezone" 2>/dev/null)" = Asia/Seoul ] || { echo "/etc/timezone is not Asia/Seoul"; f=1; }
    return $f
}
r11_real "27m install tree: timezone Asia/Seoul" r11_tz "$T"
r11_fx "the live tree (UTC, as every install was before)" r11_tz "$S"
mkdir -p "$R11X/tz/etc" "$R11X/tz/usr/share/zoneinfo/Asia"; cp -a "$T/usr/share/zoneinfo/Asia/Seoul" "$R11X/tz/usr/share/zoneinfo/Asia/" 2>/dev/null
ln -s /usr/share/zoneinfo/Asia/Seoul "$R11X/tz/etc/localtime"; echo Asia/Seoul > "$R11X/tz/etc/timezone"
r11_real "27m fixture tree is a faithful copy (control)" r11_tz "$R11X/tz"
rm -f "$R11X/tz/usr/share/zoneinfo/Asia/Seoul"
r11_fx "localtime pointing at a zone file the tree does not have" r11_tz "$R11X/tz"
# ---------------------------------------------------------------- 27n. exFAT tools in both trees (r111 user request)
r11_exfat() {   # <dpkg status file>
    local s="$1" f=0 p
    for p in exfat-fuse exfatprogs; do
        awk -v p="$p" '/^Package: /{n=$2} /^Status: /{if(n==p && $0=="Status: install ok installed") hit=1} END{exit !hit}' "$s" 2>/dev/null             || { echo "$p not installed"; f=1; }
    done
    return $f
}
r11_real "27n live tree has exfat-fuse exfatprogs"    r11_exfat "$S/var/lib/dpkg/status"
r11_real "27n install tree has exfat-fuse exfatprogs" r11_exfat "$T/var/lib/dpkg/status"
awk 'BEGIN{RS="";ORS="\n\n"} !/^Package: exfat-fuse\n/' "$T/var/lib/dpkg/status" > "$R11X/fx-status-noexfat"
r11_fx "a dpkg status without exfat-fuse" r11_exfat "$R11X/fx-status-noexfat"
rm -rf "$R11X"

# r111 section 28 (installed laptop state; verify_r111.sh reads the mounted image)
. /root/port/verify_r111.sh
# r112 section 29 (graphical installer + carry-overs; verify_r112.sh reads the mounted image)
. /root/port/verify_r112.sh
# r113 section 30 (two-entry menu, installed efi=noruntime, live GUI-install fixes; verify_r113.sh reads the mounted image)
. /root/port/verify_r113.sh
# r114 section 31 (headphones UCM, junk, modem stop timeout, polkit/Hangul/pretree gaps; verify_r114.sh reads the mounted image)
. /root/port/verify_r114.sh
# r115 section 32 (WireGuard; verify_r115.sh reads the mounted image)
. /root/port/verify_r115.sh
# r116 section 33 (full-tunnel WireGuard: policy routing + nf_tables + nftables; verify_r116.sh reads the mounted image)
. /root/port/verify_r116.sh
# r117 section 34 (ESP 512 MiB FAT32 at 4K sectors, GUI live session, real-install gate evidence)
. /root/port/verify_r117.sh

rm -rf "$R9X"

rm -rf "$R8X"

rm -rf "$R6X"

echo
echo "================ $FAILS FAILURE(S) ================"
exit $FAILS
