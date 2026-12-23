#!/bin/sh
set -eu
umask 077
boot=$1
qmi_endpoint=${2:-}
base=$PWD
bb=/marble-net/.watchdog/busybox
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]
run_id=7b02612010000053
if [ -f "$base/run-id" ]; then
    IFS= read -r run_id < "$base/run-id"
    [ "${#run_id}" = 16 ]
    case "$run_id" in *[!0-9a-f]*) exit 1 ;; esac
fi
[ "$(cat /marble-net/mainline-identity)" = "$run_id physical marble" ]
[ "$(findmnt -nr -o FSTYPE --target "$base")" = tmpfs ]
android() { "$bb" timeout -k 2 6 lxc-attach -n android --clear-env -- "$@" </dev/null; }
guest=$(lxc-info -n android -pH)
[ "$guest" -gt 1 ] && [ "$(readlink /proc/1/ns/net)" != "$(readlink "/proc/$guest/ns/net")" ]
[ "$(readlink /proc/1/ns/user)" = "$(readlink "/proc/$guest/ns/user")" ]
root=/proc/$guest/root
[ -x "$root/vendor/bin/hw/qcrilNrd" ] && [ ! -L "$root/vendor/bin/hw/qcrilNrd" ]
for pair in radio:1001 cache:2001 inet:3003 misc:9998 audio:1005 log:1007 readproc:3009 wakelock:3010 oem_2901:2901; do
    [ "$(android /system/bin/id -g "${pair%:*}")" = "${pair#*:}" ]
done
for name in vendor.qcrild vendor.qcrild2; do
    case "$(android /system/bin/getprop "init.svc.$name")" in ''|stopped) ;; *) exit 2 ;; esac
