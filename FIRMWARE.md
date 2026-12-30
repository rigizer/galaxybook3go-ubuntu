# Firmware

No firmware is distributed in this repository. The Qualcomm subsystem images on this laptop are **signed for
Samsung's key** and are only accepted by this model, so the generic `linux-firmware` files for qcm6490 boards do not
boot the modem, ADSP, CDSP or WPSS. You copy them from **your own** Galaxy Book3 Go: its Windows installation, or the
Samsung recovery image for this model. Do not publish the files you extract.

All Samsung-signed files come from the Windows driver store:

```
C:\Windows\System32\DriverStore\FileRepository\<inf-name>.inf_arm64_<hash>\
```

The `<hash>` part differs between driver versions; the INF name is what matters. From an elevated PowerShell you can
also export every installed driver package to one folder and copy that over: `Export-WindowsDriver -Online -Destination D:\drivers`
(or `pnputil /export-driver * D:\drivers`). Copy the result to `$FIRMWARE_DIR` (see `config.env.example`).
There are no third-party extraction tools in this repository; the helper scripts below only rearrange files you
already have.

## Checklist

Target paths are inside the root filesystem. md5 values are those of the files the author's image shipped; a
different Windows driver version gives different files and md5s, which may still work.

### Subsystem images (package `linux-firmware-galaxybook3go`, see `scripts/legacy/build_fw_pkg3.sh`)

| Target | Source INF (driver store folder) | md5 |
|---|---|---|
| `/lib/firmware/qcom/sc7280/samsung/galaxybook3go/qcmpss7280.mbn` (modem) | `qcsubsys_ext_mpss7280` | f0440ec9647b1ac35de2f25f71b17505 |
| `/lib/firmware/qcom/sc7280/samsung/galaxybook3go/qcmpss7280_gps.mbn` | `qcsubsys_ext_mpss7280` | 67ff5df1b66eec9694144197d23fa94a |
| `/lib/firmware/qcom/sc7280/samsung/galaxybook3go/qcadsp7280.mbn` (audio DSP) | `qcsubsys_ext_adsp7280` | 5723bcd60ce1d32fc2ed1428d9d8d5b6 |
| `/lib/firmware/qcom/sc7280/samsung/galaxybook3go/qccdsp7280.mbn` (compute DSP) | `qcsubsys_ext_cdsp7280` | 4ba3b8341ee600382609db73baf1f9c2 |
| `/lib/firmware/qcom/sc7280/samsung/galaxybook3go/wpss.mbn` (Wi-Fi subsystem) | `qcwlan7280` | 014bfb87544534aaa600a607c75ae71a |
| `/lib/firmware/qcom/sc7280/samsung/galaxybook3go/qcdxkmsuc7280.mbn` (GPU zap shader) | `qcdx7280` | ddf92231db23a62ac127a0f39c3ebfd8 |
| `/lib/firmware/qcom/sc7280/samsung/galaxybook3go/qcvss7280.mbn` (venus video) | `qcdx7280` | 110c1cac91a2d8d0ba04316fc7808067 |
| `/lib/firmware/qcom/sc7280/samsung/galaxybook3go/ipa_fws.elf` | `qcipa7280` | d4bf4ad50c8f9477dbed429f8e5c987d |
| `/lib/firmware/modemr.jsn` | `qcsubsys_ext_mpss7280` | 867273fae3c7b960d2ace2674e41c2f2 |
| `/lib/firmware/adspr.jsn`, `/lib/firmware/adspua.jsn` | `qcsubsys_ext_adsp7280` | 5efc4079fd1d412f378d8db4bfc51aef, dee3661566a85071563cf78dd9e3a31c |
| `/lib/firmware/cdspr.jsn` | `qcsubsys_ext_cdsp7280` | cc1918846e0ee8a8e40e7167d46f4bba |
| `/lib/firmware/wpssr.jsn` | `qcwlan_ext_wpss7280` | ee504cc98bb98c8862f28a34fded0c75 |
| `/lib/firmware/qca/msnv11.b01`, `.b09`, `.b0a` (Bluetooth NVM) | `qcbtfmuart_hsp7280` | 9608a0fde7052172c91d6ea767f43809, 5c400e015dd0425772dc77cef19d0379, e98d730969d67fe8ee112d3826989f34 |
| `/lib/firmware/ath11k/WCN6750/hw1.0/board-2.bin` | assembled from `bdwlan.e01`...`.e0a` / `bdwlan.elf` in `qcwlan7280` with `scripts/legacy/bdwlan_map.py` + `fix_bdf_255.sh` (qmi-board-id 255) | 415aa7badddc63a3e7b54008eb328767 |

