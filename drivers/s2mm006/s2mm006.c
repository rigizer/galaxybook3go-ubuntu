// SPDX-License-Identifier: GPL-2.0-only
/*
 * Samsung S2MM006 USB-C PD controller + Parade PS8743B DP/USB3 mux
 * (Galaxy Book3 Go, SC7280). Register usage reverse-engineered from Samsung's
 * Windows EmuEC.sys; see notes/typec-s2mm006-re.md in the book3go-port repo.
 *
 * One i2c client per connector (S2MM006 @0x33, 16-bit big-endian register
 * addresses). v1 polls the chip (the PDIC interrupt GPIO is not decoded yet);
 * v2.8 polls every poll_idle_ms (1 s) while nothing is attached.
 *
 * Port with "samsung,dp-mux" (the PS8743B i2c client) does DP alt mode:
 *   StartAlt (0x50 bit0) at probe -> PDIC runs Discover ID/SVID/Mode itself ->
 *   0x1A bit2 Mode: pick pin mask, approve (0x50 bit1) -> Status/Attention
 *   VDO: pick pin (0x51), HPD -> PS8743B reg 0x00 + qmpphy typec_mux + HPD
 *   bridge notify.
 *   v3.2: also tells msm_dp the lane budget of the pin (C/E 4, D/F 2) via the
 *   optional msm symbol msm_dp_typec_set_max_lanes (patch 0024), before HPD.
 *
 * v3.3 (report only, no new i2c writes): usb_power_delivery objects for the
 * port (our sink PDOs, TX_SNK_CAPA 0x680, read once at probe) and the partner
 * (its source PDOs, RX_SRC_CAPA 0xa60), and a power_supply "s2mm006-usbc<N>"
 * (type USB, usb_type C/PD) with online/voltage_now/current_max of the active
 * contract (RDO 0x6a0 + RX_SRC_CAPA, the same reads pd_contract_ma() does).
 *
 * v3.9 automatic DP/PD recovery (no human action), see "recovery" below:
 *   detects a flap storm, a stuck 0x11=0x02, a DP alt partner without HPD,
 *   and failures reported by userspace (book3go-dp-recover watchdog writes
 *   recover_now=9 on link-training/commit failures or connector not
 *   connected). Escalates a) re-send DP mux/pin + StartAlt, b) PD Soft_Reset,
 *   c) PD Hard_Reset (no known S2MM006 register: logged and skipped),
 *   d) CC open by one PDIC reset pulse (partner sees a detach, like a
 *   replug), e) we source: VBUS off (0x4E=0) + CC held open rec_vbus_ms;
 *   we sink: CC held open rec_vbus_ms. Rate-limited, logged "dp-recover:".
 *
 * v3.11 role/discovery recovery for a partner that answers PD but never
 *   enters DP alt mode (2026-10-29 00:28-05:05: we source, 1 sink PDO, "no
 *   alt event ... StartAlt re-arm" only). All off by default (= v3.10):
 *   recover_now=6  PR_SWAP request (control msg 0x0a, TX 0x80 + 0x50 bit6,
 *                  same path as step b), then StartAlt re-arm
 *   recover_now=7  DR_SWAP request (control msg 0x09), then StartAlt re-arm
 *   recover_now=8  step f: deep power cycle: provider off (0x4E=0, we
 *                  source) + PDIC held in reset rec_deep_ms (CC open);
 *                  needs rec_deep_ms > 0 (max 10000)
 *   rec_noalt_s=N  attached, DP enabled, no alt event N s after the two
 *                  StartAlt re-arms = failure (escalates the a..e chain,
 *                  then f if rec_deep_ms > 0); 0 = off (a USB-only partner
 *                  has no alt event either)
 *   read-only "alt-diag" line after the 2nd StartAlt re-arm (0x0e 0x11 0x12
 *   0x14 0x1a 0x1c 0x50 0x51) for comparison with a working attach.
 *
 * v3.10 PS8743B test knobs (all off by default; behaviour then = v3.9):
 *   mux_rewrite=1   re-send reg 0x00 for the current pin/cc now (picks up a
 *                   changed mux_flip_invert without a replug) + typec_mux_set,
 *                   then the step-a HPD re-notify (low, high after 2 s);
 *                   reads back 0 when consumed.
 *   mux_dump=1      log PS8743B 0x00-0x3F once ("PS8743B dump"); reads back 0.
 *   mux_dump_on_write=Y  the same dump after every mode write.
 *   mux_tune=0xRRVV write VV to tuning reg RR (0x32..0x3F only), logged with
 *                   the value before/after; the value is kept and written
 *                   again after every later mode write. mux_tune=0xFFFF
 *                   forgets all kept values (registers are not restored;
 *                   a mux power cycle does that). Reads back 0.
 *   Only the PS8743B client (s->mux) is touched; the knobs are serviced in
 *   the poll work under s->lock (latency <= poll_idle_ms).
 *
 * charger=1 (module param) enables the power-path / charger part:
 *   - sink attach with VBUS: consumer switch 0x4E=0x12, verify 0x1C bit1
 *   - BQ25710 (i2c 0x09 on "samsung,charger-bus") input limit 0x3F from the
 *     PD contract, and a watchdog feed of 0x14/0x15 never above the SBS
 *     gauge (0x0b) ChargingCurrent/ChargingVoltage request, abort >45 C.
 */
#include <linux/auxiliary_bus.h>
#include <linux/bitfield.h>
#include <linux/delay.h>
#include <linux/gpio/consumer.h>
#include <linux/i2c.h>
#include <linux/module.h>
#include <linux/mutex.h>
#include <linux/of.h>
#include <linux/of_graph.h>
#include <linux/power_supply.h>
#include <linux/property.h>
#include <linux/suspend.h>
#include <linux/usb/pd.h>
#include <linux/usb/typec.h>
#include <linux/usb/typec_altmode.h>
#include <linux/usb/typec_dp.h>

void msm_dp_typec_set_max_lanes(int lanes);	/* msm patch 0024 (optional) */
#include <linux/usb/typec_mux.h>
#include <linux/workqueue.h>
#include <drm/bridge/aux-bridge.h>
#include <drm/drm_connector.h>

static bool charger;
module_param(charger, bool, 0444);
MODULE_PARM_DESC(charger, "enable power-path switch + BQ25710 input limit/watchdog feed");

/*
 * v3.0 charge limit (EmuEC ExtSetFull equivalent): at SBS RelativeStateOfCharge
 * >= charge_end the watchdog writes BQ25710 ChargeCurrent 0 (the same register
 * and value the driver already writes after unplug); it resumes the gauge
 * request when the SoC falls to charge_start or below (0 = charge_end - 1).
 * Any read error -> normal charging. 100 = disabled (default). Runtime-writable
 * under /sys/module/s2mm006/parameters/.
 */
static unsigned int charge_end = 100;
static unsigned int charge_start;
static bool charge_parked;
static int charge_soc = -1;
module_param(charge_end, uint, 0644);
MODULE_PARM_DESC(charge_end, "v3.0: stop charging at this battery % (100 = off)");
module_param(charge_start, uint, 0644);
MODULE_PARM_DESC(charge_start, "v3.0: resume charging at or below this % (0 = charge_end - 1)");
module_param(charge_parked, bool, 0444);
MODULE_PARM_DESC(charge_parked, "v3.0 (read-only): charging is currently held off by charge_end");
module_param(charge_soc, int, 0444);
MODULE_PARM_DESC(charge_soc, "v3.0 (read-only): last SBS RelativeStateOfCharge read by the watchdog (-1 = none/error)");

static bool mux_flip_invert;
module_param(mux_flip_invert, bool, 0644);
MODULE_PARM_DESC(mux_flip_invert, "invert the PS8743B orientation bit (test knob)");

static bool dp = true;
module_param(dp, bool, 0444);
MODULE_PARM_DESC(dp, "DP alt mode + HPD to DRM (v2.4 default on; needs msm patches 0010-0012, else the 2nd CRTC fails with -119)");

static bool provider = true;
module_param(provider, bool, 0644);
MODULE_PARM_DESC(provider, "re-arm the provider (VBUS out) path 0x4E=0x09 on SRC attach");

static bool pd_request = true;
module_param(pd_request, bool, 0644);
MODULE_PARM_DESC(pd_request, "after PS_RDY, request the best source PDO within EmuEC power caps");

static unsigned int poll_ms = 100;
module_param(poll_ms, uint, 0644);
MODULE_PARM_DESC(poll_ms, "poll period while a partner is attached, VBUS is present or a PD change is in flight");

/*
 * v2.8: with nothing plugged in, every 100 ms poll was ~5 i2c reads per port
 * (~170 i2c interrupts/s per bus at rest on battery). An attach seen up to
 * 1 s late is fine (the PDIC negotiates by itself); poll_ms resumes as soon
 * as the attached bit or VBUS shows up.
 */
static unsigned int poll_idle_ms = 1000;
module_param(poll_idle_ms, uint, 0644);
MODULE_PARM_DESC(poll_idle_ms, "v2.8: poll period with no partner, no VBUS and no PD change in flight (0 or 100 = v2.7 behaviour)");

static bool rekick = true;
module_param(rekick, bool, 0644);
MODULE_PARM_DESC(rekick, "v2.4: re-arm StartAlt when no alt-mode event follows an attach (dock present at boot)");

static unsigned int pd_max_mv;
module_param(pd_max_mv, uint, 0644);
MODULE_PARM_DESC(pd_max_mv, "v2.7: highest fixed PDO voltage to request in mV (0 = no cap; e.g. 9000 tries PDO2)");

static unsigned int pd_standby_ma = 500;
module_param(pd_standby_ma, uint, 0644);
MODULE_PARM_DESC(pd_standby_ma, "v2.7: BQ25710 input limit from PD Request until the new contract is confirmed (0 = leave it)");

static unsigned int pd_detach_ms = 1500;
module_param(pd_detach_ms, uint, 0644);
MODULE_PARM_DESC(pd_detach_ms, "v2.7: during a PD voltage change, the attached bit must stay clear this long to count as detach");

static bool boot_reset = true;
module_param(boot_reset, bool, 0644);
MODULE_PARM_DESC(boot_reset, "v2.9: pulse the PDIC reset at probe when a partner is attached (N = skip, v2.4 path with StartAlt rekick)");

static unsigned int pd_min_mw = 20000;
module_param(pd_min_mw, uint, 0644);
MODULE_PARM_DESC(pd_min_mw, "v3.7: request a higher PDO only if it gives at least this many mW (0 = always). A ZEUSLAP monitor offering 9 V/1.1 A dropped CC on the request and then cycled VBUS every second, 2026-10-28 22:51");
static unsigned int boot_vbus_cycle_ms;
module_param(boot_vbus_cycle_ms, uint, 0644);
MODULE_PARM_DESC(boot_vbus_cycle_ms, "v2.9: on the first StartAlt re-arm, switch our VBUS off this long first (0 = off)");

static bool boot_srccap;
module_param(boot_srccap, bool, 0644);
MODULE_PARM_DESC(boot_srccap, "v2.9: on the first StartAlt re-arm, rewrite TX_SRC_CAPA 0x660 PDO1 = 0x26019096 like EmuEC init");

static bool reset_init;
module_param(reset_init, bool, 0644);
MODULE_PARM_DESC(reset_init, "v2.9: after the probe PDIC reset, redo EmuEC init: clear stale BOOTDONE, wait for a fresh one, TX_SRC_CAPA PDO1, 0x7FA=1, 0x7FB=7");

static bool kick_dpgo;
module_param(kick_dpgo, bool, 0644);
MODULE_PARM_DESC(kick_dpgo, "v2.9: StartAlt re-arm also sets PD_CTRL1 bit1 (DP-mode go) and clears SBU 0xc0");

static uint kick_msg;
module_param(kick_msg, uint, 0644);
MODULE_PARM_DESC(kick_msg, "v2.9 test: on the first StartAlt re-arm, send this PD header word via TX 0x80 + PD_CTRL1 bit6 (0 = off, 0xd = Soft_Reset)");

static uint reset_pulses = 10;
module_param(reset_pulses, uint, 0644);
MODULE_PARM_DESC(reset_pulses, "v2.9: PDIC reset pulses at probe (EmuEC port1: 10 x 30 ms)");
static uint reset_pulse_ms = 30;
module_param(reset_pulse_ms, uint, 0644);

