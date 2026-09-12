# Windows driver catalog (driver_export, 131 packages)

Written 2026-09-27, read-only. Source: `driver_export/*/*.inf` (Class, model-section hardware IDs,
ServiceBinary, DestinationDirs, HKR/HKLM keys) and file lists. Device paths resolved against
`acpi-dump/DSDT_DSDT_QCOMM__SDM7280__00000003_00000000.dsl` (only the DSDT was dumped, no SSDTs;
"not in DSDT" means the HID is not declared there — child-enumerated or absent on this board).
The board `_SUB` is `C1B3144D` ("Hermes2" per appnodeenum.inf comments); INF IDs listing other SUBSYS
values (CRD/IDP/QRD/C199...) are for other boards and only the matching entry applies.
Not opened: acpi-MSDM.bin, MSDM tables, bt-25-dpp-struct.txt.

Status is from `docs/INSTALLED-TO-IMAGE.md` §1 and `installed-overlay/CHANGES.md` (CH §n):
**works** / **partial** / **missing** / **not needed** (Windows-only plumbing, the Linux kernel does it
differently, or other boards). "Notes" = which of our documents covers it; `—` = no analysis yet.

**S** in the first column = Samsung-specific package. **!** = not yet analysed and could matter
(charging, USB-C, display, audio, keys, sensors, power). Notes marked *(pending)* are being written by
other agents: `notes/typec-s2mm006-re.md`, `notes/samsung-keyboard-drivers.md`, `notes/samsung-ec-drivers.md`.

