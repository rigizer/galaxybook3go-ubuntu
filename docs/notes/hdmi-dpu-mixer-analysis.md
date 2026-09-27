# External DP (USB-C alt mode -> dock HDMI): DPU mixer analysis (-119)

Status: container research only. No laptop access, nothing installed. Patches 0010/0011 drafted against /root/kernel (7.3.0-rc3).

## Measured on hardware (from the coordinator)
- Alt mode, HPD, EDID: work. DP-1 connected, 1920x1200.
- DP-1 + eDP under Xorg modesetting: atomic check fails, "unable to find appropriate mixers", dpu_rm_reserve -119 (-ENAVAIL).
- After a failed DP attempt with the panel off, the panel alone was also refused with -119.
- DP link training never exercised.

## Root cause (code references: drivers/gpu/drm/msm/disp/dpu1)

1. DSPP requirement. `dpu_crtc_get_topology()` (dpu_crtc.c ~1426):
   `if (crtc_state->ctm || crtc_state->gamma_lut) topology.num_dspp = topology.num_lm;`
   It checks only that a blob exists, not what it contains. Xorg modesetting puts an identity CTM on every CRTC (and a gamma LUT through legacy gamma), so every CRTC asks for a DSPP.
2. SC7280 catalog (catalog/dpu_7_2_sc7280.h): mixers are LM_0 (PP_0, **DSPP_0**), LM_2 (PP_2, pair LM_3), LM_3 (PP_3). There is one DSPP only, and only LM_0 is wired to it. 1920x1200 > MAX_HDISPLAY_SPLIT(1080) with 3D-merge, so each CRTC wants num_lm = 2... except LM_0 has no pair, so a 2-LM topology can only use LM_2+LM_3, and a DSPP topology needs LM_0. In `_dpu_rm_check_lm_and_get_connected_blks()`, when num_dspp != 0 a mixer without a DSPP is rejected (`lm_cfg->dspp - DSPP_0` < 0 -> "invalid DSPP"). So at most one CRTC can ever satisfy a DSPP request. With the panel holding LM_0/DSPP_0, the second CRTC with an identity CTM has no candidate -> -ENAVAIL (-119).
   **Second, equally blocking cause (checked afterwards):** sc7280 has `has_3d_merge = true`, so `dpu_crtc_get_topology()` sets `num_lm = (hdisplay > MAX_HDISPLAY_SPLIT(1080)) ? 2 : 1`. A 1920-wide mode therefore asks for **two** mixers, and the only pair is LM_2/LM_3 (LM_0 has no lm_pair). If the panel is 1920 wide (not measured here; check `xrandr`), it holds LM_2+LM_3 and DP can get only LM_0, which cannot form a pair: -ENAVAIL even with no CTM at all. This also explains the "panel refused after DP" case: DP took the pair while the panel was off. max_mixer_width is 2400 on sc7280, so one mixer is enough for 1920. Patch 0012 addresses this.