static bool recover = true;
module_param(recover, bool, 0644);
MODULE_PARM_DESC(recover, "v3.9: automatic DP/PD recovery");
static int recover_now;
module_param(recover_now, int, 0644);
MODULE_PARM_DESC(recover_now, "v3.9: 1..5 run recovery step a..e now (test), v3.11: 6 PR_SWAP, 7 DR_SWAP, 8 step f deep cycle; 9 = failure report from userspace (escalate, rate-limited); reads back 0 when consumed");
static bool recover_sim;
module_param(recover_sim, bool, 0644);
MODULE_PARM_DESC(recover_sim, "v3.9 test: treat HPD as missing so the no-HPD detector escalates; cleared when the chain is used up");
static uint rec_interval_s = 20;
module_param(rec_interval_s, uint, 0644);
MODULE_PARM_DESC(rec_interval_s, "v3.9: minimum seconds between recovery actions");
static uint rec_hpd_s = 25;
module_param(rec_hpd_s, uint, 0644);
MODULE_PARM_DESC(rec_hpd_s, "v3.9: DP alt partner without HPD this long = failure");
static uint rec_stuck_s = 8;
module_param(rec_stuck_s, uint, 0644);
MODULE_PARM_DESC(rec_stuck_s, "v3.9: 0x11 reads 0x02 (attached, no type) this long = stuck PD");
static uint rec_flaps = 8;
module_param(rec_flaps, uint, 0644);
MODULE_PARM_DESC(rec_flaps, "v3.9: this many attach/detach changes within 30 s = flap storm");
static uint rec_max_hour = 12;
module_param(rec_max_hour, uint, 0644);
MODULE_PARM_DESC(rec_max_hour, "v3.9: at most this many recovery actions per hour");
static uint rec_vbus_ms = 1500;
module_param(rec_vbus_ms, uint, 0644);
MODULE_PARM_DESC(rec_vbus_ms, "v3.9: step e: VBUS off / CC open time (max 3000)");
static uint rec_deep_ms;
module_param(rec_deep_ms, uint, 0644);
MODULE_PARM_DESC(rec_deep_ms, "v3.11: step f (deep power cycle) VBUS off / CC open time, 0 = step f off (max 10000)");
/* v3.12: our 5 V source PDO current (TX_SRC_CAPA 0x660 word1 bits 9:0) */
static uint src_cur_ma;
module_param(src_cur_ma, uint, 0644);
MODULE_PARM_DESC(src_cur_ma, "v3.12: 5V source PDO current in mA, rounded down to 900/1500/3000; 0 = leave the PDIC value (EmuEC/Windows: 5V 1.5A). Applied at probe, on detach and when changed; takes effect at the next attach (or at once with src_renego)");
static uint src_min_soc;
module_param(src_min_soc, uint, 0644);
MODULE_PARM_DESC(src_min_soc, "v3.12: offer more than 1500 mA only while the battery SoC is at least this % (0 = no SoC gate)");
static bool src_renego;
module_param(src_renego, bool, 0644);
MODULE_PARM_DESC(src_renego, "v3.12: after a change while we source, send Soft_Reset (TX 0x80 msg 0x0d) so the PDIC re-sends Source_Capabilities (unverified on hardware)");
/* v3.12: ZEUSLAP 9 V policy (CHANGES §150) */
static bool zeus_9v = true;
module_param(zeus_9v, bool, 0644);
MODULE_PARM_DESC(zeus_9v, "v3.12: ZEUSLAP caps (0x0e01903c + 0x0002d06e): request 9 V despite pd_min_mw / DP-partner rule; re-request on 5 V without alt after 3 s, then 4 s, max 2 per session");
#define ZEUS_PDO1	0x0e01903c
#define ZEUS_PDO2	0x0002d06e
static uint rec_noalt_s;
module_param(rec_noalt_s, uint, 0644);
MODULE_PARM_DESC(rec_noalt_s, "v3.11: attached partner with no alt event this long after the StartAlt re-arms = failure (0 = off)");

/* v3.10 PS8743B test knobs */
static int mux_rewrite;
module_param(mux_rewrite, int, 0644);
MODULE_PARM_DESC(mux_rewrite, "v3.10 test: 1 = re-write the PS8743B mode for the current pin/cc now + HPD re-notify; reads back 0");
static int mux_dump;
module_param(mux_dump, int, 0644);
MODULE_PARM_DESC(mux_dump, "v3.10 test: 1 = log PS8743B regs 0x00-0x3F once; reads back 0");
static bool mux_dump_on_write;
module_param(mux_dump_on_write, bool, 0644);
MODULE_PARM_DESC(mux_dump_on_write, "v3.10 test: log PS8743B regs 0x00-0x3F after every mode write");
static uint mux_tune;
module_param(mux_tune, uint, 0644);
MODULE_PARM_DESC(mux_tune, "v3.10 test: 0xRRVV writes VV to PS8743B reg RR (0x32..0x3F), kept and re-applied after mode writes; 0xFFFF forgets; reads back 0");
#define PS_TUNE_FIRST	0x32
#define PS_TUNE_LAST	0x3f
static s16 ps_tune[PS_TUNE_LAST - PS_TUNE_FIRST + 1] = {
	[0 ... PS_TUNE_LAST - PS_TUNE_FIRST] = -1 };

static bool pd_debug;
module_param(pd_debug, bool, 0644);
MODULE_PARM_DESC(pd_debug, "v2.7: log every interrupt byte and PD/VBUS status change");

/* S2MM006 registers (16-bit address) */
#define S2_INT_FIRST		0x02	/* 0x02..0x07 BC,CC,PD,FACTORY,PROT,PD2 */
#define S2_INT_NUM		6
#define S2_BC_INT_BOOTDONE	BIT(5)
#define S2_MUIC_STATUS		0x0e	/* bit0 vbus */
#define S2_CC_STATUS0		0x11	/* 7:4 attach type, 3:2 Rp, 1 attached */
#define S2_CC_STATUS1		0x12	/* 1:0 active cc (1=CC1, 2=CC2) */
#define S2_PD_STATUS		0x14	/* 1:0 psready, 2 DFP, 3 SRC */
#define S2_ALT_EVENT		0x1a
#define S2_PATH_STATUS		0x1c	/* 0 provider, 1 consumer, 2 discharging */
#define S2_SBU_CTRL		0x28
#define S2_PATH_CTRL		0x4e
#define S2_PATH_CONSUMER	0x12
#define S2_PATH_PROVIDER	0x09
#define S2_TX_REQ		0x80	/* {0x00001002, RDO}, then 0x50 bit6 */
#define S2_PD_CTRL1		0x50	/* 0 StartAlt, 1 approve DP mode */
#define S2_DP_PIN		0x51
#define S2_TX_SNK_CAPA		0x680	/* v3.3 reads it; written only by reset_init */
#define S2_RDO			0x6a0
#define S2_RX_SRC_CAPA		0xa60
#define S2_VDM_MODES		0xb20
#define S2_VDM_ATTENTION	0xb80
#define S2_VDM_DP_STATUS	0xba0

#define ALT_EV_MODE		BIT(2)
#define ALT_EV_DP_STATUS	BIT(5)
#define ALT_EV_DP_CONFIG	BIT(6)
#define ALT_EV_ATTENTION	BIT(7)

/* PDIC pin codes (0x51) */
enum { PIN_A = 1, PIN_C = 2, PIN_D = 3, PIN_E = 4, PIN_B = 5, PIN_F = 6 };

/* PS8743B */
#define PS_MODE			0x00
#define PS_MODE_SAFE		0xab
#define PS_MODE_USB3		0xba
#define PS_MODE_DP4		0xeb
#define PS_MODE_DP2_USB3	0xfb
#define PS_MODE_FLIP		0x04	/* set when "cc == 0" in EmuEC */

/* BQ25710 / SBS */
#define BQ_ADDR			0x09
#define SBS_ADDR		0x0b
#define BQ_CHG_CURRENT		0x14
#define BQ_CHG_VOLTAGE		0x15
#define BQ_IIN_HOST		0x3f
#define BQ_MANUF_ID		0xfe
#define SBS_TEMP		0x08
#define SBS_CHG_CURRENT		0x14
#define SBS_CHG_VOLTAGE		0x15
#define SBS_RSOC		0x0d	/* RelativeStateOfCharge, % */
#define TEMP_ABORT_DC		450	/* 45.0 C */

/* v2.7 PD upgrade state, per attach session */
enum { PD_IDLE, PD_WAIT, PD_DONE, PD_FAILED };
static const char * const pd_state_name[] = { "idle", "wait", "done", "failed" };
#define PD_INT_MSG		BIT(0)	/* PD_INT 0x04: PD message received */
#define PD_INT_PSRDY		BIT(1)	/* PD_INT 0x04: PS_RDY */
#define PD_WINDOW_MS		3000	/* request -> this: blips count as PD failure */
#define PD_CONFIRM_MS		1500	/* no PS_RDY int: stable this long = confirmed */
#define PD_FORGET_MS		5000	/* unplugged this long: forget a failed upgrade */
#define PD_MAX_FAILS		2	/* then never again until module reload */

struct s2mm006 {
	struct device *dev;
	struct i2c_client *client;
	struct i2c_client *mux;		/* PS8743B, DP port only */
	struct i2c_adapter *chg_bus;
	struct delayed_work work;
	struct notifier_block pm_nb;	/* v3.4: re-send the Type-C mux state before system suspend */
	int mux_resend;			/* v3.4: re-sends left after a detach */
	bool dp_parked;			/* v3.5: pin C/E DP parked across system suspend */
	unsigned long hpd_kick;		/* v3.6: re-raise HPD at this jiffy after resume, 0 none */
	struct mutex lock;
	u32 index;

	/* v3.9 recovery */
	int rec_step;			/* next step 1..6 (a..f), 7 = chain used up this session */
	unsigned long rec_last;		/* last action, 0 none */
	unsigned long rec_hour;		/* start of the hourly budget window */
	int rec_hour_n;
	unsigned long flap_win;
	int flap_n;
	unsigned long stuck_since;	/* 0x11 == 0x02 first seen, 0 none */
	unsigned long nohpd_since;	/* DP alt entered, HPD low since, 0 none */
	unsigned long noalt_since;	/* v3.11: attached, no alt event after re-arms, since */
	unsigned long hpd_since;	/* HPD high since, 0 none */
	bool rec_budget_logged;

	struct typec_port *port;
	struct typec_partner *partner;
	struct typec_altmode *partner_dp;	/* v3.1: DP SVID altmode of the partner (sysfs only) */
	struct typec_switch *sw;
	struct typec_mux *tmux;
	struct auxiliary_device *bridge;
	struct typec_altmode dp_alt;

	bool attached;
	int cc;				/* 1 or 2 */
	bool consumer;
	u8 pin_mask;
	u8 pin;
	bool hpd;
	int dp_lanes;			/* v3.2: last lane budget sent to msm_dp */
	int mux_mode;			/* last PS8743B mode written, -1 none */
	int typec_state;		/* last TYPEC_ state sent */
	bool chg_abort;
	int iin_ma;
	int att_type;			/* 0x11[7:4] at attach: 1 we sink, 2 we source */
	int req_tries;			/* PD Requests sent this attach */
	unsigned long att_jiffies;
	unsigned long prov_jiffies;
	struct gpio_desc *reset;	/* v2.5: optional PDIC reset (port 1: gpio78) */
	bool alt_seen;			/* any 0x1A event this attach */
	int kicks;			/* StartAlt re-arms this attach */

	/* v2.7 PD upgrade */
	int pd_state;			/* PD_* */
	int pd_req_pos;			/* PDO requested, 0 none */
	int pd_from_pos;		/* PDO before the request */
	int pd_fails;			/* failed upgrades since load (sticky) */
	bool pd_sticky;			/* last upgrade failed: no retry on re-attach */
	bool pd_psrdy;			/* PD_INT PS_RDY seen since the request */
	unsigned long pd_req_jiffies;
	unsigned long det_jiffies;	/* attached bit first seen clear (debounce), 0 none */
	unsigned long detach_jiffies;	/* last real detach */
	u32 src_pdo;			/* v3.12: last TX_SRC_CAPA PDO1 we wrote (0 = untouched) */
	u32 src_try;			/* v3.12: mA last tried by src_caps_check */
	bool zeus;			/* v3.12: partner caps = ZEUSLAP with adapter */
	int zeus_tries;			/* v3.12: 9 V re-requests this session */
	unsigned long zeus_next;	/* v3.12: earliest next re-request */
	u8 last_pd, last_vbus;

	/* v3.3 PD info (report only) */
	struct usb_power_delivery *port_pd, *partner_pd;
	struct usb_power_delivery_capabilities *port_snk, *partner_src;
	struct power_supply *psy;
	struct power_supply_desc psy_desc;
	bool pdinfo_dirty;		/* re-read RDO/source caps at the next settled contract */
	int pdinfo_state;		/* pd_state at the last read */
	int psy_online, psy_type, psy_mv, psy_ma;	/* cached; get_property does no i2c */
};

static unsigned long next_wd;		/* shared: one BQ25710 */

static DEFINE_MUTEX(s2_chg_lock);	/* serialises charger + consumer switch across ports */

/* ---------- raw access ---------- */
static int s2_read(struct s2mm006 *s, u16 reg, void *buf, u16 len)
{
	u8 a[2] = { reg >> 8, reg & 0xff };
	struct i2c_msg m[2] = {
		{ .addr = s->client->addr, .len = 2, .buf = a },
		{ .addr = s->client->addr, .flags = I2C_M_RD, .len = len, .buf = buf },
	};
	int ret = i2c_transfer(s->client->adapter, m, 2);

	return ret == 2 ? 0 : (ret < 0 ? ret : -EIO);
}

static int s2_read8(struct s2mm006 *s, u16 reg, u8 *v)
{
	return s2_read(s, reg, v, 1);
}

