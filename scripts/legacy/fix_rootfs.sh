#!/bin/bash
# Userspace fixes from the first successful collect.sh run.
#
# Each change below is tied to a specific line of evidence from that run, and
# each one is recorded next to the change so a later reader can tell whether it
# is still needed.
set -euo pipefail

# Which pair of trees to fix. Defaults to the 24.04 pair; pass the 26.04 ones
# as arguments once they exist:
#   bash fix_rootfs.sh /root/rootfs26 /root/install-rootfs26
LIVE="${1:-${LIVE:-/root/rootfs}}"
INST="${2:-${INST:-/root/install-rootfs}}"
# Where this repo is checked out inside the container; section 8a2 copies a
# helper script from it.
PORT="${PORT:-/root/port}"
echo "live=$LIVE  install=$INST  port=$PORT"

echo "== 1. rmtfs: go back to partition mode =="
# The stock unit already does the right thing:
#     ExecStart=/usr/bin/rmtfs -r -P -s
# We had overridden it to file mode (-o /var/lib/rmtfs) with zero-filled
# placeholder EFS files, because we did not know whether the real partitions
# existed on this machine. They do:
#     14-modem-efs.txt: modemst1 -> ../../sdf2
#                       modemst2 -> ../../sdf3
#                       fsg      -> ../../sdf4
#                       fsc      -> ../../sdf5
# Placeholder EFS means the modem has no calibration or subscriber state, so
# the override has to go.
for R in "$LIVE" "$INST"; do
    rm -f "$R/etc/systemd/system/rmtfs.service.d/override.conf"
    rmdir "$R/etc/systemd/system/rmtfs.service.d" 2>/dev/null || true
    grep -H ExecStart "$R/usr/lib/systemd/system/rmtfs.service"
done

echo
echo "== 2. pd-mapper: mask the userspace daemon =="
# 33-rproc-services.txt:
#     pd-mapper.service: Start request repeated too quickly.
#     Failed to start pd-mapper.service - Qualcomm PD mapper service.
# It restarted five times and gave up. It is also redundant: this kernel has
# the in-kernel protection-domain mapper, and that one worked --
# 32-dmesg-remoteproc.txt:
#     probe of qcom_common.pd-mapper.0 with driver qcom_pd_mapper... returned 0
# Two mappers racing to register the same QMI services is what produced
#     failed to announce new service
# so mask the userspace one rather than trying to make it retry.
for R in "$LIVE" "$INST"; do
    ln -sf /dev/null "$R/etc/systemd/system/pd-mapper.service"
done

echo
echo "== 3. casper-md5check: mask it =="
# 05-failed-units.txt:
#     casper-md5check.service loaded failed failed casper-md5check Verify Live ISO checksums
# It verifies md5sum.txt, which a real Ubuntu ISO ships and our raw image does
# not. The failure is cosmetic but it is noise on a screen we read through a
# phone camera, and noise costs us more than the check is worth.
ln -sf /dev/null "$LIVE/etc/systemd/system/casper-md5check.service"

echo
echo "== 4. cloud-init seed: verify, do not rewrite =="
# This used to write the seed user-data itself. So did install_cloudinit.sh, and
# so did stage 3 -- three writers for one file, and this one ran LAST, so it won
# silently. The note below was also wrong about the cause: the abort after
# extract_autoinstall was a control byte in /autoinstall.yaml (see README 3.63.1),
# not this file.
#
# It still matters that the document parses. A bare '#cloud-config' loads as
# None and cloud-init logs "Failed at merging in cloud config part from
# part-001: empty cloud config" every boot. install_cloudinit.sh writes
# '#cloud-config' + '{}'. Check that is what arrived.
U="$LIVE/var/lib/cloud/seed/nocloud-net/user-data"
if [ ! -s "$U" ]; then
    echo "FAIL seed user-data is missing or empty: $U" >&2; exit 1
fi
python3 - "$U" <<'PYEOF_SEED'
import sys, yaml
p = sys.argv[1]
raw = open(p, 'rb').read()
if not raw.startswith(b'#cloud-config'):
    sys.exit('FAIL %s lacks the #cloud-config header' % p)
if yaml.safe_load(raw.decode('utf-8')) is None:
    sys.exit('FAIL %s parses to None; cloud-init will log "empty cloud config"' % p)
print('OK   seed user-data parses to a mapping')
PYEOF_SEED

echo
echo "== verify =="
# Every check here is allowed to fail: the rmtfs drop-in directory is SUPPOSED
# to be gone by now, and under `set -euo pipefail` a failing `ls` at the head
# of a pipeline kills the script -- which is exactly what happened, silently
# skipping sections 5 through 9. Third time this trap has cost us a run; see
# README 3.53.1 and 3.54.5.
for R in "$LIVE" "$INST"; do
    echo "-- $R"
    { ls -l "$R/etc/systemd/system/pd-mapper.service" 2>&1 || true; } | sed 's/^/   /'
    { ls -ld "$R/etc/systemd/system/rmtfs.service.d" 2>&1 || true; } | sed 's/^/   /'
done
ls -l "$LIVE/etc/systemd/system/casper-md5check.service" || true

echo
echo "== 5. let NetworkManager manage ethernet =="
# 40-net-links.txt showed the USB ethernet adapter registered a netdev with a
# valid MAC and then sat at <BROADCAST,MULTICAST> ... state DOWN, and
# 42-nmcli.txt called it `unmanaged`. The cause is Ubuntu's stock
#     /usr/lib/NetworkManager/conf.d/10-globally-managed-devices.conf
#     unmanaged-devices=*,except:type:wifi,except:type:gsm,except:type:cdma
# which hands ethernet to netplan/networkd instead -- except /etc/netplan is
# empty in this rootfs, so nothing managed it at all. Let NM take everything.
for R in "$LIVE" "$INST"; do
    mkdir -p "$R/etc/NetworkManager/conf.d"
    cat > "$R/etc/NetworkManager/conf.d/99-book3go-manage-all.conf" <<'EOF'
# The live image has no netplan configuration, so NetworkManager has to manage
# wired devices too, not just wifi/gsm/cdma.
[keyfile]
unmanaged-devices=none
EOF
done
grep -H . "$LIVE/etc/NetworkManager/conf.d/99-book3go-manage-all.conf" | tail -2