3. The "leak" after a failed check. The RM state (`dpu_global_state`) is a DRM private object duplicated into each atomic state; `dpu_crtc_assign_resources()` releases and re-reserves in that copy. A failed atomic check throws the copy away, so a failed check itself does not leak. Two real mechanisms explain the observed panel refusal instead:
   - **Allocation order (most likely).** `_dpu_rm_reserve_lms()` scans mixers from LM_0 upward and takes the first free one, even when no DSPP is needed. With the panel off, a DP commit that succeeds (or Xorg's retry with DP enabled) gets LM_0 (+DSPP_0 because of the identity CTM). The DP CRTC now really owns the only DSPP mixer; turning the panel back on then fails with -119. It looks like a leak but is a committed reservation by the DP CRTC.
   - **Real bug found while reading:** in `_dpu_rm_reserve_lms()` the commit loop does `global_state->dspp_to_crtc_id[dspp_idx[i]] = topology->num_dspp ? crtc_id : 0;` with `dspp_idx[]` zero-initialised. A CRTC reserving without a DSPP therefore writes 0 into `dspp_to_crtc_id[0]` (DSPP_0), wiping the owner record of the CRTC that holds DSPP_0. The hardware pointer in that CRTC's state stays, so two CRTCs can later end up believing they may use DSPP_0. Not the cause of -119, but it becomes live as soon as patch 0010 lets DP reserve without a DSPP, so it must be fixed together.

## Upstream (from knowledge; no web check done, network tools not used)
- This 7.3-rc3 tree already has the CRTC-based allocation refactor (dpu_crtc_assign_resources, virtual planes, dpu_rm_release_all_sspp, CWB). Those did not change the "any ctm blob => DSPP" rule.
- I know of no merged upstream patch that skips the DSPP for an identity CTM / linear gamma, nor one that prefers DSPP-less mixers. Discussions on dri-devel/freedreno about DSPP scarcity (SC7280/SC7180 multi-display) exist, but I cannot confirm a merged fix; treat 0010/0011 as local. Before upstreaming, search lore.kernel.org/linux-arm-msm for "dspp" + "ctm" + "identity".

## Patches
- `patches/0010-drm-msm-dpu-no-dspp-for-identity-ctm.patch` (dpu_crtc.c): request DSPPs only when the CTM is non-identity or the gamma LUT is non-linear (tolerance 0x100 for 8-bit legacy gamma). NULL dspp is already handled by `_dpu_crtc_setup_cp_blocks()` (`if (!dspp) continue`). color_mgmt_changed already triggers reallocation, so setting a real CTM later re-requests a DSPP.
- `patches/0011-drm-msm-dpu-rm-prefer-lm-without-dspp.patch` (dpu_rm.c): when no DSPP is needed, try mixers without a DSPP first (fall back to all mixers), and do not write dspp_to_crtc_id when no DSPP was reserved.
- `patches/0012-drm-msm-dpu-fallback-to-single-lm.patch` (dpu_crtc.c, applies on top of 0010): if reserving 2 LMs fails with -ENAVAIL for a single-interface, non-DSC, non-CWB CRTC whose hdisplay <= max_mixer_width, release and retry with 1 LM. Upstream: not known to me as merged; the MAX_HDISPLAY_SPLIT heuristic is still in this tree.

Build result (2026-09-27, container, /root/kernel with 0010+0011+0012, ARCH=arm64, W=1, `make M=drivers/gpu/drm/msm modules`, CONFIG_DRM_MSM=m): rc=0, no warnings in dpu_crtc.c/dpu_rm.c. msm.ko md5 fcc6c97fdeaebd300adcefdef866c10c (0010+0011 only: b654b41ea17e124be16aeadae29f4dc2). All three patch files pass `git apply -R --check` against the tree. Not installed anywhere. Note: the patched sources are still in /root/kernel (uncommitted); originals in /root/dpu-bak/.

| patch | md5 |
|---|---|
| 0010-drm-msm-dpu-no-dspp-for-identity-ctm.patch | 02b43237d7839e65563b5ac42275ec8b |
| 0011-drm-msm-dpu-rm-prefer-lm-without-dspp.patch | 5e24339efb36a5a55d6327fccaf63988 |
| 0012-drm-msm-dpu-fallback-to-single-lm.patch | c7d020d968870cb0cd01656522525380 |

## Userspace stop-gap (UNTESTED)
The -119 comes from the CTM/gamma blobs being present. Options without a kernel change:
1. Remove the CTM blob from the DP output (and the panel) before enabling it:
   `xrandr --output DP-1 --set CTM 0` is not valid (CTM is a blob property; modesetting exposes it as a 9x64-bit list). modesetting in Xorg 21.1+ exposes "CTM" as an output property; there is no documented "unset" value. Setting it to identity does not help (the blob still exists).
2. Practical stop-gap: avoid the two-CRTC case - turn the panel off and use DP alone:
   `xrandr --output eDP-1 --off --output DP-1 --mode 1920x1200 --pos 0x0`
   Risk: DP link training has never run; if it fails both screens are dark. Also, with the current kernel DP will take LM_0/DSPP_0 and the panel may refuse to come back (-119) until DP is turned off: `xrandr --output DP-1 --off --output eDP-1 --auto`.
3. Wayland/weston or `modetest` (no CTM set) would also avoid it; `modetest -M msm -s <dp_connector_id>@<crtc_id>:1920x1200` from a VT with X stopped exercises DP link training without any CTM.

Because of the 2-LM cause, a CTM-only stop-gap is likely NOT enough while the panel is on. DP-only (option 2/3) is the only userspace path expected to light DP on the stock kernel.

Safe test protocol (all UNTESTED; before any reboot ask "main" for the go-ahead; never change saved_entry, default is book3go-typec; never hot-reload s2mm006):
```
# on the laptop, as root, before the xrandr step
( sleep 90; [ -e /run/dp-ok ] || systemctl reboot ) &   # or grub-reboot book3go-full && reboot
DISPLAY=:0 xrandr --output DP-1 --mode 1920x1200 --right-of eDP-1
# from the PC within 90 s: ssh laptop 'touch /run/dp-ok; dmesg | tail -50'
```
Use `grub-reboot <book3go-full entry>` in the watchdog so a hang lands on the known-good entry. Keep SSH on Wi-Fi (not the dock's Ethernet) since the dock may reset.

## Recommended order
1. modetest DP-only from a VT (exercises link training, no CTM, no Xorg). Watchdog as above.
2. Build a kernel with 0010+0011; then xrandr eDP+DP under Xorg. Expect: panel on LM_0+DSPP_0 (or no DSPP at all), DP on LM_2(+LM_3).
3. Check `/sys/kernel/debug/dri/0/state` for mixer/dspp assignment per CRTC.

## Laptop result (2026-09-27 11:44-11:55)
- Panel 1920x1080 confirmed, so the 2-LM cause is real. With 0010-0012: panel crtc-0 = LM_2+LM_3, DP crtc-1 = LM_0 (1-LM fallback), no DSPP. **Both screens show a picture.**
- DP link: HBR2 x 2 lanes (pin D), 1920x1200 up to 144 Hz; at 144 Hz bpp drops to 18, at 59.95 Hz bpp 30.
- The "-119" log lines remain once per modeset (first 2-LM attempt before the 0012 retry). Candidate cleanup: make the first attempt quiet or try 1 LM first when hdisplay <= max_mixer_width.
- Boot with dock attached: no alt discovery until replug -> s2mm006 v2.4 (rekick) built, not yet tested.
- Do not read DP-1/dp_test_active in debugfs: NULL-deref oops in msm_dp_test_active_show.