static int s2_write(struct s2mm006 *s, u16 reg, const void *buf, u16 len)
{
	u8 b[34];
	struct i2c_msg m = { .addr = s->client->addr, .len = len + 2, .buf = b };
	int ret;

	if (len > 32)
		return -EINVAL;
	b[0] = reg >> 8;
	b[1] = reg & 0xff;
	memcpy(b + 2, buf, len);
	ret = i2c_transfer(s->client->adapter, &m, 1);
	return ret == 1 ? 0 : (ret < 0 ? ret : -EIO);
}

static int s2_write8(struct s2mm006 *s, u16 reg, u8 v)
{
	dev_dbg(s->dev, "w %03x=%02x\n", reg, v);
	return s2_write(s, reg, &v, 1);
}

static int s2_update8(struct s2mm006 *s, u16 reg, u8 mask, u8 val)
{
	u8 v;
	int ret = s2_read8(s, reg, &v);

	if (ret)
		return ret;
	return s2_write8(s, reg, (v & ~mask) | (val & mask));
}

static int ps_write(struct s2mm006 *s, u8 reg, u8 val)
{
	return i2c_smbus_write_byte_data(s->mux, reg, val);
}

/* v3.10: read-only dump of PS8743B 0x00-0x3F */
static void ps_dump(struct s2mm006 *s, const char *why)
{
	u8 b[0x40];
	int i, v;

	if (!s->mux)
		return;
	for (i = 0; i < 0x40; i++) {
		v = i2c_smbus_read_byte_data(s->mux, i);
		if (v < 0) {
			dev_info(s->dev, "PS8743B dump (%s): read %#04x failed %d\n", why, i, v);
			return;
		}
		b[i] = v;
	}
	for (i = 0; i < 0x40; i += 16)
		dev_info(s->dev, "PS8743B dump (%s) %02x: %*ph\n", why, i, 16, b + i);
}

static void ps_tune_write(struct s2mm006 *s, u8 reg, u8 val)
{
	int old = i2c_smbus_read_byte_data(s->mux, reg);
	int ret = ps_write(s, reg, val);
	int now = i2c_smbus_read_byte_data(s->mux, reg);

	dev_info(s->dev, "PS8743B tune %#04x: %#x -> %#04x (write %d, read back %#x)\n",
		 reg, old, val, ret, now);
}

/* v3.10: kept tuning values, written after each mode write (none by default) */
static void ps_tune_reapply(struct s2mm006 *s)
{
	int i;

	for (i = 0; i < ARRAY_SIZE(ps_tune); i++)
		if (ps_tune[i] >= 0)
			ps_tune_write(s, PS_TUNE_FIRST + i, ps_tune[i]);
}

static int smbus_rw(struct i2c_adapter *a, u16 addr, bool wr, u8 cmd, u16 *val)
{
	union i2c_smbus_data d;
	int ret;

	if (wr)
		d.word = *val;
	ret = i2c_smbus_xfer(a, addr, 0, wr ? I2C_SMBUS_WRITE : I2C_SMBUS_READ,
			     cmd, I2C_SMBUS_WORD_DATA, &d);
	if (!ret && !wr)
		*val = d.word;
	return ret;
}

/* ---------- DP / mux ---------- */
static u8 choose_pin(u8 mask, bool multi)
{
	static const u8 ord_multi[] = { PIN_D, PIN_B, PIN_F, PIN_C, PIN_E, PIN_A };
	static const u8 ord_single[] = { PIN_C, PIN_E, PIN_A, PIN_D, PIN_B, PIN_F };
	/* mask bits: A=0x01 B=0x02 C=0x04 D=0x08 E=0x10 F=0x20 */
	static const u8 bit[] = { [PIN_A] = 0x01, [PIN_B] = 0x02, [PIN_C] = 0x04,
				  [PIN_D] = 0x08, [PIN_E] = 0x10, [PIN_F] = 0x20 };
	const u8 *o = multi ? ord_multi : ord_single;
	int i;

	for (i = 0; i < 6; i++)
		if (mask & bit[o[i]])
			return o[i];
	return 0;
}

/* v3.2: lane budget for msm_dp; optional symbol (msm patch 0024), no hard dependency */
static void dp_set_lanes(struct s2mm006 *s, int lanes)
{
	void (*fn)(int) = symbol_get(msm_dp_typec_set_max_lanes);

	if (lanes != s->dp_lanes)
		dev_info(s->dev, "DP pin %d: %d lanes%s\n", s->pin, lanes,
			 fn ? "" : " (msm_dp_typec_set_max_lanes missing, DT limit only)");
	s->dp_lanes = lanes;
	if (fn) {
		fn(lanes);
		symbol_put(msm_dp_typec_set_max_lanes);
	}
}

static void apply_mux(struct s2mm006 *s)
{
	struct typec_displayport_data dpd = {};
	struct typec_mux_state st = {};
	int ps, tstate, ret;
	bool cc0;

	if (!s->attached) {
		ps = PS_MODE_SAFE;
		tstate = TYPEC_STATE_SAFE;
	} else if (s->pin == PIN_C || s->pin == PIN_E) {
		ps = PS_MODE_DP4;
		tstate = TYPEC_DP_STATE_C;
		dp_set_lanes(s, 4);
		if (s->dp_parked) {	/* v3.6: suspend as pin D: PHY USB3DP, DP 2 lanes */
			tstate = TYPEC_DP_STATE_D;
			dp_set_lanes(s, 2);
		}
	} else if (s->pin == PIN_D || s->pin == PIN_F) {
		ps = PS_MODE_DP2_USB3;
		tstate = TYPEC_DP_STATE_D;
		dp_set_lanes(s, 2);
	} else {
		ps = PS_MODE_USB3;
		tstate = TYPEC_STATE_USB;
	}

	/*
	 * Flip bit (0x04) is needed when the active CC is CC2 (0x12[1:0]==2).
	 * Measured 2026-09-27: dock on CC2, 0xfb -> no USB3; 0xff -> SuperSpeed
	 * hub enumerated at once. v1/v2 had this inverted.
	 */
	cc0 = s->cc == 2;
	if (mux_flip_invert)
		cc0 = !cc0;
	if (ps != PS_MODE_SAFE && cc0)
		ps |= PS_MODE_FLIP;

	if (s->mux && ps != s->mux_mode) {
		ret = ps_write(s, PS_MODE, ps);
		dev_info(s->dev, "PS8743B mode %#04x (pin %d cc%d): %d\n", ps, s->pin, s->cc, ret);
		if (!ret)
			s->mux_mode = ps;
		ps_tune_reapply(s);	/* v3.10: no-op unless mux_tune was used */
		if (mux_dump_on_write)
			ps_dump(s, "mode write");
	}

	if (tstate == s->typec_state && tstate != TYPEC_DP_STATE_C && tstate != TYPEC_DP_STATE_D)
		return;

	/* the PS8743B does the flip; the SoC side stays normal */
	typec_switch_set(s->sw, TYPEC_ORIENTATION_NORMAL);

	if (tstate == TYPEC_DP_STATE_C || tstate == TYPEC_DP_STATE_D) {
		dpd.status = DP_STATUS_ENABLED;
		if (s->hpd)
			dpd.status |= DP_STATUS_HPD_STATE;
		dpd.conf = DP_CONF_SET_PIN_ASSIGN(BIT(tstate - TYPEC_STATE_MODAL));
		st.alt = &s->dp_alt;
		st.data = &dpd;
	}
	st.mode = tstate;
	ret = typec_mux_set(s->tmux, &st);
	if (ret)
		dev_err(s->dev, "typec_mux_set(%d): %d\n", tstate, ret);
	s->typec_state = tstate;
}

static void notify_hpd(struct s2mm006 *s, bool hpd)
{
	if (dp && s->bridge)
		drm_aux_hpd_bridge_notify(&s->bridge->dev,
					  hpd ? connector_status_connected :
						connector_status_disconnected);
}

static void handle_dp_status_vdo(struct s2mm006 *s, u32 vdo)
{
	bool multi = vdo & BIT(4);
	bool hpd = vdo & BIT(7);
	bool irq = vdo & BIT(8);
	u8 pin = choose_pin(s->pin_mask, multi);

	dev_info(s->dev, "DP status vdo %#x: hpd %d irq %d multi %d mask %#x -> pin %d\n",
		 vdo, hpd, irq, multi, s->pin_mask, pin);
	if (pin && pin != s->pin) {
		s2_update8(s, S2_DP_PIN, 0x07, pin);
		s->pin = pin;
	}
	s->hpd = hpd;
	apply_mux(s);
	notify_hpd(s, hpd);
}

static void handle_alt(struct s2mm006 *s)
{
	u8 ev;
	__le32 w[3];

	if (s2_read8(s, S2_ALT_EVENT, &ev) || !ev)
		return;
	s2_write8(s, S2_ALT_EVENT, 0);
	s->alt_seen = true;
	dev_info(s->dev, "alt event %#x\n", ev);

	/* v3.12: log the partner's Discover Identity (for later VID/PID gating) */
	if (ev & BIT(0)) {
		__le32 id[5];

		if (!s2_read(s, 0xae0, id, sizeof(id)))
			dev_info(s->dev, "identity: vdm %#x id_hdr %#x VID %04x PID %04x bcd %04x\n",
				 le32_to_cpu(id[1]), le32_to_cpu(id[2]), le32_to_cpu(id[2]) & 0xffff,
				 le32_to_cpu(id[4]) >> 16, le32_to_cpu(id[4]) & 0xffff);
	}

	if (ev & ALT_EV_MODE && !s2_read(s, S2_VDM_MODES, w, sizeof(w))) {
		u32 hdr = le32_to_cpu(w[1]), vdo = le32_to_cpu(w[2]);

		dev_info(s->dev, "modes: vdm %#x vdo %#x\n", hdr, vdo);
		if ((hdr >> 16) == USB_TYPEC_DP_SID && (vdo & 3) != 2) {
			s->pin_mask = (vdo & BIT(6)) ? (vdo >> 16) & 0xff : (vdo >> 8) & 0xff;
			if (s->mux)
				s2_update8(s, S2_SBU_CTRL, 0xc0, 0);
			s2_update8(s, S2_PD_CTRL1, BIT(1), BIT(1));
			/*
			 * v3.1: publish the partner's DP alt mode in sysfs
			 * (port0-partner.0/svid = ff01, vdo). Report only: the
			 * port has no DP altmode of its own, so the typec
			 * displayport driver never binds and nothing is sent.
			 */
			if (!IS_ERR_OR_NULL(s->partner) && !s->partner_dp) {
				struct typec_altmode_desc ad = {
					.svid = USB_TYPEC_DP_SID, .mode = USB_TYPEC_DP_MODE, .vdo = vdo,
				};
				struct typec_altmode *a = typec_partner_register_altmode(s->partner, &ad);

				if (IS_ERR(a))
					dev_warn(s->dev, "partner DP altmode: %ld\n", PTR_ERR(a));
				else
					s->partner_dp = a;
			}
		}
	}
	if (ev & ALT_EV_DP_STATUS && !s2_read(s, S2_VDM_DP_STATUS, w, sizeof(w)))
		handle_dp_status_vdo(s, le32_to_cpu(w[2]));
	if (ev & ALT_EV_ATTENTION && !s2_read(s, S2_VDM_ATTENTION, w, sizeof(w)))
		handle_dp_status_vdo(s, le32_to_cpu(w[2]));
	if (ev & ALT_EV_DP_CONFIG) {
		dev_info(s->dev, "DP configured, pin %d\n", s->pin);
		apply_mux(s);
	}
}

/* ---------- charger ---------- */
static int pd_contract_ma(struct s2mm006 *s, int *mv)
{
	__le32 rdo[2], caps[8];
	u32 r, pdo;
	int pos, ma;

	if (s2_read(s, S2_RDO, rdo, sizeof(rdo)) || s2_read(s, S2_RX_SRC_CAPA, caps, sizeof(caps)))
		return -EIO;
	r = le32_to_cpu(rdo[1]);
	pos = (r >> 28) & 7;
	if (pos < 1 || pos > 7)
		return -EINVAL;
	pdo = le32_to_cpu(caps[pos]);	/* word0 is a header, PDO n at word n */
	*mv = ((pdo >> 10) & 0x3ff) * 50;
	ma = (r & 0x3ff) * 10;			/* RDO max current */
	return min_t(int, ma, (pdo & 0x3ff) * 10);
}

static int pdo_cap_ma(int mv, int ma)
{
	int capw;

	if (mv <= 0 || mv > 20000)
		return 0;
	capw = mv <= 5000 ? 15000 : mv <= 9000 ? 25000 : mv <= 12000 ? 36000 :
	       mv <= 15000 ? 40000 : 30000;
	return min3(ma, capw * 1000 / mv, 3000);
}

static int pd_rdo_pos(struct s2mm006 *s)
{
	__le32 rdo[2];

	if (s2_read(s, S2_RDO, rdo, sizeof(rdo)))
		return -EIO;
	return (le32_to_cpu(rdo[1]) >> 28) & 7;
}

