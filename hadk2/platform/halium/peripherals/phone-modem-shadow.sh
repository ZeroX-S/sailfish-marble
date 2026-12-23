#!/bin/sh
set -eu
umask 077
base=$PWD
boot=$1
bb=/marble-net/.watchdog/busybox
expected=qcom/sm8475/xiaomi/marble/modem.mdt
loader=$base/lib/ld-linux-aarch64.so.1
firmware_path=/sys/module/firmware_class/parameters/path
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]
run_id=7b02612010000053
if [ -f "$base/run-id" ]; then
    IFS= read -r run_id < "$base/run-id"
    [ "${#run_id}" = 16 ]
    case "$run_id" in *[!0-9a-f]*) exit 1 ;; esac
fi
[ "$(cat /marble-net/mainline-identity)" = "$run_id physical marble" ]
[ "$(uname -r)" = 7.2.8 ] && [ -s /marble-net/sidecar-root ] && [ ! -e /marble-net/sidecar-storage ]
if [ -f /marble-net/persistent-boot ]; then
    [ -f /marble-net/persistent-ready ]
    for mountpoint in / /home; do
        findmnt -nr -o SOURCE,FSTYPE,OPTIONS --mountpoint "$mountpoint" |
            grep -Eq '^/dev/loop[0-9]+ ext4 rw(,|$)'
    done
else
    [ "$(findmnt -nr -o SOURCE,FSTYPE --mountpoint /home)" = '/dev/loop1 ext4' ]
fi
[ "$(findmnt -nr -o FSTYPE --target "$base")" = tmpfs ]
[ "$(readlink /proc/self/ns/net)" = "$(readlink /proc/1/ns/net)" ]
modem=
for device in /sys/class/remoteproc/remoteproc*; do
    [ -r "$device/firmware" ] || continue
    [ "$(cat "$device/firmware")" = "$expected" ] || continue
    [ -z "$modem" ]
    modem=$device
done
[ -n "$modem" ] && [ "$(cat "$modem/state")" = offline ]
[ -S /run/display/wayland-0 ] && lipstick=$(pidof lipstick)
[ -n "$lipstick" ]
if pidof rmtfs tqftpserv >/dev/null; then
    printf '%s\n' 'marble_halium_modem=blocked|reason=storage-daemon-already-running'
    exit 1
