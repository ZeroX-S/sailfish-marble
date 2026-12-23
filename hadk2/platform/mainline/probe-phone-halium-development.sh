#!/bin/sh
# Run over pinned SSH inside the temporary development boot.
set -eu

if [ "$#" -lt 4 ] || [ "$#" -gt 5 ]; then
    printf 'Usage: %s RUN_ID BOOT_ID ARM32_FIXTURE SHA256 [--rerun-self-test]\n' "$0" >&2
    exit 2
fi
expected_run=$1
expected_boot=$2
fixture=$3
fixture_sha=$4
mode=${5:-observe}
case "$mode" in observe|--rerun-self-test) ;; *) exit 2 ;; esac

net=/marble-net
web=$net/www
runtime=/run/marble-halium
bb=$net/.watchdog/busybox

blocked()
{
    printf 'marble_halium_development_probe=blocked|reason=%s\n' "$1"
    exit 1
}

[ -f "$net/session-kept" ] && [ -x "$bb" ] && [ -r "$net/mainline-identity" ] || blocked expected-development-boot
read -r run profile board < "$net/mainline-identity"
IFS= read -r boot < /proc/sys/kernel/random/boot_id
[ "$run" = "$expected_run" ] && [ "$boot" = "$expected_boot" ] || blocked boot-identity
case "$profile:$board" in physical:marble|qemu-virtio:other) ;; *) blocked board-identity ;; esac
if [ "$profile" = physical ]; then
    compatible=/sys/firmware/devicetree/base/compatible
    [ -r "$compatible" ] || blocked device-tree-identity
    tr '\000' '\n' < "$compatible" | grep -Fxq xiaomi,marble || blocked device-tree-identity
fi
[ "$(uname -r)" = 7.2.8 ] && [ "$(cat /proc/1/comm)" = systemd ] || blocked kernel-or-pid1
grep -Fxq 'ID=sailfishos' /etc/sailfish-release || blocked sailfish-release
grep -Fxq 'VERSION_ID=5.3.0.26' /etc/sailfish-release || blocked sailfish-release
printf 'marble_halium_development_identity=ready|id=%s|boot_id=%s|profile=%s|board=%s|kernel=7.2.8\n' "$run" "$boot" "$profile" "$board"

aarch32_mask=unavailable
if [ -r /sys/devices/system/cpu/aarch32_el0 ]; then
    aarch32_mask=$(cat /sys/devices/system/cpu/aarch32_el0)
fi
opt_in=no
IFS= read -r cmdline < /proc/cmdline
case " $cmdline " in *' allow_mismatched_32bit_el0 '*) opt_in=yes ;; esac
printf 'marble_halium_aarch32_policy|online=%s|aarch32_el0=%s|allow_mismatched_32bit_el0=%s\n' \
    "$(cat /sys/devices/system/cpu/online)" "${aarch32_mask:-empty}" "$opt_in"
awk '$1 == "Cpus_allowed_list:" {print "ssh_cpu_affinity=" $2}' /proc/self/status
[ -f "$fixture" ] && [ -x "$fixture" ] || blocked missing-arm32-fixture
fixture_size=$("$bb" stat -c %s "$fixture")
[ "$fixture_size" -gt 0 ] && [ "$fixture_size" -le 4096 ] || blocked arm32-fixture-size
fixture_actual=$(sha256sum -- "$fixture")
[ "${fixture_actual%% *}" = "$fixture_sha" ] || blocked arm32-fixture-digest
fixture_status=0
"$bb" timeout 2 "$fixture" || fixture_status=$?
printf 'marble_halium_aarch32_exec|expected=42|actual=%s\n' "$fixture_status"

for unit in mount-android.service droid-hal-init.service; do
    "$bb" timeout 2 /usr/bin/systemctl show -p Id -p ActiveState -p Result -p MainPID "$unit" || :
done
for logfile in mount-android.log droid-hal-init.log; do
    if [ -r "$web/$logfile" ]; then "$bb" tail -n 6 "$web/$logfile"; fi
done
if [ -r "$net/android-kmsg/capture" ]; then
    grep -E 'boringssl_self_test32|reboot_on_failure|Exec format error' "$net/android-kmsg/capture" | "$bb" tail -n 14
fi
if [ -r "$web/diagnostic-kernel.log" ]; then
    grep -Ei 'aarch32|32-bit EL0|adreno|a730|goodix|msm.*drm|gmu|DSI' "$web/diagnostic-kernel.log" | "$bb" tail -n 18
fi

[ "$fixture_status" = 42 ] || blocked kernel-aarch32-exec
if [ "$profile" = physical ]; then
    [ "$opt_in" = yes ] || blocked physical-aarch32-bootarg
    printf '%s\n' "$aarch32_mask" | grep -Eq '^[0-9]+([,-][0-9]+)*$' || blocked physical-aarch32-cpumask
fi
"$bb" timeout 2 /usr/bin/systemctl is-active --quiet mount-android.service || blocked android-mount
"$bb" timeout 2 /usr/bin/systemctl is-active --quiet droid-hal-init.service || blocked android-init

awk '$5 == "/run/marble-halium/root/vendor" && $6 ~ /^ro(,|$)/ { found = 1 }
     END { exit !found }' /proc/self/mountinfo || blocked vendor-readonly
grep -Fxq 'ro.product.vendor.device=marble' "$runtime/root/vendor/build.prop" || blocked vendor-device
grep -Eqx 'ro\.(vendor\.build\.version\.sdk|vndk\.version)=32' "$runtime/root/vendor/build.prop" || blocked vendor-api
awk '$5 == "/run/marble-halium/binderfs" && / - binder / { found = 1 }
     END { exit !found }' /proc/self/mountinfo || blocked binderfs-mount
