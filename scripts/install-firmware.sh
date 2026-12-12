#!/bin/bash
# Install the Samsung-signed firmware of THIS Galaxy Book3 Go into the firmware-free Ubuntu image.
#
# The files are not redistributable, so the image ships without them. This helper copies them from your own
# laptop's Windows installation: a mounted Windows partition, a copy of its driver store, or a folder made with
# `pnputil /export-driver * D:\drivers` / `Export-WindowsDriver -Online -Destination D:\drivers`.
# It uses firmware-checklist.md5 (the list of files the project's tested image carried, with md5s) to know what
# to copy where, builds ath11k's board-2.bin from the Wi-Fi driver's bdwlan.* files, verifies every md5, and
# rebuilds the initramfs. Nothing is downloaded and nothing leaves the machine.
#
# Usage:
#   sudo book3go-install-firmware [options] <source>
#     <source>  a mounted Windows partition (has Windows/System32/DriverStore/FileRepository) or a driver folder
#   -n, --dry-run          only show what would be copied
#   -a, --accept-different copy a file whose name matches but whose md5 differs from the checklist
#                          (a different Windows driver version; it may still work)
#   -t, --target <dir>     install into a root filesystem mounted at <dir> instead of / (no initramfs rebuild)
#   -c, --checklist <file> firmware-checklist.md5 to use (default: next to this script, or /usr/share/book3go/)
#   -h, --help
#
# Mount a Windows partition read-only first, for example:
#   sudo mkdir -p /mnt/windows && sudo mount -o ro /dev/disk/by-partlabel/Basic\\x20data\\x20partition /mnt/windows
#   (or find it with `lsblk -f`; BitLocker volumes must be unlocked with dislocker or decrypted in Windows first)
set -euo pipefail
DRY=0; ACCEPT=0; TARGET=/; CL=
here=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
usage() { sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit "${1:-0}"; }
while [ $# -gt 0 ]; do
  case "$1" in
    -n|--dry-run) DRY=1 ;; -a|--accept-different) ACCEPT=1 ;;
    -t|--target) TARGET=$2; shift ;; -c|--checklist) CL=$2; shift ;;
    -h|--help) usage 0 ;; -*) echo "unknown option $1" >&2; usage 2 ;; *) break ;;
  esac; shift
done
SRC=${1:-}; [ -n "$SRC" ] && [ -d "$SRC" ] || { echo "source folder required" >&2; usage 2; }
for c in "$CL" "$here/../firmware-checklist.md5" "$here/firmware-checklist.md5" /usr/share/book3go/firmware-checklist.md5; do
  [ -n "$c" ] && [ -f "$c" ] && { CL=$c; break; }; done
[ -f "$CL" ] || { echo "firmware-checklist.md5 not found (use --checklist)" >&2; exit 2; }
[ "$DRY" = 1 ] || [ "$(id -u)" = 0 ] || { echo "run as root (or use --dry-run)" >&2; exit 2; }
TARGET=${TARGET%/}

# Search below the driver store when the source is a Windows partition.
for d in "$SRC/Windows/System32/DriverStore/FileRepository" "$SRC/windows/system32/driverstore/filerepository"; do
  [ -d "$d" ] && { SRC=$d; break; }; done
echo "source:    $SRC"; echo "checklist: $CL"; echo "target:    ${TARGET:-/}"
IDX=$(mktemp -d); trap 'rm -rf "$IDX"' EXIT
find "$SRC" -type f \( -iname '*.mbn' -o -iname '*.elf' -o -iname '*.jsn' -o -iname 'msnv11.b*' -o -iname 'bdwlan.*' \
  -o -iname 'regdb.bin' -o -iname '*.qdb' -o -path '*modem_pr*' \) 2>/dev/null > "$IDX/files"
echo "candidate files found: $(wc -l < "$IDX/files")"
[ -s "$IDX/files" ] || { echo "no firmware candidates below $SRC" >&2; exit 1; }

