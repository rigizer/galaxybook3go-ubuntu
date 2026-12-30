# Changelog

## v1.1.3 (modem firmware, GRUB menu, experimental 5G data)

Kernel base (Linux 7.3.11), config and out-of-tree drivers are those of v1.1.2. The kernel release string is still
`7.3.11-dirty-r154`. The device tree changes, and the kernel is rebuilt with a new throwaway module signing key.

- **This image has not been booted on hardware yet.** The build and the checks of the image file passed.
- **Do not upgrade by installing only the `linux-image` package.** It contains neither the DTBs in `/boot/dtbs` nor the
  out-of-tree drivers. Write the new image instead (see SECURITY.md).

Firmware helper (`book3go-install-firmware`):

- Fixed: the 151 `modem_pr` files were reported as `MISSING`, because the Windows driver store keeps them in one flat
  folder with numbers appended to the names (issue #7). They are now found by checksum, or by the driver package's INF
  for a driver version that is not in the checklist.
- If the source holds several different versions of a file and none matches the checklist, the file is reported as
  `AMBIGUOUS` and not copied.
- Tested with made-up files only, not with a real Windows driver store.

GRUB menu:

- Fixed: "UEFI firmware settings" did not work, because its GRUB module was not built in.
- Fixed: installing or removing a kernel package, updating `grub-efi-arm64` or running `update-grub` replaced the image's
  menu with one that has no `devicetree` lines, which this laptop needs. `update-grub` now writes the image's own menu.
- The menu no longer switches to a kernel that lacks this project's drivers while one that has them is installed.
- `scripts/ci-check-image.sh` checks the GRUB modules of all menu commands, the `update-grub` diversion and the
  `devicetree` lines.

To protect the menu of an existing v1.1.2 installation, run:

```sh
sudo dpkg-divert --local --rename --divert /usr/sbin/update-grub.distrib --add /usr/sbin/update-grub
printf '#!/bin/sh\n/usr/local/sbin/book3go-write-grubcfg || true\n' | sudo tee /usr/sbin/update-grub >/dev/null
sudo chmod 755 /usr/sbin/update-grub
sudo update-grub
```

These commands were tested in a container. They do not fix the "UEFI firmware settings" entry.

5G data (experimental):

- The kernel now loads the modem's IPA firmware itself, into its own memory region, so that the data interface
  `rmnet_ipa0` can appear. This was tested only by the reporter of issue #7, on one laptop with Linux 7.3.8.
- ModemManager stays off by default, so there is no automatic connection. The mobile network settings window still says
  that mobile data cannot be used.
- The default DTB has this change too: if `ipa_fws.elf` is installed, it is loaded on every boot, also with the modem
  off. Resume from suspend has not been tested.

The freeze reported in issue #7 was probably fixed by the CVE-2026-161675 change that came with v1.1.2 (it is in Linux
7.3.10 and later). This has not been confirmed on hardware.

## v1.1.2 (GRUB fix, Linux 7.3.11)

Fixes the GRUB error that stops the v1.1.1 image, and moves the kernel source from Linux 7.3.8 to the **7.3.11 stable**
release. The kernel release string becomes `7.3.11-dirty-r154`.

- **This image and kernel have not been booted on hardware yet.** The build and the checks of the image file passed.
- **Update the kernel and the DTBs together.** The release has no separate DTB package, so write the new image instead
  of installing only the `linux-image` package (see SECURITY.md).
- **`dmesg` now needs `sudo`.**

Image:

- Fixed: GRUB on the EFI partition had no gzip support, but `/boot/vmlinuz-*` is gzip-compressed. The v1.1.1 image
  therefore shows the menu and then stops with "plain image kernel not supported" (reported in issue #7). The `gzio`
  module is now built in.
- `scripts/ci-check-image.sh` now fails if GRUB cannot read the kernel of the image.

Not changed: the other reports in issue #7 (5G data, a freeze that did not come back with `fastrpc` blocked, and
`modem_pr` files that `book3go-install-firmware` does not find). Whether 7.3.11 affects the freeze is not known.

Kernel:

- Base: `linux-7.3.tar.xz` + `patch-7.3.11.xz`, both pinned by sha256 in `scripts/fetch-kernel.sh`. This picks up all
  fixes in 7.3.9 to 7.3.11. Some of them, in code that our config builds:
  - CVE-2026-161675 (device tree): the ADSP remote heap could still be used for normal allocations after it had been
    handed to the DSP, which can abort the kernel. The DTBs change with it (`reusable` becomes `no-map`, 8 MiB less
    memory for Linux), so install the new DTBs together with the kernel.
  - CVE-2026-146301, -146302, -146303, -157820, -157821, -161744 (fastrpc), CVE-2026-157369 (drm/msm),
    CVE-2026-161666 (Bluetooth hci_qca), CVE-2026-161652 (pinctrl-msm), CVE-2026-146359 (i2c-qcom-geni).
  - CVE-2026-157837 and CVE-2026-157839 (TCP), CVE-2026-146171 (mount namespaces).
- Removed patch 0014 (xen/events, CVE-2026-145923): it is part of 7.3.9.
- Removed patch 0013 (namei, upstream 8189ab688f5a): upstream reverted it before v7.3 (214897acc8c2) because the bug
  class is bigger than that patch can fix, and its CVE-2026-98980 was rejected. The first half of the fix
  (CVE-2026-98981) has been in the base since 7.3. A narrow race remains in which a lookup can see a file hidden under a
  mount while that file is being deleted. The full fix (038cdf3e5887, 57da8606128e) is marked for 7.3 stable but is not
  in 7.3.11.
