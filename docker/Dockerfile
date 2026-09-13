# Build environment for the Galaxy Book3 Go port: Ubuntu 24.04 x86_64 with the aarch64 cross toolchain
# (gcc 13.3), kernel build deps, rootfs/image tools and qemu-user for chroots into the arm64 trees.
# The original project ran in an equivalent hand-made container; this file is the reproducible version.
# grub-efi-arm64-bin is an arm64 package, so arm64 is added as a foreign architecture (ports mirror).
FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive
RUN dpkg --add-architecture arm64 \
 && sed -i 's/^Components: \(.*\)$/Components: \1\nArchitectures: amd64/' /etc/apt/sources.list.d/ubuntu.sources \
 && printf 'Types: deb\nURIs: http://ports.ubuntu.com/ubuntu-ports\nSuites: noble noble-updates noble-security\nComponents: main universe\nArchitectures: arm64\nSigned-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg\n' > /etc/apt/sources.list.d/ports.sources \
 && apt-get update && apt-get install -y --no-install-recommends \
      build-essential bc bison flex kmod cpio rsync git curl ca-certificates xz-utils zstd file \
      gcc-aarch64-linux-gnu g++-aarch64-linux-gnu libssl-dev libelf-dev libdw-dev dwarves openssl \
      device-tree-compiler python3 python3-yaml dpkg-dev equivs fakeroot \
      debootstrap qemu-user-static binfmt-support squashfs-tools xorriso mtools dosfstools \
      e2fsprogs parted gdisk grub-common grub-efi-arm64-bin:arm64 icecc \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /root
CMD ["sleep", "infinity"]