fi
[ ! -e /run/marble-tqftp-storage ] && [ ! -L /run/marble-tqftp-storage ]
previous_firmware_path=$(cat "$firmware_path")
path_leased=0
tqftp_leased=0
start_attempted=0
rmtfs_pid=
tqftp_pid=
oem_tftp_stage=
oem_tftp_unit=
endpoint=
online_requested=0
file_shadow=0
if [ -f "$base/enable-rmtfs-file-shadow" ]; then file_shadow=1; fi
qmi()
{
    "$bb" timeout -k 1 10 "$loader" --library-path "$base/lib" "$base/bin/qmicli" \
        -d "qrtr://$endpoint" "$@"
}
stop_task()
{
    [ -n "$1" ] || return 0
    kill "$1" 2>/dev/null || :
    for _ in 1 2 3 4 5; do
        if ! kill -0 "$1" 2>/dev/null; then break; fi
        sleep 0.2
    done
    kill -KILL "$1" 2>/dev/null || :
    wait "$1" 2>/dev/null || :
}
start_oem_tftp()
{
    guest=$(lxc-info -n android -pH)
    root=/proc/$guest/root
    [ "$(readlink /proc/1/ns/net)" != "$(readlink "/proc/$guest/ns/net")" ]
    awk '$5 == "/data" && / - tmpfs / {ok=1} END {exit !ok}' "/proc/$guest/mountinfo"
    [ -x "$root/vendor/bin/tftp_server" ] &&
        [ -d "$root/vendor/firmware_mnt" ] && [ ! -L "$root/vendor/firmware_mnt" ]
    grep -Eq '^vendor_rfs:[^:]*:2903:' "$root/vendor/etc/passwd"
    grep -Eq '^vendor_rfs:[^:]*:2903:' "$root/vendor/etc/group"
    state=$("$bb" timeout -k 1 5 lxc-attach -n android -- /system/bin/getprop init.svc.vendor.tftp_server </dev/null)
    case "$state" in ''|stopped) ;; *) return 1 ;; esac
    oem_tftp_stage=$(mktemp -d "$root/data/vendor/.marble-rfs.XXXXXXXX")
    chmod 0755 "$oem_tftp_stage"
    install -m 0755 "$base/run-tftp-with-qrtr" "$oem_tftp_stage/launch"
    mkdir -p "$oem_tftp_stage/firmware_mnt/image" "$oem_tftp_stage/persist"
    cp -R "$base/firmware/." "$oem_tftp_stage/firmware_mnt/image/"
    chmod -R a+rX "$oem_tftp_stage/firmware_mnt"
    mkdir -p "$oem_tftp_stage/data/vendor/tombstones/rfs/modem" "$oem_tftp_stage/data/vendor/pddump"
    chown -R 2903:2903 "$oem_tftp_stage/data"
    /usr/bin/unshare --mount --propagation private sh "$base/stage-oem-tftp-rfs.sh" \
        /dev/disk/by-partlabel/persist "$oem_tftp_stage/persist"

    oem_tftp_unit=marble-halium-tftp-${oem_tftp_stage##*.}.service
    systemd-run --no-block --collect --unit="$oem_tftp_unit" --property=RuntimeMaxSec=235 \
        /usr/bin/nsenter --target "$guest" --mount --pid --root --wd -- \
        "${oem_tftp_stage#"$root"}/launch" "${oem_tftp_stage#"$root"}"
    matched=
    for _ in $(seq 1 10); do
        cg=$(systemctl show -p ControlGroup --value "$oem_tftp_unit")
        if [ -n "$cg" ]; then
            for pid in $(pidof tftp_server || :); do
                if awk -F: -v cg="$cg" '$3 == cg {ok=1} END {exit !ok}' "/proc/$pid/cgroup"; then
                    matched=$pid
                    break
                fi
            done
        fi
        [ -z "$matched" ] || break
        sleep 1
    done
    [ -n "$matched" ]
    grep -Eq '^Uid:[[:space:]]+2903[[:space:]]+2903[[:space:]]+2903[[:space:]]+2903$' "/proc/$matched/status"
    grep -Eq '^Seccomp:[[:space:]]+2$' "/proc/$matched/status"
    [ "$(readlink "/proc/$matched/ns/net")" = "$(readlink /proc/1/ns/net)" ]
    printf 'marble_halium_modem_tftp=ready|scope=stock-oem-rfs|pid=%s\n' "$matched"
}
cleanup()
{
    rc=$?
    trap - EXIT HUP INT TERM
    if [ "$online_requested" = 1 ]; then
        if qmi --dms-set-operating-mode=offline >/dev/null 2>&1 &&
            qmi --dms-get-operating-mode 2>/dev/null | grep -Fq "Mode: 'offline'"; then
            printf '%s\n' 'marble_halium_qmi_online_cleanup=ready|mode=offline'
        else
            rc=1
        fi
    fi
    if [ "$start_attempted" = 1 ]; then
        state=$(cat "$modem/state")
        if [ "$state" != offline ]; then
            "$bb" timeout -k 2 15 sh -c 'echo stop > "$1/state"' sh "$modem" || rc=1
        fi
    fi
    stop_task "$tqftp_pid"
    stop_task "$rmtfs_pid"
    if [ -n "$oem_tftp_unit" ]; then
        case "$(systemctl show -p LoadState --value "$oem_tftp_unit")" in
            not-found) ;;
            *) "$bb" timeout -k 2 12 systemctl stop "$oem_tftp_unit" || rc=1 ;;
        esac
        journalctl -b -u "$oem_tftp_unit" --no-pager -o cat -n 20 |
            grep -Ei 'failed|error|cannot|permission|aborted|exited' |
            grep -viE 'imsi|imei|iccid|subscriber|phone.number' || :
    fi
    if [ -n "$oem_tftp_stage" ]; then rm -rf "$oem_tftp_stage"; fi
    if [ -r "$base/tqftp.log" ]; then
        printf 'marble_halium_tqftp_requests|read=%s|write=%s\n' \
            "$(grep -c 'RRQ:' "$base/tqftp.log" || :)" "$(grep -c 'WRQ:' "$base/tqftp.log" || :)"
    fi
    if [ -r "$base/rmtfs.log" ]; then
        awk '
            /^\[RMTFS\] open \/boot\/modem_/ { opened++ }
            /^\[RMTFS\][[:space:]]+read [0-9]/ { reads++ }
            /^\[RMTFS\][[:space:]]+write [0-9]/ { writes++ }
            /failed|rejecting/ { errors++ }
            END {
                printf "marble_halium_rmtfs_requests|opens=%d|reads=%d|writes=%d|errors=%d\n", opened, reads, writes, errors
            }
        ' "$base/rmtfs.log"
    fi
    if [ "$path_leased" = 1 ]; then
        if [ "$(cat "$firmware_path")" = "$base/search" ]; then
            printf '%s\n' "$previous_firmware_path" > "$firmware_path" || rc=1
        else
            rc=1
        fi
    fi
    if [ "$tqftp_leased" = 1 ]; then rm -rf -- /run/marble-tqftp-storage; fi
    rm -rf -- "$base/efs"
    state=$(cat "$modem/state")
    [ "$state" = offline ] && [ "$lipstick" = "$(pidof lipstick)" ] || rc=1
    printf 'marble_halium_modem_cleanup|modem=%s|efs_shadow=removed|rmtfs_module=retained-until-reboot|boot_id=%s\n' "$state" "$boot"
    exit "$rc"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