echo
echo "== 6. Realtek USB ethernet firmware =="
# 03-dmesg: r8152 ...: Direct firmware load for rtl_nic/rtl8153a-4.fw failed
# with error -2. The adapter works without the patch blob, so this is not why
# the link was down, but it is a one-file fix and the dock is how this machine
# gets wired networking. Pull just rtl_nic/ out of linux-firmware rather than
# installing the whole ~400 MB package -- /cdrom is already 89% full.
CHPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
TMPD=$(mktemp -d)
# `linux-firmware` itself is now an empty metapackage (1.8 kB); the files live
# in per-vendor splits. rtl_nic/ is in linux-firmware-realtek.
if chroot "$LIVE" env PATH=$CHPATH sh -c "cd /tmp && apt-get download linux-firmware-realtek" >/dev/null 2>&1; then
    DEB=$(ls "$LIVE"/tmp/linux-firmware-realtek_*.deb 2>/dev/null | head -1)
    if [ -n "$DEB" ] && [ "$(stat -c %s "$DEB")" -gt 100000 ]; then
        dpkg-deb -x "$DEB" "$TMPD"
        for R in "$LIVE" "$INST"; do
            mkdir -p "$R/lib/firmware/rtl_nic"
            # The package has moved between /lib/firmware and /usr/lib/firmware
            # across releases, so find the files instead of assuming a path.
            find "$TMPD" -path '*rtl_nic/rtl8153*' -type f                  -exec cp -n {} "$R/lib/firmware/rtl_nic/" \; 2>/dev/null || true
            # Ubuntu ships these zstd-compressed. This kernel does not have
            # CONFIG_FW_LOADER_COMPRESS_ZSTD, so request_firmware() only ever
            # looks for the plain name -- same reason build_fw_pkg.sh expands
            # the Qualcomm blobs. Decompress and drop the .zst.
            for z in "$R"/lib/firmware/rtl_nic/*.zst; do
                [ -e "$z" ] || continue
                zstd -d -f -q "$z" -o "${z%.zst}" && rm -f "$z"
            done
            chmod 644 "$R"/lib/firmware/rtl_nic/*.fw 2>/dev/null || true
        done
        ls -la "$LIVE/lib/firmware/rtl_nic/" 2>&1 | head -6
    else
        echo "linux-firmware deb is a stub ($DEB); skipping rtl_nic"
    fi
    rm -f "$LIVE"/tmp/linux-firmware-realtek_*.deb
else
    echo "could not download linux-firmware-realtek; skipping rtl_nic"
fi
rm -rf "$TMPD"

echo
echo "== 6b. decompress every .zst firmware in the tree =="
# 26.04's linux-firmware packages ship their payloads zstd-compressed, and this
# kernel cannot read them: CONFIG_FW_LOADER_COMPRESS is not set, so
# request_firmware() only ever looks for the plain name. On 24.04 we only hit
# this for the files we fetched by hand, so the decompression lived in the
# download path. That is not enough any more -- the packages now install .zst
# directly, e.g.
#     /lib/firmware/rtl_nic/rtl8153a-4.fw.zst
# and nothing would have expanded it. Sweep the whole tree instead of guessing
# which packages compress.
for R in "$LIVE" "$INST"; do
    n=0
    while IFS= read -r z; do
        [ -n "$z" ] || continue
        # Never overwrite a file we already put there. Our Samsung-signed
        # qca/msnv11.* would otherwise be clobbered by Ubuntu's generic
        # msnv11.*.zst expanding onto the same name.
        if [ -e "${z%.zst}" ]; then rm -f "$z"; continue; fi
        if zstd -d -f -q "$z" -o "${z%.zst}" 2>/dev/null; then
            rm -f "$z"; n=$((n+1))
        fi
    done <<EOF
$(find "$R/lib/firmware" "$R/usr/lib/firmware" -name '*.zst' -type f 2>/dev/null)
EOF
    echo "-- $R: expanded $n firmware files"
    ls -la "$R/lib/firmware/rtl_nic/" 2>/dev/null | head -4
done

echo
echo "== 6c. re-point the symlinks section 6b just broke =="
# Section 6b passes -type f to find, so it expands REGULAR .zst files and skips
# .zst SYMLINKS -- while deleting the targets those symlinks point at. Result:
# 94 firmware names left pointing at files that no longer exist, and with
# CONFIG_FW_LOADER_COMPRESS unset there is no fallback. The 24.04 pipeline had
# this repair in build_fw_pkg.sh; it was never carried over here.
#
# This was twice misdiagnosed as an upstream Ubuntu packaging artifact. It is
# not: the 24.04 tree has qca/hpnv21.bin as a real 6602-byte file. Nothing broke
# in practice only because WCN6750 Bluetooth uses the "Moselle" ms* regular
# files rather than the "Hastings" hp* links.
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    f=0; g=0
    while IFS= read -r link; do
        [ -n "$link" ] || continue
        case "$link" in *.zst) ;; *) continue ;; esac
        tgt=$(readlink "$link")
        case "$tgt" in *.zst) newtgt="${tgt%.zst}" ;; *) newtgt="$tgt" ;; esac
        newlink="${link%.zst}"
        dir=$(dirname "$link")
        case "$newtgt" in /*) probe="$newtgt" ;; *) probe="$dir/$newtgt" ;; esac
        if [ -e "$probe" ]; then
            ln -sfn "$newtgt" "$newlink"; rm -f "$link"; f=$((f+1))
        else
            # A link with no target even after decompression is worse than
            # absent: it makes the firmware look present to a human reading ls.
            rm -f "$link"; g=$((g+1))
        fi
    done <<EOF
$(find "$R/lib/firmware" "$R/usr/lib/firmware" -xtype l 2>/dev/null)
EOF
    echo "-- $R: re-pointed $f, removed $g dead"
    # Verify the artifact, not the loop counter.
    d=$(find "$R/lib/firmware" "$R/usr/lib/firmware" -xtype l 2>/dev/null | wc -l)
    if [ "$d" -ne 0 ]; then echo "FAIL $R still has $d dangling firmware symlinks"; exit 1; fi
    echo "OK   $R has no dangling firmware symlinks"
done

echo
echo "== 7. tidy firmware permissions =="
# Everything we copied off the Windows driver store came across as 755 from an
# NTFS mount. Harmless for firmware loading, but it makes the rootfs differ
# from a distro-built one for no reason.
for R in "$LIVE" "$INST"; do
    find "$R/lib/firmware/qcom/sc7280/samsung" "$R/lib/firmware/qca" \
         -type f -exec chmod 644 {} + 2>/dev/null || true
done
echo "done"

echo
echo "== 8. give the machine a plausible clock =="
# Round 82 corrected the old diagnosis here: rtc-efi's -ENODEV is the firmware
# refusing GetTime after ExitBootServices (efi=novamap was never the cause and
# is gone). The PMIC RTC (rtc-pm8xxx, qcom,uefi-rtc-info) only probes once the
# TZ uefisecapp efivars backend is registered (9s below). Until that is proven
# on hardware, systemd notices and fabricates a time:
#     systemd[1]: System time before build time, advancing clock.
# which lands the live session in April 2024 -- two and a half years in the
# past. Every TLS handshake then fails with "certificate is not yet valid",
# and subiquity goes quiet immediately after extract_autoinstall, which is
# exactly where it makes its first network calls. That is a hypothesis, not a
# proven cause, but a clock this wrong is indefensible on its own terms.
for R in "$LIVE" "$INST"; do
    # The build stamp is generated here, at image build time, so it tracks
    # rebuilds instead of drifting. The previous version hard-coded a date AND
    # compared only the year:
    #     test "$(date +%Y)" -lt 2026 && date -s "2026-09-20 00:00:00"
    # By the time this unit runs, systemd has already jumped the clock to its
    # own built-in epoch -- the systemd build date, 2026-07-27 on the shipped
    # image -- so the year is already 2026, the test is false, and `|| true`
    # reports success having done nothing. That is why the installed system ran
    # 55 days in the past and apt would have rejected every Release file as
    # "not valid yet". Compare epoch seconds, not years.
    date -u +%s > "$R/usr/lib/book3go-clock-epoch"
    cat > "$R/etc/systemd/system/book3go-clock.service" <<'EOF'
[Unit]
Description=Advance the clock past the image build date (safety net; the PMIC RTC + RTCInfo normally sets it)
DefaultDependencies=no
Before=cloud-init-local.service systemd-tmpfiles-setup.service sysinit.target
Before=systemd-journald.service
Conflicts=shutdown.target

[Service]
Type=oneshot
RemainAfterExit=yes
# Only ever moves the clock forward, so a working RTC or NTP later on is never
# overridden. The reference is the image build time, not a literal.
ExecStart=/bin/sh -c 'e=$(cat /usr/lib/book3go-clock-epoch 2>/dev/null || echo 0); n=$(date -u +%%s); [ "$n" -lt "$e" ] && date -u -s "@$e" || true'

[Install]
WantedBy=sysinit.target
EOF
    mkdir -p "$R/etc/systemd/system/sysinit.target.wants"
    ln -sf ../book3go-clock.service         "$R/etc/systemd/system/sysinit.target.wants/book3go-clock.service"
done
ls -l "$LIVE/etc/systemd/system/sysinit.target.wants/book3go-clock.service"

echo
echo "== 8a0. Adreno firmware the 26.04 tree is missing =="
# a660_sqe.fw and a660_gmu.bin exist in the 24.04 tree but NOT in 26.04.
# adreno_request_fw() looks for qcom/<name> then <name>, both direct, and
# without these two files the GPU cannot start at all -- the zap shader we DO
# have (qcdxkmsuc7280.mbn) is only the third of three pieces.
# Staged now so the GPU experiment is a device-tree change and nothing else.
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    for f in a660_sqe.fw a660_gmu.bin; do
        [ -e "$R/usr/lib/firmware/qcom/$f" ] && continue
        # Look in our own saved copy FIRST. These two files used to be
        # harvested out of the 24.04 rootfs, which meant keeping 4.4 GB of
        # obsolete trees alive to serve 98 KB. They are now kept under
        # port/firmware-a660/ (and mirrored into the host project), so the
        # 24.04 trees can be deleted without breaking this section. The old
        # paths stay in the list as a fallback for a container that still has
        # them.
        for SRC in /root/port/firmware-a660 /root/rootfs/usr/lib/firmware/qcom /root/install-rootfs/usr/lib/firmware/qcom; do
            if [ -e "$SRC/$f" ]; then
                install -D -m 0644 "$SRC/$f" "$R/usr/lib/firmware/qcom/$f"
                break
            fi
        done
    done
done
ls -l "$LIVE/usr/lib/firmware/qcom/a660_sqe.fw" "$LIVE/usr/lib/firmware/qcom/a660_gmu.bin" 2>&1 | sed 's/^/   /'

echo
echo "== 8a0b2. diagnostic tools the checklists actually ask for =="
# I handed over a post-boot checklist telling the user to run evtest and lsusb.
# Neither was in the image. Both commands failed with "command not found" and
# two of the five things this round set out to measure -- the lid switch and
# whether the second USB controller enumerates -- went unmeasured because of it.
#
# A diagnostic image has to carry its own diagnostics. Writing a checklist is
# not enough; the tools it names have to be asserted into the tree, which is
# what section 12 now does.
#
# Fetched from resolute (26.04), NOT noble: the rootfs is glibc 2.43 and
# mixing a 24.04 libv4l into it invites an ABI problem for no reason. Every
# DT_NEEDED of evtest, lsusb and v4l2-ctl was checked against this tree before
# these were chosen.
#
# dpkg -x rather than dpkg -i: no maintainer scripts to run in a foreign-arch
# tree, no dependency resolution needed (all deps verified present), and the
# same extraction approach the firmware sections already use.
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    n=0
    for f in "$PORT"/extra-debs/*.deb; do
        [ -e "$f" ] || continue
        dpkg -x "$f" "$R" && n=$((n+1))
    done
    echo "-- $R: extracted $n diagnostic package(s)"
    for b in evtest lsusb v4l2-ctl usb-devices; do
        if [ -x "$R/usr/bin/$b" ]; then
            echo "   OK      $b"
        else
            echo "   MISSING $b"
        fi
    done
done

echo
echo "== 8a0c. ath11k regulatory database =="
# regdb.bin was pulled off this machine's own Windows driver store. ath11k
# loads it from ath11k/WCN6750/hw1.0/regdb.bin over the same QMI_WLFW download
# path the Windows driver uses (wlfw_get_regdb / "try Load regdb file"), so it
# is the same artifact in the same place, not an approximation.
#
# Why it matters here specifically: this machine's WLAN driver does NOT store a
# country. CountryName is empty and the Windows driver holds a QMI NAS client
# that asks the MODEM for its MCC and sets the regdomain from that. On Linux,
# with no modem running, there is nothing to ask -- so the regulatory database
# and the BDF default are all ath11k has to go on. Shipping regdb gives it the
# full country table instead of whatever the board file alone implies.
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    if [ -f "$PORT/regdb.bin" ]; then
        install -D -m 0644 "$PORT/regdb.bin" \
            "$R/usr/lib/firmware/ath11k/WCN6750/hw1.0/regdb.bin"
        echo "-- $R: regdb.bin $(stat -c%s "$R/usr/lib/firmware/ath11k/WCN6750/hw1.0/regdb.bin") bytes"
    else
        echo "-- $PORT/regdb.bin absent; skipping"
    fi
done

echo
echo "== 8a0d. drop the modem image this board does not use =="
# qcmpss7280_gps.mbn is 58 MB and is the WRONG VARIANT for this machine.
#
# It is not an add-on GPS firmware -- it is an alternate MPSS image. The
# Windows driver package maps subsystem IDs to one image or the other:
#   qcsubsys_ext_mpss7280.inf
#     CQDS7280, CQSS7280, IDPS7280, IDP07280 -> SUBSYS_Device_AMSS_MSM_Ext
#                                               -> qcmpss7280.mbn
#     IDAG7280, CRAG7280                     -> the _gps image
# This machine's ACPI subsystem ID is SUBSYS_CQDS7280, so the full image is
# the one it wants; the live registry confirms it by pointing AMSS\ImagePath
# straight at qcmpss7280.mbn.
#
# Carrying both wasted 58 MB per tree and, worse, left a plausible-looking
# wrong file for a future firmware-name to point at.
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    f="$R/usr/lib/firmware/qcom/sc7280/samsung/galaxybook3go/qcmpss7280_gps.mbn"
    if [ -e "$f" ]; then
        echo "-- $R: removing qcmpss7280_gps.mbn ($(stat -c%s "$f") bytes, wrong variant)"
        rm -f "$f"
    fi
done

echo
echo "== 8a0b. blind-boot collector =="
# The display step unbinds simpledrm before it has proved it can light the
# panel, so a failure there leaves a machine with no console and no serial. A
# blind boot currently costs a whole session and yields nothing.
#
# This unit turns that into a 90-second self-documenting cycle: wait for
# userspace, run the collector, sync, reboot. GRUB has default=0 timeout=20,
# so the reboot lands back on the known-good entry unattended.
#
# Gated on a kernel command line token, so it does NOTHING on entry 0 and only
# arms itself on the experimental menu entries that ask for it.
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    cat > "$R/etc/systemd/system/book3go-blind.service" <<'EOF'
[Unit]
Description=Blind-boot collector: capture logs then reboot, for experiments with no console
After=multi-user.target
After=book3go-efi-bootlog.service book3go-arm-bootnext.service
ConditionKernelCommandLine=book3go.blind

[Service]
Type=oneshot
# Long enough for deferred probes and the installer to settle, short enough
# that a failed experiment is a coffee break rather than an evening.
# The default TimeoutStartSec is 90s and it covers the WHOLE start job --
# ExecStartPre included. With a 60s sleep that left collect.sh about 30s to
# write ~60 files to a FAT stick, and on timeout systemd skips ExecStartPost
# (the sync) while still running ExecStopPost (the reboot). The unit written to
# preserve evidence was destroying it. 600s is longer than any observed run.
# r108: entries 8 and 9 (book3go.modemwatch=long) watch the modem for 20 min
# inside section 54 (budget 1800 s), plus the rest of collect.sh. 2700 s.
TimeoutStartSec=2700
ExecStartPre=/bin/sleep 60
ExecStart=/bin/bash /cdrom/collect.sh
ExecStartPost=/bin/sync
# r92 left the results stick dirty on three reboots out of five:
#     FAT-fs (sdg1): Volume was not properly unmounted.
# sync is not unmount. Flush, remount the results stick read-only, confirm it
# is read-only, and only then reboot -- otherwise FAT is left dirty.
ExecStopPost=/usr/local/sbin/book3go-safe-reboot

[Install]
WantedBy=multi-user.target
EOF
    mkdir -p "$R/etc/systemd/system/multi-user.target.wants"
    ln -sf ../book3go-blind.service "$R/etc/systemd/system/multi-user.target.wants/book3go-blind.service"
done
ls -l "$LIVE/etc/systemd/system/multi-user.target.wants/book3go-blind.service"

echo
echo "== 8a1. make the Qualcomm firmware LUNs read-only =="
# subiquity lists sdb..sdf -- XBL, DDR training, TZ/HYP/AOP/DEVCFG, modem EFS --
# as ordinary installable disks, all reporting the same serial 2SAMSUNG, with
# lsblk RO=0 on every one. One wrong Enter in the manual partitioner and the
# machine stops POSTing, or the IMEI is gone. Nothing prevented that until now.
#
# Runs BEFORE subiquity-server so probert never sees them writable. Keys on
# partition LABELS, not device letters: enumeration on this machine is not
# alphabetical (one boot came up sda, sdd, sde, sdb, sdf, sdc).
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    install -D -m 0755 "$PORT/book3go-protect-luns" "$R/usr/local/sbin/book3go-protect-luns"
    cat > "$R/etc/systemd/system/book3go-protect-luns.service" <<'EOF'
[Unit]
Description=Write-protect the Qualcomm firmware LUNs before the installer sees them
# DefaultDependencies=no was a mistake and it is deliberately absent now.
# Combined with Before=multi-user.target it strips the standard ordering
# (After=sysinit.target, After=basic.target) while still demanding that
# multi-user wait for this unit -- which is how you build an ordering cycle.
# systemd breaks a cycle by deleting one job, and the job it deletes is not
# ours to choose. The live session hung at "waiting for cloud-init..." on the
# first image that carried this unit.
#
# systemd-udev-settle.service is gone too: it is deprecated in 26.04 and
# waiting on it buys nothing here. The block devices this unit protects are
# UFS LUNs that exist long before the installer starts; ordering after
# local-fs.target is enough, and being Before=subiquity-server.service is the
# only ordering that actually matters.
After=local-fs.target
Before=subiquity-server.service

[Service]
Type=oneshot
RemainAfterExit=yes
# udev must have processed the UFS LUNs' partitions before blkid can read a
# PARTLABEL. local-fs.target does not guarantee that. If blkid comes back empty
# the script classifies the disk as "carries no firmware label" and leaves it
# WRITABLE -- the race fails toward danger, not safety.
#
# The only run we ever observed succeeding had systemd-udev-settle pulled in;
# that was removed as deprecated, and the shipped unit had never run at all.
# settle is deprecated as a *dependency target*, but calling udevadm settle
# directly in ExecStartPre is still the supported way to wait.
ExecStartPre=-/bin/udevadm settle --timeout=30
ExecStart=/usr/local/sbin/book3go-protect-luns

[Install]
WantedBy=multi-user.target
EOF
    mkdir -p "$R/etc/systemd/system/multi-user.target.wants"
    ln -sf ../book3go-protect-luns.service "$R/etc/systemd/system/multi-user.target.wants/book3go-protect-luns.service"
done
sh -n "$LIVE/usr/local/sbin/book3go-protect-luns" && echo "   book3go-protect-luns: syntax OK"
ls -l "$LIVE/etc/systemd/system/multi-user.target.wants/book3go-protect-luns.service"

echo
echo "== 8a3. stop two units restart-looping =="
# rmtfs: "Failed to get rprocfd" five times then rate-limited. It needs an MPSS
# remoteproc and there is none -- every remoteproc node is disabled. Masking it
# is honest: the service cannot work until that changes, and the loop only adds
# noise to every log we collect. Unmask it in the same change that enables the
# remoteprocs.
# multipathd: "DM multipath kernel driver not loaded". dm_multipath is not in
# this kernel and there is no multipath hardware. modprobe@dm_multipath reports
# success anyway, which is why it retries.
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    ln -sf /dev/null "$R/etc/systemd/system/rmtfs.service"
    ln -sf /dev/null "$R/etc/systemd/system/multipathd.service"
done
ls -l "$LIVE/etc/systemd/system/rmtfs.service" "$LIVE/etc/systemd/system/multipathd.service"

echo
echo "== 8a3b. r110 T-I1: purge multipath-tools (keep kpartx) from both trees =="
# r109 install attempt (evidence/r109-install/var/log/installer/curtin-install.log
# :120-162): curtin clear-holders ran `multipath -r`, exit 1 "DM multipath
# kernel driver not loaded", block-meta exit 3, subiquity "Server in ERROR
# state". curtin's multipath_assert_supported() only checks that the
# binaries `multipath` and `multipathd` are on PATH; this kernel has no
# CONFIG_DM_MULTIPATH and the machine has no multipath hardware. Without the
# binaries multipath_supported() is False and clear-holders skips multipath.
# kpartx is a separate package and stays. The multipathd mask above stays too
# (a mask of a unit that no longer exists is harmless). Idempotent: a tree
# without the package is left alone.
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    if chroot "$R" env PATH=$CHPATH dpkg -s multipath-tools >/dev/null 2>&1; then
        chroot "$R" env PATH=$CHPATH DEBIAN_FRONTEND=noninteractive dpkg --purge multipath-tools             || echo "FAIL $R: dpkg --purge multipath-tools exit $?"
    else
        echo "-- $R: multipath-tools already absent"
    fi
    ln -sf /dev/null "$R/etc/systemd/system/multipathd.service"
    left=""
    for b in usr/sbin/multipath usr/sbin/multipathd sbin/multipath sbin/multipathd usr/bin/multipath usr/bin/multipathd; do
        [ -e "$R/$b" ] || [ -L "$R/$b" ] && left="$left /$b"
    done
    [ -z "$left" ] && echo "-- $R: no multipath/multipathd binary left" || echo "FAIL $R: multipath binaries still present:$left"
    chroot "$R" env PATH=$CHPATH dpkg -s kpartx >/dev/null 2>&1 && echo "-- $R: kpartx kept" || echo "FAIL $R: kpartx missing"
done

echo
echo "== 8a2. Bluetooth address at runtime, not in the device tree =="
# The DTS deliberately carries no local-bd-address: that value is per UNIT,
# not per model, so baking it in makes the image device-specific (README
# 3.64.16). book3go-bdaddr reads it from bdaddr.txt on the FAT partition
# instead, which is editable from Windows without a rebuild.
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    install -D -m 0755 "$PORT/book3go-bdaddr" "$R/usr/local/sbin/book3go-bdaddr"
    cat > "$R/etc/systemd/system/book3go-bdaddr.service" <<'EOF'
[Unit]
Description=Program this machine's own Bluetooth address
Documentation=man:btmgmt(1)
After=systemd-modules-load.service bluetooth.service

[Service]
Type=oneshot
RemainAfterExit=yes
# Three independent guards, because the first version of this unit hung the
# whole machine. It sat in "activating" for at least 2m48s; being Type=oneshot
# and wanted by multi-user.target, that meant multi-user.target was never
# reached, so cloud-final.service never ran, so cloud-init parked forever after
# modules-config, so subiquity showed "waiting for cloud-init..." with no way
# forward. One stuck helper took down the entire boot.
#
#   1. the leading "-" makes any non-zero exit non-fatal
#   2. TimeoutStartSec bounds the unit even if the script itself wedges
#   3. the script wraps every btmgmt call in timeout(1) -- btmgmt has none of
#      its own and blocks forever on a RAW controller
ExecStart=-/usr/local/sbin/book3go-bdaddr
# Budget = the script's own worst case, measured from book3go-bdaddr as it is
# now (r89): up to 30 s waiting for /sys/class/bluetooth/hci0, then
# `timeout 45` around book3go-setaddr.py, then up to 10 s of readback = 85 s.
# 45 s could kill it mid-setaddr on a slow controller; 180 s (an older version
# of this comment, written for a btmgmt polling loop that no longer exists)
# would hide a 3-minute hang. It is off the critical path either way
# (bluetooth.target, pulled in by udev when hci0 appears).
TimeoutStartSec=100s

[Install]
WantedBy=bluetooth.target
EOF
    mkdir -p "$R/etc/systemd/system/multi-user.target.wants"
    # Off the critical path on purpose: bluetooth.target, not
    # multi-user.target. A Bluetooth address that fails to program must
    # never be able to stop the installer from starting.
    #
    # Remove the old link explicitly. These trees are patched incrementally,
    # not rebuilt from scratch, so moving a unit between targets LEAVES THE OLD
    # SYMLINK BEHIND unless it is deleted by name. The artifact check on the
    # built image caught exactly that: both wants-links were present, which
    # would have kept multi-user.target waiting on this unit -- the whole thing
    # the move was meant to prevent. Writing the new link is not the change;
    # removing the old one is half of it.
    rm -f "$R/etc/systemd/system/multi-user.target.wants/book3go-bdaddr.service"
    mkdir -p "$R/etc/systemd/system/bluetooth.target.wants"
    ln -sf ../book3go-bdaddr.service "$R/etc/systemd/system/bluetooth.target.wants/book3go-bdaddr.service"
done
sh -n "$LIVE/usr/local/sbin/book3go-bdaddr" && echo "   book3go-bdaddr: syntax OK"
ls -l "$LIVE/etc/systemd/system/bluetooth.target.wants/book3go-bdaddr.service"

echo
echo "== 8a4. compressed swap, because there is none at all =="
# 3.2 GiB of usable RAM, zero swap, and 5.45 GiB of tmpfs ceilings pointed at
# it. Nothing hits a per-filesystem limit first -- RAM just runs out, the OOM
# killer takes subiquity's python3, Restart=always brings it back at the first
# screen with every answer lost, and after five restarts systemd gives up and
# leaves tty1 black (subiquity-tui has Conflicts=getty@tty1, so there is not
# even a login prompt behind it).
#
# CONFIG_ZRAM=m only ships the module; something has to configure it, and this
# rootfs has no zram-generator. zramctl, mkswap and swapon are all present.
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    install -D -m 0755 "$PORT/book3go-zram" "$R/usr/local/sbin/book3go-zram"
    # 2026-10-25 (CHANGES 119): swap sysctls incl. vm.watermark_scale_factor=125, both trees.
    install -D -m 0644 "$PORT/99-book3go-swap.conf" "$R/etc/sysctl.d/99-book3go-swap.conf"
    # 2026-10-25 (CHANGES 121): oomd on user@.service 80% / 30s (Ubuntu default 50% / 20s killed GNOME Shell).
    install -D -m 0644 "$PORT/70-book3go-oomd.conf" "$R/etc/systemd/system/user@.service.d/70-book3go-oomd.conf"
    cat > "$R/etc/systemd/system/book3go-zram.service" <<'EOF'
[Unit]
Description=Compressed swap on zram (this machine ships with none)
After=local-fs.target
# The installer is what runs out of memory, so the swap has to exist before it
# starts doing work -- not merely "eventually during boot".
Before=subiquity-server.service

[Service]
Type=oneshot
RemainAfterExit=yes
# "-" and a bounded timeout, both deliberate. Swap that fails to come up is a
# slower install; a oneshot that wedges is a boot that never reaches the
# installer at all. That mistake has already been made once in this image with
# book3go-bdaddr, and it cost a full build-and-boot cycle to find.
ExecStart=-/usr/local/sbin/book3go-zram
TimeoutStartSec=60

[Install]
WantedBy=multi-user.target
EOF
    # Remove any earlier wants-link before writing the new one. Moving a unit
    # between targets without deleting the old symlink is exactly how the
    # book3go-bdaddr fix ended up half-applied.
    rm -f "$R/etc/systemd/system/multi-user.target.wants/book3go-zram.service"
    mkdir -p "$R/etc/systemd/system/multi-user.target.wants"
    ln -sf ../book3go-zram.service \
        "$R/etc/systemd/system/multi-user.target.wants/book3go-zram.service"
    echo "-- $R: zram unit installed"
done

echo "== 8b. a login on tty2/tty3, independent of subiquity =="
# subiquity-tui.service takes TTYPath=/dev/tty1, and getty@tty1 is the only
# getty enabled. When the installer aborts -- which it has done on every image
# so far -- there is no second console to debug from, and the one useful file
# (/var/log/installer/subiquity-server-debug.log) stays unreadable on the
# device. systemd's autovt usually spawns a getty on VT switch, but "usually"
# is not good enough for the one path we need when everything else has failed.
for R in "$LIVE" "$INST"; do
    mkdir -p "$R/etc/systemd/system/getty.target.wants"
    for t in tty2 tty3; do
        ln -sf /lib/systemd/system/getty@.service                "$R/etc/systemd/system/getty.target.wants/getty@$t.service"
    done
done
ls -l "$LIVE/etc/systemd/system/getty.target.wants/" | sed 's/^/   /'

echo "== 9. qrtr-ns must NOT be masked =="
# This is a correction of a mistake, not a new change.
#
# qrtr-ns loses a race with the in-kernel name service and goes dormant, which
# is noisy but harmless. Masking it to tidy up `systemctl --failed` broke
# something real: rmtfs.service declares
#     Requires=qrtr-ns.service
#     After=qrtr-ns.service
# so a masked qrtr-ns makes systemd refuse to start rmtfs at all. On the next
# boot rmtfs was `inactive (dead)` with not one line in the journal, and the
# modem -- which had booted on the previous image -- stayed `offline` for want
# of it. Cosmetics are not worth a working modem.
for R in "$LIVE" "$INST"; do
    [ -L "$R/etc/systemd/system/qrtr-ns.service" ] && rm -f "$R/etc/systemd/system/qrtr-ns.service"
    echo "   qrtr-ns masked? $(test -L "$R/etc/systemd/system/qrtr-ns.service" && echo yes || echo no)"
done

echo
echo "== 9x. install book3go-setaddr.py =="
# book3go-bdaddr calls this instead of btmgmt. See the long comment in that
# script: btmgmt --index N blocks forever on an HCI_UNCONFIGURED controller
# because it waits for INDEX_ADDED while the kernel sends UNCONF_INDEX_ADDED.
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    install -D -m 0755 "$PORT/book3go-setaddr.py" "$R/usr/local/sbin/book3go-setaddr.py"
    echo "-- $R: book3go-setaddr.py $(stat -c%s "$R/usr/local/sbin/book3go-setaddr.py") bytes"
done

echo
echo "== 9m2. drop the build/source symlinks that point into the build host =="
# install_kernel leaves usr/lib/modules/<rel>/build -> /root/kernel, a path
# that exists only in the container. On the target it is a dangling link, and
# DKMS and any out-of-tree build follow it and fail with a confusing error.
# A missing link fails honestly; a dangling one does not.
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    for l in "$R"/usr/lib/modules/*/build "$R"/usr/lib/modules/*/source \
             "$R"/lib/modules/*/build "$R"/lib/modules/*/source; do
        [ -L "$l" ] || continue
        t=$(readlink "$l")
        case "$t" in
            /root/*|/usr/src/*)
                rm -f "$l"; echo "-- $R: removed dangling $(echo "$l" | sed "s|$R||") -> $t" ;;
        esac
    done
done

echo "== 9k2. the AudioReach topology binary =="
# r92 found the one thing standing between us and a sound card. Everything
# under it worked: the ADSP booted, GPR came up, q6apm/q6prm/q6prmcc bound, the
# rx/tx/va macros and the LPASS pin controller bound, SoundWire enumerated the
# WCD9385 on both buses. Then:
#
#   qcom-apm gprsvc:service:2:1: Direct firmware load for
#     qcom/qcs6490/SC7280-GalaxyBook3Go-tplg.bin failed with error -2
#   snd-sc8280xp sound: ASoC: failed to instantiate card -2
#
# On AudioReach the topology binary is mandatory -- the DSP graph, its modules
# and the backend dai definitions live in that file, not in the driver. No
# topology, no card, however correct the devicetree is. Our dai-links have
# never been parsed.
#
# The filename is assembled from two strings we chose: the card driver name
# (qcs6490) and the sound node's model property (SC7280-GalaxyBook3Go). So no
# such file exists anywhere. The donor is upstream linux-firmware's topology
# for the Radxa Dragon Q6A -- the QCS6490 AudioReach board whose audio
# devicetree this overlay was copied from in the first place: WCD938x on
# swr0/swr1, rx/tx/va macros, no WSA. Same shape, so its backend port IDs have
# the best chance of matching our wiring. Installed under our own name so the
# board keeps its identity and the devicetree needs no change.
TPLG_SRC="$PORT/firmware-extra/qcom/qcs6490/SC7280-GalaxyBook3Go-tplg.bin"
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    if [ ! -s "$TPLG_SRC" ]; then
        echo "-- $R: FAIL topology binary missing at $TPLG_SRC"
        continue
    fi
    install -D -m 0644 "$TPLG_SRC" "$R/lib/firmware/qcom/qcs6490/SC7280-GalaxyBook3Go-tplg.bin"
    sz=$(stat -c%s "$R/lib/firmware/qcom/qcs6490/SC7280-GalaxyBook3Go-tplg.bin")
    magic=$(head -c4 "$R/lib/firmware/qcom/qcs6490/SC7280-GalaxyBook3Go-tplg.bin")
    if [ "$magic" = "CoSA" ]; then
        echo "-- $R: topology installed, $sz bytes, ASoC signature OK"
    else
        echo "-- $R: FAIL topology has no ASoC signature (got '$magic')"
    fi
done

echo "== 9k2b. modem RF files the modem asks for over TFTP (I21) =="
# r111 (docs/INSTALLED-TO-IMAGE.md I21, CHANGES.md 40, trials T22/T26): with
# only qcmpss7280.mbn the modem boots but reports RF band none / offline,
# because it asks tqftpserv for modem_pr/so/544_3_0.mbn, modem_pr/mcfg/...
# and qdsp6m.qdb, and none of them exist. The files come from the Windows
# driver_export and are staged in $PORT/firmware-extra/ with a MANIFEST.md5.
# PRIVATE: Samsung/Qualcomm driver files. They go into the image only; they
# must never be pushed to a public repository or redistributed.
# Same mechanism as 9k2: install -D from $PORT/firmware-extra, both trees.
# MANIFEST.md5 is checked here and is NOT shipped.
MPR_SRC="$PORT/firmware-extra/modem_pr"
QDB_SRC="$PORT/firmware-extra/kodiak/qdsp6m.qdb"
if [ ! -s "$MPR_SRC/MANIFEST.md5" ] || [ ! -s "$QDB_SRC" ]; then
    echo "FAIL modem RF files missing ($MPR_SRC/MANIFEST.md5 or $QDB_SRC)"; exit 1
fi
# Manifest lines are "md5  modem_pr/<path>  # src=...": drop the comment.
if ! (cd "$PORT/firmware-extra" && sed 's/  #.*$//' modem_pr/MANIFEST.md5 | md5sum -c --quiet -); then
    echo "FAIL $MPR_SRC does not match its MANIFEST.md5"; exit 1
fi
mpr_n=$(grep -c . "$MPR_SRC/MANIFEST.md5")
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    FW="$R/lib/firmware/qcom/sc7280/samsung/galaxybook3go"
    (cd "$MPR_SRC" && find . -type f ! -name MANIFEST.md5) | while IFS= read -r f; do
        install -D -m 0644 "$MPR_SRC/$f" "$FW/modem_pr/${f#./}"
    done
    rm -f "$FW/modem_pr/MANIFEST.md5"
    install -D -m 0644 "$QDB_SRC" "$FW/qdsp6m.qdb"
    got=$(find "$FW/modem_pr" -type f | wc -l)
    if [ "$got" -ne "$mpr_n" ]; then
        echo "FAIL $R: modem_pr has $got files, manifest lists $mpr_n"; exit 1
    fi
    echo "-- $R: modem_pr/ ($got files) + qdsp6m.qdb $(md5sum < "$FW/qdsp6m.qdb" | cut -c1-32)"
done

echo "== 9k2c. tqftpserv logs each request line by line (I22) =="
# r111 (CHANGES.md 27d): tqftpserv writes its request log to a block-buffered
# stdout, so the journal shows nothing until 4 KiB piles up, which hid which
# RF file the modem was asking for. Same drop-in as the installed laptop
# (installed-overlay/etc/systemd/system/tqftpserv.service.d/linebuf.conf).
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    if [ ! -x "$R/usr/bin/stdbuf" ]; then
        echo "FAIL $R/usr/bin/stdbuf missing; the drop-in would stop tqftpserv"; exit 1
    fi
    # 26.04's stdbuf is uutils (-> ../lib/cargo/bin/coreutils/stdbuf); -oL works
    # by LD_PRELOAD of /usr/libexec/rust-coreutils/libstdbuf.so (checked in a
    # chroot of $INST). GNU's is /usr/libexec/coreutils/libstdbuf.so.
    if [ ! -e "$R/usr/libexec/rust-coreutils/libstdbuf.so" ] && [ ! -e "$R/usr/libexec/coreutils/libstdbuf.so" ]; then
        echo "FAIL $R has stdbuf but no libstdbuf.so; -oL would do nothing"; exit 1
    fi
    mkdir -p "$R/etc/systemd/system/tqftpserv.service.d"
    cat > "$R/etc/systemd/system/tqftpserv.service.d/linebuf.conf" <<'LINEBUF'
[Service]
ExecStart=
ExecStart=/usr/bin/stdbuf -oL /usr/bin/tqftpserv
LINEBUF
    chmod 0644 "$R/etc/systemd/system/tqftpserv.service.d/linebuf.conf"
    echo "-- $R: tqftpserv.service.d/linebuf.conf"
done

echo "== 9k3. stable names for the v4l2 devices =="
# r92: the decoder was /dev/video0 on two boots, /dev/video1 on one and
# /dev/video2 on two others. uvcvideo and qcom_iris race at module load, so the
# numbering is not a property of the hardware. Anything that hardcodes
# /dev/video0 is a coin flip; the collector only survived the round because it
# was rewritten to match on the driver name.
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    cat > "$R/etc/udev/rules.d/70-book3go-v4l2.rules" <<'V4L2'
# Stable names for the video devices. The numbering of /dev/videoN depends on
# which of uvcvideo and qcom_iris registers first, which changes from boot to
# boot; these symlinks do not.
SUBSYSTEM!="video4linux", GOTO="book3go_v4l2_end"
# The sysfs attribute is vdev->name, which iris_probe.c sets to
# "qcom-iris-decoder" / "qcom-iris-encoder". "Iris Decoder" is cap->card from
# VIDIOC_QUERYCAP, which udev never sees -- matching on it created nothing in
# r93 and the decoder went on alternating between video0 and video2.
ATTR{name}=="qcom-iris-decoder*", SYMLINK+="video-decoder"
ATTR{name}=="qcom-venus-decoder*", SYMLINK+="video-decoder"
ATTR{name}=="qcom-iris-encoder*", SYMLINK+="video-encoder"
ATTR{name}=="qcom-venus-encoder*", SYMLINK+="video-encoder"
# Only the capture node, not uvcvideo's metadata node.
SUBSYSTEMS=="usb", DRIVERS=="uvcvideo", ATTR{index}=="0", SYMLINK+="webcam"
LABEL="book3go_v4l2_end"
V4L2
    echo "-- $R: /etc/udev/rules.d/70-book3go-v4l2.rules"
done
# r111 (I23, CHANGES.md 29B, trial T23): venus drives sc7280 instead of iris.
# The two qcom-venus-* lines above sit exactly where the laptop's
# installers/venus-inst.sh inserted them with sed (each right after its iris
# line), so the generated file is the laptop's file. The iris lines stay: they
# are dead once CONFIG_VIDEO_QCOM_IRIS=n and cost nothing until then.
# book3go-video.conf is the laptop's blacklist, byte for byte. It is the
# fallback for a kernel that still builds qcom_iris; with IRIS=n there is no
# module for it to name and modprobe ignores it.
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    mkdir -p "$R/etc/modprobe.d"
    cat > "$R/etc/modprobe.d/book3go-video.conf" <<'VIDEOCONF'
# Book3 Go: use venus (sc7280 Gen1) instead of qcom_iris. iris hangs the Samsung
# video firmware at stream-off (HFI_CMD_SESSION_FLUSH never answered); venus passes
# 5/5 decodes on the same DT and firmware (CHANGES.md 29B). User approved 2026-09-27.
blacklist qcom_iris
install qcom_iris /bin/false
VIDEOCONF
    chmod 0644 "$R/etc/modprobe.d/book3go-video.conf"
    echo "-- $R: /etc/modprobe.d/book3go-video.conf"
done

echo "== 9k3b. installed system defaults to KST (I25) =="
# r111 (CHANGES.md 42): the installed laptop came up in UTC. Checked in the
# live snap (subiquity/server/controllers/timezone.py, models/timezone.py):
#  - server subiquity has no timezone screen; the key is interactive only in
#    the desktop variant. So there is no explicit user choice to override.
#  - "timezone:" in autoinstall.yaml only sets the LIVE clock and emits a
#    cloud-config {"timezone": ...} for the target. $INST has no cloud-init,
#    so nothing would ever apply it.
#  - "curtin in-target -- timedatectl set-timezone" needs systemd/dbus running
#    in the target, which a chroot does not have.
# So the zone is set in the tree curtin copies: /etc/localtime + /etc/timezone.
# A user can still change it later with timedatectl. $LIVE stays UTC.
if [ -d "$INST" ]; then
    if [ ! -s "$INST/usr/share/zoneinfo/Asia/Seoul" ]; then
        echo "FAIL $INST has no /usr/share/zoneinfo/Asia/Seoul (tzdata)"; exit 1
    fi
    ln -sfn /usr/share/zoneinfo/Asia/Seoul "$INST/etc/localtime"
    echo "Asia/Seoul" > "$INST/etc/timezone"
    echo "-- $INST: /etc/localtime -> $(readlink "$INST/etc/localtime")"
fi

echo "== 9m3. rebind the video codec before suspending =="
# r94 proved this, in one boot, with a controlled A/B:
#
#   attempt A, codec runtime_status=active     -> rc=1, and the kernel said
#       qcom-iris aa00000.video-codec: PM: platform_pm_suspend returns -11
#       PM: Some devices failed to suspend, or early wake event detected
#   unbind + rebind                            -> firmware reloads in 2.3 ms,
#                                                 all three power domains go
#                                                 back to suspended
#   attempts B, and both of the next run       -> rc=0, and the machine slept
#                                                 84.7 s and 76.0 s
#
# After any hardware decode the codec never runs its runtime suspend again:
# wfi=1 and idle set, but the firmware never asserts PC_READY, so
# iris_vpu_prepare_pc() returns -EAGAIN about twice a second for ever. A
# device that cannot runtime-suspend blocks system suspend.
#
# This is a workaround for an upstream driver bug, not a fix for it. It runs
# only when the codec is actually stuck, so on a machine that never decoded it
# does nothing at all.
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    mkdir -p "$R/usr/lib/systemd/system-sleep"
    cat > "$R/usr/lib/systemd/system-sleep/book3go-iris-rebind" <<'IRIS'
#!/bin/sh
# Unbind and rebind the video codec before suspending, but only if it is stuck.
[ "$1" = "pre" ] || exit 0
DEV=aa00000.video-codec
DRV=/sys/bus/platform/drivers/qcom-iris
ST=/sys/bus/platform/devices/$DEV/power/runtime_status
[ -e "$ST" ] || exit 0
[ "$(cat "$ST" 2>/dev/null)" = active ] || exit 0
[ -d "$DRV" ] || exit 0
echo "book3go-iris-rebind: codec is active and cannot power down; rebinding"
echo "$DEV" > "$DRV/unbind" 2>/dev/null
sleep 1
echo "$DEV" > "$DRV/bind" 2>/dev/null
sleep 2
echo "book3go-iris-rebind: now $(cat "$ST" 2>/dev/null)"
exit 0
IRIS
    chmod 0755 "$R/usr/lib/systemd/system-sleep/book3go-iris-rebind"
    sh -n "$R/usr/lib/systemd/system-sleep/book3go-iris-rebind" \
      && echo "-- $R: book3go-iris-rebind installed"
done

echo "== 9s. LIVE ONLY: ssh in, join a network, and say the address =="
# Why. Every question left open -- does the microphone actually capture, why
# do the devicetree backend links not appear, what does the modem wait for --
# currently costs a full image build and a boot to ask once. Over the network
# they cost a command. The hand-run tests are gone from this image entirely:
# the Fn row is settled, the charger line is identified, and the suspend
# mechanism is understood, so nothing left needs a person standing there.
#
# LIVE TREE ONLY. $INST is deliberately untouched: shipping an installed
# system with a known password listening on every interface is not the same
# risk as a live stick on one desk for an afternoon.
#
# Credentials are NOT baked in. The stick carries a wifi.txt that the owner
# fills in from Windows with Notepad, so the password never enters this build,
# and changing networks does not mean rebuilding an image.
if [ -d "$LIVE" ]; then
    # sshd is installed already; it was simply never enabled.
    chroot "$LIVE" env PATH=$CHPATH systemctl enable ssh.service >/dev/null 2>&1 \
      && echo "-- ssh.service enabled" || echo "-- FAILED to enable ssh.service"

    mkdir -p "$LIVE/etc/ssh/sshd_config.d"
    cat > "$LIVE/etc/ssh/sshd_config.d/99-book3go.conf" <<'SSHD'
# Live test image only. Password login, because the point is to be reachable
# with nothing but the stick and a laptop on the same LAN.
PasswordAuthentication yes
PermitRootLogin no
UseDNS no
SSHD

    cat > "$LIVE/usr/local/sbin/book3go-net-up" <<'NETUP'
#!/bin/sh
# Join a network, then say the address loudly enough that nobody has to hunt
# for it: on the login banner, in the motd, on the console, and in a file on
# the stick.
set -u
say() { echo "book3go-net-up: $*"; }

# casper creates the live user without a password. Give it one so ssh works.
echo 'ubuntu:ubuntu' | chpasswd 2>/dev/null && say "live user password set"

# Wired first, if anything is plugged in -- it needs no credentials.
for i in $(seq 20); do
    ip -4 -o addr show scope global 2>/dev/null | grep -q . && break
    sleep 1
done

# Wi-Fi, from a file the owner edits on the stick from Windows.
CONF=/cdrom/wifi.txt
if ! ip -4 -o addr show scope global 2>/dev/null | grep -q .; then
    if [ -r "$CONF" ]; then
        SSID=""  # cleanup 2026-10-29: Wi-Fi from a stick file removed; never read credentials
        PSK=""
        if [ -n "$SSID" ]; then
            say "joining '$SSID'"
            nmcli radio wifi on >/dev/null 2>&1
            for i in $(seq 15); do
                nmcli -t -f DEVICE,STATE device 2>/dev/null | grep -q ':disconnected\|:connected' && break
                sleep 1
            done
            nmcli device wifi rescan >/dev/null 2>&1; sleep 3
            if [ -n "$PSK" ]; then
                nmcli device wifi connect "$SSID" password "$PSK" >/tmp/nmcli.log 2>&1
            else
                nmcli device wifi connect "$SSID" >/tmp/nmcli.log 2>&1
            fi
            say "nmcli exit=$? $(tail -1 /tmp/nmcli.log 2>/dev/null)"
        else
            say "$CONF has no SSID= line"
        fi
    else
        say "no $CONF -- edit it on the stick to join a network"
    fi
fi

for i in $(seq 25); do
    ip -4 -o addr show scope global 2>/dev/null | grep -q . && break
    sleep 1
done

IP=$(ip -4 -o addr show scope global 2>/dev/null | awk '{print $4}' | cut -d/ -f1 | head -1)
mkdir -p /etc/issue.d /run/motd.d
if [ -n "$IP" ]; then
    MSG="  >>> ssh ubuntu@$IP   (password: ubuntu) <<<"
    say "address $IP"
else
    MSG="  >>> NO NETWORK. Edit wifi.txt on the stick (SSID= and PSK=). <<<"
    say "no address"
fi
printf '\n%s\n\n' "$MSG" > /etc/issue.d/01-book3go-ip.issue
printf '%s\n' "$MSG" > /run/motd.d/01-book3go-ip.motd
# The installer owns tty1, so also shout at the console itself.
printf '\n%s\n\n' "$MSG" > /dev/console 2>/dev/null
# And leave it on the stick, so it survives being missed on screen.
if /usr/local/sbin/book3go-cdrom-rw net-up; then
    mkdir -p /cdrom/results
    { echo "$(date -u)  entry $(grep -o 'book3go.entry=[0-9]*' /proc/cmdline | cut -d= -f2)"
      echo "$MSG"
      ip -4 -o addr show scope global 2>/dev/null
    } > /cdrom/results/IP.txt 2>&1
    sync
fi
exit 0
NETUP
    chmod 0755 "$LIVE/usr/local/sbin/book3go-net-up"
    sh -n "$LIVE/usr/local/sbin/book3go-net-up" && echo "-- book3go-net-up written"

    cat > "$LIVE/etc/systemd/system/book3go-net-up.service" <<'NUNIT'
[Unit]
Description=Book3 Go: join a network and announce the ssh address
After=NetworkManager.service network.target ssh.service
Wants=NetworkManager.service

[Service]
Type=oneshot
RemainAfterExit=yes
# Non-fatal by construction: a machine that cannot reach the network must
# still boot, and this must never be the thing that stops a test.
ExecStart=-/usr/local/sbin/book3go-net-up
TimeoutStartSec=120

[Install]
WantedBy=multi-user.target
NUNIT
    mkdir -p "$LIVE/etc/systemd/system/multi-user.target.wants"
    ln -sf ../book3go-net-up.service \
        "$LIVE/etc/systemd/system/multi-user.target.wants/book3go-net-up.service"
    echo "-- book3go-net-up.service enabled"
else
    echo "-- no LIVE tree, skipping ssh setup"
fi

echo "== 9n. say which GRUB entry is running, on the login screen =="
# r92. After an entry-5 boot auto-rebooted, the machine came up on entry 5
# again; the user took it for entry 0, ran collect.sh by hand and powered off.
# The entry number was only visible in the scrollback. Now it is on the login
# prompt itself, and in the motd for an already-open shell.
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    cat > "$R/usr/local/sbin/book3go-entry-banner" <<'BANNER'
#!/bin/sh
e=$(grep -o "book3go.entry=[0-9]*" /proc/cmdline | cut -d= -f2)
[ -n "$e" ] || exit 0
case "$e" in
    0) what="daily use: modem ON (EFS gated, rmtfs -r), manual suspend (systemctl suspend, power button wakes), install from here" ;;
    1) what="RECOVERY - display, codec, WiFi, GPU, DSPs and the modem are all off" ;;
    2) what="TEST audio control (automatic): default topology" ;;
    3) what="TEST audio VA-DMIC (automatic): IDP topology via firmware_class.path" ;;
    4) what="DEBUG - entry 0 configuration (modem on), full console verbosity (slow boot, 72 MiB log ring)" ;;
    5) what="TEST GPU userspace-pin A/B + iris keep-powered A/B (automatic, modem off)" ;;
    6) what="TEST modem + audio truly concurrent (automatic)" ;;
    7) what="TEST modem ONLINE write, one qmicli operating-mode=online (automatic)" ;;
    8) what="TEST s2idle with the modem on (automatic, may hang)" ;;
    9) what="INSTALL with the text installer (r112 fallback; entry 0 is the graphical installer), modem ON" ;;
    *) what="unknown entry" ;;
esac
mkdir -p /etc/issue.d /run/motd.d
printf '\n  >>> GRUB entry %s: %s <<<\n\n' "$e" "$what" > /etc/issue.d/00-book3go.issue
printf '  GRUB entry %s: %s\n' "$e" "$what" > /run/motd.d/00-book3go.motd
echo "book3go-entry-banner: entry $e"
BANNER
    chmod 0755 "$R/usr/local/sbin/book3go-entry-banner"
    cat > "$R/etc/systemd/system/book3go-entry-banner.service" <<'BUNIT'
[Unit]
Description=Book3 Go: show the booted GRUB entry on the login screen
DefaultDependencies=no
After=local-fs.target
Before=sysinit.target getty.target

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/book3go-entry-banner
RemainAfterExit=yes

[Install]
WantedBy=sysinit.target
BUNIT
    mkdir -p "$R/etc/systemd/system/sysinit.target.wants"
    ln -sf ../book3go-entry-banner.service "$R/etc/systemd/system/sysinit.target.wants/book3go-entry-banner.service"
    sh -n "$R/usr/local/sbin/book3go-entry-banner" && echo "-- $R: book3go-entry-banner installed"
done

echo "== 9o. suspend: leave only the human wakeup sources armed =="
# r90, measured. test-suspend.sh ran s2idle twice in the same boot:
#   attempt A, every wakeup source as the kernel armed it   -> awake after 2.55 s
#   attempt B, only lid / keyboard / touchpad / power key   -> stayed asleep 23 s
# So suspend itself works; what broke it was a non-human wakeup source firing
# immediately. The three that have no business waking a closed laptop are the
# WiFi remoteproc, the USB controller and the two tsens blocks. Disarming them
# costs nothing we use: the lid, the internal keyboard, the touchpad and the
# power key stay armed, and USB wake was never wanted on this machine.
#
# Written as a service rather than a udev rule because power/wakeup only
# exists once the driver has probed, and the WiFi remoteproc probes ~48 s in.
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    cat > "$R/usr/local/sbin/book3go-wakeup-policy" <<'WAKE'
#!/bin/sh
# Disarm the wakeup sources that wake s2idle immediately (r90).
for d in /sys/bus/platform/devices/8a00000.remoteproc \
         /sys/bus/platform/devices/a600000.usb \
         /sys/bus/platform/devices/c263000.thermal-sensor \
         /sys/bus/platform/devices/c265000.thermal-sensor; do
    [ -w "$d/power/wakeup" ] || continue
    if [ "$(cat "$d/power/wakeup")" = enabled ]; then
        echo disabled > "$d/power/wakeup" && echo "book3go-wakeup-policy: disarmed $(basename $d)"
    fi
done
armed=$(for w in /sys/bus/*/devices/*/power/wakeup; do [ "$(cat $w 2>/dev/null)" = enabled ] && basename $(dirname $(dirname $w)); done | tr '\n' ' ')
echo "book3go-wakeup-policy: still armed: $armed"
WAKE
    chmod 0755 "$R/usr/local/sbin/book3go-wakeup-policy"
    cat > "$R/etc/systemd/system/book3go-wakeup-policy.service" <<'WUNIT'
[Unit]
Description=Book3 Go: disarm the wakeup sources that break s2idle
After=multi-user.target

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/book3go-wakeup-policy
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
WUNIT
    mkdir -p "$R/etc/systemd/system/multi-user.target.wants"
    ln -sf ../book3go-wakeup-policy.service "$R/etc/systemd/system/multi-user.target.wants/book3go-wakeup-policy.service"
    sh -n "$R/usr/local/sbin/book3go-wakeup-policy" && echo "-- $R: book3go-wakeup-policy installed"
done

echo "== 9p. live stick: Mesa userspace + hand tools =="
# r90. Mesa: the kernel side is done (README 3.90) -- SQE + GMU firmware load,
# the zap shader passes TrustZone, the GPU powers up -- but the userspace half
# was never on the image, so nothing could actually draw. 526 MiB installed
# (libllvm21 is most of it), about 200 MiB after squashfs; build_usb_img.sh
# sizes the FAT from its content, so the image just grows. The stick is 32 GB.
# htop / net-tools (1.5 MiB): asked for, for reading the machine by hand.
# LIVE tree only -- an installed system can apt-install all of this itself.
MESA_PKGS="mesa-utils mesa-utils-bin mesa-vulkan-drivers vulkan-tools libegl-mesa0 libgbm1 glmark2-es2-drm"
# r110 (user rule 2026-09-26, live experiments over SSH): dtc to read and
# rebuild the running DT, powertop for wakeup/idle accounting.
# r111 (user request): exfat-fuse + exfatprogs, to mount/make/check exFAT
# sticks and SD cards (the kernel has CONFIG_EXFAT_FS unset). Also in $INST.
HAND_PKGS="htop net-tools device-tree-compiler powertop exfat-fuse exfatprogs"
# r95: the sound card registered in r93 and the r94 test tried to record from
# it. It could not: there is no arecord, aplay, amixer or alsactl in this
# image, and the test was guarded by `command -v`, so it printed
#     timeout: failed to execute process: No such file or directory
# and then declared the capture failed. Two rounds of "does audio work" were
# unanswerable for want of a 2 MiB package.
AUDIO_PKGS="alsa-utils"
missing=""
for p in $MESA_PKGS $HAND_PKGS $AUDIO_PKGS; do
    chroot "$LIVE" env PATH=$CHPATH dpkg -s "$p" >/dev/null 2>&1 || missing="$missing $p"
done
if [ -z "$missing" ]; then
    echo "-- $LIVE: Mesa and hand tools already installed"
else
    echo "-- $LIVE: installing$missing"
    chroot "$LIVE" env PATH=$CHPATH apt-get update >/dev/null 2>&1
    if chroot "$LIVE" env PATH=$CHPATH apt-get install -y --no-install-recommends $missing >/dev/null 2>&1; then
        chroot "$LIVE" env PATH=$CHPATH apt-get clean >/dev/null 2>&1
        still=""
        for p in $missing; do chroot "$LIVE" env PATH=$CHPATH dpkg -s "$p" >/dev/null 2>&1 || still="$still $p"; done
        [ -z "$still" ] && echo "-- $LIVE: installed$missing" || echo "FAIL $LIVE: still missing$still"
    else
        echo "FAIL $LIVE: apt-get install failed (network? apt lists?) --$missing"
    fi
fi

echo "== 9q. live stick: save the previous boot's crash record without being asked =="
# Round 85: entry 8 died mid-collect and rebooted itself; the only record of
# why was in ramoops, and it was lost because the next boot was powered off
# before anyone ran collect.sh. This runs at every live boot, before
# book3go-blind and before systemd-pstore, and copies /sys/fs/pstore to the
# stick when the previous boot panicked, ended without a clean reboot line, or
# was a blind experiment. A clean ordinary reboot leaves nothing behind.
cat > "$LIVE/usr/local/sbin/book3go-pstore-save" <<'PSAVE'
#!/bin/sh
P=/sys/fs/pstore
ls "$P"/* >/dev/null 2>&1 || exit 0
reason=""
ls "$P"/dmesg-ramoops-* >/dev/null 2>&1 && reason="panic/oops record present"
c=$(ls "$P"/console-ramoops-* 2>/dev/null | head -1)
if [ -n "$c" ]; then
    tail -c 4096 "$c" | grep -qE "reboot: (Restarting system|Power down)" \
        || reason="${reason:+$reason; }console log ends without a clean reboot"
    grep -aq "book3go.blind=1" "$c" \
        && reason="${reason:+$reason; }previous boot was a blind experiment"
# r94: keep it whatever the previous entry was. r93 discarded a 372 KiB console
# record from the attended boot in silence, because this only fired for blind
# experiments -- and a crash on the boot a person is watching is the one most
# worth having.
fi
[ -n "$reason" ] || exit 0
prev=$(grep -ao "book3go.entry=[0-9]*" "$c" 2>/dev/null | head -1 | cut -d= -f2)
if ! /usr/local/sbin/book3go-cdrom-rw pstore-save; then
    echo "book3go-pstore-save: /cdrom not writable -- previous boot (entry ${prev:-?}): $reason"
    exit 0
fi
d=/cdrom/results/pstore-from-${prev:-x}-$(date +%H%M%S)-$(cut -c1-8 /proc/sys/kernel/random/boot_id 2>/dev/null)
mkdir -p "$d" && cp "$P"/* "$d"/ 2>/dev/null
echo "$reason" > "$d/REASON.txt"
sync
echo "book3go-pstore-save: previous boot (entry ${prev:-?}): $reason -> $d"
PSAVE
chmod 0755 "$LIVE/usr/local/sbin/book3go-pstore-save"
cat > "$LIVE/etc/systemd/system/book3go-pstore-save.service" <<'PSUNIT'
[Unit]
Description=Book3 Go: save the previous boot's crash record to the stick
DefaultDependencies=no
After=local-fs.target
Before=sysinit.target systemd-pstore.service book3go-blind.service
ConditionDirectoryNotEmpty=/sys/fs/pstore

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/book3go-pstore-save
RemainAfterExit=yes

[Install]
WantedBy=sysinit.target
PSUNIT
mkdir -p "$LIVE/etc/systemd/system/sysinit.target.wants"
ln -sf ../book3go-pstore-save.service "$LIVE/etc/systemd/system/sysinit.target.wants/book3go-pstore-save.service"
sh -n "$LIVE/usr/local/sbin/book3go-pstore-save" && echo "-- $LIVE: book3go-pstore-save installed (syntax OK)"

echo "== 9r. live stick: leave pstore records in /sys/fs/pstore =="
# systemd-pstore's default (Storage=external, Unlink=yes) moves each record to
# /var/lib/systemd/pstore, which is tmpfs on the live stick -- so a panic in
# GRUB entry 5 was gone by the time entry 6's panic was read. ramoops keeps 7
# dmesg records in a ring; with Storage=none they all stay until overwritten.
# Live tree only: the installed system's /var/lib is persistent.
mkdir -p "$LIVE/etc/systemd/pstore.conf.d"
cat > "$LIVE/etc/systemd/pstore.conf.d/book3go.conf" <<'PSTORE'
[PStore]
Storage=none
Unlink=no
PSTORE
echo "-- $LIVE: pstore.conf.d/book3go.conf (Storage=none)"

echo "== 9g. live stick: choose the NEXT boot's GRUB entry remotely (r106) =="
# HANDOFF-STATUS section 20, R106-PLAN section B. Until r106 this was promised
# and never built: grub.cfg had no load_env, the stick had no grubenv, and
# every boot landed on entry 0 until a person picked from the menu.
#
# Three pieces, all pointing at ONE explicit path -- nothing is left to a
# default ($prefix, /boot/grub on the live root, which does not exist):
#   1. rebuild_image.sh puts a 1024-byte /boot/grub/grubenv on the FAT stick.
#      GRUB cannot create a file on FAT, only overwrite existing blocks.
#   2. grub.cfg: load_env -f /boot/grub/grubenv; a non-empty next_entry
#      becomes the default for THIS boot only and is cleared with save_env -f
#      before the menu is shown.
#   3. Here, on Linux, where the stick is /cdrom:
#        book3go-next-boot N      sets next_entry=N, syncs, reads it back
#        book3go-grubenv-clear    runs at every boot and removes next_entry
#      The second is the belt to GRUB's braces. If GRUB's save_env failed, a
#      next_entry=3 (the modem entry, which takes the machine down) would stay
#      and EVERY boot would go to 3. /cdrom is vfat with errors=remount-ro, so
#      the Linux unset can fail silently too -- which is why its exit code is
#      checked and the result goes to /dev/kmsg (and so pstore), the console,
#      the login banner and /cdrom/results/grubenv.log.
# LIVE TREE ONLY: /cdrom/boot/grub/grubenv exists only on the live stick; the
# installed system has its own GRUB and its own grubenv.
cat > "$LIVE/usr/local/sbin/book3go-next-boot" <<'NEXTBOOT'
#!/bin/sh
# Choose which GRUB entry the NEXT boot (only) starts. Then it falls back to 0.
#   sudo book3go-next-boot 3          next boot goes to entry 3
#   sudo book3go-next-boot 3 reboot   ... and reboot now
#   sudo book3go-next-boot clear      forget a pending choice
#   sudo book3go-next-boot show       print what the stick holds
set -u
G=/cdrom/boot/grub/grubenv
CFG=/cdrom/boot/grub/grub.cfg
L=/cdrom/results/grubenv.log
log() {
    echo "book3go-next-boot: $*"
    echo "book3go-next-boot: $*" | tee -a /dev/pmsg0 > /dev/kmsg 2>/dev/null
    [ -d /cdrom/results ] && echo "$(date -u +%FT%TZ) next-boot: $*" >> "$L" 2>/dev/null
}
fail() { log "FAIL $*"; exit 1; }
[ "$(id -u)" = 0 ] || { echo "run as root: sudo $0 $*" >&2; exit 1; }
A=${1:-}
case "$A" in
    [0-1]) ;;   # r113: two entries (0 GUI, 1 TUI)
    clear|show) ;;
    *)
        echo "usage: sudo book3go-next-boot <0-1> [reboot] | clear | show" >&2
        grep '^menuentry' "$CFG" 2>/dev/null | sed 's/^menuentry "\([^"]*\)".*/   \1/' >&2
        exit 2 ;;
