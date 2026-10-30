#!/bin/bash
# Shared setup: load config.env (or the example), define helpers. Sourced by every script here.
set -euo pipefail
_here=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
if [ -f "$_here/config.env" ]; then . "$_here/config.env"; else echo "note: no config.env, using config.env.example" >&2; . "$_here/config.env.example"; fi
REPO=$_here
die() { echo "FAIL $(basename "$0"): $*" >&2; exit 1; }
KMAKE() { # make wrapper: real compiler for Kconfig, optional icecc for compilation
  local cc=()
  if [ "${USE_ICECC:-0}" = 1 ]; then export ICECC_VERSION; cc=(CC="icecc ${CROSS_COMPILE}gcc"); fi
  make -C "$KSRC" ${KOUT:+O=$KOUT} ARCH=$ARCH CROSS_COMPILE=$CROSS_COMPILE "${cc[@]}" "$@"
}
KREL() { cat "${KOUT:-$KSRC}/include/config/kernel.release"; }
