#!/bin/sh
# Recheck the original compositor and libhybris. No media endpoints opened.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo boot="$(cat /proc/sys/kernel/random/boot_id)"
[ ! -e /usr/libexec/marble-turnip ] && [ ! -L /usr/libexec/marble-turnip ] || exit 1
if rpm -q adaptation-marble-private-turnip >/dev/null;then exit 2;fi
for path in /run/marble-gpu.* /run/marble-wave11e-probe.* /sys/kernel/debug/tracing/instances/marble-gpu.* /sys/kernel/tracing/instances/marble-gpu.*;do [ ! -d "$path" ] ||exit 3;done
echo 'candidate_install=0|temporary_roots=0|traces=0'
[ "$(rpm -q libhybris)" = libhybris-0.0.5.58-1.14.1.bso.aarch64 ]
[ "$(rpm -q adaptation-marble-mce-memory)" = adaptation-marble-mce-memory-0.1-2.aarch64 ]
rpm -V --noscripts libhybris libhybris-libEGL libhybris-libGLESv2 libhybris-libhardware libhybris-libsync libhybris-libwayland-egl adaptation-marble-mce-memory
rpm -qa --qf '%{NAME}\t%{ARCH}\t%{EPOCHNUM}\t%{VERSION}\t%{RELEASE}\t%{SHA1HEADER}\n' |sort|sha256sum
p=$(pidof lipstick)
echo "lipstick=$p"
awk '$2~/x/ && $6~/libEGL_adreno[.]so$/ {vendor=1} $6~/marble-turnip|libvulkan_freedreno|libgallium/ {alt=1} END{exit !(vendor&&!alt)}' "/proc/$p/maps"
echo 'compositor=stock-adreno|private_paths_loaded=0'
[ -r /sys/class/kgsl/kgsl-3d0/device/power/runtime_status ]
echo "gpu=$(cat /sys/class/kgsl/kgsl-3d0/device/power/runtime_status)"
echo "fault_counters=$(cat /sys/class/kgsl/kgsl-3d0/gpufaults)"
echo "display=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
echo "global_trace=$(cat /sys/kernel/debug/tracing/current_tracer)"
echo "failed=$(systemctl --failed --no-legend --no-pager|wc -l)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
