#!/bin/sh
set -eu

boot=$1
bb=/marble-net/.watchdog/busybox
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]
[ "$(cat /marble-net/mainline-identity)" = '7b02612010000053 physical marble' ]
android() { "$bb" timeout -k 2 6 lxc-attach -n android --clear-env -- "$@" </dev/null; }
service=gnss_service
endpoint=android.hardware.gnss.IGnss/default
vendor_endpoint=vendor.qti.gnss.ILocAidlGnss/default
guest=$(lxc-info -n android -pH)
root=/proc/$guest/root
[ -x "$root/vendor/bin/hw/android.hardware.gnss-aidl-service-qti" ]
grep -Fxq "service $service /vendor/bin/hw/android.hardware.gnss-aidl-service-qti" \
    "$root/vendor/etc/init/android.hardware.gnss-aidl-service-qti.rc"
case "$(android /system/bin/getprop "init.svc.$service")" in ''|stopped) ;; *) exit 2 ;; esac
client_dir=
geoclue_override=
geo_started=0
gnss_started=0
gnss_launch=
gnss_unit=
location_unit=
location_stage=
created_mountpoints=
geoclue_unit=geoclue-providers-hybris.service
location_config=/var/lib/location/location.conf
gps_power_before=
location_test_sha=
owner_session()
{
    runuser -u defaultuser -- env "XDG_RUNTIME_DIR=$runtime" \
        "DBUS_SESSION_BUS_ADDRESS=unix:path=$runtime/dbus/user_bus_socket" "$@"
}
get_gps_power()
{
    owner_session dbus-send --system --print-reply --reply-timeout=2500 --dest=net.connman \
        /net/connman/technology/gps net.connman.Technology.GetProperties |
        awk '/string "Powered"/ {getline; print $NF}'
}
set_gps_power()
{
    owner_session dbus-send --system --print-reply --reply-timeout=3000 --dest=net.connman \
        /net/connman/technology/gps net.connman.Technology.SetProperty string:Powered "variant:boolean:$1" >/dev/null
}
write_location_settings()
{
    temp=$(mktemp "${location_config%/*}/.marble-location.XXXXXXXX") || return 1
    if cp -p "$location_config" "$temp" && cat "$1" > "$temp" && mv "$temp" "$location_config"; then
        return 0
    fi
    rm -f "$temp"
    return 1
}
cleanup()
{
    rc=$?
    trap - EXIT HUP INT TERM
    if [ "$geo_started" = 1 ]; then
        owner_session systemctl --user stop "$geoclue_unit" || rc=1
    fi
    if [ -n "$geoclue_override" ]; then
        owner_session unlink "$geoclue_override" || rc=1
        owner_session systemctl --user daemon-reload || rc=1
    fi
    if [ "$gps_power_before" = false ]; then
        set_gps_power false && [ "$(get_gps_power)" = false ] || rc=1
    fi
    if [ -n "$location_test_sha" ]; then
        if printf '%s  %s\n' "$location_test_sha" "$location_config" | sha256sum -c - >/dev/null &&
            write_location_settings "$PWD/location-original.conf" &&
            cmp -s "$PWD/location-original.conf" "$location_config"; then
            printf '%s\n' 'marble_halium_geoclue_settings=restored'
        else
            printf '%s\n' 'marble_halium_geoclue_settings=blocked|reason=location-config-changed' >&2
            rc=1
        fi
    fi
    if [ -n "$client_dir" ]; then
        rm -f "$client_dir/probe-geoclue-client" "$client_dir/geoclue-gnss-hidl-discovery.so"
        rmdir "$client_dir" || rc=1
    fi
    if [ -n "$gnss_unit" ]; then
        case "$(systemctl show -p LoadState --value "$gnss_unit")" in
            not-found) ;;
            *) "$bb" timeout -k 2 12 systemctl stop "$gnss_unit" || rc=1 ;;
        esac
        if [ "$rc" != 0 ]; then
            journalctl -b -u "$gnss_unit" -n 24 --no-pager -o cat |
                grep -iE 'linker|failed|error|service|abort|exception' |
                grep -viE 'latitude|longitude|coordinates|subscriber' || :
        fi
    elif [ "$gnss_started" = 1 ]; then
        android /system/bin/setprop ctl.stop "$service" || rc=1
        for _ in $(seq 1 6); do
            [ "$(android /system/bin/getprop "init.svc.$service")" != stopped ] || break
            sleep 1
        done
        [ "$(android /system/bin/getprop "init.svc.$service")" = stopped ] || rc=1
    fi
    if [ -n "$location_unit" ] && [ "$(systemctl show -p LoadState --value "$location_unit")" != not-found ]; then
        "$bb" timeout -k 2 12 systemctl stop "$location_unit" || rc=1
    fi
    if [ -n "$location_stage" ]; then
        rm -r -- "$location_stage" || rc=1
        for path in $created_mountpoints; do
            rmdir "$root/$path" || rc=1
        done
    elif [ -n "$gnss_launch" ]; then
        rm -f "$gnss_launch"
    fi
    if [ "$rc" = 0 ]; then
        printf 'marble_halium_gnss_cleanup=ready|boot_id=%s\n' "$boot"
    fi
    exit "$rc"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
