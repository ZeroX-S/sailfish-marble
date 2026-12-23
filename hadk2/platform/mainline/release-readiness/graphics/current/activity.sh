#!/bin/sh
# Passive sampler. Report counters and task identities, never inspect user data or issue graphics commands.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
boot=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$boot|kernel=$(uname -r)|os=5.3.0.26"
date -u +%FT%TZ
bb=/usr/libexec/marble-official/busybox
k=/sys/class/kgsl/kgsl-3d0
for f in "$k/gpufaults" "$k/pagefaults" /sys/power/mem_sleep /sys/power/suspend_stats/success /sys/power/suspend_stats/fail;do
 if [ -r "$f" ];then echo "$f=$(cat "$f")";fi
done
rpm -q adaptation-marble-native-aw88263s adaptation-marble-dsme-temperature adaptation-marble-sensorfw-als libhybris
for f in /sys/power/wakeup_count /sys/power/autosleep /sys/power/wake_lock;do if [ -e "$f" ];then echo "supported=$f";else echo "absent=$f";fi;done
p=$(pidof lipstick)
awk '$2~/x/ && $6~/libEGL_adreno[.]so$/ {vendor++} $6~/marble-turnip|libgallium|libvulkan_freedreno/ {alt++}
 END{print "adreno="vendor+0"|alternate="alt+0}' "/proc/$p/maps"
"$bb" timeout -k 2 9 taskset -c 0 nice -n 19 journalctl -k -b -o short-monotonic --no-pager |awk '
/^\[[ 0-9.]+\] /{
 t=$0;sub(/^\[[ ]*/,"",t);sub(/\].*/,"",t)
 if(!n++)first=t
 last=t
 if(tolower($0)~/kgsl/ && tolower($0)~/ahb/){
  if(!e++)old=t;new=t
  if($0~/10008e07/ && $0~/12144/)ccu++
  if(t>=75000){later++;stamp=t}
 }
 if(tolower($0)~/kgsl/&&tolower($0)~/gpu fault|gpu hang|pagefault|timeout|gmu fault/)other++
}
END{print "kernel_lines="n+0"|first="first"|last="last"|ahb="e+0"|ccu="ccu+0"|initial="old"|latest="new"|after75000="later+0"|last_event="stamp"|other="other+0}'
id=$(lxc-info -n android -pH)
echo "container=$id"
for pass in 1 2;do
 echo "sample=$pass|uptime=$(cut -d' ' -f1 /proc/uptime)|screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|gpu=$(cat "$k/device/power/runtime_status")|active_ms=$(cat "$k/device/power/runtime_active_time")|suspended_ms=$(cat "$k/device/power/runtime_suspended_time")"
 awk '/^cpu /{print "cpu="$2":"$3":"$4":"$5":"$6":"$7":"$8":"$9}
 /^intr |^ctxt |^processes /{print $1"="$2}' /proc/stat
 for n in lipstick pulseaudio mce sensorfwd dsme-server usb_moded systemd-journald timed;do
  p=$(pidof "$n")
  awk -v name="$n" '{print "process="name"|pid="$1"|start="$22"|ticks="$14+$15}' /proc/"$p"/stat
 done
 for f in /sys/class/power_supply/qcom-battmgr-bat/status /sys/class/power_supply/qcom-battmgr-bat/current_now /sys/class/power_supply/qcom-battmgr-bat/temp;do
  [ -r "$f" ] && echo "battery=${f##*/}|value=$(cat "$f")"
 done
 awk '/kgsl|gmu|a6xx|adreno/ {sum=0;for(i=2;i<10;i++)sum+=$i;print "gpu_irq="$1"|total="sum}' /proc/interrupts
 if [ "$pass" = 1 ];then sleep 8;fi
done
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