esac
[ -f "$G" ] || fail "$G does not exist -- this stick has no grubenv, GRUB cannot be told anything"
if [ "$A" = show ]; then
    echo "$G ($(stat -c %s "$G") bytes):"; grub-editenv "$G" list; exit $?
fi
/usr/local/sbin/book3go-cdrom-rw next-boot || fail "cannot remount /cdrom rw ($(grep ' /cdrom ' /proc/mounts))"
mkdir -p /cdrom/results 2>/dev/null
if [ "$A" = clear ]; then
    grub-editenv "$G" unset next_entry; rc=$?
else
    grub-editenv "$G" set next_entry="$A"; rc=$?
fi
sync
after=$(grub-editenv "$G" list 2>&1); lrc=$?
size=$(stat -c %s "$G" 2>/dev/null)
log "request=$A editenv_exit=$rc list_exit=$lrc size=$size readback=[$(echo "$after" | tr '\n' ' ')]"
[ "$rc" = 0 ] || fail "grub-editenv exited $rc"
[ "$lrc" = 0 ] || fail "grub-editenv list exited $lrc"
[ "$size" = 1024 ] || fail "$G is $size bytes, GRUB needs exactly 1024"
if [ "$A" = clear ]; then
    echo "$after" | grep -q '^next_entry=.' && fail "next_entry is STILL SET after unset: $after"
    log "OK no pending choice; the next boot shows the menu and defaults to 0"
    exit 0
fi
echo "$after" | grep -qx "next_entry=$A" || fail "read back does not say next_entry=$A"
if [ ! -x /usr/local/sbin/book3go-arm-bootnext ]; then
    grub-editenv "$G" unset next_entry; sync
    fail "BootNext helper is missing; cleared the GRUB choice and will not reboot"