if [ ! -c /dev/qcom_rmtfs_mem1 ]; then
    [ ! -d /sys/module/rmtfs_mem ]
    awk 'NR==FNR { symbols[$1]=1; next }
      $3 ~ /^__ksymtab_/ { sub(/^__ksymtab_/,"",$3); delete symbols[$3] }
      END { for (name in symbols) { print "missing kernel export " name; bad=1 } exit bad }' \
      rmtfs-kernel-symbols /proc/kallsyms
    printf '%s\n' 'marble_halium_modem_rmtfs=loading'
    "$bb" insmod rmtfs_mem.ko
fi
[ -c /dev/qcom_rmtfs_mem1 ]
printf '%s\n' 'marble_halium_modem_rmtfs=ready'
mkdir -m 0700 efs
for label in modemst1 modemst2 fsg fsc; do
    source=
    for event in /sys/class/block/*/uevent; do
        grep -Fxq "PARTNAME=$label" "$event" || continue
        [ -z "$source" ]
        source=${event%/*}
    done
    [ -n "$source" ]
    node=/dev/${source##*/}
    [ -b "$node" ]
    sectors=$(cat "$source/size")
    [ "$sectors" -gt 0 ] && [ "$sectors" -le 32768 ]
    dd if="$node" of="$base/efs/$label" bs=4096 status=none
    [ "$(wc -c < "$base/efs/$label")" -eq "$((sectors * 512))" ]
    if [ "$file_shadow" = 1 ]; then
        [ -f "$base/efs/$label" ] && [ ! -L "$base/efs/$label" ]
        chmod 0600 "$base/efs/$label"
    else
        chmod 0400 "$base/efs/$label"
    fi