if [ -x ./run-gnss-with-qrtr ]; then
    [ "$(readlink /proc/1/ns/net)" != "$(readlink "/proc/$guest/ns/net")" ]
    [ "$(readlink /proc/1/ns/user)" = "$(readlink "/proc/$guest/ns/user")" ]
    [ "$(android /system/bin/id -u gps)" = 1021 ]
    for pair in system:1000 gps:1021 radio:1001 vendor_qti_diag:2901; do
        [ "$(android /system/bin/id -g "${pair%:*}")" = "${pair#*:}" ]
    done
    if [ -f ./enable-geoclue-gps ]; then
        [ -x "$root/vendor/bin/loc_launcher" ] && [ ! -L "$root/vendor/bin/loc_launcher" ]
        grep -Fxq 'service loc_launcher /vendor/bin/loc_launcher' "$root"/vendor/etc/init/*.rc
        case "$(android /system/bin/getprop init.svc.loc_launcher)" in ''|stopped) ;; *) exit 2 ;; esac
        awk '$5 == "/data" && / - tmpfs / {ok=1} END {exit !ok}' "/proc/$guest/mountinfo"
        location_stage=$(mktemp -d "$root/dev/.marble-gnss.XXXXXXXX")
        chmod 0755 "$location_stage"
        gnss_launch=$location_stage/launch
        for path in dev/socket/location data/vendor/location; do
            [ ! -L "$root/$path" ]
            if [ ! -d "$root/$path" ]; then
                mkdir -m 0755 "$root/$path"
                created_mountpoints="$created_mountpoints $path"
            fi
        done
        for path in socket socket/mq socket/xtra socket/ehub socket/dgnss data data/mq data/xtwifi; do
            install -d -m 0770 -o 1021 -g 1021 "$location_stage/$path"
        done
    else
        gnss_launch=$(mktemp "$root/dev/.marble-gnss.XXXXXXXX")
    fi
    install -m 0755 ./run-gnss-with-qrtr "$gnss_launch"
    suffix=${location_stage:-$gnss_launch}
    gnss_unit=marble-halium-gnss-${suffix##*.}.service
    set -- "${gnss_launch#"$root"}"
    if [ -n "$location_stage" ]; then
        set -- "$@" "${location_stage#"$root"}"
        location_unit=marble-halium-loc-launcher-${suffix##*.}.service
        systemd-run --no-block --collect --unit="$location_unit" --property=RuntimeMaxSec=145 \
            /usr/bin/nsenter --target "$guest" --mount --pid --root --wd -- "$@" location
        loc_pid=
        for _ in $(seq 1 12); do
            cg=$(systemctl show -p ControlGroup --value "$location_unit")
            if [ -n "$cg" ]; then
                for pid in $(pidof loc_launcher || :); do
                    if awk -F: -v cg="$cg" '$3 == cg {ok=1} END {exit !ok}' "/proc/$pid/cgroup"; then
                        loc_pid=$pid
                        break
                    fi
                done
            fi
            [ -z "$loc_pid" ] || break
            sleep 1
        done
        [ -n "$loc_pid" ]
        grep -Eq '^Uid:[[:space:]]+1021[[:space:]]+1021[[:space:]]+1021[[:space:]]+1021$' "/proc/$loc_pid/status"
        grep -Eq '^Seccomp:[[:space:]]+2$' "/proc/$loc_pid/status"
        printf 'marble_halium_location_launcher=ready|pid=%s|state=private\n' "$loc_pid"
    fi
    systemd-run --no-block --collect --unit="$gnss_unit" --property=RuntimeMaxSec=135 \
        /usr/bin/nsenter --target "$guest" --mount --pid --root --wd -- "$@"
else
    gnss_started=1
    android /system/bin/setprop ctl.start "$service"
fi
for _ in $(seq 1 12); do
    if android /system/bin/service check "$endpoint" | grep -Fq ': found'; then break; fi
    sleep 1
done
if ! android /system/bin/service check "$endpoint" | grep -F ': found'; then
    android /system/bin/getprop "init.svc.$service"
    android /system/bin/logcat -b all -d -t 7000 | grep -Ei 'gnss_service|linker.*gnss|AServiceManager_addService.*gnss|loc.*(qrtr|qmi_client)' |
        grep -viE 'latitude|longitude|msisdn|subscriber|phone.number' |
        sed -E 's/([[:digit:]]){7,}/<redacted>/g' | tail -26 || :
    printf '%s\n' 'marble_halium_gnss=blocked|reason=aidl-registration'
    exit 1
fi
if [ -n "$gnss_unit" ]; then
    cg=$(systemctl show -p ControlGroup --value "$gnss_unit")
    [ -n "$cg" ] && systemctl is-active --quiet "$gnss_unit"
    pid=
    for candidate in $(pidof android.hardware.gnss-aidl-service-qti || :); do
        if awk -F: -v cg="$cg" '$3 == cg {ok=1} END {exit !ok}' "/proc/$candidate/cgroup"; then
            pid=$candidate
            break
        fi
    done
    [ -n "$pid" ]
    grep -Eq '^Uid:[[:space:]]+1021[[:space:]]+1021[[:space:]]+1021[[:space:]]+1021$' "/proc/$pid/status"
    grep -Eq '^NoNewPrivs:[[:space:]]+1$' "/proc/$pid/status"
    grep -Eq '^Seccomp:[[:space:]]+2$' "/proc/$pid/status"
    [ "$(readlink "/proc/$pid/ns/net")" = "$(readlink /proc/1/ns/net)" ]
    printf 'marble_halium_gnss_qrtr=ready|pid=%s|seccomp=filter\n' "$pid"
fi
if android /system/bin/service check "$vendor_endpoint" | grep -Fq ': found'; then
    printf '%s\n' 'marble_halium_gnss_vendor_extension=present'
else
    printf '%s\n' 'marble_halium_gnss_vendor_extension=absent'
fi
# Android stable AIDL reserves this transaction for getInterfaceVersion.
android /system/bin/service call "$endpoint" 16777215 | grep -E 'Result: Parcel\(00000000 [[:xdigit:]]{8}'
printf 'marble_halium_gnss=ready|boot_id=%s|scope=stock-aidl-version\n' "$boot"
if [ -x ./probe-geoclue-client ]; then
    runtime=/run/user/$(id -u defaultuser)
    [ -S "$runtime/dbus/user_bus_socket" ]
    client_dir=$(mktemp -d /run/marble-geoclue-client.XXXXXXXX)
    chmod 0755 "$client_dir"
    install -m 0755 ./probe-geoclue-client "$client_dir/probe-geoclue-client"
    if ! owner_session systemctl --user is-active --quiet "$geoclue_unit"; then geo_started=1; fi
    client_mode=--observe
    if [ -f ./enable-geoclue-gps ]; then
        [ "$geo_started" = 1 ] && [ -f "$location_config" ] && [ ! -L "$location_config" ]
        # The Android 12.1 AIDL service does not implement positioning methods.
        # Use the same stock process's full HIDL interface for GeoClue.
        hwbinder_service='android.hardware.gnss@2.1::IGnss/default'
        for _ in $(seq 1 12); do
            if android /system/bin/lshal -i --types=b 2>/dev/null | grep -Fxq "$hwbinder_service"; then break; fi
            sleep 1
        done
        android /system/bin/lshal -i --types=b 2>/dev/null | grep -Fx "$hwbinder_service"
        override_dir="$runtime/systemd/user/$geoclue_unit.d"
        owner_session mkdir -p "$override_dir"
        override_path="$override_dir/95-marble-test-hidl.conf"
        [ ! -e "$override_path" ] && [ ! -L "$override_path" ]
        install -m 0644 ./geoclue-gnss-hidl-discovery.so "$client_dir/"
        printf '%s\n' '[Service]' 'Environment=GEOCLUE_HYBRIS_DISABLE_AIDL=1' \
            "Environment=LD_PRELOAD=$client_dir/geoclue-gnss-hidl-discovery.so" |
            owner_session sh -c 'set -C; cat > "$1"' sh "$override_path"
        geoclue_override=$override_path
        owner_session systemctl --user daemon-reload
        owner_session systemctl --user show -p Environment "$geoclue_unit" |
            grep -Fq 'GEOCLUE_HYBRIS_DISABLE_AIDL=1'
        printf '%s\n' 'marble_halium_geoclue_backend=hidl-2.1'
        cp "$location_config" ./location-original.conf
        awk '
            /^\[location\]$/ {
                section=1; found=1
                print
                print "enabled=true"
                print "hybris\\enabled=false"
                print "hybris\\online_enabled=false"
                next
            }
            /^\[/ {section=0}
            section && /^(enabled|hybris\\(enabled|online_enabled))=/ {next}
            {print}
            END {exit !found}
        ' ./location-original.conf > ./location-test.conf
        write_location_settings ./location-test.conf
        location_test_sha=$(sha256sum ./location-test.conf | awk '{print $1}')
        gps_power_before=$(get_gps_power)
        case "$gps_power_before" in true) ;; false) set_gps_power true ;; *) exit 2 ;; esac
        [ "$(get_gps_power)" = true ]
        client_mode=--fix
    fi
    owner_session "$client_dir/probe-geoclue-client" "$client_mode"
    owner_session systemctl --user is-active --quiet "$geoclue_unit"
    printf 'marble_halium_geoclue=ready|boot_id=%s|scope=user-session-provider\n' "$boot"
fi
