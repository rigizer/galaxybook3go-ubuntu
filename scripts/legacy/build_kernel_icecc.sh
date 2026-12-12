#!/bin/bash
# Distributed kernel build via icecc (local cores + Ubuntu PC ${ICECC_SCHEDULER}).
#
# Two hard-won rules baked in here, learned the expensive way (2026-09-19):
#
# 1. NEVER let Kconfig's own compiler-detection (`conf --syncconfig`) run
#    through icecc. It intermittently fails outright ("icecc: unknown C
#    compiler") or just hangs forever waiting on the scheduler, with no
#    error. Kconfig must only ever see the real compiler. So: always run a
#    plain `olddefconfig` (no CC override) FIRST, and only add CC=icecc for
#    the actual Image/dtbs/modules build command that follows.
#
# 2. NEVER toggle CC between "plain" and "icecc ..." across build
#    invocations once actual compilation has started. Kbuild records the
#    exact compile command line per object file (its .cmd file) and
#    recompiles ANY file whose recorded command line differs from the
#    current one -- switching CC forces a full rebuild of everything
#    already built under the other CC value. Pick one CC for the whole
#    session and stick with it; if you must fall back to local-only after
#    an icecc problem, expect to pay a full rebuild once, then stay local
#    for the rest of that session too.
#
# Usage: bash build_kernel_icecc.sh [Image] [dtbs] [modules] ...
#   (defaults to "Image dtbs" if no targets given)
set -euo pipefail

cd /root/kernel
TARGETS="${*:-Image dtbs}"
ICECC_ENV=${ICECC_VERSION}

echo "== 1/2: sync Kconfig with the REAL compiler (never icecc) =="
# `yes '' | make olddefconfig` looks harmless but kills the script: when
# olddefconfig has nothing to ask, make exits immediately, `yes` takes
# SIGPIPE, and `set -o pipefail` turns that into exit 141 before a single
# object is compiled. olddefconfig never prompts anyway -- that is what the
# 'def' in the name means -- so feed it /dev/null and drop the pipe.
make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- olddefconfig </dev/null

echo "== check local iceccd is CONNECTED, restart if not =="
# "Is a daemon running?" is the wrong question. On 2026-09-20 the local iceccd
# lost the scheduler --
#     [17525] 2026-09-19 23:58:39: scheduler dead ?!
# -- and never reconnected. It was still a live process, so the old
# `pgrep && skip` check happily left it wedged, and every job fell back to the
# 4 local cores while the remote 4 sat idle for the whole build. Nothing in
# the build output says this is happening; you only notice it in the clock.
#
# So check the connection, not the process: the daemon's own log is the only
# thing that knows. Restart on a dead scheduler even when the process is up.
SCHED=${ICECC_SCHEDULER:?set ICECC_SCHEDULER (config.env)}
icecc_connected() {
    pgrep -f "iceccd -d -s $SCHED" >/dev/null || return 1
    # A "scheduler dead" line with nothing after it means it never came back.
    tail -40 /tmp/iceccd.log 2>/dev/null         | tac | grep -m1 -E 'scheduler dead|Connected to scheduler'         | grep -q 'Connected to scheduler'
}
if ! icecc_connected; then
    echo "-- local daemon missing or disconnected; restarting"
    pkill -9 iceccd 2>/dev/null || true
    sleep 2
    : > /tmp/iceccd.log
    iceccd -d -s "$SCHED" -N winbuild -m 4 -b /var/cache/icecc -l /tmp/iceccd.log
    sleep 6
fi
# Report what we ended up with rather than assuming. A local-only build is a
# legitimate fallback -- it just must not be a silent one.
if (timeout 3 bash -c "cat < /dev/null > /dev/tcp/$SCHED/8765") 2>/dev/null; then
    echo "-- scheduler $SCHED:8765 reachable"
else
    echo "-- WARNING: scheduler $SCHED:8765 unreachable; this build is local-only"
fi
tail -3 /tmp/iceccd.log 2>/dev/null || true

echo "== 2/2: build $TARGETS via icecc (8-way: local 4 + remote 4) =="
export ICECC_VERSION="$ICECC_ENV"
make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- CC="icecc aarch64-linux-gnu-gcc" $TARGETS -j8
