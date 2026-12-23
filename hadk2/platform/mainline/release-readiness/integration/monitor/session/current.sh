#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 077
boot=717ffe79-92d6-44ea-80ed-e52a7fd3abc7
[ "$(uname -r):$(id -u)" = 7.2.8:0 ]
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]
[ "$(findmnt -nro FSTYPE --mountpoint /run)" = tmpfs ]
[ "$(df -Pk /run|awk 'END{print $4}')" -gt 750000 ]
[ "$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)" -gt 2500000 ]
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
for q in /run/marble-temp-rpm.* /run/marble-power-cycle.* /run/marble-alscc.*;do [ ! -e "$q" ] && [ ! -L "$q" ];done
bb=/usr/libexec/marble-official/busybox
state(){
 echo "boot=$(cat /proc/sys/kernel/random/boot_id)|dsme=$(pidof dsme-server)|mce=$(pidof mce)|pulse=$(pidof pulseaudio)|ui=$(pidof lipstick)"
 sha256sum /usr/lib64/dsme/marble-thermal.so /etc/dsme/modules.conf
 rpm -q adaptation-marble-native-aw88263s adaptation-marble-dsme-temperature
}
pre=$(state)
echo "$pre"
w=$(mktemp -d /run/marble-temp-rpm.XXXXXXXX)
case "$w" in /run/marble-temp-rpm.????????) ;;*)exit 5;;esac
end(){
 rc=$?
 trap - EXIT
 cd /
 [ ! -e "$w/root/usr" ] ||exit 78
 rm -rf -- "$w"
 [ ! -e "$w" ] && [ "$pre" = "$(state)" ] ||exit 79
 echo "cleanup=$rc|live=unchanged"
 exit "$rc"
}
trap end EXIT
cd "$w"
"$bb" timeout -k 1 10 tar -xf -
echo 'PIN  receipt' |sha256sum -c -
sha256sum -c receipt
for f in base.rpm phone.rpm hadk2.rpm;do
 rpm -K --nosignature "$f"
 rpm -qp --qf 'input=%{NEVRA}|%{SHA1HEADER}\n' "$f"
 [ -z "$(rpm -qp --triggers "$f")" ] && [ -z "$(rpm -qp --filetriggers "$f")" ] ||exit 16
 [ "$(rpm -qp --qf '%{POSTIN}|%{PREUN}|%{POSTUN}|%{POSTTRANS}' "$f")" = '(none)|(none)|(none)|(none)' ]
 rpm -qp --qf '%{PREIN}\n' "$f" > "$f.pre"
 sh -n "$f.pre"
 if grep -Eq 'systemctl|reboot|exec |initctl|chroot|kill|systemd-run' "$f.pre";then exit 20;fi
done
echo '7d606af851b3f3969070302aa5dcfdbd2cd56c15d10e9f96c11620220acb0430  phone.rpm.pre'|sha256sum -c -
cmp phone.rpm.pre hadk2.rpm.pre
qf='%{NEVRA}|%{SHA1HEADER}\n'
rpm -qa --qf "$qf"|sort > initial
[ "$(wc -l < initial)" = 795 ]
"$bb" timeout -k 2 58 unshare --mount --propagation private --net --ipc --uts --pid --fork --kill-child /bin/sh ./current-root.sh
rpm -qa --qf "$qf"|sort|cmp - initial
[ "$pre" = "$(state)" ]
echo 'original=unchanged|headers=795|root=temporary|activated=0'