/* v2.7: one line per source PDO, so the object positions can be checked */
static void pd_dump_caps(struct s2mm006 *s, const __le32 *caps)
{
	int i, n = (le32_to_cpu(caps[0]) >> 12) & 7;

	dev_info(s->dev, "source caps: hdr %#x, %d objects\n", le32_to_cpu(caps[0]), n);
	for (i = 1; i <= n && i < 8; i++) {
		u32 p = le32_to_cpu(caps[i]);

		switch (p >> 30) {
		case 0:
			dev_info(s->dev, "  PDO%d %#010x fixed %d mV %d mA\n", i, p,
				 ((p >> 10) & 0x3ff) * 50, (p & 0x3ff) * 10);
			break;
		case 3:
			dev_info(s->dev, "  PDO%d %#010x APDO(%u) %d-%d mV %d mA\n", i, p,
				 (p >> 28) & 3, ((p >> 8) & 0xff) * 100,
				 ((p >> 17) & 0xff) * 100, (p & 0x7f) * 50);
			break;
		default:
			dev_info(s->dev, "  PDO%d %#010x %s\n", i, p,
				 (p >> 30) == 1 ? "battery" : "variable");
		}
	}
}

/*
 * EmuEC select_pdo: pick the fixed PDO with the most power under the caps.
 * v2.7: returns the requested position (0 = nothing sent), honours
 * pd_max_mv, and drops the input limit to pd_standby_ma first: between
 * Accept and PS_RDY a sink must stay at pSnkStdby (2.5 W), and the v2.6
 * driver kept the BQ25710 at 2850 mA (14 W) through the 5 -> 15 V change.
 */
static int pd_select_best(struct s2mm006 *s)
{
	__le32 caps[8], rdo[2], tx[2];
	int i, n, cur, best = 0, best_ma = 0, best_mw = 0;
	u16 v;

	if (s2_read(s, S2_RDO, rdo, sizeof(rdo)) || s2_read(s, S2_RX_SRC_CAPA, caps, sizeof(caps)))
		return -EIO;
	cur = (le32_to_cpu(rdo[1]) >> 28) & 7;
	n = (le32_to_cpu(caps[0]) >> 12) & 7;
	pd_dump_caps(s, caps);
	for (i = 1; i <= n && i < 8; i++) {
		u32 p = le32_to_cpu(caps[i]);
		int mv = ((p >> 10) & 0x3ff) * 50, ma;

		if (p >> 30)		/* fixed supplies only */
			continue;
		if (pd_max_mv && mv > pd_max_mv)
			continue;
		ma = pdo_cap_ma(mv, (p & 0x3ff) * 10);
		if (ma * mv / 1000 > best_mw) {
			best_mw = ma * mv / 1000;
			best = i;
			best_ma = ma;
		}
	}
	s->req_tries++;
	/*
	 * v3.12: ZEUSLAP 16" with its adapter (5V 0.6A + 9V 1.1A) enables DP
	 * alt mode only after a 9 V contract (CHANGES §150). Bypass the v3.8
	 * DP-partner rule and pd_min_mw for exactly that PDO pair.
	 */
	s->zeus = zeus_9v && n == 2 && le32_to_cpu(caps[1]) == ZEUS_PDO1 &&
		  le32_to_cpu(caps[2]) == ZEUS_PDO2;
	if (s->zeus && best == 2 && cur != 2) {
		dev_info(s->dev, "PD: ZEUSLAP caps, 9 V request (try %d, no alt yet %d)\n",
			 s->zeus_tries, !s->alt_seen);
		goto request;
	}
	if (best && best != cur && s->mux && (s->alt_seen || s->pin_mask)) {
		/* v3.8: never renegotiate with a DP alt-mode partner (monitor PD hang, 22:51) */
		dev_info(s->dev, "PD: staying on PDO%d (DP alt-mode partner)\n", cur);
		return 0;
	}
	if (best && best != cur && pd_min_mw && best_mw < pd_min_mw) {
		dev_info(s->dev, "PD: staying on PDO%d (best PDO%d %d mW < pd_min_mw %u)\n", cur, best, best_mw, pd_min_mw);
		return 0;
	}
	if (!best || best == cur) {
		dev_info(s->dev, "PD: staying on PDO%d (best PDO%d, cap %u mV)\n", cur, best, pd_max_mv);
		return 0;
	}
request:
	if (pd_standby_ma && s->consumer) {
		v = (pd_standby_ma / 50) << 8;
		if (!smbus_rw(s->chg_bus, BQ_ADDR, true, BQ_IIN_HOST, &v)) {
			dev_info(s->dev, "BQ25710 IIN_HOST=%#06x (%u mA standby until PS_RDY)\n",
				 v, pd_standby_ma);
			s->iin_ma = pd_standby_ma;
		}
		msleep(5);
	}
	tx[0] = cpu_to_le32(0x00001002);
	tx[1] = cpu_to_le32(best << 28 | 3 << 24 | (best_ma / 10) << 10 | (best_ma / 10));
	dev_info(s->dev, "PD request PDO%d (%d mW, %d mA) rdo %#x (was PDO%d)\n",
		 best, best_mw, best_ma, le32_to_cpu(tx[1]), cur);
	s->pd_from_pos = cur;
	if (s2_write(s, S2_TX_REQ, tx, sizeof(tx)) || s2_update8(s, S2_PD_CTRL1, BIT(6), BIT(6)))
		return -EIO;
	return best;
}

static void pd_fail(struct s2mm006 *s, const char *why)
{
	if (s->pd_state == PD_FAILED)
		return;
	s->pd_state = PD_FAILED;
	s->pd_sticky = true;
	s->pd_fails++;
	s->iin_ma = 0;		/* re-derive the input limit from what the PDIC holds now */
	dev_warn(s->dev, "PD upgrade PDO%d -> PDO%d failed %ums after the request: %s; no retry this session (fail #%d%s)\n",
		 s->pd_from_pos, s->pd_req_pos, jiffies_to_msecs(jiffies - s->pd_req_jiffies),
		 why, s->pd_fails, s->pd_fails >= PD_MAX_FAILS ? ", disabled until reload" : "");
}

static bool pd_in_window(struct s2mm006 *s)
{
	return s->pd_state == PD_WAIT ||
	       (s->pd_req_pos && s->pd_state == PD_DONE &&
		time_before(jiffies, s->pd_req_jiffies + msecs_to_jiffies(PD_WINDOW_MS)));
}

/* v2.7: the contract counts only after PS_RDY (or a quiet PD_CONFIRM_MS) */
static void pd_track(struct s2mm006 *s, u8 cc0, u8 pd, u8 vbus, const u8 *ints)
{
	unsigned int el = jiffies_to_msecs(jiffies - s->pd_req_jiffies);
	int pos;

	if (s->pd_state != PD_WAIT)
		return;
	if (memchr_inv(ints, 0, S2_INT_NUM) || pd != s->last_pd || vbus != s->last_vbus)
		dev_info(s->dev, "PD +%ums: int %*ph 0x11 %#x 0x14 %#x 0x0e %#x\n",
			 el, S2_INT_NUM, ints, cc0, pd, vbus);
	if (ints[2] & PD_INT_PSRDY && !s->pd_psrdy) {
		s->pd_psrdy = true;
		dev_info(s->dev, "PD +%ums: PS_RDY (PD_INT %#x)\n", el, ints[2]);
	} else if (ints[2] & PD_INT_MSG) {
		dev_info(s->dev, "PD +%ums: PD message (Accept/Reject/other, PD_INT %#x)\n", el, ints[2]);
	}
	if (ints[4])
		dev_warn(s->dev, "PD +%ums: PROTECTION_INT %#x (bit1 OCP, bit2 OVP)\n", el, ints[4]);
	if (!(vbus & BIT(0))) {
		pd_fail(s, "VBUS lost (source hard reset?)");
		return;
	}
	pos = pd_rdo_pos(s);
	if (pos < 0)
		return;
	if (el >= 200 && (pd & 3) == 1 && pos != s->pd_req_pos) {
		pd_fail(s, pos == 1 ? "PDIC back on PDO1 (Reject or hard reset)" : "RDO changed");
		return;
	}
	if ((pd & 3) == 1 && pos == s->pd_req_pos &&
	    (s->pd_psrdy || el >= PD_CONFIRM_MS)) {
		s->pd_state = PD_DONE;
		s->iin_ma = 0;
		dev_info(s->dev, "PD contract PDO%d confirmed %ums after the request (%s)\n",
			 pos, el, s->pd_psrdy ? "PS_RDY" : "no PS_RDY int seen, stable");
		return;
	}
	if (el >= PD_WINDOW_MS)
		pd_fail(s, "no contract");
}

static void pd_upgrade(struct s2mm006 *s)
{
	int pos;

	if (s->pd_state != PD_IDLE || !time_after(jiffies, s->att_jiffies + HZ))
		return;
	pos = pd_select_best(s);
	if (pos <= 0) {
		s->pd_state = PD_DONE;
		return;
	}
	s->pd_req_pos = pos;
	s->pd_req_jiffies = jiffies;
	s->pd_psrdy = false;
	s->pd_state = PD_WAIT;
}

/* v2.7: during a PD voltage change, hold a cleared attached bit */
static bool pd_hold_detach(struct s2mm006 *s, u8 cc0, u8 pd, u8 vbus)
{
	if (!pd_detach_ms)
		return false;
	if (!s->det_jiffies) {
		if (!pd_in_window(s))
			return false;
		s->det_jiffies = jiffies | 1;
		dev_warn(s->dev, "attached bit clear %ums after PD request (0x11 %#x 0x14 %#x 0x0e %#x): holding detach up to %u ms\n",
			 jiffies_to_msecs(jiffies - s->pd_req_jiffies), cc0, pd, vbus, pd_detach_ms);
		pd_fail(s, "attached bit dropped");
	}
	return time_before(jiffies, s->det_jiffies + msecs_to_jiffies(pd_detach_ms));
}

static void set_input_limit(struct s2mm006 *s)
{
	int mv = 0, ma = pd_contract_ma(s, &mv);
	u16 v;

	if (ma <= 0)
		return;
	ma = pdo_cap_ma(mv, ma) * 95 / 100;
	if (ma <= 0)
		return;
	if (ma == s->iin_ma)
		return;
	v = (ma / 50) << 8;
	if (!smbus_rw(s->chg_bus, BQ_ADDR, true, BQ_IIN_HOST, &v)) {
		dev_info(s->dev, "BQ25710 IIN_HOST=%#06x (%d mA, contract %d mV)\n", v, ma, mv);
		s->iin_ma = ma;
	}
}

/* v3.0: hold ChargeCurrent at 0 between charge_end and charge_start */
static void charge_limit_apply(struct s2mm006 *s, u16 *rc)
{
	unsigned int end = READ_ONCE(charge_end), start = READ_ONCE(charge_start);
	bool was = charge_parked;
	u16 soc;

	if (end == 0 || end >= 100) {
		charge_parked = false;
		charge_soc = -1;
		if (was)
			dev_info(s->dev, "charge limit off: resume gauge request %u mA\n", *rc);
		return;
	}
	if (!start || start >= end)
		start = end - 1;
	if (smbus_rw(s->chg_bus, SBS_ADDR, false, SBS_RSOC, &soc) || soc > 100) {
		charge_parked = false;	/* fall back to normal charging */
		charge_soc = -1;
		dev_warn_ratelimited(s->dev, "charge limit: SoC read failed, normal charging\n");
		return;
	}
	charge_soc = soc;
	if (soc >= end)
		charge_parked = true;
	else if (soc <= start)
		charge_parked = false;
	if (charge_parked != was)
		dev_info(s->dev, "charge limit: soc %u%% end %u start %u -> %s (gauge request %u mA)\n",
			 soc, end, start, charge_parked ? "hold ChargeCurrent 0" : "resume", *rc);
	if (charge_parked)
		*rc = 0;
}

static void charger_watchdog(struct s2mm006 *s)
{
	u16 cc, cv, rc, rv, t;

	if (s->chg_abort || time_before(jiffies, next_wd))
		return;
	next_wd = jiffies + 30 * HZ;
	if (smbus_rw(s->chg_bus, SBS_ADDR, false, SBS_TEMP, &t) ||
	    smbus_rw(s->chg_bus, SBS_ADDR, false, SBS_CHG_CURRENT, &rc) ||
	    smbus_rw(s->chg_bus, SBS_ADDR, false, SBS_CHG_VOLTAGE, &rv) ||
	    smbus_rw(s->chg_bus, BQ_ADDR, false, BQ_CHG_CURRENT, &cc) ||
	    smbus_rw(s->chg_bus, BQ_ADDR, false, BQ_CHG_VOLTAGE, &cv))
		return;
	if ((int)t - 2731 > TEMP_ABORT_DC) {
		s->chg_abort = true;
		dev_crit(s->dev, "gauge temp %d.%d C > 45 C: charger writes disabled\n",
			 ((int)t - 2731) / 10, ((int)t - 2731) % 10);
		return;
	}
	/*
	 * v2: write the gauge's own request (never above it). v1 wrote
	 * min(BQ value, request): the BQ25710 clears ChargeCurrent when the
	 * adapter is removed, so after a replug v1 kept writing 0 forever.
	 */
	rc &= 0x1fc0;
	rv &= 0x7ff8;
	charge_limit_apply(s, &rc);
	if (cc != rc || (rv && cv != rv))
		dev_info(s->dev, "BQ25710 ChargeCurrent %u -> %u mA, ChargeVoltage %u -> %u mV (gauge request)\n",
			 cc, rc, cv, rv ? rv : cv);
	smbus_rw(s->chg_bus, BQ_ADDR, true, BQ_CHG_CURRENT, &rc);
	/* a 0 V request (no charger / full) is rejected by the BQ25710: leave voltage */
	if (rv)
		smbus_rw(s->chg_bus, BQ_ADDR, true, BQ_CHG_VOLTAGE, &rv);
}

