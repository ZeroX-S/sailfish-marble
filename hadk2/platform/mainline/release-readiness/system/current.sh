#!/bin/sh
# Final state without activation, display changes or inputs.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
boot=$(cat /proc/sys/kernel/random/boot_id)
echo boot="$boot"
echo date_utc="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
for svc in mce dsme sensorfwd marble-halium-camera marble-halium-sensor-hal marble-halium-hwc2-session marble-halium-audio-prepare droid-hal-init sshd.socket;do
 systemctl is-active --quiet "$svc"
 printf 'service=%s|' "$svc"
 systemctl show "$svc" -p NRestarts -p MainPID -p ActiveState |tr '\n' '|';echo
done
for p in lipstick pulseaudio jolla-camera maliit-server;do echo "$p=$(pidof "$p"||echo inactive)";done
for f in /sys/fs/ext4/*/errors_count /sys/module/qcom_iris/refcnt /sys/module/qcom_iris/parameters/hfi_dump /sys/bus/platform/devices/aa00000.video-codec/power/runtime_status /sys/class/backlight/ae94000.dsi.0/bl_power /sys/class/net/wlan0/operstate /sys/power/suspend_stats/success /sys/power/suspend_stats/fail;do echo "$f=$(cat "$f")";done
for f in /proc/asound/card0/pcm*/sub*/status;do echo "$f=$(head -1 "$f")";done
echo "system_failed=$(systemctl --failed --no-legend --no-pager|wc -l)"
/usr/libexec/marble-official/ab/marble-ab-mark-successful --check
echo "remaining_staging_dirs=$(find /run -maxdepth 1 -type d|grep -Ec '/marble-(gst-video|iris-headers|iris|als-rpm|lux|als-compare|rc1|inventory|iris-r2|audit-bundle|kernel-rpm|hybris-link|hybris-buffer|wave11e-probe)[.]' || :)"
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]
