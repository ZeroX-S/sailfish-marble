#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
for p in systemd-analyze systemd-delta systemd-notify systemctl unshare chroot awk tail sha256sum findmnt stat readlink cmp;do
 if v=$(command -v "$p");then echo "tool=$p|path=$v";else echo "absent=$p";fi
done
for unit in /usr/lib/systemd/system/droid-hal-init.service /usr/lib/systemd/system/droid-hal-init.service.d/*.conf /etc/systemd/system/droid-hal-init.service.d/*.conf;do
 [ -f "$unit" ] && [ ! -L "$unit" ] || exit 44
 sha256sum "$unit"
 rpm -qf "$unit"
done
systemctl show droid-hal-init -p Type -p MainPID -p NRestarts -p ActiveState -p FragmentPath -p DropInPaths -p ExecStart -p ExecStop -p ExecStartPre -p ExecStopPost -p TimeoutStartUSec
rpm -q systemd systemd-libs
if command -v systemd-analyze >/dev/null;then systemd-analyze --help|grep -E 'verify|root=|generators|recursive|man=|security' ||:;fi
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