fi
/usr/local/sbin/book3go-arm-bootnext || {
    grub-editenv "$G" unset next_entry; sync
    fail "BootNext did not read back as BootCurrent; cleared the GRUB choice and will not reboot"
}
t=$(grep '^menuentry' "$CFG" 2>/dev/null | sed -n "$((A + 1))p" | sed 's/^menuentry "\([^"]*\)".*/\1/')
log "OK next boot -> entry $A: ${t:-(title not found in $CFG)}; the boot after that returns to 0"
if [ "${2:-}" = reboot ]; then
    # r108 (R108-PLAN section 3): the reboot TRIGGER and the firmware boot
    # state go on record around every reboot request, so a BootOrder change
    # (r107: 0000,0001,0002 -> 0002,0001,0000 between entry 5 and entry 6)
    # can be pinned to the request it followed. Both to the stick (it is rw
    # here) and to /dev/kmsg (pstore carries it into the next boot).
    E=$(sed -n 's/.*book3go\.entry=\([0-9][0-9]*\).*/\1/p' /proc/cmdline | head -1)
    who="trigger=book3go-next-boot target=$A from_entry=${E:-?} uid=$(id -u) sudo_user=${SUDO_USER:-none} ppid=$PPID parent=[$(tr '\0' ' ' < /proc/$PPID/cmdline 2>/dev/null)]"
    efi=$(efibootmgr 2>&1 | grep -E '^Boot(Current|Next|Order)' | tr '\n' ' ')
    echo "BOOK3GO-REBOOT $who efi=[$efi]" | tee -a /dev/pmsg0 > /dev/kmsg 2>/dev/null
    { echo "$(date -u +%FT%TZ) $who"; echo "  efibootmgr before reboot: $efi"; } >> /cdrom/results/reboot-requests.log 2>/dev/null
    { echo "== $(date -u +%FT%TZ) $who"; efibootmgr -v 2>&1; echo "efibootmgr_exit=$?"; } > "/cdrom/results/efi-reboot-${E:-x}-$(date -u +%Y%m%dT%H%M%SZ)-$(cut -c1-8 /proc/sys/kernel/random/boot_id 2>/dev/null).txt" 2>&1
    sync
    log "rebooting now ($who)"
    systemctl reboot
fi
exit 0
NEXTBOOT
chmod 0755 "$LIVE/usr/local/sbin/book3go-next-boot"
sh -n "$LIVE/usr/local/sbin/book3go-next-boot" && echo "-- $LIVE: book3go-next-boot installed (syntax OK)"

cat > "$LIVE/usr/local/sbin/book3go-grubenv-clear" <<'GECLEAR'
#!/bin/sh
# Every live boot: make sure next_entry does not survive into the NEXT boot.
# GRUB already clears it (save_env) before the menu; this is the second,
# independent clear. It reports what it FOUND, because that is the evidence:
#   next_entry absent            nothing was chosen
#   next_entry= (empty)          GRUB consumed a choice and cleared it (normal)
#   next_entry=N (non-empty)     GRUB's save_env FAILED -- Linux clears it here
G=/cdrom/boot/grub/grubenv
L=/cdrom/results/grubenv.log
e=$(grep -o 'book3go.entry=[0-9]*' /proc/cmdline | cut -d= -f2)
say() {
    echo "book3go-grubenv: $*"
    echo "book3go-grubenv: $*" > /dev/kmsg 2>/dev/null
    [ -d /cdrom/results ] && echo "$(date -u +%FT%TZ) boot entry=${e:-?}: $*" >> "$L" 2>/dev/null
}
shout() {
    say "$*"
    printf '\n  !!! %s\n\n' "$*" > /dev/console 2>/dev/null
    mkdir -p /etc/issue.d /run/motd.d
    printf '\n  !!! %s\n\n' "$*" > /etc/issue.d/02-book3go-grubenv.issue
    printf '  !!! %s\n' "$*" > /run/motd.d/02-book3go-grubenv.motd
}
if [ ! -f "$G" ]; then
    shout "NO $G on the stick -- remote next-boot selection cannot work on this stick"
    exit 0
fi
/usr/local/sbin/book3go-cdrom-rw grubenv-clear
mkdir -p /cdrom/results 2>/dev/null
before=$(grub-editenv "$G" list 2>&1); brc=$?
if [ "$brc" != 0 ]; then
    shout "grub-editenv list FAILED (exit $brc) on $G: $before"
    exit 0
fi
if ! echo "$before" | grep -q '^next_entry='; then
    say "found no next_entry (nothing was chosen); size=$(stat -c %s "$G")"
    exit 0
fi
ne=$(echo "$before" | sed -n 's/^next_entry=//p' | head -1)
if [ -z "$ne" ]; then
    say "found next_entry= (empty): GRUB consumed a choice and cleared it itself"
else
    say "found next_entry=$ne STILL SET: GRUB's save_env did not clear it (this boot is entry ${e:-?}) -- clearing from Linux"
fi
grub-editenv "$G" unset next_entry; urc=$?
sync
after=$(grub-editenv "$G" list 2>&1); arc=$?
if [ "$urc" != 0 ] || [ "$arc" != 0 ] || echo "$after" | grep -q '^next_entry=.'; then
    shout "grubenv CLEAR FAILED (unset exit $urc, list exit $arc, now: $(echo "$after" | tr '\n' ' ')). EVERY boot may go to entry ${ne:-?}. Pick at the menu; fix with: sudo book3go-next-boot clear"
    exit 0
fi
say "cleared: unset exit 0, read back [$(echo "$after" | tr '\n' ' ')], size=$(stat -c %s "$G")"
exit 0
GECLEAR
chmod 0755 "$LIVE/usr/local/sbin/book3go-grubenv-clear"
sh -n "$LIVE/usr/local/sbin/book3go-grubenv-clear" && echo "-- $LIVE: book3go-grubenv-clear installed (syntax OK)"
cat > "$LIVE/etc/systemd/system/book3go-grubenv-clear.service" <<'GEUNIT'
[Unit]
Description=Book3 Go: clear a one-shot GRUB next_entry on the stick, and say what was found
DefaultDependencies=no
After=local-fs.target book3go-pstore-save.service
Before=sysinit.target book3go-blind.service

[Service]
Type=oneshot
# Never fatal: a stick that cannot be written must still boot.
ExecStart=-/usr/local/sbin/book3go-grubenv-clear
RemainAfterExit=yes
TimeoutStartSec=30

[Install]
WantedBy=sysinit.target
GEUNIT
mkdir -p "$LIVE/etc/systemd/system/sysinit.target.wants"
ln -sf ../book3go-grubenv-clear.service "$LIVE/etc/systemd/system/sysinit.target.wants/book3go-grubenv-clear.service"
if [ -x "$LIVE/usr/bin/grub-editenv" ]; then
    echo "-- $LIVE: grub-editenv present"
else
    echo "FAIL $LIVE has no /usr/bin/grub-editenv -- book3go-next-boot cannot work" >&2
    exit 1
fi

echo "== 9g0. live stick: early boot state -- ESP fsck (read-only) and EFS md5 (r108) =="
# R108-PLAN section 3 H and M1. Runs on EVERY live boot, entry 0 included,
# before anything remounts /cdrom read-write (pstore-save, grubenv-clear) and
# before any modem test starts. Two read-only measurements:
#   * fsck.fat -n on the stick's FAT: -n never writes. Taken while casper's
#     mount is still read-only, so the kernel's own "dirty while mounted rw"
#     flag cannot be mistaken for a dirty shutdown of the PREVIOUS boot.
#   * md5 of the four EFS partitions by partlabel: modemst1/modemst2 first
#     4 KiB, fsg and fsc whole. Opened with dd if= only (O_RDONLY). If these
#     change across boots on which the modem never ran, EFS change is not
#     caused by the modem.
# Output: /run/book3go/early-state.txt (book3go-efi-bootlog copies it to the
# stick; collect.sh section 02d prints it) plus one kmsg line per item.
cat > "$LIVE/usr/local/sbin/book3go-early-state" <<'EARLYSTATE'
#!/bin/sh
set -u
mkdir -p /run/book3go
F=/run/book3go/early-state.txt
k() { echo "book3go-early-state: $*" > /dev/kmsg 2>/dev/null; echo "$*" >> "$F"; }
: > "$F"
entry=$(sed -n 's/.*book3go\.entry=\([0-9][0-9]*\).*/\1/p' /proc/cmdline | head -1)
k "entry=${entry:-?} uptime=$(cut -d' ' -f1 /proc/uptime)"
src=$(awk '$2 == "/cdrom" {print $1; exit}' /proc/mounts)
opts=$(awk '$2 == "/cdrom" {print $4; exit}' /proc/mounts)
k "cdrom source=${src:-none} opts=${opts:-none}"
if [ -n "$src" ] && command -v fsck.fat >/dev/null 2>&1; then
    out=$(timeout 60 fsck.fat -n "$src" 2>&1); rc=$?
    printf '%s\n' "$out" | sed 's/^/  fsck.fat: /' >> "$F"
    dirty=no; printf '%s\n' "$out" | grep -qi 'dirty' && dirty=yes
    k "fsck.fat -n $src exit=$rc dirty_bit=$dirty mounted_opts=$opts"
else
    k "fsck.fat -n NOT RUN (source=${src:-none}, fsck.fat $(command -v fsck.fat >/dev/null 2>&1 && echo present || echo missing))"
fi
i=0
while [ ! -e /dev/disk/by-partlabel/modemst1 ] && [ $i -lt 20 ]; do i=$((i + 1)); sleep 0.5; done
for p in modemst1 modemst2 fsg fsc; do
    d=/dev/disk/by-partlabel/$p
    if [ ! -e "$d" ]; then k "efs-md5 $p ABSENT ($d)"; continue; fi
    case $p in
        modemst*) what="first4KiB"; h=$(timeout 30 dd if="$d" bs=4096 count=1 status=none 2>/dev/null | md5sum | cut -c1-32) ;;
        *)        what="whole";     h=$(timeout 60 dd if="$d" bs=1M status=none 2>/dev/null | md5sum | cut -c1-32) ;;
    esac
    k "efs-md5 $p $what=$h dev=$(readlink -f "$d") bytes=$(blockdev --getsize64 "$d" 2>/dev/null)"
    # r109 (R109-PLAN): modemst1/2 are also hashed WHOLE (read-only, dd if=),
    # so the boot-to-boot series covers the whole partition, not 4 KiB.
    case $p in modemst*) k "efs-md5 $p whole=$(timeout 60 dd if="$d" bs=1M status=none 2>/dev/null | md5sum | cut -c1-32)" ;; esac
done
exit 0
EARLYSTATE
chmod 0755 "$LIVE/usr/local/sbin/book3go-early-state"
sh -n "$LIVE/usr/local/sbin/book3go-early-state"
cat > "$LIVE/etc/systemd/system/book3go-early-state.service" <<'EARLYUNIT'
[Unit]
Description=Book3 Go: read-only ESP fsck and EFS md5 before anything writes
DefaultDependencies=no
After=local-fs.target systemd-udev-settle.service
Before=sysinit.target book3go-pstore-save.service book3go-grubenv-clear.service book3go-blind.service

[Service]
Type=oneshot
ExecStart=-/usr/local/sbin/book3go-early-state
RemainAfterExit=yes
TimeoutStartSec=180

[Install]
WantedBy=sysinit.target
EARLYUNIT
mkdir -p "$LIVE/etc/systemd/system/sysinit.target.wants"
ln -sf ../book3go-early-state.service "$LIVE/etc/systemd/system/sysinit.target.wants/book3go-early-state.service"
echo "-- $LIVE: book3go-early-state installed and enabled (syntax OK)"

echo "== 9g0b. r109: normal modem start (P2), /cdrom guard, failed units =="
# R109-PLAN P2. GRUB entries 3 and 6 carry book3go.modem=on. The r108 modem
# test ran the only working order (rmtfs -r before remoteproc start, recovery
# off, EFS read-only) from inside collect.sh; this makes that order a boot
# unit so the modem comes up with no test script in the loop:
#   book3go-rmtfs-ro.service   /usr/bin/rmtfs -r -P -v  (-r: EFS writes stay in
#                              RAM; rmtfs.service itself stays masked)
#   book3go-modem.service      book3go-modem start: refuse unless the DT is the
#                              a0800000/no-vmid layout, all four EFS partitions
#                              read ro=1 and rmtfs runs with -r; whole-partition
#                              EFS md5 BEFORE; recovery disabled; pd-mapper
#                              (in-kernel one if present, else userspace); start.
#                              stop (ExecStop, and book3go-safe-reboot calls it
#                              explicitly before its forced reboot): echo stop,
#                              EFS md5 AFTER, EFS=UNCHANGED/CHANGED verdict.
# Record: /run/book3go/modem.txt, kmsg tag "book3go-modem:", and a copy to
# /cdrom/results/modem-<entry>-<stamp>.txt. /run/book3go/modem.started holds
# the remoteproc path once start returned 0 (test-modem-start.sh p2 waits on it).
cat > "$LIVE/usr/local/sbin/book3go-modem" <<'MODEMUP'
#!/bin/sh
# book3go-modem start|stop -- r109 normal modem bring-up (R109-PLAN P2).
set -u
F=/run/book3go/modem.txt
mkdir -p /run/book3go
entry=$(sed -n 's/.*book3go\.entry=\([0-9][0-9]*\).*/\1/p' /proc/cmdline | head -1)
k() { echo "book3go-modem: $*" | tee -a /dev/pmsg0 > /dev/kmsg 2>/dev/null; echo "$(cut -d' ' -f1 /proc/uptime) $*" >> "$F"; }
save() {
    [ -d /cdrom/results ] || return 0
    grep -q ' /cdrom [^ ]* rw[, ]' /proc/mounts || return 0
    cp "$F" "/cdrom/results/modem-${entry:-x}-${STAMP:-$(date -u +%Y%m%dT%H%M%SZ)}-$(cut -c1-8 /proc/sys/kernel/random/boot_id 2>/dev/null).txt" 2>/dev/null; sync
}
efs() {   # efs <before|after>: whole-partition md5, O_RDONLY only
    for p in modemst1 modemst2 fsg fsc; do
        d=/dev/disk/by-partlabel/$p
        if [ ! -e "$d" ]; then k "efs-md5 $1 $p ABSENT"; echo "$p ABSENT"; continue; fi
        h=$(timeout 60 dd if="$d" bs=1M status=none 2>/dev/null | md5sum | cut -c1-32)
        k "efs-md5 $1 $p whole=$h"; echo "$p $h"
    done
}
rproc() {
    for r in /sys/class/remoteproc/remoteproc*; do
        case "$(cat "$r/firmware" 2>/dev/null)" in *qcmpss*) echo "$r"; return 0 ;; esac
    done
    return 1
}
case "${1:-}" in
start)
    STAMP=$(date -u +%Y%m%dT%H%M%SZ); echo "$STAMP" > /run/book3go/modem.stamp
    : > "$F"; rm -f /run/book3go/modem.started
    k "start entry=${entry:-?} $(grep -o 'book3go.modem=[a-z]*' /proc/cmdline)"
    reg=$(for n in /sys/firmware/devicetree/base/reserved-memory/rmtfs@*; do od -An -tx1 "$n/reg" 2>/dev/null | tr -d ' \n'; done)
    vm=$(ls /sys/firmware/devicetree/base/reserved-memory/rmtfs@*/qcom,vmid 2>/dev/null | wc -l)
    k "dt rmtfs reg=$reg vmid_props=$vm (want 00000000a08000000000000000300000, 0)"
    if [ "$reg" != 00000000a08000000000000000300000 ] || [ "$vm" != 0 ]; then k "REFUSE: DT is not the a0800000/no-vmid layout"; save; exit 1; fi
    i=0; while [ ! -e /dev/disk/by-partlabel/fsc ] && [ $i -lt 40 ]; do i=$((i + 1)); sleep 0.5; done
    for p in modemst1 modemst2 fsg fsc; do
        d=/dev/disk/by-partlabel/$p; ro=$(blockdev --getro "$d" 2>/dev/null || echo "?")
        k "gate $p dev=$(readlink -f "$d") ro=$ro"
        [ "$ro" = 1 ] || { k "REFUSE: $p is not read-only (ro=$ro); modem not started"; save; exit 1; }
    done
    efs before > /run/book3go/efs-before.txt
    R=$(rproc) || { k "REFUSE: no remoteproc with qcmpss7280.mbn"; save; exit 1; }
    [ -w /sys/module/remoteproc/parameters/recovery_disabled ] && echo 1 > /sys/module/remoteproc/parameters/recovery_disabled
    mountpoint -q /sys/kernel/debug || mount -t debugfs none /sys/kernel/debug 2>/dev/null
    N=$(basename "$R")
    [ -w "/sys/kernel/debug/remoteproc/$N/recovery" ] && echo disabled > "/sys/kernel/debug/remoteproc/$N/recovery"
    k "recovery: param=$(cat /sys/module/remoteproc/parameters/recovery_disabled 2>/dev/null) debugfs=$(cat /sys/kernel/debug/remoteproc/$N/recovery 2>/dev/null)"
    if ls -d /sys/bus/platform/drivers/qcom_pd_mapper/*pd-mapper* >/dev/null 2>&1 || grep -q '^qcom_pd_mapper ' /proc/modules; then
        k "pd-mapper: in-kernel qcom_pd_mapper present; userspace pd-mapper not started"
    elif [ -x /usr/bin/pd-mapper ]; then
        /usr/bin/pd-mapper > /run/book3go/pd-mapper.log 2>&1 &
        echo $! > /run/book3go/pd-mapper.pid; sleep 1
        k "pd-mapper: userspace pid=$(cat /run/book3go/pd-mapper.pid) alive=$(kill -0 "$(cat /run/book3go/pd-mapper.pid)" 2>/dev/null && echo yes || echo no)"
    else k "pd-mapper: none available"; fi
    rp=$(pgrep -x rmtfs | tr '\n' ' ')
    argv=$(for p in $rp; do tr '\0' ' ' < /proc/$p/cmdline; done)
    k "rmtfs pids=[$rp] argv=[$argv]"
    case " $argv " in *" -r "*) ;; *) k "REFUSE: rmtfs is not running with -r"; save; exit 1 ;; esac
    k "state before=$(cat "$R/state") -- writing start"
    echo start > "$R/state"; rc=$?
    k "start rc=$rc state=$(cat "$R/state")"
    [ "$rc" = 0 ] && echo "$R" > /run/book3go/modem.started
    save; exit 0 ;;
stop)
    STAMP=$(cat /run/book3go/modem.stamp 2>/dev/null)
    if R=$(rproc); then
        st=$(cat "$R/state")
        k "stop: state before=$st"
        if [ "$st" = running ]; then echo stop > "$R/state"; k "stop rc=$? state=$(cat "$R/state")"; fi
    fi
    [ -f /run/book3go/pd-mapper.pid ] && kill "$(cat /run/book3go/pd-mapper.pid)" 2>/dev/null
    if [ -f /run/book3go/efs-before.txt ]; then
        efs after > /run/book3go/efs-after.txt
        if cmp -s /run/book3go/efs-before.txt /run/book3go/efs-after.txt; then k "EFS=UNCHANGED (whole-partition md5, 4 partitions)"
        else k "EFS=CHANGED"; diff /run/book3go/efs-before.txt /run/book3go/efs-after.txt >> "$F"; fi
    else k "EFS gate: no before-hash (the modem was not started this boot)"; fi
    save; exit 0 ;;
watch)
    # r110 M0-2: the modem now runs on entry 0 for hours, not a 20-min test.
    # Every 120 s: all four EFS partitions still ro=1, whole-partition md5
    # still equal to the before-hash, rmtfs still -r. Any violation: SAFETY
    # FAIL line (kmsg + pmsg + modem.txt), stop the modem, save the record.
    # Read-only: blockdev --getro and dd if= only.
    [ -f /run/book3go/modem.started ] || { k "watch: modem not started; nothing to guard"; exit 0; }
    STAMP=$(cat /run/book3go/modem.stamp 2>/dev/null)
    n=0
    while :; do
        sleep 120; n=$((n + 1))
        R=$(rproc) || { k "watch: remoteproc vanished"; exit 0; }
        [ "$(cat "$R/state" 2>/dev/null)" = running ] || { k "watch #$n: state=$(cat "$R/state" 2>/dev/null); guard ends"; save; exit 0; }
        bad=""
        for p in modemst1 modemst2 fsg fsc; do
            ro=$(blockdev --getro "/dev/disk/by-partlabel/$p" 2>/dev/null || echo "?")
            [ "$ro" = 1 ] || bad="$bad $p:ro=$ro"
        done
        argv=$(for q in $(pgrep -x rmtfs); do tr '\0' ' ' < /proc/$q/cmdline; done)
        case " $argv " in *" -r "*) ;; *) bad="$bad rmtfs-without-r[$argv]" ;; esac
        efs now > /run/book3go/efs-now.txt
        cmp -s /run/book3go/efs-before.txt /run/book3go/efs-now.txt || bad="$bad EFS-md5-changed"
        if [ -n "$bad" ]; then
            k "SAFETY FAIL watch #$n:$bad -- stopping the modem"
            diff /run/book3go/efs-before.txt /run/book3go/efs-now.txt >> "$F" 2>&1
            "$0" stop
            exit 1
        fi
        [ $((n % 15)) = 1 ] && k "watch #$n OK (ro=1 x4, EFS md5 unchanged, rmtfs -r)"
    done ;;
efs)
    # book3go-modem efs [label]: print the four whole-partition md5s now.
    efs "${2:-now}"; exit 0 ;;
*) echo "usage: book3go-modem start|stop|watch|efs [label]" >&2; exit 2 ;;
esac
MODEMUP
chmod 0755 "$LIVE/usr/local/sbin/book3go-modem"
sh -n "$LIVE/usr/local/sbin/book3go-modem"
cat > "$LIVE/etc/systemd/system/book3go-rmtfs-ro.service" <<'RMTFSRO'
[Unit]
Description=Book3 Go: rmtfs READ-ONLY (-r) for the r109 modem entries
ConditionKernelCommandLine=book3go.modem=on
After=systemd-udev-settle.service book3go-early-state.service
Before=book3go-modem.service

[Service]
ExecStart=/usr/bin/rmtfs -r -P -v
Restart=no

[Install]
WantedBy=multi-user.target
RMTFSRO
cat > "$LIVE/etc/systemd/system/book3go-modem.service" <<'MODEMUNIT'
[Unit]
Description=Book3 Go: start the modem (pd-mapper, rmtfs -r, recovery off, EFS gate)
ConditionKernelCommandLine=book3go.modem=on
Requires=book3go-rmtfs-ro.service
After=book3go-rmtfs-ro.service book3go-early-state.service book3go-cdrom-guard.service local-fs.target
Before=book3go-blind.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStartPre=/bin/sleep 3
ExecStart=/usr/local/sbin/book3go-modem start
ExecStop=/usr/local/sbin/book3go-modem stop
TimeoutStartSec=180
TimeoutStopSec=60

[Install]
WantedBy=multi-user.target
MODEMUNIT
cat > "$LIVE/etc/systemd/system/book3go-modem-guard.service" <<'MODEMGUARD'
[Unit]
Description=Book3 Go: EFS/rmtfs safety watch while the modem runs (stops it on any change)
ConditionKernelCommandLine=book3go.modem=on
Requires=book3go-modem.service
After=book3go-modem.service

[Service]
Type=simple
ExecStart=/usr/local/sbin/book3go-modem watch
Restart=no

[Install]
WantedBy=multi-user.target
MODEMGUARD
mkdir -p "$LIVE/etc/systemd/system/multi-user.target.wants"
ln -sf ../book3go-modem-guard.service "$LIVE/etc/systemd/system/multi-user.target.wants/book3go-modem-guard.service"
ln -sf ../book3go-rmtfs-ro.service "$LIVE/etc/systemd/system/multi-user.target.wants/book3go-rmtfs-ro.service"
ln -sf ../book3go-modem.service "$LIVE/etc/systemd/system/multi-user.target.wants/book3go-modem.service"
echo "-- $LIVE: book3go-modem + book3go-rmtfs-ro installed (book3go.modem=on only; syntax OK)"
# r111 (installed-overlay/CHANGES.md steps 1-3): the installed system needs the
# same modem stack; the r110 install carried none of it because this block
# wrote $LIVE only. Copy the bytes just written (not a second heredoc, so the
# two trees cannot drift) plus the same three wants links. All three units are
# gated on book3go.modem=on, so the installed default entry is unchanged; only
# the GRUB book3go-modem / book3go-full entries (section 9v2) turn it on.
if [ -d "$INST" ]; then
    install -D -m 0755 "$LIVE/usr/local/sbin/book3go-modem" "$INST/usr/local/sbin/book3go-modem"
    mkdir -p "$INST/etc/systemd/system/multi-user.target.wants"
    for u in book3go-rmtfs-ro.service book3go-modem.service book3go-modem-guard.service; do
        install -m 0644 "$LIVE/etc/systemd/system/$u" "$INST/etc/systemd/system/$u"
        ln -sfn "../$u" "$INST/etc/systemd/system/multi-user.target.wants/$u"
    done
    cmp -s "$LIVE/usr/local/sbin/book3go-modem" "$INST/usr/local/sbin/book3go-modem" \
        && echo "-- $INST: book3go-modem + 3 units + wants links (same bytes as $LIVE)" \
        || { echo "FAIL $INST: book3go-modem differs from $LIVE" >&2; exit 1; }
fi

# R109-PLAN infra: /cdrom rw remounts and the shutdown remount-ro go on record.
# book3go-cdrom-rw <who> is the logged remount used by the boot helpers.
# book3go-cdrom-guard logs the /cdrom mount state after the boot's remounters,
# and at shutdown (ExecStop) runs `sync; mount -o remount,ro /cdrom` with its
# exit code and the /proc/mounts line to /dev/kmsg. /cdrom is read-only by
# then, so the persistent copy is made NEXT boot: pstore keeps the kmsg lines
# and book3go-efi-bootlog copies them into /cdrom/results/efi-*.txt.
cat > "$LIVE/usr/local/sbin/book3go-cdrom-rw" <<'CDRW'
#!/bin/sh
# book3go-cdrom-rw <who>: remount /cdrom rw; log who, the exit code and the
# resulting mount line to /dev/kmsg (r109, R109-PLAN infra).
mount -o remount,rw /cdrom 2>/dev/null; rc=$?
echo "book3go-cdrom: remount,rw by ${1:-?} exit=$rc now=[$(grep ' /cdrom ' /proc/mounts)]" | tee -a /dev/pmsg0 > /dev/kmsg 2>/dev/null
exit $rc
CDRW
chmod 0755 "$LIVE/usr/local/sbin/book3go-cdrom-rw"
sh -n "$LIVE/usr/local/sbin/book3go-cdrom-rw"
cat > "$LIVE/usr/local/sbin/book3go-cdrom-guard" <<'CDGUARD'
#!/bin/sh
set -u
k() { echo "book3go-cdrom: $*" | tee -a /dev/pmsg0 > /dev/kmsg 2>/dev/null; }
case "${1:-}" in
start)
    k "boot state: $(grep ' /cdrom ' /proc/mounts)"
    if [ -d /cdrom/results ] && grep -q ' /cdrom [^ ]* rw[, ]' /proc/mounts; then
        echo "$(date -u +%FT%TZ) entry=$(sed -n 's/.*book3go\.entry=\([0-9]*\).*/\1/p' /proc/cmdline) rw: $(grep ' /cdrom ' /proc/mounts)" >> /cdrom/results/cdrom-mounts.log 2>/dev/null
        sync
    fi
    exit 0 ;;
