#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
echo boot=$(cat /proc/sys/kernel/random/boot_id)
echo =ssu
for a in model brand release flavour domain;do printf 'ssu_%s=' "$a";ssu "$a" 2>/dev/null || :;done
ssu-sysinfo -a
ssu-sysinfo -f
ssu-sysinfo -k
ls -l /usr/share/ssu/board-mappings.d/*marble* || :
echo =build
rpm -q --qf '%{NEVRA} %{SOURCERPM}\n' dsme mce libhybris droid-config-halium droid-config-halium-marble
for lib in $(rpm -qa --qf '%{NAME}\n'|grep '^libhybris'|sort);do
  echo "hybris_pkg=$lib"
  rpm -V "$lib" || echo "verify_failed=$lib"
  rpm -ql "$lib"
done
echo =device
for bin in /usr/lib64/libhybris/*.so* /usr/lib64/libhybris/linker/*.so* /usr/lib64/qt5/plugins/platforms/*hwcomposer*;do [ ! -e "$bin" ] || ls -l "$bin";done
echo =maps
for n in lipstick jolla-camera maliit-server sensorfwd harbour-audio-diagnostic pulseaudio;do
 pid=$(pidof "$n" 2>/dev/null || :)
 case "$pid" in ''|*' '*) continue;;esac
 echo "process=$n|pid=$pid"
 grep -E '/[^ ]*(hybris|android|libhardware|libsync|lib(EGL|GLES|vulkan)|adreno|libcutils|hwcomposer|libgbinder|libdroid|libgralloc|libwayland-egl|gralloc|binder|libui\.so|libgui\.so|platforms/libqwayland|marblecover)' "/proc/$pid/maps" |awk '$6 ~ /^\/(usr|vendor|system|lib64|apex|odm)\// {print $6}'|sort -u |head -79
done
echo =thermal
for p in $(pidof dsme-server dsme 2>/dev/null||:);do grep -E 'thermal|watchdog' "/proc/$p/maps"|awk '{print $6}'|sort -u; done
busctl --system --timeout=4 --auto-start=no introspect com.nokia.thermalmanager /com/nokia/thermalmanager |grep -i 'temperature\|thermal' |head -16
for z in /sys/class/thermal/thermal_zone*;do if [ "$(cat "$z/type")" = qcom-battmgr-bat ];then printf 'battery_zone=%s|temp=' "$z";cat "$z/temp";fi;done
cat /proc/pressure/memory
grep -E '^Mem(Total|Available)|^Swap' /proc/meminfo
p=$(pidof mce)
grep -E '/(memnotify|mempressure|doubletap)\.so' "/proc/$p/maps"|awk '{print $6}'|sort -u
systemctl show dsme.service mce.service -p ActiveState -p MainPID -p ExecStart |head -8
echo =android
for key in ro.build.version.sdk ro.build.version.release ro.vendor.build.version.sdk ro.product.device ro.product.cpu.abilist ro.hardware ro.hardware.egl ro.hardware.gralloc ro.vndk.version init.svc.servicemanager init.svc.hwservicemanager init.svc.vndservicemanager init.svc.surfaceflinger init.svc.vendor.hwcomposer-2-4 init.svc.adbd;do
 printf '%s=' "$key"
 /usr/libexec/marble-official/busybox timeout -k 1 3 lxc-attach -n android --clear-env -- /system/bin/getprop "$key" </dev/null|| :
done
echo done
