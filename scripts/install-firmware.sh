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
#                          (a different Windows driver version; it may still work). Only when the source has one
#                          version of it: several different ones are reported as AMBIGUOUS and not copied
#   -t, --target <dir>     install into a root filesystem mounted at <dir> instead of / (no initramfs rebuild)
#   -c, --checklist <file> firmware-checklist.md5 to use (default: next to this script, or /usr/share/book3go/)
#   -h, --help
#
# The carrier and RF files of the modem (modem_pr/) are found in both layouts: a modem_pr folder tree, or the driver
# store's mcfg_subsys_ext7280.inf_arm64_*/MCFG folder, which holds them flat with a number appended (544_3_0.mbn.151).
# There the md5 tells which file is which; for another driver version the Local/Remote pairs of the package's INF do.
# Exit status: 0 all files found, 3 some are missing or ambiguous.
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
  -o -iname 'regdb.bin' -o -iname '*.qdb' -o -ipath '*modem_pr*' \
  -o -iname '*.mbn.[0-9]*' -o -iname 'mbn_[hs]w.*' -o -iname 'oem_[hs]w.*' \) 2>/dev/null > "$IDX/files" || true
echo "candidate files found: $(wc -l < "$IDX/files")"
[ -s "$IDX/files" ] || { echo "no firmware candidates below $SRC" >&2; exit 1; }