stop)
    k "shutdown: before=[$(grep ' /cdrom ' /proc/mounts)]"
    [ -d /cdrom/results ] && echo "$(date -u +%FT%TZ) shutdown remount-ro follows" >> /cdrom/results/cdrom-mounts.log 2>/dev/null
    sync; mount -o remount,ro /cdrom; rc=$?
    k "shutdown: sync; mount -o remount,ro /cdrom exit=$rc after=[$(grep ' /cdrom ' /proc/mounts)]"
    exit 0 ;;
esac
CDGUARD
chmod 0755 "$LIVE/usr/local/sbin/book3go-cdrom-guard"
sh -n "$LIVE/usr/local/sbin/book3go-cdrom-guard"
cat > "$LIVE/etc/systemd/system/book3go-cdrom-guard.service" <<'CDGUNIT'
[Unit]
Description=Book3 Go: log /cdrom rw state; remount it read-only (logged) at shutdown
After=local-fs.target book3go-pstore-save.service book3go-grubenv-clear.service
Before=book3go-blind.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/sbin/book3go-cdrom-guard start
ExecStop=/usr/local/sbin/book3go-cdrom-guard stop

[Install]
WantedBy=multi-user.target
CDGUNIT
ln -sf ../book3go-cdrom-guard.service "$LIVE/etc/systemd/system/multi-user.target.wants/book3go-cdrom-guard.service"

# R109-PLAN: failed units on EVERY boot, entry 0 included (collect.sh does not
# run by itself there). 120 s after multi-user, one file on the stick.
cat > "$LIVE/usr/local/sbin/book3go-failed-units" <<'FAILEDU'
#!/bin/sh
sleep 120
e=$(sed -n 's/.*book3go\.entry=\([0-9]*\).*/\1/p' /proc/cmdline)
/usr/local/sbin/book3go-cdrom-rw failed-units || exit 0
mkdir -p /cdrom/results
f=/cdrom/results/failed-units-${e:-x}-$(date -u +%Y%m%dT%H%M%SZ)-$(cut -c1-8 /proc/sys/kernel/random/boot_id 2>/dev/null).txt
{ echo "entry=${e:-x} uptime=$(cut -d' ' -f1 /proc/uptime)"
  systemctl list-units --state=failed --no-pager --plain --no-legend
} > "$f" 2>&1
n=$(grep -cE '\.(service|mount|socket|target|timer|device|scope|path|swap) ' "$f")
echo "book3go-failed-units: $n failed -> $f" > /dev/kmsg 2>/dev/null
sync
FAILEDU
chmod 0755 "$LIVE/usr/local/sbin/book3go-failed-units"
sh -n "$LIVE/usr/local/sbin/book3go-failed-units"
cat > "$LIVE/etc/systemd/system/book3go-failed-units.service" <<'FUUNIT'
[Unit]
Description=Book3 Go: record failed units 120 s into every boot
After=multi-user.target book3go-cdrom-guard.service

[Service]
Type=simple
ExecStart=-/usr/local/sbin/book3go-failed-units

[Install]
WantedBy=multi-user.target
FUUNIT
ln -sf ../book3go-failed-units.service "$LIVE/etc/systemd/system/multi-user.target.wants/book3go-failed-units.service"
echo "-- $LIVE: book3go-cdrom-guard, book3go-cdrom-rw, book3go-failed-units installed (syntax OK)"

echo "== 9g1. capture EFI state and arm BootNext for experimental boots =="
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    cat > "$R/usr/local/sbin/book3go-efi-bootlog" <<'EFILOG'
#!/bin/sh
# Save the firmware's current EFI boot state for this live boot.
set -u
OUT=/cdrom/results
entry=$(sed -n 's/.*book3go\.entry=\([0-9][0-9]*\).*/\1/p' /proc/cmdline | head -1)
stamp=$(date -u +%Y%m%dT%H%M%SZ)
mkdir -p "$OUT" 2>/dev/null || exit 0
# r110: the clock restarts near the same value every boot (r109: five entry-0
# boots, three files). The boot_id prefix makes the name unique per boot.
bid=$(cut -c1-8 /proc/sys/kernel/random/boot_id 2>/dev/null)
file="$OUT/efi-${entry:-unknown}-${stamp}-${bid:-nobootid}.txt"
{
    echo "timestamp=$stamp entry=${entry:-unknown} boot_id=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)"
    if command -v efibootmgr >/dev/null 2>&1; then
        efibootmgr -v
        echo "efibootmgr_exit=$?"
    else
        echo "ERROR: efibootmgr is missing"
    fi
    # r108: what asked for the reboot that led HERE. safe-reboot runs with
    # /cdrom already read-only, so its record only exists in the previous
    # boot's pstore console ring (Storage=none keeps it in /sys/fs/pstore).
    echo; echo "== previous boot's reboot trigger (BOOK3GO-REBOOT / safe-reboot lines in pstore)"
    found=0
    # r110: userspace kmsg lines are level 4 and kernel.printk=4 (55-console-
    # messages.conf) keeps them off the console, so console-ramoops never had
    # them (r109: no shutdown exit code anywhere). The helpers now also write
    # /dev/pmsg0 (pmsg-size 0x20000 in the DT); pmsg-ramoops-0 is read here.
    for p in /sys/fs/pstore/pmsg-ramoops* /sys/fs/pstore/console-ramoops* /sys/fs/pstore/dmesg-ramoops*; do
        [ -f "$p" ] || continue
        grep -aE 'BOOK3GO-REBOOT|book3go-safe-reboot|book3go-next-boot|book3go-cdrom:|book3go-modem:|book3go-suspend:' "$p" 2>/dev/null | tail -60 | sed "s|^|  $(basename "$p"): |"
        found=1
    done
    [ "$found" = 1 ] || echo "  (no pstore record on this boot -- the previous reboot left no console ring)"
    echo; echo "== last requests on the stick (reboot-requests.log)"
    tail -n 6 "$OUT/reboot-requests.log" 2>/dev/null || echo "  (none)"
    echo; echo "== early boot state (book3go-early-state: /cdrom mount, fsck.fat -n, EFS md5)"
    cat /run/book3go/early-state.txt 2>/dev/null || echo "  (missing: book3go-early-state did not run)"
} > "$file" 2>&1
sync
echo "book3go-efi-bootlog: saved $file" > /dev/kmsg 2>/dev/null
exit 0
EFILOG
    chmod 0755 "$R/usr/local/sbin/book3go-efi-bootlog"
    cat > "$R/etc/systemd/system/book3go-efi-bootlog.service" <<'EFILOGUNIT'
[Unit]
Description=Book3 Go: record efibootmgr state for this boot
After=local-fs.target book3go-efivars.service
Before=book3go-arm-bootnext.service book3go-blind.service
ConditionPathExists=/cdrom/boot/grub/grubenv

[Service]
Type=oneshot
ExecStart=-/usr/local/sbin/book3go-efi-bootlog
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EFILOGUNIT
    mkdir -p "$R/etc/systemd/system/multi-user.target.wants"
    ln -sf ../book3go-efi-bootlog.service "$R/etc/systemd/system/multi-user.target.wants/book3go-efi-bootlog.service"

    cat > "$R/usr/local/sbin/book3go-arm-bootnext" <<'BOOTNEXT'
#!/bin/sh
# Firmware may otherwise choose Windows after an experimental reboot. Preserve
# the current USB EFI option for exactly the next boot, using its live ID.
set -u
OUT=/cdrom/results
mkdir -p "$OUT" 2>/dev/null
entry=$(sed -n 's/.*book3go\.entry=\([0-9][0-9]*\).*/\1/p' /proc/cmdline | head -1)
log() {
    msg="$(date -u +%FT%TZ) entry=${entry:-unknown} book3go-arm-bootnext: $*"
    echo "$msg" > /dev/kmsg 2>/dev/null
    [ -d "$OUT" ] && echo "$msg" >> "$OUT/bootnext.log" 2>/dev/null
}
if ! command -v efibootmgr >/dev/null 2>&1; then
    log "FAIL efibootmgr missing"
    exit 1
fi
before=$(efibootmgr -v 2>&1); rc=$?
current=$(printf '%s\n' "$before" | sed -n 's/^BootCurrent: *//p' | head -1 | tr '[:lower:]' '[:upper:]')
case "$current" in
    [0-9A-F][0-9A-F][0-9A-F][0-9A-F]) ;;
    *) log "FAIL cannot parse BootCurrent (exit=$rc): $(echo "$before" | tr '\n' ' ')"; exit 1 ;;
esac
setout=$(efibootmgr -n "$current" 2>&1); src=$?
sync
after=$(efibootmgr -v 2>&1); arc=$?
next=$(printf '%s\n' "$after" | sed -n 's/^BootNext: *//p' | head -1 | tr '[:lower:]' '[:upper:]')
log "current=$current set_exit=$src set_output=[$(echo "$setout" | tr '\n' ' ')] read_exit=$arc readback=${next:-empty}"
if [ "$src" -ne 0 ] || [ "$arc" -ne 0 ] || [ "$next" != "$current" ]; then
    log "FAIL BootNext read-back did not match BootCurrent=$current"
    exit 1
else
    log "OK BootNext=$next"
fi
exit 0
BOOTNEXT
    chmod 0755 "$R/usr/local/sbin/book3go-arm-bootnext"
    cat > "$R/etc/systemd/system/book3go-arm-bootnext.service" <<'BOOTNEXTUNIT'
[Unit]
Description=Book3 Go: keep the next experimental reboot on this USB boot option
After=book3go-efivars.service book3go-efi-bootlog.service
Before=book3go-blind.service
ConditionKernelCommandLine=book3go.blind

[Service]
Type=oneshot
ExecStart=-/usr/local/sbin/book3go-arm-bootnext
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
BOOTNEXTUNIT
    ln -sf ../book3go-arm-bootnext.service "$R/etc/systemd/system/multi-user.target.wants/book3go-arm-bootnext.service"

    sh -n "$R/usr/local/sbin/book3go-efi-bootlog"
    sh -n "$R/usr/local/sbin/book3go-arm-bootnext"
    echo "-- $R: EFI boot log and BootNext read-back helpers installed (syntax OK)"
done

cat > "$LIVE/usr/local/sbin/book3go-safe-reboot" <<'SAFEREBOOT'
#!/bin/sh
# Re-arm the current USB EFI option at the last possible moment, flush result
# files, put the FAT stick down read-only, then force-reboot. Firmware has
# restored BootOrder after earlier boots, so the early blind-service arm is not
# enough; fail closed if the final BootNext read-back fails.
set -u
# r108 (R108-PLAN H): every step is logged with its exit code, on success too.
# r107 had a dirty FAT on every boot and nothing proved this remount had run.
# The trigger and firmware boot state go to /dev/kmsg with the BOOK3GO-REBOOT
# tag; pstore carries them and book3go-efi-bootlog prints them next boot.
k() { echo "book3go-safe-reboot: $*" | tee -a /dev/pmsg0 > /dev/kmsg 2>/dev/null; }
k "start trigger=blind-unit-ExecStopPost service_result=${SERVICE_RESULT:-?} exit_code=${EXIT_CODE:-?} exit_status=${EXIT_STATUS:-?} ppid=$PPID"
echo "BOOK3GO-REBOOT trigger=book3go-safe-reboot service_result=${SERVICE_RESULT:-?} exit_status=${EXIT_STATUS:-?} efi=[$(efibootmgr 2>&1 | grep -E '^Boot(Current|Next|Order)' | tr '\n' ' ')]" | tee -a /dev/pmsg0 > /dev/kmsg 2>/dev/null
# r109 (R109-PLAN P2): a modem started by book3go-modem.service is stopped
# cleanly (echo stop, EFS md5 after) BEFORE the forced reboot, which would
# otherwise skip every unit's ExecStop.
if systemctl is-active -q book3go-modem.service 2>/dev/null; then
    timeout 300 systemctl stop book3go-modem.service; k "modem unit stop exit=$? state=$(systemctl is-active book3go-modem.service 2>&1)"
fi
# r109 (R109-PLAN infra): the return reboot of every test boot goes on record
# on the stick too (it is still rw here), not only in kmsg/pstore.
E=$(sed -n 's/.*book3go\.entry=\([0-9][0-9]*\).*/\1/p' /proc/cmdline | head -1)
who="trigger=book3go-safe-reboot target=BootNext-USB(grub default 0) from_entry=${E:-?} service_result=${SERVICE_RESULT:-?} exit_status=${EXIT_STATUS:-?}"
efi=$(efibootmgr 2>&1 | grep -E '^Boot(Current|Next|Order)' | tr '\n' ' ')
# r110: collect.sh already put /cdrom read-only on blind boots, so the r109
# append failed silently for entries 2, 5 and 7. Remount rw (logged) first.
/usr/local/sbin/book3go-cdrom-rw safe-reboot >/dev/null 2>&1; wrc=$?
{ echo "$(date -u +%FT%TZ) $who boot_id=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)"; echo "  efibootmgr before reboot: $efi"; } >> /cdrom/results/reboot-requests.log 2>/dev/null; lrc=$?
k "BOOK3GO-REBOOT $who rw_exit=$wrc reboot-requests.log append exit=$lrc"
k "syncing before remount; opts before=$(awk '$2 == "/cdrom" {print $4; exit}' /proc/mounts)"
sync
mount -o remount,ro /cdrom; rrc=$?
opts=$(awk '$2 == "/cdrom" {print $4; exit}' /proc/mounts)
k "remount,ro exit=$rrc opts=$opts"
if [ "$rrc" != 0 ]; then
    k "FAIL remount /cdrom read-only; not rebooting"
    exit 1
fi
case ",$opts," in
    *,ro,*) ;;
    *) echo "book3go-safe-reboot: FAIL /cdrom still writable ($opts); not rebooting" | tee -a /dev/pmsg0 > /dev/kmsg 2>/dev/null; exit 1 ;;
esac
sync
if [ ! -x /usr/local/sbin/book3go-arm-bootnext ]; then
    echo "book3go-safe-reboot: FAIL USB BootNext helper missing; refusing reboot" | tee -a /dev/pmsg0 > /dev/kmsg 2>/dev/null
    exit 1
fi
if ! /usr/local/sbin/book3go-arm-bootnext; then
    echo "book3go-safe-reboot: FAIL USB BootNext final arm; refusing reboot" | tee -a /dev/pmsg0 > /dev/kmsg 2>/dev/null
    exit 1
fi
echo "BOOK3GO-REBOOT final efi=[$(efibootmgr 2>&1 | grep -E '^Boot(Current|Next|Order)' | tr '\n' ' ')]" | tee -a /dev/pmsg0 > /dev/kmsg 2>/dev/null
echo "book3go-safe-reboot: /cdrom is read-only and USB BootNext read back; rebooting" | tee -a /dev/pmsg0 > /dev/kmsg 2>/dev/null
exec /sbin/reboot -f
SAFEREBOOT
chmod 0755 "$LIVE/usr/local/sbin/book3go-safe-reboot"
sh -n "$LIVE/usr/local/sbin/book3go-safe-reboot"
echo "-- $LIVE: read-only remount is required before blind reboot (syntax OK)"

echo "== 9s. efivarfs: mount it once the uefisecapp backend is up =="
# On this firmware EFI variables exist ONLY through the TZ app qcom.tz.uefisecapp
# (qseecom). Round 82: qcom_scm skipped qseecom because samsung,galaxybook3go
# was not in qcom_scm_qseecom_allowlist -> 0 efivars -> efibootmgr failed ->
# curtin would abort. The allowlist now carries the board, but the uefisecapp
# client probes asynchronously, so PID1's own early efivarfs mount can race it
# and lose silently. This unit retries the mount for up to 30 s.
for R in "$LIVE" "$INST"; do
    cat > "$R/usr/local/sbin/book3go-efivars" <<'EFIVARS'
#!/bin/sh
# Mount efivarfs once efivar ops exist (uefisecapp registers them asynchronously).
mountpoint -q /sys/firmware/efi/efivars && { echo "book3go-efivars: already mounted"; exit 0; }
i=0
while [ $i -lt 60 ]; do
    if mount -t efivarfs efivarfs /sys/firmware/efi/efivars 2>/dev/null; then
        echo "book3go-efivars: mounted after $((i / 2)) s ($(ls /sys/firmware/efi/efivars | wc -l) variables)"
        exit 0
    fi
    i=$((i + 1)); sleep 0.5
done
echo "book3go-efivars: efivarfs still unmountable after 30 s -- check dmesg for qseecom / uefisecapp"
exit 0
EFIVARS
    chmod 0755 "$R/usr/local/sbin/book3go-efivars"
    cat > "$R/etc/systemd/system/book3go-efivars.service" <<'UNIT'
[Unit]
Description=Book3 Go: mount efivarfs once the TZ uefisecapp backend is registered
DefaultDependencies=no
After=systemd-modules-load.service
Before=sysinit.target

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/book3go-efivars
RemainAfterExit=yes

[Install]
WantedBy=sysinit.target
UNIT
    mkdir -p "$R/etc/systemd/system/sysinit.target.wants"
    ln -sf ../book3go-efivars.service "$R/etc/systemd/system/sysinit.target.wants/book3go-efivars.service"
    echo "-- $R: book3go-efivars.service installed"
done

echo "== 9w. bluetooth: pairable and discoverable by default =="
# Bluetooth now actually works -- the controller comes up UP RUNNING with its
# own address from the DPP partition, and a live scan found ~25 real
# over-the-air devices. That proved the RX path end to end. It did not prove
# the OTHER direction: bluetoothctl show reported Pairable: no and
# Discoverable: no, both BlueZ defaults. Neither blocks scanning or this
# laptop initiating a connection -- they block a peer trying to pair TO this
# laptop, which is the direction a real user actually wants on first boot.
#
# Config-only, no kernel/DT/firmware risk -- unlike book3go-bdaddr.service,
# which stays off the earliest boot path deliberately because an earlier
# version could wedge it. This just edits what bluetoothd reads at startup.
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    d="$R/etc/bluetooth"
    mkdir -p "$d"
    f="$d/main.conf"
    [ -f "$f" ] || : > "$f"
    grep -q '^\[General\]' "$f" || printf '\n[General]\n' >> "$f"
    grep -qE "^Pairable[[:space:]]*=" "$f" || sed -i '/^\[General\]/a Pairable = true' "$f"
    grep -q '^\[Policy\]' "$f" || printf '\n[Policy]\n' >> "$f"
    grep -qE "^AutoEnable[[:space:]]*=" "$f" || sed -i '/^\[Policy\]/a AutoEnable=true' "$f"
    echo "-- $R: $f"
    grep -A1 -E '^\[General\]|^\[Policy\]' "$f" | sed 's/^/   /'
done

echo
echo "== 9v. installed system must keep the display freeze =="
# curtin's get_carryover_params() copies only the cmdline tokens AFTER '---'
# (plus console=) into the installed /etc/default/grub. Everything that keeps
# this machine from black-screening -- module_blacklist=msm, the two
# initcall_blacklist entries, clk_ignore_unused, pd_ignore_unused -- sits
# BEFORE '---' in every GRUB entry, so the installed system would boot without
# any of it and reproduce README 3.5x's "framebuffer lost" on its first boot.
#
# GRUB_CMDLINE_LINUX is not touched by curtin (only ..._DEFAULT is), and
# /etc/default/grub.d/*.cfg is sourced by grub-mkconfig. This drop-in is the
# deterministic fix; it does not depend on which GRUB entry the installer
# happened to be booted from.
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    mkdir -p "$R/etc/default/grub.d"
    cat > "$R/etc/default/grub.d/10-book3go.cfg" <<'GRUBD'
# Installed by fix_rootfs.sh section 9v. Galaxy Book3 Go display freeze.
#
# For forty rounds this file kept the display controller and dispcc out of the
# kernel, because dispcc's probe reprograms DISP_CC_PLL0 under the firmware's
# live scanout and clk_disable_unused gates the DPU's memory-fetch clock --
# either one a black screen with nothing readable. r91 removed the reason: the
# eDP panel came up under Linux end to end, so the guards came out with the
# bring-up, exactly as this comment always said they should.
#
# What stays is clk_ignore_unused and pd_ignore_unused. Those are not about the
# display: they keep clocks and power domains that no driver claims yet from
# being gated out from under firmware and the DSPs.
# curtin carries only console= and the tokens after --- into the target, so the
# hang-to-panic knobs (round 82: nmi_watchdog=panic is the boot spelling; the
# sysctl name is not a boot parameter) must be re-added here too.
# Round 92: same as GRUB entry 0. dispcc is no longer blocked and msm runs its
# full KMS path -- r91 proved the eDP panel comes up (README 3.95), so the
# installed system drives the display itself.
GRUB_CMDLINE_LINUX="$GRUB_CMDLINE_LINUX clk_ignore_unused pd_ignore_unused nmi_watchdog=panic softlockup_panic=1 hung_task_panic=1 panic=20"
# Installed system: grub-reboot needs a saved default. /etc/default/grub has
# GRUB_DEFAULT=0; this drop-in is sourced after it and overrides it. The saved
# entry is set to 0 with grub-set-default 0, so normal boots are unchanged.
GRUB_DEFAULT=saved
GRUBD
    echo "-- $R: /etc/default/grub.d/10-book3go.cfg"
done
# r111: the four GRUB_DEFAULT=saved lines above are byte-for-byte the tail of
# installed-overlay/etc/default/grub.d/10-book3go.cfg (CHANGES.md step 7), so
# the generated file equals the laptop's (md5 bc69a5f7e2e2d82160e713c5c3833edc).
# With no saved_entry in a fresh grubenv GRUB falls back to entry 0, so a new
# install boots exactly as before. Timeout and the hidden menu: unchanged.

echo
echo "== 9v2. installed GRUB: one-shot book3go-modem / book3go-full entries (r111) =="
# CHANGES.md steps 6 and 14 wrote two static files on the laptop (40_custom,
# 42_book3go) with the kernel version and the LVM root spelled out. An image
# cannot know either, so one generator (grub-42_book3go -> /etc/grub.d/
# 42_book3go) emits both entries at update-grub time from the same variables
# 10_linux uses; 40_custom stays stock. The DTBs come from the
# linux-dtb-galaxybook3go package (step7.sh 7b, /boot/dtbs/), which the
# late-command installs before its own update-grub.
if [ -d "$INST" ]; then
    install -D -m 0755 "$PORT/grub-42_book3go" "$INST/etc/grub.d/42_book3go"
    sh -n "$INST/etc/grub.d/42_book3go" || { echo "FAIL 42_book3go syntax" >&2; exit 1; }
    echo "-- $INST: /etc/grub.d/42_book3go (book3go-modem, book3go-full)"
