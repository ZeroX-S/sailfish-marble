#!/bin/sh
# Read only the effective launchers, role ownership and target metadata.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
g=$(lxc-info -pH -n android)
[ "$g" = 1445 ] && [ "$(cat "/proc/$g/comm")" = init ] ||exit 2
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|init=$g"
for unit in droid-hal-init marble-official-gnss marble-halium-modem marble-halium-sensor-hal marble-halium-camera marble-halium-audio-prepare marble-halium-hwc2-session marble-halium-battery;do
 echo "owner=$unit|$(systemctl show "$unit" -p MainPID -p ActiveState -p NRestarts|tr '\n' '|')"
done
for k in /usr/libexec/marble-official/start-android /run/marble-halium/android.conf /usr/share/marble-halium/android.conf /etc/marble-halium/codec2-software/android.conf;do sha256sum "$k";done
for file in /proc/"$g"/mountinfo;do
 awk '$5~/^\/(vendor|system|system_ext)\/etc\/init\// {print "bind_target=" $5}' "$file"
done
for k in vendor/etc/init/vndservicemanager.rc vendor/etc/init/vendor.sensors.sscrpcd.rc;do
 for root in /proc/"$g"/root /run/marble-halium/root;do
  [ -r "$root/$k" ] && sha256sum "$root/$k" ||:
 done
done
/usr/libexec/marble-official/busybox timeout -k 1 10 taskset -c 0 nice -n 19 lxc-attach -n android --clear-env -- /system/bin/sh -s <<'EOS'
set -eu
export PATH=/system/bin
cd /
getprop |sed -n 's/^\[init\.svc\.\([^]]*\)\]: \[\([^]]*\)\]/svc=\1|\2/p'|sort
for p in /system/bin/app_process32 /system/bin/app_process64 /vendor/bin/install-recovery.sh /vendor/bin/poweroffm64 /dev/kmsg /dev/ipa /dev/block/by-name /dev/block/by-name/misc;do
 if [ -e "$p" ];then echo "present=$p";else echo "missing=$p";fi
done
set -- init.environ.rc system/etc/init/hw/init.rc system/etc/init/hw/init.zygote64_32.rc system/etc/init/*.rc system_ext/etc/init/*.rc vendor/etc/init/*.rc system/bin/on-post-data.sh
stat -c 'mode=%n|%u:%g:%a:%s' "$@"
echo "init_symbols"
for n in 1 2;do
 echo "status=$n|health=$(getprop init.svc.health-hal-2-1)|boot=$(getprop init.svc.vendor.boot-hal-1-2)|ipa=$(getprop init.svc.vendor.ipacm)"
 [ "$n" = 2 ] ||sleep 1
done
EOS
echo "end=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -pH -n android)"