| | package | vendor | binds (HW ID → DSDT path) | function | Linux status | notes |
|---|---|---|---|---|---|---|
| S! | a96t396_grip.inf_arm64_9c4ad1d45b266399 | Samsung (ABOV A96T396) | ACPI\VEN_SAMM&DEV_0210 → \_SB.SAR1/SAR2/SAR3 (SAR1 at i2c-9 0x20) | Grip/proximity sensor for RF SAR back-off (UMDF sensor, A96T396_GRIP.dll) | missing (address seen on i2c-9 only) | README (i2c scan "SAR1") |
| S | appnodeenum.inf_arm64_7047b8323edaef1f | Samsung | ACPI\VEN_SAM&DEV_0603 → \_SB.AGNT | Enumerates the "GalaxyBook" app node; ships SamsungSystemService, SecRilProxy | not needed | — |
| | dax3_ext_qc.inf_arm64_963bde5889d7aaab | Dolby (Samsung tuning) | SWC\VEN_DOLBY... (extension on QC audio) | Dolby Atmos APO tuning XMLs for the Samsung speaker/headphone endpoints (AUCD_DEV_0841 SUBSYS C1B3144D) | not needed (post-processing only) | — |
| | dax3_swc_aposvc_arm64.inf_arm64_2d509f2a7945e44a | Dolby | SWC\VEN_DOLBY&PID_DAX3APOSVC | Dolby APO DLLs + DAX3API service | not needed | — |
| | dax3_swc_hsa_arm64.inf_arm64_78a4bb4c81dba2c2 | Dolby | SWC\VEN_DOLBY&PID_DAX3HSA_* | Dolby app (HSA) software component, INF only | not needed | — |
| S | ec2.inf_arm64_8b2d5cb734a08772 | Samsung | ACPI\SAM060B → \_SB.ECTC; ACPI\SSEC0002; SAMSUNG\OSD. LowerFilters=vhf | EC2 hotkey/event client, feeds a virtual HID (Fn keys, OSD) | partial (Fn brightness/volume/display work, some Fn keys give no event, CH §33) | notes/samsung-keyboard-drivers.md, notes/samsung-ec-drivers.md *(pending)*; README (ECTC gpio43) |
| S | emuec.inf_arm64_b086199564eb25d3 | Samsung | ACPI\VEN_SAM&DEV_0604 → \_SB.EMEC | Emulated EC: battery/AC (BATC/ADP1 read EMEC OpRegion 0x9E), S2MM006 USB-PD, BQ25710 charger policy, DP HPD | missing (charging online=0, no Type-C/DP; CH §46, T28) | notes/typec-s2mm006-re.md, notes/samsung-ec-drivers.md *(pending)*; CH §46; README (EMEC) |
| S | galaxybookdriver_hermes.inf_arm64_7a8cb703ae339ff7 | Samsung | {CA5129FB-...}\GalaxyBook (child of AGNT app node) | UMDF bridge + GalaxyBookService for Samsung apps (settings, battery-protect etc.) | not needed (unless it holds charge-limit logic) | notes/samsung-ec-drivers.md *(pending)* |
| S | gbexperiencecompdrv.inf_arm64_7de4e9379a926363 | Samsung | SWC\SAM0428&S01_GBEP | Installs the Galaxy Book Experience app | not needed | — |
| S | gbexperiencecompdrv.inf_arm64_e78457259166ce38 | Samsung | SWC\SAM0428&S01_GBEP | Same, INF-only older copy | not needed | — |
| S | gbexperienceextdrv.inf_arm64_6a26e03590101a91 | Samsung | ACPI\SAM0426 → \_SB.SCAI; SAM0428/0429/0430 not in DSDT | Extension adding the app component to the event-controller devices | not needed | — |
| | halextqcwdogtimer7280.inf_arm64_88d80d42b57fba06 | Qualcomm | ACPI\QCOM0A04 (not in DSDT) | HAL extension: watchdog timer | works (Linux has its own watchdog/timers) | — |
| S | hermes3_paks.inf_arm64_d6b1caff90a98ce7 | Samsung | UEFI\RES_{B8A6BECA-8C3E-44E2-950C-CC325DFABA69} | UEFI system firmware capsule (HERMES3_PAKS.cap) | not needed (do not flash) | — |
| S | kbdhelper.inf_arm64_4565cb1b8919470e | Samsung | HID\VEN_SSEC&DEV_0001&Col01 (\_SB.ECKB, i2c 0x05), HID\VID_04E8&PID_A055&MI_01 | Keyboard filter (Fn-key translation) | partial (keyboard works after udev rule CH §21; some Fn keys silent) | notes/samsung-keyboard-drivers.md *(pending)*; CH §21, §33 |
| S | lis2dlc12acceldevice.inf_arm64_60f2c8e24922113c | Samsung (ST part) | ACPI\SAMM0214 → \_SB.ACC1 | Accelerometer (UMDF sensor) | works (lis2ds12 iio, kernel fix .enable_axis) | README (LIS2DS12) |
| | mcfg_subsys_ext7280.inf_arm64_214c0b93a6e13ddd | Qualcomm | ACPI\VEN_QCOM&DEV_0A1C → \_SB.AMSS | Modem MCFG carrier/HW configs + qdsp6m.qdb, TFTP mappings | partial (staged; bands seen, no SIM) | notes/driver-export-findings.md, notes/modem-5g-analysis.md |
| S | modemctrl.arm64.inf_arm64_220dfd3a46afa644 | Samsung | ACPI\VEN_SAM&DEV_0602 → \_SB.MCTL | Samsung modem control (power/reset, SAR.dll, RIL services, prov.db) | partial (modem runs via our book3go-modem, CH §8) | notes/modem-5g-analysis.md; CH §8 |
| S! | monitordriver_ss.inf_arm64_34f1c46e84ff9cad | Samsung | Monitor\BOE07D3, BOE2092, BOE0868, AUO213D/203D/403D ... | Monitor INF: panel EDID IDs, PreferredScaleFactor=125 | works (panel shows); IDs useful to identify the panel | — |
| S! | paneldriver.inf_arm64_5beba1ccb3165f40 | Samsung | ACPI\VEN_SAM&DEV_0101 → \_SB.SSPN (TLMM 96 control line, gpio47 GpioInt) | Panel control driver + PanelManagerSvc, qdcmlib (colour/CABC/refresh) | partial (display + brightness work; panel extras unknown) | README (SSPN, TLMM 96); CH (gpio47) |
| | prnms006.inf_arm64_c3bdcb6fc975b614 | Microsoft | — | Print to OneNote | not needed | — |
| | prnms009.inf_arm64_0dc2634015522872 | Microsoft | — | Print to PDF | not needed | — |
| | prnsendtoonenote_win7.inf_arm64_051c91a57330a58b | Microsoft | — | Send to OneNote printer | not needed | — |
| | qc5gnrcoexmgr7280.inf_arm64_d6f23105f0137abd | Qualcomm | ACPI\QCOM0AD6 → \_SB.NRCX | 5G NR / Wi-Fi coexistence manager | not needed (modem-side) | — |
| | qcabd.inf_arm64_168db752986675cd | Qualcomm | ACPI\QCOM0427 → \_SB.ABD | ACPI button/notify driver (power key etc.) | works (power button wakes, CH §15) | — |
| | qcacsp_ss7280.inf_arm64_0079a7227a66f1c5 | Qualcomm (Samsung-tuned) | ADSP\VEN_QCOM&DEV_0A22&SUBSYS_C1B3144D (\_SB.ADSP.ADCM) | Audio calibration: acdb_cal.acdb, ADCMResources.bin, .pmd, workspace | partial (speaker silent, mics zero) | notes/speaker-windows-analysis.md, notes/speaker-amp-r110.md |
| | qcadc7280.inf_arm64_e7becc7c34416298 | Qualcomm | ACPI\QCOM0A11 → \_SB.ADC1 | PMIC ADC (thermistors, vbat), ADC1.bin | works (spmi-adc5 in DT) | README (ADC1), notes/capture-path.md |
| | qcadcm7280.inf_arm64_7f00d3e299bb93ae | Qualcomm | ADSP\QCOM0A22 → \_SB.ADSP.ADCM | Audio DSP control manager | partial (q6apm path, see audio) | notes/playback-path.md, notes/q6apm-dai-bug.md |
| | qcadspdaemon7280.inf_arm64_7e34469ff161ab6c | Qualcomm | ACPI\QCOM0AE5 → \_SB.AGOD | ADSP daemon (FastRPC side services) | not needed | — |
| | qcadsprpc7280.inf_arm64_10017fcccc26ba37 | Qualcomm | ACPI\QCOM0A5C → \_SB.ARPC | FastRPC to ADSP/CDSP/SDSP + libs | not needed (fastrpc exists, unused) | — |
| | qcadsprpcd7280.inf_arm64_87c7201b6ec1a8cf | Qualcomm | ACPI\QCOM0A82 → \_SB.ARPD | FastRPC daemon | not needed | — |
| | qcaucd_ss7280.inf_arm64_46a9cbc4d0d9b64e | Qualcomm (Samsung SKU) | ADCM\VEN_SAMM&DEV_0842 → \_SB.ADSP.ADCM.AUCD | Audio codec driver + ACDResources.bin (codec/amp routing) | partial (speaker silent, mic zero) | notes/speaker-windows-analysis.md, CH (ACDResources) |
| | qcaudminiport_ss7280.inf_arm64_2318228a4eb265af | Qualcomm (Samsung SKU) | AUCD\VEN_SAMM&DEV_0841 → \_SB.ADSP.ADCM.AUCD.QCRT | Audio miniport (speaker/headset endpoints), resource constraints XML | partial (card + playback stream; no sound) | notes/playback-path.md, notes/speaker-windows-analysis.md |
| | qcbtaddvscregistry7280.inf_arm64_718f81e1404ba9a7 | Qualcomm | QCA_SHB\UART_H4 | BT vendor-specific-command registry tweak | not needed | — |
| | qcbtfmuart_ext7280.inf_arm64_d01ee38cf6de23c6 | Qualcomm | ACPI\VEN_QCOM&DEV_0A6B (other boards) → \_SB.BTH0 | BT UART extension (other SKUs) | not needed | — |
| | qcbtfmuart_hsp7280.inf_arm64_4e5c3250922a2b45 | Qualcomm | ACPI\VEN_QCOM&DEV_0A6B → \_SB.BTH0 | Bluetooth over UART + firmware msbtfw11.tlv / msnv11.* | works (controller up, pairing untested; CH §12) | CH §12 |
| | qccamauxsensor7280.inf_arm64_53eafdd306e9decd | Qualcomm | ACPI\QCOM0A99 → \_SB.CAMI | Camera aux sensor (MIPI) | not needed (camera is USB UVC here) | — |
| | qccamauxsensor_extension7280.inf_arm64_6d0de61b132c9bdf | Qualcomm | ACPI\VEN_QCOM&DEV_0A99 (CRD/IDP) | Aux sensor tuning bins | not needed | — |
| | qccamavs7280.inf_arm64_736b401788ce429e | Qualcomm | VIDEO\QCOM_AVStream_7280 | MIPI camera AVStream + MFTs | not needed (USB UVC camera works, CH §17) | CH §17 |
| | qccamavsqrd_ext7280.inf_arm64_6e47c93b3bcdec4c | Qualcomm | VIDEO\QCOM_AVStream_7280 | Post-processing MFT extension | not needed | — |
| | qccamflash7280.inf_arm64_a820d544e7077e6d | Qualcomm | ACPI\QCOM0A27 → \_SB.FLSH | Camera flash | not needed | — |
| | qccamfrontsensor7280.inf_arm64_a83bc988ccc9a2e5 | Qualcomm | ACPI\QCOM0A06 → \_SB.CAMF | Front MIPI sensor | not needed (UVC) | — |
| | qccamisp7280.inf_arm64_89e4bd1d9314e9eb | Qualcomm | ACPI\QCOM0A25 → \_SB.VFE0 | Camera ISP + CAMERA_ICP fw | not needed | — |
| | qccamjpege7280.inf_arm64_10cba00c59b4bcba | Qualcomm | ACPI\QCOM0A33 → \_SB.JPGE | JPEG encoder | not needed | — |
| | qccammipicsi7280.inf_arm64_dc4c6ff169ed6a38 | Qualcomm | ACPI\QCOM0A98 → \_SB.MPCS | MIPI CSI | not needed | — |
| | qccamplatform7280.inf_arm64_85c3122d70f5b3a8 | Qualcomm | ACPI\QCOM0A32 → \_SB.CAMP | Camera platform + tuning bin | not needed | — |
| | qccamplatform_ext7280.inf_arm64_851fb71a5dbcd640 | Qualcomm | ACPI\VEN_QCOM&DEV_0A32 (CRD/IDP) | Camera platform tuning bins | not needed | — |
| | qcccidbridge7280.inf_arm64_1b486dc778d3f265 | Qualcomm | ACPI\QCOM0AA2 (not in DSDT) | Smart-card (SIM CCID) bridge | not needed | — |
| | qccdi7280.inf_arm64_94935c6322f89e61 | Qualcomm | ACPI\QCOM0A2F → \_SB.CDI | Crash-dump injector | not needed | — |
| | qcdiagbridge.inf_arm64_7ad031a8213b48ce | Qualcomm | ACPI\QCOM06DE → \_SB.QCDB | DIAG bridge | not needed | — |
| | qcdiagcsi7280.inf_arm64_4043977ef3c7175a | Qualcomm | ACPI\QCOM0A12 → \_SB.QDCI | DIAG | not needed | — |
| | qcdiagrouter7280.inf_arm64_612c3e782a2f4925 | Qualcomm | ACPI\QCOM0A13 → \_SB.QDIG | DIAG router | not needed | — |
| | qcdplbridge7280.inf_arm64_63e2df0f37fbef63 | Qualcomm | ACPI\QCOM0A70 (not in DSDT) | Download-mode bridge + qcodl.exe | not needed | — |
| | qcdx7280.inf_arm64_d5cc59153468968d | Qualcomm | ACPI\VEN_QCOM&DEV_0A36 → \_SB.GPU0 | Adreno 7c Gen 3 GPU + display, qcvss7280.mbn (video) | works (GPU glmark2, venus decode; CH §17, §36) | notes/driver-export-findings.md, notes/remaining-drivers-plan.md |
| | qcdxext_crd7280.inf_arm64_cc225417e52bf394 | Qualcomm | ACPI\VEN_QCOM&DEV_0A36&SUBSYS_CRD07280 | Display/panel config bin for CRD (qcdxkmext7280_CRD.bin) | works | notes/remaining-drivers-plan.md |
| | qcfgbcl7280.inf_arm64_6016dd3e73ad0413 | Qualcomm | ACPI\QCOM0A77 → \_SB.BCL1 | Battery current limit / low-battery (FGBCL) notifications | missing (no Linux counterpart wired) | README (BCL1 PM pins) |
| | qcfgbclext7280.inf_arm64_4ae8e44837dee835 | Qualcomm | ACPI\VEN_QCOM&DEV_0A77 (CLS/QRD) | FGBCL settings for other boards | not needed | — |
| | qcglink7280.inf_arm64_f2f290c6eefda769 | Qualcomm | ACPI\QCOM0A84 → \_SB.GLNK | GLINK IPC | works (remoteprocs up) | — |
| | qcgnss7280.inf_arm64_85cd579acc1f2c0b | Qualcomm | ACPI\QCOM0A6C → \_SB.GPS | GNSS location | missing (untested) | notes/modem-5g-analysis.md |
| | qcgpi7280.inf_arm64_8ffa7f668e397d33 | Qualcomm | ACPI\QCOM0A88 → \_SB.QGP0/QGP1 | GPI DMA | works | — |
| | qcgpio7280.inf_arm64_7f34c0e7ed123b01 | Qualcomm | ACPI\QCOM0A0C → \_SB.GIO0 | TLMM GPIO | works | README |
| ! | qchwnled7280.inf_arm64_a4f428680ae5391f | Qualcomm (Samsung IDs) | ACPI\VEN_SAMM&DEV_0612 → \_SB.LED1 (_STA gated by \_SB.HWNL, HWNL config package) | Hardware notification LED (PMIC LED, e.g. charge/status LED) | missing | — |
| | qci2c7280.inf_arm64_3850940481a0f55a | Qualcomm | ACPI\QCOM0A10 → \_SB.I2C1..IC15 | GENI I2C | works | README |
| | qciommu.inf_arm64_1073ce32661665ad | Qualcomm | ACPI\QCOM0200, QCOM068F → \_SB.IMM0/IMM1 | IOMMU | works | — |
| | qciommuext7280.inf_arm64_77bceb3d0998d298 | Qualcomm | ACPI\VEN_QCOM&DEV_068F (CRD/IDP) | IOMMU config | works | — |
| | qcipa7280.inf_arm64_9ba3dcd564b9c871 | Qualcomm | ACPI\QCOM0A6A (HHID in DSDT) | IPA modem data path + ipa_fws.elf | partial (data untested) | notes/remaining-drivers-plan.md §3 |
| | qcipaext7280.inf_arm64_3d848e8004145a18 | Qualcomm | ACPI\QCOM0A6A, QCOM0AD7 | IPA / MBB resources | partial | notes/modem-5g-analysis.md |
| | qcipcc7280.inf_arm64_1630329dcbf3d1f8 | Qualcomm | ACPI\QCOM06C2 → \_SB.IPCC | IPC interrupt controller | works | — |
| | qcipcrouter7280.inf_arm64_2092961507cf2b9d | Qualcomm | ACPI\QCOM0A0D → \_SB.IPC0 | QRTR IPC router | works | — |
| | qckmbam7280.inf_arm64_7143a431231f26ac | Qualcomm | ACPI\QCOM0A0A → \_SB.BAM1/5/E/F | BAM DMA | works | — |
| | qcmbrg7280.inf_arm64_091f43587dfabb17 | Qualcomm | ACPI\QCOM0A07 (not in DSDT) | Modem bridge | partial (modem) | notes/modem-5g-analysis.md |
| | qcpdsr.inf_arm64_88fc137e859c6dd2 | Qualcomm | ACPI\QCOM06DF → \_SB.PDSR | Protection-domain restart (pd-mapper) | works (pd-mapper) | — |
| | qcpep.wd7280.inf_arm64_98d08daa95ef39db | Qualcomm | ACPI\QCOM0A17 → \_SB.PEP0 (+0A37..0A43) | Power engine plug-in: clocks/rails/idle states for all devices | works (Linux clock/regulator/RPMh framework) | — |
| | qcpep.wd7280_ext.inf_arm64_1ae38fed26ace016 | Qualcomm | ACPI\VEN_QCOM&DEV_0A17&SUBSYS_CRD07280 | PEP config extension | works | — |
| | qcpil.inf_arm64_d891f2f7320f1d10 | Qualcomm | ACPI\QCOM06E0 → \_SB.PILC | Peripheral image loader | works (remoteproc) | — |
| | qcpilext7280.inf_arm64_796ffe871ba67ec5 | Qualcomm | ACPI\VEN_QCOM&DEV_06E0 | PIL config | works | — |
| | qcpilfilterext.inf_arm64_b8f3e75a18f14ada | Qualcomm | ACPI\QCOM06E0 | PIL filter | works | — |
| | qcpmic7280.inf_arm64_ca2ef756af4c6126 | Qualcomm | ACPI\QCOM0A2B → \_SB.PMIC; QCOM0AD3 → \_SB.PML0 | PMIC core | works | — |
| ! | qcpmicapps7280.inf_arm64_302eae7ddee7a29b | Qualcomm | ACPI\QCOM0A2C → \_SB.PMAP | PMIC apps: RTC alarm, WLED fault, IBB/LAB, flash current prediction (MaxBattCurrent 4500) | partial (RTC wake works; WLED/backlight fault handling unknown) | — |
| | qcpmicext7280.inf_arm64_bbfb3a2fef6d3a35 | Qualcomm | ACPI\VEN_QCOM&DEV_0AD3 (CRD/IDP) | PMIC config | works | — |
| | qcpmicgpio7280.inf_arm64_9301b58ae225efbe | Qualcomm | ACPI\QCOM0A2D → \_SB.PM01 | PMIC GPIO | works | README (PM01) |
| | qcppx7280.inf_arm64_aa8b424de051c278 | Qualcomm | ACPI\QCOM0A96 → \_SB.QPPX | Power/perf extension (PPX) | not needed | — |
| | qcpsautoreg7280.inf_arm64_61fa325d28f1c93e | Qualcomm | ACPI\QCOM0AE1 → \_SB.PSAU | PS auto-registration (modem-side) | not needed | — |
| | qcqdss7280.inf_arm64_367e33b4b76604c8 | Qualcomm | ACPI\QCOM0A56, ROOT\QDSS | Debug trace (QDSS) | not needed | — |
| | qcremoteat7280.inf_arm64_1b0f7c2aa9dc0ff1 | Qualcomm | ACPI\QCOM0A08 (not in DSDT) | Remote AT command service | not needed | — |
| | qcremotefs7280.inf_arm64_329e81358cd43c24 | Qualcomm | ACPI\QCOM0A15 → \_SB.RFS0 | Remote FS for modem (rmtfs) | works (rmtfs -r, CH §8) | notes/driver-export-findings.md |
| | qcrmnetbridge7280.inf_arm64_d6e8269df5c6563c | Qualcomm | ACPI\QCOM0A95 (not in DSDT) | RmNet bridge | partial (data untested) | notes/modem-5g-analysis.md |
| | qcrpen.inf_arm64_cbac3b961b4eecf9 | Qualcomm | ACPI\QCOM06E1 → \_SB.RPEN | Remote processor enumerator | works | — |
| | qcscm.inf_arm64_0c859be39a495fd5 | Qualcomm | ACPI\QCOM04DD → \_SB.SCM0 | Secure channel manager (TZ calls) | works | — |
| | qcsecapp.inf_arm64_8940a8c94ae7b7a1 | Qualcomm | ACPI\QCOM0AE3 → \_SB.TLOG | Secure app / TZ log | not needed | — |
| | qcsensors.inf_arm64_dc5db59df39fd2e0 | Qualcomm | ACPI\QCOM0667 (not in DSDT) | ADSP sensor hub (SEE) | not needed (accel is direct I2C) | — |
| | qcsensorsconfigcrd7280.inf_arm64_34933aaed5980fd1 | Qualcomm | ACPI\VEN_QCOM&DEV_0693/0694&SUBSYS_CRD07280 | Sensor hub configs (CRD) | not needed | — |
| | qcshutdownsvc.inf_arm64_308b62c8eb416a73 | Qualcomm | ACPI\QCOM06DB → \_SB.SSVC | Subsystem shutdown on OS shutdown | works (kernel does it) | — |
| | qcskext7280.inf_arm64_1ff66513f97cf346 | Qualcomm | ACPI\QCOM0AAC → \_SB.QCSK | Secure key extension | not needed | — |
| | qcslimbus7280.inf_arm64_e358d8b1843977bf | Qualcomm | ACPI\QCOM0190 (not in DSDT) | SLIMbus | not needed (audio uses SoundWire/MI2S) | — |
| | qcsmmu7280.inf_arm64_aee445f199b82448 | Qualcomm | ACPI\QCOM0A09 → \_SB.MMU0/MMU1 | SMMU | works | — |
| | qcsocpartition.inf_arm64_e61cc0ac05f105d5 | Qualcomm | ACPI\QCOM06DD → \_SB.SOCP | SoC partition | not needed | — |
| | qcspmi7280.inf_arm64_5b7683be1fbddc72 | Qualcomm | ACPI\QCOM0A0B → \_SB.SPMI | SPMI bus | works | — |
| | qcsubsys7280.inf_arm64_1112567500aaf520 | Qualcomm | ACPI\QCOM0A1B/0A1C/0A1E/0A20/0AB0/0AE2 → \_SB.ADSP/AMSS/QSM/SSDD/NSP0/WPSS | Subsystem (remoteproc) drivers | works | — |
| | qcsubsys_ext_adsp7280.inf_arm64_4bb053c8482f578c | Qualcomm | ACPI\VEN_QCOM&DEV_0A1B&SUBSYS_C1B3144D → \_SB.ADSP | ADSP firmware + audio/sensor PD modules | works (ADSP boots) / audio partial | notes/playback-path.md |
| | qcsubsys_ext_cdsp7280.inf_arm64_b8008eb1cfcc1612 | Qualcomm | ACPI\VEN_QCOM&DEV_0AB0 → \_SB.NSP0 | CDSP firmware | works | — |
| | qcsubsys_ext_mpss7280.inf_arm64_4836a8d4271fc0bf | Qualcomm | ACPI\VEN_QCOM&DEV_0A1C → \_SB.AMSS | Modem firmware qcmpss7280.mbn | works (modem running) | notes/driver-export-findings.md |
| | qcsubsys_ext_wpss7280.inf_arm64_09db03204f7f7bf2 | Qualcomm | ACPI\VEN_QCOM&DEV_0AE2 → \_SB.WPSS | Wi-Fi subsystem firmware | not tested (Wi-Fi skipped by user, CH §11) | — |
| | qcsubsysthermalmgr.inf_arm64_d841a236e6618c96 | Qualcomm | ACPI\QCOM06E5 → \_SB.SBTD | Subsystem thermal mitigation | not needed | — |
| | qcsyscache7280.inf_arm64_805a537b15070ca8 | Qualcomm | ACPI\QCOM0A83 → \_SB.LLC | LLCC system cache | works | — |
| | qctftpkmdf.inf_arm64_f9e22f45c2f9577f | Qualcomm | ACPI\QCOM06DC → \_SB.TFTP | TFTP file server for modem | works (tqftpserv) | notes/driver-export-findings.md |
| | qcthermalmdm7280.inf_arm64_50469f6b0aa2000e | Qualcomm | ACPI\QCOM04B4..04C1 → \_SB.MPA/MBJx/MBSx/MSKN/MJCT | Modem thermal sensors | not needed | — |
| | qctree.inf_arm64_c765deca4aafb478 | Qualcomm | ACPI\QCOM04DE → \_SB.TREE | TrustZone apps (TrEE) | not needed | — |
| | qctreeextoem7280.inf_arm64_5e8c60ea0f6dbb10 | Qualcomm (Samsung OEM) | ACPI\VEN_QCOM&DEV_04DE | TZ apps incl. fingerprint (fingerpr.mbn), HDCP | not needed (no fingerprint device, CH §17) | — |
| | qctreeextqcom7280.inf_arm64_77f3724f45a16a39 | Qualcomm | ACPI\VEN_QCOM&DEV_04DE | TZ apps (QC) | not needed | — |
| | qcuart7280.inf_arm64_d18c237e7c5892b5 | Qualcomm | ACPI\QCOM0A16 → \_SB.UARD/UAR8 | UART (debug + BT) | works | — |
| | qcusbcucsi7280.inf_arm64_1012ac5561b4688f | Qualcomm | ACPI\QCOM0AA4 → \_SB.UCS0 (reads EMEC PIN2/HPD2) | Type-C connector manager + UCS0.bin | missing (Type-C role/DP HPD come from EC) | CH §46; notes/typec-s2mm006-re.md *(pending)* |
| | qcusbfnssfilter7280.inf_arm64_38875d096464d5c7 | Qualcomm | URS\QCOM0A8B/0A8C&FUNCTION → \_SB.URS0 | USB device-mode filter | not needed | — |
| | qcwlan7280.inf_arm64_abec5aef8da3c895 | Qualcomm | WPSS\VEN_QCOM&DEV_0A28 (child of \_SB.WPSS) | Wi-Fi driver + wlanfw.mbn, bdwlan.elf (board data) | not tested (Wi-Fi skipped) | — |
| | qcwlan7280_ext.inf_arm64_abf8deb8a32cfb59 | Qualcomm | WPSS\VEN_QCOM&DEV_0A28 | Wi-Fi settings extension ("HERMES") | not tested | — |
| | qcwlan_ext7280.inf_arm64_2ae4254dd40d68b5 | Qualcomm | ACPI\VEN_QCOM&DEV_0AD5 → \_SB.WLTM | Wi-Fi thermal mitigation | not needed | — |
| | qcwlan_ext_wpss7280.inf_arm64_ad22a587e710fcee | Qualcomm | ACPI\VEN_QCOM&DEV_0AE2 → \_SB.WPSS | WPSS firmware + QDB | not tested | — |
| | qcxhcifilter7280.inf_arm64_719a5d63b16c84b5 | Qualcomm | ACPI\QCOM0A24 → \_SB.USB0; QCOM0AA1 → \_SB.USB1 | xHCI filter (USB host) | works (USB, UVC camera, wired LAN) | — |
| | qsarconfig7280.inf_arm64_749c0f29151ac8de | Qualcomm | ACPI\VEN_QCOM&DEV_06E2 (CLS/CRD/MTP/QRD) | SAR channel config (modem/WLAN antennas) | not needed | — |
| | qsarmgr.inf_arm64_b9a119e731bc7b94 | Qualcomm | ACPI\QCOM06E2 (not in DSDT) | SAR manager | not needed | — |
| | rtucx22arm64.inf_arm64_115133df5f62fde4 | Realtek | USB\VID_0BDA..., VID_045E... (USB NICs) | USB Ethernet dongle driver | works (r8152 in Linux) | CH §41 |
| S | safidrv.inf_arm64_ce591ef6da144422 | Samsung | ACPI\VEN_SAM&DEV_0701 → \_SB.SAFI | Samsung Firmware Interface (WMI/UEFI settings: battery life extender, BIOS options) | missing (no Linux counterpart) | notes/samsung-ec-drivers.md *(pending)* |
| S | samsungeventcontroller.inf_arm64_176d499e99d8e474 | Samsung | ACPI\SAM0426 → \_SB.SCAI; SAM0427/0428 | System event controller (hotkey/lid/power events to apps) | partial | notes/samsung-keyboard-drivers.md, notes/samsung-ec-drivers.md *(pending)* |
| S | samsungosdservice.inf_arm64_284663af7f983719 | Samsung | SWC\VEN_SAMS&PID_0906 | On-screen display for Fn keys | not needed (desktop OSD) | — |
| S! | samsungsensorservice.inf_arm64_f6c541e06f9a10b0 | Samsung | ACPI\VEN_SAMM&DEV_0215 → \_SB.SSS1 | Sensor service (HKLM ZDiffLimit, StableTimeSeconds: tilt/lap-detect policy) | missing | — |
| S | tpadhelper.inf_arm64_f60442f501c7abd8 | Samsung | HID\VEN_SSTP&DEV_0001&Col03 (\_SB.TCPD, i2c 0x40) | Touchpad helper (Fn+F5 toggle) | partial (software path OK, real key unconfirmed; CH §33b) | notes/samsung-keyboard-drivers.md *(pending)*; CH §33b |
| S | ucmem.inf_arm64_b5c091f7291f749d | Samsung | ACPI\VEN_SAM&DEV_0605 → \_SB.UCME | UCM (USB connector manager) client over the EC: USB-C role/PD/charging | missing | notes/typec-s2mm006-re.md, notes/samsung-ec-drivers.md *(pending)* |
| | ufnserialcomposite.inf_arm64_b7888123fd92123e | Qualcomm | USBFN\DIAG, MODEM, NMEA, TRACE | USB device-mode serial functions | not needed | — |
| S | unimbbcx.inf_arm64_073b06c05d0ce32b | Samsung | USB\MS_COMP_MBIM; QCOM0AD7 | Mobile broadband (MBIM) class driver | partial (ModemManager path, no SIM) | notes/modem-5g-analysis.md |
| S | vhidevent.inf_arm64_0befd460d0895c98 | Samsung | ACPI\VEN_SAMM&DEV_0901 → \_SB.SVBI | Virtual HID buttons/events | partial (some Fn keys silent) | notes/samsung-keyboard-drivers.md *(pending)* |
| | voiceclarityep_audio_component.inf_arm64_5df20bbc22c98fb9 | Microsoft | SWC\VEN_MSFT&AUDIO_EFFECTPACK_VOICECLARITY | Voice Clarity APO | not needed | — |
| S! | wlsar.inf_arm64_c54b1e265c941a52 | Samsung | ACPI\SAM0609 → \_SB.LED1.WSAR | Wireless SAR (UMDF) — antenna power back-off with grip sensor | missing (only matters for Wi-Fi/modem TX limits) | — |

