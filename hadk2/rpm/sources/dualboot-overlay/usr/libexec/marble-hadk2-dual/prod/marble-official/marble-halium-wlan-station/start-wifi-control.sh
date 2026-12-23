#!/bin/sh
# Real Android Wi-Fi services with standard ConnMan ownership of wlan0.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077

bundle=/usr/share/marble-hadk2-dual/wlan
runtime=/run/marble-halium-wlan-station
bb=/usr/libexec/marble-official/busybox
pci=/sys/bus/pci/devices/0000:01:00.0
boot=$(cat /proc/sys/kernel/random/boot_id)
hal_pid= hal_start= supplicant_pid= supplicant_start= controller_pid= controller_start=
loaded=no attached=no renamed=no payload_created=no

fail()
{
    printf 'marble_wifi_control=blocked|reason=%s\n' "$1" >&2
    exit 1
}

[ "$#" = 0 ] || exit 2
[ "$(id -u):$(uname -r)" = 0:7.2.8-marble-hadk2 ] &&
    [ -f /run/marble-hardware ] && [ -f /run/marble-hardware ] || fail boot
test -f /run/marble-hardware
[ -f /run/marble-hardware ] || fail board
root=$(findmnt -nr -o SOURCE,FSTYPE --mountpoint /)
/usr/libexec/marble-hadk2-dual/prod/marble-official/assert-lv / root
[ "$(findmnt -nr -o SOURCE,FSTYPE --target "$bundle")" = "$root" ] || fail package-root
[ "$(findmnt -nr -o FSTYPE --target "$runtime")" = tmpfs ] || fail runtime
[ "$(id -u marble-wifi):$(id -g marble-wifi)" = 1010:1010 ] || fail wifi-account
(cd "$bundle"; sha256sum -c SHA256SUMS) || fail package-digest
systemctl is-active --quiet droid-hal-init.service || fail android
guest=$(lxc-info -n android -pH)
case "$guest" in ''|*[!0-9]*|0|1) fail android-pid ;; esac
android() { "$bb" timeout -k 1 7 lxc-attach -n android --clear-env -- "$@" </dev/null; }
[ "$(cat "$pci/vendor"):$(cat "$pci/device")" = 0x17cb:0x1103 ] &&
    [ "$(basename "$(readlink -f "$pci/driver")")" = ath11k_pci ] || fail radio
set -- "$pci"/net/*
[ "$#" = 1 ] && [ -d "$1" ] || fail radio-interface
iface=${1##*/}
case "$iface" in wlp[0-9]*) ;; *) fail original-interface-name ;; esac
[ -z "$(ip -o -4 address show dev "$iface" scope global)" ] || fail existing-lease
[ ! -e /dev/wlan ] && [ ! -d /sys/module/marble_wlan_state ] || fail existing-state-device
owner=$("$bb" timeout -k 1 4 gdbus call --system --dest org.freedesktop.DBus \
    --object-path /org/freedesktop/DBus --method org.freedesktop.DBus.NameHasOwner fi.w1.wpa_supplicant1)
[ "$owner" = '(false,)' ] || fail existing-supplicant
if android /system/bin/lshal list -i 2>/dev/null |
    grep -Eq '^android.hardware.wifi(@|.supplicant@).*::I(Wifi|Supplicant)/default$'; then
    fail existing-android-wifi
fi
target=/proc/$guest/root/dev/marble-wifi-control
[ ! -e "$target" ] || fail existing-payload

stop_role()
{
    child=$1 stamp=$2
    [ -n "$child" ] || return 0
    if [ -r "/proc/$child/stat" ] &&
        [ "$(awk '{print $22}' "/proc/$child/stat")" != "$stamp" ]; then
        cleanup_result=1
        return
    fi
    # Each role has its own session/process group, including nsenter's child
    # in Android's PID namespace. Never signal a generic process name.
    kill -TERM -- "-$child" 2>/dev/null || :
    for _ in $(seq 1 30); do
        if ! kill -0 -- "-$child" 2>/dev/null; then break; fi
        sleep 0.1
    done
    if kill -0 -- "-$child" 2>/dev/null; then
        kill -KILL -- "-$child" 2>/dev/null || :
        cleanup_result=1
    fi
    wait "$child" 2>/dev/null || :
}

