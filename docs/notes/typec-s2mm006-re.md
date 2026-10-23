# S2MM006 / PS8743B / BQ25710 - static RE of EmuEC.sys (SAM0604), 2026-09-27

Source: driver_export/emuec.inf_arm64_b086199564eb25d3/EmuEC.sys (ARM64 PE, base 0x140000000).
Tools: radare2 5.5 in kernelbuild (project `emuec`) and, after Docker crashed (host commit exhausted, AppXSvc ~12.8 GB private), a local capstone/pefile script (scratchpad emu.py). Static only; nothing is verified on hardware yet.

## Topology (EMEC _CRS decoded + EmuEC logical target table @0x140047470)
| logical | _CRS res | bus | addr | Linux | role |
|---|---|---|---|---|---|
| 0 | 0 | I2C2 (0x984000, QUP0 SE1) | 0x33 | i2c-1 | S2MM006 PDIC port 0 |
| 1 | 1 | I2C2 | 0x14 | i2c-1 | unknown; EmuEC never addresses it |
| 2 | 2 | IC11 | 0x09 | i2c-10 | BQ25710 charger |
| 3 | 3 | IC11 | 0x0b | i2c-10 | SBS gauge |
| 5 | 4 | I2C4 (0x98c000, QUP0 SE3) | 0x33 | i2c-3 | S2MM006 PDIC port 1 |
| 6 | 5 | I2C4 | 0x14 | i2c-3 | unknown, unused |
| 8 | 6 | I2C9 | 0x10 | i2c-8 (a80000) | PS8743B mux, port 1 only -> port 1 is the DP (right) port |
| 9 | 7 | IC14 | 0x2c | i2c-14 | other |

GPIO logical -> TLMM (table @0x140047b00, GpioIo resources in _CRS order): L0x00=141, L0x22=77, L0x08=71, L0x09=140, L0x1b=75, L0x23=78, L0x0e=72, L0x11=15, L0x14=18, L0x13=59, L0x26=102, L0x06=19 (AC present; matches Linux gpio-charger), L0x07=61. The ordering is inferred; gpio19=AC corroborates it.
GPIO writes in EmuEC: only L0x22 (gpio77) and L0x23 (gpio78), which are the PDIC OM/reset pulses (fcn.140032010). Also gpio105 is driven high on DFP after a mux mode change, when a flag is set (purpose unknown).
Interrupt GpioInts are 768/640 (port 0) and 832/704 (port 1), an undecoded number space. The driver polls instead.

## Charger power-path "switch pin": NOT a SoC GPIO
The "C-Switch"/AllConsumerPathOn switch is a PDIC register: fcn.140033e18 writes PDIC 0x004E = 0x00 (all off), 0x12 (consumer on) or 0x09 (provider on), then verifies it by reading 0x001C (bit0 provider, bit1 consumer, bit2 discharging; fcn.140033ca0). There is no TLMM GPIO in that path, so the pin-pulse test was not run (and gpio77/78 are PDIC reset lines, which were excluded anyway).
Coordinator/other-agent lead: the BQ25710 has a 175 s watchdog. EmuEC's RefreshCharger rewrites 0x15/0x14 every 30 calls, which keeps it fed. With no host driver, a watchdog expiry could zero ChargeCurrent, which would explain the intermittent stops.

# S2MM006 PDIC register map as used by EmuEC.sys (static RE)

The port's handle byte `[ctx+0x1e0]` holds the port number: port 0 uses I2C target 0 and port 1 uses target 5. Every PDIC access writes a **16-bit big-endian register address** and then moves the data. There is no 8-bit PDIC access anywhere.

## 1. Primitives
| fn | meaning | evidence |
|---|---|---|
| fcn.140031d70(port, reg16, buf) | read **1 byte** at reg16 (calls 140006940 with len=1). Port 0 maps to target 0, port 1 to target 5, anything else to an uninitialised value (driver bug). Returns -1 on error | 140031d9c `mov w3,#1`; 140031da4 |
| fcn.140031e08(port, reg16, buf, len) | read **len** bytes, auto-incrementing (used for the 32-byte PDO/VDM windows) | 140031e3c |
| fcn.140031ea0(port, reg16, buf) | write 1 byte | 140031ed4 |
| fcn.140031f38(port, reg16, buf, len) | write len bytes | 140031f6c |
| fcn.140031fd0(port) | "wake" step: 5 dummy reads of reg 0x01. It runs before init, version reads and om_reset | 140031fe4..ffc |
| fcn.1400341b8 / fcn.140034118 | MUIC-side copies of the same code (same targets 0/5): read 1 byte / write 1 byte to **0x2E** | 1400341ec, 140034148 |

Multi-byte buffers are little-endian 32-bit words (PD objects are read as `ldr w`).

