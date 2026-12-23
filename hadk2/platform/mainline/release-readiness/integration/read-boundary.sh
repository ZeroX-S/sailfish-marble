#!/bin/sh
# Read only. Never boot, change services, wake the screen or request input.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
boot=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$boot"
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "kernel=$(uname -r)"
echo "model=$(tr -d '\000' </proc/device-tree/model)"
set -- /var/lib/marble-boot-history/????????-"$boot".state
[ "$#" -eq 1 ] && [ -f "$1" ] && [ ! -L "$1" ] ||exit 4
[ "$(stat -c %u "$1")" = 0 ] && [ "$(stat -c %s "$1")" -lt 8192 ] ||exit 5
grep -Fxq "boot_id=$boot" "$1"
grep -E '^(boot_id|report|status|reason|initial_verified|mce_initial_ready|visible_samples|lit_samples|stage_mask|own_framebuffer|handoff_framebuffer|master_held|resources_released|started_ms|ready_ms|finished_ms|mce_attempts|graphics_failure_s|graphics_ready_s|kgsl_pm_underflow|kgsl_ahb)=' "$1"
for u in marble-boot-feedback marble-halium-hwc2-prepare marble-halium-sensor-prepare droid-hal-init marble-halium-hwc2-session start-user-session display;do
 systemctl show "$u.service" -p Result -p ExecMainStatus -p ActiveState -p NRestarts |awk -v s="$u" '{print s"."$0}'
done
bb=/usr/libexec/marble-official/busybox
"$bb" timeout -k 1 8 journalctl -b -k --no-pager -o short-monotonic |awk '
 /^\[[ ]*[0-9]+[.][0-9]+\]/{
  split($0,a,"]");sub(/^\[[ ]*/,"",a[1]);if(!seen++)first=a[1];last=a[1]
  if($0~/qcom-iris.*vpu20_4v.mbn failed/)iris++
  if($0~/[Kk][Gg][Ss][Ll].*AHB|AHB.*[Kk][Gg][Ss][Ll]/)ahb++
  if($0~/BUG: |Kernel panic|Oops: |WARNING: CPU:|Unable to handle kernel/)oops++
  if($0~/qcom.*adc.*(error|failed|no channels)/)adc++
  if($0~/[Ww]atchdog.*(bark|lockup|hung|timeout)/)dog++
  if($0~/marble_.*=blocked/)blocked++
 }
 END{if(!seen)exit 6;printf "retained_first=%s\nretained_last=%s\niris_misses=%d\nkgsl_ahb_now=%d\nkernel_oops=%d\nadc_errors=%d\nwatchdog_errors=%d\nblocked_markers=%d\n",first,last,iris+0,ahb+0,oops+0,adc+0,dog+0,blocked+0}'
echo "end=$boot"
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]
