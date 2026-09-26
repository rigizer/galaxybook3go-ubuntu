#!/usr/bin/env python3
"""Patch curtin's disk resolver to reject ambiguous/mismatched serials."""
import pathlib
import re
import sys
import os

MARK = "book3go: reject ambiguous or path-mismatched serial resolution"
# r108 (R108-PLAN section 4, I-2): the guard must engage on the serial format
# book3go-serial-lun really emits: "<scsi_id serial>_LUN<n>", on this machine
# 2SAMSUNG_LUN0..2SAMSUNG_LUN5 (also what the live probe-data shows). r107
# tested serial.startswith("BOOK3GO-UFS-LUN"), a prefix nothing emits, so the
# strict path never ran on the device and every serial fell straight through
# to curtin's substring resolver. The second guard needed a wwn this machine
# does not have. Both now engage on the LUN pattern.
LUN_SERIAL_RE = r"^.+_LUN[0-9]+$"
LUNMARK = "book3go: LUN serial guard pattern " + LUN_SERIAL_RE

_FALLBACK = '''

# {mark}
_book3go_original_v1_get_path_to_disk = v1_get_path_to_disk
def v1_get_path_to_disk(info, *args, **kwargs):
    result = _book3go_original_v1_get_path_to_disk(info, *args, **kwargs)
    serial = info.get("serial") if isinstance(info, dict) else None
    if serial is not None:
        matches = get_device_paths_from_serial(serial)
        if len(matches) != 1:
            raise ValueError("book3go disk guard: serial %r matched %d disks" % (serial, len(matches)))
        if result != matches[0]:
            raise ValueError("book3go disk guard: WRONG DISK: serial %r resolves to %s, configured path is %s" % (serial, matches[0], result))
    return result
'''

_GUARD = '''

# {mark}
# {lunmark}
import os
import re as _book3go_re
_BOOK3GO_LUN_SERIAL = _book3go_re.compile(r"{lunre}")
# Module-level so the offline fixture can point them at a fake tree.
_BOOK3GO_BY_ID = "/dev/disk/by-id"
_BOOK3GO_SYS_BLOCK = "/sys/class/block"
_book3go_original_lookup_disk = block.lookup_disk
def _book3go_lookup_disk(serial):
    # Curtin's stock resolver uses substring matching and silently chooses the
    # shortest /dev/disk/by-id entry. For our generated UFS serials, require
    # exactly one whole disk and then confirm curtin resolves to that disk.
    if not isinstance(serial, str) or not _BOOK3GO_LUN_SERIAL.match(serial):
        return _book3go_original_lookup_disk(serial)
    needle = serial.replace(" ", "_")
    by_id = _BOOK3GO_BY_ID
    candidates = set()
    for name in os.listdir(by_id):
        if needle not in name:
            continue
        target = os.path.realpath(os.path.join(by_id, name))
        device = os.path.basename(target)
        sysfs = os.path.join(_BOOK3GO_SYS_BLOCK, device)
        if os.path.exists(sysfs) and not os.path.exists(os.path.join(sysfs, "partition")):
            candidates.add(target)
    if len(candidates) != 1:
        raise ValueError("book3go disk guard: serial %r matched %d whole disks" % (serial, len(candidates)))
    result = _book3go_original_lookup_disk(serial)
    if os.path.realpath(result) not in candidates:
        raise ValueError("book3go disk guard: WRONG DISK for serial %r: resolved %s, candidates %s" % (serial, result, sorted(candidates)))
    return result
block.lookup_disk = _book3go_lookup_disk

_book3go_original_v1_get_path_to_disk = v1_get_path_to_disk
def v1_get_path_to_disk(vol):
    result = _book3go_original_v1_get_path_to_disk(vol)
    serial = vol.get("serial") if isinstance(vol, dict) else None
    if serial and (vol.get("wwn") or (isinstance(serial, str) and _BOOK3GO_LUN_SERIAL.match(serial))):
        serial_path = block.lookup_disk(serial)
        if os.path.realpath(result) != os.path.realpath(serial_path):
            raise ValueError("book3go disk guard: WRONG DISK: serial %r resolves to %s, configured identifiers selected %s" % (serial, serial_path, result))
    return result
'''


def patch(path):
    source = path.read_text(encoding="utf-8")
    if MARK in source:
        if LUNMARK in source or "block.lookup_disk" not in source:
            return
        # r108: the rootfs26 snap in the build container was patched IN PLACE
        # by r107 (prefix-only guard appended at the end). Cut that appended
        # block off -- everything from its "# <MARK>" line on is ours -- and
        # apply the current guard to what remains. Refuse if the cut would not
        # leave curtin's own resolver behind.
        cut = source.find("\n\n# " + MARK)
        if cut < 0 or "_book3go_" in source[:cut] or not re.search(r"^def v1_get_path_to_disk\(", source[:cut], re.M):
            raise SystemExit(f"FAIL {path}: carries an older book3go guard that cannot be cut off cleanly; start from a pristine module")
        source = source[:cut] + "\n"
    if not re.search(r"^def v1_get_path_to_disk\(", source, re.M):
        raise SystemExit(f"FAIL {path}: v1_get_path_to_disk not found")
    if "block.lookup_disk" not in source and "get_device_paths_from_serial" in source:
        # Keep the small API-shaped fixture (and older curtin builds) useful.
        path.write_text(source + _FALLBACK.format(mark=MARK), encoding="utf-8")
        return
    if "block.lookup_disk" not in source:
        raise SystemExit(f"FAIL {path}: expected curtin block.lookup_disk resolver not found; refusing an unverified patch")
    path.write_text(source + _GUARD.format(mark=MARK, lunmark=LUNMARK, lunre=LUN_SERIAL_RE), encoding="utf-8")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("usage: patch_curtin_disk_guard.py /path/to/block_meta.py")
    patch(pathlib.Path(sys.argv[1]))