fi

echo
echo "== 9w2. internal keyboard is a keyboard, not a tablet pad (r111) =="
# installed-overlay/CHANGES.md step 21 (trial log T8). input_id tags the
# hid-over-i2c 0CF2:9028 keyboard as Keyboard + Tablet + TabletPad, so
# libinput opens it as a PAD and X/Wayland get no keys (console is fine).
# libinput reads the tags of the PARENT inputN node: the first laptop attempt
# matched only event* and failed; input*|event* works (user confirmed).
# The heredoc below is byte-identical to the laptop file
# installed-overlay/etc/udev/rules.d/61-book3go-keyboard.rules
# (md5 cf2c23ec32622f49320195263f7c3dcb; verify 27g checks it in both trees).
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    mkdir -p "$R/etc/udev/rules.d"
    cat > "$R/etc/udev/rules.d/61-book3go-keyboard.rules" <<'UDEV'
# Galaxy Book3 Go internal keyboard (hid-over-i2c 0CF2:9028). Its HID report
# descriptor makes udev's input_id tag it as a tablet + tablet pad as well as a
# keyboard; libinput then opens it as a PAD and Xorg/Wayland get no key events
# (Lubuntu GUI had no keyboard, console was fine). Clear the tablet tags on
# BOTH the inputN parent and the eventN node: libinput reads the parent's tags
# (first attempt cleared only event*, X still said "tagged ... TabletPad").
ACTION!="remove", SUBSYSTEM=="input", KERNEL=="input*|event*", ATTRS{id/vendor}=="0cf2", ATTRS{id/product}=="9028", ENV{ID_INPUT_KEYBOARD}=="1", ENV{ID_INPUT_TABLET}="", ENV{ID_INPUT_TABLET_PAD}=""
UDEV
    echo "-- $R: 61-book3go-keyboard.rules"
done
# r111 (coordinator decision 2026-09-27): panel brightness for the video group
# without pkexec. Byte-identical to installed-overlay/etc/udev/rules.d/
# 62-book3go-backlight.rules (md5 4d3bd4905167994e2f20888d8180879b, verify
# 27l). $INST only; the autoinstall late-command puts sudo users in video.
if [ -d "$INST" ]; then
    mkdir -p "$INST/etc/udev/rules.d"
    cat > "$INST/etc/udev/rules.d/62-book3go-backlight.rules" <<'UDEV'
# Galaxy Book3 Go: let members of "video" set the panel backlight directly
# (LXQt brightness keys otherwise depend on pkexec + an active polkit session).
ACTION=="add", SUBSYSTEM=="backlight", RUN+="/bin/chgrp video /sys/class/backlight/%k/brightness", RUN+="/bin/chmod g+w /sys/class/backlight/%k/brightness"
UDEV
    echo "-- $INST: 62-book3go-backlight.rules"
fi
# r111 (user: "터치패드 건도 이미지에 반영할수있게해", CHANGES.md step 33):
# Fn+F5 sends Ctrl+Meta+F24 (HID 0x70073); X has no keysym on F24. The hwdb
# remaps it to F21 = XF86TouchpadToggle, and book3go-touchpad-toggle flips the
# touchpad with xinput. Both trees. The two heredocs are byte-identical to the
# installed-overlay copies (hwdb md5 8862bf74c721dcf0bc803217a2f0c42b, script
# md5 5eba71ca73090675be1a2e547944f3b7; verify 27k).
# The hwdb is NOT compiled here. Measured in kernelbuild (qemu-aarch64 8.2.2):
# `systemd-hwdb update` in the arm64 chroot exits 0 but writes a 105-byte
# /etc/udev/hwdb.bin with no entries at all, which would shadow the full
# /usr/lib/udev/hwdb.bin (every vendor/keymap lookup empty); `--usr` fails
# with "Function not implemented". Instead: neither tree has /etc/.updated,
# so systemd-hwdb-update.service (ConditionNeedsUpdate=/etc, and
# ConditionDirectoryNotEmpty=|/etc/udev/hwdb.d/) compiles natively at boot,
# before sysinit.target. Installed disk: once (systemd-update-done then
# writes /etc/.updated). Live: every boot. Stale /etc/udev/hwdb.bin and
# /etc/.updated are removed so that this stays true.
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    mkdir -p "$R/etc/udev/hwdb.d" "$R/usr/local/bin"
    cat > "$R/etc/udev/hwdb.d/61-book3go-keyboard.hwdb" <<'HWDB'
# Galaxy Book3 Go internal keyboard (hid-over-i2c 0CF2:9028).
# Fn+F5 (touchpad lock) sends the Windows combo Ctrl+Meta+F24 (HID 0x70073).
# X has no keysym on F24 (keycode 202 is empty), so nothing can bind it.
# Remap F24 -> F21 = KEY_F21 -> X keycode 199 = XF86TouchpadToggle.
# Apply: systemd-hwdb update && /usr/local/sbin/book3go-kbd-retrigger (or reboot)
evdev:input:b0018v0CF2p9028*
 KEYBOARD_KEY_70073=f21
HWDB
    cat > "$R/usr/local/bin/book3go-touchpad-toggle" <<'TPSH'
#!/bin/sh
# Galaxy Book3 Go: toggle the internal touchpad (Fn+F5).
# F5 sends Ctrl+Meta+F24; hwdb 61-book3go-keyboard.hwdb remaps F24 -> F21
# (X keysym XF86TouchpadToggle) and the desktop binds that to this script.
# Works under X11 (xinput). Usage: book3go-touchpad-toggle [on|off|toggle]
PAT='hid-over-i2c 14E5:650E'
[ -n "$DISPLAY" ] || { echo "book3go-touchpad-toggle: no X session (DISPLAY unset); nothing done" >&2; exit 2; }
command -v xinput >/dev/null 2>&1 || { echo "book3go-touchpad-toggle: xinput not installed; nothing done" >&2; exit 2; }
xinput list >/dev/null 2>&1 || { echo "book3go-touchpad-toggle: cannot open X display $DISPLAY; nothing done" >&2; exit 2; }
# disabled (floating) devices are listed as "∼ 7": keep digits only
ids=$(xinput list --id-only 2>/dev/null | tr -cd '0-9\n' | while read -r id; do
  [ -n "$id" ] || continue
  n=$(xinput list --name-only "$id" 2>/dev/null)
  case "$n" in "$PAT Touchpad"|"$PAT Mouse") echo "$id";; esac
done)
[ -n "$ids" ] || { echo "touchpad not found" >&2; exit 1; }
tp=$(for id in $ids; do [ "$(xinput list --name-only "$id")" = "$PAT Touchpad" ] && echo "$id"; done | head -1)
[ -n "$tp" ] || tp=$(echo "$ids" | head -1)
cur=$(xinput list-props "$tp" | awk -F: '/Device Enabled/{gsub(/[ \t]/,"",$2); print $2}')
case "${1:-toggle}" in
  on) want=1;; off) want=0;;
  *) [ "$cur" = 1 ] && want=0 || want=1;;
esac
for id in $ids; do
  if [ "$want" = 1 ]; then xinput enable "$id"; else xinput disable "$id"; fi
done
[ "$want" = 1 ] && msg="Touchpad on" || msg="Touchpad off"
echo "$msg"
# trace every run (tells a failed keypress apart from a failed toggle)
logger -t book3go-touchpad-toggle "$msg (arg=${1:-toggle} was=$cur parent=$(cat /proc/$PPID/comm 2>/dev/null))" 2>/dev/null || true
if command -v notify-send >/dev/null 2>&1; then
  notify-send -t 1500 -i input-touchpad "$msg" 2>/dev/null || true
fi
TPSH
    chmod 0755 "$R/usr/local/bin/book3go-touchpad-toggle"
    rm -f "$R/etc/udev/hwdb.bin" "$R/etc/.updated"
    grep -q '^ConditionNeedsUpdate=/etc$' "$R/usr/lib/systemd/system/systemd-hwdb-update.service" \
        && [ -e "$R/usr/lib/systemd/system/sysinit.target.wants/systemd-hwdb-update.service" ] \
        || { echo "FAIL $R: systemd-hwdb-update.service will not compile the hwdb at boot" >&2; exit 1; }
    # No first-boot race: udev may have probed the keyboard before the boot-time
    # hwdb compile finished, leaving 70073 = F24 for that boot. Re-run the
    # keyboard's udev rules once both are done, before any display manager.
    # Two triggers: inputN carries id/vendor itself, but the eventN node (where
    # 60-evdev.rules applies the hwdb keymap) has it only as device/id/vendor;
    # --attr-match=id/vendor alone would never re-key eventN.
    mkdir -p "$R/etc/systemd/system/multi-user.target.wants"
    cat > "$R/etc/systemd/system/book3go-kbd-retrigger.service" <<'UNIT'
[Unit]
Description=Galaxy Book3 Go: re-apply the keyboard hwdb (Fn+F5) after the boot-time hwdb compile
After=systemd-hwdb-update.service systemd-udev-trigger.service
Before=display-manager.service graphical.target
ConditionPathExists=/etc/udev/hwdb.d/61-book3go-keyboard.hwdb

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/sbin/book3go-kbd-retrigger
ExecStart=/usr/bin/udevadm settle

[Install]
WantedBy=multi-user.target
UNIT
    # r141 (CHANGES §135): udevadm 259 rejects attribute names with '/' in
    # --attr-match ("id/vendor is not a valid key name"), so the unit failed on
    # every boot. The helper picks every input device whose id/vendor is 0cf2 and
    # triggers it with --parent-match, which also covers its eventN children.
    mkdir -p "$R/usr/local/sbin"
    cat > "$R/usr/local/sbin/book3go-kbd-retrigger" <<'HLP'
#!/bin/sh
# Re-apply the 0cf2:9028 keyboard hwdb keymap (inputN and its eventN children).
a=
for d in /sys/class/input/input*; do
    [ "$(cat "$d/id/vendor" 2>/dev/null)" = 0cf2 ] && a="$a --parent-match=$d"
done
[ -n "$a" ] || { echo "book3go-kbd-retrigger: no 0cf2 input device"; exit 0; }
exec /usr/bin/udevadm trigger --action=change $a
HLP
    chmod 0755 "$R/usr/local/sbin/book3go-kbd-retrigger"
    ln -sfn ../book3go-kbd-retrigger.service "$R/etc/systemd/system/multi-user.target.wants/book3go-kbd-retrigger.service"
    echo "-- $R: 61-book3go-keyboard.hwdb (compiled at boot), book3go-touchpad-toggle, book3go-kbd-retrigger.service"
done

echo
echo "== 9u. firmware LUNs read-only at the udev add event =="
# book3go-protect-luns.service runs ~25 s after the UFS LUNs enumerate. Nothing
# wrote to them in that window on any recorded boot, but "nothing did" is not
# "nothing can". A udev RUN fires during the disk's own add event, before udev
# marks it ready for systemd, so no mount unit can win the race. The service
# stays as the verifier and should now log "already read-only".
#
# LUN numbers are fixed by the UFS configuration descriptor: LUN 0 = user
# (sda, Windows + our target), LUN 1-5 = XBL/cdt/limits/modemst... The
# partlabel line is the belt for any enumeration that dodges the first rule.
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    mkdir -p "$R/etc/udev/rules.d"
    cat > "$R/etc/udev/rules.d/61-book3go-protect-luns.rules" <<'UDEV'
# Galaxy Book3 Go: Qualcomm firmware LUNs 1-5 on the KM5L9001DM UFS. Read-only
# at the add event -- writing modemst1/2 destroys the IMEI, writing XBL/TZ
# destroys the machine. LUN 0 (sda) is the user LUN and stays writable.
ACTION=="add", SUBSYSTEM=="block", ENV{DEVTYPE}=="disk", KERNEL=="sd*", \
  DEVPATH=="*/1d84000.ufshc/host*/target*/*:0:0:[1-5]/block/sd*", \
  RUN{program}+="/usr/sbin/blockdev --setro $devnode", ENV{BOOK3GO_FW_LUN}="1"
ACTION=="add", SUBSYSTEM=="block", ENV{DEVTYPE}=="partition", \
  ENV{ID_PART_ENTRY_NAME}=="XBL|XBL_CONFIG|cdt|ddr|limits|SSD|SECDATA|TZ|TZAPPS|HYP|AOP|DEVCFG|CPUCP|SHRM|QUP|DPP|SMBIOS|PLAT|ToolsFv|ImageFv|EnterpriseFv|LogFs|APDP|MULTIIMGOEM|SYSFW_VERSION|modemst1|modemst2|fsg|fsc|BACKUP_*", \
  RUN{program}+="/usr/sbin/blockdev --setro /dev/%P"
UDEV
    echo "-- $R: 61-book3go-protect-luns.rules"
done

echo
echo "== 9x. stable unique identity for every UFS LUN (including LUN 0) =="
# curtin resolves a storage serial before applying the configured device path.
# Give every enumerated UFS disk a distinct LUN-based serial in both the live
# and target trees, so that resolution cannot alias LUN0 with a firmware LUN.
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    install -D -m 0755 "$PORT/book3go-serial-lun" "$R/usr/local/sbin/book3go-serial-lun"
    mkdir -p "$R/etc/udev/rules.d"
    cat > "$R/etc/udev/rules.d/59-book3go-serial-lun.rules" <<'UDEV'
# This board exposes its six UFS LUNs as SCSI disks. The helper matches only
# the exact UFS controller path and emits "<scsi_id serial>_LUN<n>" (on this
# machine 2SAMSUNG_LUN0..2SAMSUNG_LUN5). The curtin guard in
# patch_curtin_disk_guard.py engages on any serial ending in _LUN<digits>.
# (r108: this comment used to say BOOK3GO-UFS-LUNn, a format nothing emits.)
# r111: ACTION!="remove", not =="add". curtin's partitioning ends in "change"
# uevents; on a change event the stock persistent-storage rules recompute
# ID_SERIAL from scsi_id and an add-only rule never runs again, so sda went
# back to 2SAMSUNG and the guard said "2SAMSUNG_LUN0 matched 0 whole disks"
# (evidence/r110-install curtin-install.log:715-745). Fixed by hand on the
# r110 stick first; this is the source copy of that fix.
ACTION!="remove", SUBSYSTEM=="block", ENV{DEVTYPE}=="disk", KERNEL=="sd*", \
  PROGRAM="/usr/local/sbin/book3go-serial-lun %k", ENV{ID_SERIAL}="$result", ENV{ID_SERIAL_SHORT}="$result"
UDEV
    mkdir -p "$R/etc/initramfs-tools/hooks"
    cat > "$R/etc/initramfs-tools/hooks/book3go-serial-lun" <<'HOOK'
#!/bin/sh
set -e
PREREQ=""
prereqs() { echo "$PREREQ"; }
case "${1:-}" in prereqs) prereqs; exit 0 ;; esac
. /usr/share/initramfs-tools/hook-functions
copy_exec /usr/lib/udev/scsi_id /usr/lib/udev
copy_file config /etc/udev/rules.d/59-book3go-serial-lun.rules /etc/udev/rules.d/59-book3go-serial-lun.rules
copy_file executable /usr/local/sbin/book3go-serial-lun /usr/local/sbin/book3go-serial-lun
HOOK
    chmod 0755 "$R/etc/initramfs-tools/hooks/book3go-serial-lun"
    echo "-- $R: 59-book3go-serial-lun.rules and helper installed"
done

# The live initramfs made earlier by install_kernel.sh would otherwise retain
# the duplicate Samsung serial and create the old by-id symlink before the
# rootfs rule can run. Rebuild both initramfs images after adding the hook.
LIVE_KREL=$(find "$LIVE/lib/modules" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort | tail -1)
[ -n "$LIVE_KREL" ] || { echo "FAIL no live kernel release for rebuilt initramfs" >&2; exit 1; }
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    INITRD="$R/boot/initrd.img-$LIVE_KREL"
    if [ -s "$INITRD" ] && [ "$INITRD" -nt "$R/etc/initramfs-tools/hooks/book3go-serial-lun" ]; then
        echo "-- $R initramfs is newer than book3go-serial-lun hook; reuse completed image"
    else
        chroot "$R" env PATH="$CHPATH" update-initramfs -u -k all
    fi
done
cp "$LIVE/boot/initrd.img-$LIVE_KREL" /root/iso/casper/initrd
echo "OK   live initramfs refreshed with the 59- rule and no stale LUN IDs"

echo
echo "== 9y. curtin serial/path mismatch guard and offline storage tools =="
# The storage resolver runs from the live Subiquity snap before curtin plans
# any wipe. Patch the exact module that is shipped, and fail closed if this
# image's snap layout or curtin API differs from the audited expectation.
CURTIN_META="$LIVE/snap/subiquity/current/lib/python3.12/site-packages/curtin/commands/block_meta.py"
python3 "$PORT/patch_curtin_disk_guard.py" "$CURTIN_META"
grep -q 'book3go: reject ambiguous or path-mismatched serial resolution' "$CURTIN_META" || {
    echo "FAIL curtin disk resolver guard missing from live Subiquity snap" >&2; exit 1;
}
# r108: the r107 guard was present and never engaged (prefix BOOK3GO-UFS-LUN,
# while the real serials are 2SAMSUNG_LUN0..5). Presence of the mark is not
# enough; the LUN pattern must be there and the old prefix gate must be gone.
grep -qF '_BOOK3GO_LUN_SERIAL = _book3go_re.compile(r"^.+_LUN[0-9]+$")' "$CURTIN_META" \
    && ! grep -qF 'serial.startswith("BOOK3GO-UFS-LUN")' "$CURTIN_META" || {
    echo "FAIL curtin guard in the live Subiquity snap does not engage on <serial>_LUN<n>" >&2; exit 1;
}
python3 -c 'import ast,sys; ast.parse(open(sys.argv[1], encoding="utf-8").read())' "$CURTIN_META" || { echo "FAIL patched curtin block_meta.py does not compile" >&2; exit 1; }
python3 "$PORT/fixtures/test-r108-installer.py" "$PORT/patch_curtin_disk_guard.py" "$CURTIN_META" || {
    echo "FAIL r108 installer guard fixture" >&2; exit 1;
}
# r112: curtin also REFUSES the firmware/EFS LUNs outright (patch_curtin_efs_guard.py);
# fix_rootfs_r112.sh applies it to every curtin copy and runs
# fixtures/test-r112-efs-guard.py with each snap's own python.
python3 "$PORT/patch_curtin_efs_guard.py" "$CURTIN_META"
# The active r107 path can start from existing rootfs26 trees without rerunning
# stage 2. Provision packages here as well, so final artifacts do not depend
# on which setup path created those trees.
# r111 (CHANGES.md 41, trial T27): the chroot needs the BUILD host's DNS for
# apt, but that file must never stay in the tree. It used to: this function did
# `cp /etc/resolv.conf "$R/etc/resolv.conf"` and never put anything back, so
# $INST shipped a static `nameserver 192.168.65.7` (Docker Desktop's DNS) and
# apt on the installed laptop hung at "0% [Working]". rm first so cp cannot
# write THROUGH the stub symlink into $R/run; the off half always restores the
# systemd-resolved stub symlink, which is what both trees must end with.
chroot_dns_on()  { rm -f "$1/etc/resolv.conf"; cp -L /etc/resolv.conf "$1/etc/resolv.conf"; }
chroot_dns_off() { rm -f "$1/etc/resolv.conf"; ln -s ../run/systemd/resolve/stub-resolv.conf "$1/etc/resolv.conf"; }
provision_packages() { # root, package names...
    R=$1; shift
    missing=""
    for p in "$@"; do
        state=$(chroot "$R" dpkg-query -W -f='${db:Status-Status}' "$p" 2>/dev/null || true)
        [ "$state" = installed ] || missing="$missing $p"
    done
    [ -n "$missing" ] || { echo "OK   $R already has requested packages"; return 0; }

    policy="$R/usr/sbin/policy-rc.d"; policy_backup=""
    if [ -e "$policy" ]; then
        policy_backup=$(mktemp)
        cp -a "$policy" "$policy_backup"
    fi
    cat > "$policy" <<'POLICY'
#!/bin/sh
exit 101
POLICY
    chmod 0755 "$policy"
    chroot_dns_on "$R"
    set +e
    chroot "$R" env PATH="$CHPATH" DEBIAN_FRONTEND=noninteractive apt-get update -qq
    rc=$?
    if [ "$rc" -eq 0 ]; then
        # Intentional word splitting: missing contains only package names.
        chroot "$R" env PATH="$CHPATH" DEBIAN_FRONTEND=noninteractive \
            apt-get install -y --no-install-recommends $missing
        rc=$?
    fi
    set -e
    chroot_dns_off "$R"
    if [ -n "$policy_backup" ]; then cp -a "$policy_backup" "$policy"; rm -f "$policy_backup"
    else rm -f "$policy"; fi
    [ "$rc" -eq 0 ] || { echo "FAIL package provisioning failed for $R ($missing)" >&2; return "$rc"; }
    for p in "$@"; do
        state=$(chroot "$R" dpkg-query -W -f='${db:Status-Status}' "$p" 2>/dev/null || true)
        [ "$state" = installed ] || { echo "FAIL $R missing $p after apt install" >&2; return 1; }
    done
    echo "OK   installed and verified in $R:$missing"
}

# r111: rsync. curtin's extract step (curtin/commands/extract.py
# copy_to_target) mounts the source squashfs with `mount -o loop` and copies it
# with `rsync -aXHAS --one-file-system`, run from the LIVE session's PATH; the
# snap does not bundle rsync. r110 install failure #3: FileNotFoundError
# 'rsync'. unsquashfs (squashfs-tools) is NOT needed: curtin mounts the image,
# it never unpacks it. A scan of every literal argv[0] in the snap's curtin and
# subiquity/server also found only unused features missing from the live tree
# (cryptsetup, bcache, zfs, iscsi, s390 tools, add-apt-repository, gpg).
provision_packages "$LIVE" parted gdisk dosfstools rsync
# r111 installed-system extras (CHANGES.md steps 18 and 32, trial log T10):
# htop net-tools btop (user request), locales (for the locale-gen below),
# xdg-utils (xdg-open) and pkexec. pkexec: polkitd is already in $INST, so
# this adds only the pkexec binary. Nothing in the image calls it today (no
# desktop); it is kept so that a desktop added later on the installed system
# (LXQt brightness via lxqt-backlight_backend, GUI admin tools) does not fail
# with "pkexec: not found" as the laptop did. Lubuntu and fcitx5 are
# installed-system-only by user decision and are NOT added here.
# xinput + libnotify-bin: used by book3go-touchpad-toggle (section 9w2).
# $INST only: the live tree has no X, so they would only pull X client libs.
# exfat-fuse + exfatprogs: exFAT via FUSE (CONFIG_EXFAT_FS is unset); also in $LIVE HAND_PKGS.
provision_packages "$INST" parted gdisk dosfstools grub-efi-arm64 grub-efi-arm64-signed shim-signed efibootmgr htop net-tools btop locales xdg-utils pkexec xinput libnotify-bin exfat-fuse exfatprogs
echo "OK   installer tools and target bootloader packages are present"

# r111: UTF-8 locales in the installed tree (CHANGES.md step 32). The laptop
# had only C/C.utf8/POSIX, so every Qt app fell back to C. Generate
# en_US.UTF-8 and ko_KR.UTF-8 into /usr/lib/locale/locale-archive, which the
# curtin rsync copies. LANG itself is left to subiquity's locale screen.
for L in en_US.UTF-8 ko_KR.UTF-8; do
    if grep -qE "^# *$L UTF-8\$" "$INST/etc/locale.gen"; then
        sed -i -E "s/^# *($L UTF-8)\$/\\1/" "$INST/etc/locale.gen"
    elif ! grep -qx "$L UTF-8" "$INST/etc/locale.gen"; then
        echo "$L UTF-8" >> "$INST/etc/locale.gen"
    fi
done
chroot "$INST" env PATH="$CHPATH" locale-gen
for L in en_US.utf8 ko_KR.utf8; do
    chroot "$INST" env PATH="$CHPATH" localedef --list-archive | grep -qx "$L" \
        || { echo "FAIL $INST locale-archive lacks $L" >&2; exit 1; }
done
echo "OK   $INST locales: en_US.UTF-8 ko_KR.UTF-8"

