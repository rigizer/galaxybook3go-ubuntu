# Samsung EC / power / sensor drivers — static analysis (2026-09-27)

Static, read-only analysis of the Windows driver export (`driver_export/`) and the DSDT
(`acpi-dump/DSDT_DSDT_QCOMM__SDM7280__00000003_00000000.dsl`, cited as `DSDT:<line>`).
The laptop was not touched. MSDM/DPP files were not opened. EmuEC.sys was read for strings only,
to cross-reference (it is owned by the EmuEC agent); keyboard/HID drivers were not analysed.

Board `_SUB` = C1B3144D (Hermes2). String offsets are file offsets in the named binary.

## 0. The big picture (read this first)

Linux on this machine boots from **DT, not ACPI**, so no AML runs. Every "handshake" in the DSDT
(`SDLS`, `OPID`, `GCAP`, `_REG`, `NTCA`, `DSBB/DSBE`, `PLDR`, `CBLN`) is plumbing **between Windows
drivers and AML**. None of it reaches hardware on its own. The hardware-facing parts are:

| Windows piece | HID / ACPI node | What it really talks to | Linux today |
|---|---|---|---|
| EmuEC.sys | SAM0604 `\_SB.EMEC` | BQ25710 charger, SBS battery, S2MM006 PD, PS8743B mux (EmuEC agent's scope) | sbs-battery, gpio-charger |
| **EC2.sys** | SAM060B `\_SB.ECTC` (+SSEC0002) | **Hotkey/OSD microcontroller at i2c14 (QUP a98000) addr 0x62**, IRQ TLMM gpio43 | nothing (bus enabled, 0x62 seen in scan, unclaimed) |
| SamsungEventController.sys | SAM0426 `\_SB.SCAI` | ACPI only (relays `Notify(SCAI,x)` to user mode) | not needed |
| **SafiDrv.sys** + SafiService.exe + Samsung.Firmware.dll | SAM0701 `\_SB.SAFI`, WMI `\_SB.AMW0` | ACPI op-region 0x9F handler; SABI commands; forwards battery commands to EmuEC by IOCTL; UEFI variables | nothing |
| A96T396_GRIP.dll (UMDF) | SAMM0210 `\_SB.SAR1..3` | ABOV A96T396 capacitive grip sensors on I2C | nothing |
| SamsungSensorService.exe | SAMM0215 `\_SB.SSS1` | user-mode policy: grip + accel -> SAR mode | not needed |
| (in-box) | PNP0C0D `\_SB.LID0` | TLMM gpio35 | **done** (gpio-keys SW_LID) |
| (in-box) | ACC1 SAMM0214 | LIS2DS12 at i2c4 0x1D | **done** (st,lis2ds12) |

## 1. Battery protection / charge limit ("Battery Life Extender")

**How it is set on Windows — it is an EmuEC software decision, not an EC register and not a
charger-IC mode.**

Chain (each link is evidenced):

1. Samsung Settings app -> WMI `\_SB.AMW0.WM00` (`DSDT:18524`) or `\_SB.SCAI.CSFI` (`DSDT:19121`)
   -> `\_SB.SAFI.DSBB` (`DSDT:18398`): writes the 21-byte SABI buffer `SABB` (168 bits, op-region
   0x9F, `DSDT:18352-18357`), `Notify(\_SB.SAFI, 0x87)`, then **waits up to 60 s** on `DSEV`
   until the driver calls `DSBE`.
2. SafiDrv.sys handles op-region 0x9F and the notify (`RegisterOpRegionHandler` import;
   method names `DSBE`, `GCAP`, `OPID`, … in the binary). SafiService.exe forwards battery SABI
   commands to EmuEC: `IOCTL_EMUEC_SABI_COMMAND_7A` (SafiService.exe 0x88b8),
   `IOCTL_EMUEC_SABI_COMMAND_4F` (0x8bea), `IOCTL_SAFIDRV_PROCESS_SABI_COMMAND` (0x89f7).
   SABI 0x7A is the Samsung "power management" command group (same number the x86
   samsung-galaxybook driver uses for battery charge control).
3. Samsung.Firmware.dll names the feature: `SetBatteryLifeExtender` (0x3c23e),
   `GetBatteryLifeExtender`, `GetBatteryLifeExtenderCapability`, `SaveBatteryChargingFlagsUEFI`
   (0x3fca5), `RestoreBatteryChargingFlags`. UEFI variables in vendor GUID
   `{5AF56F53-985C-47D5-920C-F1C531D06852}`: `SkipUEFIChargingMode`, `SecBattEmulationFlag`,
   `SecBattLearnModeFlag` (0x160a4-0x16288).
4. EmuEC.sys implements it in software: `Change BattLife Extension option(%d).` (0x3ac98),
   `checkBattStatus::ExtSetFull =%d, BattExtStat =%d,IDX_CAP=%d` (0x398d0),
   `CheckParkingMode::cap = %d ,ExtSetFull= %d` (0x3a5a0), `battTrickleCharge:: … recharging`
   (0x39c68). i.e. EmuEC watches the gauge capacity and stops/restarts charging itself via BQ25710
   commands (`CMD_CHG_CUR`, `CMD_CHG_OPT1/3`).

The only "full/limit" flag the firmware exposes is `\_SB.EMEC.CHST` bit 3, which `_BST` logs as
`"LIMIT"` (`DSDT:1056-1060`). That is a status bit EmuEC produces, not a control.

**Enabled by default?** Not determinable statically. The option is persisted by the Samsung
software (UEFI-variable path above); no default value is in any binary string. A read-only
check on the laptop would settle it (proposal P1).

**Does it explain "charging stops" / "LED off" / "not recognised after replug" on Linux?**
No — not directly. Under Linux EmuEC is absent, so the extender logic **cannot run at all**; nothing
in Linux is capping the charge at 85/80 %. What *is* true is the converse: with no EmuEC, nobody
services the BQ25710. Two consequences worth giving to the EmuEC agent (sent):

- BQ25710 has a host watchdog (ChargeOption0 WDTMR_ADJ, datasheet default ~175 s). When it expires
  without a host write, the charger resets ChargeCurrent to 0 and stops charging. An intermittent
  stop that later "comes back" (as seen 07:25 today: online=1, +260 mA at 91 %) fits a charger
  running on whatever state firmware/boot left it in, not a SOC cap. **Unverified here — needs
  EmuEC-side confirmation from the register dump.**
- The charge LED is driven by EmuEC policy (`chkEMCBattStatus:: FULL Charged is LED Green on`
  0x39f30, `ModifyRSOC::LED ON` 0x393c0, `CheckBattChgLedControl` 0x3aa80; AML side `EMEC.PLDR`
  -> `LED1.RLED` `DSDT:18819-18841`, `LED1` = SAMM0612 `DSDT:19290`). No SAMM0612 driver is in the
  export. LED off under Linux is expected until something drives it.

AC presence under Windows: `ADP1._PSR` returns `EMEC.STYP == 1` (`DSDT:957-973`) — again EmuEC data.

## 2. Fan, thermal, performance modes

- **No fan.** No `PNP0C0B`/`_FAN`/`_FST`/`_FPS` in the DSDT (only unrelated "INIT_FSTATE" strings).
  `SabiFnGet/SetCurrentFanControlModeAndSpeedLevel` in Samsung.Firmware.dll (0x3fc31/0x3fc5d) is a
  shared library across models; nothing on this board implements it.
- **Thermal is 100 % Qualcomm.** Zones TZ0-TZ99, TZ31-33, TZ51-59 all carry `QCOM0A58/0AC8/0AC9/
  0ACB/0A5A/04C0/0A5F/0A61/0A63` HIDs, passive only (`_PSV`, `_TC1`, `_TSP`, `_CRT`), sensors via
  PEP0/ADC (`DSDT:20404-21900`). TZ51 targets `\_SB.MPA` (modem PA). No Samsung EC thermal input.
  Linux: upstream sc7280 tsens + thermal zones already cover this; nothing Samsung to add.
- **Performance modes (Silent/Optimized/Performance):** not found. No string `Silent`,
  `PerformanceMode`, `Optimized` in EC2, SafiDrv, SafiService, Samsung.Firmware.dll,
  GalaxyBookService or the sensor service. There is no fan to drive and no EC power-limit call;
  on this SC7280 model the Samsung app has nothing to send. Linux equivalent: cpufreq governor /
  power-profiles-daemon — pure config.
- Battery current limiting (`qcfgbcl7280`, `\_SB.BCL1`): INF sets `BCLCapability=1` (VPH_PWR BCL
  only), `OCPCurrent=10000`, level notifications at 70/80 %. Notification-only throttling; it does
  not stop charging.

## 3. Sensors

| Sensor | ACPI node | Bus / address | IRQ (TLMM) | Protocol / chip | Linux status |
|---|---|---|---|---|---|
| Lid | `LID0` PNP0C0D `DSDT:18073` | GPIO | gpio35 read (`LIDR` `DSDT:14570-14581`), event pin 0x140 in `GIO0._AEI` (`DSDT:14674-14680`) | plain GPIO | done (gpio-keys SW_LID) |
| Accelerometer | `ACC1` SAMM0214 `DSDT:18021` | I2C5 = QUP 0x990000 (Linux i2c4), 0x1D, 400 kHz | gpio54, level, active-low, wake | ST LIS2DS12 | done (st,lis2ds12) |
| "Hinge"/posture | `SSS1` SAMM0215 `DSDT:18012` | none (depends on ACC1) | — | user-mode service: Z-axis delta (`ZDiffLimit`=0x14, `StableTimeSeconds`=0x14, `PrepareExitCount`=2 in INF) | no driver needed |
| Grip SAR1 | `SAR1` SAMM0210 `DSDT:17760` | IC10 = QUP 0xA84000 (Linux i2c9), **0x20**, 400 kHz | gpio34, level-low, wake | ABOV **A96T396** (INF `a96t396_grip.inf`, UMDF DLL) | none |
| Grip SAR2 | `SAR2` `DSDT:17844` | I2C3 = QUP 0x98C000 (Linux i2c3), **0x20** | gpio7, level-low | A96T396 | none |
| Grip SAR3 | `SAR3` `DSDT:17928` | I2C3 (Linux i2c3), **0x21** | gpio68, level-low | A96T396 | none |
| ALS | — | not in DSDT | — | SamsungSensorService only warns "No ALS sensor found" | none (no hardware evidence) |
| Modem PA temp | `TZ51` -> `\_SB.MPA` | Qualcomm | — | QC thermal (TZ51 QCOM04C0) | via modem/QMI thermal |

Grip `_DSM` UUID `b3caf031-01a5-49df-ab97-73c1994c5f4e` (`DSDT:17791`): func0 -> 0x0F, func1 -> 64-byte
config (`09 10 FF…`), func2 -> 1, func3 -> 2. The sensor service combines grip (ch1/ch2) and the
accelerometer to pick a SAR back-off mode for WWAN/WLAN (`SAR Unknown Condition . zDiff=…`).
There is **no upstream Linux A96T396 driver**; it only matters for RF SAR back-off.

## 4. OS actions at boot/resume

**EC2 (i2c14 0x62) — the only Samsung microcontroller besides EmuEC's chips.** Disassembly of EC2.sys:

- Interrupt-driven. On IRQ it does a plain 12-byte I2C read (no register write first;
  `WdfMemoryCreatePreallocated(len=0xc)` then SPB read, EC2.sys VA 0x140002c80..0x140002d08).
- Frame: `byte0 = type`, `byte1 = payload length`, `byte2 = code`, `byte3 = state`
  (VA 0x1400038c4..0x1400038d8). Only `type == 1` is handled (VA 0x140001b1c).
- Codes seen in the dispatcher (VA 0x140001b30..): 0x01 (toggle "FS01", registry
  `SAMSUNG\OSD\…`), 0x05 (toggle state), 0x09 ("toggleFS09"), 0x0B -> `NTCA(0x40)`,
  0x20/0x21/0x22 remapped to rows 0x0D/0x0E/0x0F (0x22 -> `NTCA(0x74)`); CapsLock/FnLock/
  RMONITOR/CAMERA/SAMSUNGSETTINGS registry keys. `NTCA` only does `Notify(\_SB.SCAI, x)` for the
  Samsung OSD service (`DSDT:18230-18238`).
- A VHF **power button** device exists in EC2 but is only created by test IOCTLs
  (`IOCTL_TEST_CREATE_POWERBUTTON`); the real power button is `POWR1234`/PNP0C40 (in-box).
- **Writes to the EC2 micro are only two kinds:** `[0x06, hi, lo]` = battery trip point, from the
  `MCU1` op-region write to `BTPT` (VA 0x140001a88..0x140001ab0, driven by `BATC._BTP` ->
  `ECTC.SBTP`, `DSDT:1074-1087`, `18240-18256`), and `[0x0C, id, val]` = debug log level
  (`IOCTL_SET_ECLOG`). **No "OS ready", OS-type or hotkey-enable write exists.**

**SamsungEventController** evaluates `SDLS` (sets `SCAI.DVLD`, gating `NTCA` notifications),
`SETM`, `CSFI` — all AML-internal. **SafiDrv** evaluates `OPID GCAP PCAP GUCN GLID PLID SHIC GHIC
TRSD CHTY SLED DSBE` — also AML-internal.

**Q21/Q22 (display HPD) are effectively dead code in this DSDT.** They are dispatched only from
`\_SB.IC11.EAPQ` (`DSDT:15555-15605`), whose only caller is `\_SB.IC11.INTR` (`DSDT:15722-15731`:
reads `CMD5` from the device at IC11 = Linux i2c10, addr 0x76, then dispatches). Nothing in the
DSDT calls `INTR`, and no exported Samsung driver (EmuEC, EC2, SafiDrv, SamsungEventController)
contains the name `INTR`. It is the Qualcomm reference "EC at IC11 0x76" template (the same 0x76
whose UCSI `_STA` is 0, see T32). The live
HPD path on this board is EmuEC -> `EMEC.HPDN` -> `Notify(\_SB.UCS0, 0xA0)` (`DSDT:18813-18816`) and
`EMEC.CBLN` (`DSDT:18797-18808`), with state in the EMEC op-region `CCST/HPDS/PINA/MUXV/HIRQ`
(`DSDT:18770-18785`). So a missing Linux handshake does **not** explain the HPD or AC failures; both
depend on reimplementing EmuEC's PD/mux/charger logic (EmuEC agent).

`GIO0._EVT` pins that matter (`DSDT:14674-14705`): 0x140 lid, 0x63/0x64 -> `Notify(EMEC,0x91/0x90)`
(EmuEC async events), 0x180 -> `Notify(EMEC,0x81)` (battery trip). The last three are EmuEC inputs.

## 5. Linux implementation proposals

| # | Proposal | Image impact | Safe to try? |
|---|---|---|---|
| P1 | Read-only: list `/sys/firmware/efi/efivars/*-5af56f53-985c-47d5-920c-f1c531d06852` (names + hexdump) to see the stored Samsung battery flags; look for a life-extender flag and its value | none (diagnostic, collector section) | **Yes** — read-only efivars. Do not write. |
| P2 | Charger/limit: implement charge-limit in the **BQ25710 driver the EmuEC agent is building** (ChargeCurrent 0 above `charge_control_end_threshold`, restore below start threshold) and **service the BQ25710 watchdog** (or disable WDTMR via ChargeOption0). Expose standard `charge_control_*` sysfs | kernel driver + DT | Needs EmuEC agent; I2C writes to the charger -> within the user's safety limits only |
| P3 | EC2 hotkey driver: small i2c driver for `samsung,book3go-ec2` at i2c14 0x62, IRQ gpio43 (level-low per `_CRS` `DSDT:18206-18218`), read 12 bytes per IRQ, map codes 0x01/0x05/0x09/0x0B/0x20-0x22 to input keys. First step read-only: capture frames while the user presses Fn keys (T31 found F9/FnLock arrive on the keyboard HID report 5 — check whether EC2 also fires, to avoid duplicating the HID agent's work) | new driver + DT node | Reading the frame is safe (the chip pushes it on IRQ); do not write 0x06/0x0C. Coordinate with the keyboard/HID agent |
| P4 | Grip sensors A96T396 (i2c9 0x20, i2c3 0x20/0x21): leave undeclared. Only value is RF SAR back-off; no upstream driver; wrong writes can change thresholds | none | Read-only `i2cdetect -r` on i2c3/i2c9 is safe to confirm presence; nothing else |
| P5 | Performance modes: none in firmware. Use `power-profiles-daemon` or cpufreq governor defaults | config | Yes |
| P6 | Thermal: keep upstream QC tsens zones; nothing Samsung-specific | none | — |
| P7 | Do **not** chase Q21/Q22 or an "OS-ready" handshake — none exists in EC2/SAFI/SCAI | — | — |

Note: the x86 mainline `samsung-galaxybook` driver (SCAI/CSFI, SABI) does not apply here. On this
board `CSFI` just forwards to `SAFI.DSBB`, which waits for SafiDrv; under DT boot there is no AML
and no SafiDrv, so the SABI path has no Linux endpoint. Battery settings must live in the charger
driver (P2).

## 6. Update 2026-10-25 21:37 KST (see notes/samsung-ec-linux-plan.md)

- Charge limit: EmuEC `CheckParkingMode` (fcn VA 0x140029790) compares gauge capacity with a variable
  set point `ExtSetFull` (ctx+0xca8, ignored if <=0x14) and resumes charging below ExtSetFull-1.
  P2 no longer needs a new charger driver: s2mm006 `charger_watchdog()` already owns BQ25710/SBS.
- Grip A96T396_GRIP.dll: only I2C write is reg 0x09 = 0x20 / 0x10 (enable/disable); reads 0x06,
  0x07, 0xF0, 0xAC(5). Also reads the qcauddev `AMPStatus` registry value and UEFI vars in the
  Samsung GUID. Built from the SC8280XP (8cx gen3) Samsung tree.