### Modem RF configuration (needed for the modem to find LTE/5G bands)

The modem asks for these over TFTP (`tqftpserv`). They are in the driver package
`mcfg_subsys_ext7280.inf_arm64_<hash>`. The driver store has no `modem_pr` folder: the 151 files lie flat in the package's
`MCFG\` folder with a number appended (`544_3_0.mbn.151`, `mcfg_sw.mbn.4`), and the package's INF pairs each name (Local)
with the path the modem asks for (Remote). `book3go-install-firmware` puts them back in place by md5, or by the INF for a
driver version that is not in the checklist. A folder that already has the `modem_pr\` tree works too.

| Target | Count | Example md5 |
|---|---|---|
| `/lib/firmware/qcom/sc7280/samsung/galaxybook3go/modem_pr/so/544_{0,1,2,3}_0.mbn` | 4 | 544_3_0.mbn cc17c568ca11033ab3d1bfb8f13ad816 |
| `.../galaxybook3go/modem_pr/mcfg/configs/{mcfg_hw,mcfg_sw}/...` (carrier profiles) | 147 | see `firmware-checklist.md5` |
| `/lib/firmware/qcom/sc7280/samsung/galaxybook3go/qdsp6m.qdb` | 1 | 147ee24f7efcb35286a472e0bca5dac3 |

`fix_rootfs.sh` step 9k2b copies them into both trees after checking them against a manifest.

### From upstream linux-firmware (redistributable, not Samsung-specific)

| Target | md5 in the image |
|---|---|
| `/lib/firmware/qcom/a660_gmu.bin`, `/lib/firmware/qcom/a660_sqe.fw` | cd3a235218418f51360888637c1cb2ac, aef1fcec7a927d0ceb2bc5d8903eb298 |
| `/lib/firmware/ath11k/WCN6750/hw1.0/{regdb.bin,Notice.txt,sc7280/wpss.mbn,qcm6490/wpss.mbn}` | see checklist |
| `/lib/firmware/qca/msnv11.bin` | see checklist |

### Built from this repository

| Target | Source |
|---|---|
| `/lib/firmware/qcom/qcs6490/SC7280-GalaxyBook3Go-tplg.bin` and `/lib/firmware/book3go-spk3e/qcom/qcs6490/...` (audio topology, md5 e5978c1721f9fa3f7aa169ce63046b4f in the image) | `audio/topology/B3G-SPK-LPI-E.m4`, built by `scripts/build-topology.sh` (`m4` with https://github.com/linux-msm/audioreach-topology at a pinned commit, then `alsatplg`; fails unless the md5 matches). BSD-3-Clause, so the firmware-free release image includes it |

`firmware-checklist.md5` lists every firmware file of the image with its md5 (177 entries, no files). Check your
extracted set with `cd <rootfs> && md5sum -c <(sed 's|  /|  ./|' firmware-checklist.md5)`.

## Firmware-free release image: what works before and after

The images published on GitHub Releases contain **no** vendor firmware (see BUILDING.md section 8). From the Ubuntu
archive they carry only `qcom/a660_sqe.fw`, `qcom/a660_gmu.bin`, `qca/msbtfw11.{mbn,tlv}`, `qca/msnv11.bin` and
`ath11k/WCN6750/hw1.0/Notice.txt`, plus the audio topology built from this repository. The Qualcomm subsystem images in Ubuntu's linux-firmware are signed
for other boards and are rejected by this laptop's secure boot chain, so they are not included.

Expected without firmware (these drivers need no firmware file; not yet confirmed on hardware with the CI image):

| Works | Needs the laptop's firmware |
|---|---|
| Internal display (msm display engine; `simpledrm` on the UEFI framebuffer until msm takes over), software-rendered desktop | GPU acceleration: zap shader `qcdxkmsuc7280.mbn` (without it the Adreno is not started; the desktop uses llvmpipe) |
| Built-in keyboard, touchpad, Fn keys (EC driver) | Wi-Fi: `wpss.mbn`, `wpssr.jsn`, `regdb.bin`, `board-2.bin` |
| USB (USB-C ports, USB Ethernet adapters), USB storage, the internal UFS disk | Audio (speakers, microphone, DP audio): `qcadsp7280.mbn`, `adspr.jsn`, `adspua.jsn`. The topology and the desktop audio setup are in the image. Sound works on the laptop with these files but has not been tried on hardware with this image |
| Charging and battery readout (S2MM006, BQ25710, SBS gauge), lid and power button | Hardware video decode: `qcvss7280.mbn` |
| External display over USB-C DP alt mode | Modem: `qcmpss7280*.mbn`, `modemr.jsn`, `ipa_fws.elf`, `modem_pr/`, `qdsp6m.qdb`. Experimental: it starts only from the GRUB entry "modem on", which keeps the EFS partitions read-only |
| | Compute DSP: `qccdsp7280.mbn`, `cdspr.jsn`; Bluetooth board NVM `msnv11.b0x` (Bluetooth may come up with the generic NVM) |

Use a USB Ethernet adapter or USB tethering for the network until Wi-Fi firmware is installed.

### Installing the firmware: `book3go-install-firmware`

The image contains `scripts/install-firmware.sh` as `/usr/local/sbin/book3go-install-firmware` and this repository's
`firmware-checklist.md5` as `/usr/share/book3go/firmware-checklist.md5`. It copies the files listed above from your own
Windows installation into `/lib/firmware/...` (the same paths as the table at the top of this file), assembles
`board-2.bin` from the Wi-Fi driver's `bdwlan.*` files, compares every file with the checklist md5, and rebuilds the
initramfs. It reads only; nothing is downloaded.

```sh
lsblk -f                                   # find the Windows partition (ntfs, the large one on the internal disk)
sudo mkdir -p /mnt/windows
sudo mount -o ro /dev/sdXN /mnt/windows    # BitLocker: unlock it first (e.g. with dislocker) or suspend it in Windows
sudo book3go-install-firmware --dry-run /mnt/windows
sudo book3go-install-firmware /mnt/windows
sudo reboot
```

Instead of a partition you can give a folder: the `FileRepository` directory copied from Windows, or the output of
`pnputil /export-driver * D:\drivers` copied to a USB stick. Options: `--accept-different` also copies files whose md5
differs from the checklist (a different Windows driver version; they may well work), `--target <dir>` installs into
another root file system (for example the image's root partition mounted on a different Linux PC). The exit status is
3 if any file was not found or is ambiguous.

The driver store often keeps older versions of a driver. A file with the checklist md5 is always preferred. If none has
it and the source holds several different versions, the file is listed as `AMBIGUOUS` with the candidates and is not
copied, even with `--accept-different`, so versions are never mixed. Run the helper again with the folder of the one
driver package that Windows uses, for example
`sudo book3go-install-firmware --accept-different /mnt/windows/Windows/System32/DriverStore/FileRepository/mcfg_subsys_ext7280.inf_arm64_<hash>`;
that run reports the files of the other packages as `MISSING`, which is expected.
## Never do this

- Do not take firmware from a different laptop model or from generic qcm6490 boards for the subsystem images: they are
  signed for a different key and fail to authenticate.
- The modem EFS (IMEI, RF calibration) is **not** a file in Windows; it lives in the modemst1/modemst2/fsg/fsc
  partitions on the UFS. Nothing here reads or writes it beyond the read-only rmtfs. Never format or write those
  partitions.
- Do not extract or publish anything from the ACPI MSDM table (it contains the Windows product key).
