#!/bin/sh
# No session content, only file identities and aggregate readiness.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
p=$(pidof lipstick)
b=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$b|lipstick=$p|start=$(awk '{print $22}' /proc/"$p"/stat)"
rpm -V --noscripts libhybris libhybris-libEGL libhybris-libGLESv2 libhybris-libhardware libhybris-libsync libhybris-libwayland-egl qt5-qtsensors-plugin-sensorfw
echo "old_graphics=$(awk '$7=="(deleted)"&&$6~/libhybris|libQt5|libEGL|libGLES|libqtsensors|gralloc/ {n++}END{print n+0}' "/proc/$p/maps")"
awk '$2~/x/ && $6~/^\/(usr|vendor|system|lib64)\// && $6~/libhybris|libEGL|libGLES|libqtsensors_sensorfw|libgralloc|libwayland-egl|libvulkan|libgallium|dri\/|eglSubDriverAndroid/ {print $5,$6,NF}' "/proc/$p/maps"|sort -u|while read -r inode path fields;do
 [ "$fields" = 6 ] && [ "$inode" = "$(stat -Lc %i "/proc/$p/root$path")" ] ||exit 39
 echo "mapped=$path|inode=$inode|hash=$(sha256sum "/proc/$p/root$path"|cut -c1-64)"
done
echo "mce_memory_config=$(rpm -qf /etc/mce/93-marble-memory.ini)"
grep -Ev '^([;#]|$)' /etc/mce/93-marble-memory.ini |head -12
bb=/usr/libexec/marble-official/busybox
u(){
 "$bb" timeout -k 1 5 runuser -u defaultuser -- env -i LC_ALL=C PATH=/usr/bin:/bin XDG_RUNTIME_DIR=/run/user/100000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/100000/dbus/user_bus_socket systemctl --user --no-pager "$@"
}
failed=$(u --failed --no-legend)
echo "failed_system=$(systemctl --failed --no-legend |wc -l)|failed_user=$(printf '%s\n' "$failed"|awk 'NF{n++}END{print n+0}')"
u show messageserver5-accounts-check.service -p ActiveState -p Result -p ExecMainStatus -p NRestarts
echo "wifi=$(cat /sys/class/net/wlan0/carrier)|panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|pulse=$(pidof pulseaudio)|keyboard=$(pidof maliit-server)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
