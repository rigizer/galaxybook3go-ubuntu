# Ubuntu 26.04 on the Samsung Galaxy Book3 Go 5G (Snapdragon 7c+ Gen 3 / SC7280)

This repository holds what is needed to rebuild a bootable Ubuntu 26.04 (resolute) ARM64 live/installer USB image
for the **Samsung Galaxy Book3 Go 5G (NT345XPA, board "Hermes2")**, a Windows-on-ARM laptop: the kernel patch series
against Linux 7.3.8 (stable), the kernel config, the device tree, four out-of-tree drivers, the rootfs configuration
overlay and the build scripts.

It does **not** contain any firmware, Windows files, keys or disk images. You extract the firmware from **your own**
laptop's Windows installation (see [FIRMWARE.md](FIRMWARE.md)) and generate your own module-signing key.

> **Disclaimer.** This is an unofficial hobby port, not affiliated with or endorsed by Samsung, Qualcomm or Canonical.
> It runs a patched kernel on hardware that was never documented for Linux. Installing it repartitions the internal
> UFS disk. The modem's EFS partitions (modemst1/modemst2/fsg/fsc) hold the device's IMEI and RF calibration; if they
> are overwritten they cannot be restored. The image keeps them read-only and the installer refuses to touch them, but
> you use all of this at your own risk. Back up your Windows recovery image first.

## Hardware

| Block | Part | Linux driver |
|---|---|---|
| SoC | Qualcomm SC7280 (QCM6490 family), 8 cores, Adreno 643L | `kodiak.dtsi` + this DTS |
| Panel | BOE 0x0868, 1920x1080 eDP, 6 bpc | `panel-edp` (+ patch 0002) |
| GPU | Adreno 643L (a660 family) | `msm` + freedreno / turnip (Vulkan) |
| Video | Venus | `venus` (the newer `iris` driver is disabled: it hangs on this firmware) |
| Audio | LPASS AudioReach, WCD938x, VA DMIC, MI2S speaker amp | `q6apm`/`sc8280xp` (+ patch 0005), topology in `audio/topology/` |
| USB-C | 2x Samsung S2MM006 PD controllers, PS8743B mux, BQ25710 charger, SBS gauge | `drivers/s2mm006` (new), `sbs-battery`, `gpio-charger` |
| Wi-Fi / BT | WCN6750 | `ath11k`, `hci_uart_qca` |
| Modem | SC7280 MPSS (LTE / 5G NR) | `qcom_q6v5_pas`, rmtfs read-only |
| Keyboard extras | Samsung vendor HID report | `drivers/hid-book3go-kbd` (new) |
| EC functions | Samsung emulated EC (Fn hotkeys, charge limit) | `drivers/book3go-ec2` (new) |
| Grip / SAR sensor | Abov A96T396 | `drivers/book3go-a96t396` (new, partial) |

## Status (image r144, kernel 7.3.0-dirty-r154)

The table below describes the shipped r144 image. Since v1.1.0 the sources build kernel `7.3.8-dirty-r154` (Linux
7.3.8 stable plus security backports, see [CHANGELOG.md](CHANGELOG.md)). No image has been built or booted with it yet.

What works:

| Area | State |
|---|---|
| Boot | GRUB on the USB stick and on the installed system; default entry `book3go-chgled` (DTB `sc7280-samsung-galaxybook3go-chgled.dtb`), fallbacks `-chgled-nodp`, `-typec`, `-full`, `-modem` |
| Installer | Graphical desktop installer (default) and the text installer; both read the same autoinstall and guard the EFS partitions |
| Display | Internal eDP panel; GPU (GL 4.6 via freedreno, Vulkan via turnip), GPU 315-550 MHz |
| External display | Right USB-C port, DP alt mode (docks with HDMI work). **The DP link is 2 lanes** (HBR2, 24 bpp minimum), so the bandwidth limit is a ~360 MHz pixel clock: up to **2560x1600 @ 80 Hz** or 1920x1080 @ 144 Hz. 4-lane DP does not train yet |
| USB-C | Charging on both ports, USB 3 (5 Gbps), dock Ethernet, hot-replug |
| Audio | Both speakers, one internal microphone (the board wires one), DP/HDMI audio (safe to unplug during playback), Bluetooth audio with automatic switching |
| Video decode | Hardware H.264 via venus (mpv `hwdec=v4l2m2m-copy`, up to 1080p) |
| Input | Built-in keyboard and touchpad, all Fn keys, Fn lock, Korean/English key |
| Power | Lid-close s2idle, power-button and RTC wake, charge LED (red charging / green full), power-profile modes, zram swap |
| Modem | Boots, registers LTE / 5G NR bands; EFS is mounted read-only and checksummed every 2 minutes |
| Wireless | Wi-Fi, Bluetooth (address read from Windows-side file at runtime, nothing per-unit is baked in) |
| Security | Signed modules, lockdown=integrity, AppArmor enforcing |