static void handle_power(struct s2mm006 *s, u8 cc0, u8 pd, u8 vbus, const u8 *ints)
{
	u8 path;

	mutex_lock(&s2_chg_lock);
	if (s2_read8(s, S2_PATH_STATUS, &path))
		goto out;
	s->consumer = path & BIT(1);

	/*
	 * v2.6: EmuEC "Forced C path off": no partner, no VBUS, but the
	 * consumer switch still on -> 0x4E=0x00. Measured 2026-09-27: after a
	 * charger left the LEFT port its switch stayed on (0x1C=0x0a), and a
	 * charger on the RIGHT port then got a PD contract but never reached
	 * the BQ25710 (gpio19 AC low, battery discharging); clearing the left
	 * switch by hand made AC present at once.
	 */
	if (s->consumer && !s->attached && !(vbus & BIT(0))) {
		s2_write8(s, S2_PATH_CTRL, 0x00);
		msleep(2);
		if (!s2_read8(s, S2_PATH_STATUS, &path))
			s->consumer = path & BIT(1);
		dev_info_ratelimited(s->dev, "forced C path off: 0x1c=%#x\n", path);
	}

	/*
	 * We are source (dock). Measured 2026-09-27: on unplug the PDIC drops
	 * 0x1C bit0 (provider switch off) while 0x4E still reads 0x09, and it
	 * never turns it back on; one write of 0x4E=0x09 restores VBUS out and
	 * the dock re-enumerates. EmuEC: set_CP_Switch(provider).
	 */
	if (provider && s->attached && s->att_type == 2 && !(path & BIT(0)) &&
	    time_after(jiffies, s->prov_jiffies + HZ / 2)) {
		s->prov_jiffies = jiffies;
		s2_write8(s, S2_PATH_CTRL, S2_PATH_PROVIDER);
		msleep(2);
		s2_read8(s, S2_PATH_STATUS, &path);
		dev_info(s->dev, "provider path on: 0x1c=%#x\n", path);
	}

	if (!charger || !s->chg_bus)
		goto out;
	/* sink with VBUS: EmuEC "C-Switch ON" -> 0x4E=0x12 */
	if (s->attached && s->att_type == 1 && (vbus & BIT(0)) && !s->consumer) {
		s2_write8(s, S2_PATH_CTRL, S2_PATH_CONSUMER);
		msleep(20);
		if (!s2_read8(s, S2_PATH_STATUS, &path))
			s->consumer = path & BIT(1);
		dev_info(s->dev, "consumer path on: 0x1c=%#x\n", path);
	}
	if (s->attached && s->att_type == 1) {
		pd_track(s, cc0, pd, vbus, ints);
		/* v3.12: ZEUSLAP still on 5 V and no alt event: re-request 9 V (3 s, then 4 s; max 2) */
		if (zeus_9v && s->zeus && s->pd_state == PD_DONE && !s->pd_sticky &&
		    !s->alt_seen && !s->pin_mask && s->zeus_tries < 2 && (pd & 3) == 1 &&
		    pd_rdo_pos(s) == 1) {
			if (!s->zeus_next) {
				s->zeus_next = jiffies + (s->zeus_tries ? 4 : 3) * HZ;
			} else if (time_after(jiffies, s->zeus_next)) {
				s->zeus_tries++;
				s->zeus_next = 0;
				s->pd_state = PD_IDLE;
				dev_info(s->dev, "PD: ZEUSLAP on 5 V without alt event: 9 V re-request %d/2\n",
					 s->zeus_tries);
			}
		}
		if ((pd & 3) == 1 && pd_request && !s->pd_sticky)
			pd_upgrade(s);
		/* v2.7: input limit only from a confirmed contract, never mid-change */
		if ((pd & 3) == 1 && s->consumer && s->pd_state != PD_WAIT)
			set_input_limit(s);
	}
	charger_watchdog(s);
out:
	mutex_unlock(&s2_chg_lock);
}

/* ---------- v3.3 PD info: usb_power_delivery + power_supply (report only) ---------- */
static const enum power_supply_property s2_psy_props[] = {
	POWER_SUPPLY_PROP_ONLINE,
	POWER_SUPPLY_PROP_USB_TYPE,
	POWER_SUPPLY_PROP_VOLTAGE_NOW,
	POWER_SUPPLY_PROP_CURRENT_MAX,
};

static int s2_psy_get(struct power_supply *psy, enum power_supply_property psp,
		      union power_supply_propval *val)
{
	struct s2mm006 *s = power_supply_get_drvdata(psy);

	switch (psp) {
	case POWER_SUPPLY_PROP_ONLINE:
		val->intval = READ_ONCE(s->psy_online);
		break;
	case POWER_SUPPLY_PROP_USB_TYPE:
		val->intval = READ_ONCE(s->psy_type);
		break;
	case POWER_SUPPLY_PROP_VOLTAGE_NOW:
		val->intval = READ_ONCE(s->psy_mv) * 1000;
		break;
	case POWER_SUPPLY_PROP_CURRENT_MAX:
		val->intval = READ_ONCE(s->psy_ma) * 1000;
		break;
	default:
		return -EINVAL;
	}
	return 0;
}

/* PDIC PD message block: word0 = PD header (objects in 14:12), PDO n at word n */
static int caps_to_desc(const __le32 *w, struct usb_power_delivery_capabilities_desc *d)
{
	int i, n = (le32_to_cpu(w[0]) >> 12) & 7;

	for (i = 0; i < n && i < PDO_MAX_OBJECTS; i++)
		d->pdo[i] = le32_to_cpu(w[i + 1]);
	return n;
}

static void pd_info_drop_partner(struct s2mm006 *s)
{
	if (!s->partner_pd)
		return;
	typec_partner_set_usb_power_delivery(s->partner, NULL);
	usb_power_delivery_unregister_capabilities(s->partner_src);
	usb_power_delivery_unregister(s->partner_pd);
	s->partner_src = NULL;
	s->partner_pd = NULL;
}

static void pd_info_partner(struct s2mm006 *s, const __le32 *caps)
{
	struct usb_power_delivery_desc pdd = { .revision = 0x300 };
	struct usb_power_delivery_capabilities_desc cd = { .role = TYPEC_SOURCE };
	struct usb_power_delivery_capabilities *c;
	struct usb_power_delivery *pd;

	if (s->partner_pd || IS_ERR_OR_NULL(s->partner) || caps_to_desc(caps, &cd) <= 0)
		return;
	pd = typec_partner_usb_power_delivery_register(s->partner, &pdd);
	if (IS_ERR(pd)) {
		dev_warn(s->dev, "partner usb_power_delivery: %ld\n", PTR_ERR(pd));
		return;
	}
	c = usb_power_delivery_register_capabilities(pd, &cd);
	if (IS_ERR(c)) {
		dev_warn(s->dev, "partner source caps: %ld\n", PTR_ERR(c));
		usb_power_delivery_unregister(pd);
		return;
	}
	s->partner_pd = pd;
	s->partner_src = c;
	typec_partner_set_usb_power_delivery(s->partner, pd);
}

/* probe: our sink PDOs from TX_SNK_CAPA (after any reset_init rewrite) */
static void pd_info_port(struct s2mm006 *s)
{
	struct usb_power_delivery_desc pdd = { .revision = 0x300 };
	struct usb_power_delivery_capabilities_desc cd = { .role = TYPEC_SINK };
	struct usb_power_delivery_capabilities *c;
	struct usb_power_delivery *pd;
	__le32 snk[8];
	int n;

	if (!s->port || s2_read(s, S2_TX_SNK_CAPA, snk, sizeof(snk)))
		return;
	n = caps_to_desc(snk, &cd);
	dev_info(s->dev, "sink caps: hdr %#x, %d objects\n", le32_to_cpu(snk[0]), n);
	if (n <= 0)
		return;
	pd = usb_power_delivery_register(s->dev, &pdd);
	if (IS_ERR(pd)) {
		dev_warn(s->dev, "port usb_power_delivery: %ld\n", PTR_ERR(pd));
		return;
	}
	c = usb_power_delivery_register_capabilities(pd, &cd);
	if (IS_ERR(c)) {
		dev_warn(s->dev, "port sink caps: %ld\n", PTR_ERR(c));
		usb_power_delivery_unregister(pd);
		return;
	}
	s->port_pd = pd;
	s->port_snk = c;
	typec_port_set_usb_power_delivery(s->port, pd);
}

static void pd_info_set(struct s2mm006 *s, int online, int type, int mv, int ma)
{
	if (online == s->psy_online && type == s->psy_type && mv == s->psy_mv && ma == s->psy_ma)
		return;
	WRITE_ONCE(s->psy_online, online);
	WRITE_ONCE(s->psy_type, type);
	WRITE_ONCE(s->psy_mv, mv);
	WRITE_ONCE(s->psy_ma, ma);
	dev_info(s->dev, "usbc supply: online %d %s %d mV %d mA\n", online,
		 type == POWER_SUPPLY_USB_TYPE_PD ? "PD" :
		 type == POWER_SUPPLY_USB_TYPE_C ? "Type-C" : "-", mv, ma);
	if (s->psy)
		power_supply_changed(s->psy);
}

/*
 * Called from s2_work after handle_power. Reads RDO 0x6a0 + RX_SRC_CAPA 0xa60
 * (both already read by pd_contract_ma/pd_select_best) only when something
 * changed: attach, 0x14 PD status, or the PD upgrade state; never mid-request.
 */
static void pd_info_update(struct s2mm006 *s, u8 pd, u8 vbus)
{
	bool sink = s->attached && s->att_type == 1;
	__le32 rdo[2], caps[8];
	u32 r, pdo;
	int pos, mv, ma;

	if (pd != s->last_pd || s->pd_state != s->pdinfo_state)
		s->pdinfo_dirty = true;
	if (!sink || !(vbus & BIT(0))) {
		pd_info_set(s, 0, POWER_SUPPLY_USB_TYPE_UNKNOWN, 0, 0);
		return;
	}
	if ((pd & 3) != 1) {
		/* VBUS without a settled PD contract: plain Type-C, 5 V, current unknown */
		pd_info_set(s, 1, POWER_SUPPLY_USB_TYPE_C, 5000, 0);
		return;
	}
	if (!s->pdinfo_dirty || s->pd_state == PD_WAIT)
		return;
	if (s2_read(s, S2_RDO, rdo, sizeof(rdo)) || s2_read(s, S2_RX_SRC_CAPA, caps, sizeof(caps)))
		return;
	s->pdinfo_dirty = false;
	s->pdinfo_state = s->pd_state;
	pd_info_partner(s, caps);
	r = le32_to_cpu(rdo[1]);
	pos = (r >> 28) & 7;
	if (pos < 1 || pos > ((le32_to_cpu(caps[0]) >> 12) & 7))
		return;
	pdo = le32_to_cpu(caps[pos]);
	ma = (r & 0x3ff) * 10;			/* RDO operating/max current field */
	if (pdo >> 30) {			/* not a fixed PDO: keep the voltage unknown */
		mv = 0;
	} else {
		mv = ((pdo >> 10) & 0x3ff) * 50;
		ma = min_t(int, ma, (pdo & 0x3ff) * 10);
	}
	pd_info_set(s, 1, POWER_SUPPLY_USB_TYPE_PD, mv, ma);
}

