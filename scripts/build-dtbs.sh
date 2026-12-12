#!/bin/bash
# Build the GRUB-selectable DTBs from dts/ with cpp + dtc against the kernel tree's includes,
# the same way the shipped linux-dtb-galaxybook3go 2.5 package was built. Output: $WORK/dtbs/
. "$(dirname "$0")/common.sh"
O=$WORK/dtbs; mkdir -p "$O"; W=$(mktemp -d); cp "$REPO"/dts/* "$W/"
B=sc7280-samsung-galaxybook3go
build() { cpp -nostdinc -I "$W" -I "$KSRC/arch/arm64/boot/dts/qcom" -I "$KSRC/arch/arm64/boot/dts" -I "$KSRC/include" \
    -I "$KSRC/scripts/dtc/include-prefixes" -undef -D__DTS__ -x assembler-with-cpp "$W/$1.dts" > "$W/pp.dts"
  dtc -q -I dts -O dtb -o "$O/$2" "$W/pp.dts"; echo "$(md5sum < "$O/$2" | cut -c1-32)  $2"; }
build $B dtb-base.dtb      # installed as /boot/dtb-<krel> (casper / fallback)
for v in chgled chgled-nodp modem-audio-rtc-typec modem-audio-rtc modem; do build $B-$v $B-$v.dtb; done
rm -rf "$W"; echo "DTBS_OK $O (default boot = $B-chgled.dtb)"
