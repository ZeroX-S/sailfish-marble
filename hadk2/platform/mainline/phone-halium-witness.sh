#!/bin/sh
# Collect the production RAM-stage result over ECM and leave the original boot slot alone.
set -eu

net=/marble-net
busybox=$net/.watchdog/busybox
report=$net/www/halium.log
runtime=/run/marble-halium
persistent_pending=
action=${1:-check}
case "$action" in
    check) exec >"$report" 2>&1 ;;
    stop) [ -f "$net/session-kept" ]; exec >>"$report" 2>&1 ;;
    *) exit 2 ;;
esac
IFS= read -r boot_id < /proc/sys/kernel/random/boot_id
read -r run_id profile board < "$net/mainline-identity"

log_kernel()
{
    printf '<5>%s\n' "$1" > /dev/kmsg || :
    if [ -c /dev/pmsg0 ]; then printf '%s\n' "$1" > /dev/pmsg0 || :; fi
}

finish()
{
    code=$?
    if [ -n "$persistent_pending" ]; then "$busybox" rm -f -- "$persistent_pending" || :; fi
    if [ "$code" -ne 0 ]; then
        printf 'marble_halium_sailfish_systemd=blocked|rc=%s\n' "$code"
        log_kernel "marble_mainline_halium_runtime=blocked|id=$run_id|boot_id=$boot_id|rc=$code"
        /usr/bin/systemctl --no-pager status mount-android.service droid-hal-init.service || :
        [ ! -r "$net/www/mount-android.log" ] || tail -40 "$net/www/mount-android.log"
        [ ! -r "$runtime/lxc.log" ] || cat "$runtime/lxc.log"
    fi
    if [ "$action" = check ] && [ -f "$net/session-kept" ]; then return "$code"; fi
    # Keep the witness available to the USB peer before stopping the session.
    sleep 12
    if [ -s "$net/sidecar-root" ]; then
        /usr/bin/systemctl --no-block reboot
    else
        /usr/bin/systemctl --force --force reboot
    fi
}
trap finish EXIT

stop_and_verify()
{
    if [ "$profile:$board" = physical:marble ] && [ -s "$net/sidecar-root" ]; then
        if [ "$(/usr/bin/systemctl show -p LoadState marble-halium-hwc2-session.service)" = LoadState=loaded ]; then
            "$busybox" timeout -k 2 18 /usr/bin/systemctl stop marble-halium-hwc2-session.service
        fi
        if grep -Fq "|boot_id=$boot_id|" /run/marble-hwc2-session/proof 2>/dev/null; then
            "$busybox" timeout -k 2 18 /usr/bin/systemctl stop start-user-session.service \
                autologin@100000.service user@100000.service mce.service
            if "$busybox" pidof lipstick >/dev/null; then
                printf 'marble_halium_hwc2_shutdown=blocked|reason=lipstick-still-running\n'
                return 1
            fi
            printf 'marble_halium_hwc2_shutdown=ready|boot_id=%s\n' "$boot_id"
        fi
        set --
        for peripheral in camera vibrator; do
            name=marble-halium-$peripheral.service
            if [ "$(/usr/bin/systemctl show -p LoadState "$name")" = LoadState=loaded ]; then
                set -- "$@" "$name"
            fi
        done
        if [ "$#" -ne 0 ]; then
            "$busybox" timeout -k 2 26 /usr/bin/systemctl --job-mode=replace-irreversibly \
                stop "$@"
            for name do
                peripheral=${name#marble-halium-}
                peripheral=${peripheral%.service}
                [ ! -e "/run/marble-halium-$peripheral" ]
                printf 'marble_halium_%s_shutdown=ready|boot_id=%s\n' "$peripheral" "$boot_id"
            done
        fi
    fi
    "$busybox" timeout 55 /usr/bin/systemctl --job-mode=replace-irreversibly \
        stop droid-hal-init.service mount-android.service
    for unit in droid-hal-init.service mount-android.service; do
        state=$(/usr/bin/systemctl show "$unit" -p ActiveState)
        case "$state" in
            ActiveState=inactive) ;;
            ActiveState=failed)
                [ "$action" = stop ]
                [ "$(/usr/bin/systemctl show "$unit" -p MainPID)" = MainPID=0 ]
                /usr/bin/systemctl reset-failed "$unit"
                [ "$(/usr/bin/systemctl show "$unit" -p ActiveState)" = ActiveState=inactive ] ;;
            *) return 1 ;;
        esac
    done
    [ ! -e "$runtime" ]
    for node in binder hwbinder vndbinder; do
        [ ! -e "/dev/$node" ]
        [ ! -L "/dev/$node" ]
    done
    while read -r name original; do
        [ "$(cat "/proc/sys/$name")" = "$original" ]
    done < /run/marble-halium-qemu-sysctls
    (cd /var/lib/lxc/android && sha256sum -c /etc/marble-halium/images.sha256)
    printf 'marble_halium_sailfish_systemd=ready|vendor=real|rollback=verified\n'
}

if [ "$action" = stop ]; then
    if [ -f "$net/watchdog-expired" ]; then
        message="marble_mainline_halium_watchdog=expired|id=$run_id|boot_id=$boot_id|phase=sailfish-systemd"
        printf '%s\n' "$message"
        log_kernel "$message"
    fi
    printf 'marble_mainline_halium_development=stopping|id=%s|boot_id=%s\n' "$run_id" "$boot_id"
    stop_and_verify
    log_kernel "marble_mainline_halium_development=stopped|id=$run_id|boot_id=$boot_id|rollback=verified"
    exit 0
