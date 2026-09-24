# Speaker: what the Windows driver export says (T29, 2026-09-27, analysis only)

Short answer: yes, the Windows drivers do name the speaker path, and none of our earlier tests used it.
Windows sends the speaker audio over the **LPASS LPI I2S1** pins (LPI gpio6 clock, gpio7 word-select, gpio9 data).
Before streaming it raises **SoC TLMM gpio81** (the amp enable), waits, and then muxes those three pins.
All our earlier tests used SoC MI2S1 (106-108) or MI2S2 (101-103), with gpio63 as the enable.
The ACPI-index reading of `ACDResources.bin` in CHANGES 41/H3 was wrong. Those numbers are LPI pin numbers.

Nothing was installed and the laptop was not touched. The drafts are staged in the repo (listed at the end).

## Evidence

### E1. ADCMResources.bin: the speaker power sequence
File: `driver_export/qcacsp_ss7280.inf_arm64_0079a7227a66f1c5/ADCMResources.bin`. This is the PEP "AeoB" blob for `\_SB.ADSP.ADCM` (offset 0x20).
It was decoded with a small parser: each TLMMGPIO entry has 8 u64 fields.
The field order was inferred from the entries themselves: `[pin, value, function, dir(1=out), pull, drive, ?, is_LPI]`.

Component 1:

| off | PSTATE | entry | meaning |
|---|---|---|---|
| 0x188 | 0 (on) | TLMMGPIO `[81,1,0,1,0,0,0,0]` | **SoC TLMM gpio81**, gpio function, output, **HIGH** (is_LPI=0) |
| 0x1fd | 0 | DELAY `[1]` | wait |
| 0x21b | 0 | TLMMGPIO `[9,1,2,1,0,0,0,1]` | LPI gpio9, function 2, out |
| 0x290 | 0 | TLMMGPIO `[6,1,2,1,0,0,0,1]` | LPI gpio6, function 2, out |
| 0x305 | 0 | TLMMGPIO `[7,1,2,1,0,0,0,1]` | LPI gpio7, function 2, out |
| 0x395/0x40a/0x47f | 1 (off) | `[9/6/7,0,2,0,1,...]` | same pins, input with pull-down |
| 0x4f4 | 1 | DELAY `[1]` | |
| 0x512 | 1 | TLMMGPIO `[81,0,0,1,1,0,0,0]` | gpio81 **LOW**, pull-down |

The LPI function table (`pinctrl-sc7280-lpass-lpi.c:88-91`) gives the meaning of function 2 on these pins:
gpio6 = `i2s1_clk`, gpio7 = `i2s1_ws`, gpio9 = `i2s1_data`. gpio8, the other `i2s1_data` pin, is never touched.
All three pins are outputs, so this is **I2S playback with the SoC as clock master**: the shape of an I2S amp with one enable pin (MAX98357A-class).

### E2. ACDResources.bin: numbers are LPI pins, not ACPI indices
File: `qcaucd_ss7280.inf_arm64_46a9cbc4d0d9b64e/ACDResources.bin`, PEP for `\_SB.ADSP.ADCM.AUCD`.

| off | pins, function | LPI meaning |
|---|---|---|
| 0x60f-0x76e | 0,1,2,14 f1 | swr_tx_clk/data (WCD TX SoundWire). This matches the live pinmux exactly, including pin 14 |
| 0xb0b-0xbf5 | 3,4,5 f1 | swr_rx_clk/data (WCD RX SoundWire) |
| 0xf1d/0xf92 | 10,11 f2 (sleep f1) | wsa_swr_clk/data |
| 0x13cd/0x1442 | 12 out, 13 in, f1 | **dmic3_clk / dmic3_data** |
| 0x266 | LDO17_B 1.8 V | |
| 0x1802 | LDO2_C 1.8 V | |

A known-good cross-check proves these are pin numbers: the SoundWire pins match `evidence/r110-live/results/3-094946/67-pinmux-pins.txt:5-19` one for one.

