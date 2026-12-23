#!/bin/sh
# Read-only. Counts only. No changes to kernel log cursors, services, settings or input.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
boot=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$boot|uptime=$(cut -d' ' -f1 /proc/uptime)|kernel=$(uname -r)"
echo "pstore_count=$(find /sys/fs/pstore -type f |wc -l)|saved=$(find /var/lib/systemd/pstore -type f 2>/dev/null|wc -l)"
bb=/usr/libexec/marble-official/busybox
"$bb" timeout -k 1 4 journalctl --list-boots --no-pager 2>/dev/null |awk '{print "retained_boot="$1"|id="$2}' |tail -4
"$bb" timeout -k 1 5 journalctl -b -1 --no-pager -o cat -n 700 2>/dev/null|awk '/(Restarting system|Rebooting\.|Shutting down\.|Reached target (System Reboot|Reboot)|System is rebooting)/{end++}/(kernel panic|Kernel panic|Oops:|watchdog.*bark|watchdog.*lockup)/{bad++}END{print "previous_lines="NR"|shutdown_markers="end+0"|fatal_markers="bad+0}'
"$bb" timeout -k 1 5 journalctl -b -k --no-pager -o short-monotonic |awk '/BUG: |Oops:|panic|Call trace:|WARNING: CPU:|Kernel panic|Unable to handle kernel |[Ww]atchdog.*(bark|timeout|stuck)|Internal error:/{print "kernel_signal="substr($0,1,145)}'|head -10
echo "rpm_count=$(rpm -qa|wc -l)|header_digest=$(rpm -qa --qf '%{NEVRA}|%{SHA1HEADER}\n'|sort|sha256sum|cut -c1-64)"
echo "modules=$(wc -l </proc/modules)|set=$(awk '{print $1}' /proc/modules|sort|sha256sum|cut -c1-64)|taint=$(cat /proc/sys/kernel/tainted)"
echo "panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|carrier=$(cat /sys/class/net/wlan0/carrier)|failed=$(systemctl --failed --no-legend|wc -l)"
for n in lipstick mce maliit-server pulseaudio dsme-server sensorfwd connmand ofonod usb_moded;do
 p=$(pidof "$n" ||:)
 case "$p" in ''|*[!0-9]*)echo "missing=$n";continue;;esac
 echo "pid=$n|value=$p|start=$(awk '{print $22}' /proc/"$p"/stat)|exe=$(readlink /proc/"$p"/exe)"
done
rpm -qa |grep -E '^(adaptation-marble-(native-aw88263s|mce-|pinyin|native-camera|dsme-|service-watch|ims-events|usb-modes|sensorfw)|qt5-qtsensors-plugin-sensorfw|libhybris-[0-9])'|sort
for n in / /home; do findmnt -nr -o TARGET,SOURCE,FSTYPE --mountpoint "$n";done
for f in /run/mbl-keys.* /run/marble-alscc.*; do [ ! -e "$f" ] && [ ! -L "$f" ] ||exit 29;done
echo "temporary=0|end=$(cat /proc/sys/kernel/random/boot_id)"
