# Charge LED - analysis and plan (2026-09-27, desk + read-only laptop)

Status: analysis only. Nothing was written to the laptop and nothing was rebooted.

## Conclusion

The charge LED is the **PM8350C TRI-LED (RGB current sinks), driven through LPG channels 1-3**
(SPMI pmic@2, LPG 0xe800/0xe900/0xea00, TRILED block 0xef00). On Windows the driver is Qualcomm's
`qchwnled7280.sys` (`\_SB.LED1`, SAMM0612), and EmuEC only chooses the state.
Confidence: **about 80%**. The wiring of each channel to a colour is not yet known.

Linux never lights it for two reasons. No DT LED node exists, so nothing calls `triled_set()`. Also,
`leds-qcom-lpg` probe writes `TRI_LED_EN_CTL = 0` (lpg_init_triled, "Default all outputs to off"),
because the LPG is already bound for the backlight on channel 4. So even a colour left on by UEFI is
switched off at boot.

## Evidence

### Windows chain (DSDT = acpi-dump/DSDT_...SDM7280....dsl)
1. EmuEC.sys decides the policy. Its strings include `chkEMCBattStatus:: FULL Charged is LED Green on`
   (0x39f30), `ModifyRSOC::LED ON` (0x393c0) and `CheckBattChgLedControl::CHG_CHGWATT = %d` (0x3aa80).
2. EmuEC writes `EMEC.CHGS` (OpRegion field, DSDT:18719) and runs `EMEC.PLDR` (DSDT:18771-18798).
   PLDR clears LED1.LEDR bits 0xF0, then sets one bit: CHGS 0x05 gives 0x20, 0x11 gives 0x40,
   0x21 gives 0x10 and 0x40 gives 0x80.
3. `\_SB.LED1` (DSDT:19290-19368) is `_HID SAMM0612` and has **no _CRS**. `RLED` updates `LEDR` and
   runs `Notify(LED1,0x80)`. `GLED` returns LEDR. `GLBR` returns RGBB = 0x64/0x64/0x64, which is
   100% for each of R, G and B. The `HWNL` package (16 entries: 2,3,0x1F4,...) is the HwN config
   blob. `_PTS` sets LEDR=0 and `_WAK` sets LEDR=0x0104, so the LED is off in sleep. SAFI.SLED sets
   or clears bit 0x02, which comes from Samsung Settings.
4. qchwnled7280.sys (Qualcomm, "hwnled", HwN class extension `HwNClx`, pdb path
   `...\hwnled_SS\...`) evaluates `GLED` (0x140001d2c: `mov w1,#'GL'; movk #'ED'`) and HWNL.
   Its registry keys are `LEDRedBrightness`, `LEDGreenBrightness`, `LEDBlueBrightness`, `LedFlag`
   and `DisableHWAccess`. It uses the qcpep key `PxoPowerCollapseLedEnable`. It has no MMIO or
   GPIO resource, so it reaches the hardware through the Qualcomm PMIC stack. This is Qualcomm's
   PMIC RGB-LED notification driver. On SC7280, the only PMIC with an RGB TRI-LED is PM8350C
   (the LPG data in `leds-qcom-lpg.c` gives triled_base 0xef00 and channels 1-3 with masks
   BIT7/6/5).
5. The GPU panel XML already shows that Windows uses PM8350C LPG (bank 3 = backlight, bl-overlay.dtsi).
   This means the LPG block is wired on this board and channels 1-3 are free.

The mapping from LEDR bits to colours sits inside hwnled/HwNClx and is **not decoded**. From the
strings: charging lights the LED, full shows green, and the LED is off in S3. CHG_CHGWATT suggests
that the charger wattage (slow charger) changes the colour.

### Other candidates were checked and ruled out
- **TLMM gpio105**: EmuEC drives it only after a PS8743B mux mode change, when flag [G+0x1490]
  is set (typec-s2mm006-re.md:256). It is not on any LED path. Live: `gpio105: out high`,
  UNCLAIMED, while the LED is dark and the battery is Full. EmuEC writes no other GPIOs besides
  77/78 (PDIC reset/OM).
- **S2MM006**: no LED register is used in the EmuEC register map (typec-s2mm006-re.md).
- **BQ25710**: it has no STAT/LED pin (only CHRG_OK, PROCHOT and CMPOUT). The charger itself is ruled out.
- **Charger "CHG LED" on a Qualcomm PMIC**: this board has no Qualcomm charger (pmic_glink _STA=0).
  The TRILED "ATC" (auto trickle-charge LED) is a PM8350C function, but the Linux LPG driver has
  no ATC register for pm8350c (triled_has_atc_ctl false). Windows drives the LED explicitly.
- **DT**: no gpio-leds node exists and pm8350c_pwm has no LED child nodes (base DTS + bl-overlay).

### Read-only laptop checks (7.3.0-rc3-dirty, book3go-typec entry)
- `/sys/class/leds`: only the input and mmc LEDs, no LPG LED.
- `pwmchip0` = pmic@2 pwm, npwm 4. Only pwm-3 is requested ("backlight").
  - pwm-0 actual: disabled, period 1996093750 ns. pwm-2 actual: **enabled**, period 1996093750 ns.
    Firmware (UEFI/XBL) set up LPG channels 1 and 3 with a ~2 s period, which looks like a blink.
    This hints that those channels are the LED. The TRILED enable was then cleared by the lpg probe.
- The modules `leds_qcom_lpg`, `led_class_multicolor` and `qcom_pbs` are loaded. `CONFIG_LEDS_GPIO=y`.
- Power-supply triggers are available: `charger-online`, `sbs-10-000b-charging`,
  `-charging-or-full`, `-full`, `-charging-blink-full-solid` and
  **`sbs-10-000b-charging-orange-full-green`**. The last one matches Samsung's "full = green".