### E3. acdb_cal.acdb: calibration database
File: `qcacsp_ss7280.../acdb_cal.acdb`. The module IDs were searched as little-endian u32 values; the IDs come from `audioreach.h`.

| module | hits |
|---|---|
| I2S_SINK 0x0700100A | **17** (first at 0x11a35, instance id 0x4b25) |
| I2S_SOURCE | 0 |
| CODEC_DMA_SINK | 16 (WCD RX path) |
| CODEC_DMA_SOURCE | 25 |
| SPEAKER_PROTECTION / _VI | **0** |

`PARAM_ID_I2S_INTF_CFG` appears only once, in the MTDE tag table at 0xf795, for instance 0x4b25. The interface number is set by the driver at run time; it is not stored in the database.
So the playback graphs end in an I2S sink. There is no feedback or speaker protection, which rules out a smart amp.
The speaker-protection strings in `qcadcm7280.sys` / `qcaudminiport7280.sys` are generic Qualcomm code with no module behind them.

### E4. Miniport INF
File: `qcaudminiport_ss7280.inf`.
- Lines 554-569, TopologySpeaker: `UseInternalCodec=1`, 48000 Hz / 16 bit / 2 ch, EpLocnMask 3 (stereo).
- Lines 519-520: SpeakerProtection keys only (cool-down timer).
- No amp vendor names anywhere: WSA/TFA/CS35/AW88/TAS/RT13/MAX98/SSM all return 0 hits.
- The `workspaceFile.qwsp` file is encrypted and was not usable.

### E5. Which Linux port LPI I2S1 corresponds to
- `qcm6490-fairphone-fp5.dts:1272-1293` (same SoC): `pinctrl-0 = <&lpass_i2s1_active>` together with `QUINARY_MI2S_RX`.
- The AudioReach tplg for QCS6490 RubikPi3 uses `LPAIF_INTF_TYPE_LPAIF, I2S_INTF_TYPE_QUINARY`.
- The bit clock is `LPASS_CLK_ID_QUI_MI2S_IBIT` (12).
- Patch 0009 already covers `QUINARY_MI2S_RX` (the `sc8280xp.c:260` case).

### E6. Current Linux state that blocks this path
- `qcs6490-audioreach.dtsi:60` gives the VA macro the pins LPI 6/7/8/9 as dmic1/dmic2.
- The live pinmux shows them claimed by `3370000.codec` (67-pinmux-pins.txt:11-14).
- So the I2S1 pins are currently DMIC pins. This alone makes any speaker attempt on I2S1 impossible without a DT change.
- Side finding: Windows puts the DMIC on LPI 12/13 (dmic3). That fits T16 ("all four mics read 0"). It is a lead for the mic work, not tested.
- gpio81 is UNCLAIMED, `out low func0` (69-gpio.txt:114). r110 `pintest.sh` raised it once. At that time no I2S data was going out on LPI I2S1, so that silence tells us nothing about gpio81.

### E7. WSA / SoundWire (task point 3)
- In our DT, `lpass_wsa_macro` (0x3240000) and `swr2` (0x3250000) are **disabled**.
- Enabled: swr0 = RX (3210000) and swr1 = TX (3230000).
- The INF has one SoundWire slave type (WCD) and no WSA interrupt.
- ACD component 7 does mux LPI 10/11 to wsa_swr, but E6 of r110 found them idle with pull-down, and the ACDB has no WSA codec-DMA-only speaker graph that we can identify.
- Conclusion: the WSA path is unlikely. It is kept as fallback C only.

## Most likely speaker path
MultiMedia1 → QUINARY_MI2S_RX (LPI I2S1, 48k/16/2ch, SoC master) → LPI gpio6 BCLK / gpio7 WS / gpio9 DATA → I2S amp(s).
The amp enable is TLMM gpio81, active high.

## Test plan (needs the user's go; nothing installed)

Staged:

| file | what | md5 |
|---|---|---|
| `spk3-overlay.dtsi` | amp node `maxim,max98360a` with `sdmode-gpios = <&tlmm 81>`; LPI i2s1 state on 6/7/9; VA macro pins moved to dmic3 12/13; `dai@7f` QUI_MI2S_IBIT bclk; dai-link on QUINARY_MI2S_RX | |
| `sc7280-samsung-galaxybook3go-modem-audio-rtc-spk3.dts` | modem-audio-rtc + spk3 | |
| `evidence/t29-draft/sc7280-samsung-galaxybook3go-modem-audio-rtc-spk3.dtb` | built in the container | 283773420e0585359a741990fdffa054 |
| `topology-src/B3G-SPK-LPI.m4` | B3G-SPK.m4 + QUINARY graph (iid 0x4014 / mod 0x6140), `SPK_SD_LINE` default SD1 | |
| `topology-src/SC7280-GalaxyBook3Go-tplg.lpiA-SD1.bin` | variant A | 53264c17c569c4fc114f3011d003b94f |
| `topology-src/SC7280-GalaxyBook3Go-tplg.lpiB-SD0.bin` | variant B (`-DSPK_SD_LINE=SD_LINE_IDX_I2S_SD0`) | 722c748749c99a2d492cafc58bc78524 |

Build checks:
- DT: the same cpp+dtc run reproduces the installed spk2 DTB (abafcdf6...) byte for byte. The label-level diff spk2 → spk3 is only the items listed above.
- tplg: the quinary module tuples read `HW_IF_TYPE 0, HW_IF_IDX 4, SD_LINE_IDX 2` (variant A). The A→B diff is that single token. The alsatplg "undefined sink widget" warnings also appear for the existing graphs.

Pins and approvals. Only pins resolved from Windows evidence are used:

| pin | action | source | approval |
|---|---|---|---|
| TLMM gpio81 | driven HIGH by max98357a sdmode during playback | E1 0x188 | **APPROVAL** (covered by "스피커시험해도돼"; Windows-evidenced) |
| LPI gpio6/7/9 | muxed to i2s1_clk/ws/data (outputs) | E1 0x21b-0x305 | **APPROVAL** (Windows-evidenced) |
| LPI gpio12/13 | muxed to dmic3 (VA macro) | E2 0x13cd | **APPROVAL** (Windows-evidenced) |
| LPI gpio8 | variant B only: add `i2s1_data` | FP5 upstream only, NOT Windows | **separate explicit approval** |

Steps:
1. Install, as done for spk2:
   - DTB → `/boot/dtbs/`.
   - tplg A → `/usr/lib/firmware/book3go-spk3/qcom/qcs6490/SC7280-GalaxyBook3Go-tplg.bin`.
   - A grub entry `book3go-spk3` with `firmware_class.path=/usr/lib/firmware/book3go-spk3`.
   - The patch-0009 module (updates/sound) is already installed.
2. Boot spk3. Check before playing:
   - `pinmux-pins`: lpass pins 6/7/9 = i2s1_* (sound), 12/13 = dmic3 (3370000.codec), 8 UNCLAIMED; tlmm 81 = audio-codec-spk-lpi.
   - No probe deferral for the card.
3. Play: `amixer cset name='QUINARY_MI2S_RX Audio Mixer MultiMedia1' 1`, then a 2-minute tone on hw:0,0 at 48k S16 2ch.
   Expect:
   - no DSP error 1001006;
   - `LPASS_CLK_ID_QUI_MI2S_IBIT` enable 1 at 1536000 during tones;
   - gpio81 high during tones and low between them.
   Then the user listens.
4. If A is silent with steps 2-3 clean:
   - Variant B: tplg B plus gpio8 added to `data-pins` (needs approval, see the table above).
   - Then try swapping the channel count/format to S32_LE (RubikPi3 uses S32).
5. Fallback C, only if A and B are silent: enable `lpass_wsa_macro` and `swr2` and look for enumerated slaves (read-only). Do not toggle any unknown SD_N pin.

Stop conditions:
- Any 1001006 error, a card that fails to probe, or pinmux showing LPI 6/7/9 owned by something else: stop and report.
- Do not touch gpio102/104, PMIC pins, or pins that are not in the table above.
