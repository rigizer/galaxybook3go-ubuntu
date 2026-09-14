#!/bin/bash
# Repair the firmware symlinks that this project's own .zst sweep broke.
#
# What happened. Ubuntu 26.04 ships linux-firmware zstd-compressed, and this
# kernel has CONFIG_FW_LOADER_COMPRESS unset, so fix_rootfs.sh decompresses the
# tree. That sweep is:
#
#     find "$R/lib/firmware" "$R/usr/lib/firmware" -name '*.zst' -type f
#
# -type f means REGULAR FILES ONLY. linux-firmware also ships dedup symlinks
# whose names end in .zst and whose targets end in .zst. The sweep skipped the
# links, decompressed their targets, and deleted the target .zst files -- so
# every one of those links was left pointing at a name that no longer exists.
#
#     hpnv21.bin.zst -> hpnv21.b9f.zst     (target deleted)
#     hpnv21.b9f                            (what the target became)
#     hpnv21.bin                            MISSING
#
# 94 firmware names became unloadable. The 24.04 pipeline did not have this bug
# because build_fw_pkg.sh carried a re-point loop; it was never ported to the
# 26.04 path.
#
# This was misdiagnosed twice as "an upstream Ubuntu dedup artifact". It is not:
# the 24.04 tree built by the older script has hpnv21.bin as a real 6602-byte
# file. The reason nothing broke in practice is luck -- WCN6750 Bluetooth uses
# the "Moselle" ms* files, which are regular files, not the "Hastings" hp* links.
#
# The repair: for a link NAME.zst -> TARGET.zst, create NAME -> TARGET and drop
# the dead .zst link, but only when TARGET actually exists after decompression.
set -euo pipefail

fixed=0; skipped=0; removed=0

for R in "$@"; do
    [ -d "$R" ] || { echo "skip: $R does not exist"; continue; }
    echo "== $R =="
    for d in "$R/lib/firmware" "$R/usr/lib/firmware"; do
        [ -d "$d" ] || continue
        # -xtype l = the link itself is fine, its target is missing.
        while IFS= read -r link; do
            [ -n "$link" ] || continue
            case "$link" in *.zst) ;; *) continue ;; esac

            tgt=$(readlink "$link")
            case "$tgt" in *.zst) newtgt="${tgt%.zst}" ;; *) newtgt="$tgt" ;; esac
            newlink="${link%.zst}"

            # Resolve the new target relative to the link's own directory,
            # because these targets are relative paths, sometimes with ../..
            dir=$(dirname "$link")
            case "$newtgt" in
                /*) probe="$newtgt" ;;
                *)  probe="$dir/$newtgt" ;;
            esac

            if [ -e "$probe" ]; then
                ln -sfn "$newtgt" "$newlink"
                rm -f "$link"
                fixed=$((fixed + 1))
            else
                # Target genuinely absent even decompressed: the dead link is
                # worse than nothing, because it makes the firmware look present.
                rm -f "$link"
                removed=$((removed + 1))
            fi
        done < <(find "$d" -xtype l 2>/dev/null)
    done
done

echo
echo "re-pointed: $fixed   removed (no target at all): $removed"