## 2. Register table
| addr | w | R/W | meaning | evidence |
|---|---|---|---|---|
| 0x00 | 1 | R | HW_VER bits2:0, HW_VENDERID bits7:3 | 140033a68, aa8/ad0 |
| 0x01 | 1 | R | FW_VER (main FW). Also the dummy-read wake register | 140033a78, 140031fec |
| 0x02 | 1 | R/W1C | **BC_INT** (irq byte 0). bit5 = boot-up/init done (also SYS_MSG irq), bit0 = VBUS detect change, bit1 = flag at muic+0x24 (meaning unknown), bit3 = charger-type detect done | 14002dac0 `tbnz w5,#5`; 140034a40..a98 |
| 0x03 | 1 | R/W1C | **CC_INT**. bit2 attach/detach change, bit3 Rp-current change, bit4 CC status change, bit6 VBUS/VCONN source status (see 0x12 bit2) | 140033310/33f8/349c/35d4 |
| 0x04 | 1 | R/W1C | **PD_INT**. bit0 PdMessage, bit1 PsReady, bit2 DataRole change, bit3 PowerRole change, bit4 VconnRole | 140033660..74 log decode |
| 0x05 | 1 | R/W1C | **FACTORY_INT**. bit0 RID change, bit1 UID/2nd RID change, bit2 factory mode, bit3 factory wakeup | 140032e24..f10 |
| 0x06 | 1 | R/W1C | **PROTECTION_INT**. bit1 OCP, bit2 OVP, bit3 water/dry, bit4 USB killer, bit5 reset done | 140032fb4..3322a8 |
| 0x07 | 1 | R/W1C | **PD_INT2**. bit0 AlternateMode event (details in 0x1A) | 1400337dc |
| 0x0E | 1 | R | BC_STATUS0. bit0 = VBUS detected. bits3:1 = charger type: 0 none, 1 (val 2) SDP_1P8S, 2 (val 4) USB/SDP, 3 (val 6) CDP, 4 (val 8) DCP, others "other" | 1400322a4, 140034868, 140034538.. |
| 0x0F | 1 | R | BC_STATUS1 (read into muic+0x19; not decoded) | 140034454 |
| 0x10 | 1 | R | BC_STATUS2 / SYS_MESSAGE in bits7:4. In the irq, if BC_INT bit5 is set and (0x10 & 0xF0) == 0, set_device_information runs again (PDIC re-booted) | 140032c38..c5c, 140034a4c |
| 0x11 | 1 | R | **CC_STATUS0**. bits7:4 attach type (0 No Connection, 1 "Sink" leads to SNK msg, 2 "Source" leads to SRC msg, 3 Powered Cable, 4 Debug, 5 Audio, 6 Error, 7 Disabled; table 0x140044900). bit1 = attached (bit1==0 with CC_INT.bit2 means detach). bits3:2 = Rp advertised by partner: 0 = 56k/default, 1 = 22k/1.5A, 2 = 10k/3A | 140033328..3a0, 140033424..98, 1400334bc.. |
| 0x12 | 1 | R | **CC_STATUS1**. bits1:0 = active CC / orientation: 1 = CC1, 2 = CC2, 0/3 = none/reserved. bit2 = VBUS-out (source) active (CC_INT.bit6 sends VBUSOUT, else VBUSOFF) | 140033558..60, 1400335ec..f8 |
| 0x13 | 1 | R | PD_STATUS0 (logged only) | 14003231c |
| 0x14 | 1 | R | **PD_STATUS1**. bits1:0 PsReady type: 1 = PS_RDY received (we are sink; parse src caps), 2 = PS_RDY sent (explicit contract as source). bit2 DataRole: 1 DFP, 0 UFP. bit3 PowerRole: 1 SRC, 0 SNK | 140033690..6d0, 140033738..74c, 14003378c..7a0 |
| 0x15 | 1 | R | FAC_STATUS0. bits2:0 RID (7 = open, 4 = 301K, 3 = 255K, 5 = 523K, 6 = 619K), bits5:3 second RID (UID). bit6 factory, bit7 factory wakeup | 140032500..524, 140032e90, 140032f6c, 1400349e0 |
| 0x16 | 1 | R | PRT_STATUS0. bit4 water (1 water, 0 dry), bit6 USB killer, bit7 ResetDone | 1400331c8, 140033250, 1400332d8 |
| 0x17 | 1 | R | PRT_STATUS1. bit7 VconnScp, bit6 VconnOcp. OVP flags: bit0 cc1, bit1 cc2, bit2 sbu1, bit3 sbu2, bit4 dp, bit5 dm | 140032fec.., 1400330e4.. |
| 0x18 | 1 | R | FWU_STATUS | 14003238c |
| 0x19 | 1 | R | FAC_STATUS1 | 14003233c |
| 0x1A | 1 | R/W(clear by writing 0) | **PD_STATUS3 = alt-mode event byte**. bit0 DiscoverID, bit1 DiscoverSVID, bit2 DiscoverMode, bit3 EnterMode, bit4 ExitMode, bit5 DP Status, bit6 DP Configure, bit7 Attention | 140036274, 1400362bc (writes 0), 1400362e4..364d4 |
| 0x1B | 1 | R | logged as "ADDR1B … otg_5v_Ready" at every irq (meaning unknown) | 140032bb4 |
| 0x1C | 1 | R | CP switch status: bit0 provider, bit1 consumer, bit2 discharging (known) | 140033cdc |
| 0x1E | 1 | R | FW_TEST_VER | 140033a88 |
| 0x1F | 1 | R | BOOT_VER. The FW is treated as valid only when BOOT_VER == 0xFD **and** FW_VER != 0 | 140033bb0..bb8 |
| 0x28 | 1 | RMW | SBU control: bit7 and bit6 are SBU switch bits. `sbu_control(0x80/0x40, en)` sets or clears that bit. Detach calls (0x40,0). Discover-mode on **port 1 only** calls (0x80,0) then (0x40,0). Exact meaning of each bit is unknown | 140035680..6dc |
| 0x2A | 1 | RMW | factory id bits2:0. Cleared (&0xF8) when not in factory mode | 140032e7c..eb8 |
| 0x2B | 1 | RMW | init: `|= 0x01` (only when ctx+0x18 flag is set, i.e. water detection is enabled; that flag also gates the water irq). **Probably** enables water detection | 140033c00..c20, 1400331a0 |
| 0x2E | 1 | RMW | MUIC path, low nibble: OPEN = 1, USB = 3, UART = 5 (upper nibble kept) | 140034310..398 |
| 0x4E | 1 | W | CP switch: 0x00 all off, 0x12 consumer on, 0x09 provider on (corrected 2026-09-27 per live test) | 140033ee4 etc. |
| 0x50 | 1 | RMW | **PD_CTRL1**. bit0 StartAlt (host lets PDIC run auto alt-mode discovery), bit1 DP-mode go (set after a DP-capable Discover Mode; host approves Enter Mode / configure), bit6 = send Request (after writing 0x80) | 140035778..848, 1400379a8 |
| 0x51 | 1 | RMW | **DP pin select**: bits2:0 chip pin code: 1 A, 2 C, 3 D, 4 E, 5 B, 6 F (table 0x140044970) | 140035f24, 140035ff4..36000 |
| 0x80 | 8 | W | TX Request message: word0 = 0x00001002 (PD header: Request, 1 object), word1 = RDO | 140037920..978 |
| 0x660 | 32 | R/W | **TX_SRC_CAPA**: word0 header, word1.. PDOs. Driver sets word1 = 0x26019096 (5V 1.5A fixed; DRP, USB comm, DRD) | 1400328cc..8e4, literal 0x140032b54 |
| 0x680 | 32 | R/W | **TX_SNK_CAPA**: header + up to 7 PDOs (see init) | 1400326f8..7c0 |
| 0x6A0 | 32 | R | current RDO (word1; bits30:28 object position) | 1400383ac, 1400383c8 |
| 0x7FA | 1 | W | "Batteries", written 0x01 | 1400329a8..9c0 |
| 0x7FB | 1 | W | "PDP Current", written 0x07 | 140032a84..a9c |
| 0xA60 | 32 | R | **RX_SRC_CAPA** from partner: header + PDOs (standard PD fixed-PDO decode, V = bits19:10 ×50 mV, I = bits9:0 ×10 mA; max V limit 0x190 = 20 V) | 1400380b4, 140037a08 |
| 0xAE0 | 20 | R | RX Discover Identity: w0 hdr, w1 VDM hdr (cmd&0x1f == 1), w2 ID header (VID = low16), w4 product VDO (PID = hi16, bcdDevice = lo16) | 140035aa0..b3c |
| 0xB00 | 32 | R | RX Discover SVIDs: w1 VDM hdr (cmd 2), w2..w7 SVID pairs (12 × u16). Looks for 0xFF01 | 140035bb8..cc0 |
| 0xB20 | 12 | R | RX Discover Modes: w0 hdr (low 3 bits = object count, must be > 1), w1 VDM hdr (cmd 3, SVID = hi16 must be 0xFF01), w2 DP mode VDO | 140035d48..e14 |
| 0xB40 | 8 | R | RX Enter Mode ACK: w1 cmd&0x1f == 4 | 140036398..3ac |
| 0xB80 | 12 | R | RX Attention: w1 = 0xFF01xxxx and cmd 6, w2 = DP status VDO | 140036174..228 |
| 0xBA0 | 12 | R | RX DP Status: w1 cmd 0x10, w2 = DP status VDO | 140036424..56c |
| 0xBC0 | 8 | R | RX DP Configure ACK: w1 cmd 0x11, which raises DP_LINK_CONF | 140036494..590 |
| 0xF4-0xF7 | 1 each | R | PD_STATE (debug) | 14003226c.. |
| 0xF8-0xFB | 1 each | R | MU_STATE (debug) | same |

