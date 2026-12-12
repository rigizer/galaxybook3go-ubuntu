Galaxy Book3 Go - Ubuntu 26.04 arm64 (firmware-free image)

EFI/BOOT/BOOTAA64.EFI is a standalone GRUB. It finds the root partition by its UUID and
loads /boot/grub/grub.cfg from it (written by /usr/local/sbin/book3go-write-grubcfg).
The device trees are in /boot/dtbs on the root partition.

No vendor firmware is included. After the first boot run:
    sudo /usr/local/sbin/book3go-install-firmware --help
See FIRMWARE.md in the project repository.
