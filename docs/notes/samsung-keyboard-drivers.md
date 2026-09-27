# Samsung keyboard / Fn / OSD drivers: static analysis (2026-09-27)

This was a static, read-only analysis of `driver_export/`, with `acpi-dump/DSDT_*.dsl` cited as `DSDT:<line>`.
The laptop was not touched and no MSDM/DPP files were opened. EmuEC.sys is out of scope because another agent covers it.
The EC2 frame format and the battery-trip writes are already in `notes/samsung-ec-drivers.md` §4, and this note only adds the hotkey/OSD meaning.
Tools: Python `pefile` and `capstone` (ARM64). A helper script resolved ADRP+ADD/LDR string and IAT references.
The `kernelbuild` container was used once, then the Docker engine returned HTTP 500, so the work continued on the host with Python.

## 0. Short answer

- **Windows does nothing with HID report 5 / usage page 0xFF7F.** No Samsung driver binds the vendor
  collection of the keyboard (`kbdhelper` binds only `HID\VEN_SSEC&DEV_0001&Col01`, the boot keyboard
  collection), and no Samsung user-mode binary imports `hid.dll`/SetupDi or contains `SSEC`/`FF7F`.
  The Fn functions on Windows arrive through a **second path: the hotkey micro `\_SB.ECTC`
  (SAM060B, i2c 0x62, EC2.sys)**. EC2 turns event codes into `HKLM\SOFTWARE\SAMSUNG\OSD\<X>\State`
  registry writes, and user-mode services act on those writes.
- **Fn+F9 cuts the backlight and leaves the panel on (it is not DPMS).** Chain:
  EC2 code 0x09 → `OSD\ScreenOff\State` → `PanelManagerSvc.exe` → `DeviceIoControl(0x84860418)` → `PanelDriver.sys`
  toggles a driver flag and drives **GPIO `Resource_GPIO_LCD_BL_ON`** (backlight enable). Nothing on this path
  goes through the display power manager (no SC_MONITORPOWER, no SetDisplayConfig).
- **Fn Lock:** the keyboard firmware and EC keep the state. EC2 copies the EC-reported state into
  `OSD\FnLock\State`, and SamsungOSD.exe shows the "FNLOCK Enabled/Disabled" OSD. **No host→keyboard
  or host→EC command for Fn Lock exists** in any exported driver: no output/feature report, no LED, and no "set default" or query.
- **Fn+F1:** EC2 code 0x01 → `OSD\SAMSUNGSETTINGS\State` → SamsungOSD launches `sec-uap-galaxysetting:`
  (the Samsung Settings app).
- **Fn+F10 (Win+K)** is the plain Windows "Connect/Cast" shortcut and the keyboard sends it itself. No Samsung code handles it.
- **Fn+F11 (sends nothing on HID)** has no binding in this model's drivers. The OSD app shipped here is shared with the SC8280XP build (see its pdb path).
  It also has handlers for `CAMERA` ("FS10" → `ms-settings:privacy-webcam`) and `RMONITOR` (→ `resmon.exe`),
  but EC2 on this model has **no event code that writes CAMERA or RMONITOR** (table §2.2). Unresolved possibilities:
  EC code 0x05 (toggles a driver flag only, no registry, no OSD), or EC codes 0x0B/0x22 (→ `NTCA(0x40)` / `NTCA(0x74)` → `Notify(\_SB.SCAI)`, and
  SamsungEventController.sys has no strings that say what they do). Only a Windows-side trace, or EC2 traffic on Linux, can settle it.

## 1. Packages in scope