/* ---------- state machine ---------- */
static void s2_attach_change(struct s2mm006 *s, bool att, u8 cc0, u8 cc1, u8 pd, u8 vbus)
{
	int old_pd = s->pd_state;

	if (att == s->attached)
		return;
	/* v3.9: flap storm counter (both directions) */
	if (!s->flap_win || time_after(jiffies, s->flap_win + 30 * HZ)) {
		s->flap_win = jiffies;
		s->flap_n = 0;
	}
	s->flap_n++;
	s->nohpd_since = 0;
	s->hpd_since = 0;
	if (att && (!s->detach_jiffies || time_after(jiffies, s->detach_jiffies + 10 * HZ)))
		s->rec_step = 1;	/* first attach or unplugged 10 s+: full chain again */
	if (!att) {
		if (pd_in_window(s) || s->det_jiffies)
			pd_fail(s, "detach during the PD voltage change");
		s->detach_jiffies = jiffies;
	} else if (s->pd_sticky && s->pd_fails < PD_MAX_FAILS &&
		   time_after(jiffies, s->detach_jiffies + msecs_to_jiffies(PD_FORGET_MS))) {
		s->pd_sticky = false;	/* unplugged long enough: a new charger session */
	}
	s->attached = att;
	s->det_jiffies = 0;
	s->pd_state = s->pd_sticky ? PD_FAILED : PD_IDLE;
	s->pd_req_pos = 0;
	s->iin_ma = 0;
	s->req_tries = 0;
	s->att_jiffies = jiffies;
	s->prov_jiffies = 0;
	s->alt_seen = false;
	s->kicks = 0;
	s->zeus = false;	/* v3.12: new session */
	s->zeus_tries = 0;
	s->zeus_next = 0;
	s->pdinfo_dirty = true;		/* v3.3 */
	next_wd = jiffies;	/* re-arm the BQ25710 now: it forgets ChargeCurrent on unplug */
	if (att) {
		struct typec_partner_desc d = { .usb_pd = true };

		s->cc = (cc1 & 3) == 2 ? 2 : 1;
		s->att_type = cc0 >> 4;
		dev_info(s->dev, "attach: cc0 %#x cc%d pd %#x (%s)\n", cc0, s->cc, pd,
			 s->att_type == 2 ? "we source" : "we sink");
		if (s->pd_sticky)
			dev_info(s->dev, "PD upgrade off for this charger session (%d failed, detached %ums ago, forgotten after %u ms unplugged)\n",
				 s->pd_fails, jiffies_to_msecs(jiffies - s->detach_jiffies), PD_FORGET_MS);
		if (s->port) {
			typec_set_orientation(s->port, s->cc == 2 ? TYPEC_ORIENTATION_REVERSE :
						       TYPEC_ORIENTATION_NORMAL);
			typec_set_pwr_role(s->port, pd & BIT(3) ? TYPEC_SOURCE : TYPEC_SINK);
			typec_set_data_role(s->port, pd & BIT(2) ? TYPEC_HOST : TYPEC_DEVICE);
			if (!s->partner)
				s->partner = typec_register_partner(s->port, &d);
		}
	} else {
		dev_info(s->dev, "detach (0x11 %#x 0x14 %#x 0x0e %#x, pd %s)\n", cc0, pd, vbus,
			 pd_state_name[old_pd]);
		s->att_type = 0;
		s->src_pdo = 0;		/* v3.12: re-check on the next poll */
		s->src_try = 0;
		if (s->mux)
			s2_update8(s, S2_SBU_CTRL, 0x40, 0);	/* EmuEC detach: sbu_control(0x40,0) */
		s->pin = 0;
		s->pin_mask = 0;
		s->hpd = false;
		s->iin_ma = 0;
		notify_hpd(s, false);
		/*
		 * v3.4: qmp-combo ignores a mode switch while the DP PHY is still
		 * powered ("DP PHY is still in use, delaying switch") and never
		 * retries, so after unplugging a pin C monitor the PHY stayed in
		 * DP-only mode and USB failed to resume after s2idle (phy init
		 * timed-out, dwc3 -110; 2026-10-28 09:12, 10-25 x2). Re-send the
		 * state from the poll loop once msm_dp has powered the PHY down.
		 */
		s->mux_resend = 5;
		if (s->port) {
			if (s->partner_dp)
				typec_unregister_altmode(s->partner_dp);
			s->partner_dp = NULL;
			pd_info_drop_partner(s);	/* v3.3: before the partner goes */
			if (!IS_ERR_OR_NULL(s->partner))
				typec_unregister_partner(s->partner);
			s->partner = NULL;
			typec_set_orientation(s->port, TYPEC_ORIENTATION_NONE);
		}
	}
	apply_mux(s);
}

/* ---------- v3.9 recovery ---------- */
static const char * const rec_name[] = { "", "a resend-mux", "b soft-reset", "c hard-reset",
					 "d cc-open", "e vbus-cut", "f deep-cycle", "PR_SWAP", "DR_SWAP" };

/* StartAlt clear/set (+ DP go when a DP mode was seen): PDIC re-runs discovery */
static void rec_rearm_alt(struct s2mm006 *s)
{
	u8 bits = BIT(0) | (s->pin_mask ? BIT(1) : 0);

	s2_update8(s, S2_PD_CTRL1, BIT(0) | BIT(1), 0);
	msleep(50);
	if (s->mux)
		s2_update8(s, S2_SBU_CTRL, 0xc0, 0);
	s2_update8(s, S2_PD_CTRL1, bits, bits);
	s->alt_seen = false;
	s->kicks = 0;
	s->att_jiffies = jiffies;
}

/* hold the PDIC in reset hold_ms: its CC pins go open, the partner sees a detach */
static int rec_cc_open(struct s2mm006 *s, unsigned int hold_ms)
{
	u8 v = 0;
	int i, ret = -1;

	if (!s->reset)
		return -ENODEV;
	gpiod_direction_output(s->reset, 0);
	gpiod_set_value_cansleep(s->reset, 1);
	msleep(hold_ms);
	gpiod_set_value_cansleep(s->reset, 0);
	for (i = 0; i < 40; i++) {
		msleep(50);
		ret = s2_read8(s, S2_INT_FIRST, &v);
		if (!ret && (v & S2_BC_INT_BOOTDONE))
			break;
	}
	if (!ret && v)
		s2_write8(s, S2_INT_FIRST, v);
	dev_warn(s->dev, "dp-recover: PDIC reset %u ms, boot-int %#x after %d polls\n", hold_ms, v, i);
	/* local state as after a detach; the poll loop sees the re-attach */
	if (s->attached)
		s2_attach_change(s, false, 0, 0, 0, 0);
	s2_update8(s, S2_PD_CTRL1, BIT(0), BIT(0));	/* StartAlt, as at probe */
	return 0;
}

/* run one step; returns the step actually done (c falls through to d) */
static int rec_do(struct s2mm006 *s, int step, const char *why)
{
	int r;

	dev_warn(s->dev, "dp-recover: step %s (%s) 0x11-type %d pin %d mask %#x hpd %d\n",
		 rec_name[step], why, s->att_type, s->pin, s->pin_mask, s->hpd);
	switch (step) {
	case 1:	/* a: re-send the DP alt mux / pin config */
		if (s->pin)
			s2_update8(s, S2_DP_PIN, 0x07, s->pin);
		rec_rearm_alt(s);
		s->mux_mode = -1;
		s->typec_state = -1;
		apply_mux(s);
		notify_hpd(s, false);
		s->hpd_kick = jiffies + msecs_to_jiffies(2000);
		break;
	case 2: {	/* b: PD Soft_Reset (control message 0x0d via TX 0x80 + 0x50 bit6) */
		__le32 tx[2] = { cpu_to_le32(0x0d), 0 };
		int rw = s2_write(s, S2_TX_REQ, tx, sizeof(tx));
		int rs = s2_update8(s, S2_PD_CTRL1, BIT(6), BIT(6));

		dev_warn(s->dev, "dp-recover: Soft_Reset tx %d/%d\n", rw, rs);
		msleep(300);
		rec_rearm_alt(s);
		break;
	}
	case 3:	/* c: no Hard_Reset register known (EmuEC writes enumerated, none) */
		dev_warn(s->dev, "dp-recover: Hard_Reset not available on S2MM006 (no known register), going to d\n");
		fallthrough;
	case 4:	/* d: emulated replug: CC open by one PDIC reset pulse */
		step = 4;
		r = rec_cc_open(s, reset_pulse_ms);
		if (r)
			dev_warn(s->dev, "dp-recover: no reset-gpios, CC open unavailable\n");
		break;
	case 5:	/* e: VBUS off toward the partner (we source) + CC held open */
		if (s->att_type == 2) {
			mutex_lock(&s2_chg_lock);
			s2_write8(s, S2_PATH_CTRL, 0x00);	/* provider switch off; never the charger */
			mutex_unlock(&s2_chg_lock);
			dev_warn(s->dev, "dp-recover: VBUS out off\n");
		} else {
			dev_warn(s->dev, "dp-recover: we sink, partner drives VBUS: CC open only\n");
		}
		r = rec_cc_open(s, min(rec_vbus_ms, 3000u));
		if (r) {	/* no reset gpio: VBUS off time alone */
			msleep(min(rec_vbus_ms, 3000u));
			if (s->attached)
				s2_attach_change(s, false, 0, 0, 0, 0);
		}
		/* provider path comes back from handle_power at the re-attach */
		break;
	case 6: {	/* f (v3.11): deep power cycle, long VBUS off + CC open */
		unsigned int ms = min(rec_deep_ms, 10000u);

		if (!ms) {
			dev_warn(s->dev, "dp-recover: step f off (rec_deep_ms 0)\n");
			break;
		}
		if (s->att_type == 2) {
			mutex_lock(&s2_chg_lock);
			s2_write8(s, S2_PATH_CTRL, 0x00);	/* provider switch only */
			mutex_unlock(&s2_chg_lock);
		}
		dev_warn(s->dev, "dp-recover: deep cycle %u ms (%s)\n", ms,
			 s->att_type == 2 ? "VBUS out off + CC open" : "CC open");
		if (rec_cc_open(s, ms)) {
			msleep(ms);
			if (s->attached)
				s2_attach_change(s, false, 0, 0, 0, 0);
		}
		break;
	}
	case 7:		/* v3.11: PR_SWAP (control message 0x0a) */
	case 8: {	/* v3.11: DR_SWAP (control message 0x09) */
		__le32 tx[2] = { cpu_to_le32(step == 7 ? 0x0a : 0x09), 0 };
		int rw = s2_write(s, S2_TX_REQ, tx, sizeof(tx));
		int rs = s2_update8(s, S2_PD_CTRL1, BIT(6), BIT(6));

		dev_warn(s->dev, "dp-recover: %s tx %d/%d\n", rec_name[step], rw, rs);
		msleep(500);
		rec_rearm_alt(s);
		break;
	}
	}
	return step;
}

/* failure seen: escalate one step, rate-limited */
static void rec_fail(struct s2mm006 *s, const char *why, int max_step)
{
	if (!recover || !s->mux)
		return;
	if (s->rec_step < 1)
		s->rec_step = 1;
	if (s->rec_step > max_step)
		return;
	if (s->rec_last && time_before(jiffies, s->rec_last + rec_interval_s * HZ))
		return;
	if (!s->rec_hour || time_after(jiffies, s->rec_hour + 3600 * HZ)) {
		s->rec_hour = jiffies;
		s->rec_hour_n = 0;
		s->rec_budget_logged = false;
	}
	if (s->rec_hour_n >= rec_max_hour) {
		if (!s->rec_budget_logged)
			dev_warn(s->dev, "dp-recover: hourly budget (%u) used, waiting (%s)\n",
				 rec_max_hour, why);
		s->rec_budget_logged = true;
		return;
	}
	s->rec_hour_n++;
	s->rec_step = rec_do(s, s->rec_step, why) + 1;
	if (s->rec_step == 6 && !rec_deep_ms)
		s->rec_step = 7;	/* v3.11: step f only when rec_deep_ms > 0 */
	s->rec_last = jiffies;
	s->nohpd_since = 0;
	s->stuck_since = 0;
	s->flap_n = 0;
	s->flap_win = jiffies;
	if (s->rec_step > 6) {
		dev_warn(s->dev, "dp-recover: chain a..e(f) used up; next try after a new attach, resume or %u-action budget reset\n",
			 rec_max_hour);
		recover_sim = false;
	}
}

/* v3.10: PS8743B test knobs, serviced from the poll work under s->lock */
/*
 * v3.12: rewrite the current field of our single 5 V fixed source PDO.
 * Only bits 9:0 change; voltage and flags (DRP, USB comm, DRD) stay as the
 * PDIC/EmuEC set them. No charger/gauge register is touched: VBUS comes from
 * the PDIC provider switch (0x4E=0x09), not from the BQ25710 OTG (EmuEC keeps
 * ChargeOption3 EN_OTG = 0).
 */
static u32 src_want_ma(void)
{
	u32 ma = src_cur_ma;

	if (!ma)
		return 0;
	ma = ma >= 3000 ? 3000 : ma >= 1500 ? 1500 : 900;
	if (ma > 1500 && src_min_soc && (charge_soc < 0 || charge_soc < (int)src_min_soc))
		ma = 1500;
	return ma;
}

static void src_caps_apply(struct s2mm006 *s, const char *why)
{
	__le32 cap[8];
	u32 w1, want, ma = src_want_ma();
	int rw;

	if (!ma || s2_read(s, 0x660, cap, sizeof(cap)))
		return;
	w1 = le32_to_cpu(cap[1]);
	if ((w1 >> 30) || ((w1 >> 10) & 0x3ff) != 100) {
		dev_warn(s->dev, "src caps (%s): PDO1 %#x is not 5V fixed, left alone\n", why, w1);
		return;
	}
	want = (w1 & ~0x3ffu) | (ma / 10);
	if (w1 == want) {
		s->src_pdo = want;
		return;
	}
	cap[1] = cpu_to_le32(want);
	rw = s2_write(s, 0x660, cap, sizeof(cap));
	s->src_pdo = rw ? 0 : want;
	dev_info(s->dev, "src caps (%s): PDO1 %#x -> %#x (5V %u mA, soc %d) wr %d\n",
		 why, w1, want, ma, charge_soc, rw);
	if (!rw && src_renego && s->attached && s->att_type == 2) {
		__le32 tx[2] = { cpu_to_le32(0x0d), 0 };
		int r0 = s2_write(s, S2_TX_REQ, tx, sizeof(tx));
		int r1 = s2_update8(s, S2_PD_CTRL1, BIT(6), BIT(6));

		dev_info(s->dev, "src caps: Soft_Reset sent %d/%d\n", r0, r1);
	}
}