done
grep -Eq ' /data [^ ]+ .* - tmpfs ' "/proc/$guest/mountinfo"
[ -d "$root/data/vendor" ] && [ ! -L "$root/data/vendor" ] && [ ! -L "$root/data/vendor/radio" ]
[ -d "$root/dev/socket" ] && [ ! -L "$root/dev/socket/qcrild" ]
database=$root/vendor/etc/qcril_database/qcrilNr.db
profiles=$base/firmware/modem_pr/mcfg/configs
[ -f "$database" ] && [ ! -L "$database" ] && [ "$(head -c 15 "$database")" = "SQLite format 3" ]
[ -s "$profiles/mcfg_hw/mbn_hw.txt" ] && [ -s "$profiles/mcfg_sw/mbn_sw.txt" ]
stage=$(mktemp -d "$root/dev/.marble-qcril-XXXXXXXX")
stage_path=${stage#"$root"}
suffix=${stage##*-}
slot1=marble-qcril-slot1-$suffix.service
slot2=marble-qcril-slot2-$suffix.service
resume_ofono=no
started_ofono=no
created_mountpoints=
client_probe=
tracer=
primary_pid=
tipc_loaded=no
tipc_probe=
netmgr_unit=
netmgr_pid=
netd_unit=
netmgr_scope=private-network
log_since=
android_log_since=
android_pids=
netmgr_socket=
qmux_socket=
ofono_dropin=
ofono_dropin_dir=
ofono_target=/etc/ofono/binder.conf
policy=/vendor/etc/seccomp_policy/qcrilnr@2.0.policy
minijail=/apex/com.android.vndk.v32/lib64/libminijail.so
verify_stock_inputs()
{
    printf '%s  %s\n' \
        7f5b446d78c61b120e30f05a57387b3c7a88cd6c9056845321b4a38544cffd58 "$root$policy" \
        642847ee0879414d00227b436b69f7385ea67f9a73af6e4889fe84f5a26167e9 "$root$minijail" | sha256sum -c -
}
diagnose_radio()
{
    for unit in "$slot1" "$slot2" "$netmgr_unit" "$netd_unit"; do
        [ -n "$unit" ] || continue
        printf 'marble_halium_radio_journal|unit=%s\n' "$unit"
        "$bb" timeout -k 1 6 journalctl -b --since "$log_since" -u "$unit" --no-pager -o short-precise || :
    done
    if [ -n "$android_log_since" ]; then
        for android_pid in $android_pids; do
            printf 'marble_halium_radio_logcat|pid=%s\n' "$android_pid"
            android /system/bin/logcat -b main -b system -b radio -d -v threadtime \
                -T "$android_log_since" "--pid=$android_pid" || :
        done
        # debuggerd writes from crash_dump64, so a vendor PID filter would lose the stack.
        printf '%s\n' 'marble_halium_radio_logcat|buffer=crash'
        android /system/bin/logcat -b crash -d -v threadtime -T "$android_log_since" || :
    fi
    if [ -n "$netmgr_pid" ] && [ -d "/proc/$netmgr_pid/task" ]; then
        if [ ! -x "$base/strace-netmgr" ] && [ -n "${netmgr_android_pid:-}" ]; then
            printf '%s\n' 'marble_halium_netmgr_debuggerd|scope=live-backtrace'
            android /system/bin/debuggerd -b "$netmgr_android_pid" || :
        fi
        for thread in /proc/"$netmgr_pid"/task/*; do
            [ -r "$thread/wchan" ] || continue
            printf 'marble_halium_netmgr_thread|tid=%s|wchan=%s\n' "${thread##*/}" "$(cat "$thread/wchan" 2>/dev/null || :)"
        done
    fi
}
remember_android_pid()
{
    pid_in_android=$(awk '/^NSpid:/ {print $NF}' "/proc/$1/status")
    android_pids="$android_pids $pid_in_android"
}
cleanup()
{
    ret=$?
    trap - EXIT HUP INT TERM
    if [ "$ret" != 0 ] && [ -n "$log_since" ]; then diagnose_radio; fi
    if [ -n "$tracer" ]; then
        if kill -0 "$tracer" 2>/dev/null; then kill -INT "$tracer" || ret=1; fi
        wait "$tracer" || :
        grep -hE 'AF_(UNIX.*netmgr|NETLINK|TIPC)|exit_group\(' "$base"/qcril-socket-trace.* |
            tail -55 || :
    fi
    if [ "$started_ofono" = yes ]; then systemctl stop ofono.service || ret=1; fi
    if [ -n "$ofono_dropin" ]; then
        rm -f -- "$ofono_dropin" || ret=1
        systemctl daemon-reload || ret=1
    fi
    if [ -n "$ofono_dropin_dir" ]; then rmdir "$ofono_dropin_dir" 2>/dev/null || :; fi
    for unit in "$slot2" "$slot1"; do
        case "$(systemctl show -p LoadState --value "$unit")" in
            not-found) ;;
            *) "$bb" timeout -k 2 17 systemctl stop "$unit" || ret=1 ;;
        esac
    done
    if [ -n "$netmgr_unit" ]; then
        "$bb" timeout -k 2 10 systemctl stop "$netmgr_unit" || ret=1
        journalctl -b -u "$netmgr_unit" --no-pager -o cat -n 35 |
            grep -Ei 'failed|error|cannot|permission|exit|netmgr condition|\bDPM\b|\bIPA\b|rmnet' |
            grep -viE 'imsi|imei|iccid|subscriber|phone.number' | tail -12 || :
        grep -hE 'AF_(TIPC|QIPCRTR|NETLINK)|/dev/(socket/netmgr|ipa|rmnet|smdcntl)|/vendor/etc/data/netmgr_config.xml|capset\(|exit_group\(' "$base"/netmgr-trace.* |
            tail -32 || :
        if [ "$netmgr_scope" = host-network ]; then
            grep -hE 'ioctl\(.*(0x89fd|SIOCDEVPRIVATE)|clock_nanosleep\(.*tv_sec=1,' \
                "$base"/netmgr-trace.* | head -24 || :
        fi
    fi
    if [ -n "$netd_unit" ]; then
        "$bb" timeout -k 2 10 systemctl stop "$netd_unit" || ret=1
    fi
    if [ "$tipc_loaded" = yes ]; then
        for _ in $(seq 1 10); do
            if "$bb" rmmod tipc 2>/dev/null; then break; fi
            sleep 0.4
        done
        if [ -d /sys/module/tipc ]; then
            printf '%s\n' 'marble_radio_tipc_cleanup=blocked|reason=module-busy' >&2
            ret=1
        else
            printf '%s\n' 'marble_radio_tipc_cleanup=ready|module=unloaded'
        fi
    fi
    if [ -n "$tipc_probe" ]; then unlink "$tipc_probe" || ret=1; fi
    for unit in "$slot1" "$slot2"; do
        journalctl -u "$unit" -b --no-pager -q -o cat -n 100 |
            grep -Ei 'registration|reason=|fatal|failure|failed|exited|Error on netmgr_(tipc|nl)_init' |
            grep -viE 'registerMessage|imsi|imei|iccid|msisdn|subscriber|phone.number' |
            sed -E 's/([[:digit:]]){7,}/<redacted>/g' | tail -25 || :
    done
    rm -r -- "$stage" || ret=1
    if [ -n "$client_probe" ] && [ -e "$client_probe" ]; then unlink "$client_probe" || ret=1; fi
    for path in $created_mountpoints; do
        rmdir "$root/$path" || ret=1
    done
    verify_stock_inputs || ret=1
    if [ "$resume_ofono" = yes ]; then systemctl start ofono.service || ret=1; fi
    exit "$ret"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
if [ "$run_id" = 7b02612010000054 ]; then
    log_since=$(date '+%Y-%m-%d %H:%M:%S')
    android_log_since=$(android /system/bin/date '+%m-%d %H:%M:%S.000' || :)