echo
echo "== 9t. the DTB package the installer ships must be the DTB we boot =="
# For two rounds the target squashfs carried linux-dtb-galaxybook3go 1.3 from
# Sep 21 08:56 -- no sdhc_2, no accelerometer, no lid switch, usb_2 still a
# role switch -- while the live DTB moved on. curtin's late-command
# `apt-get install -y linux-dtb-galaxybook3go` was a no-op because the repo
# carried the same stale 1.3. step7.sh now builds the deb from the current
# DTB with a bumped version; install it into both trees so the installed
# /boot/dtb-* is byte-identical to /casper/*.dtb (verify.sh checks that).
DTBDEB=$(ls -t /root/linux-dtb-galaxybook3go_*_arm64.deb 2>/dev/null | head -1)
if [ -n "$DTBDEB" ]; then
    for R in "$LIVE" "$INST"; do
        [ -d "$R" ] || continue
        cp -f "$DTBDEB" "$R/tmp/dtb.deb"
        chroot "$R" dpkg -i /tmp/dtb.deb >/dev/null 2>&1 && echo "-- $R: $(basename "$DTBDEB") installed" || echo "-- $R: dpkg -i $(basename "$DTBDEB") FAILED"
        rm -f "$R/tmp/dtb.deb"
        ls -la "$R"/boot/dtb-* 2>/dev/null | sed 's/^/   /'
    done
else
    echo "-- no /root/linux-dtb-galaxybook3go_*.deb -- run step7.sh first"
fi

echo
echo "== 9y. logind must not act on the buttons we ask the user to press =="
# collect.sh asks the user to tap POWER and to close the LID, because two
# /proc/interrupts snapshots around a deliberate actuation is the only way to
# prove those lines actually fire. Then logind acted on them:
#
#   "Watching system buttons on /dev/input/event5 (gpio-keys)"
#
# A power tap ran HandlePowerKey=poweroff and the machine shut down mid-collect.
# Worse was waiting one step later: SW_LID started working THIS round, so
# closing the lid would have hit HandleLidSwitch=suspend -- and suspend does not
# work on this port (PSCI reports a firmware bug at boot, no remoteproc is
# running). The most likely outcome was a machine that never woke up, with the
# results folder never written.
#
# So the diagnostic session must not let anything act on these inputs. The
# kernel still counts every interrupt, which is the entire measurement; only
# logind's reaction is suppressed.
#
# This is applied to the INSTALLED system too, and that is a deliberate call
# rather than an oversight: shipping a laptop whose lid-close suspends into a
# state it cannot leave is worse than one that ignores the lid. Revisit once
# suspend actually works.
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    d="$R/etc/systemd/logind.conf.d"
    mkdir -p "$d"
    cat > "$d/10-book3go-no-button-actions.conf" <<'LOGIND'
# Installed by fix_rootfs.sh section 9y.
#
# Do not act on the power button or the lid. The diagnostic collector asks the
# user to press both so their interrupt counts can be compared before and
# after; acting on them powers the machine off or suspends it into a state this
# port cannot resume from.
#
# The events still reach userspace and /proc/interrupts still counts them --
# only logind's response is disabled.
[Login]
HandlePowerKey=ignore
HandlePowerKeyLongPress=ignore
HandleSuspendKey=ignore
HandleHibernateKey=ignore
HandleLidSwitch=ignore
HandleLidSwitchExternalPower=ignore
HandleLidSwitchDocked=ignore
# r110 M0-3: suspend is manual only (book3go-suspend / systemctl suspend).
IdleAction=ignore
LOGIND
    echo "-- $R: logind button actions disabled"
done

echo
echo "== 9z. autoinstall.yaml: one source of truth =="
# This section exists because section 10 VERIFIES autoinstall.yaml but nothing
# ever COPIED it. The trees kept whatever copy they were built with, so editing
# $PORT/autoinstall.yaml changed nothing that shipped -- and the copy in the
# trees still pinned the rc2 kernel package long after the rc3 bump.
#
# Verifying a file you never install is theatre. $PORT is the source; the trees
# get a copy, every run, before section 10 checks it.
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    if [ -f "$PORT/autoinstall.yaml" ]; then
        install -m 0644 "$PORT/autoinstall.yaml" "$R/autoinstall.yaml"
        echo "-- $R/autoinstall.yaml <- $PORT ($(grep -c . "$R/autoinstall.yaml") lines)"
        grep -E "^\s*package: linux-image-" "$R/autoinstall.yaml" | sed 's/^/   /'
    else
        echo "-- FAIL $PORT/autoinstall.yaml is missing"
        exit 1
    fi
done

echo
echo "== 10. verify autoinstall.yaml instead of editing it =="
# This used to rewrite the source id with sed. That sed's replacement never
# referenced its own capture group, so it deleted the whole `    id: ` prefix
# and left a literal 0x01 where the backreference should have been. subiquity
# then died in yaml.safe_load() before it had even decided whether the install
# was interactive -- which is why the screen showed the plain-text
# "An error occurred" instead of the TUI error dialog.
#
# The values are baked into autoinstall.yaml at source now. Nothing edits this
# file any more; we only check that what we shipped is parseable.
for R in "$LIVE" "$INST"; do
    [ -f "$R/autoinstall.yaml" ] || continue
    python3 - "$R/autoinstall.yaml" <<'EOF' || exit 1
import sys, yaml
p = sys.argv[1]
raw = open(p, 'rb').read()
bad = sorted({c for c in raw if c < 32 and c not in (9, 10, 13)})
if bad:
    sys.exit('FAIL %s has control bytes %s' % (p, [hex(c) for c in bad]))
try:
    yaml.safe_load(raw.decode('utf-8'))
except Exception as e:
    sys.exit('FAIL %s is not valid YAML: %s' % (p, e))
EOF
    echo "OK   $R/autoinstall.yaml parses; id=$(grep -E '^ *id:' "$R/autoinstall.yaml" | tr -d ' ')"
done

echo
echo "== 11a. installed system: apt sources in deb822, no one-line entries (r111) =="
# CHANGES.md 41 / trial T27. Ubuntu 26.04's apt asks for `apt modernize-sources`
# on the first `apt update` when it sees one-line sources; the user ran it on
# the laptop. Ship what that produced (installed-overlay/etc/apt/sources.list.d
# holds the laptop's copy), minus its empty Components:/Signed-By: fields.
#
# Why the installed result stays exactly this (read out of the live snap):
#   - autoinstall.yaml keeps apt.preserve_sources_list: true, so curtin's
#     handle_apt() never calls generate_sources_list(), i.e. never writes its
#     own ubuntu.sources or sources.list.
#   - subiquity AptConfigurer: online, it renames sources.list to
#     sources.list.d/original.list in the install OVERLAY and deconfigure()
#     unlinks original.list and copies our sources.list back; offline, it
#     removes every *.list/*.sources except cdrom.sources from the overlay and
#     deconfigure() copies them all back (apt_sourceparts_files globs both
#     *.list and *.sources). cdrom.sources is unlinked from the target.
#   So the target gets these two files and a comment-only sources.list; one
#   definition per repo, nothing for apt to warn about.
# Languages: none on the local repo only: a flat repo has no translations, and
# apt otherwise tries ./en.{gz,xz,...} and prints "Ign ... Translation-en"
# (measured with apt 2.8 in kernelbuild /tmp: the line goes away with the
# field, other sources keep their normal language handling).
if [ -d "$INST" ]; then
    CODENAME=$( . "$INST/etc/os-release" 2>/dev/null && echo "${VERSION_CODENAME:-}" ) || true
    [ -n "${CODENAME:-}" ] || CODENAME=resolute
    SL="$INST/etc/apt/sources.list.d"
    mkdir -p "$SL"
    cat > "$SL/ubuntu.sources" <<UBSRC
# Installed by fix_rootfs.sh section 11a (deb822; replaces the one-line sources.list).
Types: deb
URIs: http://ports.ubuntu.com/ubuntu-ports/
Suites: $CODENAME $CODENAME-updates
Components: main universe restricted multiverse
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg

Types: deb
URIs: http://ports.ubuntu.com/ubuntu-ports/
Suites: $CODENAME-security
Components: main universe restricted multiverse
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg
UBSRC
    cat > "$SL/local-kernel.sources" <<'LKSRC'
# Installed by fix_rootfs.sh section 11a. Flat, unsigned repo of our own debs
# (kernel, DTB, firmware); same meaning as the old
#     deb [trusted=yes] file:///opt/local-repo ./
Types: deb
URIs: file:///opt/local-repo/
Suites: ./
Trusted: yes
Languages: none
LKSRC
    rm -f "$SL/local-kernel.list"
    printf '%s\n' "# Ubuntu sources have moved to /etc/apt/sources.list.d/ubuntu.sources" \
        "# (and the local repo to local-kernel.sources). Written by fix_rootfs.sh 11a." \
        > "$INST/etc/apt/sources.list"
    chmod 0644 "$SL/ubuntu.sources" "$SL/local-kernel.sources" "$INST/etc/apt/sources.list"
    [ -f "$INST/usr/share/keyrings/ubuntu-archive-keyring.gpg" ] \
        || { echo "FAIL $INST has no ubuntu-archive-keyring.gpg for Signed-By" >&2; exit 1; }
    oneline=$(grep -lsE '^[[:space:]]*deb(-src)?[[:space:]]' "$INST/etc/apt/sources.list" "$SL"/*.list 2>/dev/null || true)
    [ -z "$oneline" ] || { echo "FAIL one-line apt entries remain in $INST: $oneline" >&2; exit 1; }
    echo "-- $INST: ubuntu.sources ($CODENAME, -updates, -security) + local-kernel.sources; sources.list comment only"
fi

echo "== 11b. /etc/resolv.conf is the systemd-resolved stub in both trees (r111) =="
# CHANGES.md 41 / trial T27: $INST shipped `nameserver 192.168.65.7`, the build
# container's DNS, left behind by provision_packages (now fixed) and older
# chroot helpers (stage2/install_cloudinit mount_chroot, add_bootloader's
# restore of a backup that was itself the copied file). Enforce the end state
# here, after every chroot network use in this script, and prove it.
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    chroot_dns_off "$R"
    tgt=$(readlink "$R/etc/resolv.conf")
    [ "$tgt" = ../run/systemd/resolve/stub-resolv.conf ] \
        || { echo "FAIL $R/etc/resolv.conf -> '$tgt'" >&2; exit 1; }
    if grep -lsF "192.168.65." "$R"/etc/systemd/resolved.conf "$R"/etc/systemd/resolved.conf.d/* 2>/dev/null; then
        echo "FAIL $R carries Docker Desktop DNS in systemd-resolved config" >&2; exit 1
    fi
    echo "-- $R/etc/resolv.conf -> $tgt"
done

echo "== 11. installer: tell subiquity our /cdrom is not a package pool =="
# THE install blocker. Measured: the "configuring apt" step exits 100, and it
# comes BEFORE any partition is touched, so a failed attempt leaves the disk
# alone (README 4.0, "설치: 아직 하면 안 된다").
#
# Mechanism, read out of the snap on the running live machine, not from
# memory -- /snap/subiquity/current/lib/python3.12/site-packages/subiquity/
# server/apt.py, AptConfigurer.configure_for_install():
#
#     new_style_iso = self.configured_tree.pp(
#         "etc/apt/sources.list.d/cdrom.sources").exists()
#     if not new_style_iso:
#         write_file(self.install_tree.p("etc/apt/sources.list"),
#                    f"deb [check-date=no] file:///cdrom {codename} main restricted\n")
#     ...
#     await run_curtin_command(..., "in-target", "--", "apt-get", "update")
#
# configured_tree is an overlay over OUR install squashfs, and that tree holds
# only etc/apt/sources.list.d/local-kernel.list -- there is no cdrom.sources,
# because we build the rootfs ourselves and Ubuntu's own 26.04 ISO is where
# that file normally comes from. So subiquity takes the "old style ISO" branch
# and registers the stick as a package pool. The stick is a casper live tree:
# no dists/, no pool/. apt treats a missing Release file on a file: repo as an
# error, not a warning, so apt-get update exits 100 and
# InstallController.configure_apt (install.py, "configuring apt", called at
# install.py:648 before curtin_install partitions anything) raises.
#
# Three ways out, and why this one:
#
#   - Ship a real dists/+pool/ on the stick. The only way to make that line
#     true, and it is wrong here: the FAT partition is already ~89% full (see
#     section 6), and NOTHING needs the pool. The target filesystem is laid
#     down from casper/server.squashfs (type fsimage; r104 renamed it from
#     ubuntu-server-galaxybook3go.squashfs so that casper, which skips that
#     exact basename, stops stacking it OVER the live root), not from apt, and
#     the only packages apt installs during the run come from /opt/local-repo
#     inside that same tree.
#
#   - Patch apt.py. Works, but it is a code patch that must be re-applied on
#     every rebuild (checklist §25) and re-proved against every snap refresh,
#     for a branch upstream already made switchable by the presence of a file.
#
#   - This: give the install tree the cdrom.sources upstream looks for, with
#     Enabled: no. Upstream's test is a bare .exists(), so the file:///cdrom
#     line is never written; apt skips a disabled stanza outright, so the file
#     adds no source that could fail to fetch and no duplicate of
#     local-kernel.list that could turn into a warning.
#
# It does not leak into the installed system: AptConfigurer.deconfigure()
# unlinks etc/apt/sources.list.d/cdrom.sources from the target unconditionally
# ("If the ISO came with a cdrom.sources, delete it").
#
# It also survives the offline branch of configure_for_install(), which
# deletes every OTHER sources.list.d file from the install overlay --
# cdrom.sources is the one name it skips by hand. local-kernel.list comes back
# in deconfigure()'s _restore_file() loop, which runs before the late-commands
# controller, so `apt-get install -y linux-dtb-galaxybook3go` still has the
# local repo either way.
#
# INSTALL TREE ONLY. The live session's own /etc/apt is not what subiquity
# overlays: it overlays the source named in casper/install-sources.yaml, which
# is a mksquashfs of $INST.
if [ -d "$INST" ]; then
    CODENAME=$( . "$INST/etc/os-release" 2>/dev/null && echo "${VERSION_CODENAME:-}" ) || true
    [ -n "${CODENAME:-}" ] || CODENAME=resolute
    mkdir -p "$INST/etc/apt/sources.list.d"
    cat > "$INST/etc/apt/sources.list.d/cdrom.sources" <<CDROMSRC
# Installed by fix_rootfs.sh section 11.
#
# This stanza is DISABLED on purpose and must stay that way. It exists only so
# that subiquity's
#     new_style_iso = <tree>/etc/apt/sources.list.d/cdrom.sources exists
# test in server/apt.py is true. That stops the installer writing
#     deb [check-date=no] file:///cdrom $CODENAME main restricted
# into sources.list and then failing "apt-get update" with exit 100, because
# this image's /cdrom is a casper live tree: no dists/, no pool/, no Release.
#
# Everything the install actually needs from apt is in file:///opt/local-repo
# (see local-kernel.sources, next to this file).
#
# If the media ever does grow a real dists/+pool/, flip Enabled to yes and add
# a Signed-By: or Trusted: line -- and update verify.sh section 5f, which
# asserts this file is present AND disabled AND a single stanza.
Enabled: no
Types: deb
URIs: file:///cdrom
Suites: $CODENAME
Components: main restricted
CDROMSRC
    chmod 0644 "$INST/etc/apt/sources.list.d/cdrom.sources"
    echo "-- $INST: cdrom.sources installed (disabled, suite=$CODENAME)"
    grep -n "^Enabled:" "$INST/etc/apt/sources.list.d/cdrom.sources" | sed 's/^/   /'
    # Prove the premise rather than trusting it: if the stick ever does become
    # a real repository this whole section is the wrong answer.
    if [ -d "${ISO:-/root/iso}/dists" ] || [ -d "${ISO:-/root/iso}/pool" ]; then
        echo "-- NOTE ${ISO:-/root/iso} now has dists/ or pool/ -- revisit this section"
    fi
    # The source that must keep working, checked here so a later 'cleanup' of
    # sources.list.d cannot silently take the local repo with it.
    if grep -q "local-repo" "$INST/etc/apt/sources.list.d/local-kernel.sources" 2>/dev/null; then
        echo "-- $INST: local-kernel.sources still points at the offline repo"
    else
        echo "FAIL $INST has no file:///opt/local-repo apt source -- late-commands will fail" >&2
        exit 1
    fi
else
    echo "-- no $INST -- nothing to do"
fi

echo "== 9r110. live experiments over SSH, alt topology, manual suspend (r110) =="
# User rule 2026-09-26: whatever can be checked on the running image over SSH
# (code, kernel, settings changed live) is checked there first; reboot entries
# are only for what needs a different DT, cmdline or boot order.
#   /usr/lib/firmware/book3go-alt/   QCM6490-IDP topology (live tree only). The
#       audio-VA entry passes firmware_class.path=<this dir>; the kernel looks
#       there before /lib/firmware and only the tplg name exists here. The
#       default /lib/firmware/qcom/qcs6490/SC7280-GalaxyBook3Go-tplg.bin is
#       not touched. book3go-none/ is an empty dir for "default" reloads.
#   book3go-tplg.service   logging only: with book3go.tplg=<x> it records both
#       md5s and the firmware_class path; without the token it does nothing.
#   book3go-audio-reload default|idp|status   swap the topology live.
#   book3go-live-run <test> [book3go.k=v ...] [-- args]   run /cdrom/test-*.sh
#       with the same tokens a boot entry would give it.
#   book3go-live-save <name> -- CMD... | <name> FILE...   evidence to
#       /cdrom/results/live-<boot_id>/.
#   book3go-suspend   manual s2idle (M0-3); the power button wakes.
#   book3go-gpu-gov, book3go-iris-pm, book3go-rtc-wake   L4 helpers.
ALTSRC="$PORT/tplg-alt/QCM6490-IDP-tplg.bin"
ALTMD5=2fd1bddb9ddba0daa3cef165d01208be
ALTD="$LIVE/usr/lib/firmware/book3go-alt"
if [ "$(md5sum < "$ALTSRC" 2>/dev/null | cut -c1-32)" = "$ALTMD5" ]; then
    install -D -m 0644 "$ALTSRC" "$ALTD/QCM6490-IDP-tplg.bin"
    mkdir -p "$ALTD/qcom/qcs6490" "$LIVE/usr/lib/firmware/book3go-none"
    ln -sfn ../../QCM6490-IDP-tplg.bin "$ALTD/qcom/qcs6490/SC7280-GalaxyBook3Go-tplg.bin"
    echo "-- $LIVE: alt topology installed ($ALTMD5) + firmware_class.path symlink"
else
    echo "FAIL $ALTSRC missing or md5 is not $ALTMD5"
fi
cat > "$LIVE/usr/local/sbin/book3go-tplg-log" <<'TPLGLOG'
#!/bin/sh
# Logging only (r110). No book3go.tplg token: no-op.
t=$(sed -n 's/.*book3go\.tplg=\([a-z0-9]*\).*/\1/p' /proc/cmdline | head -1)
[ -n "$t" ] || exit 0
N=qcom/qcs6490/SC7280-GalaxyBook3Go-tplg.bin
fp=$(cat /sys/module/firmware_class/parameters/path 2>/dev/null)
mkdir -p /run/book3go; echo "$t" > /run/book3go/audio-tplg
msg="book3go-tplg: token=$t firmware_class.path=[$fp] alt_md5=$(md5sum < "$fp/$N" 2>/dev/null | cut -c1-32) default_md5=$(md5sum < /lib/firmware/$N 2>/dev/null | cut -c1-32)"
echo "$msg" > /dev/kmsg 2>/dev/null; echo "$msg"
exit 0
TPLGLOG
chmod 0755 "$LIVE/usr/local/sbin/book3go-tplg-log"
cat > "$LIVE/etc/systemd/system/book3go-tplg.service" <<'TPLGUNIT'
[Unit]
Description=Book3 Go: record which audio topology this boot uses (book3go.tplg only)
ConditionKernelCommandLine=book3go.tplg
DefaultDependencies=no
After=local-fs.target
Before=sysinit.target

[Service]
Type=oneshot
ExecStart=-/usr/local/sbin/book3go-tplg-log
RemainAfterExit=yes

[Install]
WantedBy=sysinit.target
TPLGUNIT
ln -sf ../book3go-tplg.service "$LIVE/etc/systemd/system/sysinit.target.wants/book3go-tplg.service"

cat > "$LIVE/usr/local/sbin/book3go-audio-reload" <<'AUDIORELOAD'
#!/bin/sh
# book3go-audio-reload default|idp|status  (r110, live topology swap)
# Card first: snd_soc_sc8280xp, q6apm_dai, q6apm_lpass_dais are removed; the
# APM gpr service is unbound and rebound instead of rmmod snd_q6apm (q6prm
# depends on snd_q6apm and stays loaded, as do the macros, wcd938x and
# soundwire -- reloading those risks the old -110 lockup). The topology is
# only read when APM probes. firmware_class.path points at the alt dir (idp)
# or at an empty dir (default), so the lookup falls through to /lib/firmware.
set -u
ALT=/usr/lib/firmware/book3go-alt; NONE=/usr/lib/firmware/book3go-none
N=qcom/qcs6490/SC7280-GalaxyBook3Go-tplg.bin
P=/sys/module/firmware_class/parameters/path
mkdir -p /run/book3go; L=/run/book3go/audio-reload.log
k() { echo "book3go-audio-reload: $*" >> "$L"; echo "book3go-audio-reload: $*" | tee -a /dev/pmsg0 > /dev/kmsg 2>/dev/null; echo "$*"; }
apmdev() { for d in /sys/bus/*/drivers/qcom-apm/*:*; do [ -e "$d" ] && { basename "$d"; return 0; }; done; return 1; }
apmdrv() { for d in /sys/bus/*/drivers/qcom-apm; do [ -d "$d" ] && { echo "$d"; return 0; }; done; return 1; }
status() {
    echo "label=$(cat /run/book3go/audio-tplg 2>/dev/null || echo default-at-boot) firmware_class.path=[$(cat $P 2>/dev/null)]"
    echo "md5 default=$(md5sum < /lib/firmware/$N 2>/dev/null | cut -c1-32) alt=$(md5sum < $ALT/$N 2>/dev/null | cut -c1-32)"
    echo "card0=$([ -e /proc/asound/card0 ] && cat /proc/asound/card0/id 2>/dev/null || echo absent) apm_dev=$(apmdev || echo unbound)"
    lsmod | grep -E '^(snd_soc_sc8280xp|q6apm_dai|q6apm_lpass_dais|snd_q6apm|q6prm) ' | awk '{print "  mod", $1, "used", $3}'
}
case "${1:-}" in
status) status; exit 0 ;;
idp) FP=$ALT ;;
default) FP=$NONE ;;
*) echo "usage: book3go-audio-reload default|idp|status" >&2; exit 2 ;;
esac
[ "$(id -u)" = 0 ] || { echo "run as root" >&2; exit 1; }
if [ "$1" = idp ] && [ ! -e "$ALT/$N" ]; then k "FAIL $ALT/$N missing"; exit 1; fi
k "begin -> $1; before: $(status | tr '\n' ' ')"
for p in $(fuser /dev/snd/* 2>/dev/null); do k "stopping pid $p ($(cat /proc/$p/comm 2>/dev/null)) holding /dev/snd"; kill "$p" 2>/dev/null; done
sleep 1
for m in snd_soc_sc8280xp q6apm_dai q6apm_lpass_dais; do
    if grep -q "^$m " /proc/modules; then rmmod "$m"; k "rmmod $m exit=$?"; fi
done
D=$(apmdrv) || { k "FAIL qcom-apm driver dir not found"; exit 1; }
dev=$(apmdev) && { echo "$dev" > "$D/unbind"; k "unbind $dev exit=$?"; }
printf '%s' "$FP" > "$P"; k "firmware_class.path=[$(cat $P)]"
[ -n "${dev:-}" ] || dev=gprsvc:service:2:1
echo "$dev" > "$D/bind"; k "bind $dev exit=$?"
for m in q6apm_dai q6apm_lpass_dais snd_soc_sc8280xp; do modprobe "$m"; k "modprobe $m exit=$?"; done
i=0; while [ ! -e /proc/asound/card0 ] && [ $i -lt 40 ]; do i=$((i + 1)); sleep 0.5; done
echo "$1" > /run/book3go/audio-tplg
k "end -> $1 card0=$([ -e /proc/asound/card0 ] && echo present || echo ABSENT) after $((i / 2)) s; $(status | tr '\n' ' ')"
dmesg | grep -iE 'tplg|topology|qcom-apm' | tail -8 | sed 's/^/  dmesg: /' | tee -a "$L"
[ -e /proc/asound/card0 ]
AUDIORELOAD
chmod 0755 "$LIVE/usr/local/sbin/book3go-audio-reload"

cat > "$LIVE/usr/local/sbin/book3go-live-run" <<'LIVERUN'
#!/bin/sh
# book3go-live-run <test> [book3go.k=v ...] [-- script args]   (r110)
# Runs /cdrom/test-<test>.sh from an SSH shell as a boot entry would: the
# script sees the real cmdline plus the given tokens (same key replaced), both
# as BOOK3GO_CMDLINE and as /proc/cmdline inside a private mount namespace.
# Tokens are only what is typed here; nothing is added implicitly. Scripts
# that gate writes on the REAL entry read /sys/firmware/devicetree/base/
# chosen/bootargs, which this does not touch. Output: /cdrom/results/live-<boot_id>/.
set -u
t=${1:-}; [ -n "$t" ] || { echo "usage: book3go-live-run <test> [book3go.k=v ...] [-- args]" >&2; exit 2; }
shift
S=/cdrom/test-$t.sh; [ -f "$S" ] || { echo "no $S" >&2; exit 2; }
[ "$(id -u)" = 0 ] || { echo "run as root" >&2; exit 1; }
cl=$(cat /proc/cmdline)
while [ $# -gt 0 ]; do
    case "$1" in
    --) shift; break ;;
    book3go.*=*) key=${1%%=*}
        cl=$(printf ' %s ' "$cl" | sed -e "s# $key=[^ ]*# #g" -e 's/^ *//' -e 's/ *$//')
        cl="$cl $1"; shift ;;
    *) echo "not a book3go.k=v token: $1 (script args go after --)" >&2; exit 2 ;;
    esac
