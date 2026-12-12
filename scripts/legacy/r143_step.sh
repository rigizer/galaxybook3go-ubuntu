#!/bin/bash
# r143 step (notes/r143-image-plan.md §A3): userspace overlays since r142 into LIVE and INST. Called by r143_build.sh
# with LIVE INST PORT KREL set. Every source file is sha256-pinned here (the gate re-reads them from the built image).
set -euo pipefail
OV=$PORT/installed-overlay
die() { echo "FAIL r143_step: $*" >&2; exit 1; }
# dest-path  mode  sha256  source (relative to $OV)
LIST="
usr/local/libexec/book3go-power-modes 0755 2222d531572a6acd1b481dd2cfa478c325bb56e11518bf2eeb1b4eeb2885e9a7 power-modes-dp-maxrate-2026-10-28/files/usr/local/libexec/book3go-power-modes
etc/systemd/system/book3go-power-modes.service 0644 5dc1045b34deeba0195ef519a247101ad274f63af2e717bc210269a43eb77419 live-fixes-2026-10-29/files/etc/systemd/system/book3go-power-modes.service
etc/systemd/system/power-profiles-daemon.service.d/50-book3go-fake-driver.conf 0644 7ceb0e0de332774118a455eea72eaafe0fa9b978b7c2897730f7fa7e039b5c88 power-modes-dp-maxrate-2026-10-28/files/etc/systemd/system/power-profiles-daemon.service.d/50-book3go-fake-driver.conf
usr/local/libexec/book3go-dp-maxrate 0755 1242a537a2f797558fd49130e098c3400078c838115b5f5b0d4adb017b96959a power-modes-dp-maxrate-2026-10-28/files/usr/local/libexec/book3go-dp-maxrate
etc/systemd/user/book3go-dp-maxrate.service 0644 0618f002ebd2463af35d98b251115b1f2916f1b2c139fb73236924b954c9efc6 power-modes-dp-maxrate-2026-10-28/files/etc/systemd/user/book3go-dp-maxrate.service
usr/local/sbin/book3go-dp-linkcheck 0755 14136bc368d38ce20ee2a871e6b91e3c8e8b05a5809998203ef041f1ff87d49f dp-4lane-2026-10-28/files/usr/local/sbin/book3go-dp-linkcheck
etc/systemd/system/book3go-dp-linkcheck.service 0644 f44b24282a66aa66f178dbdb3142300409e7f8e6740f8ea5987e08356f94e4bd live-fixes-2026-10-29/files/etc/systemd/system/book3go-dp-linkcheck.service
etc/udev/rules.d/99-book3go-dp-linkcheck.rules 0644 bcf615aaac43b9ea046f39cd11938ba42cd7720a89d5c8881686db4f3665c118 live-fixes-2026-10-29/files/etc/udev/rules.d/99-book3go-dp-linkcheck.rules
usr/local/sbin/book3go-dp-recover 0755 4a7f8d7c9b9a00d3045eca5f2c0deecc29adb3534751bead4273ce38980c3040 s2mm006-v3.11-2026-10-29/files/usr/local/sbin/book3go-dp-recover
etc/systemd/system/book3go-dp-recover.service 0644 7c0637caa655b5ac9c31f79be55deb7173ecc1376441e9cb8daa667569a2b9d7 s2mm006-v3.11-2026-10-29/files/etc/systemd/system/book3go-dp-recover.service
etc/systemd/system/book3go-dp-recover.service.d/10-need-recover-now.conf 0644 2c3ace7637fc4d0d11460263027ac28e5b97b35b2611a618eea1f559cacae6e6 live-fixes-2026-10-29/files/etc/systemd/system/book3go-dp-recover.service.d/10-need-recover-now.conf
usr/local/sbin/book3go-s2-verify 0755 1029dde57104e8b4e7b04655e2f0fe71cb5c3b6966b6750a644192cb9b3831d7 s2mm006-v3.11-2026-10-29/files/usr/local/sbin/book3go-s2-verify
etc/systemd/system/book3go-s2-verify.service 0644 6b0f0313b9684cc37eb88675a40f8d9544ddec511fd26d530f324b3cdd53ab56 s2mm006-v3.11-2026-10-29/files/etc/systemd/system/book3go-s2-verify.service
usr/local/sbin/book3go-src-test 0755 2e7a6777a69fce553e2dd481825247d1e1300a1e5f880c0086e2b6edbdcef150 s2mm006-v3.12-src-power-2026-10-29/files/usr/local/sbin/book3go-src-test
etc/systemd/system/book3go-src-test.service 0644 478501389e3bdc90c599ff917ba7de634bd980ad06ebfa80812a30d073aad402 s2mm006-v3.12-src-power-2026-10-29/files/etc/systemd/system/book3go-src-test.service
etc/udev/rules.d/99-book3go-src-test.rules 0644 7ca5069e468bbb3f4489f09a31715cc53afc9559509878ec28d44583fc81f2a4 s2mm006-v3.12-src-power-2026-10-29/files/etc/udev/rules.d/99-book3go-src-test.rules
usr/local/sbin/book3go-office-dp-test 0755 091b034cbfccd77009c60956fed5c8a45452db9ba7120c97a7a56757b05d2343 office-1440p144-2026-10-29/files/usr/local/sbin/book3go-office-dp-test
etc/systemd/system/book3go-office-dp.service 0644 c5630d53af95ec9b5cbf833047e50e9cea9afdc634770c38fea758bda7a9307e office-1440p144-2026-10-29/files/etc/systemd/system/book3go-office-dp.service
etc/udev/rules.d/99-book3go-office-dp.rules 0644 ee7e92b52db8e9a865942e736b7435df4f01c9f3955e266fa2ec84225b41c7be office-1440p144-2026-10-29/files/etc/udev/rules.d/99-book3go-office-dp.rules
etc/default/book3go-office-dp 0644 f764bc258bfeb887d7562048ded1965abddcf52ed06f6631cf464b9e3068d557 office-1440p144-2026-10-29/files/etc/default/book3go-office-dp
etc/systemd/journald.conf.d/50-size.conf 0644 45365b687a0a4cbb327366acab024301c10bd2b01b8932cdcf1b44f734d2013f perf-tune-2026-10-29/etc/systemd/journald.conf.d/50-size.conf
etc/systemd/system/apt-daily-upgrade.timer.d/50-ac-only.conf 0644 15a1b7ccb5857f8164ba951745c3c11ea7795f644772e1e41e30f11e05a9a716 perf-tune-2026-10-29/etc/systemd/system/apt-daily-upgrade.timer.d/50-ac-only.conf
usr/local/sbin/ufshcd-irq-affinity 0755 1f7b21d2549f72f56cc8ebeb357095b81c16d0a1ac8da95ec85c1c5bd2199263 perf-tune-2026-10-29/usr/local/sbin/ufshcd-irq-affinity
etc/systemd/system/ufshcd-irq-affinity.service 0644 bef2f4a5cb0d99e0bb0a97f4c8526e4100d8850979a4d618488a0683ceb65be7 perf-tune-2026-10-29/etc/systemd/system/ufshcd-irq-affinity.service
etc/systemd/system/ufshcd-irq-affinity.timer 0644 2b4094ee9759bc3629131c6cc8800aa9e1ebc3b85b5a21d8b05ce1d7f567e13c perf-tune-2026-10-29/etc/systemd/system/ufshcd-irq-affinity.timer
etc/dconf/profile/gdm 0644 bd07791a52b9d8f2e32f31b6ac6d21b2fe5adefe73ef4cb8124b66848072a053 gdm-nosuspend-2026-10-29/etc/dconf/profile/gdm
etc/dconf/db/gdm.d/10-book3go-nosuspend 0644 57efd7dabd906378dc18e0cb3e97a8335178c52cbffd4db7351f9841d719916d gdm-nosuspend-2026-10-29/etc/dconf/db/gdm.d/10-book3go-nosuspend
etc/systemd/system/book3go-office-dp.service.d/10-need-user-session.conf 0644 6c80339572166e952e6d86eaabd84a795365d74d753e466d9ee2fb277a08cbc9 office-dp-session-2026-10-29/etc/systemd/system/book3go-office-dp.service.d/10-need-user-session.conf
etc/systemd/system/book3go-office-dp.service.d/20-off-by-default.conf 0644 0a382fdb8393a3e826308e356426fb068f3898369996023888461147c291f826 office-dp-default-off-r143/etc/systemd/system/book3go-office-dp.service.d/20-off-by-default.conf
usr/local/sbin/book3go-postupdate-check 0755 7a60ec7fcb527166ad25ad47870af49e6a29e2e0a079a65714535f9e3d520f02 r143-postupdate-kver/usr/local/sbin/book3go-postupdate-check
"
echo "$LIST" | while read -r d m s src; do [ -n "$d" ] || continue
  [ "$(sha256sum < "$OV/$src" | cut -c1-64)" = "$s" ] || die "sha256 $src"; done
