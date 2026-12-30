#!/bin/bash
# Read a built firmware-free disk image back and check it, without mounting it (no loop devices):
# partitions with sfdisk, the EFI partition with mtools, the ext4 root with debugfs at the partition offset.
# Usage: ci-check-image.sh <image.img>        Writes the file list and a report to $OUT/check/.
# Fails if any proprietary firmware is found: Samsung/Qualcomm subsystem images (*.mbn/*.mdt/*.b0x/*.jsn/*.qdb)
# that are not in the image's own provenance list of Ubuntu-archive files, any file whose md5 matches a Samsung
# file of firmware-checklist.md5, anything under qcom/sc7280/samsung or modem_pr, or private key material.
export BOOK3GO_CONFIG=${BOOK3GO_CONFIG:-$(cd "$(dirname "$0")/.." && pwd)/config.env.ci}
. "$(dirname "$0")/common.sh"
IMG=${1:?usage: ci-check-image.sh <image.img>}
CK=$OUT/check; rm -rf "$CK"; mkdir -p "$CK"
fails=0; ok() { echo "OK   $*"; }; bad() { echo "FAIL $*"; fails=$((fails+1)); }

# --- partition table
parts=$(sfdisk -d "$IMG" | sed -n 's/.*start= *\([0-9]*\).*type= *\([0-9a-fA-F]*\).*/\1 \2/p' | tr '\n' ' ')
read -r s1 t1 s2 t2 <<< "$parts"
[ "$t1" = ef ] && ok "p1 type ef (EFI system) at sector $s1" || bad "p1 type '$t1' (want ef)"
[ "$t2" = 83 ] && ok "p2 type 83 (Linux) at sector $s2" || bad "p2 type '$t2' (want 83)"
O1=$(( s1 * 512 )); O2=$(( s2 * 512 ))
FS="$IMG?offset=$O2"
dbg() { debugfs -R "$*" "$FS" 2>/dev/null; }

# --- EFI partition
mdir -i "$IMG@@$O1" -/ :: > "$CK/esp.txt" 2>&1 || true
grep -q "BOOTAA64 EFI" "$CK/esp.txt" && ok "ESP has EFI/BOOT/BOOTAA64.EFI" || bad "ESP lacks EFI/BOOT/BOOTAA64.EFI"
mcopy -n -i "$IMG@@$O1" ::EFI/BOOT/BOOTAA64.EFI "$CK/BOOTAA64.EFI" 2>/dev/null || true
ESP_UUID=$(strings "$CK/BOOTAA64.EFI" 2>/dev/null | sed -n 's/^search --no-floppy --fs-uuid --set=root //p' | head -1)

# --- root filesystem identity
FS_UUID=$(dumpe2fs -h "$FS" 2>/dev/null | sed -n 's/^Filesystem UUID: *//p')
FSTAB_UUID=$(dbg "cat /etc/fstab" | sed -n 's/^UUID=\([^[:space:]]*\)[[:space:]]*\/[[:space:]].*/\1/p')
[ -n "$FS_UUID" ] && [ "$FS_UUID" = "$ESP_UUID" ] && [ "$FS_UUID" = "$FSTAB_UUID" ] \
  && ok "root UUID $FS_UUID = embedded GRUB search = /etc/fstab" || bad "UUID mismatch fs=$FS_UUID grub=$ESP_UUID fstab=$FSTAB_UUID"

