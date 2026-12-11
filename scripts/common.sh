#!/bin/bash
# Shared setup: load config.env (or the example), define helpers. Sourced by every script here.
set -euo pipefail
_here=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
REPO=$_here
# BOOK3GO_CONFIG selects another settings file (the release pipeline uses config.env.ci).
if [ -n "${BOOK3GO_CONFIG:-}" ]; then . "$BOOK3GO_CONFIG"
elif [ -f "$_here/config.env" ]; then . "$_here/config.env"
else echo "note: no config.env, using config.env.example" >&2; . "$_here/config.env.example"; fi
die() { echo "FAIL $(basename "$0"): $*" >&2; exit 1; }
KMAKE() { # make wrapper: real compiler for Kconfig, optional icecc or ccache for compilation
  local cc=()
  if [ "${USE_ICECC:-0}" = 1 ]; then export ICECC_VERSION; cc=(CC="icecc ${CROSS_COMPILE}gcc")
  elif [ "${USE_CCACHE:-0}" = 1 ]; then cc=(CC="ccache ${CROSS_COMPILE}gcc"); fi
  make -C "$KSRC" ${KOUT:+O=$KOUT} ARCH=$ARCH CROSS_COMPILE=$CROSS_COMPILE "${cc[@]}" "$@"
}
KREL() { cat "${KOUT:-$KSRC}/include/config/kernel.release"; }
