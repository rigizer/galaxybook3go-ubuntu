# Power: s2_work / pm_runtime_work and s2idle not reaching CX/DDR (2026-10-29)

Read-only on the laptop (<LAPTOP_IP>, kernel 7.3.0-dirty, up ~27 min, AC + charger on port 0, office monitor on port 1). Only ftrace (rpm + workqueue events, 2-5 s), /proc, sysfs, debugfs and the journal were read. No suspend, no reboot, no parameter changed.

## 1. s2_work 158 ms/s and pm_runtime_work 388 ms/s

### Measured
- Ports: port 0 = i2c-1 (984000.i2c) 1-0033, charger, 15 V 2.66 A. Port 1 = i2c-3 (98c000.i2c) 3-0033, DP partner (we source). Both ports are "busy", so both poll at poll_ms = 100 ms.
- s2_work: 89 runs in 5 s (2 ports x ~9/s), 774 ms of wall time per 5 s = ~155 ms/s, max 70 ms. This is wall time (i2c waits, msleep in the rekick paths), not CPU time. Powertop reports the same number.
- One poll of an attached port reads the interrupt bytes 0x02..0x07 in one burst, then 0x11, 0x12, 0x14, 0x0e, 0x1A (DP port) and 0x1C (handle_power), plus the interrupt-clear writes. That is about 7 transfers. At 10 polls/s and ~3 geni IRQs per write+read transfer, this gives ~200 IRQs/s per bus. Measured: 984000 216/s, 98c000 ~190/s. On battery with nothing attached, the poll period is poll_idle_ms = 1 s, so ~6 transfers/s and ~17 IRQs/s (as in §154).
- So the jump from ~17/s to ~200/s comes from "a partner or VBUS is present", not from charging itself. The charger keeps port 0 busy, the monitor keeps port 1 busy.
- i2c runtime PM: autosuspend_delay_ms = 250 on both controllers. With a 100 ms poll they never suspend: rpm_resume returns 1 (already active, ~1 us). They are NOT the source of pm_runtime_work.
- **pm_runtime_work comes from the SuperSpeed root hub usb2.** usb2 runtime_status keeps cycling through "suspending". Every ~670 ms, pm_runtime_work runs rpm_suspend(usb2). The call takes ~550 ms and fails with -EBUSY (-16). hub_event then resumes the hub, and the cycle repeats (autosuspend_delay_ms = 0). 550/670 is ~800 ms/s of worker time, which matches the 388-780 ms/s measured. The other pm_runtime_work items (gpu, gmu, iommu, efuse) each take < 2 ms.
  - Likely cause: the SS root port has no USB3 lanes behind it (port 1 in DP mode, no SS device). xhci bus suspend waits for a port state that never comes, then gives up. Confirming this needs portsc from debugfs, which lockdown currently denies.

### Fixes
1. **s2mm006 v3.13 (built, not installed): adaptive poll.** An attached port polls at poll_ms (100 ms) only while something is changing:
   - for poll_settle_ms (10 s) after an attach or any activity (interrupt byte, 0x14/0x0e change, alt event)
   - while a PD request is pending or in flight, or a detach debounce or stuck PD is active
   - while a StartAlt re-arm, ZEUSLAP re-request, HPD kick or mux re-send is pending
   - while a recover_now or mux knob request is pending

   Otherwise the period is poll_attached_ms = 500 ms. Setting poll_attached_ms=0 restores the v3.12 behaviour at runtime.
   - Estimate: per attached port, 10 -> 2 polls/s. i2c IRQs drop from ~200/s to ~40/s per bus (~320 fewer IRQs/s with both ports in use), and s2_work from ~155 to ~30 ms/s. Roughly 20-50 mW less while a charger or monitor is attached. Nothing changes on battery with nothing attached.
   - Risk: after the settle window, a DP Attention / HPD IRQ is handled up to 500 ms late. If the monitor misbehaves, set poll_attached_ms=200.
   - The charger watchdog (30 s) and the recovery timers (seconds) are not affected.
2. **IRQ-driven design:** the chip has an interrupt line. The ACPI GpioInt numbers 768/640 (port 0) and 832/704 (port 1) are not decoded to TLMM pins yet (notes/typec-s2mm006-re.md), and the DT gives the s2mm006 nodes no interrupt. Next step, which needs a human to plug and unplug a charger: watch the TLMM input states (/sys/kernel/debug/gpio, needs lockdown off) during the plug and find the pin that follows the PDIC 0x02..0x07 interrupt bytes. Then use a threaded IRQ with a slow safety poll (5-10 s). That would bring the polling cost close to 0.
3. **i2c autosuspend:** no change needed. With a 100 ms poll the controller stays awake anyway. With a 500 ms or 1 s poll it suspends and resumes once per poll, which is cheap. Raising the delay to e.g. 1000 ms would only keep the QUP clock and its votes on all the time.
4. **usb2 root hub loop (the largest item, and not s2mm006):** this can be tested live, with no reboot and no suspend: `echo 2000 > /sys/bus/usb/devices/usb2/power/autosuspend_delay_ms` (or `control=on`), then re-trace pm_runtime_work. A lasting fix is a udev rule for the xhci SS root hub, then a root-cause search in xhci-hub (portsc of the SS port while in DP mode). Not done now: the request was read-only and the DP test is running.

