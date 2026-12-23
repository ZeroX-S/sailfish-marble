#!/bin/bash
# The ext4 image contains QEMU-only units, never use it for a physical device.
set -euo pipefail
umask 077
case "$PWD" in
 /var/tmp/marble-kabi.*/integration) lab=lab6;ref=lab5;;
 /var/tmp/marble-kabi.*/integration/revision2) lab=lab8;ref=lab7;;
 *)exit 1;;
esac
[[ -d "$lab" && ! -L "$lab" ]]
cmp "reports/$lab-install/installed.tsv" "reports/$ref-upgrade/installed.tsv"
d=$(mktemp -d "$PWD/virt-root.XXXXXXXX")
trap 'sudo -n rm -rf -- "$d"' EXIT
src=$d/source
sudo -n mkdir -m700 "$src"
sudo -n cp -a --reflink=auto $lab/. "$src/"
sudo -n chmod 755 "$src"
[ -z "$(sudo -n find "$src" -type b -o -type c -o -type s |head -1)" ]
sudo -n install -Dm755 boot-assert.sh "$src/marble-lab/test"
sudo -n install -m600 "reports/$lab-install/installed.tsv" "$src/marble-lab/"
if [ "$lab" = lab8 ];then sudo -n install -Dm755 psi-assert.sh "$src/marble-lab/psi-assert";fi
sudo -n tee "$src/etc/systemd/system/marble-lab.target" >/dev/null <<'TARGET'
[Unit]
Description=Offline Marble QEMU boot verification
DefaultDependencies=no
Requires=marble-lab.service
After=marble-lab.service
TARGET
sudo -n tee "$src/etc/systemd/system/marble-lab.service" >/dev/null <<'UNIT'
[Unit]
Description=Check the private root and stop
DefaultDependencies=no
ConditionKernelCommandLine=marble_offline=1
[Service]
Type=oneshot
ExecStart=/bin/sh /marble-lab/test
StandardOutput=journal+console
StandardError=journal+console
RemainAfterExit=yes
UNIT
# A serial console works even without starting journald or hardware units.
sudo -n sed -i 's/journal+console/tty/g' "$src/etc/systemd/system/marble-lab.service"
sudo -n grep -Fxq VERSION_ID=5.3.0.26 "$src/etc/sailfish-release"
sudo -n find "$src" -path '*/etc/ssh/ssh_host_*' -print |wc -l|grep -x 0
[ ! -e ${lab}-qemu.ext4 ]
truncate -s 2304M "$d/scratch.ext4"
sudo -n mkfs.ext4 -q -F -d "$src" -L sfos-test -m 0 "$d/scratch.ext4"
sudo -n e2fsck -fn "$d/scratch.ext4"
sudo -n chown "$(id -u):$(id -g)" "$d/scratch.ext4"
mv "$d/scratch.ext4" ${lab}-qemu.ext4
sha256sum ${lab}-qemu.ext4