| Package | Binds | What it is | Fn relevance |
|---|---|---|---|
| kbdhelper.inf (kbdHelper.sys, 2021) | `HID\VEN_SSEC&DEV_0001&Col01`, `HID\VID_04E8&PID_A055&MI_01`; keyboard UpperFilter | Consulting-Mode helper. When the screen is rotated 180° ("Resolution_Transform" callback `\CallBack\ConsultingMode_SharedObject`), it swaps arrow make codes 0x48↔0x50 and 0x4B↔0x4D (VA 0x140001b74..0x140001bb4, after string "Key 0x%x(%d)!!!" @file 0x1970). Also "RegWorkItem::Set reg with LIDStatus". | none |
| tpadhelper.inf (TPadHelper.sys) | `HID\VEN_SSTP&DEV_0001&Col03` (touchpad `\_SB.TCPD`, `DSDT:18265`) UpperFilter + vhf | Touchpad: long-press/gesture IOCTLs, Consulting-Mode coordinate transform, `SOFTWARE\Samsung\TransTPResolution\Enable`. | **Not Fn+F5.** Fn+F5 is Ctrl+Win+F24 from the keyboard and is handled by the in-box Windows PTP toggle. SamsungOSD only *watches* `...\PrecisionTouchPad\Status` to draw the OSD. |
| vhidevent.inf (VHIDEvent.sys) | `ACPI\VEN_SAMM&DEV_0901&SUBSYS_C1B3144D` = `\_SB.SVBI` (`DSDT:19058`) | Virtual HID fed by ACPI notifies (">= 0x80") and ExCallback. SVBI has no methods in this DSDT. | no Fn codes found |
| samsungeventcontroller.inf | `ACPI\SAM0426` = `\_SB.SCAI` (`DSDT:19097`) | Target of `NTCA(x)` → `Notify(SCAI,x)` (`DSDT:18227-18236`, `19139`). Stripped, no strings. | receives EC codes 0x0B/0x22 (§2.2) |
| samsungosdservice.inf (SamsungOSD.exe + .NET service) | `SWC\VEN_SAMS&PID_0906` (component added by ec2.inf) | Draws the OSDs. Watches `HKLM\SOFTWARE\Samsung\OSD\{KEYBKL,ConsultingMode,FnLock,CapsLock,CAMERA,RMONITOR,SAMSUNGSETTINGS}` and the PTP status | display only |
| **ec2.inf (EC2.sys)** | `ACPI\SAM060B` = `\_SB.ECTC` (i2c `IC15` addr 0x62, IRQ gpio 0x2B, `DSDT:18202-18258`), `ACPI\SSEC0002` | Hotkey micro → registry | **the real Fn path** |
| paneldriver.inf (PanelDriver.sys + PanelManagerSvc.exe) | panel | Acts on `OSD\ScreenOff` | **Fn+F9 action** |
| galaxybookdriver_hermes.inf | `{CA5129FB-…}\GalaxyBook` | Galaxy Book Service: pen, screen mode, mic mode, display power saving registry helpers. No keyboard/HID code. | none |

The keyboard itself is `\_SB.ECKB`: `_HID "SSEC0001"`, `_CID PNP0C50` (HID over I2C) on `IC13` addr 0x05, and the HID descriptor register is 0x20 (`DSDT:18115-18198`).
Linux sees it as 0018:0CF2:9028.

## 2. Evidence

### 2.1 EC2.sys: event → registry (VA = file RVA + 0x140000000)

- The IRQ read produces a frame of `type,len,code,state`. At VA 0x1400038c4..0x1400038e0 the driver stores `state` in ctx+0xBC and calls `PostOSD(type, code)` (0x140001af8).
- Dispatcher at VA 0x140001b1c: only `type == 1` is handled. Then:

| EC code | Handler (VA) | Registry write (`SetReg(id,val)` @0x1400035d0) | then `NTCA(OSDcmd[row][state])` table @0x140007260 |
|---|---|---|---|
| 0x01 | 0x140001d24, string "toggleFS01" @0x1400056d0 | id 3 → `\Registry\Machine\SOFTWARE\SAMSUNG\OSD\SAMSUNGSETTINGS`, `State` = toggled shadow (ctx+0xB5) | row 1 = 0 → none |
| 0x05 | 0x140001cbc | none (toggles ctx+0xB0 only) | row 5 = 0 → none |
| 0x09 | 0x140001c30, "toggleFS09" @0x140005710, "setReg F09" | id 4 → `...\OSD\ScreenOff`, `State` = toggled shadow (ctx+0xB6) | row 9 = 0 → none |
| 0x0B | falls through | none | row 0xB = 0x40 → `NTCA(0x40)` |
| 0x20 | 0x140001bc4 | id 1 → `...\OSD\FnLock`, `State` = **EC-reported state** (ctx+0xBC) | row 0xD = 0 |
| 0x21 | 0x140001b68 | id 2 → `...\OSD\CapsLock`, `State` = EC-reported state | row 0xE = 0 |
| 0x22 | 0x140001b58 | none | row 0xF = 0x74 → `NTCA(0x74)` |

  The registry table is @file 0x8280 (32-byte entries: id, key path, value name "State").
  Ids 5 (`CAMERA`), 6 (`RMONITOR`), 7 and 8 exist in the table, but no dispatcher branch writes them.
  `NTCA` = method name bytes `4E 54 43 41` @0x140001ea0, evaluated via IOCTL_ACPI_EVAL_METHOD
  ('AeiI'/'AeoB' signatures). It only notifies `\_SB.SCAI`.
- **The only EC2 → micro writes are the battery trip point and the debug log level** (see samsung-ec-drivers.md §4).
  No IOCTL or ACPI method sends anything to the keyboard (`ECKB`).

### 2.2 Fn+F9: ScreenOff → backlight enable GPIO

- `PanelManagerSvc.exe`: `SOFTWARE\Samsung\OSD\ScreenOff` @file 0x2ba78 (VA 0x14002d078) and value `State`.
  The descriptor at VA 0x14002d0d8 is {ptr 0x14002d078, len 0x1e}. The key is watched with `RegNotifyChangeKeyValue` (VA 0x14000781c / 0x140007998).
  Function 0x140008228 calls 0x140007f00 (Create/Query/Set `ScreenOff\State`), then
  `CreateFileW(panel device)` and **`DeviceIoControl(h, 0x84860418, NULL,0, NULL,0)`** (VA 0x140008394-0x1400083a0).
  The other panel IOCTLs used are 0x84860058 (in 4 bytes) and 0x8486004C (out 4 bytes). There is no user32 display-power API import at all.
- `PanelDriver.sys`: IOCTL table @VA 0x140019330 maps `0x84860418` to handler 0x140002ad0.
  At 0x140002c74..0x140002cc0 it flips a boolean at ctx+0x79 and calls 0x140003a70(on = old != 0, target = ctx+0x18), which
  calls the DMF GpioTarget write (0x1400241b8). ctx+0x18 is the GPIO target opened for
  **`Resource_GPIO_LCD_BL_ON`** (string @file 0x159c0; the table built at VA 0x14000377c-0x1400037a8 pairs
  LCD_BL_ON with ctx+0x18 and `Resource_GPIO_DISPLAY_VDD_EN` with ctx+0x28).
  → **Windows Fn+F9 is a backlight-enable toggle. Panel power (VDD) and the display pipeline stay up.** A second press turns it back on.
  Any key does **not** restore it, because this is not the Windows monitor-off state.

### 2.3 OSD app

`SamsungOSD.exe` (W strings @file 0x10250-0x10ed8): "ShowOSDImage - FNLOCK - Enabled/Disabled",
"REG_CALLBACK - FNLOCK - %d", `SOFTWARE\Samsung\OSD\FnLock`, `...\SAMSUNGSETTINGS` → `sec-uap-galaxysetting:`,
`...\CAMERA` → `ms-settings:privacy-webcam`, `...\RMONITOR` → `resmon.exe`, `...\KEYBKL` (keyboard backlight; this model has none).
It does **not** watch ScreenOff, so Fn+F9 shows no OSD.

### 2.4 What Linux sees (existing capture)

`evidence/installed/fnkeys-cap-20260927/hiddbg*.log` (HID debugfs, 0018:0CF2:9028):
report 5 is a 1-byte-per-slot array on page 0xFF7F: `05 bf 00…` (Fn+F9), `05 bc 00…` then `05 bd 00…` (Fn Lock on, then off).
**No "release" report follows** (`05 00…` never appears; the next report is report 1). A plain
`input_mapping` of the array would therefore leave the key "held" until the next report 5, with autorepeat. The driver must synthesize press+release.