static void src_caps_check(struct s2mm006 *s)
{
	u32 ma = src_want_ma();

	if (ma && ma != s->src_try) {	/* one attempt per value, no retry spam */
		s->src_try = ma;
		src_caps_apply(s, "param/soc change");
	}
}

static void mux_knobs(struct s2mm006 *s)
{
	int rw = READ_ONCE(mux_rewrite), dmp = READ_ONCE(mux_dump);
	uint tn = READ_ONCE(mux_tune);

	if (!s->mux)
		return;
	if (tn) {
		u8 reg = (tn >> 8) & 0xff, val = tn & 0xff;

		WRITE_ONCE(mux_tune, 0);
		if (tn == 0xffff) {
			memset(ps_tune, 0xff, sizeof(ps_tune));
			dev_info(s->dev, "PS8743B tune: kept values forgotten\n");
		} else if (tn > 0xffff || reg < PS_TUNE_FIRST || reg > PS_TUNE_LAST) {
			dev_warn(s->dev, "PS8743B tune %#x rejected (reg 0x32..0x3f only)\n", tn);
		} else {
			ps_tune[reg - PS_TUNE_FIRST] = val;
			ps_tune_write(s, reg, val);
		}
	}
	if (rw) {
		WRITE_ONCE(mux_rewrite, 0);
		dev_info(s->dev, "PS8743B rewrite (pin %d cc%d flip_invert %d hpd %d)\n",
			 s->pin, s->cc, mux_flip_invert, s->hpd);
		s->mux_mode = -1;
		s->typec_state = -1;
		apply_mux(s);
		if (s->attached && s->hpd) {	/* HPD re-notify as in recovery step a */
			notify_hpd(s, false);
			s->hpd_kick = jiffies + msecs_to_jiffies(2000);
		}
	}
	if (dmp) {
		WRITE_ONCE(mux_dump, 0);
		ps_dump(s, "now");
	}
}

static void rec_check(struct s2mm006 *s, u8 cc0)
{
	int now = READ_ONCE(recover_now);

	if (!s->mux)
		return;
	if (now) {
		WRITE_ONCE(recover_now, 0);
		if (now >= 1 && now <= 8) {
			int st = now == 6 ? 7 : now == 7 ? 8 : now == 8 ? 6 : now;

			dev_warn(s->dev, "dp-recover: manual step %d\n", now);
			rec_do(s, st, "manual");
			s->rec_last = jiffies;
			s->flap_n = 0;
			s->stuck_since = 0;
			s->nohpd_since = 0;
			return;
		}
		if (now == 9)
			rec_fail(s, "userspace: link/commit failure or connector not connected", 6);
	}
	if (!recover)
		return;

	/* success: HPD high 30 s resets the chain */
	if (s->attached && s->hpd && !recover_sim) {
		if (!s->hpd_since)
			s->hpd_since = jiffies;
		else if (s->rec_step > 1 && time_after(jiffies, s->hpd_since + 30 * HZ)) {
			dev_warn(s->dev, "dp-recover: HPD stable 30 s after step %s, chain reset\n",
				 rec_name[min(s->rec_step - 1, 6)]);
			s->rec_step = 1;
		}
	} else {
		s->hpd_since = 0;
	}

	if (s->flap_n >= rec_flaps) {
		dev_warn(s->dev, "dp-recover: flap storm %d changes in %ums\n", s->flap_n,
			 jiffies_to_msecs(jiffies - s->flap_win));
		if (s->rec_step < 4)
			s->rec_step = 4;	/* a flapping PD side needs a replug, skip a..c */
		rec_fail(s, "flap storm", 6);
		return;
	}
	if ((cc0 & 0xf2) == 0x02) {	/* attached bit, attach type 0: stuck PD */
		if (!s->stuck_since)
			s->stuck_since = jiffies;
		else if (time_after(jiffies, s->stuck_since + rec_stuck_s * HZ)) {
			if (s->rec_step < 4)
				s->rec_step = 4;
			rec_fail(s, "stuck 0x11=0x02", 6);
		}
		return;
	}
	s->stuck_since = 0;
	if (dp && s->attached && (s->pin_mask || recover_sim) && (!s->hpd || recover_sim)) {
		if (!s->nohpd_since)
			s->nohpd_since = jiffies;
		else if (time_after(jiffies, s->nohpd_since + rec_hpd_s * HZ))
			rec_fail(s, recover_sim ? "no HPD (recover_sim)" : "DP alt partner, no HPD", 6);
	} else {
		s->nohpd_since = 0;
	}
	/* v3.11: partner attached, PD up, but no alt event after the re-arms */
	if (rec_noalt_s && dp && s->attached && !s->alt_seen && !s->pin_mask && s->kicks >= 2) {
		if (!s->noalt_since)
			s->noalt_since = jiffies;
		else if (time_after(jiffies, s->noalt_since + rec_noalt_s * HZ))
			rec_fail(s, "attached, no alt event", 6);
	} else {
		s->noalt_since = 0;
	}
}

static void s2_work(struct work_struct *w)
{
	struct s2mm006 *s = container_of(to_delayed_work(w), struct s2mm006, work);
	u8 ints[S2_INT_NUM], cc0, cc1, pd, vbus;
	bool busy;
	int i;

	mutex_lock(&s->lock);
	if (!s2_read(s, S2_INT_FIRST, ints, sizeof(ints))) {
		for (i = 0; i < S2_INT_NUM; i++)
			if (ints[i])
				s2_write8(s, S2_INT_FIRST + i, ints[i]);
		if (memchr_inv(ints, 0, sizeof(ints))) {
			if (pd_debug)
				dev_info(s->dev, "int %*ph\n", S2_INT_NUM, ints);
			else
				dev_dbg(s->dev, "int %*ph\n", S2_INT_NUM, ints);
		}
	} else {
		memset(ints, 0, sizeof(ints));
	}
	if (s2_read8(s, S2_CC_STATUS0, &cc0) || s2_read8(s, S2_CC_STATUS1, &cc1) ||
	    s2_read8(s, S2_PD_STATUS, &pd) || s2_read8(s, S2_MUIC_STATUS, &vbus))
		goto out;

	/*
	 * v2: only a settled attach counts. After a replug the chip passes
	 * through 0x11=0x02 (attached, type 0, no Rp) for ~100 ms, and while the
	 * dock has no VBUS it flips 0x02 <-> 0x2e; v1 latched 0x02 as an attach
	 * and read a stale contract. Detach = attached bit clear.
	 */
	if (!(cc0 & BIT(1))) {
		/* v2.7: debounced only while a PD voltage change is in flight */
		if (!s->attached || !pd_hold_detach(s, cc0, pd, vbus))
			s2_attach_change(s, false, cc0, cc1, pd, vbus);
	} else {
		if (s->det_jiffies) {
			dev_info(s->dev, "attached bit back after %ums: same session, staying on the source default PDO\n",
				 jiffies_to_msecs(jiffies - s->det_jiffies));
			s->det_jiffies = 0;
		}
		if ((cc0 >> 4) == 1 || (cc0 >> 4) == 2)
			s2_attach_change(s, true, cc0, cc1, pd, vbus);
	}
	if (dp && s->attached && s->mux)
		handle_alt(s);
	rec_check(s, cc0);	/* v3.9 */
	mux_knobs(s);		/* v3.10 */
	src_caps_check(s);	/* v3.12 */
	/*
	 * v2.4: a partner already attached at probe (dock plugged in at boot)
	 * never gets alt-mode discovery; the PDIC runs it only on an attach
	 * while StartAlt is set. If no alt event follows a source-side attach
	 * within 3 s, re-arm StartAlt (clear, then set), at most twice.
	 */
	if (dp && rekick && s->mux && s->attached && s->att_type == 2 &&
	    !s->alt_seen && s->kicks < 2 &&
	    time_after(jiffies, s->att_jiffies + (s->kicks + 1) * 3 * HZ)) {
		int r0, r1;

		if (boot_vbus_cycle_ms && !s->kicks) {
			s2_write8(s, S2_PATH_CTRL, 0x00);
			msleep(min(boot_vbus_cycle_ms, 3000u));
			dev_info(s->dev, "VBUS off %u ms before StartAlt re-arm\n", boot_vbus_cycle_ms);
		}
		if (boot_srccap && !s->kicks) {
			__le32 cap[8];
			int rr = s2_read(s, 0x660, cap, sizeof(cap));
			u32 h = le32_to_cpu(cap[0]), w1 = le32_to_cpu(cap[1]);
			int rw = -1;

			if (!rr) {
				cap[1] = cpu_to_le32(0x26019096);
				rw = s2_write(s, 0x660, cap, sizeof(cap));
			}
			dev_info(s->dev, "TX_SRC_CAPA rewrite: rd %d w0 %#x w1 %#x -> 0x26019096 wr %d\n", rr, h, w1, rw);
		}
		if (kick_msg && !s->kicks) {
			__le32 tx[2] = { cpu_to_le32(kick_msg), 0 };
			int rw = s2_write(s, S2_TX_REQ, tx, sizeof(tx));
			int rs = s2_update8(s, S2_PD_CTRL1, BIT(6), BIT(6));

			dev_info(s->dev, "TX msg %#x: %d/%d\n", kick_msg, rw, rs);
			msleep(300);
		}
		r0 = s2_update8(s, S2_PD_CTRL1, BIT(0), 0);
		msleep(50);
		if (boot_vbus_cycle_ms && !s->kicks)
			s2_write8(s, S2_PATH_CTRL, S2_PATH_PROVIDER);
		if (kick_dpgo)
			s2_update8(s, S2_SBU_CTRL, 0xc0, 0);
		r1 = s2_update8(s, S2_PD_CTRL1, kick_dpgo ? 3 : BIT(0), kick_dpgo ? 3 : BIT(0));
		s->kicks++;
		if (s->kicks == 2) {	/* v3.11: read-only state for comparison */
			static const u16 dr[] = { S2_MUIC_STATUS, S2_CC_STATUS0, S2_CC_STATUS1, S2_PD_STATUS,
						  S2_ALT_EVENT, S2_PATH_STATUS, S2_PD_CTRL1, S2_DP_PIN };
			u8 dv[ARRAY_SIZE(dr)];
			int k;

			for (k = 0; k < ARRAY_SIZE(dr); k++)
				if (s2_read8(s, dr[k], &dv[k]))
					dv[k] = 0xee;
			dev_info(s->dev, "alt-diag: 0e %#x 11 %#x 12 %#x 14 %#x 1a %#x 1c %#x 50 %#x 51 %#x\n",
				 dv[0], dv[1], dv[2], dv[3], dv[4], dv[5], dv[6], dv[7]);
		}
		dev_info(s->dev, "no alt event %ums after attach: StartAlt re-arm #%d: %d/%d\n",
			 jiffies_to_msecs(jiffies - s->att_jiffies), s->kicks, r0, r1);
	}
	handle_power(s, cc0, pd, vbus, ints);
	pd_info_update(s, pd, vbus);	/* v3.3, before last_pd is updated */
	if (pd_debug && (pd != s->last_pd || vbus != s->last_vbus))
		dev_info(s->dev, "status 0x11 %#x 0x14 %#x -> %#x 0x0e %#x -> %#x (pd %s)\n", cc0,
			 s->last_pd, pd, s->last_vbus, vbus, pd_state_name[s->pd_state]);
	s->last_pd = pd;
	s->last_vbus = vbus;
	if (s->hpd_kick && time_after(jiffies, s->hpd_kick)) {
		s->hpd_kick = 0;
		if (s->attached && s->hpd)
			notify_hpd(s, true);
	}
	if (s->mux && !s->attached && s->mux_resend > 0) {
		s->mux_resend--;
		s->typec_state = -1;	/* force typec_mux_set even if unchanged */
		apply_mux(s);
		if (!s->mux_resend)
			dev_info(s->dev, "detach: Type-C mux state re-sent (USB)\n");
	}
out:
	busy = s->attached || s->det_jiffies || s->pd_state == PD_WAIT || s->stuck_since ||
	       (s->last_vbus & BIT(0));
	mutex_unlock(&s->lock);
	schedule_delayed_work(&s->work,
			      msecs_to_jiffies(busy || !poll_idle_ms ? poll_ms : poll_idle_ms));
}

/*
 * v3.4/v3.5 system suspend handling.
 * - The poll work is stopped before suspend and restarted after: it used to
 *   run while the i2c controllers were suspended ("Transfer while suspended",
 *   geni timeouts; 2026-10-28 22:16).
 * - Idle port: re-send the Type-C state so the PHY is in USB mode.
 * - Pin C/E partner attached: the combo PHY is DP-only, so USB3 cannot
 *   resume (phy init timed-out / dwc3 -110; with the PHY pretending success
 *   xHCI hard-locked). Park DP: HPD low and a USB mux state; qmp-combo
 *   (patch 0026) applies it when msm_dp powers the DP PHY down. After resume
 *   restore pin C and HPD so msm_dp re-trains the link.
 */
