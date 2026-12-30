# 5G modem: why it stays offline with no bands (read-only analysis, 2026-09-27)

Galaxy Book3 Go 5G (SC7280, Windows erased). Modem = `qcmpss7280.mbn` (MPSS.HI.4.3.3.c1.1-00032-KODIAK_GEN_PACK,
variant `kodiak.gen.prodQ`), booted by book3go-full with rmtfs `-r -P`. Everything below was gathered with GET/list
calls, journals, named /sys and debugfs files, and byte searches in the host copy of the firmware. Nothing was written,
restarted or reset. No identifiers were printed.

## Plain summary

The modem runs, reads its EFS (calibration partition) correctly, and answers QMI. But its **radio part never
started**: it reports "no radio", zero bands, zero rate, and it put itself in `offline` (the state a Qualcomm modem
enters when RF init fails; from there only a reset is allowed, which is why online gave DeviceNotReady and low-power gave
InvalidTransition). The most likely reason is that **the modem asks the PC for extra RF files over TFTP and we do not
have them** - and we could not see those requests because tqftpserv's request log is lost in a stdout buffer.

## Measurements (this boot, uptime 16 min, and evidence/installed/modem-diag-20260926.txt)

| Item | Value | Source |
|---|---|---|
| DMS operating mode | `offline`, HW restricted no | modem-diag:37 |
| Band capabilities | none / LTE none | modem-diag:62; again live |
| Max TX/RX rate | 0 / 0 | modem-diag:47 |
| NAS rf-band-info | InformationUnavailable (74) | live |
| NAS tx-rx-info lte | **NoRadio (93)** | live |
| NAS signal / CA info | InformationUnavailable | live |
| DSD system status | RAT unknown | live |
| SAR RF state | 0 (service 17 present) | live; modem-diag:223 |
| Coexistence service | present (34) | modem-diag:224 |
| HW revision | 10000 | live |
| PDC platform (HW) config | `DSSA-WD-STANDALONE-Kodiak` Active | modem-diag:197 |
| PDC software configs | SKC Active; ROW_Commercial, LUC, KTC | modem-diag:158-190 |
| UIM | slot 1 active, card absent | live, modem-diag:116 |
| socinfo | soc_id 487, hw_platform 29, subtype 0, pmic PMK8350 | /sys/devices/soc0, debugfs qcom_socinfo named files |
| EFS | modem read fs1/fs2/fsg headers, then fs1 sectors 2..5118; wrote 5120 sectors to fs2 (kept in rmtfs RAM shadow, disk md5 unchanged) | modem-diag:300-381, 474-506 |
| tqftpserv stderr | `failed to open ota_firewall/ruleset`, `failed to open mcfg.tmp` | modem-diag:442-443 |
| tqftpserv stdout | **no `[TQFTP] RRQ:` line ever, in any evidence folder** | grep over evidence/ |

## Ranked hypotheses

### H1 (most likely) - RF dynamic modules / RF files requested over TFTP are missing

1. The modem image loads RF card code at run time. Strings in `modem-fw/qcmpss7280.mbn`:
   - offset 0x1bf0f05: `544_0_0.mbn`, `544_1_0.mbn`, `544_2_0.mbn`, `544_3_0.mbn`, `%lu_%lx_%lx.mbn`, `%lu_%lx.mbn`,
     `_FOPEN: file %s found on RFS`, `_FOPEN: file %s not found on RFS` (dlfs_std_io.c),
     `/readonly/firmware/image/modem_pr/so/%s`
   - offset 0x1d2736c: `RFC_CMN_INIT_DYN_LOAD_FAILED`, `RFC_CMN_INIT_RFCARD_INIT_FAILED`, `RFC_INIT_STATUS_FAILED`, ...
   - offset 0x2a96060: `/readonly/firmware/image/kodiak/qdsp6m.qdb`
   - also `/readonly/firmware/image/modem_pr/mcfg/configs`
   "RFS" here is the host-served file system, i.e. the TFTP service (QRTR service 4096, node 1, modem-diag:255).
2. Our firmware dir `/lib/firmware/qcom/sc7280/samsung/galaxybook3go/` has only 7 files; no `modem_pr/`, no
   `kodiak/qdsp6m.qdb`, no `*.mbn` RF modules (live ls; modem-diag:527-542).
3. tqftpserv 1.1.1 prints each request (`[TQFTP] RRQ: %s`) and each readonly reject (` reject`) with printf to stdout
   (strings in /usr/bin/tqftpserv). stdout is a journal socket (/proc/704/fd/1 -> socket), so it is block-buffered and
   never flushed. Proof: the `mcfg.tmp` request exists (stderr warn, modem-diag:443) but its RRQ line does not.
   So **the "only two files missing" conclusion in CHANGES 27 is incomplete** - readonly misses are silent.