# --- full file list (breadth-first, one debugfs run per directory level)
: > "$CK/files.txt"; level=("/"); depth=0
while [ ${#level[@]} -gt 0 ] && [ $depth -lt 40 ]; do
  printf 'ls -p "%s"\n' "${level[@]}" > "$CK/cmd"
  debugfs -f "$CK/cmd" "$FS" 2>/dev/null | awk -v out="$CK/files.txt" '
    /^debugfs: ls -p "/ { d=$0; sub(/^debugfs: ls -p "/,"",d); sub(/"$/,"",d); if (d!="/") d=d"/"; next }
    /^\/[0-9]+\/[0-7]+\// { n=split($0,a,"/"); name=a[6]; if (name=="."||name=="..") next;
      mode=a[3]; size=a[7]; p=d name; printf "%s %s %s\n", mode, size, p >> out;
      if (substr(mode,1,2)=="04") print p }' > "$CK/next"
  mapfile -t level < "$CK/next"; depth=$((depth+1))
done
nfiles=$(wc -l < "$CK/files.txt")
[ "$nfiles" -gt 1000 ] && ok "file list: $nfiles entries ($depth levels)" || bad "file list has only $nfiles entries"
has() { awk -v p="$1" '$3==p{f=1} END{exit !f}' "$CK/files.txt"; }
# Names of the modules built into a GRUB EFI image: the ELF objects in its module area, by their .modname section.
# The memdisk of grub-mkstandalone holds every module as a file, so searching the image for a name proves nothing.
grub_modules() {
  perl -0777 -ne '
    exit 1 unless /mimg/g; my $b = pos() - 4; my ($o, $n) = unpack "x8 Q< Q<", substr($_, $b, 24);
    for (my $p = $b + $o; $p + 8 <= $b + $n; ) {
      my ($t, $s) = unpack "V V", substr($_, $p, 8); last if $s < 8;
      my $m = substr($_, $p + 8, $s - 8); $p += $s; next unless $t == 0 && $m =~ /^\x7fELF\x02/;
      my $sh = unpack "x40 Q<", $m; my ($es, $c, $x) = unpack "x58 v v v", $m;
      my @s = map { [unpack "V V Q< Q< Q< Q<", substr($m, $sh + $_ * $es, $es)] } 0 .. $c - 1;
      for (@s) { my $k = unpack "Z*", substr($m, $s[$x][4] + $_->[0], 32);
        print unpack("Z*", substr($m, $_->[4], $_->[5])), "\n" if $k eq ".modname" } }' "$1"
}

# Commands ("command <name>") and insmod arguments ("module <name>") of a GRUB script on stdin. Functions that the script
# defines itself are left out.
grub_needs() {
  sed -E "s/^[[:space:]]*#.*//; s/'[^']*'/Q/g; s/\"[^\"]*\"/Q/g; s/[$][{][^}]*[}]/V/g; s/[[:space:]]#.*//; s/[;{}]/\n/g" | awk '
    { i = 1
      while ($i ~ /^(if|elif|else|then|while|until|do|!)$/) i++
      if ($i == "" || $i ~ /^(fi|done)$/ || $i ~ /^[A-Za-z_][A-Za-z0-9_]*=/) next
      if ($i == "function") { fn[$(i+1)] = 1; next }
      cmd[$i] = 1
      if ($i == "insmod") mod[$(i+1)] = 1 }
    END { for (c in cmd) if (!(c in fn)) print "command", c; for (m in mod) print "module", m }' | sort
}

# --- kernel, DTBs, GRUB menu
K=$(dbg "cat /etc/book3go-image.conf" | sed -n 's/^KREL=//p')
for f in /boot/vmlinuz-$K /boot/initrd.img-$K /usr/lib/modules/$K/modules.dep; do has "$f" && ok "$f" || bad "missing $f"; done
for d in sc7280-samsung-galaxybook3go-chgled sc7280-samsung-galaxybook3go-chgled-nodp sc7280-samsung-galaxybook3go-modem-audio-rtc-typec; do
  has "/boot/dtbs/$d.dtb" && ok "/boot/dtbs/$d.dtb" || bad "missing /boot/dtbs/$d.dtb"; done
dbg "cat /boot/grub/grub.cfg" > "$CK/grub.cfg"
grep -q "search --no-floppy --fs-uuid --set=root $FS_UUID" "$CK/grub.cfg" && ok "grub.cfg searches root UUID" || bad "grub.cfg root UUID"
grep -q "linux /boot/vmlinuz-$K root=UUID=$FS_UUID ro" "$CK/grub.cfg" && ok "grub.cfg boots vmlinuz-$K root=UUID=$FS_UUID" || bad "grub.cfg linux line"
first_dtb=$(sed -n 's/^\tdevicetree //p' "$CK/grub.cfg" | head -1)
[ "$first_dtb" = /boot/dtbs/sc7280-samsung-galaxybook3go-chgled.dtb ] && ok "default entry DTB $first_dtb" || bad "default DTB '$first_dtb'"
for d in $(sed -n 's/^\tdevicetree //p' "$CK/grub.cfg"); do has "$d" || bad "grub.cfg names missing $d"; done
nodtb=$(awk '/^[[:space:]]*linux[[:space:]]/{l++} /^[[:space:]]*devicetree[[:space:]]/{d++} END{print l-d}' "$CK/grub.cfg")
[ "$nodtb" = 0 ] && ok "every kernel entry has a devicetree" || bad "$nodtb GRUB kernel entries without a devicetree"
# update-grub, which kernel hooks and GRUB package updates call, must be the image's own and stay so
dbg "dump /usr/sbin/update-grub $CK/update-grub" >/dev/null
cmp -s "$CK/update-grub" "$REPO/image/ci/overlay/usr/sbin/update-grub" \
  && awk '$3=="/usr/sbin/update-grub" && substr($1,4,3)=="755"{f=1} END{exit !f}' "$CK/files.txt" \
  && dbg "cat /var/lib/dpkg/diversions" | grep -x -A2 /usr/sbin/update-grub | tr '\n' ' ' | grep -qx '/usr/sbin/update-grub /usr/sbin/update-grub.distrib : ' \
  && ok "update-grub writes the image's menu and is diverted" || bad "update-grub is not the image's own, or not diverted"
mkdir -p "$CK/dtb"; dbg "dump /boot/dtbs/sc7280-samsung-galaxybook3go-chgled.dtb $CK/dtb/chgled.dtb" >/dev/null
if command -v dtc >/dev/null; then
  dtc -q -I dtb -O dts "$CK/dtb/chgled.dtb" > "$CK/dtb/chgled.dts" 2>/dev/null || true
  grep -q 'compatible = "samsung,galaxybook3go' "$CK/dtb/chgled.dts" \
    && ok "default DTB decompiles, compatible samsung,galaxybook3go" || bad "default DTB compatible"
fi

# --- GRUB must be able to read the kernel: arm64 packages install Image.gz as vmlinuz, and the embedded config moves
# $prefix to the root partition, which has no GRUB modules, so nothing can be loaded later
dbg "dump /boot/vmlinuz-$K $CK/vmlinuz" >/dev/null
grub_modules "$CK/BOOTAA64.EFI" > "$CK/grub-modules.txt" 2>/dev/null || true
case $(head -c 2 "$CK/vmlinuz" 2>/dev/null | od -An -tx1 | tr -d ' ') in
  4d5a) zc=none; kcat="cat" ;;
  1f8b) zc=gzip; kcat="gzip -dc" ;;
  *) zc=unknown; kcat="cat" ;;