fi
verify_stock_inputs
if { [ -x "$base/check-ofono-client.sh" ] || [ -f "$base/verify-qcril-passive" ]; } &&
    systemctl is-active --quiet ofono.service; then
    resume_ofono=yes
    systemctl daemon-reload
    systemctl stop ofono.service
fi
sh "$base/prepare-qcril-arm64-policy.sh" "$root$policy" > "$stage/policy"
install -m 0444 "$base/libminijail.so" "$stage/libminijail.so"
install -m 0755 "$base/run-radio-with-qrtr" "$stage/launch"
for path in dev/socket/qcrild data/vendor/radio data/vendor/modem_config; do
    [ ! -L "$root/$path" ]
    if [ ! -d "$root/$path" ]; then
        mkdir -m 0755 "$root/$path"
        created_mountpoints="$created_mountpoints $path"
    fi
done
install -d -m 0750 -o 1001 -g 1001 "$stage/socket"
if [ "$run_id" = 7b02612010000054 ]; then
    # Stock init creates this directory for slot 1's QtiBus server.
    printf '%s  %s\n' cdc8a738aad21af4f6230d62f17689be690c2f2d6f8a67e774d8a014df5305a5 \
        "$root/vendor/lib64/libqcrilNrQtiBus.so" | sha256sum -c -
    qmux=dev/socket/qmux_radio
    [ ! -L "$root/$qmux" ]
    if [ ! -d "$root/$qmux" ]; then
        mkdir -m 0755 "$root/$qmux"
        created_mountpoints="$created_mountpoints $qmux"
    fi
    install -d -m 2770 -o 1001 -g 1001 "$stage/qmux"
    qmux_socket=$stage_path/qmux
fi
install -d -m 0770 -o 1001 -g 1001 "$stage/radio"
install -m 0660 -o 1001 -g 1001 "$database" "$stage/radio/qcrilNr_prebuilt.db"
printf '1\n' > "$stage/radio/prebuilt_db_support"
printf '0\n' > "$stage/radio/db_check_done"
printf '1\n' > "$stage/radio/copy_complete"
chown 1001:1001 "$stage/radio/prebuilt_db_support" "$stage/radio/db_check_done" "$stage/radio/copy_complete"
chmod 0400 "$stage/radio/prebuilt_db_support"
chmod 0660 "$stage/radio/db_check_done" "$stage/radio/copy_complete"
mkdir "$stage/modem_config"
cp -R "$profiles/." "$stage/modem_config/"
chown -R 1001:0 "$stage/modem_config"
find "$stage/modem_config" -type d -exec chmod 0550 {} +
find "$stage/modem_config" -type f -exec chmod 0440 {} +
chmod 0755 "$stage"
chmod 0444 "$stage/policy"
printf 'marble_halium_qcril_state=ready|database=stock-vendor|carrier_profiles=%s|scope=process-private\n' \
    "$(find "$stage/modem_config" -type f | awk 'END {print NR}')"
printf 'marble_halium_qcril_policy=ready|sha256=%s|scope=process-private\n' \
    "$(sha256sum "$stage/policy" | awk '{print $1}')"
printf 'marble_halium_minijail=ready|sha256=%s|scope=process-private\n' \
    "$(sha256sum "$stage/libminijail.so" | awk '{print $1}')"