4. The Windows side had a TFTP device: ACPI `\_SB.AMSS` (QCOM0A1C) `_DEP` includes `\_SB.TFTP` and `\_SB.RFS0`
   (dsdt.aml, iasl -d, lines 13313-13327). The DriverStore extraction (README 261, 308; extract2/fw2) copied only
   `*.mbn`/`*.jsn` from `qcsubsys_ext_mpss7280` - no TFTP/RFS driver package and no `modem_pr` tree was taken.
5. Fits all symptoms: RF card init fails -> no RF band list (band caps none, rate 0, NoRadio) -> modem sets itself
   offline -> online = DeviceNotReady, LPM = InvalidTransition (offline only allows reset).

Not yet proven: which exact file names the modem asks for. The first step (below) makes them visible.

### H2 - RF card not detected for hardware reasons the host cannot change

RF card choice uses EFS NV (loaded fine) and SMEM platform info (hw_platform 29, written by the bootloader, same as under
Windows). The image contains `16ccs_sdr735v2_rfc`, `18RFFE_INTF_SDR735V2`, so the SDR735 card is built in. If H1 is
ruled out (no RF module requests at all), this becomes the lead; it can only be read further from modem logs (DIAG),
which we do not have on Linux.

### H3 - Modem waits for a Windows host message (MBIM open, SAR/antenna config) - unlikely

The host message that turns the radio on *is* "set operating mode online", and the modem refused it as DeviceNotReady.
SAR service reports state 0 and is idle; SAR1-3 in ACPI are Samsung grip sensors (SAMM0210 on I2C IC10, dsdt 18762-18932),
MPA/MPA1 (QCOM04B4/5) are modem-PA thermal zones (dsdt 22356-22700). None of these gate band capabilities.
ModemManager (qcom-soc plugin) would send the same online request and get the same error.

### Ruled out / checked

- Wrong image variant: `qcmpss7280_gps.mbn` is `kodiak.gps.prodQ` (00019, GNSS build); ours is `kodiak.gen.prodQ`; AMSS
  `_SUB` is CQDS7280 for SKUV 0x0A (dsdt 13717-13741), README 4796 - correct image.
- EFS not read: it was read fully and written back to RAM shadow (above). Calibration reached the modem.
- RFSA shared buffers: DSDT `RFMB/RFMS/RFAB/RFAS = 0` (dsdt 233-236); only RMTB 0xA0800000/0x300000 is used, which
  matches our rmtfs reg (book3go-modem journal "dt rmtfs reg ... want ...").
- IPA: `qcom,gsi-loader = "modem"`, same as upstream herobrine LTE (`sc7280-herobrine-lte-sku.dtsi:24-29`); modem
  starting/running events arrive. Setup-ready not firing matters for data, not for bands.
- pd-mapper: in-kernel qcom_pd_mapper serves modem (modemr.jsn only lists tms/servreg and gps, no RF service).
- Regulators/clocks: `clk: Not disabling unused clocks`, `genpd: Not disabling unused power domains`; only `refgen`
  disabled (display PHY reference, not RF). RF rails are RPMh votes by the modem itself.

## Upstream comparison

- herobrine LTE (sc7280-herobrine-lte-sku.dtsi): MSS PIL (mba + qdsp6sw), gsi-loader modem. ChromeOS ships the
  modem_pr tree beside the modem image and serves it via tqftpserv - linux-firmware itself only has mba/qdsp6sw.
- tqftpserv exists precisely to serve `/readonly/firmware/image/<file>` from the remoteproc firmware directory, so
  placing `modem_pr/...` and `kodiak/qdsp6m.qdb` next to `qcmpss7280.mbn` is the standard Linux mechanism.
- x13s modem is a PCIe SDX55 (different path); Book4 Edge / Fairphone 5 also serve modem_pr via tqftpserv.

## Candidate fixes

### Read-only / add-files (FOR THE IMAGE)

1. **Make tqftpserv's request log visible** (diagnostic, no modem effect):
   drop-in `/etc/systemd/system/tqftpserv.service.d/linebuf.conf`
   `[Service]` `ExecStart=` `ExecStart=/usr/bin/stdbuf -oL /usr/bin/tqftpserv`.
   Effective on the next boot (restarting tqftpserv now is not allowed). Then
   `journalctl -b -u tqftpserv | grep -E "RRQ|reject"` lists every file the modem wants. FOR THE IMAGE.
