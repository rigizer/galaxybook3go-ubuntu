#!/usr/bin/env python3
"""r117: strengthen the r112 curtin EFS guard (patch_curtin_efs_guard.py) with two rules that
do NOT depend on the kernel's partition list (realinst dev run 3: the kernel had not re-read the
decoy's GPT, sysfs had no PARTNAME, the r112 name rule saw nothing and curtin wiped the decoy):

  1. ON-DISK GPT: read the whole disk's primary GPT straight from its sectors (logical block size
     from sysfs queue/logical_block_size, header at LBA 1, entry array per the header) and refuse
     if any entry name is modemst1, modemst2, fsg or fsc.
  2. IDENTITY: if the disk sits under the UFS host (1d84000.ufshc), it must be SCSI LUN 0
     (.../N:0:0:0/block/sdX); any other UFS LUN is refused (r112 refused LUN 1-5 only).
     Disks that are not on the UFS host (USB sticks, loop devices) are not UFS LUNs; they
     are still subject to rule 1 and the r112 rules.
  Fail closed: if the disk's sysfs node cannot be resolved, its sector size is unreadable,
  or the device cannot be opened/read, the call raises.

The wrapper sits on top of the r112 wrappers (same three resolvers). Idempotent (marker).
usage: patch_curtin_efs_guard_r117.py <curtin/commands/block_meta.py>
_BOOK3GO_R117_SYS overrides /sys for fixtures.
"""
import pathlib
import sys

MARK = "book3go r117: EFS guard reads the on-disk GPT and the UFS LUN identity"
BLOCK = '''
# ''' + MARK + '''
import os as _b3g7_os
import re as _b3g7_re
import struct as _b3g7_struct
_BOOK3GO_R117_SYS = "/sys"
_B3G7_UFS = _b3g7_re.compile(r"/1d84000\\.ufshc/")
_B3G7_LUN0 = _b3g7_re.compile(r"/[0-9]+:0:0:0/block/[^/]+$")
_B3G7_EFS = ("modemst1", "modemst2", "fsg", "fsc")


def _b3g7_gpt_names(dev, lbs):
    # names of every primary-GPT entry; the header is looked for at the device's logical block
    # size AND at the other common size (512/4096), so a table written with another sector size
    # is still read. A protective MBR (type 0xEE) without any valid primary header fails closed.
    with open(dev, "rb") as fh:
        mbr = fh.read(512)
        found = None
        for bs in [lbs] + [x for x in (512, 4096) if x != lbs]:
            fh.seek(bs)
            hdr = fh.read(92)
            if len(hdr) == 92 and hdr[:8] == b"EFI PART":
                found = (bs, hdr)
                break
        if found is None:
            if len(mbr) == 512 and mbr[510:512] == bytes((0x55, 0xAA)) and any(mbr[446 + 16 * i + 4] == 0xEE for i in range(4)):
                raise ValueError("book3go r117 EFS guard: REFUSING %s: it has a protective MBR but no readable primary GPT header" % dev)
            return []
        bs, hdr = found
        ent_lba, n_ent, ent_sz = _b3g7_struct.unpack_from("<QII", hdr, 72)
        if not (0 < n_ent <= 4096 and 128 <= ent_sz <= 4096):
            raise ValueError("book3go r117 EFS guard: REFUSING %s: implausible GPT header" % dev)
        fh.seek(ent_lba * bs)
        raw = fh.read(n_ent * ent_sz)
    names = []
    for i in range(n_ent):
        e = raw[i * ent_sz:(i + 1) * ent_sz]
        if len(e) < 128 or e[:16] == bytes(16):
            continue
        names.append(e[56:128].decode("utf-16-le", "replace").split(chr(0))[0])
    return names


def _book3go_r117_refuse(path, what):
    if not isinstance(path, str) or not path:
        return path
    try:
        kname = _b3g7_os.path.basename(_b3g7_os.path.realpath(path))
        base = _b3g7_os.path.join(_BOOK3GO_R117_SYS, "class", "block", kname)
        if not _b3g7_os.path.exists(base):
            raise OSError("no sysfs node %s" % base)
        if _b3g7_os.path.exists(_b3g7_os.path.join(base, "partition")):
            disk = _b3g7_os.path.basename(_b3g7_os.path.dirname(_b3g7_os.path.realpath(base)))
        else:
            disk = kname
        sysd = _b3g7_os.path.realpath(_b3g7_os.path.join(_BOOK3GO_R117_SYS, "class", "block", disk))
        with open(_b3g7_os.path.join(sysd, "queue", "logical_block_size")) as fh:
            lbs = int(fh.read().strip())
        devnode = "/dev/" + disk
        if _BOOK3GO_R117_SYS != "/sys":
            devnode = _b3g7_os.path.join(_BOOK3GO_R117_SYS, "dev-" + disk)   # fixture image
        names = _b3g7_gpt_names(devnode, lbs)
    except ValueError:
        raise
    except Exception as e:
        raise ValueError("book3go r117 EFS guard: REFUSING %s -> %s: cannot establish the disk's identity (%s)"
                         % (what, path, e))
    if _B3G7_UFS.search(sysd) and not _B3G7_LUN0.search(sysd):
        raise ValueError("book3go r117 EFS guard: REFUSING %s -> %s: disk %s is a UFS LUN other than LUN 0 (%s)"
                         % (what, path, disk, sysd))
    hit = [n for n in names if n in _B3G7_EFS]
    if hit:
        raise ValueError("book3go r117 EFS guard: REFUSING %s -> %s: the on-disk GPT of %s carries EFS partition(s) %s"
                         % (what, path, disk, ",".join(hit)))
    return path


_book3go_r117_orig_gptsv = get_path_to_storage_volume
def get_path_to_storage_volume(volume, storage_config):
    return _book3go_r117_refuse(_book3go_r117_orig_gptsv(volume, storage_config), "volume %r" % (volume,))
_book3go_r117_orig_v1 = v1_get_path_to_disk
def v1_get_path_to_disk(vol):
    return _book3go_r117_refuse(_book3go_r117_orig_v1(vol), "v1 disk %r" % (vol.get("id") if isinstance(vol, dict) else vol,))
_book3go_r117_orig_v2 = v2_get_path_to_disk
def v2_get_path_to_disk(vol):
    return _book3go_r117_refuse(_book3go_r117_orig_v2(vol), "v2 disk %r" % (vol.get("id") if isinstance(vol, dict) else vol,))
'''


def main(path):
    p = pathlib.Path(path)
    src = p.read_text(encoding="utf-8")
    if MARK in src:
        print("OK   %s already carries the r117 EFS guard" % p)
        return
    if "book3go: refuse firmware/EFS LUNs (r112)" not in src:
        raise SystemExit("FAIL %s: the r112 guard is missing; apply patch_curtin_efs_guard.py first" % p)
    new = src.rstrip("\n") + "\n" + BLOCK
    compile(new, str(p), "exec")
    p.write_text(new, encoding="utf-8")
    for pyc in p.parent.glob("__pycache__/block_meta.*.pyc"):
        pyc.unlink()
    print("OK   %s: r117 EFS guard appended" % p)


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    main(sys.argv[1])
