#!/bin/bash
# Rebuild board-2-samsung.bin so the default BDF also answers to board-id 255.
#
# Why WiFi failed even after WPSS booted:
#   ath11k: chip_id 0x1 chip_family 0xb board_id 0xff soc_id 0xffffffff
#   ath11k: failed to fetch board data for bus=ahb,qmi-chip-id=1,qmi-board-id=255
#           from ath11k/WCN6750/hw1.0/board-2.bin
#   ath11k: qmi failed to download BDF:-2
#
# The chip reports board_id 0xff = 255, which in Qualcomm's scheme means "no
# board ID is fused, use the default BDF". Upstream board-2.bin honours that:
#   BoardNames[9]: 'bus=ahb,qmi-chip-id=1,qmi-board-id=255'
#
# Our repack did not. bdwlan_map.py derives each name from the file extension,
# mapping bdwlan.eNN -> qmi-board-id=<NN hex>. The default file is named
# `bdwlan.elf`, whose extension is not a hex number, so it fell through to the
# bare `bus=ahb,qmi-chip-id=1` name and the 255 entry vanished:
#   BoardNames[9]: 'bus=ahb,qmi-chip-id=1'
#
# So the BDF the device needs was in the package all along under the wrong
# name. Give the default entry both names, exactly as upstream does.
set -euo pipefail

W=/root/bdf-work
BD=/root/qca-swiss-army-knife/tools/scripts/ath11k/ath11k-bdencoder
MAP="$W/samsung_map.json"

echo "== before =="
python3 "$BD" -i "$W/board-2-samsung.bin" | grep "BoardNames" | tail -2

cp "$MAP" "$MAP.bak"
python3 - "$MAP" <<'PYEOF'
import json, sys

path = sys.argv[1]
with open(path) as fh:
    doc = json.load(fh)

DEFAULT = "bus=ahb,qmi-chip-id=1"
BOARD255 = "bus=ahb,qmi-chip-id=1,qmi-board-id=255"

changed = 0
for group in doc:
    for entry in group.get("board", []):
        names = entry.get("names", [])
        # The default BDF is the one carrying the bare chip-id name. Add the
        # 255 alias ahead of it so ath11k's exact lookup succeeds; keep the
        # bare name too, since that is the fallback ath11k tries next.
        if names == [DEFAULT]:
            entry["names"] = [BOARD255, DEFAULT]
            changed += 1

if not changed:
    raise SystemExit("no default board entry found; mapping already fixed?")
with open(path, "w") as fh:
    json.dump(doc, fh, indent=1)
print("patched %d default board entr%s" % (changed, "y" if changed == 1 else "ies"))
PYEOF

echo "== re-encode =="
cd "$W"
python3 "$BD" -c samsung_map.json
# ath11k-bdencoder writes board-2.bin in the working directory; keep our name.
mv -f board-2.bin board-2-samsung.bin.new 2>/dev/null || true
if [ -f board-2-samsung.bin.new ]; then
    mv -f board-2-samsung.bin.new board-2-samsung.bin
fi

echo "== after =="
python3 "$BD" -i "$W/board-2-samsung.bin" | grep "BoardNames" | tail -3
echo
if python3 "$BD" -i "$W/board-2-samsung.bin" | grep -q "BoardNames.*qmi-board-id=255"; then
    echo "OK   board-id 255 is now present"
else
    echo "FAIL board-id 255 still missing" >&2
    exit 1
fi
ls -la "$W/board-2-samsung.bin"
echo BDF_255_FIXED
