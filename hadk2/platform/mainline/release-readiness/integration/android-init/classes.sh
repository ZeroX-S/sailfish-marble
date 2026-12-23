#!/bin/sh
# Inventory only the class membership and exact activation flags.
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
for f in /usr/libexec/marble-official/start-android /usr/share/marble-halium/android.conf /etc/marble-halium/codec2-software/android.conf /run/marble-halium/android.conf /run/marble-halium/root/system/bin/on-post-data.sh /run/marble-halium/root/vendor/etc/init/android.hardware.boot@1.2-service.rc;do sha256sum "$f";done
for f in /usr/share/marble-halium/android.conf /run/marble-halium/android.conf;do echo "config=$f";stat -c '%u:%g:%a:%h:%i' "$f"; done
for u in droid-hal-init.service;do systemctl show "$u" -p ExecStartPre |tr '}' '\n'|sed -n 's/.*path=\([^ ]*\) .*/pre=\1/p';done
for f in /etc/marble-halium/codec2-software/android.conf /run/marble-halium/android.conf;do
 echo "declarations=$f";awk '/(^lxc.include|lxc.mount.entry.*(init\/|on-post|boot|android.conf|kmsg|block\/)|^lxc.cgroup2?.devices.allow = b)/{print}' "$f"
done
/usr/libexec/marble-official/busybox timeout -k 1 8 taskset -c 0 nice -n 19 lxc-attach -n android --clear-env -- /system/bin/sh -s <<'EOS'
set -eu
export PATH=/system/bin
getprop |sed -n 's/^\[init\.svc\.\([^]]*\)\]: \[\([^]]*\)\]/svc=\1|\2/p'|sort
awk '
function save(){if(s!=""){print "class="s"|"bin"|"cls"|"dis"|"once"|"over"|"flag"|"src}}
$1~/^#/ || NF==0 { next }
FNR==1 || $1=="service" || $1=="on" || $1=="import" {save();s=""}
$1=="service" {s=$2;bin=$3;cls="default";dis=0;once=0;over=0;src=FILENAME;flag=0;next}
$1=="override" {over=1}
$1=="class" {cls=$2}
$1=="critical" || $1=="reboot_on_failure" {flag=1}
$1=="disabled" {dis=1}
$1=="oneshot" {once=1}
END{save()}' /system/etc/init/*.rc /vendor/etc/init/*.rc
for f in /vendor/etc/init/*ipa*rc;do [ -f "$f" ] || continue;sha256sum "$f";head -23 "$f";done
for f in /dev/ipa /dev/ipa_nat /dev/ipaIpv6CT /dev/ipacm /dev/ipa_dev /dev/kmsg /data/phh/empty_dir;do
 [ -e "$f" ] && echo "present=$f" ||echo "absent=$f"
done
echo "post_script=$(getprop init.svc_debug_pid.vendor.boot-hal-1-2)"
EOS
echo "end=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