2. **Serve the RF files** once named: place them under
   `/lib/firmware/qcom/sc7280/samsung/galaxybook3go/modem_pr/so/`, `.../modem_pr/mcfg/configs/...`,
   `.../kodiak/qdsp6m.qdb` (tqftpserv maps `/readonly/firmware/image/` there). Source: a Samsung Windows driver package
   for NP345XPA (Samsung Update / Microsoft Update Catalog: the qcsubsys_ext_mpss7280 package and the Qualcomm
   TFTP/remote-FS package for `\_SB.TFTP`/QCOM0A15), or the full DriverStore folder from any other Book3 Go 5G.
   Take the whole folder tree, not only *.mbn. FOR THE IMAGE when obtained.
3. `qdsp6m.qdb` only decodes modem debug messages; missing it is harmless, but serving it costs nothing.
4. `ota_firewall/ruleset` and `mcfg.tmp` misses are normal on other Linux Qualcomm devices; no action.

### Writes that need user approval

| Action | Why | Risk |
|---|---|---|
| Reboot after installing fix 1 | tqftpserv must start line-buffered before the modem boots | none to the modem; other agents share the laptop |
| `qmicli --dms-set-operating-mode=reset` after files are served | modem leaves offline and re-runs RF init without a reboot | reset of a running modem; allowed EFS writes stay in the RAM shadow with `rmtfs -r` |
| rmtfs without `-r` (real EFS writes) | only if the modem later needs to persist something | could corrupt modemst1/2 (IMEI and calibration). Take dd backups of sdf2-5 first; keep -r until there is a reason |
| Any PDC select/activate | not indicated by this analysis | could change carrier config; do not do |

## Next step order

1. Image/installed: add the stdbuf drop-in (fix 1); reboot on a modem entry; read the RRQ/reject list.
2. If `modem_pr/so/*.mbn` or similar RF files appear as rejects -> H1 confirmed; obtain the files (fix 2).
3. If no RF file requests appear -> H1 falls; H2 remains, needing modem logs.

## Result (2026-09-27, first boot with line-buffered tqftpserv)

Evidence: evidence/installed/tqftp-rrq-20260926.txt. The modem asks for exactly one read-only file:
`/readonly/firmware/image/modem_pr/so/544_3_0.mbn`, retried 12 times at t=10.33-10.35 s, all rejected (ENOENT).
It does not ask for qdsp6m.qdb or mcfg configs. H1 is confirmed as far as the host can see: the RF dynamic module
`544_3_0.mbn` is missing. It must go to
`/lib/firmware/qcom/sc7280/samsung/galaxybook3go/modem_pr/so/544_3_0.mbn`, taken from a Samsung NP345XPA Windows
driver package (Windows is erased on this unit). It is a signed Samsung/Qualcomm file; it cannot be made up.

## IPA data path (2026-12-30, from issue #7)

The IPA line under "Ruled out / checked" is out of date. `qcom,gsi-loader = "modem"` is right for herobrine, which has no
Qualcomm EL2 and lets the modem load the GSI firmware. On this laptop the modem never does, so setup-ready never comes
and `rmnet_ipa0` is never created. Other kodiak boards with vendor firmware (Fairphone 5, Nothing Phone 1) use `"self"`.

- `ipa_fws.elf` is relocatable and spans 0x63000 bytes (LOAD 0x1e1f000 to 0x1e813c8, rounded up to 4 KiB). kodiak's
  `ipa_fw_mem` is 0x10000, hence the r92 error "segment outside memory range". It was a size problem, not a file for the
  modem.
- `ipa_fw_mem` cannot grow in place: 0x8b700000 + 0x63000 covers the GPU zap region at 0x8b71a000.
- `dts/modem-overlay.dtsi` now uses `"self"` with a region at 0x9c500000, inside the range freed by deleting kodiak's
  `wpss@9ae00000`. It costs 396 KiB of memory.

**Tested by the reporter on one NT345XPA only**, with v1.1.1 (Linux 7.3.8), a KT SIM and the "modem on" entry: IPA setup
completes, `rmnet_ipa0` appears, LTE and 5G NSA data work, the four EFS partitions are unchanged. Not tested: 7.3.11,
suspend, long runs, other carriers. The reporter's `ipa_fws.elf` has a different md5 from `firmware-checklist.md5`.

What changes for everyone: all DTBs with the modem overlay, including the default one, now ask TrustZone to load the IPA
firmware on every boot, also with the modem off. Without `ipa_fws.elf` the IPA driver logs error -2 and does not bind.
The modem itself still starts only through `book3go-modem`, and its EFS checks (read-only partitions, `rmtfs -r`, md5
guard) are unchanged.

Data does not come up by itself: ModemManager stays off unless `/run/book3go/mm-allow` exists (or the
`book3go.test=modem-start` entry is used), and it has to set the modem online.
