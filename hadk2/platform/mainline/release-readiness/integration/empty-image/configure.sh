#!/bin/sh
# Rebuild the complete configuration from the fresh empty-root install and
# from the real 217-file list captured by its mount helper. No runtime start.
set -eu
[ "$$" = 1 ] && [ "$(findmnt -nro FSTYPE --mountpoint "$system")" = overlay ]
[ ! -e "$system/dev/binder" ] && [ ! -e "$system/run/dbus" ]
(
umask 077
view=$w/android-inputs
policy=usr/share/marble-init-policy
pkg=$view/$policy
mkdir -p "$view/bin" "$view/usr/share" "$view/run/marble-halium/root" "$view/run/marble-halium-sensors"
copy=$view/run/marble-halium/root
cp -R "$system/$policy" "$view/usr/share/"
(cd "$pkg"; "$bb" sha256sum -s -c SHA256SUMS)
for n in usr/libexec/marble-official/busybox usr/libexec/marble-official/start-android usr/libexec/marble-official/marble-halium-hwc2/prepare-sidecar-hwc2-lxc.sh usr/libexec/marble-startup/prepare-graphics.sh etc/systemd/system/droid-hal-init.service.d/zz-marble-graphics-start.conf etc/marble-halium/codec2-software/android.conf;do
 [ -f "$system/$n" ] && [ ! -L "$system/$n" ]
 mkdir -p "$view/${n%/*}"
 cp "$system/$n" "$view/$n"
done
cp "$view/usr/libexec/marble-official/busybox" "$view/bin/busybox"
chmod 755 "$view/bin/busybox"
for n in awk cat chmod chown cmp find id mkdir mktemp mv readlink rm sh sha256sum sort stat wc;do ln -s busybox "$view/bin/$n";done
(
 cd "$copy"
 tar -xpf "$w/source.tar"
 ln -s /system/system_ext system_ext
 "$bb" sha256sum -s -c "$pkg/host.sha256"
)
# This exact transformation in the sensor preparation script marks the service
# disabled. No device creation, sensor command, radio call or property write.
sensor=$view/run/marble-halium-sensors/sscrpcd.rc
awk '
    $0 == "service vendor.sensors /vendor/bin/sscrpcd sensorspd" {
        print
        print "    disabled"
        count++
        next
    }
    {print}
    END {exit !(count == 1)}
' "$copy/vendor/etc/init/vendor.sensors.sscrpcd.rc" > "$sensor"
cmp "$sensor" /run/marble-halium-sensors/sscrpcd.rc
prefix=$view/usr/share/marble-halium/android.conf
mkdir -p "${prefix%/*}"
echo "4f3109be08f3c6576276fdb8fa65bc43d3ac57b3a37672737680cf99d6b31086  $system/usr/share/marble-halium/android.conf"|"$bb" sha256sum -s -c -
cp "$system/usr/share/marble-halium/android.conf" "$prefix"
printf '%s\n' 'lxc.mount.entry = tmpfs dev/dri tmpfs nosuid,mode=0755,create=dir 0 0' 'lxc.mount.entry = tmpfs dev/dma_heap tmpfs nosuid,mode=0755,create=dir 0 0' >> "$prefix"
line(){
 case "$1" in *[!0-9:]*|'')exit 79;;esac
 printf 'lxc.cgroup.devices.allow = c %s rw\nlxc.cgroup2.devices.allow = c %s rw\n' "$1" "$1"
 printf 'lxc.mount.entry = /run/%s dev/%s none bind,create=file 0 0\n' "$2" "$3"
}
card=$(cat /sys/class/drm/card1/dev)
heap=$(cat /sys/class/dma_heap/system/dev)
kgsl=$(cat /sys/class/kgsl/kgsl-3d0/dev)
sdsp=$(cat /sys/class/misc/fastrpc-sdsp/dev)
[ "$(stat -Lc %t:%T /dev/fastrpc-sdsp)" = "$(printf '%x:%x' "${sdsp%:*}" "${sdsp#*:}")" ]
{
 line "$card" marble-hwc2-prepare/dev/card1 dri/card1
 line "$card" marble-hwc2-prepare/dev/card0 dri/card0
 line "$heap" marble-hwc2-prepare/dev/qcom,system dma_heap/qcom,system
 line "$kgsl" marble-hwc2-prepare/dev/kgsl-3d0 kgsl-3d0
 for tag in libsdedrm libdrm;do
   printf 'lxc.mount.entry = /run/marble-hwc2-prepare/%s.so vendor/lib64/%s.so none bind,ro 0 0\n' "$tag" "$tag"
 done
 line "$sdsp" marble-halium-sensors/dev/sdsp sdsprpc-smd
 echo 'lxc.mount.entry = /usr/share/marble-halium/sensors/run-sensor-with-qrtr dev/marble-sensor-qrtr none bind,ro,create=file 0 0'
 echo 'lxc.mount.entry = /run/marble-halium-sensors/sscrpcd.rc vendor/etc/init/vendor.sensors.sscrpcd.rc none bind,ro 0 0'
} >> "$prefix"
cmp "$prefix" /usr/share/marble-halium/android.conf
(cd "$view";"$bb" sha256sum -s -c "$pkg/board.sha256")
echo "config_prefix=$(sha256sum "$prefix"|cut -c1-64)|lines_added=21|sensor=matched|nodes_opened=0"
cfg=$view/run/marble-halium/android.conf
cp "$prefix" "$cfg"
{
 echo 'lxc.include = /etc/marble-halium/codec2-software/android.conf'
 for p in kernel/kptr_restrict vm/mmap_rnd_bits vm/mmap_rnd_compat_bits;do
   printf 'lxc.mount.entry = /proc/sys/%s proc/sys/%s none bind 0 0\n' "$p" "$p"
 done
 for n in binder hwbinder vndbinder;do
    [ -c "/dev/$n" ] ||exit 80
    id=$(stat -Lc %t:%T "/dev/$n")
    raw=$(printf '%d:%d' "0x${id%:*}" "0x${id#*:}")
    printf '%s %s\n' "$n" "$raw" >> "$view/run/binder.nodes"
    printf 'lxc.cgroup.devices.allow = c %s rwm\nlxc.cgroup2.devices.allow = c %s rwm\n' "$raw" "$raw"
    printf 'lxc.mount.entry = /dev/%s dev/%s none bind,create=file 0 0\n' "$n" "$n"
 done
} >> "$cfg"
cmp "$cfg" /run/marble-halium/android.conf
echo "base_config=$(sha256sum "$cfg"|cut -c1-64)|codec=1|sysctls=3|binder=3|actual_prefix=matched"
out=$view/run/marble-halium/hardware-policy
[ ! -e "$view/dev" ] && [ ! -e "$view/proc" ] && [ ! -e "$view/sys" ] && [ ! -e "$view/home" ]
run_stage(){
 limited "$view" /bin/sh "/$policy/stage.sh" "$1"
}
run_stage --prepare
(cd "$out";"$bb" sha256sum -s -c "$pkg/candidate.sha256")
cat "$cfg" "$pkg/scope.conf" |cmp - "$out/android.conf"
[ "$(wc -l < "$pkg/scope.conf")" = 41 ]
mkdir -m700 "$w/defs"
[ "$(lxc-info -n mbl-isolated-check -P "$w/defs" --rcfile="$out/android.conf" -s -H)" = STOPPED ]
echo "policy_config=$(sha256sum "$out/android.conf"|cut -c1-64)|entries=41|lxc_parser=STOPPED|start=0"
run_stage --revert
[ ! -e "$out" ] && [ ! -L "$out" ] && [ -z "$(find "$view" -name '.policy.*' -print -quit)" ]
cmp "$cfg" /run/marble-halium/android.conf
echo 'configuration_revert=verified|live_config_unmodified=1|android_init=not_executed'
)
