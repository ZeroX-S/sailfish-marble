#!/bin/sh
set -eu
# A single bounded log window. No new service lookups.
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
for f in /run/mbl-init-trial.* /run/marble-halium/init-policy /run/mbl-lxc-read.*;do
 [ ! -e "$f" ] && [ ! -L "$f" ] ||exit 41
done
echo 'private_scratch=absent'
sha256sum /run/marble-halium/android.conf /usr/share/marble-halium/android.conf
/usr/libexec/marble-official/busybox timeout -k 1 9 taskset -c 0 nice -n 19 lxc-attach -n android --clear-env -- /system/bin/sh -s <<'EOS'
set -eu
export PATH=/system/bin
echo "now=$(cut -d' ' -f1 /proc/uptime)"
echo "boot_state=$(getprop init.svc.vendor.boot-hal-1-2)|ipa_state=$(getprop init.svc.vendor.ipacm)|health_state=$(getprop init.svc.health-hal-2-1)"
for pid in 90 114 7579;do
 echo "client=$pid|exe=$(readlink "/proc/$pid/exe")|parent=$(awk '/^PPid:/{print $2}' /proc/"$pid"/status)|start=$(awk '{print $22}' /proc/"$pid"/stat)"
done
logcat -d -t 650 -v monotonic '*:I' |awk '
 $0~/^ *[0-9]+[.][0-9]+ +[0-9]+ +[0-9]+ [A-Z] / {
  label=""
  if ($0~/HidlServiceManagement: Waited one second for android.hardware.boot@1.0::IBootControl\/default/)label="boot_wait"
  if ($0~/HidlServiceManagement: Waited one second for android.hardware.health@2.1::IHealth\/default/)label="health_wait"
  if ($0~/hwservicemanager: Since android.hardware.boot@1.0::IBootControl\/default is not registered/)label="boot_request"
  if ($0~/hwservicemanager: Since android.hardware.health@2.1::IHealth\/default is not registered/)label="health_request"
  if ($0~/android.hardware.boot@1.2-service: .*failed to find device default fstab/)label="no_fstab"
  if ($0~/android.hardware.boot@1.2-service: Could not read merge status: failed to read default fstab/)label="merge"
  if ($0~/android.hardware.boot@1.2-impl-qti: Could not initialize BootControl module/)label="boot_failure"
  if ($0~/LegacySupport: Could not get passthrough implementation for android.hardware.boot@1.0::IBootControl\/default/)label="hal_exit"
  if ($0~/hwservicemanager: Tried to start android.hardware.health@2.1::IHealth\/default as a lazy service, but was unable/)label="health_failure"
  if(label!="") print "entry=" label "|" $1 "|" $2
 }' |tail -112
EOS
echo "end=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
