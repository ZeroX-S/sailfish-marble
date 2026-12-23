#!/android/marble-initrd/busybox sh
set -eu

support=/android/marble-initrd
net=/marble-net
bb() { "$support/busybox" "$@"; }

bb mount -t proc proc /proc
bb mount -t sysfs sysfs /sys
bb mount -t devtmpfs devtmpfs /dev
bb mkdir "$net"
bb mount -t tmpfs -o mode=0755,nosuid,nodev,size=16m tmpfs "$net"
bb mkdir -p "$net/.watchdog" "$net/www"
bb cp "$support/busybox" "$net/.watchdog/busybox"
IFS= read -r run_id < "$support/usb-probe-id"
IFS= read -r profile < "$support/stage.profile"
IFS= read -r boot_id < /proc/sys/kernel/random/boot_id
release=$(bb uname -r)

trace()
{
    message="marble_mainline_halium_early=$1|id=$run_id|boot_id=$boot_id|kernel=$release|profile=$profile|$2"
    printf '<5>%s\n' "$message" > /dev/kmsg
    if [ "$profile" = physical ] && [ -c /dev/pmsg0 ] &&
        [ -r /sys/module/pstore/parameters/backend ] &&
        IFS= read -r backend < /sys/module/pstore/parameters/backend &&
        [ "$backend" = ramoops ]; then
        printf '%s\n' "$message" > /dev/pmsg0 || :
    fi
}

fail()
{
    trace blocked "reason=$1"
    bb sleep 4
    bb reboot -nf
    exit 1
}

# Keep the watchdog executable alive when switch_root frees the initial ramfs.
watchdog=420
if [ -x "$support/debug/dropbearmulti" ]; then watchdog=1800; fi
reboot_flag=-nf
if [ -f "$support/sidecar.meta" ]; then reboot_flag=-f; fi
if [ -f "$support/persistent-boot" ]; then touch "$net/persistent-boot"; fi
(
    cd "$net/.watchdog"
    ./busybox sleep "$watchdog"
    if [ -f "$net/persistent-boot" ] && [ -f "$net/persistent-ready" ]; then exit 0; fi
    ./busybox reboot "$reboot_flag"
) </dev/null >/dev/null 2>&1 &
trace entered-init 'root=ramfs'
[ "$release" = 7.2.8 ] || fail kernel-release
board=other
compatible=/sys/firmware/devicetree/base/compatible
if [ -r "$compatible" ] && bb tr '\000' '\n' < "$compatible" | bb grep -Fxq xiaomi,marble; then
    board=marble
fi
case "$profile:$board" in
    physical:marble|qemu-virtio:other) ;;
    *) fail device-tree-identity ;;
esac
printf '%s %s %s\n' "$run_id" "$profile" "$board" > "$net/mainline-identity"

while IFS= read -r module; do
    bb insmod "$support/modules/$module" || fail "insmod-$module"
done < "$support/modules.load"
bb grep -q '[[:space:]]overlay$' /proc/filesystems || fail overlay-unavailable
bb grep -q '[[:space:]]erofs$' /proc/filesystems || fail erofs-unavailable
bb grep -q '[[:space:]]binder$' /proc/filesystems || fail binderfs-unavailable
trace modules-ready "board=$board|overlay=yes|erofs=yes|binderfs=yes"

if [ "$profile" = physical ]; then
    for role in /sys/class/usb_role/a600000*/role; do
        [ -w "$role" ] || continue
        printf 'device\n' > "$role" || :
    done
    bb sh "$support/usb-witness" netkeep a600000.usb || fail usb-ecm-unavailable
else
    bb mkdir /config
    bb mount -t configfs configfs /config || fail configfs-unavailable
    bb ip addr add 192.168.231.1/24 dev eth0 || fail virtio-ip-address
    bb ip link set eth0 up || fail virtio-link-up
    bb httpd -f -p 192.168.231.1:8080 -h "$net/www" &
fi
trace transport-ready "board=$board"
exec "$support/busybox" sh "$support/stage"