## 3. Usage → action table

| Key | Linux HID (0CF2:9028) | Windows path | Windows action |
|---|---|---|---|
| Fn+F1 | nothing seen on HID (T31) | EC2 0x01 → OSD\SAMSUNGSETTINGS | opens Samsung Settings (`sec-uap-galaxysetting:`) |
| Fn+F2/F3 | Consumer 0x70/0x6F (report 3) | in-box | brightness −/+ |
| Fn+F5 | report 1: Ctrl+Win+F24 | in-box PTP | touchpad on/off (SamsungOSD only shows the OSD) |
| Fn+F9 | **0xFF7F:0x00BF** (report 5) | EC2 0x09 → OSD\ScreenOff → PanelManagerSvc → IOCTL 0x84860418 | **toggles LCD backlight-enable GPIO** (panel stays on) |
| Fn+F10 | Win+K (report 1) | in-box | Windows Connect/Cast |
| Fn+F11 | nothing | no mapping in this model's drivers | unknown / unassigned (see §0) |
| Fn Lock on | **0xFF7F:0x00BC** | EC2 0x20 (state=1) → OSD\FnLock | OSD "Fn Lock enabled" only |
| Fn Lock off | **0xFF7F:0x00BD** | EC2 0x20 (state=0) → OSD\FnLock | OSD "Fn Lock disabled" only |
| Caps Lock | report 1 | EC2 0x21 → OSD\CapsLock | OSD only |

There are no INF registry mappings for keys: none of the INFs has AddReg key remaps, scancode maps or usage tables.
The only INF AddReg entries are filter/security values.

## 4. Host → keyboard commands

None found. Checked:
- kbdHelper: only rewrites input and keeps no IOCTL surface to the keyboard.
- EC2: writes only `[06 hi lo]` (battery trip) and `[0C id val]` (log level).
- TPadHelper: HID get/set feature pass-through for the touchpad only.
- VHIDEvent: virtual device, and set feature/write report just log.
- The OSD and Galaxy Book service have no HID imports.

Fn Lock default and state live in the keyboard/EC firmware. Linux needs no output or feature report, and no LED exists.

## 5. Linux proposal

### 5.1 Recommended: small in-kernel HID driver `hid-book3go-kbd` (no BPF, no BTF needed)

```c
// drivers/hid/hid-book3go-kbd.c  (sketch, not built)
static const struct hid_device_id b3g_ids[] = {
	{ HID_DEVICE(BUS_I2C, HID_GROUP_ANY, 0x0cf2, 0x9028) }, { } };

struct b3g { struct input_dev *in; bool fnlock; };

static int b3g_raw_event(struct hid_device *h, struct hid_report *r, u8 *d, int n)
{
	struct b3g *p = hid_get_drvdata(h);
	int i, key;
	if (n < 2 || d[0] != 0x05) return 0;
	for (i = 1; i < n; i++) {
		switch (d[i]) {
		case 0xbf: key = KEY_DISPLAYTOGGLE; break;          /* Fn+F9 */
		case 0xbc: p->fnlock = true;  key = KEY_FN_ESC; break; /* Fn Lock on */
		case 0xbd: p->fnlock = false; key = KEY_FN_ESC; break; /* Fn Lock off */
		default: continue;
		}
		input_report_key(p->in, key, 1); input_sync(p->in);   /* device sends no release: */
		input_report_key(p->in, key, 0); input_sync(p->in);   /* synthesize it */
	}
	return 0;   /* let hid-core continue (page 0xFF7F is dropped by hid-input anyway) */
}
/* probe: hid_parse(); hid_hw_start(h, HID_CONNECT_DEFAULT);
 * p->in = devm_input_allocate_device(); name "Galaxy Book3 Go hotkeys", bus BUS_I2C;
 * set_bit KEY_DISPLAYTOGGLE, KEY_FN_ESC; input_register_device();
 * optional read-only sysfs "fn_lock" (0/1) from p->fnlock. */
```

