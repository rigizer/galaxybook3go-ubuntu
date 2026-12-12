#!/bin/bash
# Guard subiquity's unconditional use of app.snapdinfo.
#
# Real-hardware finding (2026-09-20): the installer server died with
#     AttributeError: 'SubiquityServer' object has no attribute 'snapdinfo'
#     filesystem.py:574 in _examine_systems
# 4.8 seconds after it had already told us why:
#     server.py:356  no snapd socket found. Snap support is disabled
#
# server.py only creates self.snapdinfo when a snapd socket exists; this call
# site dereferences it unconditionally. A live image without snapd therefore
# cannot get past the filesystem controller.
#
# The exception surfaced through async_helpers._done's bare re-raise, a path
# that flips ApplicationState to ERROR but never mints an ErrorReport -- hence
# {"state": "ERROR", "error": null} and the client's
#     Exception: Server in ERROR state but no error received
# and an empty /var/crash. So there was nothing on the device to read.
set -euo pipefail

LIVE="${LIVE:-/root/rootfs26}"
F="$LIVE/snap/subiquity/current/lib/python3.12/site-packages/subiquity/server/controllers/filesystem.py"

[ -f "$F" ] || { echo "FAIL no filesystem.py at $F" >&2; exit 1; }

python3 - "$F" <<'PYEOF_INNER'
import io, re, sys
p = sys.argv[1]
s = io.open(p, encoding='utf-8', newline='').read()

MARK = "book3go: no snapd in this live image"
if MARK in s:
    print("already patched")
    raise SystemExit(0)

# There is MORE THAN ONE call site. The first crash was at _examine_systems;
# a second, identical dereference sits further down in the same file. Patching
# only the first would have moved the crash rather than removed it.
pat = re.compile(
    r'^(?P<i>[ 	]+)has_beta_entropy_check = await self\.app\.snapdinfo\.has_beta_entropy_check\(\)$',
    re.M)

def repl(m):
    i = m.group('i')
    return (f"{i}# {MARK}, so server.py never created app.snapdinfo.
"
            f"{i}# Upstream dereferences it with no guard, which kills the install
"
            f"{i}# with an AttributeError that never becomes a crash report.
"
            f"{i}_sdi = getattr(self.app, \"snapdinfo\", None)
"
            f"{i}if _sdi is None:
"
            f"{i}    has_beta_entropy_check = False
"
            f"{i}else:
"
            f"{i}    has_beta_entropy_check = await _sdi.has_beta_entropy_check()")

s2, n = pat.subn(repl, s)
if n == 0:
    sys.exit("FAIL found no snapdinfo call site; upstream changed?")
io.open(p, 'w', encoding='utf-8', newline='').write(s2)
print("patched %d call site(s)" % n)
PYEOF_INNER

# The patch has to survive python bytecode caching and has to actually compile.
find "$(dirname "$F")" -name '__pycache__' -type d -exec rm -rf {} + 2>/dev/null || true
python3 -m py_compile "$F" && echo "OK   compiles"
if grep -n "await self.app.snapdinfo" "$F"; then
    echo "FAIL an unguarded snapdinfo dereference survives" >&2; exit 1
fi
echo "OK   no unguarded snapdinfo dereference remains"
grep -c "_sdi = getattr" "$F" | xargs echo "   guarded call sites:"
echo PATCH_SUBIQUITY_DONE