Interrupt masks: **no mask registers are written anywhere.** All PDIC writes were enumerated: 0x1A, 0x28, 0x2A, 0x2B, 0x2E, 0x4E, 0x50, 0x51, 0x80, 0x02-0x07, 0x660, 0x680, 0x7FA, 0x7FB. Firmware defaults are used.

## 3. om_reset / reset / boot wait
```c
// s2mm006_om_reset fcn.140032010
wake_reads(port);                        // 5x read 0x01
if (port == 0) { gpio_set(0x22 /*gpio77*/,1); msleep(50); gpio_set(0x22,0); msleep(50); }
else if (port == 1) {                    // the 50 ms single-pulse branch at 1400320b4 is unreachable
    for (i = 0; i < 10; i++) { gpio_set(0x23 /*gpio78*/,1); msleep(30); gpio_set(0x23,0); msleep(30); }
}
// s2mm006_om_reset_for_uct fcn.1400320e8: writes reg 0x4E instead (CP switch)
// s2mm006xxx_reset fcn.14002d9c0 = om_reset only (port < 2)
// CCIC_init_Ready fcn.14002da38: boot wait
for (i = 0; i < 5; i++) { rd(0x02,&v); if (v & 0x20) return OK; msleep(50); }  // "BC_INT bit5"
```
The delay helper takes milliseconds (0x32 = 50, 0x3e8 = 1000).

## 4. Probe / init order (s2mm006_usbpd_probe fcn.140033898)
```c
// port: 0 -> PDIC target 0, 1 -> target 5; sw ids 0x41 / 0x67
alt_info_clear(); get_CP_Switch_Status(port);            // rd 0x1C
if (battery_percent(port) != 0) s2mm006xxx_reset(port);   // om_reset (14002df80 reads battery %)
if (flag) { ... policy_send_msg }                        // non-PDIC
if (CCIC_init_Ready(port) fails) { maybe reset; CCIC_init_Ready(port); }
set_device_information(port);                             // below
wake_reads; rd 0x00 (HW), 0x01 (FW), 0x1E (TEST), 0x1F (BOOT); valid if BOOT==0xFD && FW!=0
wake_reads;
if (water_enable) { rd 0x2B; v|=1; wr 0x2B; }             // s2mm006_init_register
ctx->alt_mode_cfg = 0x0A; s2mm006_set_enable_alternate_mode();  // => alt_control(1,1): PD_CTRL1 |= 0x01 (StartAlt)
```
set_device_information (fcn.140032698):
```c
rdN(0x680, buf, 32); if (err) { om_reset; msleep(1000); rdN(0x680, buf, 32); }
buf.w0 = (w0 & ~0x7000) | (((w0>>12) - 4) & 7) << 12;   // obj count; with a default of 1 this gives 5
buf.w1 = 0x3601912C;  // 5V 3A fixed, DRP|HigherCap|USBcomm|DRD
buf.w2 = 0x0002D115;  // 9V 2.77A
buf.w3 = 0x0003C12C;  // 12V 3A
buf.w4 = 0x0004B10A;  // 15V 2.66A
buf.w5 = 0x00064096;  // 20V 1.5A   (w6,w7 left as read)
wake_reads; wrN(0x680, buf, 32);                         // TX_SNK_CAPA
rdN(0x660, buf, 32); buf.w1 = 0x26019096; wrN(0x660, buf, 32);  // TX_SRC_CAPA: 5V 1.5A
wr8(0x7FA, 0x01); wr8(0x7FB, 0x07);                      // each read-before/after only for logging
```
Literals are at 0x140032b40..b54.

