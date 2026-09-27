# r113 storage default (sourced by fix_rootfs_r113.sh; needs $LIVE $PORT fail m5).
# Default guided layout in BOTH installers = ESP 200 MiB fat32 + ext4 / on the
# rest; no LVM, no /boot, no swap partition (curtin makes /swap.img).
echo "== r113-storage. guided default: ESP 200 MiB + ext4 / (both subiquity copies) =="
R113_COPIES=(
    "/snap/subiquity/current|/snap/subiquity/current/lib/python3.12/site-packages|/snap/subiquity/current/lib/python3.12/site-packages/subiquity"
    "/snap/ubuntu-desktop-bootstrap/664|/snap/ubuntu-desktop-bootstrap/664/bin/subiquity:/snap/ubuntu-desktop-bootstrap/664/lib/python3.12/site-packages|/snap/ubuntu-desktop-bootstrap/664/bin/subiquity/subiquity"
)
# any other shipped sizes.py would be an unpatched installer path
mapfile -t R113_ALL < <(find "$LIVE/snap/" -path '*/subiquity/common/filesystem/sizes.py' | LC_ALL=C sort)
[ "${#R113_ALL[@]}" = 2 ] || fail "expected 2 subiquity copies, found ${#R113_ALL[@]}: ${R113_ALL[*]}"
R113_FX=/tmp/r113-storage-fixture
for ENTRY in "${R113_COPIES[@]}"; do
    IFS='|' read -r SR PP PKG <<< "$ENTRY"
    [ -f "$LIVE$PKG/common/filesystem/sizes.py" ] || fail "missing $PKG"
    python3 "$PORT/patch_subiquity_storage_r113.py" "$LIVE$PKG" || fail "r113 storage patch on $PKG"
    grep -qF 'book3go r113: ESP pinned to 200 MiB' "$LIVE$PKG/common/filesystem/sizes.py" || fail "ESP marker missing in $PKG"
    grep -qF 'book3go r113: guided default DIRECT (no LVM)' "$LIVE$PKG/ui/views/filesystem/guided.py" || fail "DIRECT marker missing in $PKG"
    rm -f "$LIVE$PKG"/common/filesystem/__pycache__/sizes.*.pyc "$LIVE$PKG"/ui/views/filesystem/__pycache__/guided.*.pyc
    mkdir -p "$LIVE$R113_FX"
    install -m 0644 "$PORT/fixtures/test-r113-storage-layout.py" "$LIVE$R113_FX/test-r113-storage-layout.py"
    chroot "$LIVE" env -i PYTHONDONTWRITEBYTECODE=1 PYTHONPATH="$PP:$SR/usr/lib/python3/dist-packages:$SR/usr/lib/python3/site-packages" \
        "$SR/usr/bin/python3.12" "$R113_FX/test-r113-storage-layout.py" || { rm -rf "$LIVE$R113_FX"; fail "r113 storage fixture with $SR's python"; }
    rm -rf "$LIVE$R113_FX"
done
# curtin EFS/serial guards (r108/r112) must still be in every curtin copy
while read -r CM; do
    grep -qF 'book3go: refuse firmware/EFS LUNs (r112)' "$CM" || fail "r112 EFS guard missing in $CM"
    grep -q 'book3go: reject ambiguous or path-mismatched serial resolution' "$CM" || fail "r108 guard missing in $CM"
done < <(find "$LIVE/snap/" -path '*/curtin/commands/block_meta.py')
echo "   r113 storage OK; sizes.py md5: $(for f in "${R113_ALL[@]}"; do m5 "$f"; done | tr '\n' ' ')"