if [ -s "$base/tipc-module.sha256" ]; then
    [ ! -d /sys/module/tipc ] && [ -s "$base/tipc-imports" ]
    tipc_installed=/usr/lib/modules/7.2.8/kernel/net/tipc/tipc.ko.zst
    [ -f "$tipc_installed" ] && [ ! -L "$tipc_installed" ]
    tipc_boot_file=/marble-debug/kernel-modules/7.2.8/kernel/net/tipc/${tipc_installed##*/}
    [ -f "$tipc_boot_file" ] &&
        [ "$(stat -c '%d:%i' "$tipc_installed")" = "$(stat -c '%d:%i' "$tipc_boot_file")" ]
    tipc_expected=$(cat "$base/tipc-module.sha256")
    printf '%s  %s\n' "$tipc_expected" "$tipc_installed" | sha256sum -c -
    awk '{print $3}' /proc/kallsyms | LC_ALL=C sort -u > "$base/tipc-live-symbols"
    LC_ALL=C comm -23 "$base/tipc-imports" "$base/tipc-live-symbols" > "$base/tipc-missing-symbols"
    [ ! -s "$base/tipc-missing-symbols" ]
    "$bb" insmod "$base/tipc.ko"
    tipc_loaded=yes
    tipc_probe=/run/radio-tipc-${suffix}
    install -m 0755 "$base/probe-radio-tipc-local" "$tipc_probe"
    "$bb" timeout -k 1 5 runuser -u radio -- "$tipc_probe"
fi
if [ -x "$base/run-netmgr-isolated" ]; then
    [ "$tipc_loaded" = yes ] && [ -z "$(pidof netmgrd || :)" ]
    printf '%s  %s\n' "$(cat "$base/netmgrd-sha256")" "$root/vendor/bin/netmgrd" | sha256sum -c -
    for path in dev/socket/netmgr data/vendor/netmgr; do
        [ ! -L "$root/$path" ]
        if [ ! -d "$root/$path" ]; then
            mkdir -m 0755 "$root/$path"
            created_mountpoints="$created_mountpoints $path"
        fi
    done
    install -d -m 0770 -o 1001 -g 1001 "$stage/netmgr/socket" "$stage/netmgr/state/recovery"
    install -m 0660 -o 1001 -g 1001 /dev/null "$stage/netmgr/state/recovery/recovery_info"
    chmod 0755 "$stage/netmgr"
    install -m 0755 "$base/run-netmgr-isolated" "$stage/netmgr/launch"
    netmgr_unit=marble-qcril-netmgr-$suffix.service
    netmgr_socket=$stage_path/netmgr/socket
    set -- /usr/bin/nsenter --target "$guest" --mount --pid --root --wd -- \
        "$stage_path/netmgr/launch" "$netmgr_socket" "$stage_path/netmgr/state"
    if [ "$run_id" = 7b02612010000054 ]; then
        netmgr_scope=host-network
        for key in ro.board.platform ro.baseband ro.hardware ro.vendor.use_data_netmgrd \
            persist.vendor.data.mode persist.vendor.data.target persist.radio.multisim.config \
            persist.vendor.radio.multisim.config ro.vendor.ril.mbn_copy_completed \
            init.svc.vendor.netmgrd init.svc.vendor.dataqti init.svc.vendor.dpmQmiMgr \
            init.svc.vendor.dpmserviceapp init.svc.vendor.ipacm; do
            printf 'marble_halium_netmgr_property|key=%s|value=%s\n' "$key" "$(android /system/bin/getprop "$key" || :)"
        done
        android /system/bin/toybox sha256sum /system/vendor/etc/data/netmgr_config.xml
        netd_interface='android.system.net.netd@1.1::INetd/default'
        if android /system/bin/lshal -i --types=b | grep -Fxq "$netd_interface"; then
            printf '%s\n' 'marble_halium_netd=ready|source=android'
        else
            [ -x "$base/marble-netd-hal" ] && [ -c "$root/dev/hwbinder" ]
            netd_unit=marble-qcril-netd-$suffix.service
            systemd-run --quiet --unit="$netd_unit" --collect \
                --property="BindPaths=$root/dev/hwbinder:/dev/hwbinder" \
                --property=NoNewPrivileges=yes --property=RuntimeMaxSec=255s \
                --property=TimeoutStopSec=3s "$base/marble-netd-hal" /dev/hwbinder
            netd_ready=no
            for _ in $(seq 1 10); do
                if android /system/bin/lshal -i --types=b | grep -Fxq "$netd_interface"; then
                    netd_ready=yes
                    break
                fi
                systemctl is-active --quiet "$netd_unit" || break
                sleep 0.5
            done
            if [ "$netd_ready" != yes ]; then
                printf '%s\n' 'marble_halium_netd=blocked|reason=registration' >&2
                exit 1
            fi
            printf '%s\n' 'marble_halium_netd=ready|source=v9'
        fi
        # Mainline IPA exposes rmnet_ipa0, while the stock endpoint query uses
        # the downstream 0x89fd ioctl. Make one real attempt and retain
        # the stock error path on this exact vendor executable.
        netmgr_exec=$stage/netmgr/netmgrd
        install -m 0755 "$root/vendor/bin/netmgrd" "$netmgr_exec"
        printf '\067\000\200\122' |
            dd of="$netmgr_exec" bs=1 seek="$((0xfb3f8))" conv=notrunc 2>/dev/null
        printf '%s  %s\n' 17411d959910ad609cd5e53b8080e938dafa296387c3bf8d50895451b64302dd \
            "$netmgr_exec" | sha256sum -c -
        set -- "$@" --binary "${netmgr_exec#"$root"}"
    else
        install -D -m 0444 "$base/libmarble-netmgr-qrtr.so" "$stage/netmgr/lib64/libmarble-netmgr-qrtr.so"
        chmod 0755 "$stage/netmgr/lib64"
        set -- "$@" "$stage_path/netmgr/lib64"
    fi
    if [ -x "$base/strace-netmgr" ]; then
        trace=execve,openat,bind,connect,socket,capset,exit_group
        if [ "$netmgr_scope" = host-network ]; then
            trace=$trace,listen,ioctl,poll,ppoll,futex,clock_nanosleep,nanosleep
        fi
        set -- "$base/strace-netmgr" -ff -tt -T -s 128 \
            -e "trace=$trace" -o "$base/netmgr-trace" "$@"
    fi
    read -r netmgr_started _ </proc/uptime
    systemd-run --quiet --unit="$netmgr_unit" --collect \
        --property=NoNewPrivileges=yes \
        --property='CapabilityBoundingSet=CAP_CHOWN CAP_DAC_OVERRIDE CAP_DAC_READ_SEARCH CAP_FOWNER CAP_FSETID CAP_KILL CAP_SETGID CAP_SETUID CAP_SETPCAP CAP_NET_BIND_SERVICE CAP_NET_ADMIN CAP_NET_RAW CAP_IPC_LOCK CAP_SYS_ADMIN CAP_SYS_CHROOT CAP_SYS_PTRACE CAP_SYS_NICE CAP_SYS_RESOURCE CAP_BLOCK_SUSPEND' \
        --property=StandardOutput=journal --property=StandardError=journal \
        --property=RuntimeMaxSec=240s --property=TimeoutStopSec=3s --property=LimitCORE=0 \
        "$@"
    netmgr_polls=10
    netmgr_interval=0.5
    if [ "$netmgr_scope" = host-network ]; then
        netmgr_polls=25
        netmgr_interval=0.2
    fi
    for _ in $(seq 1 "$netmgr_polls"); do
        systemctl is-active --quiet "$netmgr_unit"
        [ ! -S "$stage/netmgr/socket/netmgr_connect_socket" ] || break
        sleep "$netmgr_interval"
    done
    if [ "$netmgr_scope" = host-network ]; then
        read -r netmgr_checked _ </proc/uptime
        netmgr_startup=slow
        if [ -S "$stage/netmgr/socket/netmgr_connect_socket" ] &&
            awk -v start="$netmgr_started" -v end="$netmgr_checked" 'BEGIN {exit !(end-start < 5)}'; then
            netmgr_startup=ready
        fi
        LC_ALL=C awk -v state="$netmgr_startup" -v start="$netmgr_started" -v end="$netmgr_checked" \
            'BEGIN {printf "marble_halium_netmgr_startup=%s|elapsed_seconds=%.2f\n", state, end-start}'
    fi
    netmgr_pid=$(pidof netmgrd || :)
    case "$netmgr_pid" in ''|*[!0-9]*) exit 1 ;; esac
    [ "$(stat -Lc '%d:%i' "/proc/$netmgr_pid/exe")" = \
        "$(stat -Lc '%d:%i' "${netmgr_exec:-$root/vendor/bin/netmgrd}")" ]
    [ "$(readlink "/proc/$netmgr_pid/ns/net")" != "$(readlink "/proc/$guest/ns/net")" ]
    netmgr_ns=$(readlink "/proc/$netmgr_pid/ns/net")
    host_ns=$(readlink /proc/1/ns/net)
    qrtr=host-socket
    if [ "$netmgr_scope" = host-network ]; then
        [ "$netmgr_ns" = "$host_ns" ]
        qrtr=native
        remember_android_pid "$netmgr_pid"
        netmgr_android_pid=$pid_in_android
    else
        [ "$netmgr_ns" != "$host_ns" ]
    fi
    grep -Eq '^NoNewPrivs:[[:space:]]+1$' "/proc/$netmgr_pid/status"
    printf 'marble_halium_netmgr=started|pid=%s|scope=%s|qrtr=%s\n' "$netmgr_pid" "$netmgr_scope" "$qrtr"