cleanup()
{
    cleanup_result=$?
    trap - EXIT HUP INT TERM
    rm -f "$runtime/proof"
    # Let the controller stop IWifi before terminating its supplicant/server.
    stop_role "$controller_pid" "$controller_start"
    stop_role "$supplicant_pid" "$supplicant_start"
    stop_role "$hal_pid" "$hal_start"
    if [ "$attached" = yes ]; then
        lxc-device -n android del /dev/wlan || cleanup_result=1
    fi
    if [ "$loaded" = yes ]; then "$bb" rmmod marble_wlan_state || cleanup_result=1; fi
    if [ "$renamed" = yes ]; then
        if [ -d "$pci/net/wlan0" ]; then
            ip link set wlan0 down || cleanup_result=1
            ip link set wlan0 name "$iface" || cleanup_result=1
        else
            cleanup_result=1
        fi
    fi
    if [ "$payload_created" = yes ] && [ -d "$target" ]; then
        rm -rf -- "$target" || cleanup_result=1
    fi
    printf 'marble_wifi_control=stopped|boot_id=%s|status=%s\n' "$boot" "$cleanup_result"
    exit "$cleanup_result"
}
trap cleanup EXIT
trap 'exit 0' HUP INT TERM

"/usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-wlan-station/initialize-connman-storage.sh"
printf '%s\n' "$boot" > "$runtime/boot-id"
ip link set "$iface" down
ip link set "$iface" name wlan0
renamed=yes
"$bb" insmod "$bundle/marble_wlan_state.ko"
loaded=yes
lxc-device -n android add /dev/wlan
attached=yes
android /system/bin/sh -c '
    test -c /dev/wlan
    chown 1010:1010 /dev/wlan
    chmod 0660 /dev/wlan
    mkdir -p /data/vendor/wifi/wpa/sockets
    chown 1010:1010 /data/vendor/wifi /data/vendor/wifi/wpa /data/vendor/wifi/wpa/sockets
    chmod 0770 /data/vendor/wifi /data/vendor/wifi/wpa /data/vendor/wifi/wpa/sockets
'
android /system/bin/setprop wifi.interface wlan0
mkdir -m 0755 "$target"
payload_created=yes
cp -- "$bundle"/wpa_supplicant "$bundle"/run-android-wifi "$bundle"/enter-android-wifi.sh "$target/"
cp -- "$bb" "$target/busybox"
chown -R 0:0 "$target"
chmod 0755 "$target"/*

setsid "/usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-wlan-station/launch-android-wifi.sh" hal > "$runtime/hal.log" 2>&1 </dev/null &
hal_pid=$!
hal_start=$(awk '{print $22}' "/proc/$hal_pid/stat")
for _ in $(seq 1 16); do
    kill -0 "$hal_pid" 2>/dev/null || fail hal-exited
    if android /system/bin/lshal list -i 2>/dev/null | grep -Fxq 'android.hardware.wifi@1.5::IWifi/default'; then break; fi
    sleep 0.25
done
android /system/bin/lshal list -i 2>/dev/null | grep -Fxq 'android.hardware.wifi@1.5::IWifi/default' || fail hal-registration

setsid "/usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-wlan-station/launch-android-wifi.sh" supplicant > "$runtime/supplicant.log" 2>&1 </dev/null &
supplicant_pid=$!
supplicant_start=$(awk '{print $22}' "/proc/$supplicant_pid/stat")
for _ in $(seq 1 20); do
    kill -0 "$supplicant_pid" 2>/dev/null || fail supplicant-exited
    owner=$("$bb" timeout -k 1 4 gdbus call --system --dest org.freedesktop.DBus \
        --object-path /org/freedesktop/DBus --method org.freedesktop.DBus.NameHasOwner fi.w1.wpa_supplicant1)
    [ "$owner" != '(true,)' ] || break
    sleep 0.25
done
[ "$owner" = '(true,)' ] || fail supplicant-dbus-registration
android /system/bin/lshal list -i 2>/dev/null |
    grep -Fxq 'android.hardware.wifi.supplicant@1.4::ISupplicant/default' || fail supplicant-hidl-registration

setsid "$bundle/wifi-connman-controller" > "$runtime/controller.log" 2>&1 </dev/null &
controller_pid=$!
controller_start=$(awk '{print $22}' "/proc/$controller_pid/stat")
for _ in $(seq 1 20); do
    kill -0 "$controller_pid" 2>/dev/null || fail controller-exited
    grep -Fq 'marble_wifi_connman_controller=ready|' "$runtime/controller.log" && break
    sleep 0.1
done
grep -Fq 'marble_wifi_connman_controller=ready|' "$runtime/controller.log" || fail controller-readiness
printf 'marble_wifi_control=ready|boot_id=%s|backend=android-hidl-dbus|iface=wlan0|network_namespace=host\n' "$boot" > "$runtime/proof"
cat "$runtime/proof"
systemd-notify --pid="$$" --ready
while kill -0 "$hal_pid" 2>/dev/null && kill -0 "$supplicant_pid" 2>/dev/null &&
    kill -0 "$controller_pid" 2>/dev/null; do
    sleep 2
done
fail backend-process-exited
