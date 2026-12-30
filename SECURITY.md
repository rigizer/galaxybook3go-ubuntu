# Security

This is a one-person hobby port. Fixes go to `main` and into the next release; older releases are not updated.

## What `apt upgrade` updates, and what it does not

This applies to the firmware-free images on the GitHub Releases page.

| Part | Updated by apt |
|---|---|
| Ubuntu packages (desktop, libraries, system services) | **Yes**, from the Ubuntu archive including `resolute-security`; snaps are updated by snapd |
| Kernel and its modules | **No** |
| GRUB on the EFI partition | **No** |
| Out-of-tree drivers, device trees, `book3go-*` helpers and settings | **No** |
| Firmware: the files listed in `/usr/share/doc/book3go-firmware-free/SOURCES` and what `book3go-install-firmware` copied from Windows | **No** |

- **Kernel.** Ubuntu's kernels do not support this laptop, so `/etc/apt/preferences.d/book3go-no-foreign-kernel` keeps
  apt from installing them. The installed kernel is this project's own package and is in no apt repository. An
  up-to-date `apt` therefore says nothing about kernel security fixes. Do not remove that file to get a newer kernel.
- **GRUB.** `EFI/BOOT/BOOTAA64.EFI` is a standalone GRUB made when the image was built. apt updates the GRUB packages on
  the root partition, but nothing copies them to the EFI partition. Secure Boot has to be off for this image, so the
  firmware does not check the boot loader either.

## Getting kernel and GRUB fixes

There is no in-place updater. [CHANGELOG.md](CHANGELOG.md) lists the kernel base and the security backports of each
release.

1. **Write a newer release image** to the stick (README.md, "Download and install") and install the firmware again.
   This erases the stick, so back up your files first.
2. **Build it yourself** when no release has the fix yet: add the patch to `kernel/patches/` and its `series` file and
   build the whole image (BUILDING.md section 8), which also takes the current GRUB from the Ubuntu archive.

Do not install only the `linux-image` package of another release. The out-of-tree drivers are not in that package,
and each release may be signed with a different throwaway key, so drivers from the old image may no longer load. The package does not
update the device trees in `/boot/dtbs` either. If you install it anyway, the GRUB menu stays on the newest kernel that has
the drivers.

## Reporting a vulnerability

- **Something in this repository or its images** (build scripts, settings, helpers, drivers, kernel patches): open a
  [GitHub issue](https://github.com/rigizer/galaxybook3go-ubuntu/issues). Issues are public, and there is currently no
  private reporting channel. If publishing the details would put users at risk, leave them out: name only the affected
  part and say that you have more to share.
- **An Ubuntu package or the upstream Linux kernel**: report it to that project. If a fix exists there but is missing
  from this project's kernel, open an issue here with the CVE or commit.

Never attach firmware files, keys, IMEI or other data of your device to an issue.

## `scripts/legacy/`

These scripts are kept as a record only. The images they build have insecure defaults: a fixed password, SSH password
login and `sudo` without a password in the live session. Do not use them to build an image for other people.