fi
set --
if [ -n "$netmgr_socket" ]; then set -- --netmgr-socket "$netmgr_socket"; fi
if [ "$netmgr_scope" = host-network ]; then set -- "$@" --xfrm; fi
if [ -n "$qmux_socket" ]; then set -- "$@" --qmux-socket "$qmux_socket"; fi
systemd-run --no-block --collect --unit="$slot1" --property=RuntimeMaxSec=220 \
    --property=StandardOutput=journal --property=StandardError=journal \
    /usr/bin/nsenter --target "$guest" --mount --pid --root --wd -- \
    "$stage_path/launch" "$stage_path/policy" "$stage_path/libminijail.so" "$stage_path/socket" \
    "$stage_path/radio" "$stage_path/modem_config" "$@"
for _ in $(seq 1 45); do
    if [ -S "$stage/socket/rild0" ] &&
        { [ -z "$qmux_socket" ] || [ -S "$stage/qmux/ril_ipc" ]; }; then break; fi
    if systemctl is-failed --quiet "$slot1"; then exit 1; fi
    sleep 1
done
if [ ! -S "$stage/socket/rild0" ]; then
    printf '%s\n' 'marble_halium_qcril=blocked|reason=primary-socket-not-ready' >&2
    exit 1
fi
printf '%s\n' 'marble_halium_qcril_primary_socket=ready'
if [ -n "$qmux_socket" ]; then
    if [ ! -S "$stage/qmux/ril_ipc" ]; then
        printf '%s\n' 'marble_halium_qcril_qtibus=blocked|reason=no-stock-server-socket' >&2
        exit 1
    fi
    printf '%s\n' 'marble_halium_qcril_qtibus=ready|socket=/dev/socket/qmux_radio/ril_ipc'