esac
magic=$($kcat "$CK/vmlinuz" 2>/dev/null | head -c 60 | od -An -v -tx1 | tr -d ' \n' || true)
[ "${magic:0:4}${magic:112:8}" = 4d5a41524d64 ] && ok "vmlinuz-$K is an arm64 EFI-stub Image (compression: $zc)" \
  || bad "vmlinuz-$K is not an arm64 EFI-stub Image, plain or gzip"
if [ $zc = gzip ]; then
  grep -qx gzio "$CK/grub-modules.txt" && ok "BOOTAA64.EFI has gzio built in for the gzip kernel" \
    || bad "vmlinuz-$K is gzip-compressed but BOOTAA64.EFI lacks the gzio module"
fi
rm -f "$CK/vmlinuz"
# Every command of the embedded config and of grub.cfg must come from a built-in module (or from the GRUB kernel).
# GRUB's own command list (command.lst, "name: module") is in the memdisk of the image, as plain text.
strings "$CK/BOOTAA64.EFI" 2>/dev/null | grep -E '^\*?[^ :]+: [a-z0-9_]+$' | sed 's/^\*//; s/://' | sort -u > "$CK/grub-commands.txt" || true
{ strings "$CK/BOOTAA64.EFI" 2>/dev/null | grep -E '^(search --no-floppy|set prefix=|configfile )' || true; cat "$CK/grub.cfg"; } | grub_needs > "$CK/grub-needs.txt"
gbad=
while read -r kind x; do
  case $kind in
    module) m=$x ;;
    command) case $x in set|unset|insmod) continue ;; esac      # in the GRUB kernel
      m=$(awk -v c="$x" '$1==c {print $2; exit}' "$CK/grub-commands.txt") ;;
  esac
  [ -n "$m" ] || { gbad="$gbad $x(unknown command)"; continue; }
  grep -qx "$m" "$CK/grub-modules.txt" || gbad="$gbad $x($m)"
