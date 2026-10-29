# External DP 4 lanes: why lanes 2/3 never lock (analysis 2026-10-29, r154, CHANGES §163)

New fact: on this laptop Windows drives the office monitor (2560x1600, HBR2 x4) at high refresh. So the board routes
4 lanes and the monitor is fine. The fault is in our output path.

## Read-only measurements (r154, office monitor attached, 2-lane state, ~09:00 KST)
- One xHCI only (a600000.usb, combo PHY 88e8000). usb2 = 5000M SS root hub, 0 devices. No SS device active.
- typec port0 orientation `reverse` (cc2). The typec_mux devices are 88e8000.phy-mux and 88e8000.phy-switch, so the
  mux/switch handles in s2mm006 are the qmp-combo ones.
- The journal has never shown "mode N pending", "applying pending" or "USB3 init refused" (all boots). The pin-C mux
  set at 08:34:14 ran before DP was powered, so qmp_combo_apply_mode() ran at once (no deferred switch).
- Every 4-lane training logs `BOOK3GO dp phy: lanes 4 rate 5400 typec_rev 0 rev 0 mode 0x5c pol 0x0a/0x0a`.
- Windows ACPI (DSDT display XML): DPAUXPolarity 0, DPMaxLinkRate 540000, and NO DPLaneMapping / DPFixedLanedConfiguration /
  DPExternal#LaneCountOverride entries, although qcdxkm7280.sys knows these keys. Windows uses the default lane map and HBR2.
- gpio105 (EmuEC drives it after a mux change) is already out high (unclaimed). Not a lane-enable lead.

## Code facts
- s2mm006 apply_mux(): pin C/E -> PS8743B 0xeb|0x04 (cc2 -> 0xef), TYPEC_DP_STATE_C to typec_mux_set, and always
  typec_switch_set(NORMAL), because the PS8743B does the flip. So the PHY sees NORMAL in every case (typec_rev 0).
- qmp_combo_typec_mux_set(): STATE_C -> QMPPHY_MODE_DP_ONLY. 0026 defers the switch only while dp_powered_on. com_init
  then writes only DP_MODE to PHY_MODE_CTRL. 4-lane v4 config: bias 0x3f/0x3f, drvr 0x10/0x10, PD_CTL both pairs up.
- In NORMAL orientation the 2-lane DP runs on dp_tx2. In 4-lane, the extra lanes (sink lanes 2/3, whatever the msm
  lane map) come from the dp_tx block: the pins that carry USB3 SSTX/SSRX in USB mode.

## Ranked root causes
1. **P/N polarity (or pair order) of the dp_tx block (USB3 SS pins) on the board/PS8743B path. Most likely.**
   Training passes CR and EQ (symbol lock + interlane align) on all 4 lanes. Then, as soon as the stream starts, the
   sink loses lock and lanes 2/3 count ff ff symbol errors while lanes 0/1 count 0. The training patterns (TPS1-3) are
   sent unscrambled, and an inverted 8b/10b lane still decodes K28.5/D10.2 (a complemented code is the
   opposite-disparity form of the same symbol). Scrambled video does not decode that way and gives disparity errors at
   once. It fails the same way at HBR and HBR2, so it is not margin. USB3 receivers correct polarity themselves, so
   boards often swap P/N on SS pairs. DP receivers do not.
   The dp_tx TX_POL_INV (book3go_dp_pol0) was never swept with real training: the 06:35 sweep used replug only (no
   training), and run F/G swept only pol1 (dp_tx2, which carries the lanes that already work).
2. **PHY lane direction (rev=1) + lane map.** s2mm006 always gives NORMAL to the PHY. In 4-lane mode rev=1 changes
   DP_PHY_MODE 0x5c -> 0x4c (block/pair order). It was never tested with valid double modesets (run D never ran).
   It partly overlaps a pair-swap lane map but is not identical.