- New config `kernel/config-7.3.11-r154`, replacing `config-7.3.8-r154`. The move to 7.3.11 itself changes no option.
- Config hardening:
  - On: `SLAB_FREELIST_RANDOM`, `SLAB_FREELIST_HARDENED`, `INIT_ON_ALLOC_DEFAULT_ON` (zeroes memory on allocation; costs
    some speed, `init_on_alloc=0` on the kernel command line turns it off), `RANDOMIZE_KSTACK_OFFSET_DEFAULT`
    (`randomize_kstack_offset=off` turns it off) and `SECURITY_DMESG_RESTRICT` (`dmesg` now needs `sudo`).
  - Off: `LEGACY_TIOCSTI` (programs without `CAP_SYS_ADMIN` can no longer type into their terminal; sysctl
    `dev.tty.legacy_tiocsti`) and `XEN` with all its drivers (the laptop is never a Xen guest; KVM stays on).

Scripts and docs:

- New: `SECURITY.md` lists what `apt upgrade` does not update (kernel, GRUB on the EFI partition, drivers, firmware) and
  how to report a problem. README.md and BUILDING.md warn against distributing images built with `scripts/legacy/`.
- The GitHub Actions of the workflows are updated and pinned by commit; Dependabot proposes updates.

## v1.1.1 (per-machine keys)

Same kernel sources, device tree and drivers as v1.1.0. The kernel is rebuilt with a new throwaway module signing key,
so use the kernel package and the image of the same release together. Not booted on hardware yet.

Image:

- Fixed: the v1.1.0 image contains two keys that Ubuntu packages generated while the image was built, so every copy has
  the same ones: the self-signed `ssl-cert-snakeoil` certificate and key, and `/etc/brlapi.key` (local access to braille
  displays). The image now ships without them and each machine creates its own on the first boot. The module signing key
  is not affected; only its public certificate is published.
  On a system already made from the v1.1.0 image, run:
  `sudo make-ssl-cert generate-default-snakeoil --force-overwrite` and
  `sudo sh -c 'umask 137; rm -f /etc/brlapi.key; mcookie > /etc/brlapi.key'`.

## v1.1.0 (security update, firmware-free image)

Kernel source moved from vanilla Linux 7.3 to the **7.3.8 stable** release, plus two security backports that 7.3.8
does not carry yet. The kernel release string becomes `7.3.8-dirty-r154`. The device tree and out-of-tree
drivers are unchanged.

Kernel:

- Base: `linux-7.3.tar.xz` + `patch-7.3.8.xz`, both pinned by sha256 in `scripts/fetch-kernel.sh`. This picks up all
  fixes in 7.3.1 to 7.3.8, including the genirq `/proc/interrupts` header fix (e74798f2f8e1) that was missing before.
- New patch 0013: backport of upstream 8189ab688f5a, "namei: don't reveal overmounted entries in refwalk" (VFS).
  No CVE assigned yet.
- New patch 0014: backport of upstream d03e35d8317a, "xen/events: take xenbus device reference for events",
  **CVE-2026-145923** (XSA-544). Our config builds `drivers/xen/events` (`CONFIG_XEN=y`).
- Refreshed for 7.3.8: 0004 (qrtr name service, rebased on 7.3.8's change to keep going after a failed send), 0005
  (audio: the LPASS clock drvdata ordering fix is upstream now, so that part was dropped), 0003 and 0010 (offsets).
- New config `kernel/config-7.3.8-r154`: the r154 config resolved by `olddefconfig` on 7.3.8. It turns on three new
  default options (`ARM64_ERRATUM_2738461`, `ARM64_WORKAROUND_BROKEN_AMU_CORECNT`, `HAVE_EXIT_THREAD`) and drops three
  unset ones that no longer exist. `config-7.3.0-r154` stays as the config of the shipped kernel.

Reviewed and not backported:

- CVE-2026-98941 (ext4, large folios on encrypted inodes): the fix exists only for 7.2.y. Its commit message says it
  is not needed in 7.3, where that ext4 code was refactored. The 7.3 write-completion path has no fscrypt bounce-page
  handling for the crash to hit.
- CVE-2026-145924/-145925/-145926/-145927 (xen-pciback, xen-netback, xen-blkback): those backends are not built in
  our config.

Image:

- New: a firmware-free Ubuntu 26.04 image, built and checked by `scripts/ci-*.sh` and the `build-image` workflow
  (BUILDING.md section 8). It uses the 7.3.8 kernel and includes the audio topology. Not booted on hardware yet.
- New: `book3go-install-firmware` copies the firmware from the laptop's own Windows installation (FIRMWARE.md).
- New: `scripts/build-topology.sh` rebuilds the audio topology byte-identical from source.

Scripts and docs:

- `scripts/*.sh` are now committed as executable.
- BUILDING.md, README.md and config.env.example describe the 7.3.8 base.

Not changed in this release: the installer image pipeline in `scripts/legacy/`, `image/autoinstall.yaml` and
`book3go-postupdate-check` still name the `7.3.0-dirty-r154` release of the shipped r144 image. The new kernel has not
been booted on hardware yet.

## v1.0.0

First public release: image r144, kernel `7.3.0-dirty-r154` (vanilla Linux 7.3 + 12 patches), config
`kernel/config-7.3.0-r154`, device tree, four out-of-tree drivers (s2mm006 v3.12, hid-book3go-kbd, book3go-ec2,
book3go-a96t396), rootfs overlay and build scripts.