## 5. IRQ (s2mm006_usbpd_irq_process fcn.140032b58)
The thread is fcn.140007f18, a GPIO interrupt (source pin not resolved here).
```c
rd(0x1B); rd(0x50);                        // log only
for (i=0;i<6;i++) rd(0x02+i, &irq[i]);     // irq[0]=BC_INT 0x02 .. irq[5]=PD_INT2 0x07
    // inside loop at i==0: if (irq[0]&0x20 && (rd(0x10)&0xF0)==0) set_device_information();
for (i=0;i<6;i++) wr(0x02+i, irq[i]);      // write-back = clear (W1C)
for (i=0;i<6;i++) { rd(0x02+i,&c); if (c & irq[i]) clear_errcount++; }   // verify
get_status();   // dumps 0x0E-0x1A and 0xF4-0xFB
FACTORY (0x05): b0 -> rid(1): 0x15 bits2:0; b1 -> rid(2): 0x15 bits5:3;
    b2 -> factory mode: 0x15 bit6, 0x2A bits2:0 (clear if !factory); b3 -> wakeup 0x15 bit7
PROTECTION (0x06): b1 OCP (0x17 b7/b6); b2 OVP (0x17 b0..b5; if b0..b3 then cc/sbu short flags);
    b3 water (if enabled): 0x16 bit4 -> WATER/DRY; b4 USB killer 0x16 bit6; b5 reset done 0x16 bit7
CC_INT (0x03):
    b2: if !(rd(0x11) & 0x02) -> DETACH: (DP DISCONNECT if dp), CC OFF, reset alt state, sbu_control(0x40,0)
    b3: rp = (rd(0x11)>>2)&3 -> RP56K/RP22K/RP10K
    b4: t = rd(0x11)>>4: 1 -> SNK, 2 -> SRC; if t in {1,2}: cc = rd(0x12)&3 -> 1 CC1 / 2 CC2
    b6: rd(0x12)&0x04 ? VBUSOUT : (flag ? VBUSOFF : -)
PD_INT (0x04): b1: s = rd(0x14)&3: 1 -> process_ps_ready_received (read 0xA60 src caps, select PDO, read 0x6A0 RDO);
                   2 -> EXPLICIT CONTRACT (as source)
               b3: rd(0x14) bit3 ? SRC : SNK;  b2: rd(0x14) bit2 ? DFP : UFP
PD_INT2 (0x07): b0 -> s2mm006_int_altmode()
BC_INT (0x02) != 0 -> muic isr: b0 vbus (0x0E bit0), b3 chg type (0x0E bits3:1), b5 sys msg (0x10), rid (0x15 bits5:3)
```
**cc_dir:** the orientation comes from PDIC reg **0x12 bits1:0**. The "cc_dir_gpiolevel" in the debug dump (fcn.14002ce58 at 14002d4e4/d528) is a **GPIO read for logging only**: gpio_get(logical 0) on CC1 and gpio_get(logical 9) on CC2 (fcn.14002bfd0). It is not used to decide orientation. Change_CCDIR is a test toggle set by the W36 mailbox command.

## 6. PD contract
- Sink: PsReady=1 → read 0xA60 (32 B) and decode the PDOs (V ×50 mV, I ×10 mA; up to 20 V). The driver picks a PDO by a power-limit policy with a 95% current margin; "Lock_PDO_5V" forces PDO 1. If the chosen max current is ≥ 3000 mA, it skips select_pdo. It then reads 0x6A0 to get the current object position (bits30:28), which becomes Pdic_Charger_Voltage/Current.
- select_pdo (fcn.140037828): `wrN(0x80, {0x00001002, RDO}, 8)` with `RDO = pos<<28 | 3<<24 | (I/10)<<10 | (I/10)` (op = max current), then `PD_CTRL1(0x50) |= 0x40`.
- Source: TX_SRC_CAPA 0x660 is fixed to 5V 1.5A at init. PsReady=2 → "EXPLICIT CONTRACT".
- "Only PDTA"/Calculate_Limit_Watt (fcn.14002e0f8) is policy math with no extra registers.

## 7. DP alt mode
```c
// init: PD_CTRL1 |= 0x01 (StartAlt). PDIC firmware runs DiscoverID/SVID/Modes itself.
int_altmode():  e = rd(0x1A); wr(0x1A, 0);
 e&0x01: rdN(0xAE0,20): VID/PID/bcd  -> "DISCOVER ALT DEVICE"
 e&0x02: rdN(0xB00,32): if any SVID==0xFF01 -> dp detected, DP CONNECT
 e&0x04: rdN(0xB20,12): svid==0xFF01, hdr&7>1, vdo=w2; if ((vdo&3)==2) error (DFP_D-only partner);
         pin_mask = (vdo & (1<<6)) ? (vdo>>16)&0xFF : (vdo>>8)&0xFF;   // receptacle ? UFP_D pins : DFP_D pins
         if (port==1) { sbu_control(0x80,0); sbu_control(0x40,0); }     // clears 0x28 bit7/bit6
         alt_control(2, 1)  => PD_CTRL1 |= 0x02                         // approve DP enter/config
 e&0x08: rdN(0xB40,8) check cmd==4 (Enter Mode ACK)
 e&0x10: Exit Mode (log only)
 e&0x20: rdN(0xBA0,12) cmd==0x10: check_ufpu_status(mf=vdo.b4, hpd=vdo.b7, irq=vdo.b8)
 e&0x40: rdN(0xBC0,8) cmd==0x11 -> DP LINK CONFIGURATION notify
 e&0x80: rdN(0xB80,12): w1 = 0xFF01<<16|cmd 6 -> check_ufpu_status(vdo.b4, vdo.b7, vdo.b8); HPDNotifyCount++
check_ufpu_status(mf,hpd,irq):          // mask bits: 0 A, 1 B, 2 C, 3 D, 4 E, 5 F
  if (mf) pin = first of D,B,F,C,E,A present; else pin = first of C,E,A,D,B,F;
  code: A=1 C=2 D=3 E=4 B=5 F=6;  if (pin != current) { v=rd(0x51); wr(0x51, (v&0xF8)|code); }
  hpd_state = hpd; hpd_irq = irq ? 2 : 0;  send DP HPD notify (msg 0x24)
```
DP HPD comes **only** from the DP Status/Attention VDO (VESA bit7 HPD, bit8 IRQ_HPD). No PDIC HPD register exists. On DP_LINK_CONF the notifier maps pin C/E to "DP4 lines" and D (and B?) to "DP2+USB3" (14002d040..094), then drives the DP mux. `is_sent_pin_configuration` is set to 2 in that path.