static int s2_pm_notify(struct notifier_block *nb, unsigned long action, void *data)
{
	struct s2mm006 *s = container_of(nb, struct s2mm006, pm_nb);

	switch (action) {
	case PM_SUSPEND_PREPARE:
		cancel_delayed_work_sync(&s->work);
		if (!s->mux)
			return NOTIFY_DONE;
		mutex_lock(&s->lock);
		s->hpd_kick = 0;
		if (!s->attached) {
			s->typec_state = -1;
			apply_mux(s);
		} else if (s->typec_state == TYPEC_DP_STATE_C) {
			/*
			 * v3.6: no HPD toggle here (v3.5 did, and the DP pipeline
			 * then timed out on every commit after resume). Ask for
			 * the pin D PHY state instead; qmp-combo (0026) applies it
			 * when msm_dp powers DP down for suspend, so dwc3 and
			 * msm_dp both resume on USB3DP.
			 */
			s->dp_parked = true;
			s->typec_state = -1;
			apply_mux(s);
			dev_info(s->dev, "suspend: pin C parked as pin D (USB3DP, 2 lanes)\n");
		}
		mutex_unlock(&s->lock);
		return NOTIFY_DONE;
	case PM_POST_SUSPEND:
		if (s->mux) {
			mutex_lock(&s->lock);
			if (s->dp_parked) {
				s->dp_parked = false;
				if (s->attached && (s->pin == PIN_C || s->pin == PIN_E)) {
					s->typec_state = -1;
					apply_mux(s);	/* pin C again: applied at the next DP power-off */
					notify_hpd(s, false);
					s->hpd_kick = jiffies + msecs_to_jiffies(2000);
					dev_info(s->dev, "resume: pin C restored, DP re-detect in 2 s\n");
				}
			}
			mutex_unlock(&s->lock);
		}
		mutex_lock(&s->lock);	/* v3.9: fresh timers and a full chain after resume */
		s->nohpd_since = 0;
		s->hpd_since = 0;
		s->stuck_since = 0;
		s->rec_step = 1;
		mutex_unlock(&s->lock);
		schedule_delayed_work(&s->work, msecs_to_jiffies(200));
		return NOTIFY_DONE;
	}
	return NOTIFY_DONE;
}

/* ---------- probe ---------- */
static int s2_probe(struct i2c_client *client)
{
	struct device *dev = &client->dev;
	struct fwnode_handle *con;
	struct device_node *np;
	struct s2mm006 *s;
	u8 ver[2], v;
	int i, ret;

	s = devm_kzalloc(dev, sizeof(*s), GFP_KERNEL);
	if (!s)
		return -ENOMEM;
	s->dev = dev;
	s->client = client;
	s->mux_mode = -1;
	s->typec_state = -1;
	mutex_init(&s->lock);
	INIT_DELAYED_WORK(&s->work, s2_work);
	device_property_read_u32(dev, "samsung,port-index", &s->index);

	for (i = 0; i < 5; i++) {
		ret = s2_read8(s, S2_INT_FIRST, &v);
		if (!ret && (v & S2_BC_INT_BOOTDONE))
			break;
		msleep(50);
	}
	if (s2_read8(s, 0x00, &ver[0]) || s2_read8(s, 0x01, &ver[1]))
		return dev_err_probe(dev, -ENODEV, "PDIC not responding\n");
	dev_info(dev, "S2MM006 port%u hw %#x fw %#x boot-int %#x\n", s->index, ver[0], ver[1], v);

	np = of_parse_phandle(dev->of_node, "samsung,dp-mux", 0);
	if (np) {
		s->mux = of_find_i2c_device_by_node(np);
		of_node_put(np);
		if (!s->mux)
			return -EPROBE_DEFER;
		ret = i2c_smbus_read_byte_data(s->mux, 0xf3);
		i = i2c_smbus_read_byte_data(s->mux, 0xf2);
		dev_info(dev, "PS8743B id %#x %#x\n", ret, i);
	}
	np = of_parse_phandle(dev->of_node, "samsung,charger-bus", 0);
	if (np) {
		s->chg_bus = of_find_i2c_adapter_by_node(np);
		of_node_put(np);
		if (!s->chg_bus)
			return -EPROBE_DEFER;
	}

	con = device_get_named_child_node(dev, "connector");
	if (con) {
		struct typec_capability cap = {
			.type = TYPEC_PORT_DRP, .data = TYPEC_PORT_DRD,
			.revision = USB_TYPEC_REV_1_2, .pd_revision = 0x300,
			.prefer_role = TYPEC_NO_PREFERRED_ROLE,
			.orientation_aware = 1, .fwnode = con,
		};

		if (s->mux) {
			s->bridge = devm_drm_dp_hpd_bridge_alloc(dev, to_of_node(con));
			if (IS_ERR(s->bridge)) {
				ret = PTR_ERR(s->bridge);
				goto put_con;
			}
			s->tmux = fwnode_typec_mux_get(con);
			if (IS_ERR(s->tmux)) {
				ret = dev_err_probe(dev, PTR_ERR(s->tmux), "mode-switch\n");
				goto put_con;
			}
			s->sw = fwnode_typec_switch_get(con);
			if (IS_ERR(s->sw)) {
				ret = dev_err_probe(dev, PTR_ERR(s->sw), "orientation-switch\n");
				typec_mux_put(s->tmux);
				goto put_con;
			}
		}
		s->port = typec_register_port(dev, &cap);
		if (IS_ERR(s->port)) {
			dev_warn(dev, "typec port: %ld\n", PTR_ERR(s->port));
			s->port = NULL;
		}
		fwnode_handle_put(con);
		if (s->bridge) {
			ret = devm_drm_dp_hpd_bridge_add(dev, s->bridge);
			if (ret)
				goto err_port;
		}
	}
	s->dp_alt.svid = USB_TYPEC_DP_SID;
	s->dp_alt.mode = USB_TYPEC_DP_MODE;
	s->dp_alt.active = 1;

	/*
	 * v2.5: a partner attached before probe (dock plugged in at boot) never
	 * gets alt-mode discovery, and re-arming StartAlt does not start it
	 * (v2.4 test). EmuEC resets the PDIC at every probe (om_reset: port 1 =
	 * gpio78, 10 x 30 ms pulses) before setting StartAlt. Do the same, only
	 * when DT gives reset-gpios and a partner is already attached. Without
	 * the property this is a no-op.
	 */
	s->reset = devm_gpiod_get_optional(dev, "reset", GPIOD_ASIS);
	if (IS_ERR(s->reset)) {
		dev_warn(dev, "reset-gpios: %ld, skipping reset\n", PTR_ERR(s->reset));
		s->reset = NULL;
	}
	if (s->reset && boot_reset && s->mux && dp && !s2_read8(s, S2_CC_STATUS0, &v) && (v & BIT(1))) {
		dev_info(dev, "partner attached at probe (0x11=%#x): PDIC reset pulses\n", v);
		if (reset_init) {
			for (i = 0; i < 5; i++)
				s2_read8(s, 0x01, &v);		/* EmuEC wake reads */
			s2_write8(s, S2_INT_FIRST, 0xff);	/* drop the stale BOOTDONE */
		}
		gpiod_direction_output(s->reset, 0);
		for (i = 0; i < min(reset_pulses, 20u); i++) {
			gpiod_set_value_cansleep(s->reset, 1);
			msleep(reset_pulse_ms);
			gpiod_set_value_cansleep(s->reset, 0);
			msleep(30);
		}
		for (i = 0; i < 20; i++) {
			ret = s2_read8(s, S2_INT_FIRST, &v);
			if (!ret && (v & S2_BC_INT_BOOTDONE))
				break;
			msleep(50);
		}
		dev_info(dev, "PDIC reset done: boot-int %#x after %d polls\n", v, i);
		if (reset_init) {
			__le32 cap[8];
			int rr = s2_read(s, 0x660, cap, sizeof(cap)), rw = -1;

			__le32 snk[8];
			int sr = s2_read(s, 0x680, snk, sizeof(snk)), sw = -1;
			u8 r10 = 0xff;

			s2_read8(s, 0x10, &r10);
			if (!sr) {	/* EmuEC set_device_information: TX_SNK_CAPA */
				u32 w0 = le32_to_cpu(snk[0]);

				w0 = (w0 & ~0x7000) | ((((w0 >> 12) - 4) & 7) << 12);
				snk[0] = cpu_to_le32(w0);
				snk[1] = cpu_to_le32(0x3601912C);
				snk[2] = cpu_to_le32(0x0002D115);
				snk[3] = cpu_to_le32(0x0003C12C);
				snk[4] = cpu_to_le32(0x0004B10A);
				snk[5] = cpu_to_le32(0x00064096);
				for (i = 0; i < 5; i++)
					s2_read8(s, 0x01, &v);
				sw = s2_write(s, 0x680, snk, sizeof(snk));
			}
			dev_info(dev, "reset init: 0x10 %#x snk caps rd %d wr %d\n", r10, sr, sw);
			if (!rr) {
				cap[1] = cpu_to_le32(0x26019096);
				rw = s2_write(s, 0x660, cap, sizeof(cap));
			}
			s2_write8(s, 0x7fa, 0x01);
			s2_write8(s, 0x7fb, 0x07);
			s2_read8(s, S2_CC_STATUS0, &v);
			dev_info(dev, "reset init: src caps rd %d wr %d, 0x11 %#x\n", rr, rw, v);
		}
	}

	s->src_try = src_want_ma();
	src_caps_apply(s, "probe");	/* v3.12 */

	/* v3.3: report-only PD info and power supply */
	pd_info_port(s);
	s->psy_type = POWER_SUPPLY_USB_TYPE_UNKNOWN;
	s->psy_desc.name = devm_kasprintf(dev, GFP_KERNEL, "s2mm006-usbc%u", s->index);
	s->psy_desc.type = POWER_SUPPLY_TYPE_USB;
	s->psy_desc.usb_types = BIT(POWER_SUPPLY_USB_TYPE_UNKNOWN) |
				BIT(POWER_SUPPLY_USB_TYPE_C) | BIT(POWER_SUPPLY_USB_TYPE_PD);
	s->psy_desc.properties = s2_psy_props;
	s->psy_desc.num_properties = ARRAY_SIZE(s2_psy_props);
	s->psy_desc.get_property = s2_psy_get;
	s->psy_desc.no_thermal = true;
	if (s->psy_desc.name) {
		struct power_supply_config pcfg = { .drv_data = s };

		s->psy = power_supply_register(dev, &s->psy_desc, &pcfg);
		if (IS_ERR(s->psy)) {
			dev_warn(dev, "power_supply: %ld\n", PTR_ERR(s->psy));
			s->psy = NULL;
		}
	}

	if (s->mux && dp) {
		/* EmuEC: set_enable_alternate_mode -> PD_CTRL1.StartAlt */
		ret = s2_update8(s, S2_PD_CTRL1, BIT(0), BIT(0));
		dev_info(dev, "StartAlt: %d\n", ret);
	}
	i2c_set_clientdata(client, s);
	s->pm_nb.notifier_call = s2_pm_notify;
	register_pm_notifier(&s->pm_nb);
	schedule_delayed_work(&s->work, 0);
	return 0;

put_con:
	fwnode_handle_put(con);
	return ret;
err_port:
	if (s->port)
		typec_unregister_port(s->port);
	return ret;
}

static void s2_remove(struct i2c_client *client)
{
	struct s2mm006 *s = i2c_get_clientdata(client);

	unregister_pm_notifier(&s->pm_nb);
	cancel_delayed_work_sync(&s->work);
	if (s->psy)
		power_supply_unregister(s->psy);
	if (s->partner_dp)
		typec_unregister_altmode(s->partner_dp);
	pd_info_drop_partner(s);
	if (!IS_ERR_OR_NULL(s->partner))
		typec_unregister_partner(s->partner);
	if (s->port) {
		typec_port_set_usb_power_delivery(s->port, NULL);
		usb_power_delivery_unregister_capabilities(s->port_snk);
		if (s->port_pd)
			usb_power_delivery_unregister(s->port_pd);
		typec_unregister_port(s->port);
	}
	typec_mux_put(s->tmux);
	typec_switch_put(s->sw);
	if (s->mux)
		put_device(&s->mux->dev);
	if (s->chg_bus)
		i2c_put_adapter(s->chg_bus);
}

static const struct of_device_id s2_of_match[] = {
	{ .compatible = "samsung,s2mm006" },
	{ }
};
MODULE_DEVICE_TABLE(of, s2_of_match);

static struct i2c_driver s2_driver = {
	.driver = { .name = "s2mm006", .of_match_table = s2_of_match },
	.probe = s2_probe,
	.remove = s2_remove,
};
module_i2c_driver(s2_driver);

MODULE_DESCRIPTION("Samsung S2MM006 USB-C PD + PS8743B DP mux (Galaxy Book3 Go)");
MODULE_VERSION("3.12");
MODULE_LICENSE("GPL");