# Index of the candidates that carry a name of the checklist: name (lower case, without an appended .<number>), md5, path.
declare -A wanted=()
while read -r _ dest; do dest=${dest##*/}; wanted[${dest,,}]=1; done < <(grep -v '^\s*#' "$CL")
while IFS= read -r f; do
  name=${f##*/}; name=${name,,}
  [ -n "${wanted[$name]:-}" ] || { [[ $name =~ ^(.+)\.[0-9]+$ ]] && name=${BASH_REMATCH[1]}; }
  [ -n "${wanted[$name]:-}" ] || continue
  printf '%s\t%s\t%s\n' "$name" "$(md5sum < "$f" | cut -c1-32)" "$f"
done < "$IDX/files" > "$IDX/index"

# modem_pr files whose place is known without the md5: package, path below modem_pr/ (lower case), md5, path.
# From a modem_pr folder tree, and from the TFTP mappings (Local = file, Remote = path the modem asks for) of an INF.
# modem-pkgs: the driver packages (folder with the INF) that hold modem_pr files, placed or not.
find "$SRC" -type f -iname '*.inf' -print0 2>/dev/null > "$IDX/infs" || true
python3 - "$IDX/infs" "$IDX/index" "$CL" "$IDX/modem-pkgs" > "$IDX/placed" <<'PY'
import os, re, sys
sys.stdout.reconfigure(errors="surrogateescape")
infs = [os.fsdecode(f) for f in open(sys.argv[1], "rb").read().split(b"\0") if f]
inf_dirs = {os.path.dirname(f) for f in infs}
def package(folder):
    d = folder
    while d not in inf_dirs:
        if d in ("", "/", "."):
            return folder
        d = os.path.dirname(d)
    return d
modem_names = {l.split()[1].rsplit("/", 1)[-1].lower() for l in open(sys.argv[3]) if "/modem_pr/" in l}
index, pkgs = {}, set()
for line in open(sys.argv[2], errors="surrogateescape", newline="\n"):
    name, md5, path = line.rstrip("\n").split("\t", 2)
    index[path] = md5
    if name in modem_names:
        at = path.lower().find("/modem_pr/")
        pkg = package(path[:at] if at >= 0 else os.path.dirname(path))
        pkgs.add(pkg)
        if at >= 0:
            print(pkg, path[at + 10:].lower(), md5, path, sep="\t")
for inf in infs:
    raw = open(inf, "rb").read()
    text = raw.decode("utf-16" if raw[:2] in (b"\xff\xfe", b"\xfe\xff") else "utf-16-le" if b"\0" in raw[:64] else "latin-1", "replace")
    if "modem_pr" not in text.lower():
        continue
    pkg = os.path.dirname(inf)
    names = {}
    for path in index:
        if path.startswith(pkg + "/"):
            names.setdefault(os.path.basename(path).lower(), []).append(path)
    section, half, pairs, bad = "", {}, {}, set()
    for line in re.sub(r"\\[ \t]*\r?\n", "", text).splitlines():
        line = line.strip()
        if line.startswith("["):
            section = line
        # <registry key>, Local|Remote, <flags>, <value>
        m = re.match(r'([^;]*?)[\s,"\\]*\b(Local|Remote)(\d*)"?\s*[,=](?:[^",]*,)?\s*"?([^",;]+)"?\s*(?:;.*)?$', line, re.I)
        if not m:
            continue
        key, kind = (section, m[1].lower(), m[3]), m[2].lower()
        value = m[4].strip().replace("\\", "/").lower()
        entry = half.setdefault(key, {})
        if kind in entry:       # two of a kind without a partner: the pairing is not certain
            bad.add(key)
        entry[kind] = value
        if len(entry) == 2:
            del half[key]
            if key not in bad and "/modem_pr/" in entry["remote"]:
                pairs.setdefault(entry["remote"].split("/modem_pr/", 1)[1], set()).add(entry["local"].rsplit("/", 1)[-1])
    for remote, local in pairs.items():
        name = next(iter(local))
        # one mapping, naming one file of this package, with the requested name apart from the number
        if len(local) == 1 and len(names.get(name, [])) == 1 and re.sub(r"\.\d+$", "", name) == remote.rsplit("/", 1)[-1]:
            path = names[name][0]
            print(pkg, remote, index[path], path, sep="\t")
with open(sys.argv[4], "w", errors="surrogateescape") as out:
    out.writelines(p + "\n" for p in sorted(pkgs))
PY
modem_pkgs=$(wc -l < "$IDX/modem-pkgs")

# Entries this helper handles: everything Samsung-specific, and regdb.bin (Ubuntu does not ship it for WCN6750; the
# Wi-Fi driver folder has it). Skipped: files the image already has from the Ubuntu archive, the generic
# linux-firmware WPSS copies, the audio topology (built from the repository), board-2.bin
# (assembled below).
SKIP='/qcom/a660_(gmu\.bin|sqe\.fw)$|/ath11k/WCN6750/hw1\.0/(Notice\.txt|board-2\.bin|sc7280/wpss\.mbn|qcm6490/wpss\.mbn)$|/qca/msnv11\.bin$|-tplg\.bin$'
copied=0; same=0; diff=0; missing=0; ambiguous=0
install_one() { # src dest want_md5 got_md5
  local tag=OK; [ "$3" = "$4" ] || tag=DIFFERENT
  if [ "$DRY" = 1 ]; then echo "would copy [$tag] $1 -> $2"; else install -D -m 0644 "$1" "$TARGET$2"; echo "copied [$tag] $2"; fi
  copied=$((copied+1)); [ "$tag" = OK ] && same=$((same+1)) || diff=$((diff+1))
}
while read -r want dest; do
  [[ $dest =~ $SKIP ]] && continue
  mixed=0
  base=${dest##*/}; base=${base,,}
  # The checklist md5 identifies a file wherever it is and whatever number it carries.
  pick=$(awk -F'\t' -v b="$base" -v m="$want" '$1==b && $2==m {print $3; exit}' "$IDX/index")
  if [ -n "$pick" ]; then install_one "$pick" "$dest" "$want" "$want"; continue; fi
  # Otherwise only a file that is certainly the one for this path, in a single version.
  if [[ $dest == */modem_pr/* ]]; then
    rel=${dest#*/modem_pr/}
    awk -F'\t' -v r="${rel,,}" '$2==r {print $3 "\t" $4 "\t" $1}' "$IDX/placed" > "$IDX/cands"
    # a file that not every driver package has must not be mixed into the files of another one
    pkgs=$(cut -f3 "$IDX/cands" | sort -u | grep -c . || true)
    [ "$pkgs" = 0 ] || [ "$pkgs" = "$modem_pkgs" ] || mixed=1
  else awk -F'\t' -v b="$base" '$1==b {print $2 "\t" $3}' "$IDX/index" > "$IDX/cands"; fi
  versions=$(cut -f1 "$IDX/cands" | sort -u | grep -c . || true)
  if [ "$versions" = 0 ]; then
    n=$(awk -F'\t' -v b="$base" '$1==b {n++} END {print n+0}' "$IDX/index")
    if [ "$n" = 0 ]; then echo "MISSING   $dest"; missing=$((missing+1))
    else echo "AMBIGUOUS $dest: $n file(s) named $base, none with the checklist md5 $want or placed by an INF; not copied"
      ambiguous=$((ambiguous+1)); fi
    continue; fi
  if [ "$versions" -gt 1 ] || [ "$mixed" = 1 ]; then
    echo "AMBIGUOUS $dest: the source has several driver versions and none has the checklist md5 $want; not copied:"
    awk -F'\t' '{print "            " $1 "  " $2}' "$IDX/cands"
    ambiguous=$((ambiguous+1)); continue; fi
  IFS=$'\t' read -r pickmd5 pick _ < "$IDX/cands"
  if [ "$ACCEPT" = 0 ]; then
    echo "DIFFERENT $dest: $pick has md5 $pickmd5, checklist $want (use --accept-different to copy it)"; diff=$((diff+1)); continue; fi
  install_one "$pick" "$dest" "$want" "$pickmd5"
done < <(grep -v '^\s*#' "$CL" | sed 's|  /lib/|  /usr/lib/|')

# ath11k board-2.bin from the Wi-Fi driver's board data files (bdwlan.e01 ... bdwlan.e0a, bdwlan.elf).
B2=/usr/lib/firmware/ath11k/WCN6750/hw1.0/board-2.bin
B2MD5=$(awk -v p="$B2" '$2==p || $2==substr(p,5) {print $1}' "$CL" | head -1)
RDMD5=$(awk '$2 ~ /\/regdb\.bin$/ {print $1}' "$CL" | head -1)
build_board() { # driver folder, output file
  python3 - "$1" "$2" <<'PY'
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
}
# One candidate per driver folder. With several, the tested image's file wins, then the folder with its regdb.bin.
: > "$IDX/boards"; n=0
while IFS= read -r f; do
  n=$((n+1)); bdir=$(dirname "$f"); build_board "$bdir" "$IDX/board-2.$n"
  m=$(md5sum < "$IDX/board-2.$n" | cut -c1-32); rank=2
  if [ "$m" = "$B2MD5" ]; then rank=0
  elif awk -F'\t' -v d="$bdir" -v m="$RDMD5" '$1=="regdb.bin" && $2==m && substr($3,1,length($3)-10)==d {f=1} END {exit !f}' "$IDX/index"; then rank=1; fi
  printf '%s\t%s\t%s\t%s\n' "$rank" "$m" "$IDX/board-2.$n" "$bdir" >> "$IDX/boards"
done < <(grep -i '/bdwlan\.elf$' "$IDX/files" || true)
sort -o "$IDX/boards" "$IDX/boards"
best=$(head -1 "$IDX/boards" | cut -f1)
versions=$(awk -F'\t' -v r="$best" '$1==r {print $2}' "$IDX/boards" | sort -u | grep -c . || true)
if [ "$versions" = 1 ]; then
  IFS=$'\t' read -r _ m f _ < "$IDX/boards"
  [ "$m" = "$B2MD5" ] || echo "note: assembled board-2.bin md5 $m differs from the tested image's $B2MD5 (layout or driver version); ath11k only needs the matching board name"
  install_one "$f" "$B2" "$m" "$m"
elif [ "$versions" = 0 ]; then
  echo "MISSING   $B2 (no bdwlan.elf in the source; Wi-Fi will not get board data)"; missing=$((missing+1))
else
  echo "AMBIGUOUS $B2: several versions of the Wi-Fi driver's bdwlan files; not copied:"
  awk -F'\t' -v r="$best" '$1==r {print "            " $4}' "$IDX/boards"; ambiguous=$((ambiguous+1))
fi

echo "summary: $copied copied ($same md5 match, $(( copied - same )) different accepted), $missing missing, $ambiguous ambiguous, $(( diff - (copied - same) )) different skipped"
if [ "$ambiguous" -gt 0 ]; then
  echo "AMBIGUOUS files: run this again with the folder of one driver package (the one Windows uses, with its .inf) as the"
  echo "source, and --accept-different if its md5s differ. Files already copied stay."
fi
if [ "$DRY" = 0 ] && [ "$copied" -gt 0 ]; then
  if [ -z "$TARGET" ]; then
    command -v update-initramfs >/dev/null && update-initramfs -u -k all
    echo "done: reboot to start the DSPs, Wi-Fi, GPU and video decoder with the installed firmware"
  else echo "done: installed into $TARGET (rebuild its initramfs from inside it: update-initramfs -u -k all)"; fi
fi
[ $((missing + ambiguous)) = 0 ] || exit 3