- hid-generic yields to a specific driver automatically. A separate input device keeps the
  existing keyboard udev tagging (I9, `61-book3go-keyboard.rules`) untouched. hwdb/libinput see a plain keyboard-class device.
- **Key choice for Fn+F9: `KEY_DISPLAYTOGGLE`** ("display on/off") is the closest match to Windows,
  which toggles the backlight while the panel stays on. It is neither `KEY_SCREENLOCK` nor DPMS.
  Caveat: both `KEY_DISPLAYTOGGLE` (431) and `KEY_FN_ESC` (465) are above 255 and **invisible to X11/Xfce shortcuts**.
  Therefore:
  - **Option A (mirrors Windows exactly, no userspace):** a module parameter `bl_toggle=1`. On 0xBF the driver
    finds the panel backlight (`backlight_device_get_by_type(BACKLIGHT_RAW)`/by name) and toggles
    `props.power` between `BACKLIGHT_POWER_ON` and `BACKLIGHT_POWER_OFF` with `backlight_update_status()`. This is the
    same as `echo 4 > /sys/class/backlight/*/bl_power`: backlight enable off, panel on. Any keypress does not undo it, which matches Windows.
  - **Option B (desktop policy):** emit `KEY_DISPLAYTOGGLE` and have a tiny root service (evdev reader,
    e.g. triggerhappy `KEY_DISPLAYTOGGLE 1 /usr/local/bin/book3go-bl-toggle`) toggle `bl_power`.
  - If an X-visible key is preferred instead, use `KEY_DISPLAY_OFF` (245). Its X keysym on this image is unverified, so check with
    `xmodmap -pke | grep ' 253 '` before relying on it.
  - Before choosing, check live that `bl_power` on this panel backlight actually switches the enable GPIO (the DT backlight node's `enable-gpios`).
    The Windows driver uses GPIO `LCD_BL_ON`, and the Linux side must drive the same line.
- **Fn Lock:** no action is needed for function, because the firmware already switches the F-row. Emit `KEY_FN_ESC` (as
  asus-wmi does for its Fn-lock toggle) so a desktop can show a notification, and expose `fn_lock` in sysfs.
  A notification daemon can read the sysfs value to say "enabled" or "disabled". Do not send anything to the keyboard.

### 5.2 Alternative: HID-BPF

A `hid_bpf_ops.hid_device_event` program for 0018:0CF2:9028 can rewrite report 5 into a consumer-page report.
Because the device never sends a release, the program would also have to inject a zero report (`hid_bpf_input_report` from a
workqueue). That is more moving parts than 5.1 and needs a BTF kernel plus the udev-hid-bpf loader. Not recommended.

### 5.3 Kernel config

- For 5.1: `CONFIG_HID_BOOK3GO_KBD=m` (new) and `CONFIG_BACKLIGHT_CLASS_DEVICE=y` (already present for brightness).
  `CONFIG_I2C_HID_OF` is already present, since the keyboard works.
- Test aids: `CONFIG_HIDRAW=y` (lets `hid-tools`/hidraw read report 5 without debugfs) and `CONFIG_INPUT_UINPUT=m` (I26).
- For 5.2 only: `CONFIG_HID_BPF=y`, which in 7.3 `drivers/hid/bpf/Kconfig` depends on `BPF_JIT`, `BPF_SYSCALL`, and
  `DYNAMIC_FTRACE_WITH_DIRECT_CALLS` (so `FUNCTION_TRACER`/`DYNAMIC_FTRACE`). Also `CONFIG_DEBUG_INFO_BTF=y` (pahole in the build container) for the loader.

## 6. Open items

- Fn+F1 and Fn+F11 produce no HID report on Linux. On Windows, Fn+F1 comes only through EC2 (0x62), and Linux has no EC2 driver yet (samsung-ec-drivers.md P3).
  An EC2 driver would also deliver code 0x09 (F9) and 0x20 (Fn Lock with state) independently of the HID path.
- The meaning of EC codes 0x05, 0x0B (`NTCA 0x40`) and 0x22 (`NTCA 0x74`) is still unknown.