for node in binder hwbinder vndbinder; do
    [ -c "/dev/$node" ] && [ "$(readlink "/dev/$node")" = "$runtime/binderfs/$node" ] || blocked "binderfs-$node"
done
[ -S /dev/socket/property_service ] || blocked android-property-socket
android_pid=$("$bb" timeout 2 /usr/bin/lxc-info -n android -pH) || blocked android-container-pid
case "$android_pid" in ''|*[!0-9]*|0|1) blocked android-container-pid ;; esac
[ -r "/proc/$android_pid/status" ] || blocked android-container-pid
awk '$1 == "Cpus_allowed_list:" {print "android_init_cpu_affinity=" $2}' "/proc/$android_pid/status"

android()
{
    deadline=$1
    shift
    "$bb" timeout "$deadline" /usr/bin/lxc-attach --clear-env -n android -- "$@" </dev/null
}

android_mounts=$(android 8 /system/bin/cat /proc/self/mountinfo) || blocked android-mountinfo
printf '%s\n' "$android_mounts" | awk '
    $5 == "/data" && $6 ~ /^rw(,|$)/ {
        for (i=7; i<=NF; i++) {
            if ($i != "-") continue
            if ($(i+1) == "tmpfs" && $(i+3) ~ /^rw(,|$)/) writable = 1
            break
        }
    }
    END { exit !writable }
' || blocked android-userdata-writable-tmpfs
if grep -Eq '  odm\.img$' /etc/marble-halium/images.sha256; then
    printf '%s\n' "$android_mounts" | awk '
        $5 == "/odm" && $6 ~ /^ro(,|$)/ { readonly = 1 }
        END { exit !readonly }
    ' || blocked android-odm-readonly
    android 5 /system/bin/sh -c '[ -r /odm/etc/vintf/manifest_marble.xml ]' ||
        blocked android-odm-marble-manifest
    printf 'marble_halium_android_odm=ready|mount=read-only|manifest=marble\n'
fi
data_probe=$(cat <<'ANDROID'
set -eu
directory=$(/system/bin/mktemp -d /data/.marble-development.XXXXXXXX)
file=$directory/payload
cleanup()
{
    /system/bin/rm -f "$file"
    /system/bin/rmdir "$directory"
}
trap cleanup EXIT
printf '%s\n' "$1" > "$file"
[ "$(/system/bin/cat "$file")" = "$1" ]
cleanup
[ ! -e "$directory" ]
trap - EXIT
ANDROID
)
android 8 /system/bin/sh -c "$data_probe" marble-userdata "$boot" || blocked "android-userdata-roundtrip|rc=$?"
printf 'marble_halium_android_userdata=ready|filesystem=tmpfs|readback=verified|cleanup=verified\n'

properties=$(android 8 /system/bin/getprop) || blocked "android-property-query|rc=$?"
android_property()
{
    printf '%s\n' "$properties" | awk -v key="$1" '
        { prefix = "[" key "]: [" }
        index($0, prefix) == 1 { print substr($0, length(prefix)+1, length($0)-length(prefix)-1); exit }
    '
}
api=$(android_property ro.build.version.sdk)
abilist32=$(android_property ro.product.cpu.abilist32)
self_test_boottime=$(android_property ro.boottime.boringssl_self_test32)
printf 'android_api=%s\nandroid_abilist32=%s\nandroid_self_test32_boottime=%s\nandroid_self_test_apex32_boottime=%s\n' \
    "$api" "$abilist32" "$self_test_boottime" "$(android_property ro.boottime.boringssl_self_test_apex32)"
printf 'android_hardware_sku=%s\nandroid_vendor_sku=%s\n' \
    "$(android_property ro.boot.product.hardware.sku)" "$(android_property ro.boot.product.vendor.sku)"
[ "$api" = 32 ] || blocked android-api32
printf '%s\n' "$abilist32" | grep -Eq '^armeabi(-v7a)?(,|$)' || blocked android-abilist32
printf '%s\n' "$self_test_boottime" | grep -Eq '^[1-9][0-9]*$' || blocked android-self-test32-boot
for manager in servicemanager hwservicemanager vndservicemanager; do
    manager_state=$(android_property "init.svc.$manager")
    printf 'android_%s=%s\n' "$manager" "$manager_state"
    [ "$manager_state" = running ] || blocked "android-$manager"
done
if [ "$mode" = --rerun-self-test ]; then
    android 8 /system/bin/boringssl_self_test32 || blocked "android-self-test32-rerun|rc=$?"
    printf 'android_self_test32_rerun=0\n'
fi
service_report=$(android 10 /system/bin/service list) || blocked "android-binder-transaction|rc=$?"
printf '%s\n' "$service_report"
services=$(printf '%s\n' "$service_report" | sed -n 's/^Found \([1-9][0-9]*\) services:$/\1/p')
[ -n "$services" ] || blocked android-binder-transaction
vendor_report=$(android 10 /vendor/bin/vndservice list) || blocked android-vendor-binder-transaction
printf '%s\n' "$vendor_report"
vendor_services=$(printf '%s\n' "$vendor_report" | sed -n 's/^Found \([1-9][0-9]*\) services:$/\1/p')
[ -n "$vendor_services" ] || blocked android-vendor-binder-transaction
printf 'marble_halium_development_probe=ready|id=%s|boot_id=%s|board=%s|aarch32=executed|api=32|binder_services=%s|vendor_binder_services=%s\n' \
    "$run" "$boot" "$board" "$services" "$vendor_services"