fi
systemd-run --no-block --collect --unit="$slot2" --property=RuntimeMaxSec=175 \
    --property=StandardOutput=journal --property=StandardError=journal \
    /usr/bin/nsenter --target "$guest" --mount --pid --root --wd -- \
    "$stage_path/launch" "$stage_path/policy" "$stage_path/libminijail.so" "$stage_path/socket" \
    "$stage_path/radio" "$stage_path/modem_config" "$@" 2
radio1='android.hardware.radio@1.6::IRadio/slot1'
radio2='android.hardware.radio@1.6::IRadio/slot2'
for _ in $(seq 1 18); do
    android /system/bin/lshal -i --types=b > "$base/radio-interfaces" 2>/dev/null || :
    if grep -Fxq "$radio1" "$base/radio-interfaces" && grep -Fxq "$radio2" "$base/radio-interfaces"; then break; fi
    sleep 2
done
grep -Ei '^android.hardware.radio@|^vendor.qti.hardware.radio@|^vendor.qti.hardware.radio\.' "$base/radio-interfaces" | sort -u || :
android /system/bin/service list | grep -E 'android.hardware.radio|vendor.qti.hardware.radio' || :
if ! grep -Fxq "$radio1" "$base/radio-interfaces" || ! grep -Fxq "$radio2" "$base/radio-interfaces"; then
    printf '%s\n' 'marble_halium_qcril=blocked|reason=stock-hidl-registration' >&2
    exit 1
fi
stock_elf=$(stat -Lc '%d:%i' "$root/vendor/bin/hw/qcrilNrd")
rebuilt_inode=$(stat -Lc '%i' "$stage/libminijail.so")
rebuilt_elf=$(stat -Lc '%d:%i' "$stage/libminijail.so")
for unit in "$slot1" "$slot2"; do
    cg=$(systemctl show -p ControlGroup --value "$unit")
    [ -n "$cg" ] && systemctl is-active --quiet "$unit"
    matched=
    for pid in $(pidof qcrilNrd || :); do
        awk -F: -v cg="$cg" '$3 == cg {ok=1} END {exit !ok}' "/proc/$pid/cgroup" || continue
        matched=$pid
        break
    done
    if [ -z "$matched" ]; then
        printf 'marble_halium_qcril=blocked|reason=missing-unit-pid|unit=%s\n' "$unit" >&2
        exit 1
    fi
    live=/proc/$matched
    if [ "$(stat -Lc '%d:%i' "$live/exe")" != "$stock_elf" ] ||
        ! awk '
            /^Uid:/ {uid=($2 == 1001 && $3 == 1001 && $4 == 1001 && $5 == 1001)}
            /^NoNewPrivs:/ {nnp=($2 == 1)}
            /^Seccomp:/ {mode=($2 == 2)}
            /^Seccomp_filters:/ {filters=($2 >= 2)}
            END {exit !(uid && nnp && mode && filters)}
        ' "$live/status"; then
        printf 'marble_halium_qcril=blocked|reason=process-identity-or-sandbox|unit=%s\n' "$unit" >&2
        exit 1
    fi
    if [ "$(stat -Lc '%d:%i' "$live/root$minijail")" != "$rebuilt_elf" ] ||
        ! awk -v inode="$rebuilt_inode" '$5 == inode && /\/libminijail\.so$/ {ok=1} END {exit !ok}' "$live/maps" ||
        ! awk -v policy="$policy" '
            $6 ~ /^ro(,|$)/ {
                if ($5 == policy) p=1
                if ($5 ~ /\/lib64\/libminijail\.so$/) j=1
                if ($5 == "/data/vendor/modem_config") c=1
            }
            $5 == "/data/vendor/radio" && $6 ~ /^rw(,|$)/ {r=1}
            END {exit !(p && j && c && r)}
        ' "$live/mountinfo" ||
        [ "$(readlink "$live/ns/mnt")" = "$(readlink "/proc/$guest/ns/mnt")" ] ||
        [ "$(readlink "$live/ns/net")" != "$(readlink /proc/1/ns/net)" ]; then
        printf 'marble_halium_qcril=blocked|reason=isolated-prerequisites|unit=%s\n' "$unit" >&2
        exit 1
    fi
    if [ "$netmgr_scope" = host-network ]; then
        [ "$(stat -Lc '%d:%i' "$live/root/dev/socket/qmux_radio/ril_ipc")" = \
            "$(stat -Lc '%d:%i' "$stage/qmux/ril_ipc")" ]
        remember_android_pid "$matched"
        slot=2
        if [ "$unit" = "$slot1" ]; then slot=1; fi
        xfrm_marker="marble_halium_qcril_xfrm=ready|slot=$slot|uid=1001"
        if ! journalctl -b -u "$unit" --no-pager -o cat | grep -Fxq "$xfrm_marker"; then
            printf 'marble_halium_qcril=blocked|reason=xfrm-listener|slot=%s\n' "$slot" >&2
            exit 1
        fi
        printf '%s\n' "$xfrm_marker"
    fi
    printf 'marble_halium_qcril_slot=ready|pid=%s|seccomp=filter|prerequisites=read-only\n' "$matched"
    if [ "$unit" = "$slot1" ]; then primary_pid=$matched; else secondary_pid=$matched; fi