Not working or incomplete:

- 4-lane DisplayPort (training fails; see `docs/notes/dp-4lane-rootcause.md`).
- The three-microphone array as on Windows (Linux sees one physical microphone), headset microphone, analog mic.
- Hibernate (blocked by lockdown, swap smaller than RAM).
- Grip/SAR sensor: only one of three channels answers.
- Fingerprint reader: none on this model.
- NPU/DSP compute offload and the Samsung Scalable Codec for Bluetooth: they need proprietary libraries that are
  **not** part of this repository and must not be redistributed.
- Mobile data has only been exercised lightly; treat it as experimental.

The full per-item history (Korean) is in `docs/INSTALLED-TO-IMAGE.md` and `docs/PORTING-GUIDE.md`.

## Repository layout

| Path | What |
|---|---|
| `kernel/patches/` + `series` | 14 patches against Linux 7.3.8 (vanilla v7.3 + patch-7.3.8), in order: the 12 r154 patches (refreshed) and 2 security backports |
| `kernel/config-7.3.0-r154` | The kernel `.config` of the shipped kernel |
| `kernel/config-7.3.8-r154` | The same config resolved on 7.3.8; what `scripts/build-kernel.sh` builds |
| `dts/` | Device tree sources of the GRUB boot entries (default: `sc7280-samsung-galaxybook3go-chgled.dts`) |
| `drivers/` | Out-of-tree drivers: `s2mm006` (v3.12), `hid-book3go-kbd`, `book3go-ec2`, `book3go-a96t396` |
| `audio/topology/` | AudioReach topology sources (m4) for the speaker + DMIC graph |
| `rootfs-overlay/` | Configuration that ends up in the installed system: systemd units, udev rules, dconf, UCM, WirePlumber, helper scripts |
| `image/` | `autoinstall.yaml`, GRUB config and the `/etc/grub.d` generators |
| `scripts/` | Generalized build scripts (`config.env`); `scripts/legacy/` holds the original pipeline scripts, see below |
| `docker/` | Dockerfile, compose file and entrypoint for the build container |
| `third-party/deb-url-lists/` | URLs + sha256 of the extra .deb packages the image carries (packages themselves not included) |
| `firmware-checklist.md5` | md5 of every firmware file the image carries (no files) |
| `docs/` | Porting guide, installed-to-image table, Windows driver catalog, selected technical notes (mostly Korean) |

See [BUILDING.md](BUILDING.md), [FIRMWARE.md](FIRMWARE.md), [MANIFEST.md](MANIFEST.md) and
[LICENSE-NOTES.md](LICENSE-NOTES.md).

## About `scripts/legacy/`

The real image was produced incrementally over ~144 build rounds: a debootstrap base, then `fix_rootfs.sh`, then one
delta script per round (`rounds/`), then `r141_rebuild_image.sh` / `r144_build.sh`. Those scripts are published as they
were (with personal hosts and addresses replaced by variables) because they are the only complete record of what is in
the image. They assume the original container layout (`/root/port`, `/root/rootfs26`, `/root/install-rootfs26`) and
have **not** been re-run from scratch outside the original environment. The kernel, DTB and driver steps in
`scripts/*.sh` have been verified against the shipped artifacts (see BUILDING.md).
