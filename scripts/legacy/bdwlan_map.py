#!/usr/bin/env python3
"""Build the ath11k-bdencoder JSON mapping for the Samsung bdwlan.eXX set."""
import json

src = "/root/extract2/fw2/qcwlan7280.inf_arm64_abec5aef8da3c895"
ids = [1, 2, 3, 4, 5, 6, 7, 9, 10]  # e01..e07, e09, e0a
board = []
for i in ids:
    name = f"bus=ahb,qmi-chip-id=1,qmi-board-id={i}"
    board.append({"names": [name], "data": f"{src}/bdwlan.e{i:02x}"})
# Default/fallback entry (no qmi-board-id suffix) from the plain .elf copy.
board.append({"names": ["bus=ahb,qmi-chip-id=1"], "data": f"{src}/bdwlan.elf"})

regdb_names = [f"bus=ahb,qmi-chip-id=1,qmi-board-id={i}" for i in ids] + [
    "bus=ahb,qmi-chip-id=1,qmi-board-id=255",
    "bus=ahb,qmi-chip-id=1",
]
mapping = [{"board": board, "regdb": [{"names": regdb_names, "data": f"{src}/regdb.bin"}]}]

with open("/root/bdf-work/samsung_map.json", "w") as f:
    json.dump(mapping, f, indent=1)
print("wrote /root/bdf-work/samsung_map.json")
