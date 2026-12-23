#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
cat /etc/mce/90-marble.ini /etc/mce/20hybris-features.ini /etc/mce/91-marble-dt2w.ini
grep -E '^[^#;]' /etc/mce/20als-defaults.ini|head -25
for tool in socat ncat nc timeout setpriv busybox;do command -v "$tool" ||:;done
cat /etc/dsme/modules.conf|grep -E 'processwd|watchdog|state|thermal|mce'
systemctl show mce -p RestartUSec -p WatchdogUSec -p JobTimeoutAction -p SuccessAction -p TriggeredBy -p TimeoutStopUSec -p TimeoutStartUSec -p OnFailure -p PropagatesStopTo -p PropagatesReloadTo -p FailureAction -p RefuseManualStop -p RefuseManualStart -p Requires -p PartOf -p StartLimitAction -p JobTimeoutUSec -p SendSIGKILL
cat /usr/lib/systemd/system/mce.service |grep -Ev '^(#|$)' 
for f in /etc/systemd/system/mce.service.d/*.conf /usr/lib/systemd/system/mce.service.d/*.conf /run/systemd/system/mce.service.d/*.conf;do
 if [ -e "$f" ];then echo "$f";grep -v '^#' "$f";fi
done
stat -Lc '%u:%g:%a %n' /proc/pressure/memory
for u in dsme.service mce.service;do
 journalctl -b -u "$u" -o cat -n 200 --no-pager |grep -iE 'watchdog|reboot|fatal|mce.*terminat|core dump|restart|timeout|failed to load|can.t load'|tail -14|cut -c1-142
done
echo "panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|temp=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