- Now: charger online=1, sbs STATUS=Full, capacity 100.
- TLMM: gpio19 in high (AC present, claimed), gpio77/78 out low (unclaimed), gpio105 out high (unclaimed).

## Plan

### Step 1: find which channel is which colour (one-shot boot, low risk)
The PWM sysfs cannot test this live, because `lpg_pwm_apply()` never touches TRILED_EN_CTL. Only
an LED class device calls `triled_set()`. Rebinding the LPG would kill the backlight. So
this step needs a DT change and one boot.

Add three separate LEDs to the -typec DTS (or bl-overlay.dtsi). All are off by default:
```dts
#include <dt-bindings/leds/common.h>
&pm8350c_pwm {
	led@1 { reg = <1>; color = <LED_COLOR_ID_RED>;   label = "book3go:ch1"; };
	led@2 { reg = <2>; color = <LED_COLOR_ID_GREEN>; label = "book3go:ch2"; };
	led@3 { reg = <3>; color = <LED_COLOR_ID_BLUE>;  label = "book3go:ch3"; };
};
```
(`#address-cells = <1>; #size-cells = <0>;` go on the pwm node. The backlight keeps `pwms = <&pm8350c_pwm 3 ...>`.
That is 0-based hwpwm 3 = LPG4 (0xeb00, no TRILED), so there is no conflict. `lpg_pwm_request` returns
-EBUSY only for channels that are in use as LEDs.)

After boot, write `echo 255 > /sys/class/leds/book3go:chN/brightness` once for each N. The user reports
the colour and position. Write 0 afterwards. Rollback = previous GRUB entry.
Risk: low. There are no I2C/EC writes. The only change is a PMIC current sink on SPMI regions the
driver already owns. The backlight channel is untouched.
Also check that the backlight and `pwm-3` still behave the same (`/sys/kernel/debug/pwm`).

### Step 2: the final node for the image
If channels 1 and 2 are red and green (the expected case), use:
```dts
&pm8350c_pwm {
	#address-cells = <1>;
	#size-cells = <0>;
	charge_led: multi-led {
		color = <LED_COLOR_ID_RGB>;
		function = LED_FUNCTION_CHARGING;
		linux,default-trigger = "sbs-10-000b-charging-orange-full-green";
		#address-cells = <1>;
		#size-cells = <0>;
		led@1 { reg = <1>; color = <LED_COLOR_ID_RED>; };
		led@2 { reg = <2>; color = <LED_COLOR_ID_GREEN>; };
		led@3 { reg = <3>; color = <LED_COLOR_ID_BLUE>; };
	};
};
```
Behaviour: orange while charging, green when full, off on battery. This is close to Samsung's
Windows behaviour. If the hardware is a single-colour LED, use a plain `led@N` with
`linux,default-trigger = "sbs-10-000b-charging-or-full"` (or `charger-online`).
The trigger name depends on the sbs device name (i2c-10 0x0b), which is stable as long as the
i2c bus numbering stays the same. As a fallback, a udev rule can write the trigger by
`/sys/class/power_supply/*` name.

No changes are needed in s2mm006 or the kernel. `LEDS_QCOM_LPG=m` and `LEDS_CLASS_MULTICOLOR=m` are
already built. Check that `leds-qcom-lpg` stays in the image (it already loads for the backlight).

Open items: the Windows colour for each CHGS state (not decoded). Blinking on error (CHGS 0x40, LEDR 0x80)
is not replicated; `charging-blink-full-solid` could be used instead if the user prefers.

## Step 1 run (2026-09-27)
- Test DTB = the default `...typec-spk3b-hdmiboot.dtb` (md5 4ed592be...) plus only `#address-cells/#size-cells` and
  led@1..3 (labels book3go:ch1..3) in the pm8350c pwm node. The decompile diff shows nothing else changed.
  Result: `/boot/dtbs/sc7280-samsung-galaxybook3go-modem-audio-rtc-typec-spk3b-hdmiboot-led.dtb` (md5 c92f787e...).
- One-shot GRUB entry `book3go-led` was appended to /etc/grub.d/43_book3go_test (backup /var/tmp/43_book3go_test.pre-led).
  saved_entry stays book3go-typec. The laptop booted it: the three LED devices exist (max 511), the backlight works (79).
- Scheduled by `/var/tmp/ledtest.sh` (unit b3g-ledtest, log /var/tmp/ledtest.log). Each channel is set to brightness
  128/511 for 10 s: ch1 at 12:58:00, ch2 at 12:58:30, ch3 at 12:59:00 (laptop clock). The user's colour observations are pending.

## Result (2026-09-27)
- Channel map confirmed by the user: ch1 = RED, ch2 = GREEN, ch3 = BLUE (all at the charge LED). Hypothesis confirmed.
- Default is now `book3go-chgled` (hdmiboot + multi-led, trigger sbs-10-000b-charging-orange-full-green). The user saw GREEN while Full.
- Boot quirk: the trigger's activate-time sync leaves the LED at 0 (cause not traced; possibly the sbs status read fails that early).
  A udev rule did not fix it at boot. The systemd oneshot `book3go-chgled.service` re-arms the trigger. CH §69.
- Observed by the user: Full = GREEN, unplugged = OFF, replugged = GREEN. Pending: orange while charging (checked when the battery drops).
- r111: merge the multi-led node into the main DTS (pm8350c_pwm, after bl-overlay), and ship the service (or fix the sync in the kernel).
