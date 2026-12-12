#!/bin/bash
# Build the AudioReach topology of the Galaxy Book3 Go (speakers, headphones, DP audio, internal microphone) from
# audio/topology/B3G-SPK-LPI-E.m4 and the macros of linux-msm/audioreach-topology (BSD-3-Clause), at a pinned commit.
# Fails unless the result is byte-identical to the topology that was tested on the laptop.
# Needs git, m4 and alsatplg (alsa-utils). Output: $OUT/topology/ (override with the first argument):
#   SC7280-GalaxyBook3Go-tplg.bin, LICENSE.BSD-3-Clause, COMMIT
# AUDIOREACH_DIR may name an existing clone; its committed files at the pinned commit are used.
. "$(dirname "$0")/common.sh"
ART_URL=https://github.com/linux-msm/audioreach-topology
ART_COMMIT=592149f12d1606ba905f4a70dfa4d436c3aac160
TPLG=SC7280-GalaxyBook3Go-tplg.bin
TPLG_MD5=e5978c1721f9fa3f7aa169ce63046b4f
DEST=${1:-${OUT:-$REPO/out}/topology}
for t in git m4 alsatplg; do command -v $t >/dev/null || die "$t missing (apt-get install git m4 alsa-utils)"; done
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
mkdir "$W/art"
SRC=${AUDIOREACH_DIR:-}
if [ -z "$SRC" ]; then
  SRC=$W/clone; git init -q "$SRC"
  git -C "$SRC" fetch -q --depth 1 "$ART_URL" "$ART_COMMIT" || die "cannot fetch $ART_COMMIT from $ART_URL"
fi
git -C "$SRC" archive "$ART_COMMIT" | tar -x -C "$W/art" || die "commit $ART_COMMIT not in $SRC"
m4 -I "$W/art" -I "$W/art/audioreach" -I "$REPO/audio/topology" "$REPO/audio/topology/B3G-SPK-LPI-E.m4" > "$W/tplg.conf" \
  || die "m4 failed"
# alsatplg reports "undefined sink/source widget" for routes to kernel widgets; that is expected.
alsatplg -c "$W/tplg.conf" -o "$W/$TPLG" > "$W/log" 2>&1 || { tail -20 "$W/log" >&2; die "alsatplg failed"; }
[ -s "$W/$TPLG" ] || { tail -20 "$W/log" >&2; die "alsatplg wrote no topology"; }
got=$(md5sum < "$W/$TPLG" | cut -c1-32)
[ "$got" = "$TPLG_MD5" ] || die "topology md5 $got, want $TPLG_MD5 ($(alsatplg --version 2>&1 | tr '\n' ' '))"
mkdir -p "$DEST"
install -m 0644 "$W/$TPLG" "$DEST/$TPLG"
install -m 0644 "$W/art/LICENSE.BSD-3-Clause" "$DEST/LICENSE.BSD-3-Clause"
echo "$ART_COMMIT" > "$DEST/COMMIT"
echo "TOPOLOGY_OK $DEST/$TPLG md5 $got"
