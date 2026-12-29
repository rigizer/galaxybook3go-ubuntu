# Manifest

Every file in this repository, what it is for and where it came from. "Original project" means the author's private
working folder (not a git repository) and build container; "generated" means produced for this publication.

## Included

| Path | Purpose | Origin |
|---|---|---|
| `.gitignore` | Blocks the excluded categories below | Written for this publication |
| `audio/topology/B3G-SPK.m4` | AudioReach topology source (variant E is the shipped one) | Original project topology-src (m4 only) |
| `audio/topology/B3G-SPK-LPI.m4` | AudioReach topology source (variant E is the shipped one) | Original project topology-src (m4 only) |
| `audio/topology/B3G-SPK-LPI-D.m4` | AudioReach topology source (variant E is the shipped one) | Original project topology-src (m4 only) |
| `audio/topology/B3G-SPK-LPI-E.m4` | AudioReach topology source (variant E is the shipped one) | Original project topology-src (m4 only) |
| `BUILDING.md` | Documentation | Written for this publication |
| `config.env.example` | Single build configuration (paths, optional icecc, signing dir) | Written for this publication |
| `docker/docker-compose.yml` | Build container | Written for this publication from the original compose/entrypoint (Dockerfile untested) |
| `docker/Dockerfile` | Build container | Written for this publication from the original compose/entrypoint (Dockerfile untested) |
| `docker/entrypoint.sh` | Build container | Written for this publication from the original compose/entrypoint (Dockerfile untested) |
| `docs/INSTALLED-TO-IMAGE.md` | Porting guide / status tables (Korean) | Original project docs/; IPs, user names and credential workflow scrubbed |
| `docs/notes/capture-path.md` | Technical note | Original project notes/; IPs and names scrubbed |
| `docs/notes/charge-led-analysis.md` | Technical note | Original project notes/; IPs and names scrubbed |
| `docs/notes/dp-4lane-rootcause.md` | Technical note | Original project notes/; IPs and names scrubbed |
| `docs/notes/hdmi-dpu-mixer-analysis.md` | Technical note | Original project notes/; IPs and names scrubbed |
| `docs/notes/modem-5g-analysis.md` | Technical note | Original project notes/; IPs and names scrubbed |
| `docs/notes/playback-path.md` | Technical note | Original project notes/; IPs and names scrubbed |
| `docs/notes/power-s2idle-s2work.md` | Technical note | Original project notes/; IPs and names scrubbed |
| `docs/notes/q6apm-dai-bug.md` | Technical note | Original project notes/; IPs and names scrubbed |
| `docs/notes/samsung-ec-drivers.md` | Technical note | Original project notes/; IPs and names scrubbed |
| `docs/notes/samsung-keyboard-drivers.md` | Technical note | Original project notes/; IPs and names scrubbed |
| `docs/notes/speaker-windows-analysis.md` | Technical note | Original project notes/; IPs and names scrubbed |
| `docs/notes/typec-s2mm006-re.md` | Technical note | Original project notes/; IPs and names scrubbed |
| `docs/PORTING-GUIDE.md` | Porting guide / status tables (Korean) | Original project docs/; IPs, user names and credential workflow scrubbed |
| `docs/windows-driver-catalog.md` | Porting guide / status tables (Korean) | Original project docs/; IPs, user names and credential workflow scrubbed |
| `drivers/book3go-a96t396/book3go-a96t396.c` | Out-of-tree driver source | Original project kernel-modules/ (sources only) |
| `drivers/book3go-a96t396/Makefile` | Out-of-tree driver source | Original project kernel-modules/ (sources only) |
| `drivers/book3go-ec2/book3go-ec2.c` | Out-of-tree driver source | Original project kernel-modules/ (sources only) |
| `drivers/book3go-ec2/Makefile` | Out-of-tree driver source | Original project kernel-modules/ (sources only) |
| `drivers/hid-book3go-kbd/hid-book3go-kbd.c` | Out-of-tree driver source | Original project kernel-modules/ (sources only) |
| `drivers/hid-book3go-kbd/Kbuild` | Out-of-tree driver source | Original project kernel-modules/ (sources only) |
| `drivers/hid-book3go-kbd/Makefile` | Out-of-tree driver source | Original project kernel-modules/ (sources only) |
| `drivers/s2mm006/Makefile` | USB-C PD controller driver v3.12 | Original project kernel-modules/s2mm006-v3.12 (sources only) |
| `drivers/s2mm006/s2mm006.c` | USB-C PD controller driver v3.12 | Original project kernel-modules/s2mm006-v3.12 (sources only) |
| `dts/audio2-overlay.dtsi` | Device tree source of the GRUB boot DTBs (rebuilds linux-dtb 2.5 byte-identical) | r154 kernel tree arch/arm64/boot/dts/qcom; BT address comment scrubbed |
| `dts/audio-overlay.dtsi` | Device tree source of the GRUB boot DTBs (rebuilds linux-dtb 2.5 byte-identical) | r154 kernel tree arch/arm64/boot/dts/qcom; BT address comment scrubbed |
| `dts/bl-overlay.dtsi` | Device tree source of the GRUB boot DTBs (rebuilds linux-dtb 2.5 byte-identical) | r154 kernel tree arch/arm64/boot/dts/qcom; BT address comment scrubbed |
| `dts/dsp-overlay.dtsi` | Device tree source of the GRUB boot DTBs (rebuilds linux-dtb 2.5 byte-identical) | r154 kernel tree arch/arm64/boot/dts/qcom; BT address comment scrubbed |
| `dts/edp-overlay.dtsi` | Device tree source of the GRUB boot DTBs (rebuilds linux-dtb 2.5 byte-identical) | r154 kernel tree arch/arm64/boot/dts/qcom; BT address comment scrubbed |
| `dts/gpu-overlay.dtsi` | Device tree source of the GRUB boot DTBs (rebuilds linux-dtb 2.5 byte-identical) | r154 kernel tree arch/arm64/boot/dts/qcom; BT address comment scrubbed |
| `dts/modem-overlay.dtsi` | Device tree source of the GRUB boot DTBs (rebuilds linux-dtb 2.5 byte-identical) | r154 kernel tree arch/arm64/boot/dts/qcom; BT address comment scrubbed |
| `dts/sc7280-samsung-galaxybook3go.dts` | Device tree source of the GRUB boot DTBs (rebuilds linux-dtb 2.5 byte-identical) | r154 kernel tree arch/arm64/boot/dts/qcom; BT address comment scrubbed |
| `dts/sc7280-samsung-galaxybook3go-chgled.dts` | Device tree source of the GRUB boot DTBs (rebuilds linux-dtb 2.5 byte-identical) | r154 kernel tree arch/arm64/boot/dts/qcom; BT address comment scrubbed |
| `dts/sc7280-samsung-galaxybook3go-chgled-nodp.dts` | Device tree source of the GRUB boot DTBs (rebuilds linux-dtb 2.5 byte-identical) | r154 kernel tree arch/arm64/boot/dts/qcom; BT address comment scrubbed |
| `dts/sc7280-samsung-galaxybook3go-modem.dts` | Device tree source of the GRUB boot DTBs (rebuilds linux-dtb 2.5 byte-identical) | r154 kernel tree arch/arm64/boot/dts/qcom; BT address comment scrubbed |
| `dts/sc7280-samsung-galaxybook3go-modem-audio.dts` | Device tree source of the GRUB boot DTBs (rebuilds linux-dtb 2.5 byte-identical) | r154 kernel tree arch/arm64/boot/dts/qcom; BT address comment scrubbed |
| `dts/sc7280-samsung-galaxybook3go-modem-audio-rtc.dts` | Device tree source of the GRUB boot DTBs (rebuilds linux-dtb 2.5 byte-identical) | r154 kernel tree arch/arm64/boot/dts/qcom; BT address comment scrubbed |
| `dts/sc7280-samsung-galaxybook3go-modem-audio-rtc-typec.dts` | Device tree source of the GRUB boot DTBs (rebuilds linux-dtb 2.5 byte-identical) | r154 kernel tree arch/arm64/boot/dts/qcom; BT address comment scrubbed |
| `dts/sc7280-samsung-galaxybook3go-modem-audio-rtc-typec-spk3b.dts` | Device tree source of the GRUB boot DTBs (rebuilds linux-dtb 2.5 byte-identical) | r154 kernel tree arch/arm64/boot/dts/qcom; BT address comment scrubbed |
| `dts/spk3-overlay.dtsi` | Device tree source of the GRUB boot DTBs (rebuilds linux-dtb 2.5 byte-identical) | r154 kernel tree arch/arm64/boot/dts/qcom; BT address comment scrubbed |
| `dts/venus-overlay.dtsi` | Device tree source of the GRUB boot DTBs (rebuilds linux-dtb 2.5 byte-identical) | r154 kernel tree arch/arm64/boot/dts/qcom; BT address comment scrubbed |
| `dts/wifi-overlay.dtsi` | Device tree source of the GRUB boot DTBs (rebuilds linux-dtb 2.5 byte-identical) | r154 kernel tree arch/arm64/boot/dts/qcom; BT address comment scrubbed |
| `FIRMWARE.md` | Documentation | Written for this publication |
| `firmware-checklist.md5` | md5 of every firmware file the image carries (no files) | Read from the r144 install tree manifest |
| `image/autoinstall.yaml` | Installer autoinstall / GRUB config of the live image | Original project top level |
| `image/grub.cfg` | Installer autoinstall / GRUB config of the live image | Original project top level |
| `image/grub-42_book3go` | Installer autoinstall / GRUB config of the live image | Original project top level |
| `image/grub-43_book3go-fallback` | Installer autoinstall / GRUB config of the live image | Original project top level |
| `kernel/config-7.3.0-r154` | Kernel .config of the shipped kernel 7.3.0-dirty-r154 | Original project kernel-builds/r154 |
| `kernel/config-7.3.8-r154` | The same config resolved by olddefconfig on Linux 7.3.8; used by `scripts/build-kernel.sh` since v1.1.0 | Generated for v1.1.0 |
| `kernel/diffconfig-r154-vs-base.txt` | r154 config changes vs the previous kernel | Original project kernel-builds/r154 |
| `kernel/patches/0001-arm64-dts-qcom-add-samsung-galaxy-book3-go.patch` | Kernel patch (see BUILDING.md table) | Generated: vanilla v7.3 vs the r154 tree, split by subsystem; BT address comment scrubbed |
| `kernel/patches/0002-drm-panel-edp-add-BOE-0x0868.patch` | Kernel patch (see BUILDING.md table) | Generated: vanilla v7.3 vs the r154 tree, split by subsystem; BT address comment scrubbed |
| `kernel/patches/0003-firmware-qcom-scm-allow-qseecom-on-galaxybook3go.patch` | Kernel patch (see BUILDING.md table) | Generated: vanilla v7.3 vs the r154 tree, split by subsystem; BT address comment scrubbed |
| `kernel/patches/0004-net-qrtr-ns-retry-announce.patch` | Kernel patch (see BUILDING.md table) | Generated: vanilla v7.3 vs the r154 tree, split by subsystem; BT address comment scrubbed |
| `kernel/patches/0005-asoc-qcom-qdsp6-and-sc8280xp-book3go-audio.patch` | Kernel patch (see BUILDING.md table) | Generated: vanilla v7.3 vs the r154 tree, split by subsystem; BT address comment scrubbed |
| `kernel/patches/0006-drm-msm-adreno-gmu-sync-state-stub.patch` | Kernel patch (see BUILDING.md table) | Generated: vanilla v7.3 vs the r154 tree, split by subsystem; BT address comment scrubbed |
| `kernel/patches/0007-drm-msm-dpu-mixer-dither-and-plane-binding.patch` | Kernel patch (see BUILDING.md table) | Generated: vanilla v7.3 vs the r154 tree, split by subsystem; BT address comment scrubbed |
| `kernel/patches/0008-drm-msm-dp-link-bpp-typec-lanes-and-audio-teardown.patch` | Kernel patch (see BUILDING.md table) | Generated: vanilla v7.3 vs the r154 tree, split by subsystem; BT address comment scrubbed |
| `kernel/patches/0009-phy-qcom-qmp-combo-pending-switch-and-dp-knobs.patch` | Kernel patch (see BUILDING.md table) | Generated: vanilla v7.3 vs the r154 tree, split by subsystem; BT address comment scrubbed |
| `kernel/patches/0010-misc-fastrpc-unsigned-pd-initmem.patch` | Kernel patch (see BUILDING.md table) | Generated: vanilla v7.3 vs the r154 tree, split by subsystem; BT address comment scrubbed |
| `kernel/patches/0011-iio-st-accel-lis2ds12-no-axis-enable.patch` | Kernel patch (see BUILDING.md table) | Generated: vanilla v7.3 vs the r154 tree, split by subsystem; BT address comment scrubbed |
| `kernel/patches/0012-localversion-dirty.patch` | Kernel patch (see BUILDING.md table) | Generated: vanilla v7.3 vs the r154 tree, split by subsystem; BT address comment scrubbed |
| `kernel/patches/0013-namei-dont-reveal-overmounted-entries-in-refwalk.patch` | Kernel patch (see BUILDING.md table) | Backport of upstream 8189ab688f5a to 7.3.8 (v1.1.0) |
| `kernel/patches/0014-xen-events-take-xenbus-device-reference-for-events.patch` | Kernel patch (see BUILDING.md table) | Backport of upstream d03e35d8317a to 7.3.8, CVE-2026-145923 (v1.1.0) |
| `kernel/patches/series` | Patch order | Generated |
| `LICENSE-NOTES.md` | Documentation | Written for this publication |
| `README.md` | Documentation | Written for this publication |
| `SECURITY.md` | Documentation | Written for this publication |
| `rootfs-overlay/etc/apparmor.d/local/fusermount3` | File installed into the image at /etc/apparmor.d/local/fusermount3 | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/apparmor.d/usr.libexec.ibus-engine-hangul` | File installed into the image at /etc/apparmor.d/usr.libexec.ibus-engine-hangul | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/apparmor.d/usr.libexec.ibus-setup-hangul` | File installed into the image at /etc/apparmor.d/usr.libexec.ibus-setup-hangul | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/apparmor.d/Xorg` | File installed into the image at /etc/apparmor.d/Xorg | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/apt/apt.conf.d/99book3go-postinvoke` | File installed into the image at /etc/apt/apt.conf.d/99book3go-postinvoke | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/apt/preferences.d/book3go-no-foreign-kernel` | File installed into the image at /etc/apt/preferences.d/book3go-no-foreign-kernel | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/apt/sources.list.d/docker.sources` | File installed into the image at /etc/apt/sources.list.d/docker.sources | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/dconf/db/gdm.d/10-book3go-nosuspend` | File installed into the image at /etc/dconf/db/gdm.d/10-book3go-nosuspend | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/dconf/db/local.d/10-book3go-gnome` | File installed into the image at /etc/dconf/db/local.d/10-book3go-gnome | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/dconf/db/local.d/20-book3go-r111` | File installed into the image at /etc/dconf/db/local.d/20-book3go-r111 | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/dconf/db/local.d/30-book3go-user-defaults` | File installed into the image at /etc/dconf/db/local.d/30-book3go-user-defaults | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/dconf/profile/gdm` | File installed into the image at /etc/dconf/profile/gdm | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/default/book3go-office-dp` | File installed into the image at /etc/default/book3go-office-dp | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/default/grub.d/10-book3go.cfg` | File installed into the image at /etc/default/grub.d/10-book3go.cfg | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/default/grub.d/99-book3go-cmdline.cfg` | File installed into the image at /etc/default/grub.d/99-book3go-cmdline.cfg | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/environment.d/90-book3go-vaapi.conf` | File installed into the image at /etc/environment.d/90-book3go-vaapi.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/fonts/conf.d/56-book3go-fonts.conf` | File installed into the image at /etc/fonts/conf.d/56-book3go-fonts.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/grub.d/42_book3go` | File installed into the image at /etc/grub.d/42_book3go | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/grub.d/43_book3go-fallback` | File installed into the image at /etc/grub.d/43_book3go-fallback | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/initramfs-tools/hooks/book3go-no-q6v5-pas` | File installed into the image at /etc/initramfs-tools/hooks/book3go-no-q6v5-pas | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/initramfs-tools/hooks/book3go-serial-lun` | File installed into the image at /etc/initramfs-tools/hooks/book3go-serial-lun | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/initramfs-tools/modules` | File installed into the image at /etc/initramfs-tools/modules | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/modprobe.d/alsa-base.conf` | File installed into the image at /etc/modprobe.d/alsa-base.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/modprobe.d/book3go-qcom-edac-hold.conf` | File installed into the image at /etc/modprobe.d/book3go-qcom-edac-hold.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/modprobe.d/book3go-regdom.conf` | File installed into the image at /etc/modprobe.d/book3go-regdom.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/modprobe.d/book3go-video.conf` | File installed into the image at /etc/modprobe.d/book3go-video.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/modules-load.d/book3go-ec2.conf` | File installed into the image at /etc/modules-load.d/book3go-ec2.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/modules-load.d/book3go-kbd.conf` | File installed into the image at /etc/modules-load.d/book3go-kbd.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/modules-load.d/book3go-net.conf` | File installed into the image at /etc/modules-load.d/book3go-net.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/modules-load.d/book3go-rfcomm.conf` | File installed into the image at /etc/modules-load.d/book3go-rfcomm.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/NetworkManager/conf.d/30-book3go-mac.conf` | File installed into the image at /etc/NetworkManager/conf.d/30-book3go-mac.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/NetworkManager/conf.d/99-book3go-manage-all.conf` | File installed into the image at /etc/NetworkManager/conf.d/99-book3go-manage-all.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/polkit-1/rules.d/50-book3go-charge-limit.rules` | File installed into the image at /etc/polkit-1/rules.d/50-book3go-charge-limit.rules | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/polkit-1/rules.d/50-book3go-modem.rules` | File installed into the image at /etc/polkit-1/rules.d/50-book3go-modem.rules | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/polkit-1/rules.d/50-book3go-monitors-sync.rules` | File installed into the image at /etc/polkit-1/rules.d/50-book3go-monitors-sync.rules | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/profile.d/book3go-npu.sh` | File installed into the image at /etc/profile.d/book3go-npu.sh | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/sysctl.d/99-book3go-swap.conf` | File installed into the image at /etc/sysctl.d/99-book3go-swap.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/journald.conf.d/50-size.conf` | File installed into the image at /etc/systemd/journald.conf.d/50-size.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/logind.conf.d/10-book3go-no-button-actions.conf` | File installed into the image at /etc/systemd/logind.conf.d/10-book3go-no-button-actions.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/logind.conf.d/20-book3go-lid-suspend.conf` | File installed into the image at /etc/systemd/logind.conf.d/20-book3go-lid-suspend.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/apt-daily-upgrade.timer.d/50-ac-only.conf` | File installed into the image at /etc/systemd/system/apt-daily-upgrade.timer.d/50-ac-only.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-arm-bootnext.service` | File installed into the image at /etc/systemd/system/book3go-arm-bootnext.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-bdaddr.service` | File installed into the image at /etc/systemd/system/book3go-bdaddr.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-blind.service` | File installed into the image at /etc/systemd/system/book3go-blind.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-charge-limit@.service` | File installed into the image at /etc/systemd/system/book3go-charge-limit@.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-chgled.service` | File installed into the image at /etc/systemd/system/book3go-chgled.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-clock.service` | File installed into the image at /etc/systemd/system/book3go-clock.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-dp-audio-boot.service` | File installed into the image at /etc/systemd/system/book3go-dp-audio-boot.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-dp-linkcheck.service` | File installed into the image at /etc/systemd/system/book3go-dp-linkcheck.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-dp-recover.service` | File installed into the image at /etc/systemd/system/book3go-dp-recover.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-dp-recover.service.d/10-need-recover-now.conf` | File installed into the image at /etc/systemd/system/book3go-dp-recover.service.d/10-need-recover-now.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-efi-bootlog.service` | File installed into the image at /etc/systemd/system/book3go-efi-bootlog.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-efivars.service` | File installed into the image at /etc/systemd/system/book3go-efivars.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-entry-banner.service` | File installed into the image at /etc/systemd/system/book3go-entry-banner.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-greeter-monitors.service` | File installed into the image at /etc/systemd/system/book3go-greeter-monitors.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-kbd-retrigger.service` | File installed into the image at /etc/systemd/system/book3go-kbd-retrigger.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-mm-gate.service` | File installed into the image at /etc/systemd/system/book3go-mm-gate.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-modem.service` | File installed into the image at /etc/systemd/system/book3go-modem.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-modem.service.d/20-remember-state.conf` | File installed into the image at /etc/systemd/system/book3go-modem.service.d/20-remember-state.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-modem-airplane-off.service` | File installed into the image at /etc/systemd/system/book3go-modem-airplane-off.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-modem-airplane-on.service` | File installed into the image at /etc/systemd/system/book3go-modem-airplane-on.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-modem-guard.service` | File installed into the image at /etc/systemd/system/book3go-modem-guard.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-modem-guard.service.d/20-remember-state.conf` | File installed into the image at /etc/systemd/system/book3go-modem-guard.service.d/20-remember-state.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-monitors-sync@.service` | File installed into the image at /etc/systemd/system/book3go-monitors-sync@.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-noclkig-guard.service` | File installed into the image at /etc/systemd/system/book3go-noclkig-guard.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-office-dp.service` | File installed into the image at /etc/systemd/system/book3go-office-dp.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-office-dp.service.d/10-need-user-session.conf` | File installed into the image at /etc/systemd/system/book3go-office-dp.service.d/10-need-user-session.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-office-dp.service.d/20-off-by-default.conf` | File installed into the image at /etc/systemd/system/book3go-office-dp.service.d/20-off-by-default.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-postupdate-check.service` | File installed into the image at /etc/systemd/system/book3go-postupdate-check.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-power-modes.service` | File installed into the image at /etc/systemd/system/book3go-power-modes.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-protect-luns.service` | File installed into the image at /etc/systemd/system/book3go-protect-luns.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-rmtfs-ro.service` | File installed into the image at /etc/systemd/system/book3go-rmtfs-ro.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-rtc-lag.service` | File installed into the image at /etc/systemd/system/book3go-rtc-lag.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-rtc-lag-learn.service` | File installed into the image at /etc/systemd/system/book3go-rtc-lag-learn.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-rtc-lag-learn.timer` | File installed into the image at /etc/systemd/system/book3go-rtc-lag-learn.timer | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-s2-verify.service` | File installed into the image at /etc/systemd/system/book3go-s2-verify.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-src-test.service` | File installed into the image at /etc/systemd/system/book3go-src-test.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-wakeup-policy.service` | File installed into the image at /etc/systemd/system/book3go-wakeup-policy.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/book3go-zram.service` | File installed into the image at /etc/systemd/system/book3go-zram.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/ModemManager.service.d/book3go-gate.conf` | File installed into the image at /etc/systemd/system/ModemManager.service.d/book3go-gate.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/power-profiles-daemon.service.d/50-book3go-fake-driver.conf` | File installed into the image at /etc/systemd/system/power-profiles-daemon.service.d/50-book3go-fake-driver.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/system.slice.d/50-book3go-ui.conf` | File installed into the image at /etc/systemd/system/system.slice.d/50-book3go-ui.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/ufshcd-irq-affinity.service` | File installed into the image at /etc/systemd/system/ufshcd-irq-affinity.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/ufshcd-irq-affinity.timer` | File installed into the image at /etc/systemd/system/ufshcd-irq-affinity.timer | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/user.slice.d/50-book3go-ui.conf` | File installed into the image at /etc/systemd/system/user.slice.d/50-book3go-ui.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/user.slice.d/60-book3go-memlow.conf` | File installed into the image at /etc/systemd/system/user.slice.d/60-book3go-memlow.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/user-.slice.d/60-book3go-memlow.conf` | File installed into the image at /etc/systemd/system/user-.slice.d/60-book3go-memlow.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/user@.service.d/60-book3go-memlow.conf` | File installed into the image at /etc/systemd/system/user@.service.d/60-book3go-memlow.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/system/user@.service.d/70-book3go-oomd.conf` | File installed into the image at /etc/systemd/system/user@.service.d/70-book3go-oomd.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/user/background.slice.d/50-book3go-ui.conf` | File installed into the image at /etc/systemd/user/background.slice.d/50-book3go-ui.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/user/book3go-dp-maxrate.service` | File installed into the image at /etc/systemd/user/book3go-dp-maxrate.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/user/book3go-monitors-sync.path` | File installed into the image at /etc/systemd/user/book3go-monitors-sync.path | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/user/book3go-monitors-sync.service` | File installed into the image at /etc/systemd/user/book3go-monitors-sync.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/user/book3go-uclamp.service` | File installed into the image at /etc/systemd/user/book3go-uclamp.service | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/user/org.gnome.Shell@.service.d/b3g-scroll.conf` | File installed into the image at /etc/systemd/user/org.gnome.Shell@.service.d/b3g-scroll.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/user/session.slice.d/50-book3go-ui.conf` | File installed into the image at /etc/systemd/user/session.slice.d/50-book3go-ui.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/user/session.slice.d/60-book3go-memlow.conf` | File installed into the image at /etc/systemd/user/session.slice.d/60-book3go-memlow.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/systemd/user/wireplumber.service.d/book3go-wait-audio.conf` | File installed into the image at /etc/systemd/user/wireplumber.service.d/book3go-wait-audio.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/tmpfiles.d/book3go-mm.conf` | File installed into the image at /etc/tmpfiles.d/book3go-mm.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/udev/hwdb.d/61-book3go-keyboard.hwdb` | File installed into the image at /etc/udev/hwdb.d/61-book3go-keyboard.hwdb | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/udev/rules.d/59-book3go-serial-lun.rules` | File installed into the image at /etc/udev/rules.d/59-book3go-serial-lun.rules | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/udev/rules.d/61-book3go-fastrpc.rules` | File installed into the image at /etc/udev/rules.d/61-book3go-fastrpc.rules | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/udev/rules.d/61-book3go-keyboard.rules` | File installed into the image at /etc/udev/rules.d/61-book3go-keyboard.rules | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/udev/rules.d/61-book3go-protect-luns.rules` | File installed into the image at /etc/udev/rules.d/61-book3go-protect-luns.rules | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/udev/rules.d/62-book3go-backlight.rules` | File installed into the image at /etc/udev/rules.d/62-book3go-backlight.rules | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/udev/rules.d/63-book3go-touchpad.rules` | File installed into the image at /etc/udev/rules.d/63-book3go-touchpad.rules | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/udev/rules.d/70-book3go-v4l2.rules` | File installed into the image at /etc/udev/rules.d/70-book3go-v4l2.rules | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/udev/rules.d/71-book3go-usb-hub-awake.rules` | File installed into the image at /etc/udev/rules.d/71-book3go-usb-hub-awake.rules | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/udev/rules.d/90-book3go-dp-audio.rules` | File installed into the image at /etc/udev/rules.d/90-book3go-dp-audio.rules | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/udev/rules.d/99-book3go-dp-linkcheck.rules` | File installed into the image at /etc/udev/rules.d/99-book3go-dp-linkcheck.rules | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/udev/rules.d/99-book3go-office-dp.rules` | File installed into the image at /etc/udev/rules.d/99-book3go-office-dp.rules | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/udev/rules.d/99-book3go-src-test.rules` | File installed into the image at /etc/udev/rules.d/99-book3go-src-test.rules | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/wireplumber/wireplumber.conf.d/52-book3go-follow-default.conf` | File installed into the image at /etc/wireplumber/wireplumber.conf.d/52-book3go-follow-default.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/wireplumber/wireplumber.conf.d/53-book3go-bt-autoswitch.conf` | File installed into the image at /etc/wireplumber/wireplumber.conf.d/53-book3go-bt-autoswitch.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/wireplumber/wireplumber.conf.d/54-book3go-bt-codec-hold.conf` | File installed into the image at /etc/wireplumber/wireplumber.conf.d/54-book3go-bt-codec-hold.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/etc/X11/xorg.conf.d/40-book3go-touchpad.conf` | File installed into the image at /etc/X11/xorg.conf.d/40-book3go-touchpad.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/lib/systemd/system-sleep/book3go-efs` | File installed into the image at /usr/lib/systemd/system-sleep/book3go-efs | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/lib/systemd/system-sleep/book3go-iris-rebind` | File installed into the image at /usr/lib/systemd/system-sleep/book3go-iris-rebind | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/bin/book3go-mobile-network` | File installed into the image at /usr/local/bin/book3go-mobile-network | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/bin/book3go-qnn-env` | File installed into the image at /usr/local/bin/book3go-qnn-env | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/bin/book3go-touchpad-toggle` | File installed into the image at /usr/local/bin/book3go-touchpad-toggle | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/lib/book3go/b3g-scroll.c` | File installed into the image at /usr/local/lib/book3go/b3g-scroll.c | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/lib/book3go/wait-audio-card.sh` | File installed into the image at /usr/local/lib/book3go/wait-audio-card.sh | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/libexec/book3go-dp-maxrate` | File installed into the image at /usr/local/libexec/book3go-dp-maxrate | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/libexec/book3go-modem-state` | File installed into the image at /usr/local/libexec/book3go-modem-state | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/libexec/book3go-monitors-sync` | File installed into the image at /usr/local/libexec/book3go-monitors-sync | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/libexec/book3go-power-modes` | File installed into the image at /usr/local/libexec/book3go-power-modes | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/sbin/book3go-arm-bootnext` | File installed into the image at /usr/local/sbin/book3go-arm-bootnext | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/sbin/book3go-bdaddr` | File installed into the image at /usr/local/sbin/book3go-bdaddr | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/sbin/book3go-charge-limit` | File installed into the image at /usr/local/sbin/book3go-charge-limit | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/sbin/book3go-dp-audio-eval` | File installed into the image at /usr/local/sbin/book3go-dp-audio-eval | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/sbin/book3go-dp-audio-refresh` | File installed into the image at /usr/local/sbin/book3go-dp-audio-refresh | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/sbin/book3go-dp-linkcheck` | File installed into the image at /usr/local/sbin/book3go-dp-linkcheck | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/sbin/book3go-dp-recover` | File installed into the image at /usr/local/sbin/book3go-dp-recover | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/sbin/book3go-efi-bootlog` | File installed into the image at /usr/local/sbin/book3go-efi-bootlog | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/sbin/book3go-efivars` | File installed into the image at /usr/local/sbin/book3go-efivars | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/sbin/book3go-entry-banner` | File installed into the image at /usr/local/sbin/book3go-entry-banner | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/sbin/book3go-gpu-gov` | File installed into the image at /usr/local/sbin/book3go-gpu-gov | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/sbin/book3go-greeter-monitors` | File installed into the image at /usr/local/sbin/book3go-greeter-monitors | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/sbin/book3go-iris-pm` | File installed into the image at /usr/local/sbin/book3go-iris-pm | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/sbin/book3go-kbd-retrigger` | File installed into the image at /usr/local/sbin/book3go-kbd-retrigger | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/sbin/book3go-modem` | File installed into the image at /usr/local/sbin/book3go-modem | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/sbin/book3go-office-dp-test` | File installed into the image at /usr/local/sbin/book3go-office-dp-test | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/sbin/book3go-postupdate-check` | File installed into the image at /usr/local/sbin/book3go-postupdate-check | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/sbin/book3go-protect-luns` | File installed into the image at /usr/local/sbin/book3go-protect-luns | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/sbin/book3go-rtc-lag` | File installed into the image at /usr/local/sbin/book3go-rtc-lag | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/sbin/book3go-rtc-wake` | File installed into the image at /usr/local/sbin/book3go-rtc-wake | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/sbin/book3go-s2-verify` | File installed into the image at /usr/local/sbin/book3go-s2-verify | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/sbin/book3go-serial-lun` | File installed into the image at /usr/local/sbin/book3go-serial-lun | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/sbin/book3go-setaddr.py` | File installed into the image at /usr/local/sbin/book3go-setaddr.py | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/sbin/book3go-src-test` | File installed into the image at /usr/local/sbin/book3go-src-test | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/sbin/book3go-suspend` | File installed into the image at /usr/local/sbin/book3go-suspend | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/sbin/book3go-uclamp-session` | File installed into the image at /usr/local/sbin/book3go-uclamp-session | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/sbin/book3go-venus-vaapi-rebuild` | File installed into the image at /usr/local/sbin/book3go-venus-vaapi-rebuild | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/sbin/book3go-wakeup-policy` | File installed into the image at /usr/local/sbin/book3go-wakeup-policy | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/sbin/book3go-zram` | File installed into the image at /usr/local/sbin/book3go-zram | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/sbin/ufshcd-irq-affinity` | File installed into the image at /usr/local/sbin/ufshcd-irq-affinity | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/share/book3go/diversions.list` | File installed into the image at /usr/local/share/book3go/diversions.list | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/src/venus-vaapi-patches/0001-decode-pump-thread-and-startup-sync-no-green-frames.patch` | File installed into the image at /usr/local/src/venus-vaapi-patches/0001-decode-pump-thread-and-startup-sync-no-green-frames.patch | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/src/venus-vaapi-patches/0002-raise-surface-limit-to-256.patch` | File installed into the image at /usr/local/src/venus-vaapi-patches/0002-raise-surface-limit-to-256.patch | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/src/venus-vaapi-patches/0003-capture-from-cached-dma-heap.patch` | File installed into the image at /usr/local/src/venus-vaapi-patches/0003-capture-from-cached-dma-heap.patch | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/local/src/venus-vaapi-patches/0004-cap-decode-size-1920.patch` | File installed into the image at /usr/local/src/venus-vaapi-patches/0004-cap-decode-size-1920.patch | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/share/alsa/ucm2/conf.d/qcs6490/SAMSUNGELECTRONICSCO.LTD.-GalaxyBook3Go5G-1.0-NT345XPA_K14AS.conf` | File installed into the image at /usr/share/alsa/ucm2/conf.d/qcs6490/SAMSUNGELECTRONICSCO.LTD.-GalaxyBook3Go5G-1.0-NT345XPA_K14AS.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/share/alsa/ucm2/Samsung/GalaxyBook3Go/HeadphoneTune.conf` | File installed into the image at /usr/share/alsa/ucm2/Samsung/GalaxyBook3Go/HeadphoneTune.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/share/alsa/ucm2/Samsung/GalaxyBook3Go/HiFi.conf` | File installed into the image at /usr/share/alsa/ucm2/Samsung/GalaxyBook3Go/HiFi.conf | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/share/applications/io.book3go.MobileNetwork.desktop` | File installed into the image at /usr/share/applications/io.book3go.MobileNetwork.desktop | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/share/gnome-shell/extensions/book3go-bl-fade@book3go/extension.js` | File installed into the image at /usr/share/gnome-shell/extensions/book3go-bl-fade@book3go/extension.js | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/share/gnome-shell/extensions/book3go-bl-fade@book3go/metadata.json` | File installed into the image at /usr/share/gnome-shell/extensions/book3go-bl-fade@book3go/metadata.json | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/share/gnome-shell/extensions/book3go-charge@book3go/extension.js` | File installed into the image at /usr/share/gnome-shell/extensions/book3go-charge@book3go/extension.js | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/share/gnome-shell/extensions/book3go-charge@book3go/metadata.json` | File installed into the image at /usr/share/gnome-shell/extensions/book3go-charge@book3go/metadata.json | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/share/gnome-shell/extensions/book3go-modem@book3go/extension.js` | File installed into the image at /usr/share/gnome-shell/extensions/book3go-modem@book3go/extension.js | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/share/gnome-shell/extensions/book3go-modem@book3go/metadata.json` | File installed into the image at /usr/share/gnome-shell/extensions/book3go-modem@book3go/metadata.json | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/share/wireplumber/scripts/book3go-bt-autoswitch.lua` | File installed into the image at /usr/share/wireplumber/scripts/book3go-bt-autoswitch.lua | Read from the r144 install tree (text files only) |
| `rootfs-overlay/usr/share/wireplumber/scripts/book3go-bt-codec-hold.lua` | File installed into the image at /usr/share/wireplumber/scripts/book3go-bt-codec-hold.lua | Read from the r144 install tree (text files only) |
| `scripts/build-dtbs.sh` | Generalized build step (sources config.env) | Written for this publication; kernel/DTB/driver steps verified |
| `scripts/build-kernel.sh` | Generalized build step (sources config.env) | Written for this publication; kernel/DTB/driver steps verified |
| `scripts/build-modules.sh` | Generalized build step (sources config.env) | Written for this publication; kernel/DTB/driver steps verified |
| `scripts/common.sh` | Generalized build step (sources config.env) | Written for this publication; kernel/DTB/driver steps verified |
| `scripts/fetch-kernel.sh` | Generalized build step (sources config.env) | Written for this publication; kernel/DTB/driver steps verified |
| `scripts/gen-signing-key.sh` | Generalized build step (sources config.env) | Written for this publication; kernel/DTB/driver steps verified |
| `scripts/legacy/bdwlan_map.py` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/book3go-setaddr.py` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/build_deb_icecc.sh` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/build_fw_pkg3.sh` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/build_install_source.sh` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/build_kernel_icecc.sh` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/build_rootfs_2604.sh` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/build_rootfs_2604_stage2.sh` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/build_rootfs_2604_stage3.sh` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/build_usb_img.sh` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/fix_bdf_255.sh` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/fix_fw_links.sh` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/fix_rootfs.sh` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/fix_rootfs_r111.sh` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/fix_rootfs_r112.sh` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/fix_rootfs_r113.sh` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/fix_rootfs_r113_storage.sh` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/fix_rootfs_r114.sh` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/fix_rootfs_r117_gui.sh` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/install_cloudinit.sh` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/patch_curtin_disk_guard.py` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/patch_curtin_efs_guard.py` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/patch_curtin_efs_guard_r117.py` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/patch_subiquity.py` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/patch_subiquity.sh` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/patch_subiquity_nl80211.py` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/patch_subiquity_storage_r113.py` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/patch_subiquity_storage_r117.py` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/r141_dtb.sh` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/r141_rebuild_image.sh` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/r143_build.sh` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/r143_step.sh` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/r144_build.sh` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/r144_gate.sh` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/r154_kbuild.sh` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/rebuild_image.sh` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/rounds/r111-late.sh` | Per-round delta of the original image pipeline | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/rounds/r126_finalize.sh` | Per-round delta of the original image pipeline | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/rounds/r126_secupd.sh` | Per-round delta of the original image pipeline | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/rounds/r127_finalize.sh` | Per-round delta of the original image pipeline | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/rounds/r127_kinteg.sh` | Per-round delta of the original image pipeline | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/rounds/r128_finalize.sh` | Per-round delta of the original image pipeline | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/rounds/r129_finalize.sh` | Per-round delta of the original image pipeline | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/rounds/r129_finalize2.sh` | Per-round delta of the original image pipeline | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/rounds/r130_finalize.sh` | Per-round delta of the original image pipeline | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/rounds/r131_finalize.sh` | Per-round delta of the original image pipeline | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/rounds/r131_kinteg.sh` | Per-round delta of the original image pipeline | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/rounds/r132_finalize.sh` | Per-round delta of the original image pipeline | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/rounds/r133_finalize.sh` | Per-round delta of the original image pipeline | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/rounds/r133_kinteg.sh` | Per-round delta of the original image pipeline | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/rounds/r134_finalize.sh` | Per-round delta of the original image pipeline | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/rounds/r135_finalize.sh` | Per-round delta of the original image pipeline | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/rounds/r136_finalize.sh` | Per-round delta of the original image pipeline | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/rounds/r137_finalize.sh` | Per-round delta of the original image pipeline | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/rounds/r138_finalize.sh` | Per-round delta of the original image pipeline | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/rounds/r139_finalize.sh` | Per-round delta of the original image pipeline | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/rounds/r140_finalize.sh` | Per-round delta of the original image pipeline | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/rounds/r141_finalize.sh` | Per-round delta of the original image pipeline | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/rounds/r141_kinteg.sh` | Per-round delta of the original image pipeline | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/rounds/r142_finalize.sh` | Per-round delta of the original image pipeline | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/sign_modules.sh` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/step7.sh` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `scripts/legacy/verify.sh` | Original image pipeline step | Original project; hosts/IPs/user names replaced |
| `third-party/deb-url-lists/r111-debs-urls.txt` | URL + sha256 of extra .deb packages (packages not included) | Original project installed-overlay |
| `third-party/deb-url-lists/r111-tools-urls.txt` | URL + sha256 of extra .deb packages (packages not included) | Original project installed-overlay |
| `third-party/deb-url-lists/r115-debs-urls.txt` | URL + sha256 of extra .deb packages (packages not included) | Original project installed-overlay |
| `third-party/deb-url-lists/r116-debs-urls.txt` | URL + sha256 of extra .deb packages (packages not included) | Original project installed-overlay |
| `third-party/deb-url-lists/r119-debs-urls.txt` | URL + sha256 of extra .deb packages (packages not included) | Original project installed-overlay |
| `third-party/deb-url-lists/r124-debs-urls.txt` | URL + sha256 of extra .deb packages (packages not included) | Original project installed-overlay |
| `third-party/deb-url-lists/r129-debs-urls.txt` | URL + sha256 of extra .deb packages (packages not included) | Original project installed-overlay |
| `third-party/deb-url-lists/r132-debs-urls.txt` | URL + sha256 of extra .deb packages (packages not included) | Original project installed-overlay |
| `third-party/deb-url-lists/r137-debs-urls.txt` | URL + sha256 of extra .deb packages (packages not included) | Original project installed-overlay |
| `third-party/deb-url-lists/r141-debs-urls.txt` | URL + sha256 of extra .deb packages (packages not included) | Original project installed-overlay |

## Excluded (and blocked in `.gitignore`)

| Category | Examples | Why |
|---|---|---|
| Secrets and keys | `secrets/`, module-signing key (`*.pem`, `*.x509`), SSH keys, credential helper scripts, `TOOLS.md` | Private; generate your own signing key (`scripts/gen-signing-key.sh`) |
| Windows OEM key material | `acpi-MSDM.bin`, `bt-25-dpp-struct.txt` (excluded by name, never opened) | Contain the Windows product key |
| Network credentials | Wi-Fi files, NetworkManager connections (incl. carrier APN profiles), WireGuard/VPN configs | Personal / secret |
| Proprietary firmware and libraries | `modem-fw/`, `firmware-extra/`, `*.mbn`, `*.mdt`, `*.b0x`, `*.jsn`, board files, DSP/NPU/SSC libraries, venus VA driver `.so` | Samsung/Qualcomm property, not redistributable; see FIRMWARE.md |
| Third-party packages | `extra-debs/` | Listed by URL + sha256 in `third-party/deb-url-lists/` |
| Built binaries | `kernel-builds/`, `kernel-modules/` (`*.ko`, `Image`, debs), DTBs, topology `.bin` | Rebuild from source |
| Disk images and archives | `*.img`, `*.ext4`, `*.iso`, `*.tar.*` | Size; contain firmware |
| Raw logs | `evidence/`, results, captures | May contain IMEI, serials, MAC addresses, personal paths |
| Monitor-specific patches | msm 0040/0041 (extra modes matched to one monitor's EDID incl. its serial) | Personal hardware; useless elsewhere |
| SSC / NPU work | PipeWire SSC codec patch, NPU/QNN setup | Depends on proprietary libraries |
| Working records | `README.md` round log, `CHANGES.md`, plans, handoff notes, local tool/agent working files and `AGENTS.md` | Personal working notes with addresses and names; the curated docs above replace them |
| Development patch history | numbered patches 0001-0047 incl. debug/test-only ones | Replaced by the net series in `kernel/patches/` |
