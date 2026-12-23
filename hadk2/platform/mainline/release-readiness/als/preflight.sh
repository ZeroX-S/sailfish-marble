#!/bin/sh
set -eu
echo boot=$(cat /proc/sys/kernel/random/boot_id)
rpm -qa --qf '[%{=NAME}|%{TRANSFILETRIGGERNAME}\n]'|grep -E '(/lib/systemd|/usr/lib64$|/usr/lib$|/usr/lib64/|systemd/system)' |sort -u|head -24 || :
rpm -qa --qf '[%{=NAME}|%{FILETRIGGERNAME}\n]'|grep -E '(/lib/systemd|/usr/lib64$|/usr/lib$|/usr/lib64/|systemd/system)' |sort -u|head -24||:
rpm -q --filetriggers systemd|grep -A14 -E '/usr/lib/systemd/system|daemon-reload'|head -31||:
systemctl show sensorfwd.service -p NeedDaemonReload -p NRestarts -p MainPID
systemctl --failed --no-legend --no-pager |wc -l
for n in marble-halium-sensor-hal.service sensorfwd.service;do systemctl is-active --quiet "$n";done
