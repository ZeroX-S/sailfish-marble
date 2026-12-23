#!/bin/sh
set -eu

boot=$1
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]
systemctl is-active --quiet ofono.service
ofono_pid=$(systemctl show -p MainPID --value ofono.service)
grep -Fq '/usr/lib64/ofono/plugins/binderplugin.so' "/proc/$ofono_pid/maps"
grep -Fq '/usr/lib64/libgbinder-radio.so' "/proc/$ofono_pid/maps"

call() {
    dbus-send --system --print-reply --reply-timeout=3000 --dest=org.ofono "$@"
}
list_modems() {
    call / org.ofono.Manager.GetModems | awk -F'"' '
        /^[[:space:]]*object path "\/[[:alnum:]_]+"/ {print $2}
    ' | sort -u
}

for _ in $(seq 1 20); do
    modems=$(list_modems)
    count=$(printf '%s\n' "$modems" | awk 'NF {n++} END {print n+0}')
    [ "$count" -ne 2 ] || break
    sleep 1
done
if [ "$count" -ne 2 ]; then
    printf 'marble_halium_ofono=blocked|modems=%s|reason=binder-discovery\n' "$count"
    exit 1
fi
for _ in $(seq 1 12); do
    sleep 1
    if [ "$(list_modems)" != "$modems" ]; then
        printf '%s\n' 'marble_halium_ofono=blocked|reason=binder-lifecycle'
        exit 1
    fi
done
for modem in $modems; do
    call "$modem" org.ofono.Modem.GetProperties | awk -v modem="$modem" '
        /string "(Powered|Online)"/ {
            split($0, args, "\""); key=tolower(args[2])
            getline
            if ($NF == "true" || $NF == "false") result[key]=$NF
        }
        END {printf "marble_halium_ofono_modem|path=%s|powered=%s|online=%s\n", modem, result["powered"], result["online"]}
    '
    if sim=$(call "$modem" org.ofono.SimManager.GetProperties 2>/dev/null | awk '
        /string "Present"/ {getline; if ($NF == "true" || $NF == "false") print $NF}
    '); then
        case "$sim" in true|false) printf 'marble_halium_ofono_sim|path=%s|present=%s\n' "$modem" "$sim" ;; esac
    fi
done
printf 'marble_halium_ofono=ready|modems=2|boot_id=%s|scope=stock-binder-readback|stable_seconds=12\n' "$boot"