fi

printf 'marble_halium_witness=starting|boot_id=%s\n' "$boot_id"

android()
{
    "$busybox" timeout 2 /usr/bin/lxc-attach --clear-env -n android -- "$@" </dev/null
}

[ "$(readlink /proc/1/exe)" = /usr/lib/systemd/systemd ]
grep -Fxq 'ID=sailfishos' /etc/sailfish-release
grep -Fxq 'VERSION_ID=5.3.0.26' /etc/sailfish-release
[ "$(uname -r)" = 7.2.8 ]
case "$profile:$board" in
    physical:marble|qemu-virtio:other) ;;
    *) exit 1 ;;
esac
printf 'marble_halium_sailfish_identity=ready|os=Sailfish-5.3.0.26|pid1=systemd\n'
printf 'marble_mainline_halium_identity=ready|id=%s|boot_id=%s|profile=%s|board=%s|kernel=7.2.8\n' \
    "$run_id" "$boot_id" "$profile" "$board"

for unit in mount-android.service droid-hal-init.service; do
    /usr/bin/systemctl is-active --quiet "$unit"
done
[ -S /dev/socket/property_service ]
awk '$5 == "/run/marble-halium/root/vendor" && $6 ~ /^ro(,|$)/ { found = 1 }
     END { exit !found }' /proc/self/mountinfo
grep -Fxq 'ro.product.vendor.device=marble' "$runtime/root/vendor/build.prop"
grep -Eqx 'ro\.(vendor\.build\.version\.sdk|vndk\.version)=32' "$runtime/root/vendor/build.prop"
awk '$5 == "/run/marble-halium/binderfs" && / - binder / { found = 1 }
     END { exit !found }' /proc/self/mountinfo
for node in binder hwbinder vndbinder; do
    [ -c "/dev/$node" ]
    [ "$(readlink "/dev/$node")" = "$runtime/binderfs/$node" ]
done

attempt=0
while :; do
    api=$(android /system/bin/getprop ro.build.version.sdk || :)
    [ "$api" != 32 ] || break
    attempt=$((attempt + 1))
    [ "$attempt" -lt 20 ] || exit 1
    sleep 1
done
printf 'marble_halium_sailfish_android_api=32\n'

binder_count()
{
    for manager in servicemanager hwservicemanager vndservicemanager; do
        [ "$(android /system/bin/getprop "init.svc.$manager")" = running ] || return 1
    done
    services=$(android /system/bin/service list) || return 1
    count=$(printf '%s\n' "$services" | sed -n 's/^Found \([1-9][0-9]*\) services:$/\1/p')
    [ -n "$count" ] || return 1
    printf '%s\n' "$count"
}

read -r uptime _ < /proc/uptime
binder_deadline=$((${uptime%%.*} + 45))
until service_count=$(binder_count); do
    read -r uptime _ < /proc/uptime
    if [ "${uptime%%.*}" -ge "$binder_deadline" ]; then
        printf 'marble_mainline_halium_binder=blocked|reason=services-not-ready\n'
        exit 1
    fi
    sleep 1
done
printf 'marble_mainline_halium_binder=ready|mode=binderfs|services=%s\n' "$service_count"

if [ -f "$net/persistent-boot" ]; then
    [ "$profile:$board" = physical:marble ] && [ -s "$net/sidecar-root" ]
    findmnt -nr -o SOURCE,FSTYPE,OPTIONS --mountpoint / | grep -Eq '^/dev/loop[0-9]+ ext4 rw,'
    findmnt -nr -o SOURCE,FSTYPE,OPTIONS --mountpoint /home | grep -Eq '^/dev/loop[0-9]+ ext4 rw,'
    session_ready=no
    for _ in $(seq 1 150); do
        exited=$(/usr/bin/systemctl show -p ExecMainExitTimestampMonotonic --value marble-halium-hwc2-session.service)
        if [ "${exited:-0}" -gt 0 ] &&
            [ "$(/usr/bin/systemctl show -p Result --value marble-halium-hwc2-session.service)" = success ] &&
            [ -S /run/display/wayland-0 ] && "$busybox" pidof lipstick >/dev/null &&
            grep -Fq "|boot_id=$boot_id|" /run/marble-hwc2-session/proof; then
            session_ready=yes
            break
        fi
        sleep 1
    done
    [ "$session_ready" = yes ]
    state=/var/lib/marble-halium/persistent-boot
    mkdir -p "${state%/*}"
    persistent_pending=$(mktemp "${state%/*}/.persistent-boot.XXXXXXXX")
    printf 'boot_id=%s\nkernel=7.2.8\nandroid_api=32\n' "$boot_id" > "$persistent_pending"
    "$busybox" sync "$persistent_pending"
    mv "$persistent_pending" "$state"
    persistent_pending=
    "$busybox" sync "${state%/*}"
    touch "$net/persistent-ready"
    message="marble_halium_persistent_runtime=ready|boot_id=$boot_id|session=stock-hwc2|storage=ufs"
    printf '%s\n' "$message"
    log_kernel "$message"
fi

if [ -f "$net/session-kept" ]; then
    message="marble_mainline_halium_development=halium-ready|id=$run_id|boot_id=$boot_id|board=$board|kernel=7.2.8|binder_services=$service_count"
    printf '%s\n' "$message"
    log_kernel "$message"
    exit 0
fi

stop_and_verify
log_kernel "marble_mainline_halium_runtime=ready|id=$run_id|boot_id=$boot_id|board=$board|binder_services=$service_count"
