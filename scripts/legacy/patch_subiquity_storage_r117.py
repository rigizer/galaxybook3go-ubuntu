#!/usr/bin/env python3
"""r117: guided ESP = 512 MiB FAT32 (supersedes the r113 200 MiB pin).

Why: the laptop's UFS LUN0 has 4096-byte logical sectors. curtin formats the
ESP with `mkfs.vfat -F 32 -S 4096 -s 1` (one 4 KiB sector per cluster), so a
200 MiB ESP has ~51k clusters, below the FAT32 minimum of 65,525. Linux mounts
it anyway; UEFI types FAT by cluster count and cannot read it (README 3.148).
512 MiB gives ~130k clusters at 4 KiB, ~2x the minimum.

Applies to every subiquity copy given (text installer snap and desktop
installer snap), on top of the r113 patch (or on a pristine sizes.py):
  subiquity/common/filesystem/sizes.py: uefi_scale min == max == 512 MiB.
The r113 DIRECT/no-LVM default (guided.py) is left as r113 made it; this
script asserts it is present.

Usage: patch_subiquity_storage_r117.py SUBIQUITY_PKG_DIR ...
Idempotent (marker); fails if no known anchor is found.
"""
import pathlib
import sys

MARK = "book3go r117: ESP pinned to 512 MiB (FAT32 >= 65525 clusters at 4096-byte sectors)"
LVMMARK = "book3go r113: guided default DIRECT (no LVM)"
NEW = (
    "# " + MARK + "\n"
    "uefi_scale = PartitionScaleFactors(minimum=512 * MiB, priority=538, maximum=512 * MiB)\n"
)
OLDS = [
    # r113-patched copy (both lines are replaced)
    "# book3go r113: ESP pinned to 200 MiB\n"
    "uefi_scale = PartitionScaleFactors(minimum=200 * MiB, priority=538, maximum=200 * MiB)\n",
    # pristine store copy
    "uefi_scale = PartitionScaleFactors(minimum=538 * MiB, priority=538, maximum=1075 * MiB)\n",
]


def fail(msg):
    print("FAIL:", msg, file=sys.stderr)
    sys.exit(1)


def main():
    if len(sys.argv) < 2:
        fail("usage: %s SUBIQUITY_PKG ..." % sys.argv[0])
    for arg in sys.argv[1:]:
        pkg = pathlib.Path(arg)
        sizes = pkg / "common/filesystem/sizes.py"
        guided = pkg / "ui/views/filesystem/guided.py"
        if not sizes.is_file() or not guided.is_file():
            fail("%s is not a subiquity package dir" % pkg)
        if LVMMARK not in guided.read_text():
            fail("%s lacks the r113 DIRECT default" % guided)
        text = sizes.read_text()
        if MARK in text:
            if NEW not in text or text.count("uefi_scale =") != 1:
                fail("%s: r117 marker present but text differs" % sizes)
            print("   already patched:", sizes)
            continue
        hits = [o for o in OLDS if text.count(o) == 1]
        if len(hits) != 1:
            fail("%s: expected exactly one known uefi_scale anchor, found %d" % (sizes, len(hits)))
        new = text.replace(hits[0], NEW)
        if new.count("uefi_scale =") != 1:
            fail("%s: uefi_scale defined %d times after patch" % (sizes, new.count("uefi_scale =")))
        compile(new, str(sizes), "exec")
        sizes.write_text(new)
        for pyc in sizes.parent.glob("__pycache__/sizes.*.pyc"):
            pyc.unlink()
        print("   patched:", sizes)


if __name__ == "__main__":
    main()