if [ "${2:-}" = --online-cycle ]; then
    target=/ril_0
    qmi_endpoint=${4:-}
    survival_deadline=${5:-}
    case "$qmi_endpoint" in *[!0-9]*) exit 2 ;; esac
    case "$survival_deadline" in *[!0-9]*) exit 2 ;; esac
    qmi() {
        /marble-net/.watchdog/busybox timeout -k 1 10 "$PWD/lib/ld-linux-aarch64.so.1" \
            --library-path "$PWD/lib" "$PWD/bin/qmicli" -d "qrtr://$qmi_endpoint" "$@"
    }
    uim_witness() {
        [ -n "$qmi_endpoint" ] || return 0
        dms=$(qmi --dms-get-operating-mode 2>/dev/null) || dms=
        slots=$(qmi --uim-get-slot-status 2>/dev/null) || slots=
        cards=$(qmi --uim-get-card-status 2>/dev/null) || cards=
        qmi_online=false
        slot1=false
        usim_ready=false
        if printf '%s\n' "$dms" | grep -Eq "^[[:space:]]*Mode: 'online'"; then
            qmi_online=true
        fi
        if printf '%s\n' "$slots" | awk '
            /Physical slot [0-9]+:/ { first = ($0 ~ /Physical slot 1:/) }
            first && /Card status: present/ { present=1 }
            first && /Logical slot: 1[[:space:]]*$/ { mapped=1 }
            END { exit !(present && mapped) }
        '; then slot1=true; fi
        if printf '%s\n' "$cards" | awk '
            /Card state:/ { present = ($0 ~ /Card state: .present./); usim=0 }
            /Application type:/ { usim = ($0 ~ /Application type:.*.usim /) }
            present && usim && /Application state: .ready./ { ready=1 }
            END { exit !ready }
        '; then usim_ready=true; fi
        printf 'marble_halium_ofono_qmi_witness|online=%s|physical_slot1_mapped=%s|usim_ready=%s\n' \
            "$qmi_online" "$slot1" "$usim_ready"
        [ "$qmi_online/$slot1/$usim_ready" = true/true/true ]
    }
    printf '%s\n' "$modems" | grep -Fxq "$target"
    online() {
        reply=$(call "$target" org.ofono.Modem.GetProperties) || return 1
        printf '%s\n' "$reply" | awk '/string "Online"/ {getline; print $NF}'
    }
    set_online() {
        dbus-send --system --print-reply --reply-timeout=16000 --dest=org.ofono \
            "$target" org.ofono.Modem.SetProperty string:Online "variant:boolean:$1" >/dev/null
    }
    initial_online=$(online)
    case "$initial_online" in true|false) ;; *) exit 1 ;; esac
    # Called by the EXIT trap.
    # shellcheck disable=SC2329
    restore() {
        status=$?
        trap - EXIT HUP INT TERM
        if [ "$(online)" != "$initial_online" ]; then set_online "$initial_online" || status=1; fi
        for _ in $(seq 1 6); do
            [ "$(online)" != "$initial_online" ] || break
            sleep 1
        done
        if [ "$(online)" = "$initial_online" ]; then
            printf 'marble_halium_ofono_radio_cleanup=ready|online=%s\n' "$initial_online"
        else
            status=1
        fi
        exit "$status"
    }
    trap restore EXIT
    trap 'exit 1' HUP INT TERM
    if [ "$initial_online" = false ]; then
        for _ in 1 2 3; do
            if response=$(set_online true 2>&1); then break; fi
            case "$response" in
                *org.ofono.Error.InProgress*) ;;
                *) printf '%s\n' "$response" >&2; exit 1 ;;
            esac
            sleep 2
        done
    fi
    if [ "$(online)" != true ]; then
        printf '%s\n' 'marble_halium_ofono_radio=blocked|reason=online-timeout'
        exit 1
    fi
    registration_seconds=${3:-32}
    case "$registration_seconds" in ''|*[!0-9]*) exit 2 ;; esac
    [ "$registration_seconds" -ge 32 ] && [ "$registration_seconds" -le 90 ]
    read -r uptime _ </proc/uptime
    registration_deadline=$((${uptime%.*} + registration_seconds))
    verdict_deadline=$registration_deadline
    if [ -n "$survival_deadline" ] && [ "$survival_deadline" -gt "$verdict_deadline" ]; then
        verdict_deadline=$survival_deadline
    fi
    while :; do
        [ "$(list_modems)" = "$modems" ] && [ "$(online)" = true ] || exit 1
        sim_reply=$(call "$target" org.ofono.SimManager.GetProperties 2>/dev/null || :)
        present=$(printf '%s\n' "$sim_reply" | awk '/string "Present"/ {getline; print $NF}')
        network=$(call "$target" org.ofono.NetworkRegistration.GetProperties 2>/dev/null || :)
        registration=$(printf '%s\n' "$network" | awk -F'"' '/string "Status"/ {getline; print $2}')
        read -r uptime _ </proc/uptime
        verdict=$present/$registration
        if [ -n "$survival_deadline" ]; then
            mcc=$(printf '%s\n' "$network" | awk -F'"' '/string "MobileCountryCode"/ {getline; print $2}')
            mnc=$(printf '%s\n' "$network" | awk -F'"' '/string "MobileNetworkCode"/ {getline; print $2}')
            if [ "${uptime%.*}" -lt "$survival_deadline" ] ||
                [ "$registration/$mcc/$mnc" != registered/460/01 ]; then verdict=pending; fi
        fi
        case "$verdict" in
            true/registered|true/roaming)
                uim_witness || exit 1
                if [ -n "$survival_deadline" ]; then
                    packet=$(call "$target" org.ofono.ConnectionManager.GetProperties) || exit 1
                    attached=$(printf '%s\n' "$packet" | awk '/string "Attached"/ {getline; print $NF}')
                    case "$attached" in true|false) ;; *) exit 1 ;; esac
                    printf 'marble_halium_ofono_packet=ready|mcc=%s|mnc=%s|attached=%s\n' "$mcc" "$mnc" "$attached"
                fi
                printf 'marble_halium_ofono_radio=ready|online=true|sim_present=true|registration=%s\n' "$registration"
                exit 0
                ;;
        esac
        [ "${uptime%.*}" -lt "$verdict_deadline" ] || break
        sleep 2
    done
    case "$present" in true|false) ;; *) present=unknown ;; esac
    case "$registration" in registered|roaming|denied|searching|unregistered) ;; *) registration=unknown ;; esac
    uim_witness || :
    printf 'marble_halium_ofono_radio=blocked|reason=no-registration|sim_present=%s|registration=%s\n' "$present" "$registration"
    exit 1
fi
