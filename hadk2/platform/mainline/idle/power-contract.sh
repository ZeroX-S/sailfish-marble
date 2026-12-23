#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
for unit in sensorfwd.service mce.service;do
 echo "target=$unit"
 systemctl show "$unit" -p After -p Before -p WantedBy -p PartOf -p ConsistsOf -p RefuseManualStop -p Conflicts -p ConflictedBy -p Restart -p OnFailure -p BindsTo -p BoundBy -p RequiredBy -p WatchdogUSec -p RestartUSec -p FailureAction -p StartLimitAction -p SuccessAction -p CanStop
 systemctl cat "$unit"|grep -E '^(Type=|Requires=|BindsTo=|Restart|[A-Za-z]+Action=|OnFailure|Exec|BindReadOnlyPaths|Watchdog|After=|Before=|\[|# /)'
done
grep -REni '(^| )(mce|sensorfwd)([.]service)?( |$)|critical=.*mce' /etc/dsme /etc/systemd/system/ 2>/dev/null|head -18|cut -c1-173
echo "failed=$(systemctl --failed --no-legend|wc -l)|screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