`s2mm006_set_enable_alternate_mode` (fcn.1400358c0) with `mode`: (mode&3)==3 or (mode&0xC)==0xC is an error; bit4 = reset; bit0 = not ready; bit1 = ready; then bit3 → alt_control(1,1) and bit2 → alt_control(1,0). **Both set PD_CTRL1 bit0** (the enable argument is ignored for control 1; this looks like a driver bug, and Linux should clear it when disabling).

## 8. MUIC / misc
- muic_path_set: reg 0x2E low nibble 1 OPEN / 3 USB / 5 UART; JTAG/HICCUP/AUTO are rejected.
- vbus det: 0x0E bit0.
- SBU: reg 0x28 bits 7/6 (see table). The exact SBU switch semantics are unknown.
- CP switch 0x4E / 0x1C are known.

## Uncertain
Exact names of 0x0F, 0x13, 0x19 and 0x1B. Meaning of 0x28 bits 6/7 and 0x2B bit0. Meaning of BC_INT bit1. The TX_SNK header count transform (the literal code is `field-4`). Which GPIO feeds the IRQ. The port-1-only SBU clears.

# EmuEC.sys: PS8743B mux, BQ25710 charger, and charging policy (static RE)

Note: scratchpad/dis.py shadows the stdlib `dis` module, which breaks capstone. Run `python -P emu.py ...` instead.

## A. PS8743B (USB3/DP mux-redriver)

**Correction: the host drives the PS8743B directly, on I2C logical target 8 (I2C9, 7-bit 0x10), and only for port/Busno 1.** The PS8743B code never uses targets 1 or 6.
- Read: fcn.1400352f0(ctx, reg, *out) calls fcn.1400068a8(**8**, reg, buf, 1) and only if ctx->busno==1 (@140035308, 14003531c). Error text is "Redrive_i2c_read".
- Write: fcn.140035360(ctx, reg, val) calls fcn.1400069e0(reg, val), which always uses target index 8 (`[x19+0x20]` @140006a38) and a 1-byte payload. It only runs if busno==1 (@14003536c).
- fcn.14002d818(bus, mode, dfp), the mode dispatcher, calls PS8743B_set_config only when bus==1 (@14002d850). Port 0 has no redriver in this code.
- Targets 1/6 (0x14): the PS8743B code does not use them. No call to the I2C primitives with w0=1/6 was found (unverified: they may be the SM5508 MUIC or unused).

### Init: fcn.140035490, called from fcn.140007b30@140007c40
```
delay(250)                          // fcn.14002c390(0xfa)
id1 = rd(0xF3); id2 = rd(0xF2)      // expected 0x87, 0x41 (@140035530/538)
if (id1!=0x87 || id2!=0x41) { log "I2C Fail"; delay(250); re-read F1,F0,F3,F2 (fcn.1400353b0); initdone=(ids ok); return; }
rev1 = rd(0xF1); rev2 = rd(0xF0)    // CHIP_REVISION1/2
set_config(mode 0 /*INIT*/, dfp=1)
set_config(mode 6 /*SAFE*/, dfp=1)
```

### PS8743B_set_config: fcn.140034e28(ctx, mode, dfp)
- `cc = fcn.14002ee68(bus)`. This is the CC orientation. For bus1 it is GPIO-get(logical **9**) (bus0 would use logical 0), cached at state+0x57. If state+0x55 != 0 it returns 0. If state+0x56 (Change_CCDIR) ==1 it returns `!(gpio==1)`, which inverts it.
- Optional tuning ("PS8743B_Tune Write"). It runs only if fcn.140031398(bus,0x20,..) returns 0, which means the UEFI variable `EnableDpmuxTunningMode` was read successfully. The values come from UEFI vars `UsbDpmux2Phy04..10` for bus1 (`UsbDpmux1Phy..` for bus0). The driver has no built-in defaults, so **Linux can skip this.**

| reg | UEFI var | evidence |
|---|---|---|
| 0x32 | Phy04 | @140034f30 |
| 0x35 | Phy05 | @140034f40 |
| 0x36 | Phy06 | @140034f50 |
| 0x3B | Phy07 | @140034f60 |
| 0x3E | Phy08 | @140034f70 |
| 0x3F | Phy09 | @140034f80 |
| 0x3C | Phy10 | @140034f90 |

- Mode switch uses jump table @1400352d0. Each mode writes **reg 0x00** and reads it back to verify.

