#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
echo boot=$(cat /proc/sys/kernel/random/boot_id)
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
rpm -V --noscripts adaptation-marble-iris-firmware-path adaptation-marble-native-aw88263s
echo '62660bdf0112255b9f180c9d8479205444206a2899fdb2a1b21b8772e5707365  /lib/firmware/qcom/vpu/vpu20_4v.mbn'|sha256sum -c -
[ "$(cat /sys/module/snd_soc_aw88261/version)" = r56.aw88263s5-uls ]
id -Gn defaultuser|tr ' ' '\n' |grep -x video || :
for f in /sys/bus/platform/devices/aa00000.video-codec/power/runtime_status /sys/module/qcom_iris/refcnt /sys/class/video4linux/video[01]/name /sys/class/video4linux/video[01]/dev /sys/bus/i2c/devices/4-000c/power/runtime_status /sys/bus/i2c/devices/4-0010/power/runtime_status /sys/class/backlight/ae94000.dsi.0/bl_power /sys/class/power_supply/qcom-battmgr-bat/temp;do [ ! -e "$f" ] || echo "$f=$(cat "$f")";done
for f in /sys/class/video4linux/video[01];do
 [ "$(readlink -f "$f/device")" = "$(readlink -f /sys/bus/platform/devices/aa00000.video-codec)" ]
 [ -c "/dev/${f##*/}" ]
 stat -Lc '%t:%T %a %U:%G' "/dev/${f##*/}"
done
[ "$(cat /sys/class/video4linux/video0/name)" = qcom-iris-decoder ]
[ "$(cat /sys/class/video4linux/video1/name)" = qcom-iris-encoder ]
[ "$(cat /sys/module/qcom_iris/refcnt)" = 0 ]
[ -d /sys/module/videocc_sm8450 ]
for n in 4-000c 4-0010; do [ "$(cat /sys/bus/i2c/devices/$n/power/runtime_status)" = suspended ];done
for sim in /ril_0 /ril_1; do [ "$(busctl --timeout=3 call org.ofono "$sim" org.ofono.VoiceCallManager GetCalls)" = 'a(oa{sv}) 0' ]; done
[ "$(cat /sys/fs/ext4/dm-0/errors_count)" = 0 ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 380 ]
for s in mce dsme sensorfwd marble-halium-hwc2-session marble-halium-camera marble-halium-audio-prepare sshd.socket;do systemctl is-active --quiet "$s";done
for f in /dev/video0 /dev/video1;do
 if fuser "$f" 2>/dev/null;then echo 'codec_busy=1';exit 1;fi
done
grep -E '^ *(.*iris|.*video-codec)' /proc/interrupts |head -3||:
echo "idle=pass"
