#!/bin/sh
# PID 1 in the matched-kernel fixture. No board devices or network are attached.
set -eu
PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH

finish() {
    rc=$?
    printf 'volte_stock_audit_rc=%s\n' "$rc"
    /qemu-poweroff
}
trap finish 0

mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t tmpfs tmpfs /run
printf 'volte_kernel=%s\n' "$(uname -r)"
for pair in system:sdb system_ext:sdc vendor:sdd firmware_mnt:sde dsp:sdf; do
    name=${pair%:*}
    disk=/dev/${pair#*:}
    for attempt in 1 2 3 4 5; do
        [ ! -b "$disk" ] || break
        sleep 1
    done
    dest=/mnt/marble-hal/$name
    mkdir -p "$dest"
    if [ "$name" = firmware_mnt ]; then
        mount -t vfat -o ro,nodev,nosuid,noexec "$disk" "$dest"
    else
        mount -t ext4 -o ro,noload "$disk" "$dest"
    fi
done
modprobe qrtr
test ! -e /dev/wwan_ioctl
test ! -e /dev/block/by-name

runtime=/run/marble-p3-hal
libexec=/usr/libexec/marble-modem
ims=/usr/libexec/marble-volte-v1
mkdir -m 0700 "$runtime"
if [ -x "$ims/radio-properties-ims" ]; then
    mount --bind /usr/share/marble-volte-v1/hidl-services "$libexec/hidl-services"
    mount --bind "$ims/radio-properties-ims" "$libexec/radio-properties"
fi
"$libexec/hal-state" start
"$libexec/radio-properties" "$runtime/properties" "$runtime/socket/property_service" > /run/properties.log 2>&1 &
/qemu-logd "$runtime/socket/logdw" > /run/android.log &
for attempt in 1 2 3 4 5; do
    [ ! -S "$runtime/socket/property_service" ] || break
    sleep 1
done
test -S "$runtime/socket/property_service"
unshare --mount --pid --fork --kill-child=SIGKILL "$libexec/run-hal" > /run/hal.log 2>&1 &
hal=$!
attempt=0
while [ "$attempt" -lt 55 ]; do
    [ ! -e "$runtime/endpoints-ready" ] || break
    if ! kill -0 "$hal"; then cat /run/hal.log; exit 1; fi
    attempt=$((attempt + 1))
    sleep 1
done
cat /run/hal.log
test -e "$runtime/endpoints-ready"
grep -Fx 'android.hardware.radio@1.6::IRadio/slot1' "$runtime/instances"
grep -Fx 'android.hardware.radio@1.6::IRadio/slot2' "$runtime/instances"
if grep -F '::IImsRadio/' "$runtime/instances"; then exit 1; fi
echo 'volte_stock_hidl_ims=absent'
test -e /dev/binder || : > /dev/binder
mount --bind "$runtime/binderfs/binder" /dev/binder
cp "$libexec/gbinder.conf" /etc/gbinder.conf
binder-list -d /dev/binder > /run/aidl
grep -Fx 'vendor.qti.hardware.radio.ims.IImsRadio/imsradio0' /run/aidl
grep -Fx 'vendor.qti.hardware.radio.ims.IImsRadio/imsradio1' /run/aidl
/qemu-radio-mock --probe-stock
found=no
for cmdline in /proc/[0-9]*/cmdline; do
    if (tr '\000' '\n' < "$cmdline") 2>/dev/null | grep -Fxq '/vendor/bin/netmgrd'; then
        found=yes
        break
    fi
done
test "$found" = yes
printf 'volte_stock_netmgr_running=yes\n'
if [ -S "$runtime/socket/netmgr/netmgr_connect_socket" ]; then
    stat -c 'volte_stock_netmgr_socket=%u:%g:%a' "$runtime/socket/netmgr/netmgr_connect_socket"
else
    echo 'volte_stock_netmgr_socket=absent'
fi
grep -E 'NETMGR|DSI.*(fail|ready)' /run/android.log | head -20
test ! -e /sys/class/net/rmnet_ipa0
echo 'volte_stock_aidl_ims=present|board_ipa=absent'

if [ -x "$ims/enter-ims" ]; then
    "$ims/run-ims-trial" "$hal" &
    trial=$!
    test -e /dev/hwbinder || : > /dev/hwbinder
    mount --bind "$runtime/binderfs/hwbinder" /dev/hwbinder
    attempt=0
    while [ "$attempt" -lt 15 ]; do
        binder-list -d /dev/hwbinder > /run/ims-hidl
        if grep -Fxq 'vendor.qti.imsrtpservice@3.0::IRTPService/imsrtpservice' /run/ims-hidl; then
            break
        fi
        kill -0 "$trial" 2>/dev/null || break
        attempt=$((attempt + 1))
        sleep 1
    done
    grep -Ei 'imsdaemon|imsrtp|ims_datad|vendor\.ims\.|ims_rtp' /run/android.log | tail -60
    grep -E 'name=vendor\.ims\.' /run/properties.log || :
    test "$(stat -c '%u:%g:%a' "$runtime/socket/ims_datad")" = 1000:1001:660
    grep -Fx 'vendor.qti.ims.callinfo@1.0::IService/default' /run/ims-hidl
    grep -Fx 'vendor.qti.ims.factory@2.2::IImsFactory/default' /run/ims-hidl
    grep -Fx 'vendor.qti.imsrtpservice@3.0::IRTPService/imsrtpservice' /run/ims-hidl
    kill -0 "$trial"
    echo 'volte_stock_ims_trial=running|socket=1000:1001:660'
    kill "$trial"
    wait "$trial"
fi
