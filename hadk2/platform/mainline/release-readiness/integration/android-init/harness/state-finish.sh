#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
stat -f -c 'fs=%t|name=%T' /sys/fs/cgroup
findmnt -nro FSTYPE --target /sys/fs/cgroup
for f in /run/marble-unit-proof.*;do
 [ -d "$f" ] && [ ! -L "$f" ] ||continue
 echo "trace=$f|owner=$(stat -c '%u:%g:%a' "$f")|files=$(find "$f" -mindepth 1|wc -l)"
done
awk 'index($5,"/run/marble-unit-proof.")==1{n++}END{print "mounts="n+0}' /proc/self/mountinfo
unshare --help |grep -i cgroup
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
for name in auditd.service display-manager.service droid-late-start.service factory-test.target marble-hal-binder.service marble-halium-debug-ssh.service marble-sscrpcd.service nemo-devicelock.service plymouth-start.service syslog.service syslog.target systemd-networkd.service systemd-sysusers.service;do
    echo "requirement=$name"
    systemctl show --no-pager "$name" -p LoadState -p ActiveState -p FragmentPath -p UnitFileState ||:
done
echo 'target=droid-hal-init.service'
systemctl show droid-hal-init.service -p LoadState -p ActiveState -p Wants -p Requires -p After -p Before -p MainPID -p NRestarts
for entry in /usr/libexec/marble-policy-launch /run/marble-halium/hardware-policy /usr/share/marble-init-policy;do [ ! -e "$entry" ] && [ ! -L "$entry" ] || exit 52;done
echo 'active_policy=absent'
echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|failed=$(systemctl --failed --no-legend|wc -l)"
echo "temp_groups=$(find /sys/fs/cgroup/ -type d -name 'marble-unit-proof.*' 2>/dev/null|wc -l)"
echo "boot_final=$(cat /proc/sys/kernel/random/boot_id)|lxc=$(lxc-info -n android -pH)"