done < <(cat "$CK/grub-needs.txt"; printf 'module %s\n' part_msdos ext2)      # the root partition of this image
if [ -s "$CK/grub-commands.txt" ] && grep -q '^command menuentry$' "$CK/grub-needs.txt" && [ -z "$gbad" ]; then
  ok "BOOTAA64.EFI has the modules of all GRUB menu commands: $(sed -n 's/^command //p' "$CK/grub-needs.txt" | tr '\n' ' ')"
else bad "BOOTAA64.EFI lacks modules the GRUB menu needs, as command(module):${gbad:- menu or command list unreadable}"; fi

# --- firmware: everything under */lib/firmware, with provenance
dbg "cat /usr/share/doc/book3go-firmware-free/SOURCES" > "$CK/SOURCES"
awk '$3 ~ /^\/(usr\/)?lib\/firmware\// && substr($1,1,2)=="10" {print $3}' "$CK/files.txt" | sort > "$CK/firmware-files.txt"
awk '$3 ~ /^\/(usr\/)?lib\/firmware\// && substr($1,1,2)=="12" {print $3}' "$CK/files.txt" | sort > "$CK/firmware-links.txt"
echo "firmware files in the image: $(wc -l < "$CK/firmware-files.txt") (+$(wc -l < "$CK/firmware-links.txt") symlinks)"
mkdir -p "$CK/dpkg"; dbg "rdump /var/lib/dpkg/info $CK/dpkg" >/dev/null
cat "$CK"/dpkg/info/*.list 2>/dev/null | sort -u > "$CK/owned.txt"
srcpaths=$(grep -v '^#' "$CK/SOURCES" | awk '{print $2}')
: > "$CK/firmware-report.txt"
while read -r f; do
  rel=${f#/usr}; rel=/usr${rel}
  owner=$(grep -lxF -e "$f" -e "$rel" -e "${f#/usr}" "$CK"/dpkg/info/*.list 2>/dev/null | head -1 | xargs -r basename | sed 's/\.list$//' || true)
  src=$(printf '%s\n' $srcpaths | grep -xF -e "$f" -e "$rel" || true)
  echo "$f  ${owner:+package=$owner}${src:+source=$(grep -F "  $src  " "$CK/SOURCES" | awk '{print $3}')}" >> "$CK/firmware-report.txt"
  [ -n "$owner$src" ] || bad "firmware file of unknown origin: $f"
done < "$CK/firmware-files.txt"
cat "$CK/firmware-report.txt"
# provenance hashes match the files
mkdir -p "$CK/fw"
grep -v '^#' "$CK/SOURCES" | while read -r sha p src n; do
  dbg "dump $p $CK/fw/x" >/dev/null; got=$(sha256sum < "$CK/fw/x" | cut -c1-64); rm -f "$CK/fw/x"
  [ "$got" = "$sha" ] && echo "OK   $p sha256 matches $src" || echo "FAIL $p sha256 $got != $sha"
done | tee "$CK/sources-check.txt"
fails=$(( fails + $(grep -c '^FAIL' "$CK/sources-check.txt" || true) ))

# banned names anywhere in the file system (provenance-listed Ubuntu files excepted)
grep -Ei '\.(mbn|mdt|b0[0-9a-f]|jsn|qdb|acdb)$|/qcom/sc7280/samsung/|/modem_pr/|bdwlan|/qc(dx|adsp|cdsp|mpss|vss|ipa)[^/]*$|/ipa_fws\.|/wpss\.mbn$' \
  <(awk '{print $3}' "$CK/files.txt") | sort > "$CK/banned-candidates.txt" || true
while read -r f; do
  rel=/usr${f#/usr}
  if printf '%s\n' $srcpaths | grep -qxF -e "$f" -e "$rel"; then echo "     allowed (Ubuntu archive, listed in SOURCES): $f"
  else bad "proprietary-looking file: $f"; fi
done < "$CK/banned-candidates.txt"
[ -s "$CK/banned-candidates.txt" ] || ok "no *.mbn/*.mdt/*.b0x/*.jsn/*.qdb names at all"
# md5 against the Samsung firmware set (firmware-checklist.md5); the upstream linux-firmware entries and our own topology are allowed
GEN='/qcom/a660_(gmu\.bin|sqe\.fw)$|/ath11k/WCN6750/hw1\.0/(regdb\.bin|Notice\.txt)$|/qca/msnv11\.bin$|-tplg\.bin$'
grep -Ev "$GEN" "$REPO/firmware-checklist.md5" | awk '{print $1}' | sort -u > "$CK/samsung-md5.txt"
: > "$CK/fw-md5.txt"
while read -r f; do dbg "dump $f $CK/fw/x" >/dev/null; echo "$(md5sum < "$CK/fw/x" | cut -c1-32)  $f" >> "$CK/fw-md5.txt"; rm -f "$CK/fw/x"; done < "$CK/firmware-files.txt"
hits=$(awk '{print $1}' "$CK/fw-md5.txt" | grep -xFf "$CK/samsung-md5.txt" || true)
[ -z "$hits" ] && ok "no firmware file matches any of $(wc -l < "$CK/samsung-md5.txt") Samsung md5s in firmware-checklist.md5" \
  || bad "files matching Samsung firmware md5s: $(grep -F "$hits" "$CK/fw-md5.txt")"
grep -q '/lib/firmware/qcom/sc7280/samsung' "$CK/firmware-files.txt" && bad "qcom/sc7280/samsung present" || ok "no /lib/firmware/qcom/sc7280/samsung"


# --- audio: everything sound needs except the ADSP firmware
TPLG_MD5=$(sed -n 's/^TPLG_MD5=//p' "$REPO/scripts/build-topology.sh")
fmd5() { dbg "dump $1 $CK/fw/x" >/dev/null; md5sum < "$CK/fw/x" | cut -c1-32; rm -f "$CK/fw/x"; }
for f in /usr/lib/firmware/qcom/qcs6490 /usr/lib/firmware/book3go-spk3e/qcom/qcs6490; do f=$f/SC7280-GalaxyBook3Go-tplg.bin
  has "$f" && [ "$(fmd5 "$f")" = "$TPLG_MD5" ] && ok "$f md5 $TPLG_MD5" || bad "audio topology $f missing or different"; done
has /usr/share/doc/book3go-firmware-free/audioreach-topology.LICENSE.BSD-3-Clause && ok "topology license text" || bad "topology license text missing"
n0=$fails
while read -r f; do
  has "/$f" && [ "$(fmd5 "/$f")" = "$(md5sum < "$REPO/rootfs-overlay/$f" | cut -c1-32)" ] || bad "/$f missing or not the overlay's"
done < <(cd "$REPO/rootfs-overlay" && find etc/wireplumber usr/share/wireplumber usr/share/alsa etc/systemd/user/wireplumber.service.d \
  etc/modprobe.d/alsa-base.conf usr/local/lib/book3go/wait-audio-card.sh usr/local/sbin/book3go-dp-audio-eval \
  usr/local/sbin/book3go-dp-audio-refresh etc/systemd/system/book3go-dp-audio-boot.service \
  etc/udev/rules.d/90-book3go-dp-audio.rules etc/initramfs-tools/hooks/book3go-no-q6v5-pas -type f)
dbg "cat /var/lib/dpkg/diversions" > "$CK/diversions.txt"
while IFS='|' read -r f d; do [ -n "$f" ] && [ -e "$REPO/rootfs-overlay$f" ] || continue
  grep -qxF "$d" "$CK/diversions.txt" || bad "$f is not diverted"; done < "$REPO/rootfs-overlay/usr/local/share/book3go/diversions.list"
dbg "cat /var/lib/dpkg/status" | awk '/^Package: /{p=$2} /^Status: install ok installed/{print p}' | sort > "$CK/installed-packages.txt"
PK="alsa-ucm-conf alsa-utils"; PROF=$(dbg "cat /etc/book3go-image.conf" | sed -n 's/^PROFILE=//p')
[ "$PROF" = desktop ] && PK="$PK pipewire pipewire-pulse pipewire-alsa wireplumber libspa-0.2-bluetooth rtkit"
for p in $PK; do grep -qxF "$p" "$CK/installed-packages.txt" || bad "package $p not installed"; done
L=/usr/share/alsa/ucm2/codecs
for f in $L/wcd938x/HeadphoneEnableSeq.conf $L/wcd938x/HeadphoneDisableSeq.conf $L/qcom-lpass/rx-macro/HeadphoneEnableSeq.conf; do
  has "$f" || bad "$f (included by HiFi.conf) missing"; done
has /etc/systemd/system/multi-user.target.wants/book3go-dp-audio-boot.service || bad "book3go-dp-audio-boot.service not enabled"
links="/etc/systemd/system/pd-mapper.service"
[ "$PROF" = desktop ] && for u in pipewire.service pipewire.socket pipewire-pulse.service pipewire-pulse.socket wireplumber.service; do
  links="$links /var/lib/gdm3/.config/systemd/user/$u"; done
for l in $links; do dbg "stat $l" | grep '/dev/null' >/dev/null || bad "$l is not masked"; done
if [ -s "$CK/dtb/chgled.dts" ]; then
  awk '/^\tsound \{/,/^\t\};/' "$CK/dtb/chgled.dts" > "$CK/dtb/sound.dts"
  for x in 'model = "SC7280-GalaxyBook3Go"' 'status = "okay"' spk-lpi-playback-dai-link wcd-playback-dai-link va-dai-link dp-dai-link; do
    grep -qF "$x" "$CK/dtb/sound.dts" || bad "default DTB sound node lacks $x"; done
fi
for f in qcadsp7280.mbn adspr.jsn adspua.jsn; do
  grep -q "/$f\$" <(dbg "cat /usr/share/book3go/firmware-checklist.md5") || bad "$f not in the firmware helper's checklist"; done
[ "$fails" = "$n0" ] && ok "audio chain: UCM, WirePlumber, DP audio units, alsa-base.conf, diversions, packages, masks, DTB sound node, helper checklist"

# --- overlay helpers must be executable, and Ubuntu's own rmtfs unit (it would start the modem) must be masked
nox=$(awk '$3 ~ /^\/usr\/local\/(bin|sbin|libexec)\/|^\/etc\/(grub\.d|initramfs-tools\/hooks|kernel\/postinst\.d)\/.*book3go|^\/usr\/lib\/systemd\/system-sleep\/book3go/ && substr($1,1,2)=="10" && substr($1,4,3)!="755" {print $3}' "$CK/files.txt")
[ -z "$nox" ] && ok "overlay helpers are mode 0755" || bad "not executable: $(echo $nox)"
dbg "stat /etc/systemd/system/rmtfs.service" | grep '/dev/null' >/dev/null && ok "rmtfs.service masked" || bad "rmtfs.service not masked"
# --- secrets and personal files
grep -Ei '/(signing_key[^/]*|x509\.genkey|[^/]*\.priv|[^/]*\.nmconnection|wpa_supplicant[^/]*\.conf|wifi[^/]*\.txt|docker\.sources|30-book3go-user-defaults|TOOLS\.md|acpi-MSDM\.bin|[^/]*dpp-struct[^/]*)$' \
  <(awk '$3 !~ /^\/usr\/share\/dbus-1\// {print $3}' "$CK/files.txt") > "$CK/secret-candidates.txt" || true
[ -s "$CK/secret-candidates.txt" ] && bad "key/credential/personal files: $(tr '\n' ' ' < "$CK/secret-candidates.txt")" || ok "no key, credential or personal setting files"
awk '$3 ~ /^\/etc\/NetworkManager\/system-connections\// && substr($1,1,2)=="10"' "$CK/files.txt" | grep -q . && bad "NetworkManager connections present" || ok "no saved network connections"
mid=$(awk '$3=="/etc/machine-id"{print $2}' "$CK/files.txt"); [ "${mid:-x}" = 0 ] && ok "/etc/machine-id empty" || bad "/etc/machine-id size ${mid:-missing}"
for f in /etc/ssh/ssh_host_rsa_key /etc/ssh/ssh_host_ed25519_key; do has "$f" && bad "ssh host key $f baked in" || true; done

# --- keys every machine must generate for itself
shared=$(awk 'substr($1,1,2)=="10" && $2>0 && $3 ~ /^\/(etc|var\/lib)\// && $3 ~ /(\.key|_key|ssl-cert-snakeoil\.pem|\/random-seed)$/ {print $3}' "$CK/files.txt")
[ -z "$shared" ] && ok "no generated key is shared by all copies of the image" || bad "generated keys baked in: $(echo $shared)"
W=/etc/systemd/system
for x in "ssl-cert $W/multi-user.target.wants/ssl-cert.service" "brltty $W/sysinit.target.wants/book3go-brlapi-key.service"; do
  set -- $x; grep -qxF "$1" "$CK/installed-packages.txt" || continue
  has "$2" && ok "$1: key is created on the first boot" || bad "$1 installed but $2 not enabled"; done

# --- module signatures
mkdir -p "$CK/ko"; n=0
for m in $(awk -v k="/usr/lib/modules/$K/updates/" 'index($3,k)==1 && $3 ~ /\.ko$/ {print $3}' "$CK/files.txt") \
         $(awk -v k="/usr/lib/modules/$K/kernel/drivers/gpu/drm/msm/" 'index($3,k)==1 && $3 ~ /\.ko(\.zst|\.xz)?$/ {print $3}' "$CK/files.txt"); do
  dbg "dump $m $CK/ko/m" >/dev/null; n=$((n+1))
  if tail -c 28 "$CK/ko/m" | grep -q "Module signature appended"; then echo "OK   signed $(basename "$m")"; else bad "unsigned module $m"; fi
done
[ $n -ge 5 ] || bad "only $n modules checked"

size=$(stat -c %s "$IMG")
echo "image $IMG: $size bytes ($(( size / 1048576 )) MiB), root fs $(dumpe2fs -h "$FS" 2>/dev/null | awk -F: '/^Block count/{b=$2} /^Free blocks/{f=$2} /^Block size/{s=$2} END{printf "%d MiB used of %d MiB", (b-f)*s/1048576, b*s/1048576}')"
[ $fails = 0 ] || die "$fails check(s) failed; see $CK"
echo "CI_CHECK_OK $IMG"
