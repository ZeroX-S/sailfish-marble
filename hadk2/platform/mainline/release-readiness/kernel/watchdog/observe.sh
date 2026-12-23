#!/bin/sh
# Read the running device tree, service identity and device registrations only.
# No watchdog node is opened. Do not access MMIO, load drivers or call firmware.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
b=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$b|kernel=$(uname -r)|os=5.3.0.26|soc=$(cat /sys/devices/soc0/soc_id)"
echo "time=$(date -u +%FT%TZ)|up=$(cut -d' ' -f1 /proc/uptime)"
bb=/usr/libexec/marble-official/busybox
"$bb" timeout -k 1 15 taskset -c 0 nice -n 19 sh -eu <<'INNER'
bb=/usr/libexec/marble-official/busybox
dt=/sys/firmware/devicetree/base
cd "$dt"
echo "tree=$(tr '\000' ',' <compatible)|psci=$(tr -d '\000' <psci/method)"
# Enumerate the compatible properties, including nodes named differently
# from the compatible string. Report candidates even when disabled.
count=$(find . -name compatible -type f |wc -l)
[ "$count" -gt 200 ]
echo "compatible_files=$count"
find . -name compatible -type f -print0 | "$bb" xargs -0 -n 128 sh -eu -c '
  for f in "$@";do
    vals=$(tr "\\000" "," < "$f")
    case "$vals" in
      *gunyah*|*watchdog*|*wdt*|*qcom,gh-*|*qcom,hh-*|*qcom,scm*|*psci*|*pmk8350-pon*|*pm8916-pon*|*smccc*)
        node=${f%/compatible}
        status=implicit
        if [ -r "$node/status" ];then status=$(tr -d "\\000" < "$node/status");fi
        echo "candidate=$node|compatible=$vals|status=$status";;
    esac
    echo _
  done' sh |awk '/^candidate=/{print} /^_$/{n++} END{print "examined="n+0}'
cd /
for f in /sys/bus/platform/devices/*gunyah* /sys/bus/platform/devices/*wdt* /sys/bus/platform/devices/*watchdog* /sys/bus/platform/devices/*smccc* /sys/bus/platform/devices/*scm* /sys/bus/platform/devices/*pon*;do
 [ -d "$f" ] ||continue
 dev=unbound
 if [ -L "$f/driver" ];then dev=$(basename "$(readlink "$f/driver")");fi
 echo "platform=${f##*/}|driver=$dev"
done
for part in /sys/hypervisor /sys/firmware /sys/class/watchdog;do
 [ ! -d "$part" ] ||echo "members=$part|$(ls -A "$part"|sort|tr '\n' ',')"
done
for f in /sys/bus/soc/devices/soc*/family /sys/bus/soc/devices/soc*/soc_id;do
 [ -f "$f" ] ||continue
 echo "soc_attr=$f|$(cat "$f")"
done
for k in gunyah_wdt qcom_wdt pm8916_wdt sbsa_gwdt watchdog qcom_scm;do
 if [ -d "/sys/module/$k" ];then echo "module=$k|present";else echo "module=$k|absent";fi
done
if [ -f /proc/config.gz ];then
 "$bb" zcat /proc/config.gz |grep -E '^(# )?CONFIG_(WATCHDOG|WATCHDOG_CORE|WATCHDOG_NOWAYOUT|WATCHDOG_SYSFS|QCOM_SCM|GUNYAH_WATCHDOG|HAVE_ARM_SMCCC_DISCOVERY|QCOM_WDT|ARM_SMCCC_SOC_ID|ARM_SBSA_WATCHDOG|ARM_SMC_WATCHDOG|PM8916_WATCHDOG)(=| is not set)'
fi
INNER
pid=$(pidof dsme)
echo "dsme=$pid|start=$(awk '{print $22}' /proc/"$pid"/stat)"
rpm -q dsme adaptation-marble-native-aw88263s
sha256sum /usr/sbin/dsme
systemctl show dsme -p MainPID -p ActiveState -p NRestarts -p DeviceAllow -p DevicePolicy
systemctl show -p RuntimeWatchdogUSec
nodes=0
for f in /dev/watchdog* /dev/twl4030_wdt /sys/class/watchdog/*;do
 if [ -e "$f" ] || [ -L "$f" ];then echo "registered=$f";nodes=$((nodes+1));fi
done
echo "registered_total=$nodes"
for id in 1 "$pid" "$(pidof dsme-server)";do
 [ -r "/proc/$id/fd" ] || exit 36
 fds=$(for link in /proc/"$id"/fd/*;do
   target=$(readlink "$link" 2>/dev/null) || continue
   printf '%s\n' "$target" | grep -Eq '^/dev/(watchdog[0-9]*|twl4030_wdt)$' && echo 1 || :
 done |wc -l)
 echo "owner=$id|watchdog_fds=$fds"
done
"$bb" timeout -k 1 6 taskset -c 0 nice -n 19 journalctl -b -k --no-pager -o short-monotonic |awk '
/^\[[ ]*[0-9]+[.][0-9]+\]/ {
 split($0,x,"]");sub(/^\[[ ]*/,"",x[1]);if(!n++)first=x[1];last=x[1]
 if(tolower($0)~/gunyah/)gun++
 if(tolower($0)~/smccc/)smc++
 if($0~/Failed to register Gunyah watchdog device/)fail++
}
END{if(!n)exit 22;print "kernel_first="first"|last="last"|gunyah="gun+0"|smccc="smc+0"|registration_errors="fail+0}'
p=/sys/bus/platform/devices/firmware:scm/watchdog_discovery
if [ -d "$p" ];then
    for attr in wdt_uid wdt_route wdt_error;do
        [ "$(stat -c %a "$p/$attr")" = 444 ]
        echo "discovery=$attr|$(cat "$p/$attr")"
    done
else
    echo 'discovery=not-exposed'
fi
echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|temperature=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)|dsme=$(pidof dsme)"