## Samsung-specific packages (26)

a96t396_grip, appnodeenum, ec2, emuec, galaxybookdriver_hermes, gbexperiencecompdrv (x2), gbexperienceextdrv,
hermes3_paks, kbdhelper, lis2dlc12acceldevice, modemctrl, monitordriver_ss, paneldriver, safidrv,
samsungeventcontroller, samsungosdservice, samsungsensorservice, tpadhelper, ucmem, unimbbcx, vhidevent, wlsar,
plus Samsung-SKU Qualcomm packages: qcaucd_ss, qcaudminiport_ss, qcacsp_ss, qchwnled (SAMM IDs), qctreeextoem, dax3_ext_qc.

## Not yet analysed, worth a deeper look

1. **qchwnled7280** (`\_SB.LED1`, SAMM0612) — a PMIC hardware LED; likely the charge/status LED that CH §46 uses as
   evidence ("LED off"). Its HWNL package and the gate `\_SB.HWNL` say how Windows drives it. Power/charging.
2. **qcpmicapps7280** (`\_SB.PMAP`) — WLED fault retry, IBB/LAB (display bias) fault handling, flash current
   prediction. Display backlight / power.
3. **qcfgbcl7280** (`\_SB.BCL1`) — battery over-current / low-battery thresholds (OCPCurrent 10000, LowBattPercent 10).
   Power; README only touched its pin names.