| mode | name | reg0x00 value, cc!=0 / cc==0 | cached ctx+0x10 value | evidence |
|---|---|---|---|---|
| 0 | INIT / PIN_CONFIGURATION | 0xAB | 0xA8 | @140034fd0 |
| 1 | USB3_ONLY_MODE | **0xBA / 0xBE** | 0xBC/0xB8 | @140035028 |
| 2 | DP4_LANE_MODE | **0xEB / 0xEF** | 0xEC/0xE8 | @1400350e0 |
| 3 | DP2_LANE_USB3_MODE | **0xFB / 0xFF** | 0xFC/0xF8 | @140035184 |
| 4 | AUX_THRU | log only | – | @140035228 |
| 5 | AUX_CROSS | log only | – | @140035244 |
| 6 | SAFE_STATE | 0xAB | 0xA8 | @140035250 |
| 7 | CHECK_EXIST | dummy | – | @140035284 |

- **Orientation is bit 2 (0x04) of reg 0x00. The bit is set when cc==0 and clear when cc!=0.**
- `dfp` only changes the log text: DFP/UFP, and 'D'/'U' in the DP4 message.
- Modes 1–3 also set flag bit 0x100 in the word at `ctx->ptr+2`. Modes 0/6 clear that bit.
- After a mode change, fcn.14002d818 checks the global flag `[G+0x1490]`. If it is set, it calls fcn.14002d770, which maps MMIO 0x0F169000/0x0F169004 (TLMM **gpio105** cfg/io). It writes cfg=0x200 (output), then io=3 (high) if dfp, else 0. Purpose unknown; possibly a hub or redriver enable.

### When modes are selected: fcn.14002ce58, PDIC_POLICY_SEND_NOTI
- USB attach, event 3/sub 1: `mode 1` (USB3_ONLY) with dfp = host-role bit 5 of `[0x140048798+port*0x18]` (@14002d688).
- USB detach, sub 0: `mode 6` (SAFE) (@14002d710), then Calculate_Limit_Watt(port,7).
- Attach event 0xF with sub 0 (detach): mode 6 if connected-device is 0 or 7 (@14002d414).
- `PDIC_NOTIFY_ID_DP_LINK_CONF(selected_pin)` (@14002d040):

| pin | pin letter | resulting mode | stored pin mask |
|---|---|---|---|
| 3 | C | DP4 (mode 2) | 0x04 |
| 5 | E | DP4 (mode 2) | 0x10 |
| 4 | D | DP2+USB3 (mode 3) | 0x08 |
| 6 | F | DP2+USB3 (mode 3) | 0x20 |

  All of these are called with dfp=1. The pin mask is stored at state+0x6c, and state+0x74=2.
- The ACPI mailbox allows raw access, bus1 only (fcn.14002eef0):
  - **R62_Get_Dpmux**: returns rd(in[3]) in out[4] (@14002f554, via fcn.14002d898 → fcn.1400352f0).
  - **W63_Set_Dpmux**: wr(in[3], in[4]) (@14002f524).
  - **W16_PDIC_DPMUX_Write_ACCESS** in fcn.14002f698: fcn.14002d818(bus, in[3]=mode, in[4]=dfp) (@14002fc10).
  - **R15**: returns the byte at 0x140048a90 (the cached mode).

## B. BQ25710 charger (target 2, SMBus 0x09) and SBS gauge (target 3, 0x0b)

### Helpers
All charger words are little-endian (LSB first).

| function | role |
|---|---|
| fcn.14002a030(reg, *u16) | **charger word read**: fcn.1400068a8(2, reg, buf, 2) |
| fcn.14002a120(reg, u16) | **charger word write**: fcn.140006a60(2, reg, {lo,hi}); fcn.140006a60 sends a 2-byte payload (@140006abc) |
| fcn.14002a210 | gauge word read (target 3, len 2, retries with 200 ms delay) |
| fcn.14002a390 | gauge block read |
| fcn.14002c228 | gauge 8-byte read |
| fcn.1400286f0 | gauge word write reg 0x00 (ManufacturerAccess) |
| fcn.14000c288(ms) | delay |

- `G = *(0x140048440)` is the battery/charger context.
- `[0x140049148]` != 0 means the BQ25710 variant. The else branch belongs to a different charger with ID 0x49 and registers 0x39–0x4C (probably Intersil). It is ignored below except where noted.

### ChargerInit and CheckSMBusCharger: fcn.1400288d8
```
for (5 tries) { rd(0xFE ManufacturerID) ; ok if ==0x40 (BQ, when BQ flag) or ==0x49 }  // @140028914..950
// BQ25710 path:
wr(0x30 ChargeOption1, 0x0201)   // @1400289c8 (hard-coded first entry)
wr(0x32 ChargeOption3, 0x0031)   // table @1400442bc
wr(0x33 ProchotOption0, 0x126D)
wr(0x34 ProchotOption1, 0x312C)
wr(0x3E MinSystemVoltage, 0x1800)   // 6144 mV
wr(0x3D InputVoltage(VINDPM), 0x0500)   // @1400289fc
opt0 = (flag10d8.bit0 ? 0xE70E : 0xE70C);          // bit1 EN_IDPM follows G[0x10d8] bit0 (AC/charger present?)
opt0 = flag10d8.bit2 ? opt0|0x8000 : opt0&0x7FFF;  // EN_LWPWR
if (G.a2.bit0 && !G.c8e) opt0 |= 0x0020;           // EN_LEARN (bit5)
G.opt0(G+0x132) = opt0; wr(0x12 ChargeOption0, opt0);        // @140028a68
G.chgcur(G+0xb8) = 0x200 (512 mA precharge default)
CheckChargerCable();  // fcn.140029528
```
- On failure, the driver clears CHARGER_FLAG (G+0xa8) bit 0.
- Non-BQ table @140044290 (for reference): 39=0018, 3C=0000, 3D=EB80, 4C=8882, 47=0980, 48=1800, 49=0, 4A=0, 4B=0D00.

