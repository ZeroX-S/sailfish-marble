#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
echo boot=$(cat /proc/sys/kernel/random/boot_id)
systemctl show marble-halium-hwc2-session.service -p ExecStart -p MainPID -p Result
find /usr/libexec/marble-* /usr/share/marble-halium/graphics /run/marble-hwc2-prepare -iname '*probe*' -o -iname '*egl*' 2>/dev/null|head -52
ls -l /run/marble-hwc2-prepare 2>/dev/null |head -18
journalctl -b --no-pager -o short-monotonic -u marble-halium-hwc2-session.service |grep -iE 'gralloc|egl|display|hwc2|gpu|[Ww]arn|probe' |head -36|cut -c1-165
journalctl -b -k --no-pager -o short-monotonic |grep -E 'marble_(halium_gralloc|halium_hwc2|.*egl|.*hwc)|kgsl.*(Runtime PM|timeout|fault)|qcom.*(failed|probe error)'|head -31|cut -c1-157
echo =binaries
for f in /usr/lib64/libhybris-platformcommon.so.1 /usr/lib64/libEGL.so.1 /usr/lib64/libhybris/eglplatform_wayland.so /usr/lib64/libhybris/eglplatform_hwcomposer.so /usr/lib64/qt5/plugins/platforms/libhwcomposer.so;do
 echo "$f"
 ldd -r "$f" 2>&1|grep -E '(gralloc|platformcommon|hwcomposer|libEGL|libhybris-common|libui\.so|not found|undefined)'|cut -b1-144||:
done
echo =hal
cat /sys/class/backlight/ae94000.dsi.0/bl_power
for m in /sys/class/drm/card*-DSI-*/status /sys/class/drm/card*-DSI-*/enabled;do echo "$m=$(cat "$m")";done
for name in droid-hal-init marble-halium-hwc2-prepare marble-halium-hwc2-session marble-halium-camera;do systemctl show "$name.service" -p Id -p SubState -p Result -p NRestarts;done
for x in /sys/bus/platform/devices/1dfa000.crypto /sys/bus/platform/devices/c400000.spmi:pmic@0:adc@3100 /sys/bus/platform/devices/146aa94c.pil-reloc;do
 [ -r "$x/modalias" ] || continue
 printf 'bindings=%s|' "$x"
 modprobe --resolve-alias "$(cat "$x/modalias")" 2>/dev/null || :
 echo
done