for R in "$LIVE" "$INST"; do
  echo "$LIST" | while read -r d m s src; do [ -n "$d" ] || continue
    install -D -m "$m" -o root -g root "$OV/$src" "$R/$d"; done
  printf '# CHANGES §142: remove after "install.sh --try-edac" succeeds\nblacklist qcom_edac\n' > "$R/etc/modprobe.d/book3go-qcom-edac-hold.conf"; chmod 0644 "$R/etc/modprobe.d/book3go-qcom-edac-hold.conf"
  rm -f "$R/etc/systemd/system/multi-user.target.wants/book3go-power-modes.service"
  mkdir -p "$R/etc/systemd/system/graphical.target.wants" "$R/etc/systemd/user/graphical-session.target.wants"
  ln -sfn /etc/systemd/system/book3go-power-modes.service "$R/etc/systemd/system/graphical.target.wants/book3go-power-modes.service"
  ln -sfn ../book3go-dp-maxrate.service "$R/etc/systemd/user/graphical-session.target.wants/book3go-dp-maxrate.service"
  chroot "$R" systemctl enable book3go-dp-recover.service book3go-s2-verify.service ufshcd-irq-affinity.timer >/dev/null 2>&1 || die "enable units $R"
  for t in fwupd-refresh.timer motd-news.timer update-notifier-download.timer man-db.timer whoopsie.path; do
    chroot "$R" systemctl disable "$t" >/dev/null 2>&1 || true; done
  chroot "$R" dconf update || die "dconf update $R"; [ -s "$R/etc/dconf/db/gdm" ] || die "no compiled gdm dconf db $R"
  rm -f "$R/etc/book3go-office-dp.enable" "$R/etc/systemd/system/book3go-office-dp.service.d/r182-pause.conf" "$R/etc/dconf/db/gdm.d/90-book3go-remote-nosuspend"
  # never in the image (plan §B)
  rm -f "$R/etc/book3go-src-test.enable" "$R/etc/grub.d/44_book3go_dp4" "$R/etc/grub.d/45_book3go_s2test" "$R/etc/grub.d/46_book3go_office1440" "$R/etc/grub.d/47_book3go_psr157" "$R/etc/grub.d/47_book3go_r154" "$R"/etc/grub.d/4[89]_book3go_* "$R"/etc/grub.d/5[0-9]_book3go_*
  rm -rf "$R/var/lib/book3go-office-dp" "$R/var/lib/book3go-s2-verify" "$R/var/lib/book3go-src-test" "$R/var/lib/book3go-test"
  echo "-- $R: r143 userspace overlays installed"
done
# Office winner (plan §A4): only if r143_build.sh was given one; it must already be turned into a reviewed conf.
if [ "${R143_OFFICE_WINNER:-none}" != none ]; then
  [ -f "$PORT/installed-overlay/office-winner-r143/book3go-office-dp.conf" ] || die "office winner set but no reviewed modprobe conf"
  for R in "$LIVE" "$INST"; do install -D -m 0644 "$PORT/installed-overlay/office-winner-r143/book3go-office-dp.conf" "$R/etc/modprobe.d/book3go-office-dp.conf"; done
fi
echo R143_STEP_DONE
