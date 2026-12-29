# Ubuntu 26.04 on the Samsung Galaxy Book3 Go 5G (Snapdragon 7c+ Gen 3 / SC7280)

This repository holds what is needed to rebuild a bootable Ubuntu 26.04 (resolute) ARM64 live/installer USB image
for the **Samsung Galaxy Book3 Go 5G (NT345XPA, board "Hermes2")**, a Windows-on-ARM laptop: the kernel patch series
against Linux 7.3.8 (stable), the kernel config, the device tree, four out-of-tree drivers, the rootfs configuration
overlay and the build scripts.

It does **not** contain any firmware, Windows files or keys. Firmware-free disk images are attached to the GitHub
Releases (see "Download and install" below). You extract the firmware from **your own**
laptop's Windows installation (see [FIRMWARE.md](FIRMWARE.md)) and generate your own module-signing key.

> **Disclaimer.** This is an unofficial hobby port, not affiliated with or endorsed by Samsung, Qualcomm or Canonical.
> It runs a patched kernel on hardware that was never documented for Linux. Installing it repartitions the internal
> UFS disk. The modem's EFS partitions (modemst1/modemst2/fsg/fsc) hold the device's IMEI and RF calibration; if they
> are overwritten they cannot be restored. The image keeps them read-only and the installer refuses to touch them, but
> you use all of this at your own risk. Back up your Windows recovery image first.

## Download and install (firmware-free release image)

Each GitHub Release built from a `v*` tag carries a ready-to-boot disk image made by
`.github/workflows/build-image.yml`. It contains **no** vendor firmware; you add your laptop's own afterwards.

1. Download every `galaxybook3go-ubuntu-26.04-arm64-<version>.img.xz*` asset and `SHA256SUMS` from the release.
   Large images are split into `.img.xz.part00`, `.part01`, ... (GitHub's 2 GiB asset limit). Join and check them:
   ```sh
   cat galaxybook3go-ubuntu-26.04-arm64-<version>.img.xz.part* > galaxybook3go-ubuntu-26.04-arm64-<version>.img.xz
   sha256sum -c --ignore-missing SHA256SUMS
   ```
   (Windows: `copy /b name.img.xz.part00 + name.img.xz.part01 name.img.xz`, then `certutil -hashfile name.img.xz SHA256`.)
2. Write it to a USB stick (8 GB or larger):
   - Windows: **Rufus**, select the `.img.xz` (or the decompressed `.img`), "DD image" mode if asked.
   - Linux: `xzcat <name>.img.xz | sudo dd of=/dev/sdX bs=4M conv=fsync status=progress` (check `/dev/sdX` with `lsblk`).
3. Disable Secure Boot in the laptop's firmware setup, then boot the stick from the boot menu. The system runs from
   the stick and grows its root partition to the stick's size on the first boot. Log in as `ubuntu` / `ubuntu`; you
   must choose a new password right away.
4. Install the firmware from your own Windows partition (sound, Wi-Fi, GPU acceleration, video decoding and the modem
   need it; keyboard, touchpad, display, USB and charging work without it):
   ```sh
   sudo mkdir -p /mnt/windows && sudo mount -o ro /dev/<windows-partition> /mnt/windows
   sudo book3go-install-firmware /mnt/windows && sudo reboot
   ```
   Until then use a USB Ethernet adapter or phone tethering for the network. Sound starts only after this step: the image
   has the audio topology and the desktop audio setup, but the audio DSP needs its Samsung-signed firmware. Sound works
   on the laptop with the same files; it has not been tried on hardware with this image yet. Details:
   [FIRMWARE.md](FIRMWARE.md).

The release image is a preinstalled system on the USB stick, not the installer image described in BUILDING.md
sections 1-7. How it is built and checked (and how to build it yourself): BUILDING.md section 8.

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
7.3.8 stable plus security backports, see [CHANGELOG.md](CHANGELOG.md)), and so does the firmware-free release image.
That kernel has not been booted on the laptop yet.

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
| `image/` | `autoinstall.yaml`, GRUB config and the `/etc/grub.d` generators; `image/ci/`: package lists, firmware allow list and overlay of the firmware-free release image |
| `.github/workflows/` | `build-image.yml` (release image on arm64 runners), `ci.yml` (pull request checks) |
| `scripts/` | Generalized build scripts (`config.env`); `scripts/legacy/` holds the original pipeline scripts, see below |
| `docker/` | Dockerfile, compose file and entrypoint for the build container |
| `third-party/deb-url-lists/` | URLs + sha256 of the extra .deb packages the image carries (packages themselves not included) |
| `firmware-checklist.md5` | md5 of every firmware file the image carries (no files) |
| `docs/` | Porting guide, installed-to-image table, Windows driver catalog, selected technical notes (mostly Korean) |

See [BUILDING.md](BUILDING.md), [FIRMWARE.md](FIRMWARE.md), [MANIFEST.md](MANIFEST.md) and
[LICENSE-NOTES.md](LICENSE-NOTES.md). `apt upgrade` does not update the kernel or GRUB: see [SECURITY.md](SECURITY.md).

## About `scripts/legacy/`

The real image was produced incrementally over ~144 build rounds: a debootstrap base, then `fix_rootfs.sh`, then one
delta script per round (`rounds/`), then `r141_rebuild_image.sh` / `r144_build.sh`. Those scripts are published as they
were (with personal hosts and addresses replaced by variables) because they are the only complete record of what is in
the image. They assume the original container layout (`/root/port`, `/root/rootfs26`, `/root/install-rootfs26`) and
have **not** been re-run from scratch outside the original environment. The kernel, DTB and driver steps in
`scripts/*.sh` have been verified against the shipped artifacts (see BUILDING.md).

> **Record only, not for distribution.** The live image these scripts build has a fixed password (`ubuntu`), SSH with
> password login and `sudo` without a password. Do not use them to build an image for other people.
