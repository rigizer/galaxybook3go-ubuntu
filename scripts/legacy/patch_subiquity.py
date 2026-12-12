#!/usr/bin/env python3
"""Guard subiquity's unconditional use of app.snapdinfo.

Real-hardware finding (2026-09-20). The installer server died with

    AttributeError: 'SubiquityServer' object has no attribute 'snapdinfo'
    filesystem.py:574 in _examine_systems

4.8 seconds after it had already told us why:

    server.py:356  no snapd socket found. Snap support is disabled

server.py only creates self.snapdinfo when a snapd socket exists; these call
sites dereference it unconditionally. A live image without snapd therefore
cannot get past the filesystem controller.

The exception surfaced through async_helpers._done's bare re-raise -- a path
that flips ApplicationState to ERROR but never mints an ErrorReport. Hence
{"state": "ERROR", "error": null}, the client's

    Exception: Server in ERROR state but no error received

and an empty /var/crash: there was nothing on the device to read.

There is MORE THAN ONE call site. Patching only the one named in the traceback
would move the crash rather than remove it, so this rewrites every one and then
fails if any unguarded dereference survives.
"""
import io
import os
import re
import shutil
import sys

MARK = "book3go: no snapd in this live image"

CALL = re.compile(
    r"^(?P<indent>[ \t]+)has_beta_entropy_check = "
    r"await self\.app\.snapdinfo\.has_beta_entropy_check\(\)$",
    re.M,
)

TEMPLATE = [
    "# {mark}, so server.py never created",
    "# app.snapdinfo. Upstream dereferences it with no guard, which kills the",
    "# whole install with an AttributeError that never becomes a crash report.",
    '_sdi = getattr(self.app, "snapdinfo", None)',
    "if _sdi is None:",
    "    has_beta_entropy_check = False",
    "else:",
    "    has_beta_entropy_check = await _sdi.has_beta_entropy_check()",
]


def replacement(match):
    indent = match.group("indent")
    lines = [indent + line.format(mark=MARK) for line in TEMPLATE]
    return "\n".join(lines)


def main():
    if len(sys.argv) != 2:
        sys.exit("usage: patch_subiquity.py <path to filesystem.py>")
    path = sys.argv[1]
    if not os.path.isfile(path):
        sys.exit("FAIL no such file: %s" % path)

    src = io.open(path, encoding="utf-8", newline="").read()

    if MARK in src:
        print("already patched")
    else:
        patched, count = CALL.subn(replacement, src)
        if count == 0:
            sys.exit("FAIL found no snapdinfo call site; upstream changed?")
        shutil.copyfile(path, path + ".orig")
        io.open(path, "w", encoding="utf-8", newline="").write(patched)
        print("patched %d call site(s)" % count)

    # Verify against the file on disk, not against what we think we wrote.
    final = io.open(path, encoding="utf-8", newline="").read()
    leftover = CALL.findall(final)
    if leftover:
        sys.exit("FAIL %d unguarded snapdinfo dereference(s) survive" % len(leftover))
    guarded = final.count('_sdi = getattr(self.app, "snapdinfo", None)')
    print("OK   no unguarded dereference remains; %d guarded call site(s)" % guarded)


if __name__ == "__main__":
    main()
