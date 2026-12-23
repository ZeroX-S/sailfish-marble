# Sourced by modem-start. Derived from the verified r54 live probe.
start_oem_tftp()
{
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
    install -m 0755 "$assets/run-tftp-with-qrtr" "$oem_tftp_stage/launch"
    mkdir -p "$oem_tftp_stage/firmware_mnt/image" "$oem_tftp_stage/persist"
    cp -R "$base/firmware/." "$oem_tftp_stage/firmware_mnt/image/"
    chmod -R a+rX "$oem_tftp_stage/firmware_mnt"
    mkdir -p "$oem_tftp_stage/data/vendor/tombstones/rfs/modem" "$oem_tftp_stage/data/vendor/pddump"
    chown -R 2903:2903 "$oem_tftp_stage/data"
    /usr/bin/unshare --mount --propagation private sh "/usr/libexec/marble-hadk2-dual/prod/marble-halium-modem/stage-oem-tftp-rfs.sh" \
        /dev/disk/by-partlabel/persist "$oem_tftp_stage/persist"

    oem_tftp_unit=marble-halium-tftp-${oem_tftp_stage##*.}.service
    systemd-run --no-block --collect --unit="$oem_tftp_unit" \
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

if [ ! -c /dev/qcom_rmtfs_mem1 ]; then
    [ ! -d /sys/module/rmtfs_mem ]
    awk 'NR==FNR { symbols[$1]=1; next }
      $3 ~ /^__ksymtab_/ { sub(/^__ksymtab_/,"",$3); delete symbols[$3] }
      END { for (name in symbols) { print "missing kernel export " name; bad=1 } exit bad }' \
      "$assets/rmtfs-kernel-symbols" /proc/kallsyms
    printf '%s\n' 'marble_halium_modem_rmtfs=loading'
    "$bb" insmod "/usr/share/marble-hadk2-dual/modem/rmtfs_mem.ko"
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
    chmod 0600 "$base/efs/$label"
done
printf 'marble_halium_modem_efs=ready|scope=read-only-seed-to-ram|count=4\n'
mkdir -p "$base/search/qcom/sm8475/xiaomi"
ln -s "$base/firmware" "$base/search/qcom/sm8475/xiaomi/marble"
ln -s "$base/firmware/modem_pr" "$base/search/modem_pr"
[ -s "$base/search/$expected" ]
printf '%s\n' "$base/search" > "$firmware_path"
path_leased=1
if [ -d "$assets/ipa" ]; then
    ipa_device=/sys/bus/platform/devices/3f40000.ipa
    [ "$(tr -d '\000' < "$ipa_device/of_node/compatible")" = qcom,sm8450-ipa ]
    ipa_firmware=$(tr -d '\000' < "$ipa_device/of_node/firmware-name")
    [ "$ipa_firmware" = qcom/sm8475/xiaomi/marble/ipa_fws.mdt ]
    [ -s "$base/search/$ipa_firmware" ]
    "/usr/libexec/marble-hadk2-dual/prod/marble-halium-modem/load-r55-ipa"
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
start_oem_tftp
    # Keep EFS updates between RMTFS open() calls within the RAM copies.
    # Hide the physical disk nodes in the RMTFS process's /dev mount.
    major_hex=$(stat -c %t /dev/qcom_rmtfs_mem1)
    minor_hex=$(stat -c %T /dev/qcom_rmtfs_mem1)
    /usr/bin/unshare --mount --propagation private /bin/sh -eu -c '
        [ "$(readlink /proc/self/ns/mnt)" != "$(readlink /proc/1/ns/mnt)" ]
        mount -t tmpfs -o mode=0755,nosuid,noexec tmpfs /dev
        mknod -m 0600 /dev/qcom_rmtfs_mem1 c "$1" "$2"
        [ ! -e /dev/disk ] && [ ! -e /dev/block ]
        exec "$3" --library-path "$4/rmtfs:$4/lib" "$4/bin/rmtfs" -v -P -o "$5/efs"
    ' sh "$((0x$major_hex))" "$((0x$minor_hex))" "$loader" "$assets" "$base" > "$base/rmtfs.log" 2>&1 &
rmtfs_pid=$!
sleep 1
kill -0 "$rmtfs_pid"
[ "$(readlink "/proc/$rmtfs_pid/ns/mnt")" != "$(readlink /proc/1/ns/mnt)" ]
[ ! -e "/proc/$rmtfs_pid/root/dev/disk" ] && [ ! -e "/proc/$rmtfs_pid/root/dev/block" ]
printf '%s\n' 'marble_halium_modem_services=ready|rmtfs=isolated-ram-files|tqftp=ram'
storage_registered=0
for _ in $(seq 1 6); do
    "$bb" timeout -k 1 4 "$loader" --library-path "$assets/rmtfs:$assets/lib" \
        "$assets/bin/qrtr-lookup" > "$base/storage-services" || :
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
    "$bb" timeout -k 1 5 "$loader" --library-path "$assets/rmtfs:$assets/lib" "$assets/bin/qrtr-lookup" > "$base/services" || :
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
for _ in $(seq 1 20); do
    [ ! -e /sys/class/net/rmnet_ipa0/ifindex ] || break
    sleep 0.5
done
[ -e /sys/class/net/rmnet_ipa0/ifindex ]
