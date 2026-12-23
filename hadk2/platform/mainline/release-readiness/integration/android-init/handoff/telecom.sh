#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|lxc=$(lxc-info -n android -pH)"
for n in dpmQmiMgr qmipriod vendor.dpmd ims_rtp_daemon qcrilNrd netmgrd;do
 ids=$(pidof "$n" ||:)
 set -- $ids
 echo "process=$n|count=$#"
 for p in "$@";do
  f=$(readlink "/proc/$p/exe")
  echo "binary=$f|uid=$(awk '/^Uid:/{print $2}' /proc/"$p"/status)|start=$(awk '{print $22}' /proc/"$p"/stat)"
 done
done
/usr/libexec/marble-official/busybox timeout -k 1 10 taskset -c 0 nice -n 19 lxc-attach -n android --clear-env -- /system/bin/sh -s <<'EOS'
set -eu
export PATH=/system/bin
for key in dpmQmiMgr vendor.qmipriod vendor.dpmd vendor.ims_rtp_daemon vendor.qcrild vendor.qcrild2 vendor.netmgrd drm traced traced_probes logd-auditctl;do
 echo "init_owner=$key|$(getprop init.svc.$key)"
done
for name in /system/vendor/bin/dpmQmiMgr /system/vendor/bin/qmipriod /vendor/bin/vendor.dpmd /vendor/bin/ims_rtp_daemon /vendor/bin/hw/qcrilNrd /system/bin/drmserver /system/bin/traced /system/bin/traced_probes /system/bin/auditctl;do
 if [ -x "$name" ];then echo "executable=$name";else echo "unavailable=$name";fi
done
for key in persist.vendor.dpm.vndr.halservice.enable persist.vendor.dpm.vndr.feature persist.vendor.data.qmipriod_load vendor.ims.DATA_DAEMON_STATUS;do
 value=$(getprop "$key")
 case "$value" in 0|1) echo "selector=$key|$value";; *) echo "selector=$key|not_boolean";;esac
done
EOS
echo "end=$(cat /proc/sys/kernel/random/boot_id)|lxc=$(lxc-info -n android -pH)"
