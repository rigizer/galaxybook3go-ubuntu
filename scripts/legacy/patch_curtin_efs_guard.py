#!/usr/bin/env python3
"""r112: make curtin itself refuse the Galaxy Book3 Go firmware/EFS LUNs.

usage: patch_curtin_efs_guard.py <curtin/commands/block_meta.py>

Appends a block (idempotent, marked) to curtin's block_meta.py that wraps the
three disk resolvers every storage action goes through:
    get_path_to_storage_volume   (all actions, v1 and v2; block_meta_v2 and
                                  curthooks import it by name AFTER this module
                                  has executed, so they get the wrapper)
    v1_get_path_to_disk, v2_get_path_to_disk
After the original resolver returns a device, its WHOLE disk is looked up in
sysfs and the call raises ValueError if that disk
    - is UFS LUN 1-5 (.../1d84000.ufshc/.../N:0:0:[1-5]/block/sdX), or
    - carries a partition named modemst1, modemst2, fsg or fsc (EFS/IMEI).
This is independent of the read-only protection (book3go-protect-luns) and of
the r108 serial guard (patch_curtin_disk_guard.py): the installer cannot even
name such a disk as a target. Applied to EVERY curtin copy in the live tree
(the text installer's subiquity snap and the desktop installer snap).
_BOOK3GO_EFS_SYS overrides /sys for fixtures (fixtures/test-r112-efs-guard.py).
"""
import pathlib
import py_compile
import sys

MARK = "book3go: refuse firmware/EFS LUNs (r112)"
BLOCK = '''

# ''' + MARK + '''
import os as _b3g_os
import re as _b3g_re
_BOOK3GO_EFS_SYS = "/sys"
_BOOK3GO_FW_PATH = _b3g_re.compile(r"/1d84000\\.ufshc/.*:0:0:[1-5]/block/[^/]+$")
_BOOK3GO_EFS_NAMES = ("modemst1", "modemst2", "fsg", "fsc")


def _book3go_whole_disk(kname):
    base = _b3g_os.path.join(_BOOK3GO_EFS_SYS, "class", "block", kname)
    if _b3g_os.path.exists(_b3g_os.path.join(base, "partition")):
        return _b3g_os.path.basename(_b3g_os.path.dirname(_b3g_os.path.realpath(base)))
    return kname


def _book3go_refuse(path, what):
    if not isinstance(path, str) or not path:
        return path
    kname = _b3g_os.path.basename(_b3g_os.path.realpath(path))
    disk = _book3go_whole_disk(kname)
    sysd = _b3g_os.path.realpath(_b3g_os.path.join(_BOOK3GO_EFS_SYS, "class", "block", disk))
    reason = None
    if _BOOK3GO_FW_PATH.search(sysd):
        reason = "UFS firmware LUN (%s)" % sysd
    else:
        try:
            for ent in sorted(_b3g_os.listdir(sysd)):
                ue = _b3g_os.path.join(sysd, ent, "uevent")
                if ent.startswith(disk) and _b3g_os.path.isfile(ue):
                    with open(ue) as fh:
                        for line in fh:
                            if line.strip() in ["PARTNAME=" + n for n in _BOOK3GO_EFS_NAMES]:
                                reason = "carries EFS partition %s (%s)" % (line.strip()[9:], ent)
        except OSError:
            pass
    if reason:
        raise ValueError("book3go EFS guard: REFUSING %s -> %s: disk %s is a %s"
                         % (what, path, disk, reason))
    return path


_book3go_efs_orig_gptsv = get_path_to_storage_volume
def get_path_to_storage_volume(volume, storage_config):
    return _book3go_refuse(_book3go_efs_orig_gptsv(volume, storage_config), "volume %r" % (volume,))


_book3go_efs_orig_v1 = v1_get_path_to_disk
def v1_get_path_to_disk(vol):
    return _book3go_refuse(_book3go_efs_orig_v1(vol), "v1 disk %r" % (vol.get("id") if isinstance(vol, dict) else vol,))


_book3go_efs_orig_v2 = v2_get_path_to_disk
def v2_get_path_to_disk(vol):
    return _book3go_refuse(_book3go_efs_orig_v2(vol), "v2 disk %r" % (vol.get("id") if isinstance(vol, dict) else vol,))
'''


def main(path):
    p = pathlib.Path(path)
    src = p.read_text(encoding="utf-8")
    if MARK in src:
        print("OK   %s already carries the r112 EFS guard" % p)
        return
    for need in ("\ndef get_path_to_storage_volume(", "\ndef v1_get_path_to_disk(", "\ndef v2_get_path_to_disk("):
        if need not in src:
            raise SystemExit("FAIL %s: %s not found; refusing an unverified patch" % (p, need.strip()))
    new = src.rstrip("\n") + "\n" + BLOCK
    compile(new, str(p), "exec")          # refuse to write a module that does not compile
    p.write_text(new, encoding="utf-8")
    print("OK   %s: r112 EFS guard appended" % p)


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    main(sys.argv[1])
