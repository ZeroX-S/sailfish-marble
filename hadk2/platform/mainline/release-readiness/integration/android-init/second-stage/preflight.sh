#!/bin/busybox sh
set -eu
export PATH=/bin LC_ALL=C
umask 077
cd /
[ "$$" = 1 ] && [ "$(id -u):$(id -g)" = 0:0 ]
for map in uid_map gid_map;do
 [ "$(awk '{print $1":"$2":"$3}' /proc/1/"$map")" = 0:500000:65536 ] ||exit 35
done
grep -Eq '^NoNewPrivs:[[:space:]]+1$' /proc/1/status
cap=$(awk '/^CapBnd:/{print $2}' /proc/1/status)
[ $((0x$cap & 0x0a4b1000)) = 0 ] ||exit 36
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
echo "private_pid=$$|uid_map=0:500000:65536|gid_map=0:500000:65536|nnp=1|cap=$cap|network=lo"
for ns in user pid net mnt ipc uts;do echo "namespace=$ns|$(readlink /proc/1/ns/$ns)";done
[ "$(awk '$5=="/"{print $4}' /proc/1/mountinfo)" = /stage2 ] ||exit 39
[ "$(readlink /proc/1/root)" = / ] && [ "$(readlink /proc/1/exe)" = /bin/busybox ] ||exit 39
if awk '$5 ~ /^\/(android|run|[.]prior|usr)(\/|$)/ {n++}END{exit n?0:1}' /proc/1/mountinfo;then exit 39;fi
echo "root=stage2|prior=detached|exe=/bin/busybox"
/bin/busybox unshare -m /bin/busybox nsenter -t 1 -m /bin/busybox sh -ec 'test ! -e /android; test ! -e /.prior; test ! -e /run; test -f /input.sha256; sha256sum -s -c /input.sha256; echo mount_reentry=verified'
for k in /usr /.prior /android /dev/input /dev/snd /dev/block /dev/disk /dev/rtc0 /dev/dri /dev/console /dev/socket/property_service \
 /dev/binder-control /dev/tty /dev/video0 /home /run /sys/power /sys/class/block /sys/class/udc /system/bin/bootctl \
 /vendor/bin/ipacm /vendor/bin/hw/android.hardware.boot@1.2-service /system/bin/ueventd /bin/dispatch /sys/firmware;do
 [ ! -e "$k" ] && [ ! -L "$k" ] ||{ echo "forbidden=$k|symlink=$(readlink "$k" ||:)"; exit 37; }
done
[ ! -e /proc/device-tree ] && [ "$(readlink /proc/device-tree)" = /sys/firmware/devicetree/base ] ||exit 37
[ -f /dev/kmsg ] && [ ! -L /dev/kmsg ] && [ -z "$(find /dev -type b -o -type s)" ]
[ -z "$(ls -A /dev/__properties__)" ] && [ -z "$(ls -A /dev/socket)" ]
for key in kernel/kptr_restrict vm/mmap_rnd_bits vm/mmap_rnd_compat_bits;do
 [ "$(stat -Lc %d:%i "/proc/sys/$key")" = "$(stat -Lc %d:%i "/local-kernel/$key")" ]
 [ "$(stat -Lc %d "/proc/sys/$key")" = "$(stat -Lc %d /dev/kmsg)" ]
done
awk '$5=="/proc" && $6~/^ro,/{p++} $5~/^\/(system|vendor|odm|apex\/|sys\/class\/power_supply)/ {if($6!~/^ro,/||$6!~/,nodev/||$6!~/,nosuid/) bad=1;n++}END{print "read_only="n"|private_proc="p;exit bad||p!=1||n<14}' /proc/1/mountinfo
sha256sum -s -c input.sha256
echo 'boundary=private|real_sysctl=0|real_control=0|block=0|audio=0|init=original|dispatch=absent'
mode=$(cat /mode)
if [ "$mode" = preflight ];then echo ok > /evidence/done;exit 0;fi
case "$mode" in events|health|missing|stock|named);;*)exit 38;;esac
export PATH=/system/bin:/vendor/bin:/bin ANDROID_ROOT=/system ANDROID_DATA=/data ANDROID_ART_ROOT=/apex/com.android.art
export ANDROID_I18N_ROOT=/apex/com.android.i18n ANDROID_TZDATA_ROOT=/apex/com.android.tzdata LANG=C
/bin/busybox sh /observe.sh >/evidence/report 2>/evidence/issue &
echo "handoff=second_stage|pid=$$|monitor=$!"
umask 000
exec /system/bin/init second_stage