4. **ucmem** (`\_SB.UCME`, SAM0605) — Samsung UCM client; USB-C role/charging. Covered only if the pending
   typec/EC notes include it (not mentioned anywhere in the repo yet).
5. **safidrv** (`\_SB.SAFI`) — Samsung firmware interface; likely holds battery-charge limit (85%) and similar
   settings. Charging; only mentioned by name so far.
6. **paneldriver** (`\_SB.SSPN`) — the DSDT device is known (TLMM 96, gpio47), the driver itself is not analysed:
   PanelManagerSvc + qdcmlib may carry refresh-rate/CABC/colour control. Display.
7. **samsungsensorservice** (`\_SB.SSS1`) + **a96t396_grip** (`\_SB.SAR1-3`) + **wlsar** (`\_SB.LED1.WSAR`) —
   sensors and RF SAR back-off; low priority unless Wi-Fi/modem TX power matters.
8. **monitordriver_ss** — panel EDID IDs (BOE07D3, BOE2092, BOE0868, AUO213D/203D/403D); quick way to confirm
   which panel this unit has. Display, cheap.
9. **dax3_ext_qc** — Dolby tuning for the Samsung speaker endpoint (`AUCD_DEV_0841_SUBSYS_C1B3144D`); may reveal
   speaker endpoint naming / channel layout. Audio, low priority.