done
if [ "$run_id" = 7b02612010000054 ]; then
    # Start the clock after both stock processes have been identified.
    read -r qcril_seen _ </proc/uptime
    qcril_deadline=$((${qcril_seen%.*} + 112))
    primary_identity=$(cut -d ' ' -f 22 "/proc/$primary_pid/stat")
    secondary_identity=$(cut -d ' ' -f 22 "/proc/$secondary_pid/stat")
fi
printf 'marble_halium_qcril=ready|boot_id=%s|slots=2|scope=stock-hidl-registration\n' "$boot"
stability_seconds=10
if [ -f "$base/verify-qcril-passive" ]; then stability_seconds=30; fi
for seconds in $(seq 1 "$stability_seconds"); do
    sleep 1
    if [ -f "$base/verify-qcril-passive" ] && systemctl is-active --quiet ofono.service; then
        printf 'marble_halium_qcril_lifecycle=blocked|elapsed_seconds=%s|reason=ofono-started\n' "$seconds"
        exit 1
    fi
    if ! systemctl is-active --quiet "$slot1" || ! systemctl is-active --quiet "$slot2"; then
        printf 'marble_halium_qcril_lifecycle=blocked|elapsed_seconds=%s|reason=process-exited\n' "$seconds"
        exit 1
    fi
    android /system/bin/lshal -i --types=b > "$base/radio-interfaces" 2>/dev/null || :
    if ! grep -Fxq "$radio1" "$base/radio-interfaces" || ! grep -Fxq "$radio2" "$base/radio-interfaces"; then
        printf 'marble_halium_qcril_lifecycle=blocked|elapsed_seconds=%s|reason=binder-lost\n' "$seconds"
        exit 1
    fi
done
printf 'marble_halium_qcril_lifecycle=ready|stable_seconds=%s\n' "$stability_seconds"
if [ -n "$netmgr_unit" ]; then
    systemctl is-active --quiet "$netmgr_unit"
    if [ -S "$stage/netmgr/socket/netmgr_connect_socket" ]; then
        printf '%s\n' 'marble_halium_netmgr_socket=ready|process=stock-vendor'
    else
        printf '%s\n' 'marble_halium_netmgr_socket=waiting|process=stock-vendor|reason=no-unix-socket'
        for dev in ipa ipa_wan wwan_ioctl ipaNatTable ipa_lnx_stats_ioctl smdcntl8 rmnet_ctrl; do
            present=no
            if [ -c "/proc/$netmgr_pid/root/dev/$dev" ]; then present=yes; fi
            printf 'marble_halium_netmgr_device|name=%s|present=%s\n' "$dev" "$present"
        done
    fi
fi
if [ -x "$base/probe-radio-client" ]; then
    [ "$(id -u radio)" = 1001 ]
    install -m 0755 "$base/probe-radio-client" /run/radio-client-${suffix}
    client_probe=/run/radio-client-${suffix}
    version=$(cat "$base/radio-client-version")
    case "$version" in 1.2|1.5|1.6) ;; *) exit 2 ;; esac
    if [ -x "$base/strace-qcril-sockets" ]; then
        [ "$version" = 1.6 ] && [ -n "$primary_pid" ]
        "$base/strace-qcril-sockets" -ff -s 128 \
            -e trace=socket,connect,bind,getsockname,exit_group -o "$base/qcril-socket-trace" \
            -p "$primary_pid" </dev/null >"$base/qcril-tracer.log" 2>&1 &
        tracer=$!
        for _ in $(seq 1 12); do
            if grep -Eq "^TracerPid:[[:space:]]+$tracer$" "/proc/$primary_pid/status"; then break; fi
            sleep 0.25
        done
        if ! grep -Eq "^TracerPid:[[:space:]]+$tracer$" "/proc/$primary_pid/status"; then
            tail -8 "$base/qcril-tracer.log" >&2
            exit 1
        fi
    fi
    result=0
    "$bb" timeout -k 2 28 runuser -u radio -- "$client_probe" "$version" || result=$?
    unlink "$client_probe"
    client_probe=
    [ "$result" = 0 ]
    systemctl is-active --quiet "$slot1"
    systemctl is-active --quiet "$slot2"