## 2. s2idle: no CX/DDR, early wake

### Measured
- This boot:
  - lid close at 403.9
  - suspend entry at 405.54
  - devices suspended by ~405.8
  - resume already running at 406.32 (usb 1-1 reset)
  - suspend exit at 408.04
  - logind "Lid opened" at 408.05

  Boot -3 and the §154 rtcwake test (boot -1, 629.6 -> 632.8) look the same. The time actually spent in s2idle is < 0.5 s. The rest of the "3 s" is the USB resume: 1-1 and 1-1.4 are reset, then 1-1.3 (the mouse dongle) gets three resets with -71.
- suspend_stats: success 1, fail 0. Nothing aborted the suspend; it was entered and then left.
- wakeup_sources: every wakeup_count is 0.
  - gpio-keys (lid) has an event at 405.815, inside the suspend. In this boot the lid really was opened.
  - Events after resume: charger 408.4, sbs 409.5, s2mm006-usbc0 409.6, mmc2 410.8.
  - So the lid is the only source with an event during this suspend.
  - The rtcwake test shows no lid event, and its wake source was not logged: there is no /sys/power/pm_wakeup_irq, and pm_debug_messages is off.
- Wakeups still armed after book3go-wakeup-policy:
  - 0-0040 (touchpad), 12-0005 (keyboard)
  - 1e40000.ipa, remoteproc 3700000/4080000/a300000
  - alarmtimer, pwrkey, rtc, charger, gpio-keys

  a600000.usb (dwc3) is disarmed, and every USB device has wakeup disabled.
- USB: the 1-1 hub and the 1-1.3 2.4G mouse have power/control=on (the earlier hub autosuspend attempt was reverted); the camera is on auto. With the hub held on, the HS port is never in L2 when dwc3-qcom suspends, so it logs "port-1 HS-PHY not in L2". The PHY is then powered down anyway, so on resume every device needs a reset, and the mouse dongle fails with -71 three times.
- qcom_stats: cxsd 0, ddr 0, aosd 0; adsp and cdsp do sleep. CX collapse cannot happen while the dwc3 PHY is not in L2 (USB keeps its interconnect/CX votes) and the modem is on (book3go.modem=on). The s2idle window is also too short for it.
- s2mm006: the PM notifier cancels the poll work at PM_SUSPEND_PREPARE and restarts it at PM_POST_SUSPEND (+200 ms). It holds no wakeup source across suspend. Its power_supply wakeup sources (usbc0/1) are not armed, and their events all come after resume. **s2mm006 does not block or shorten s2idle.**

### Prioritised plan
1. **Find the wake IRQ (one suspend test).** Run `echo 1 > /sys/power/pm_debug_messages`, then `rtcwake -m freeze -s 30` with the lid open, AC off and no monitor. The journal then names the wakeup IRQ ("Triggering wakeup from IRQ" / "wakeup pending"). Also compare /proc/interrupts before and after, including the PDC and msmgpio lines.
2. **Disarm the wakeups that are not needed for lid, keyboard and power key (one suspend test).**
   - Disarm: 0-0040 touchpad, 1e40000.ipa, the remoteproc wakeups (modem 4080000, if mobile data is not needed while asleep) and charger (otherwise plugging in AC wakes the system).
   - Keep: 12-0005 keyboard, gpio-keys, pwrkey, rtc/alarmtimer.
   - Add the result to book3go-wakeup-policy.
3. **USB before suspend (one suspend test each).**
   a. Easiest: a sleep hook that unbinds or deauthorizes 1-1.3 (the mouse dongle) before suspend and rebinds it after. Alternatively, USB_QUIRK_RESET_RESUME for 32c2:0064 (`usbcore.quirks=32c2:0064:b`), so the reset is planned rather than a -71 storm.
   b. HS-PHY L2: let hub 1-1 runtime-suspend only during system sleep (control=auto in the sleep hook, back to on after resume). This avoids the runtime-autosuspend mouse problem seen earlier and lets the port reach L2.
   c. If L2 still fails, check the dwc3-qcom suspend path: are hs_phy_irq and the PDC dp/dm IRQs armed, and is the port in U3 before the qcom suspend runs?
4. **Re-check CX/DDR (one suspend test, 60 s or longer, modem off).** After steps 1-3, read cxsd/ddr again. If they are still 0, the next suspects are the modem/remoteproc votes and the display (DP parked).
5. **Not a suspend item:** the usb2 root hub suspend loop (section 1, fix 4) costs ~0.5-0.8 s/s of worker time while the system is awake.