3. **The Windows PS8743B tuning set (UsbDpmux2Phy04..10: 0x32=60 0x3b=80 0x3e=40 0x3f=c0, 0x35/0x36/0x3c=00), all at
   once.** F/G wrote one register at a time, and only 0x32 touched the DP path. Windows writes all of them after every
   mode write.
4. **The PHY is still in USB3+DP combo mode (hypothesis 1). Unlikely.** In combo mode the dp_tx block carries USB, so
   the sink would not get CR on lanes 2/3. It gets CR and EQ. No pending switch was ever logged. This cannot be proven
   read-only: the COM registers have no debugfs and /dev/mem is banned. Patch 0033 logs it on the next 4-lane train.
5. DT data-lanes / msm lane map: the map only permutes logical lanes. It cannot cure symbol errors on 2 lanes that
   trained. Windows uses the default map. Low.
6. Swing/pre-emphasis: forcing PE broke training (§162). msm copies lane 0's adjust request to all lanes: a real gap,
   but secondary.

## Upstream notes
- X13s (sc8280xp) and sc7280 Chromebooks reach 4-lane DP through the same qmp-combo DP-only path. There the PHY goes
  straight to the connector (or through a retimer that follows the orientation), and the orientation goes to the PHY.
  This board is the unusual case: the PS8743B flips and the PHY stays NORMAL. No known upstream qmp-combo DP-only bug
  matches "trains, then loses lock". (Not checked online in this round.)

## Artifacts
- patches/0033-phy-qcom-qmp-combo-book3go-log-com-mode-4lane.patch (generator patches/make-0033-qmp.py). On every
  4-lane DP PHY config it logs qmpphy_mode, the COM PHY_MODE_CTRL/TYPEC_CTRL/RESET_OVRD registers, PD_CTL, bias/drvr
  of both blocks, the init counts and the pending mode. Log only. Dry run on /work/k154 OK.
- kernel-modules/dp163/phy-qcom-qmp-combo.ko md5 a6c6babffd4f77e413f2eb53d0bec919. vermagic 7.3.0-dirty-r154, BTF
  against the /work/k154 vmlinux .BTF (610f88f8), stripped, signed with the r141 key (20:61:0B:8E..D1:17).
  NOT installed.
- s2mm006 v3.14: not made. mux_tune in v3.12 (running) already keeps several registers and re-applies them after each
  mode write, so the Windows set can be tested with knobs. If cause 1 is confirmed, the fix belongs in qmp-combo (a
  board-specific dp_tx TX_POL_INV, from DT or as a default), not in s2mm006.
- Test kit: evidence/office-dp-2026-10-29/followup3/{t163.sh,run163.sh,r163.sh}.

## Test plan (monitor attached, no human action)
Copy the three scripts to /tmp on the laptop and run as root: `systemd-run --unit t163 --collect /tmp/run163.sh`
1. rev=1 x 24 lane maps, 4L HBR2, double gdctl modeset (1080p60, then 1600p60), default polarity.
2. rev=1 x 4 maps at HBR (270000).
3. pol0 (dp_tx TX_POL_INV) in {0,5,15,2,8,3,12,1,4,10} x rev -1/1 x maps 0x3210/0x1032.
4. Windows PS8743B tuning all at once (mux_tune x7), maps 0x3210/0x1032/0x0123 x rev -1/1, then mux_tune 0xffff.
On the first lock (in_sync 1): try 2560x1600@144 (double modeset), keep it if in_sync is 1 and bpp >= 24, hold for
180 s, then stop. r163.sh always restores (trap EXIT): msm knobs 0, qmp knobs -1, mux_tune cleared, 2L HBR2 @60, and
it logs bpp and the eDP state. Results: /var/lib/book3go-office-dp/t163.log and t163.tsv. About 25 min if nothing
locks.
With 0033 loaded (a later one-shot boot), a single 4-lane train settles hypothesis 1 from the "dp phy com" line
(expect qmpphy_mode 1 and PHY_MODE_CTRL = DP_MODE only).
