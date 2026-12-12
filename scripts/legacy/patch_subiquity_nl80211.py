#!/usr/bin/env python3
"""Stop an interrupted nl80211 scan dump from killing the subiquity server.

Round-92 finding, proven in the server logs of two boots out of five:

    File ".../subiquitycore/controllers/network.py", line 214, in _data_ready
      self.observer.data_ready(fd)
    File ".../probert/nl80211.py", line 89, in dump_scan_results
      responses = self.nl80211.nlm_request(...)
    pyroute2.netlink.exceptions.NetlinkDumpInterrupted: (-1, 'dump interrupted')

An NL80211_CMD_NEW_SCAN_RESULTS multicast arrives, probert synchronously dumps
the BSS list, and the kernel invalidates the dump mid-stream (NLM_F_DUMP_INTR)
because the scan cache changed again. pyroute2 raises instead of retrying. The
exception leaves an asyncio callback, so it never reaches an error-report path:
the server flips to ERROR with error=null and the client can only print
"Server in ERROR state but no error received" and restart for ever. It fired on
2 boots out of 5 with identical hardware and identical timing, so it is a race,
not a configuration.

Two fixes, because one call site is not the whole blast radius:
  1. dump_scan_results() retries its dump and then gives up quietly. Another
     NEW_SCAN_RESULTS follows within seconds, so an empty list costs nothing.
  2. _data_ready() logs and swallows anything a netlink observer throws. No
     observer callback should be able to end an install.

Two traps this script exists to avoid, both hit on the first attempt:
  - the same nlm_request(...) block appears in more than one method, so a plain
    string replace or an unanchored regex patches GET_INTERFACE instead of
    GET_SCAN. The search is bounded to dump_scan_results.
  - these defs have multi-line signatures, so locating a method body by
    indentation stops on the continuation line and yields a one-line body.
    Bodies are bounded by the next sibling def instead.

Everything is re-read from disk afterwards; the script exits 1 if a guard is
missing, if a file stops compiling, or if a patch landed in the wrong method,
so a silent no-op cannot ship.
"""
import py_compile
import re
import sys

S = "/root/rootfs26/snap/subiquity/current/lib/python3.12/site-packages"
NL = f"{S}/probert/nl80211.py"
NET = f"{S}/subiquitycore/controllers/network.py"

NL_MARK = "book3go: an interrupted dump"
NET_MARK = "book3go: a netlink observer"


def method_span(src, header_re):
    """(start, end) spanning one method, header included."""
    m = re.search(header_re, src, re.M)
    if not m:
        return None
    nxt = re.search(r"\n(?:    (?:def |@)|class |def |[A-Za-z_])", src[m.end():])
    end = m.end() + nxt.start() + 1 if nxt else len(src)
    return m.start(), end


fails = []

# ---------------------------------------------------------------- nl80211.py
src = open(NL).read()
if NL_MARK in src:
    print("nl80211.py already patched")