done
printf 'marble_halium_modem_efs=ready|scope=read-only-seed-to-ram|count=4\n'
mkdir -p "$base/search/qcom/sm8475/xiaomi"
ln -s "$base/firmware" "$base/search/qcom/sm8475/xiaomi/marble"
ln -s "$base/firmware/modem_pr" "$base/search/modem_pr"
[ -s "$base/search/$expected" ]
printf '%s\n' "$base/search" > "$firmware_path"
path_leased=1
if [ -d "$base/ipa" ]; then
    ipa_device=/sys/bus/platform/devices/3f40000.ipa
    [ "$(tr -d '\000' < "$ipa_device/of_node/compatible")" = qcom,sm8450-ipa ]
    ipa_firmware=$(tr -d '\000' < "$ipa_device/of_node/firmware-name")
    [ "$ipa_firmware" = qcom/sm8475/xiaomi/marble/ipa_fws.mdt ]
    [ -s "$base/search/$ipa_firmware" ]
    [ -d /sys/module/qcom_common ]
    for module in qmi_helpers ipa; do
        if [ ! -d "/sys/module/$module" ]; then
            "$bb" insmod "$base/ipa/$module.ko"
        fi
    done
    for _ in $(seq 1 12); do
        [ ! -L "$ipa_device/driver" ] || break
        sleep 1
    done
    if [ "$(basename "$(readlink "$ipa_device/driver" || :)")" != ipa ]; then
        printf '%s\n' 'marble_halium_modem_ipa=blocked|reason=driver-not-bound'
        exit 1
    fi
    printf '%s\n' 'marble_halium_modem_ipa=ready|driver=ipa|firmware=signed-board-profile'
fi
if [ -x "$base/run-tftp-with-qrtr" ]; then
    start_oem_tftp
else
    mkdir /run/marble-tqftp-storage
    tqftp_leased=1
    "$loader" --library-path "$base/tqftp/lib:$base/lib" "$base/tqftp/tqftpserv" -d > "$base/tqftp.log" 2>&1 &
    tqftp_pid=$!
fi
if [ "$file_shadow" = 1 ]; then
    # Keep EFS updates between RMTFS open() calls within the RAM copies.
    # Hide the physical disk nodes in the test process's /dev mount.
    major_hex=$(stat -c %t /dev/qcom_rmtfs_mem1)
    minor_hex=$(stat -c %T /dev/qcom_rmtfs_mem1)
    /usr/bin/unshare --mount --propagation private /bin/sh -eu -c '
        [ "$(readlink /proc/self/ns/mnt)" != "$(readlink /proc/1/ns/mnt)" ]
        mount -t tmpfs -o mode=0755,nosuid,noexec tmpfs /dev
        mknod -m 0600 /dev/qcom_rmtfs_mem1 c "$1" "$2"
        [ ! -e /dev/disk ] && [ ! -e /dev/block ]
        exec "$3" --library-path "$4/rmtfs:$4/lib" "$4/bin/rmtfs" -v -P -o "$4/efs"
    ' sh "$((0x$major_hex))" "$((0x$minor_hex))" "$loader" "$base" > "$base/rmtfs.log" 2>&1 &
else
    "$loader" --library-path "$base/rmtfs:$base/lib" "$base/bin/rmtfs" -v -r -P -o "$base/efs" > "$base/rmtfs.log" 2>&1 &
fi
rmtfs_pid=$!
sleep 1
kill -0 "$rmtfs_pid"
if [ -n "$tqftp_pid" ]; then kill -0 "$tqftp_pid"; fi
if [ "$file_shadow" = 1 ]; then
    [ "$(readlink "/proc/$rmtfs_pid/ns/mnt")" != "$(readlink /proc/1/ns/mnt)" ]
    [ ! -e "/proc/$rmtfs_pid/root/dev/disk" ] && [ ! -e "/proc/$rmtfs_pid/root/dev/block" ]
    printf '%s\n' 'marble_halium_modem_services=ready|rmtfs=isolated-ram-files|tqftp=ram'
else
    printf '%s\n' 'marble_halium_modem_services=ready|rmtfs=ram-shadow|tqftp=ram'
fi
storage_registered=0
for _ in $(seq 1 6); do
    "$bb" timeout -k 1 4 "$loader" --library-path "$base/rmtfs:$base/lib" \
        "$base/bin/qrtr-lookup" > "$base/storage-services" || :
    if awk '$4 == 1 && $1 == 14 {rmtfs++}
        $4 == 1 && $1 == 4096 && $2 == 1 && $3 == 0 {tftp++}
        END {exit !(rmtfs == 1 && tftp == 1)}' "$base/storage-services"; then
        storage_registered=1
        break
    fi
    sleep 1