done
bid=$(cut -c1-8 /proc/sys/kernel/random/boot_id)
/usr/local/sbin/book3go-cdrom-rw live-run >/dev/null 2>&1
O=/cdrom/results/live-$bid; mkdir -p "$O" || { echo "cannot create $O" >&2; exit 1; }
st=$(date -u +%Y%m%dT%H%M%SZ); log="$O/$t-$st.txt"
mkdir -p /run/book3go; C=/run/book3go/live-cmdline.$$; printf '%s\n' "$cl" > "$C"
echo "book3go-live-run: $t start log=$log cmdline=[$cl]" | tee -a /dev/pmsg0 > /dev/kmsg 2>/dev/null
{ echo "== book3go-live-run $t $st boot_id=$(cat /proc/sys/kernel/random/boot_id) uptime=$(cut -d' ' -f1 /proc/uptime)"
  echo "== cmdline seen by the script: $cl"; echo "== script args: $*"; echo "== md5 $(md5sum < "$S" | cut -c1-32) $S"; } > "$log"
export BOOK3GO_CMDLINE="$cl" BOOK3GO_LIVE=1 BOOK3GO_LIVE_OUT="$O"
# ModemManager only on an explicit book3go.mm=on (it can write QMI by itself).
MM=0
case " $cl " in *" book3go.mm=on "*) MM=1; : > /run/book3go/mm-allow; systemctl start ModemManager.service; echo "== ModemManager started on request (book3go.mm=on): $(systemctl is-active ModemManager.service)" >> "$log" ;; esac
unshare -m --propagation private sh -c 'mount --bind "$1" /proc/cmdline && shift && exec bash "$@"' sh "$C" "$S" "$@" >> "$log" 2>&1
rc=$?
if [ "$MM" = 1 ]; then systemctl stop ModemManager.service; rm -f /run/book3go/mm-allow; echo "== ModemManager stopped again" >> "$log"; fi
echo "== exit=$rc" >> "$log"; rm -f "$C"; sync
echo "book3go-live-run: $t exit=$rc log=$log" | tee -a /dev/pmsg0 > /dev/kmsg 2>/dev/null
echo "exit=$rc log=$log"; exit $rc
LIVERUN
chmod 0755 "$LIVE/usr/local/sbin/book3go-live-run"

cat > "$LIVE/usr/local/sbin/book3go-live-save" <<'LIVESAVE'
#!/bin/sh
# book3go-live-save <name> -- CMD...   run CMD, save its output
# book3go-live-save <name> FILE...      copy files
# Both land in /cdrom/results/live-<boot_id>/ (r110).
set -u
n=${1:-}
if [ -z "$n" ] || [ $# -lt 2 ]; then echo "usage: book3go-live-save <name> -- CMD... | <name> FILE..." >&2; exit 2; fi
shift
bid=$(cut -c1-8 /proc/sys/kernel/random/boot_id)
/usr/local/sbin/book3go-cdrom-rw live-save >/dev/null 2>&1
O=/cdrom/results/live-$bid; mkdir -p "$O" || exit 1
st=$(date -u +%Y%m%dT%H%M%SZ)
if [ "$1" = -- ]; then
    shift; f="$O/$n-$st.txt"
    { echo "== $st boot_id=$(cat /proc/sys/kernel/random/boot_id) uptime=$(cut -d' ' -f1 /proc/uptime) cmd: $*"; "$@"; echo "== exit=$?"; } > "$f" 2>&1
else
    f="$O/$n-$st"; mkdir -p "$f"; cp -a "$@" "$f"/
fi
sync; echo "saved $f"
LIVESAVE
chmod 0755 "$LIVE/usr/local/sbin/book3go-live-save"

cat > "$LIVE/usr/local/sbin/book3go-suspend" <<'SUSPEND'
#!/bin/sh
# book3go-suspend  (r110 M0-3): manual s2idle from entry 0; the power button
# wakes (r109 entry 7: success=1, display back). Nothing suspends by itself:
# logind IdleAction=ignore and no idle timer. Records modem state and EFS
# md5 around the sleep when the modem runs.
set -u
k() { echo "book3go-suspend: $*" | tee -a /dev/pmsg0 > /dev/kmsg 2>/dev/null; echo "$*"; }
[ "$(id -u)" = 0 ] || { echo "run as root" >&2; exit 1; }
ms() { for r in /sys/class/remoteproc/remoteproc*; do case "$(cat $r/firmware 2>/dev/null)" in *qcmpss*) cat $r/state; return;; esac; done; echo none; }
k "before: mem_sleep=[$(cat /sys/power/mem_sleep)] modem=$(ms) success=$(cat /sys/power/suspend_stats/success 2>/dev/null) fail=$(cat /sys/power/suspend_stats/fail 2>/dev/null)"
[ -f /run/book3go/modem.started ] && /usr/local/sbin/book3go-modem efs pre-suspend > /run/book3go/efs-pre-suspend.txt
sync
k "suspending now; press the power button to wake"
systemctl suspend; rc=$?
sleep 3
k "after: systemctl exit=$rc modem=$(ms) success=$(cat /sys/power/suspend_stats/success 2>/dev/null) fail=$(cat /sys/power/suspend_stats/fail 2>/dev/null) last_failed_dev=$(cat /sys/power/suspend_stats/last_failed_dev 2>/dev/null)"
if [ -f /run/book3go/efs-pre-suspend.txt ]; then
    /usr/local/sbin/book3go-modem efs post-suspend > /run/book3go/efs-post-suspend.txt
    if cmp -s /run/book3go/efs-pre-suspend.txt /run/book3go/efs-post-suspend.txt; then k "EFS unchanged across suspend"; else k "SAFETY: EFS md5 changed across suspend"; fi
fi
SUSPEND
chmod 0755 "$LIVE/usr/local/sbin/book3go-suspend"
# r111 (installed-overlay/CHANGES.md step 1): book3go-suspend on the installed
# system too. It only calls systemctl suspend and book3go-modem efs (read-only).
[ -d "$INST" ] && install -D -m 0755 "$LIVE/usr/local/sbin/book3go-suspend" "$INST/usr/local/sbin/book3go-suspend" \
    && echo "-- $INST: book3go-suspend installed"
for h in book3go-tplg-log book3go-audio-reload book3go-live-run book3go-live-save book3go-suspend; do
    sh -n "$LIVE/usr/local/sbin/$h" || echo "FAIL syntax $h"
done
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    for h in book3go-gpu-gov book3go-iris-pm book3go-rtc-wake; do
        if [ -s "$PORT/$h" ]; then
            install -D -m 0755 "$PORT/$h" "$R/usr/local/sbin/$h"
            bash -n "$R/usr/local/sbin/$h" || echo "FAIL syntax $h"
        else
            echo "FAIL missing $PORT/$h"
        fi
    done
done
echo "-- $LIVE: r110 live helpers installed (syntax OK)"

echo "== 9r110b. ModemManager: never on its own (coordinator 2026-09-26) =="
# The user approved exactly one QMI write (entry 7). ModemManager can send
# QMI writes by itself (operating mode, ...), so it is DISABLED in both trees
# (no multi-user wants link, no dbus-org alias) and a drop-in adds two OR'ed
# conditions: book3go.test=modem-start on the REAL kernel cmdline (entries 6
# and 7), or /run/book3go/mm-allow, which only book3go-live-run creates when
# it is given book3go.mm=on explicitly. Without either, even a manual or
# D-Bus start is refused by systemd. book3go-mm-gate.service starts it on
# entries 6/7 so L3's P5 `mmcli -L` still has a daemon.
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    rm -f "$R/etc/systemd/system/multi-user.target.wants/ModemManager.service" \
          "$R/etc/systemd/system/dbus-org.freedesktop.ModemManager1.service"
    mkdir -p "$R/etc/systemd/system/ModemManager.service.d"
    cat > "$R/etc/systemd/system/ModemManager.service.d/book3go-gate.conf" <<'MMGATE'
[Unit]
ConditionKernelCommandLine=|book3go.test=modem-start
ConditionPathExists=|/run/book3go/mm-allow
MMGATE
    cat > "$R/etc/systemd/system/book3go-mm-gate.service" <<'MMUNIT'
[Unit]
Description=Book3 Go: start ModemManager only on the modem test entries
ConditionKernelCommandLine=book3go.test=modem-start
After=book3go-modem.service

[Service]
Type=oneshot
ExecStart=-/bin/systemctl start ModemManager.service
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
MMUNIT
    mkdir -p "$R/etc/systemd/system/multi-user.target.wants"
    ln -sf ../book3go-mm-gate.service "$R/etc/systemd/system/multi-user.target.wants/book3go-mm-gate.service"
    [ -e "$R/etc/systemd/system/multi-user.target.wants/ModemManager.service" ] && echo "FAIL $R: ModemManager still enabled" || echo "-- $R: ModemManager disabled, gated on book3go.test=modem-start or /run/book3go/mm-allow"
done

echo
echo "== 9r111. installed laptop state -> image (fix_rootfs_r111.sh; evidence/r111/PLAN.md) =="
# Last, so nothing above can undo it: tplg E over 9k2's default topology in
# $INST, the 20- lid drop-in over 9y's 10- file, the Xubuntu set + Chrome,
# /etc/skel, the out-of-tree modules and a fresh initrd without q6v5_pas.
PORT="$PORT" bash "$PORT/fix_rootfs_r111.sh" "$LIVE" "$INST"
# r112 (GUI installer + carry-overs) is NOT called from here: it needs the
# late-overlay install tree (msm 0016 in updates/), so the build driver runs
# fix_rootfs_r112.sh AFTER r111-late.sh (r112build.sh step r112fix).

echo
echo "== 9r137. NPU base (installed-overlay/npu-base-2026-10-25, CHANGES 120) =="
# Samsung/Qualcomm CDSP shell + skels (Windows driver qcsubsys_ext_cdsp7280, same
# build as the CDSP firmware) into /usr/share/qcom/dsp/cdsp, /opt/qcom/README,
# /etc/profile.d/book3go-npu.sh. PROPRIETARY, personal image only, never publish the
# image or these files (like the SSC encoder). linaro-alt/ is NOT installed.
NPU="$PORT/installed-overlay/npu-base-2026-10-25"
( cd "$NPU" && sha256sum -c --quiet SHA256SUMS ) || { echo "FAIL npu-base SHA256SUMS"; exit 1; }
for R in "$LIVE" "$INST"; do
    install -d -m 0755 "$R/usr/share/qcom/dsp/cdsp" "$R/opt/qcom" "$R/usr/share/doc/book3go-npu-base"
    find "$R/usr/share/qcom/dsp/cdsp" -maxdepth 1 -type f ! -name .keep -delete
    install -m 0644 "$NPU"/files/usr/share/qcom/dsp/cdsp/* "$R/usr/share/qcom/dsp/cdsp/"
    install -m 0644 "$NPU/files/opt/qcom/README" "$R/opt/qcom/README"
    install -D -m 0644 "$NPU/files/etc/profile.d/book3go-npu.sh" "$R/etc/profile.d/book3go-npu.sh"
    install -m 0644 "$NPU"/license/* "$R/usr/share/doc/book3go-npu-base/"
    echo "-- $R: npu-base installed"
done

echo "== 9r138. NPU QNN wrapper/shim/config (installed-overlay/npu-qnn-2026-10-25, CHANGES 122) + fastrpc.ko 0022 (CHANGES 123-fastrpc) =="
# QAIRT itself (/opt/qcom/aisdk, libQnn*, genie) is NOT shipped: licence, user's job.
QN="$PORT/installed-overlay/npu-qnn-2026-10-25"
( cd "$QN" && sha256sum -c --quiet SHA256SUMS ) || { echo "FAIL npu-qnn SHA256SUMS"; exit 1; }
FKO="$PORT/installed-overlay/fastrpc-initmem-2026-10-25/lib/modules/7.3.0-dirty/updates/fastrpc.ko"
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    install -D -m 0755 "$QN/files/usr/local/bin/book3go-qnn-env" "$R/usr/local/bin/book3go-qnn-env"
    install -D -m 0644 "$QN/files/usr/local/lib/book3go/libsocid_shim.so" "$R/usr/local/lib/book3go/libsocid_shim.so"
    install -D -m 0644 "$QN/files/etc/book3go/qnn-htp.json" "$R/etc/book3go/qnn-htp.json"
    install -D -m 0644 "$QN/files/etc/book3go/qnn-htp-backend.json" "$R/etc/book3go/qnn-htp-backend.json"
    if [ -d "$R/lib/modules/7.3.0-dirty" ]; then
        install -D -m 0644 "$FKO" "$R/lib/modules/7.3.0-dirty/updates/fastrpc.ko"
        chroot "$R" depmod -a 7.3.0-dirty
    fi
    echo "-- $R: npu-qnn + fastrpc.ko 0022 installed"
done

echo "== 9r137b. build tools cmake + ninja-build (extra-debs/r137-build, installed-overlay/r137-debs-urls.txt) =="
# Real dpkg -i (registered in the dpkg db, unlike the dpkg -x diagnostics above).
# Deps already in both trees: libarchive13t64 libcurl4t64 libuv1t64 libexpat1 procps.
BT="$PORT/extra-debs/r137-build"
( cd "$BT" && sha256sum -c --quiet SHA256SUMS ) || { echo "FAIL r137-build SHA256SUMS"; exit 1; }
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    rm -rf "$R/tmp/r137-build"; mkdir -p "$R/tmp/r137-build"; cp "$BT"/*.deb "$R/tmp/r137-build/"
    chroot "$R" sh -c 'dpkg -i /tmp/r137-build/*.deb' >/dev/null 2>&1 || { echo "FAIL $R dpkg -i r137-build"; exit 1; }
    rm -rf "$R/tmp/r137-build"
    echo "-- $R: $(chroot "$R" cmake --version | head -1), ninja $(chroot "$R" ninja --version)"
done

echo "== 9r140. s2mm006 v3.0 charge limit (CHANGES 130), book3go-ec2 hotkeys (131), airplane mode stops the modem (132), 충전 한도 QS item (133) =="
# r140_finalize.sh runs exactly this section (sed between this header and the next "== 9" / FIX_ROOTFS_DONE).
OVR="$PORT/installed-overlay"; KR=7.3.0-dirty
for d in charge-limit-2026-10-26 fn-hotkeys-ec2-2026-10-26 airplane-modem-2026-10-27 charge-limit-ui-2026-10-27; do
    ( cd "$OVR/$d" && sha256sum -c --quiet SHA256SUMS ) || { echo "FAIL $d SHA256SUMS"; exit 1; }
done
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    install -D -m 0644 -o root -g root "$OVR/charge-limit-2026-10-26/files/lib/modules/$KR/updates/s2mm006.ko" "$R/lib/modules/$KR/updates/s2mm006.ko"
    install -D -m 0644 -o root -g root "$OVR/fn-hotkeys-ec2-2026-10-26/files/lib/modules/$KR/updates/book3go-ec2.ko" "$R/lib/modules/$KR/updates/book3go-ec2.ko"
    install -D -m 0644 -o root -g root "$OVR/fn-hotkeys-ec2-2026-10-26/files/etc/modules-load.d/book3go-ec2.conf" "$R/etc/modules-load.d/book3go-ec2.conf"
    for d in airplane-modem-2026-10-27 charge-limit-ui-2026-10-27; do
        ( cd "$OVR/$d" && find etc usr -type f ) | while read -r p; do
            m=0644; case "$p" in usr/local/sbin/*|usr/local/libexec/*) m=0755;; esac
            install -D -m $m -o root -g root "$OVR/$d/$p" "$R/$p"
        done
    done
    chmod 0755 "$R/usr/share/gnome-shell/extensions/book3go-charge@book3go"
    install -m 0644 -o root -g root "$OVR/etc/dconf/db/local.d/30-book3go-user-defaults" "$R/etc/dconf/db/local.d/30-book3go-user-defaults"
    chroot "$R" env PATH=/usr/sbin:/usr/bin:/sbin:/bin dconf update
    chroot "$R" depmod -a $KR
    rm -f "$R/etc/modprobe.d/book3go-charge-limit.conf"   # default OFF
    echo "-- $R: s2mm006 v3.0, book3go-ec2, airplane->modem, charge-limit QS installed"
done


echo "== 9r141. kbd-retrigger helper, Wi-Fi MAC stable, RTC lag, fq_codel, noclkig test entry + guard, AppArmor built in but off, fallback generator (CHANGES 135) =="
# r141_finalize.sh runs exactly this section (sed between this header and FIX_ROOTFS_DONE).
OVR="$PORT/installed-overlay"; KR=7.3.0-dirty; D141="$OVR/r141-2026-10-27"
( cd "$D141/files" && sha256sum -c --quiet ../SHA256SUMS ) || { echo "FAIL r141 overlay SHA256SUMS"; exit 1; }
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    ( cd "$D141/files" && find . -type f | sed 's|^\./||' ) | while read -r p; do
        m=0644; case "$p" in usr/local/sbin/*) m=0755;; esac
        install -D -m $m -o root -g root "$D141/files/$p" "$R/$p"
    done
    mkdir -p "$R/etc/systemd/system/sysinit.target.wants" "$R/etc/systemd/system/timers.target.wants" "$R/etc/systemd/system/multi-user.target.wants"
    ln -sfn ../book3go-rtc-lag.service "$R/etc/systemd/system/sysinit.target.wants/book3go-rtc-lag.service"
    ln -sfn ../book3go-rtc-lag-learn.timer "$R/etc/systemd/system/timers.target.wants/book3go-rtc-lag-learn.timer"
    ln -sfn ../book3go-noclkig-guard.service "$R/etc/systemd/system/multi-user.target.wants/book3go-noclkig-guard.service"
    ln -sfn ../book3go-kbd-retrigger.service "$R/etc/systemd/system/multi-user.target.wants/book3go-kbd-retrigger.service"
    grep -qx rtc-pm8xxx "$R/etc/initramfs-tools/modules" || echo rtc-pm8xxx >> "$R/etc/initramfs-tools/modules"
    C="$R/etc/default/grub.d/10-book3go.cfg"
    grep -q 'apparmor=0' "$C" || printf '%s\n' '# r141 (CHANGES 135): AppArmor is built in since r141 but stays off until the staged test passes (book3go-aa entry).' 'GRUB_CMDLINE_LINUX="$GRUB_CMDLINE_LINUX apparmor=0"' >> "$C"
    echo "-- $R: r141 files (kbd-retrigger helper, MAC stable, rtc-lag, fq_codel, noclkig guard), rtc-pm8xxx in initramfs, apparmor=0"
done
install -D -m 0755 "$PORT/grub-42_book3go" "$INST/etc/grub.d/42_book3go"
install -D -m 0755 "$PORT/grub-43_book3go-fallback" "$INST/etc/grub.d/43_book3go-fallback"
sh -n "$INST/etc/grub.d/42_book3go" && sh -n "$INST/etc/grub.d/43_book3go-fallback" || { echo "FAIL r141 grub generators syntax" >&2; exit 1; }

echo "== 9r142. security on (user decision 2026-10-28): AppArmor enforce, lockdown=integrity, signed modules; s2mm006 v3.1; DP EDID override retired (CHANGES 137) =="
# r142_finalize.sh runs exactly this section (sed between this header and FIX_ROOTFS_DONE).
# Signed updates/ modules come from /root/r142/mods-signed (sign_modules.sh; the private key never enters a tree).
D142="$PORT/installed-overlay/s2mm006-v3.1-2026-10-28"; S142="$PORT/installed-overlay/r142-security-2026-10-28"; MS=/root/r142/mods-signed
( cd "$D142" && sha256sum -c --quiet SHA256SUMS ) && ( cd "$S142/files" && sha256sum -c --quiet ../SHA256SUMS ) || { echo "FAIL r142 overlay SHA256SUMS"; exit 1; }
AADEB="$PORT/extra-debs/apparmor_5.0.2-0ubuntu1~26.04.1_arm64.deb"   # LIVE never had the apparmor package
[ "$(sha256sum < "$AADEB" | cut -c1-64)" = a52c7f51205dfebaa8dfc4d39069ead060adb30bcde87c3253272159bef8992b ] || { echo "FAIL apparmor deb sha256"; exit 1; }
for R in "$LIVE" "$INST"; do
    [ -d "$R" ] || continue
    if [ "$(dpkg-query --admindir="$R/var/lib/dpkg" -W -f='${Status}' apparmor 2>/dev/null)" != "install ok installed" ]; then
        cp "$AADEB" "$R/tmp/aa.deb"; chroot "$R" env PATH=/usr/sbin:/usr/bin:/sbin:/bin DEBIAN_FRONTEND=noninteractive dpkg -i --force-confold --force-confdef /tmp/aa.deb >/dev/null; rm -f "$R/tmp/aa.deb"
    fi
    rm -f "$R"/etc/apparmor.d/*.dpkg-dist "$R"/etc/apparmor.d/*.dpkg-old   # overlay profiles (installed below) win
    chroot "$R" systemctl enable apparmor.service >/dev/null 2>&1
    U="$R/lib/modules/7.3.0-dirty/updates"
    for m in $(cd $MS && find . -name '*.ko' | sed 's|^\./||'); do case $m in msm.ko) d=msm/msm.ko;; nft/*) d=${m#nft/};; s2mm006.ko) continue;; *) d=$m;; esac
        install -D -m 0644 -o root -g root "$MS/$m" "$U/$d"; done
    install -D -m 0644 -o root -g root "$D142/files/lib/modules/7.3.0-dirty/updates/s2mm006.ko" "$U/s2mm006.ko"
    ( cd "$S142/files" && find . -type f | sed 's|^\./||' ) | while read -r p; do m=0644; case "$p" in usr/local/libexec/*) m=0755;; esac; install -D -m $m -o root -g root "$S142/files/$p" "$R/$p"; done
    # login screen follows the user's last monitor choice (CHANGES 138): user path unit -> polkit-allowed system oneshot
    mkdir -p "$R/etc/systemd/user/default.target.wants"
    ln -sfn ../book3go-monitors-sync.path "$R/etc/systemd/user/default.target.wants/book3go-monitors-sync.path"
    ln -sfn ../book3go-monitors-sync.service "$R/etc/systemd/user/default.target.wants/book3go-monitors-sync.service"
    rm -f "$R/usr/local/sbin/book3go-dp-edid-rb" "$R/usr/local/sbin/book3go-dp-edid-mode" "$R/etc/systemd/system/book3go-dp-edid-rb.service" \
          "$R/etc/systemd/system/graphical.target.wants/book3go-dp-edid-rb.service" "$R/etc/udev/rules.d/99-book3go-dp-edid-rb.rules" "$R/usr/lib/firmware/edid/zsl-zeuslap-rb144.bin"
    rmdir "$R/usr/lib/firmware/edid" 2>/dev/null || true
    chroot "$R" depmod -a 7.3.0-dirty
    echo "-- $R: signed updates/, s2mm006 v3.1, AppArmor profiles enforce + fusermount3 local, lockdown cmdline, dp-edid-rb removed"
done
install -D -m 0755 "$PORT/grub-42_book3go" "$INST/etc/grub.d/42_book3go"   # book3go-nolockdown replaces book3go-aa
sh -n "$INST/etc/grub.d/42_book3go" || { echo "FAIL 42_book3go syntax" >&2; exit 1; }
echo FIX_ROOTFS_DONE