else:
    span = method_span(src, r"^    def dump_scan_results\(")
    if not span:
        print("FAIL could not find dump_scan_results in nl80211.py")
        sys.exit(1)
    a, b = span
    body = src[a:b]
    if "NL80211_CMD_GET_SCAN" not in body:
        print("FAIL the method found is not the GET_SCAN one")
        sys.exit(1)
    m = re.search(
        r"^([ \t]*)responses = self\.nl80211\.nlm_request\(.*?\)\n",
        body, re.M | re.S,
    )
    if not m:
        print("FAIL could not find the nlm_request call inside dump_scan_results")
        sys.exit(1)
    i = m.group(1)
    new = (
        f"{i}# book3go: an interrupted dump is a normal kernel condition, not a\n"
        f"{i}# failure. NLM_F_DUMP_INTR means the scan cache changed while we\n"
        f"{i}# were reading it; pyroute2 raises NetlinkDumpInterrupted instead\n"
        f"{i}# of retrying, the exception escapes the asyncio callback that\n"
        f"{i}# called us, and the install server dies with error=null. Retry,\n"
        f"{i}# then give up quietly -- another scan result follows in seconds.\n"
        f"{i}responses = []\n"
        f"{i}for _attempt in range(3):\n"
        f"{i}    try:\n"
        f"{i}        responses = self.nl80211.nlm_request(\n"
        f"{i}            msg, msg_type=self.nl80211.prid,\n"
        f"{i}            msg_flags=NLM_F_REQUEST | NLM_F_DUMP\n"
        f"{i}        )\n"
        f"{i}        break\n"
        f"{i}    except Exception as exc:\n"
        f'{i}        if type(exc).__name__ != "NetlinkDumpInterrupted":\n'
        f"{i}            raise\n"
        f'{i}        log.debug("nl80211 scan dump interrupted, retrying")\n'
        f"{i}else:\n"
        f'{i}    log.warning("nl80211 scan dump interrupted 3 times; "\n'
        f'{i}                "returning no ssids this round")\n'
        f"{i}    return []\n"
    )
    body = body[: m.start()] + new + body[m.end():]
    src = src[:a] + body + src[b:]

    if not re.search(r"^log = logging\.getLogger", src, re.M):
        if not re.search(r"^import logging$", src, re.M):
            src = re.sub(r"^import pyroute2$", "import logging\nimport pyroute2",
                         src, count=1, flags=re.M)
        src = re.sub(r"^(class |def )",
                     'log = logging.getLogger("probert.nl80211")\n\n\n\\1',
                     src, count=1, flags=re.M)
    open(NL, "w", newline="\n").write(src)
    print("nl80211.py patched")

# ---------------------------------------------------------------- network.py
src = open(NET).read()
if NET_MARK in src:
    print("network.py already patched")
else:
    span = method_span(src, r"^    def _data_ready\(self, fd\):")
    if not span:
        print("FAIL could not find _data_ready in network.py")
        sys.exit(1)
    a, b = span
    body = src[a:b]
    m = re.search(r"^([ \t]*)self\.observer\.data_ready\(fd\)\n", body, re.M)
    if not m:
        print("FAIL _data_ready does not call observer.data_ready")
        sys.exit(1)
    i = m.group(1)
    new = (
        f"{i}# book3go: a netlink observer callback must never be able to end\n"
        f"{i}# the install. pyroute2 raises on an interrupted nl80211 dump;\n"
        f"{i}# that used to escape here, flip the server to ERROR with no error\n"
        f"{i}# report, and leave the client restarting for ever with nothing to\n"
        f"{i}# read on screen.\n"
        f"{i}try:\n"
        f"{i}    self.observer.data_ready(fd)\n"
        f"{i}except Exception:\n"
        f'{i}    log.exception("netlink observer failed; ignoring this event")\n'
    )
    body = body[: m.start()] + new + body[m.end():]
    src = src[:a] + body + src[b:]
    open(NET, "w", newline="\n").write(src)
    print("network.py patched")

# ---------------------------------------------------------------- verify
for f, mark in ((NL, NL_MARK), (NET, NET_MARK)):
    text = open(f).read()
    if mark not in text:
        fails.append(f"{f}: marker missing after write")
    if "\n\n\n\n" in text:
        fails.append(f"{f}: stray blank-line run, an indent capture misfired")
    try:
        py_compile.compile(f, doraise=True)
    except Exception as e:
        fails.append(f"{f}: does not compile: {e}")

text = open(NL).read()
span = method_span(text, r"^    def dump_scan_results\(")
if not span or NL_MARK not in text[span[0]:span[1]]:
    fails.append("nl80211.py: the guard is not inside dump_scan_results")
else:
    if "NL80211_CMD_GET_SCAN" not in text[span[0]:span[1]]:
        fails.append("nl80211.py: patched method is not the GET_SCAN one")
gi = method_span(text, r"^    def get_interfaces\(")
if gi and NL_MARK in text[gi[0]:gi[1]]:
    fails.append("nl80211.py: a guard also landed in get_interfaces")

text = open(NET).read()
span = method_span(text, r"^    def _data_ready\(self, fd\):")
if not span or NET_MARK not in text[span[0]:span[1]]:
    fails.append("network.py: the guard is not inside _data_ready")

if fails:
    for f in fails:
        print("FAIL", f)
    sys.exit(1)
print("SUBIQUITY_NL80211_PATCH_OK")