### ChangeInputCurrent: fcn.1400287d0(struct{+0x42 cable_type, +0x46 current_mA})
```
mA = 1500; if (type==1) mA=2000; else if (type==2 || type==4) mA = current;
BQ: wr(0x3F IIN_HOST, (mA/50) << 8)        // @140028830..860; 50 mA LSB in bits 14:8
non-BQ: wr(0x3F, mA); delay 1; wr(0x3B, mA)
```
- mboxChargerSetting confirms the encoding. For reg 0x3F it converts `get = (val>>8)*50` and `set = (mA/50)<<8` (@14002a940, 14002a9c8).

### SetChargerPrecharge: fcn.140028bb0 (only if CHARGER_FLAG bit0)
```
if (G.a2.bit0 && !G.c8e) opt0 |= 0x20;
wr(0x12, opt0); delay1; wr(0x14 ChargeCurrent, G.b8 /*512*/); delay1; wr(0x15 ChargeVoltage, G.ac)
```
- The non-BQ path also writes 0x3E=0x1800.
- It then sets CHARGER_FLAG = (flag & 0xF1) | 4, which means "precharge".

### SetChargerMain: fcn.140028d80 (only if CHARGER_FLAG bit0)
- Inputs:
  - V = G.ac. This is presumably the gauge ChargingVoltage (0x15) value (unverified).
  - G.aa is the requested ChargingCurrent. It is **logged but not used**.
  - DC = BattData[4] (design capacity) and FCC = G.b0 (FullChargeCapacity).
```
rate = DC ? FCC/(DC/100) : FCC/53;        // G.a9 "rateFCDC" (%)
if (rate <= 10)      { V -= 200; C = (9*(DC/10))*2/25; }   // ~0.072*DC
else if (rate <= 75) { V -= 200; C = 18*FCC/25; }          // 0.72*FCC
else if (rate <= 87) { V -= (100-rate)*G.c2; C = 18*FCC/25; }
else                 {            C = 18*DC/25; }          // 0.72*DC
BQ: (opt0 |= 0x20 if learn) wr(0x12,opt0);
wr(0x14 ChargeCurrent, C); delay 1; wr(0x15 ChargeVoltage, V);      // @140029068..084
G.12e=C; G.130=V; G.c6=V; CHARGER_FLAG=(flag&0xF1)|8  ("main charge")
```
- The non-BQ path writes 0x3C (opt, bit 0x1000=learn), then 0x3E=0x1800, then 0x14 and 0x15.
- BQ25710 register LSBs: ChargeCurrent is 64 mA (bits 12:6) and ChargeVoltage is 16 mV. The raw mA/mV values are written directly, and the chip masks them.

### SetChargerStop: fcn.140029118
- Runs only if flag bit0 is set and bit1 is clear.
```
wr(0x12, opt0 (|0x20 if learn)); delay1; wr(0x14, 0)   // stop = ChargeCurrent 0
G.12e=0; CHARGER_FLAG=(flag&0xF1)|2
```
- **Charge-inhibit bit0 (CHRG_INHIBIT) of ChargeOption0 is never set anywhere.** Charging is stopped by writing ChargeCurrent=0.

### RefreshCharger: fcn.140029268 (watchdog keep-alive)
- Every 30 calls (G.b3 counter), if G[0x10d8] has bits 2 and 0 set: `wr(0x15, G.c6); wr(0x14, G.12e)`.
- This is needed because WDTMR in ChargeOption0 is 0x6000, i.e. 175 s.

### Learn/discharge (battery powers system while AC is present): fcn.140029310(en) and fcn.140029420(en)
- Both run only if G[0x10d8] bit0 is set and !G.c8e.
- BQ: `opt0 = en ? opt0|0x20 : opt0&~0x20; wr(0x12, opt0)`.
- fcn.140029310 also sets or clears G.a2 bit0. fcn.140029420 sets or clears G.a2 bit3.
- The non-BQ variant uses reg 0x3C bit 0x1000.

### SetDischargeCurrent: fcn.140026708
- On BQ it only logs "HW Req USED BQ25710 bEnable ON/OFF" based on G[0x10d8] bit0. No register write.
- Non-BQ: wr(0x48, 0x1800), then wr(0x3E, 0x1800).

### mboxBatGoneControl: fcn.14002b4b0 (mailbox data[0] = G[0x1458])
```
data==1 (battery-gone enable):
   v=rd(0x30); wr(0x30, v|0x0100)              // ChargeOption1 bit8
   v=rd(0x32); wr(**0x30**, v|0x8002)          // @14002b560-568: writes the Opt3 value into 0x30 (bug?); intended 0x32 EN_HIZ(bit15)|BATFETOFF_HIZ(bit1)
data==0 (disable):
   v=rd(0x30); wr(0x30, v&0xFEFF)
   v=rd(0x32); wr(0x32, v&0x7FFD)              // @14002b680
data 0x1F/0x20/0x21/0x22/0x23 -> fcn.14002de08(0, 0/1/4/2/3)  (MUIC path select)
data 0x30 -> fcn.14002de08(G[0x1459]-1, G[0x145a]); data 0x40 -> G[0x1458]=fcn.14002de68(0) (read MUIC path)
```
- Non-BQ enable: 0x4C|=0x400, 0x47=0x1C00, 0x3F=0x1800, 0x3B=0x1800.
- Non-BQ disable: 0x4C&=~0x400, 0x47=0x9C4, 0x3F=0x800, 0x3B=0x800.

### mboxChargerSetting: fcn.14002a840
- Mailbox raw access. `G[0x1458]`=0 means read and 1 means write. `G[0x1459]` is the register, and `G[0x145a:145b]` is the value (hi:lo).
- Pseudo-registers 5–8 return driver state.
- A write to 0x15 also updates G.c6.

## C. Input-current policy (per port; per-port state `S = 0x1400487c0 + port*0xd8`)

