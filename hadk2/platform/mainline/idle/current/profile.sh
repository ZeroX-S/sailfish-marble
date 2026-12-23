#!/bin/sh
# Only CPU and idle counters. Never return application names, caller data or addresses.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
boot=$(cat /proc/sys/kernel/random/boot_id)
[ "$boot" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ]
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
[ "$(uname -r)" = 7.2.8 ]
bb=/usr/libexec/marble-official/busybox
bl=/sys/class/backlight/ae94000.dsi.0/bl_power
hold(){
 [ "$(cat "$bl")" = 4 ] && [ "$(cat /sys/class/kgsl/kgsl-3d0/device/power/runtime_status)" = suspended ] ||return 3
 [ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ] ||return 4
 echo "$(cat /proc/sys/kernel/random/boot_id):$(pidof lipstick):$(pidof mce):$(pidof pulseaudio):$(pidof sensorfwd):$(lxc-info -n android -pH)"
}
before=$(hold)
[ "$before" = "$boot:14607:335:14539:28900:1445" ]
echo "identity=$before"
root=/sys/fs/cgroup
capture(){
 echo "sample=$1|time=$(cut -d' ' -f1 /proc/uptime)|screen=$(cat "$bl")|suspend=$(cat /sys/power/suspend_stats/success)|temperature=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
 awk '$1=="cpu"{printf "cpu=%u %u %u %u %u %u %u %u\n",$2,$3,$4,$5,$6,$7,$8,$9} $1=="processes"||$1=="ctxt"{print $1"="$2}' /proc/stat
 awk '$1=="usage_usec" {print "us="FILENAME"|"$2}' "$root"/cpu.stat "$root"/system.slice/cpu.stat "$root"/user.slice/cpu.stat \
  "$root"/system.slice/*.service/cpu.stat |
  sed "s,$root/,,;s,/cpu.stat,,;s,system.slice/,," |
  grep -E '^us=(cpu\.stat|system\.slice|user\.slice|([a-zA-Z0-9_-]*marble[a-zA-Z0-9_-]*|droid-hal-init|sensorfwd|dsme|mce|usb_moded|ofono|connman|dbus|systemd-journald|bluetooth|systemd-logind|sshd|lipstick|systemd-udevd|lxc|nfc|nfcd|thermald|wpa_supplicant)\.service)\|'
 awk 'FILENAME~"/cpuidle/state[0-9]/(time|usage)$" {split(FILENAME,s,"/");print "idle="s[6]"."s[8]"."s[9]"|"$1}' /sys/devices/system/cpu/cpu[0-7]/cpuidle/state[0-9]/time /sys/devices/system/cpu/cpu[0-7]/cpuidle/state[0-9]/usage
 awk 'NR==1 {next} NF>4 {id=$1;sub(/:/,"",id); if(id~/^[0-9]+$/){n=0; for(i=2;i<=9;i++)n+=$i; if(n)print "irq="id"|"$NF"|"n}}' /proc/interrupts
 for p in /proc/1445 /proc/1480 /proc/335 /proc/328 /proc/28900 /proc/14607 /proc/13640;do
  awk '{print "owner="$1"|start="$22"|self="$14+$15"|child="$16+$17}' "$p/stat"
 done
}
capture begin
sleep 23
capture end
[ "$before" = "$(hold)" ]
echo "stable=1|display=4|gpu=suspended|end=$boot"
