#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
echo boot=$(cat /proc/sys/kernel/random/boot_id)
for t in gst-inspect-1.0 gst-launch-1.0 gst-discoverer-1.0 ffmpeg v4l2-ctl;do command -v "$t"||:;done
rpm -qa |grep -E '(^gst|^droidmedia|^ffmpeg|^libavcodec|^libv4l)'|sort
ls /usr/lib64/gstreamer-1.0/ |grep -Ei 'v4l|droid|264|parse|codec|media|videoscale|videoconvert|libav|mp4|matroska|testsrc|app|raw'|sort
for f in /proc/$(systemctl show -p MainPID --value marble-halium-camera.service)/root/dev/video3[23]; do [ -e "$f" ] && ls -l "$f"||:;done
for f in /proc/[0-9]*/comm;do
 s=$(cat "$f" 2>/dev/null||:)
 case "$s" in media.codec*|android.hardwar*|media.swcodec) echo "name=$s";;esac
done
journalctl -b -k --no-pager -o cat|awk '/qcom-iris/ {if (/session info received/) {cnt[$0 ~ /0x6000001/ ? "unsupported" : "other"]++;next};print substr($0,1,162)}END {for(k in cnt)print "iris_info="k,cnt[k]}'
for f in /sys/fs/ext4/*/errors_count /sys/module/qcom_iris/refcnt /sys/bus/platform/devices/aa00000.video-codec/power/runtime_status;do echo "$f=$(cat "$f")";done
grep ' iris$' /proc/interrupts
