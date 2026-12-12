#!/bin/bash
# r126 (= r125_secupd.sh = r123_secupd.sh, the r124 way): apply ONLY -security upgrades of installed packages found by apt-get -s upgrade; none -> no-op.
# --only-upgrade of the already-installed packages; no full upgrade. PLAN_ONLY=1 just records the plan.
set -euo pipefail
LIVE=${LIVE:-/root/rootfs26}; INST=${INST:-/root/install-rootfs26}; EV=/root/port/evidence/r126; mkdir -p $EV
CHPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
die() { echo "FAIL r126_secupd: $*"; exit 1; }
for R in $LIVE $INST; do
  n=$(basename $R)
  cleanup() { [ -e $R/etc/resolv.conf.r126bak ] || [ -L $R/etc/resolv.conf.r126bak ] && { rm -f $R/etc/resolv.conf; mv $R/etc/resolv.conf.r126bak $R/etc/resolv.conf; }; umount $R/dev/pts $R/dev $R/sys $R/proc 2>/dev/null || true; }
  trap cleanup EXIT
  mountpoint -q $R/proc || mount -t proc proc $R/proc; mountpoint -q $R/sys || mount -t sysfs sysfs $R/sys
  mountpoint -q $R/dev || mount --bind /dev $R/dev; mountpoint -q $R/dev/pts || mount --bind /dev/pts $R/dev/pts
  mv $R/etc/resolv.conf $R/etc/resolv.conf.r126bak; cp /etc/resolv.conf $R/etc/resolv.conf
  CH() { chroot $R env PATH=$CHPATH LC_ALL=C DEBIAN_FRONTEND=noninteractive "$@"; }
  CH apt-get update > $EV/secupd-apt-update-$n.log 2>&1 || { tail $EV/secupd-apt-update-$n.log; die "apt update $n"; }
  CH apt-get -s -o APT::Get::Always-Include-Phased-Updates=true upgrade > $EV/secupd-sim-$n.txt 2>&1 || true
  grep '^Inst ' $EV/secupd-sim-$n.txt > $EV/secupd-plan-$n.txt || true
  echo "== $n plan:"; cat $EV/secupd-plan-$n.txt; sed -n '/kept back:/,/^[0-9]/p' $EV/secupd-sim-$n.txt
  grep -- '-security' $EV/secupd-plan-$n.txt | awk '{print $2}' > $EV/secupd-sec-$n.txt || true
  grep -v -- '-security' $EV/secupd-plan-$n.txt > $EV/secupd-nonsec-$n.txt || true
  [ -s $EV/secupd-nonsec-$n.txt ] && { echo "INFO $n non-security upgradable (NOT applied):"; cat $EV/secupd-nonsec-$n.txt; }
  P=$(tr '\n' ' ' < $EV/secupd-sec-$n.txt)
  if [ -z "${PLAN_ONLY:-}" ] && [ -n "$P" ]; then
    dpkg-query --admindir=$R/var/lib/dpkg -W $P > $EV/secupd-before-$n.txt
    CH apt-get install -y --only-upgrade -o Dpkg::Options::=--force-confold $P > $EV/secupd-install-$n.log 2>&1 || { tail $EV/secupd-install-$n.log; die "install $n"; }
    CH apt-get clean
    dpkg-query --admindir=$R/var/lib/dpkg -W $P | tee $EV/secupd-after-$n.txt
    a=$(CH dpkg --audit); [ -z "$a" ] || die "$n dpkg --audit: $a"
  fi
  for x in $R/run/reboot-required*; do [ -e $x ] && mv -f $x /root/r126/; done
  cleanup; trap - EXIT
  [ -L $R/etc/resolv.conf ] || die "$n resolv.conf symlink not restored"
done
echo R126_SECUPD_OK
