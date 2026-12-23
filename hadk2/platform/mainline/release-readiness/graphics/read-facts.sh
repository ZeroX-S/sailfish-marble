#!/bin/sh
# No KGSL ioctl or runtime power request. Read package, DT and retained events.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\0' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
boot=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$boot"
echo "version=$(uname -r)"
echo "os=$(grep '^VERSION_ID=' /etc/sailfish-release)"
for p in /sys/class/kgsl/kgsl-3d0/gpu_model /sys/class/kgsl/kgsl-3d0/device/power/runtime_status /sys/class/backlight/ae94000.dsi.0/bl_power /proc/sys/kernel/printk_ratelimit /proc/sys/kernel/printk_ratelimit_burst;do
 [ ! -f "$p" ] || echo "$p=$(cat "$p")"
done
for dir in /proc/device-tree/soc*/*gpu* /proc/device-tree/soc*/*gmu*;do
 [ -f "$dir/compatible" ] ||continue
 echo "dt=$dir|$(tr '\0' '|' <"$dir/compatible")"
 for file in qcom,chipid qcom,gpu-model qcom,gpu-quirk qcom,ubwc-mode qcom,speed-bin qcom,gmu-firmware-name firmware-name status;do
  [ -f "$dir/$file" ] ||continue
  echo "$file=$(od -An -tx1 -v "$dir/$file"|tr -d ' \n')"
 done
done
for f in /lib/firmware/qcom/*730* /lib/firmware/*730* /lib/firmware/gmu_gen7* /lib/firmware/qcom/*/*730* /vendor/firmware/*730* /vendor/firmware/gmu_gen7* /vendor/firmware_mnt/image/*730* /var/lib/marble-halium/hwc2/assets/gpu/msm_kgsl.ko /vendor/lib64/egl/*adreno*.so;do
 [ -f "$f" ] || continue
 sha256sum "$f"
done
for f in /sys/module/msm_kgsl/notes/.note.gnu.build-id /sys/module/msm_kgsl/version /sys/module/msm_kgsl/srcversion;do
 [ -f "$f" ] ||continue
 echo "$f=$(od -An -tx1 -v "$f"|tr -d ' \n')"
done
journalctl -k -b --no-pager -o short-monotonic |awk '
/^\[.*\] .*kernel: /{sub(/\].*kernel: /,"] ")}
/(kgsl|adreno|gpu |drm|dsi|gmu|sde|dpu|msm |panel|backlight|callbacks suppressed)/ && !/CP: AHB bus error/ && /[Ff]ail|[Ee]rror|[Ww]arn|[Ff]ault|[Tt]imeout|[Pp]ower|suspend|resume|backlight|[Ss]uppressed|PM: |ahb|[Gg][Pp][Uu] [Rr]eady|[Dd]isplay on/ {
 gsub(/0x[0-9a-fA-F]{12,}/,"<address>"); print substr($0,1,175)
}' |head -80
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