done
if [ "$storage_registered" != 1 ]; then
    awk '$1 == 14 || $1 == 4096 {
        printf "marble_halium_storage_registry|service=%s|version=%s|instance=%s|node=%s\n", $1,$2,$3,$4
    }' "$base/storage-services"
    printf '%s\n' 'marble_halium_modem_storage=blocked|reason=local-qrtr-registration'
    exit 1
fi
printf '%s\n' 'marble_halium_modem_storage=ready|qrtr_node=1|rmtfs=1|tftp=1'
start_attempted=1
"$bb" timeout -k 2 23 sh -c 'echo start > "$1/state"' sh "$modem"
[ "$(cat "$modem/state")" = running ]
printf 'marble_halium_mpss=ready|boot_id=%s|firmware=verified|state=running\n' "$boot"
for _ in $(seq 1 10); do
    "$bb" timeout -k 1 5 "$loader" --library-path "$base/rmtfs:$base/lib" "$base/bin/qrtr-lookup" > "$base/services" || :
    endpoint=$(awk '$1 == 2 && $4 ~ /^[0-9]+$/ && $4 != 1 { print $4; exit }' "$base/services")
    [ -z "$endpoint" ] || break
    sleep 2
done
if [ -z "$endpoint" ]; then
    printf '%s\n' 'marble_halium_modem_qrtr=blocked|reason=dms-missing' >&2
    dmesg | grep -iE '4080000.remoteproc|rmtfs|modem fatal|qrtr' | tail -24 || :
    exit 1
fi
printf 'marble_halium_mpss_qrtr=ready|node=%s\n' "$endpoint"
awk -v node="$endpoint" '$4 == node && ($1 == 1 || $1 == 2 || $1 == 3 || $1 == 5 || $1 == 9 || $1 == 11 || $1 == 16) {
    seen[$1] = 1
} END { for (s in seen) printf "marble_halium_modem_qrtr|qmi_id=%s\n", s }' "$base/services" | sort
ready=1
for family in dms uim nas loc; do
    case "$family" in
        dms) query=--dms-get-operating-mode ;;
        uim) query=--uim-get-card-status ;;
        nas) query=--nas-get-serving-system ;;
        loc) query=--loc-get-operation-mode ;;
    esac
    if reply=$(qmi "$query" 2>&1); then
        printf 'marble_halium_modem_qmi=ready|service=%s\n' "$family"
        printf '%s\n' "$reply" | awk '/^[[:space:]]*(Mode|Hardware restricted|Offline reason|Operation mode|Card state|Registration state|CS|PS):/ {
            sub(/^[[:space:]]+/, ""); print "marble_modem_status=" $0
        }'
    else
        printf 'marble_halium_modem_qmi=blocked|service=%s\n' "$family"
        ready=0
    fi
done
[ "$ready" = 1 ] && [ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]
printf 'marble_halium_modem_lower_layer=ready|boot_id=%s|scope=read-only-qmi\n' "$boot"
if [ "$run_id" = 7b02612010000054 ] && [ -x "$base/run-netmgr-isolated" ]; then
    # Mainline IPA registers the host netdev after its modem QMI handshake.
    for _ in $(seq 1 20); do
        [ ! -e /sys/class/net/rmnet_ipa0/ifindex ] || break
        sleep 0.5
    done
    rmnet=missing
    if [ -e /sys/class/net/rmnet_ipa0/ifindex ]; then rmnet=present; fi
    printf 'marble_halium_modem_ipa_netdev|name=rmnet_ipa0|host=%s\n' "$rmnet"
    [ "$rmnet" = present ] || exit 1
    awk -v node="$endpoint" '$4 == node && $1 ~ /^[0-9]+$/ {print "marble_halium_modem_qrtr_inventory|service=" $1 "|version=" $2 "|instance=" $3}'         "$base/services" | sort -u
fi
if [ -x "$base/phone-mm-diagnostic.sh" ]; then
    mm_result=0
    "$base/phone-mm-diagnostic.sh" "$base/mm" || mm_result=$?
    qmi --dms-get-operating-mode | awk '/^[[:space:]]*Mode:/ {sub(/^[[:space:]]+/, ""); print}'
    qmi --uim-get-slot-status | awk '/Physical slot [0-9]+:|Physical slot status:|Card status:|Logical slot:/'
    [ "$mm_result" = 0 ] || exit "$mm_result"