# Entries this helper handles: everything Samsung-specific, and regdb.bin (Ubuntu does not ship it for WCN6750; the
# Wi-Fi driver folder has it). Skipped: files the image already has from the Ubuntu archive, the generic
# linux-firmware WPSS copies, the audio topology (built from the repository), board-2.bin
# (assembled below).
SKIP='/qcom/a660_(gmu\.bin|sqe\.fw)$|/ath11k/WCN6750/hw1\.0/(Notice\.txt|board-2\.bin|sc7280/wpss\.mbn|qcm6490/wpss\.mbn)$|/qca/msnv11\.bin$|-tplg\.bin$'
copied=0; same=0; diff=0; missing=0
install_one() { # src dest want_md5 got_md5
  local tag=OK; [ "$3" = "$4" ] || tag=DIFFERENT
  if [ "$DRY" = 1 ]; then echo "would copy [$tag] $1 -> $2"; else install -D -m 0644 "$1" "$TARGET$2"; echo "copied [$tag] $2"; fi
  copied=$((copied+1)); [ "$tag" = OK ] && same=$((same+1)) || diff=$((diff+1))
}
while read -r want dest; do
  [[ $dest =~ $SKIP ]] && continue
  base=$(basename "$dest")
  if [[ $dest == */modem_pr/* ]]; then rel=modem_pr/${dest#*/modem_pr/}
    cands=$(awk -v r="$rel" 'BEGIN{IGNORECASE=1} { if (tolower(substr($0, length($0)-length(r)+1)) == tolower(r)) print }' "$IDX/files")
  else cands=$(awk -v b="$base" 'BEGIN{IGNORECASE=1} { n=split($0,a,"/"); if (tolower(a[n])==tolower(b)) print }' "$IDX/files"); fi
  pick=; pickmd5=
  while IFS= read -r c; do [ -n "$c" ] || continue
    m=$(md5sum < "$c" | cut -c1-32); if [ "$m" = "$want" ]; then pick=$c; pickmd5=$m; break; fi
    [ -z "$pick" ] && { pick=$c; pickmd5=$m; }
  done <<< "$cands"
  if [ -z "$pick" ]; then echo "MISSING   $dest"; missing=$((missing+1)); continue; fi
  if [ "$pickmd5" != "$want" ] && [ "$ACCEPT" = 0 ]; then
    echo "DIFFERENT $dest: $pick has md5 $pickmd5, checklist $want (use --accept-different to copy it)"; diff=$((diff+1)); continue; fi
  install_one "$pick" "$dest" "$want" "$pickmd5"
done < <(grep -v '^\s*#' "$CL" | sed 's|  /lib/|  /usr/lib/|')

# ath11k board-2.bin from the Wi-Fi driver's board data files (bdwlan.e01 ... bdwlan.e0a, bdwlan.elf).
B2=/usr/lib/firmware/ath11k/WCN6750/hw1.0/board-2.bin
B2MD5=$(awk -v p="$B2" '$2==p || $2==substr(p,5) {print $1}' "$CL" | head -1)
BD=$(grep -i '/bdwlan\.elf$' "$IDX/files" | head -1 || true)
if [ -n "$BD" ]; then
  bdir=$(dirname "$BD")
  python3 - "$bdir" "$IDX/board-2.bin" <<'PY'
# ath11k board-2.bin container (same layout as qca-swiss-army-knife's ath11k-bdencoder): signature, then one BOARD
# IE per board file holding its NAME sub-IEs and one DATA sub-IE, then one REGDB IE. 4-byte aligned, padding 0x6d.
import os, struct, sys
src, out = sys.argv[1], sys.argv[2]
pad = lambda b: b + b"\x6d" * (-len(b) % 4)
def ie(i, data):
    return struct.pack("<ii", i, len(data)) + pad(data)
def group(top, names, data):
    return ie(top, b"".join(ie(0, n.encode()) for n in names) + ie(1, data))
files = {f.lower(): os.path.join(src, f) for f in os.listdir(src)}
rd = lambda p: open(p, "rb").read()
blob = pad(b"QCA-ATH11K-BOARD\0")
ids = [i for i in range(1, 255) if "bdwlan.e%02x" % i in files]
for i in ids:
    blob += group(0, ["bus=ahb,qmi-chip-id=1,qmi-board-id=%d" % i], rd(files["bdwlan.e%02x" % i]))
# board id 255 means "none fused": the default BDF answers to it and to the bare chip name
blob += group(0, ["bus=ahb,qmi-chip-id=1,qmi-board-id=255", "bus=ahb,qmi-chip-id=1"], rd(files["bdwlan.elf"]))
if "regdb.bin" in files:
    names = ["bus=ahb,qmi-chip-id=1,qmi-board-id=%d" % i for i in ids + [255]] + ["bus=ahb,qmi-chip-id=1"]
    blob += group(1, names, rd(files["regdb.bin"]))
open(out, "wb").write(blob)
print("board-2.bin: %d board ids + default from %s%s" % (len(ids), src, ", with regdb" if "regdb.bin" in files else ""))
PY
  m=$(md5sum < "$IDX/board-2.bin" | cut -c1-32)
  [ "$m" = "$B2MD5" ] || echo "note: assembled board-2.bin md5 $m differs from the tested image's $B2MD5 (layout or driver version); ath11k only needs the matching board name"
  install_one "$IDX/board-2.bin" "$B2" "$m" "$m"
else
  echo "MISSING   $B2 (no bdwlan.elf in the source; Wi-Fi will not get board data)"; missing=$((missing+1))
fi

echo "summary: $copied copied ($same md5 match, $(( copied - same )) different accepted), $missing missing, $(( diff - (copied - same) )) different skipped"
if [ "$DRY" = 0 ] && [ "$copied" -gt 0 ]; then
  if [ -z "$TARGET" ]; then
    command -v update-initramfs >/dev/null && update-initramfs -u -k all
    echo "done: reboot to start the DSPs, Wi-Fi, GPU and video decoder with the installed firmware"
  else echo "done: installed into $TARGET (rebuild its initramfs from inside it: update-initramfs -u -k all)"; fi
fi
[ "$missing" = 0 ] || exit 3