### Calculate_Limit_Watt: fcn.14002e0f8(port, caller)
- Callers:
  - PDIC notify fcn.14002ce58 (detach, caller 7)
  - fcn.14002e790 and fcn.14002e8b8 (PD contract/attach, caller 0)
  - s2mm006 set_CP_Switch fcn.140033e18 (@14003404c, caller 0)
  - mailbox fcn.14002f698
  - fcn.140034738
```
if (muic_type[port*0x20+0x211] in 0x11..0x16 || connected_dev(S+0x28) in 5..6):   // JIG
    I = (S+0x4f UCT_test==1) ? 1000 : 3000; V=12000; type=1; SetSnk(port,1,I,10); return
if (S+0x29 == 5)  // sleep-current check: return if previous SetSnk was type1/12000mV/3000mA (RID_523K->OPEN)
if (S+2 bit1 PDTA && S.ce(PD mA) != 0):       // PD contract
    type=2; V=S.cc (PDO mV); I = Policy_limit_MaxCurrent(port, V, S.ce)
elif (S+2 bit0 LegacyTA):
    switch muic_type:
      1 (USB SDP): I = (S+0x4f==1) ? 452 : (G.10 in 1..3 ? 90 : 452)   // @14002e340
      4 (TA/DCP with Type-C Rp): Rp=([0x140048798+port*0x18]>>3)&3: 1->1800, 2->1500, 3->2700, else 1800   (V=5000)
      0x11..0x16: type=1, I=2000, V=12000 (AFC)
      default: I=1600
    if Rp field==2 (1.5A): I=min(I,1500)
    type=4 (unless AFC=1); I = Policy_limit_MaxCurrent(port, V, I)
else: goto NoTA
if I==0 return 1
PDIC_read_0x1C(port) -> S.46 = consumer switch (C-path) status   // fcn.140033ca0
if S.46==1: SetSnk(port, type(2|4), S.ce|S.c6, caller 0xc/0xd)
else if no port has C-path ON:
    if S.45 == 2:  s2mm006_set_CP_Switch(port, consumer=1, provider=0, -, caller 0x13)   // "C-Switch ON"
    SetSnk(port, type, I, 0xe/0xf)          // no-op unless C-path on
else log "Need check samsung charging senario"
NoTA:
    PDIC_read_0x1C
    if (!(S798.bit7 attach) && !S.7f(vbus) && S.46==1): set_CP_Switch(port,0,0,-,1)  // "Forced C path off"; re-read 0x1C
    if S.46==0: clear S.c2..d0; if no port C-path ON: SetSnk(port,0,452,0xb)  // no-op
```

### s2mm006_set_CP_Switch: fcn.140033e18(port, consumer, provider, -, caller)
- It writes PDIC reg **0x4E** through fcn.140031ea0 (PDIC write), then waits 2 ms.

| request | reg 0x4E value |
|---|---|
| all off | **0x00** |
| provider | **0x09** |
| consumer | **0x12** |

- **Correction to the brief: consumer is 0x12 and provider is 0x09.** Evidence: stack bytes @140033e38..50 and use @140033fcc.
- Consumer is set only if no port already reports C-path.
- After each write it re-reads 0x1C and retries once.
- It ends by calling Calculate_Limit_Watt(port, 0).

### Policy_limit_MaxCurrent: fcn.14002ece8(port, mV, mA_req)

| mV | limit |
|---|---|
| ≤5000 | 15 000 000/mV (15 W) |
| ≤9000 | 25 000 000/mV |
| ≤12000 | 36 000 000/mV |
| ≤15000 | 40 000 000/mV |
| ≤20000 | 30 000 000/mV |
| 0 or >20000 | 452 |

- The limit is capped at 3000. If UCT test (S+0x4f==1), the cap is 1000.
- `result = min(limit, mA_req)`. It is stored as S.cc=mV and S.ce=mA.

### SetSnkMaxInputCurrent_to_battery: fcn.14002ead8(port, type, mA, caller)
- It acts only if S.46 (C-path) ==1.

| type | input current | V | W stored |
|---|---|---|---|
| 2 (PD) | 95% of S.ce (x*95/100) | S.cc | – |
| 4 (legacy) | 95% of S.c6 | S.c4 | – |
| 1 (jig) | mA | 15000 | 15000*mA |
| 0 | – | 0 | 0 |

- It stores {type, I} into the struct at 0x140048aa0 (+0x42 type, +0x46 I) and calls **ChangeInputCurrent**.
- ChangeInputCurrent then writes BQ 0x3F = (I/50)<<8 for type 2/4, 2000 mA for type 1, and 1500 mA otherwise.

### CheckChargerCable / DetectSlowcharger: fcn.140029528
- It snapshots state (fcn.14002c518) and computes W = mW/1000.
- On BQ it reads 0x3F and logs (val>>8)*50.
- Non-BQ only: if the input current is <1500, it calls ChangeInputCurrent.
- Slow charger (G[0x10ef]=4) when all of the following hold:
  - cable type 4 (legacy) or 2 (PD)
  - W < 23
  - PD state > 17
  - MUIC state != 0xD (AFC prepare)
- The initial G[0x10ef] value is 2.

## D. HPD / pin to ACPI (partial)
- DP_HPD (event 0xA) and DP_CONNECT (event 9) are only logged/stored in PDIC state in fcn.14002ce58.
- The pin mask is stored at S+0x6c (0x04 C, 0x08 D, 0x10 E, 0x20 F), and S+0x74=2.
- The mux mode byte is readable through mailbox R15 (byte 0x140048a90), and S+0x240/0x248 record the "last changed port".
- The ACPI field mapping was not traced.

## Uncertain / to verify on HW
1. The PS8743B sits on I2C9 at 0x10, port 1 only. What 0x14 on targets 1/6 is remains unresolved.
2. What GPIO logical 9 (CC direction for port 1) maps to on the TLMM.
3. What TLMM gpio105 (driven when `[G+0x1490]`) does.
4. G.ac as the source of the gauge ChargingVoltage.
5. The BatGone register-typo write to 0x30.