fi
if [ -f "$base/enable-qmi-uim-power" ]; then
    slots=$(qmi --uim-get-slot-status)
    if ! printf '%s\n' "$slots" | awk '
        /Physical slot [[:digit:]]+:/ { first=($0 ~ /Physical slot 1:/) }
        first && /Card status: .*present/ { present=1 }
        END { exit !present }
    '; then
        printf '%s\n' 'marble_halium_uim_power=blocked|reason=no-confirmed-card-in-slot1'
        exit 1
    fi
    printf '%s\n' 'marble_halium_uim_physical=ready|slot=1|card=present'
    if ! qmi --uim-sim-power-on=1 >/dev/null; then
        printf '%s\n' 'marble_halium_uim_power=blocked|slot=1'
        exit 1
    fi
    sleep 3
    cards=$(qmi --uim-get-card-status)
    printf '%s\n' "$cards" | awk '/Card state:/ {sub(/^[[:space:]]+/, ""); print}'
    printf '%s\n' 'marble_halium_uim_power=ready|slot=1'
fi
if [ -f "$base/enable-qmi-online-cycle" ]; then
    online=0
    previous_mode=
    for attempt in $(seq 1 13); do
        current_mode=$(qmi --dms-get-operating-mode | sed -n "s/^[[:space:]]*Mode: '\([^']*\)'.*/\1/p")
        if [ "$current_mode" != "$previous_mode" ]; then
            printf 'marble_halium_qmi_mode=%s|attempt=%s\n' "${current_mode:-unknown}" "$attempt"
            previous_mode=$current_mode
        fi
        case "$current_mode" in
            online)
                online_requested=1
                online=1
                break
                ;;
            offline|low-power)
                online_requested=1
                ;;
            shutting-down|reset|resetting)
                if [ "$attempt" -lt 13 ]; then sleep 5; fi
                continue
                ;;
            *)
                printf 'marble_halium_qmi_online=blocked|reason=unexpected-mode|mode=%s\n' "${current_mode:-unknown}"
                exit 1
                ;;
        esac
        if reply=$(qmi --dms-set-operating-mode=online 2>&1); then
            online=1
            break
        fi
        case "$reply" in
            *"QMI protocol error (52)"*"DeviceNotReady"*)
                printf 'marble_halium_qmi_online=waiting|reason=device-not-ready|attempt=%s\n' "$attempt"
                if [ "$attempt" -lt 13 ]; then sleep 5; fi
                ;;
            *)
                printf 'marble_halium_qmi_online=blocked|reason=dms-set-online\n%s\n' "$reply"
                exit 1
                ;;
        esac
    done
    if [ "$online" != 1 ]; then
        printf 'marble_halium_qmi_online=blocked|reason=device-not-ready|last_mode=%s\n' "${current_mode:-unknown}"
        exit 1
    fi
    qmi --dms-get-operating-mode | grep -F "Mode: 'online'"
    for _ in $(seq 1 8); do
        cards=$(qmi --uim-get-card-status | awk '/Card state:/ {sub(/^[[:space:]]+/, ""); print}')
        if printf '%s\n' "$cards" | grep -Fq "Card state: 'present'"; then break; fi
        sleep 2
    done
    [ -n "$cards" ]
    printf '%s\n' "$cards"
    serving=$(qmi --nas-get-serving-system)
    printf '%s\n' "$serving" | awk '/Registration state:|CS:|PS:/ {sub(/^[[:space:]]+/, ""); print}'
    printf '%s\n' 'marble_halium_qmi_online=ready|scope=operating-mode-and-card-status'
fi
if [ -x "$base/phone-qcril-binder.sh" ]; then
    "$base/phone-qcril-binder.sh" "$boot" "$endpoint"
fi
if [ -x "$base/phone-gnss-binder.sh" ]; then
    "$base/phone-gnss-binder.sh" "$boot"
fi
