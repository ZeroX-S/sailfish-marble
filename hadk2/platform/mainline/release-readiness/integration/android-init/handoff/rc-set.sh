#!/bin/sh
export COPYFILE_DISABLE=1
# Read only the init policy files the previous inventory identified. No /data.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
g=$(lxc-info -pH -n android)
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|init=$g"
bb=/usr/libexec/marble-official/busybox
"$bb" timeout -k 1 19 taskset -c 0 nice -n 19 lxc-attach -n android --clear-env -- /system/bin/sh -s <<'EOS'
set -eu
export PATH=/system/bin
cd /
[ "$(getprop ro.hardware)" = unknown ]
[ "$(getprop ro.zygote)" = zygote64_32 ]
[ "$(getprop ro.build.version.sdk)" = 32 ]
[ "$(getprop ro.vndk.version)" = 32 ]
if [ -e /init.unknown.rc ] || [ -e /vendor/etc/init/hw/init.unknown.rc ] ;then exit 33;fi
for k in ro.hardware ro.zygote ro.build.version.sdk ro.vndk.version ro.boot.init_rc;do echo "selector=$k|$(getprop "$k")";done
for f in system/system_ext/etc/init/init.vndk-32.rc system/system_ext/etc/init/init.vndk-nodef.rc;do
 if [ -e "$f" ];then echo "extra_import=$f";else echo "inactive_import=$f";fi
done
set -- init.environ.rc system/etc/init/hw/init.rc system/etc/init/hw/init.zygote64_32.rc system/etc/init/*.rc system_ext/etc/init/*.rc vendor/etc/init/*.rc
echo "count=$#"
[ "$#" = 216 ]
for f in "$@";do
 [ -f "$f" ] && [ ! -L "$f" ] || { echo "non_regular=$f";exit 34; }
done
sha256sum "$@"
echo raw_start
tar --exclude='._*' --exclude='.DS_Store' -cf - "$@" |base64
echo raw_end
EOS
echo "end=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -pH -n android)"