fi
if [ -x "$base/check-ofono-client.sh" ]; then
    registration_seconds=32
    if [ -r "$base/ofono-registration-seconds" ]; then
        registration_seconds=$(cat "$base/ofono-registration-seconds")
    fi
    if [ -f "$base/ofono-binder-test.conf" ]; then
        # Keep the source in host /run so PrivateDevices cannot hide it.
        if [ ! -f "$ofono_target" ]; then
            printf 'marble_halium_ofono_config=blocked|reason=missing-bind-target|target=%s\n' "$ofono_target" >&2
            exit 1
        fi
        directory=/run/systemd/system/ofono.service.d
        if mkdir "$directory" 2>/dev/null; then ofono_dropin_dir=$directory; fi
        dropin=$directory/95-marble-radio-$suffix.conf
        # Claim a unique name before recording ownership for cleanup.
        (set -C; : > "$dropin")
        ofono_dropin=$dropin
        config=$base/ofono-binder-namespace.conf
        install -m 0444 "$base/ofono-binder-test.conf" "$config"
        {
            printf '%s\n' '[Service]'
            printf 'BindReadOnlyPaths=%s:%s\n' "$config" "$ofono_target"
            printf '%s\n' 'Environment=OFONO_DEBUG=--debug=*binder_sim_card.c,*binder_radio.c'
        } > "$ofono_dropin"
        systemctl daemon-reload
    fi
    started_ofono=yes
    if ! systemctl start ofono.service; then
        systemctl show -p Result -p ExecMainStatus ofono.service >&2 || :
        printf '%s\n' 'marble_halium_ofono_config=blocked|reason=service-start-failed' >&2
        exit 1
    fi
    if [ -n "$ofono_dropin" ]; then
        ofono_pid=$(systemctl show -p MainPID --value ofono.service)
        if [ "$ofono_pid" -le 1 ] || ! cmp -s "$config" "/proc/$ofono_pid/root$ofono_target"; then
            printf '%s\n' 'marble_halium_ofono_config=blocked|reason=namespace-readback' >&2
            exit 1
        fi
        printf 'marble_halium_ofono_config=ready|pid=%s|%s\n' "$ofono_pid" \
            "$(grep '^radioInterface=' "$config")"
    fi
    online=
    if [ -f "$base/enable-ofono-online-cycle" ]; then online=--online-cycle; fi
    qmi_witness=
    if [ -n "$ofono_dropin" ] && [ -n "$online" ]; then
        qmi_witness=$qmi_endpoint
    fi
    client_result=0
    "$base/check-ofono-client.sh" "$boot" "$online" "$registration_seconds" "$qmi_witness" \
        "${qcril_deadline:-}" || client_result=$?
    if [ -n "$netmgr_socket" ]; then
        netmgr_state=waiting
        if [ -S "$stage/netmgr/socket/netmgr_connect_socket" ]; then netmgr_state=ready; fi
        printf 'marble_halium_netmgr_socket_at_verdict=%s\n' "$netmgr_state"
        if [ "$netmgr_scope" = host-network ]; then
            if [ "$netmgr_state" != ready ] ||
                ! systemctl is-active --quiet "$netmgr_unit" || ! kill -0 "$netmgr_pid" ||
                ! systemctl is-active --quiet "$slot1" ||
                ! systemctl is-active --quiet "$slot2"; then
                client_result=1
                printf '%s\n' 'marble_halium_cellular=blocked|reason=socket-or-daemon-lifecycle'
            fi
        fi
    fi
    if [ -n "${qcril_deadline:-}" ] && [ "$client_result" = 0 ]; then
        [ "$(cut -d ' ' -f 22 "/proc/$primary_pid/stat")" = "$primary_identity" ] &&
            [ "$(cut -d ' ' -f 22 "/proc/$secondary_pid/stat")" = "$secondary_identity" ] &&
            systemctl is-active --quiet "$slot1" && systemctl is-active --quiet "$slot2" || exit 1
        printf '%s\n' 'marble_halium_qcril_survival=ready|slots=2|min_seconds=111'
    fi
    if [ -n "$ofono_dropin" ]; then
        journalctl -b -u ofono.service --no-pager -o cat -n 650 |
            grep -Ei 'card_state=|getIccCardStatus (tx failed|error)|UICC subscription|Failed to parse|Unexpected getIccCardStatus' |
            grep -viE 'imsi|imei|iccid|subscriber|phone.number|aid_ptr|label=' |
            tail -30 || :
    fi
    [ "$client_result" = 0 ]
fi
