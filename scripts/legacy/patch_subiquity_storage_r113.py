#!/usr/bin/env python3
"""r113: default guided storage = ESP 200 MiB (fat32) + ext4 / on the rest.

Applies to every subiquity copy given (text installer snap and the desktop
installer snap ship their own subiquity; sizes.py and guided.py are identical
in both as of subiquity snap current / ubuntu-desktop-bootstrap rev 664).

  1. subiquity/common/filesystem/sizes.py: uefi_scale pinned to 200 MiB
     (minimum == maximum), so get_efi_size() is exactly 200 MiB for every disk
     and the install-min estimate (room_for_esp) uses the same number.
  2. subiquity/ui/views/filesystem/guided.py: the TUI guided form starts with
     "Set up this disk as an LVM group" UNCHECKED, so Enter-Enter gives
     GuidedCapability.DIRECT (one ext4 / partition, no /boot, no LVM).
     The desktop client already posts DIRECT for "erase disk" (r112 dry-run
     log: capability=<GuidedCapability.DIRECT: 2>).

No swap partition: guided_direct never makes one; curtin creates /swap.img
(a swapfile) because the model's swap stays None.

Usage: patch_subiquity_storage_r113.py SNAP_ROOT_OR_SUBIQUITY_PKG_DIR ...
Idempotent (marker strings); fails if an anchor is missing.
"""
import pathlib
import sys

MARK = "book3go r113: ESP pinned to 200 MiB"
LVMMARK = "book3go r113: guided default DIRECT (no LVM)"

SIZES_OLD = "uefi_scale = PartitionScaleFactors(minimum=538 * MiB, priority=538, maximum=1075 * MiB)\n"
SIZES_NEW = (
    "# " + MARK + "\n"
    "uefi_scale = PartitionScaleFactors(minimum=200 * MiB, priority=538, maximum=200 * MiB)\n"
)
GUIDED_OLD = '        super().__init__(parent, initial={"use_lvm": True})\n'
GUIDED_NEW = (
    "        # " + LVMMARK + "\n"
    '        super().__init__(parent, initial={"use_lvm": False})\n'
)


def fail(msg):
    print("FAIL:", msg, file=sys.stderr)
    sys.exit(1)


def find_pkg(arg):
    p = pathlib.Path(arg)
    if (p / "common/filesystem/sizes.py").is_file():
        return p
    hits = [c for c in (p / "lib/python3.12/site-packages/subiquity",
                        p / "bin/subiquity/subiquity")
            if (c / "common/filesystem/sizes.py").is_file()]
    if len(hits) != 1:
        fail("%s: expected exactly one subiquity package, found %d" % (arg, len(hits)))
    return hits[0]


def patch(path, old, new, mark):
    text = path.read_text()
    if mark in text:
        if new not in text:
            fail("%s: marker present but patched text differs" % path)
        print("   already patched:", path)
        return
    if text.count(old) != 1:
        fail("%s: anchor found %d times (version mismatch?): %r" % (path, text.count(old), old.strip()))
    path.write_text(text.replace(old, new))
    for pyc in path.parent.glob("__pycache__/%s.*.pyc" % path.stem):
        pyc.unlink()
    print("   patched:", path)


def main():
    if len(sys.argv) < 2:
        fail("usage: %s SNAP_ROOT|SUBIQUITY_PKG ..." % sys.argv[0])
    for arg in sys.argv[1:]:
        pkg = find_pkg(arg)
        patch(pkg / "common/filesystem/sizes.py", SIZES_OLD, SIZES_NEW, MARK)
        patch(pkg / "ui/views/filesystem/guided.py", GUIDED_OLD, GUIDED_NEW, LVMMARK)


if __name__ == "__main__":
    main()
