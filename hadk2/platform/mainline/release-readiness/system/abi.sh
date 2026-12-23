#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
echo boot=$(cat /proc/sys/kernel/random/boot_id)
for f in /proc/$(pidof mce)/exe /usr/libexec/marble-official/mce/mce /usr/sbin/mce /usr/sbin/dsme-server /usr/lib64/dsme/thermalsensor_generic.so /usr/lib64/dsme/thermalmanager.so /usr/lib64/mce/modules/mempressure.so;do
 echo file="$f";sha256sum "$f"
 ldd "$f" |awk '{print $1}'|sort|xargs
done
rpm -qf /usr/libexec/marble-official/mce/mce
rpm -q libdsme glib2 dbus
echo checks
ls -ld /run/user/100000 /var/lib/environment/dsme /etc/dsme /usr/share/dbus-1/ 2>/dev/null || :
for f in /var/lib/environment/dsme/*.conf;do if [ -f "$f" ];then grep -E '^(DSME_MODULES_PRE|DSME_MODULES_POST)=' "$f" ||:;fi;done
journalctl -b --no-pager -o short-monotonic |grep -Ei 'qcom-battmgr|thermal.*(config|zone|sensor)|register.*(power.supply|battery)|marble.*battery.*(created|ready)|battery.*(qcom|ready|detected)|battmgr|Started DSME'|head -40|cut -c1-184
ls /usr/lib64/dsme
for f in /sys/bus/platform/devices/pmic_glink.power-supply*;do [ -e "$f" ] || continue;echo "$f: $(readlink -f "$f/driver")";done
cat /proc/sys/kernel/osrelease
command -v setpriv || :
echo droid
for s in mce dsme-server;do
 echo command=$s
 grep -E '^(CapEff|NoNewPrivs|Uid|Gid)' /proc/$(pidof "$s")/status
done
